-- Exact rollback of sql/zella_crm_messages.sql: brings zella_inbox_conv back from zella_function_archive and drops the two
-- functions it made. Messages already sent stay, as any reply does (each keeps the request id in its own detail).
-- Roll the web app back first: its Messages page reads zella_messages_page. After it a viewer can write in the Inbox again.
-- Refuses, changing nothing: ROLLBACK_DRIFT when one of the three isn't that file's version; ROLLBACK_ARCHIVE when the
-- archived original is missing or altered. Read committed only, under the zella_schema_change lock. Safe to run twice.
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
declare v text := md5(pg_get_functiondef(to_regprocedure('public.zella_inbox_conv(uuid)'))); a public.zella_function_archive; r record;
  old_md5 constant text := 'fe6a8bce42a583c187b5c38edfceb310';
begin
  if v = old_md5 and not exists (select 1 from pg_proc where pronamespace = 'public'::regnamespace and proname in ('zella_messages_page', 'zella_message_send')) then return; end if;
  for r in select * from (values ('public.zella_inbox_conv(uuid)', '8e80ff3930a950cd98d231ced70e508a'),
                                 ('public.zella_messages_page(uuid,text,text,text,timestamptz,timestamptz,integer,jsonb)', '95563c5747257b5386267ce7437a479b'),
                                 ('public.zella_message_send(uuid,uuid,text,uuid,uuid,text,text)', '4557dc2feaa2d69eaec9766914d687f7')) x(sig, want) loop
    if md5(pg_get_functiondef(to_regprocedure(r.sig))) is distinct from r.want then raise exception 'ROLLBACK_DRIFT: % is not the version this file made', r.sig; end if;
  end loop;
  select * into a from public.zella_function_archive z where z.migration = 'zella_crm_messages' and z.signature = 'public.zella_inbox_conv(uuid)';
  if not found or a.definition_md5 <> old_md5 or md5(a.definition) <> old_md5 then raise exception 'ROLLBACK_ARCHIVE: the original zella_inbox_conv is missing or altered'; end if;
  execute a.definition;
  revoke all on function public.zella_inbox_conv(uuid) from public, anon, authenticated;
  if md5(pg_get_functiondef('public.zella_inbox_conv(uuid)'::regprocedure)) <> old_md5 then raise exception 'ROLLBACK_ARCHIVE: the original zella_inbox_conv did not come back exactly'; end if;
  drop function public.zella_messages_page(uuid, text, text, text, timestamptz, timestamptz, integer, jsonb);
  drop function public.zella_message_send(uuid, uuid, text, uuid, uuid, text, text);
  delete from public.zella_function_archive where migration = 'zella_crm_messages';
end $$;
commit;
