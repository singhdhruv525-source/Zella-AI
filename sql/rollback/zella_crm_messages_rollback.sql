-- Exact rollback of sql/zella_crm_messages.sql: brings zella_inbox_conv and zella_conversation_touch back from zella_function_archive,
-- drops what it made and the three columns it added to conversations. Messages already sent, spam incidents, the audit trail and the
-- saved replies' rows (message_templates) stay; which conversations were marked as spam is lost, except for its incident and audit row.
-- Roll the web app back first: its Messages page and menu read these. After it a viewer can write in the Inbox again.
-- Refuses, changing nothing: ROLLBACK_DRIFT when a function isn't that file's version; ROLLBACK_ARCHIVE when an archived original is
-- missing or altered. Read committed only, under the zella_schema_change lock. Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
set local client_min_messages = warning;
do $$
declare a public.zella_function_archive; r record;
  olds constant jsonb := '{"public.zella_inbox_conv(uuid)": "fe6a8bce42a583c187b5c38edfceb310", "public.zella_conversation_touch()": "325204004ae3d432cac93613cd1dac83"}';
begin
  if not exists (select 1 from jsonb_each_text(olds) o where md5(pg_get_functiondef(to_regprocedure(o.key))) is distinct from o.value)
     and to_regprocedure('public.zella_messages_ai(uuid)') is null then return; end if;
  for r in select * from (/*mine*/ values
  ('public.zella_inbox_conv(uuid)', '8e80ff3930a950cd98d231ced70e508a'),
  ('public.zella_conversation_touch()', '9424cb22f6a4087e35839187e4ecd77e'),
  ('public.zella_messages_page(uuid,text,text,text,timestamptz,timestamptz,integer,jsonb)', '38a26cf36738b74c4951a3b8321bfd43'),
  ('public.zella_message_send(uuid,uuid,text,uuid,uuid,text,text)', '4557dc2feaa2d69eaec9766914d687f7'),
  ('public.zella_spam_conversation_trg()', 'fa6ffdec26e956186ea914f8d3ff3557'),
  ('public.zella_conversation_mark_spam(uuid,boolean)', '59549ed6556fb16b25d9db75ae8ad67b'),
  ('public.zella_saved_reply_save(uuid,text,text,uuid)', '86750d9e5061a075a423d42def222fb5'),
  ('public.zella_saved_reply_remove(uuid,uuid)', '669db2cdb9427d831f3e8c7d564a939a'),
  ('public.zella_messages_failed(uuid)', '6a37f362c1de808057fe75cb2378bbba'),
  ('public.zella_messages_ai(uuid)', '86bf58c1f57f0f6f4b5f8cec86dff865')/*end*/) x(sig, want) loop
    if to_regprocedure(r.sig) is null or md5(pg_get_functiondef(to_regprocedure(r.sig))) <> r.want then raise exception 'ROLLBACK_DRIFT: % is not the version this file made', r.sig; end if;
  end loop;
  for r in select key sig, value want from jsonb_each_text(olds) loop
    select * into a from public.zella_function_archive z where z.migration = 'zella_crm_messages' and z.signature = r.sig;
    if not found or a.definition_md5 <> r.want or md5(a.definition) <> r.want then raise exception 'ROLLBACK_ARCHIVE: the original % is missing or altered', r.sig; end if;
    execute a.definition;
    if md5(pg_get_functiondef(to_regprocedure(r.sig))) <> r.want then raise exception 'ROLLBACK_ARCHIVE: the original % did not come back exactly', r.sig; end if;
  end loop;
  drop trigger zella_spam_conversation on public.spam_incident_events;
  drop function public.zella_spam_conversation_trg();
  drop function public.zella_messages_page(uuid, text, text, text, timestamptz, timestamptz, integer, jsonb);
  drop function public.zella_message_send(uuid, uuid, text, uuid, uuid, text, text);
  drop function public.zella_conversation_mark_spam(uuid, boolean);
  drop function public.zella_saved_reply_save(uuid, text, text, uuid);
  drop function public.zella_saved_reply_remove(uuid, uuid);
  drop function public.zella_messages_failed(uuid);
  drop function public.zella_messages_ai(uuid);
  drop index public.conversations_waiting_idx;
  alter table public.conversations drop column waiting, drop column spam, drop column last_team_at;
  delete from public.zella_function_archive where migration = 'zella_crm_messages';
end $$;
commit;
