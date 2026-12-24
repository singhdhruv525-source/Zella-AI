-- Exact rollback of sql/zella_message_suggestions.sql: the six functions it replaced come back from the archive, its name leaves the export list, and its table,
-- columns, functions, triggers, job, switch and setting go. Refuses and changes nothing when a function has changed since
-- (ROLLBACK_DRIFT), the archive is missing (ROLLBACK_ARCHIVE), or a suggested reply exists (ROLLBACK_DATA): then switch
-- text_suggestions_live off instead. Texts, conversations and leads the file filed are kept. Without the file, a business
-- without AI texting no longer sees new texts in Messages. Safe to run twice. Needs the owner's approval on production (NN-4).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
set local client_min_messages = warning;
do $$ declare e record; d text; v text; begin
  for e in select * from (values
    ('public.zella_ai_text_enqueue_trg()', '6765bc6af7c0bd545cea8af651380cf0', 'ec715072a61e3a20f4dc3c0157d7d583'),
    ('public.zella_list_drafts(uuid)', 'cf533602b130849210e0a2af565c2a6a', '01943ec2c8812f93618ac459c872f356'),
    ('public.zella_decide_draft(uuid,boolean,text)', 'c9d5059c26f3e9f872527e5e8a8c76fb', 'fbc5e5cb88180e385d982e66936af8b4'),
    ('public.zella_ai_text_decide(uuid)', '28bdd49b77030661072829ef6702387e', 'a01e9ea310c72c56a66576b30b51769d'),
    ('public.zella_ai_text_report(uuid,uuid,jsonb)', 'c6a1b9b3eeb6706ad8b29d62d3d93984', '439b9cf983c4cc351045a1b4af83c2f5'),
    ('public.zella_ai_text_answers(uuid,uuid)', 'db13f8aac38c2886f9b32520cd57c55c', '9141514d019674dbdceb072f1f2efbcf')
  ) x(sig, ours, was) loop
    v := md5(pg_get_functiondef(to_regprocedure(e.sig)));
    if v is null or v not in (e.ours, e.was) then raise exception 'ROLLBACK_DRIFT: % has changed since this file', e.sig; end if;
    if not exists (select 1 from public.zella_function_archive z where z.migration = 'zella_message_suggestions' and z.signature = e.sig and z.definition_md5 = e.was) and v = e.ours then
      raise exception 'ROLLBACK_ARCHIVE: the archived % is missing', e.sig;
    end if;
  end loop;
  for e in select * from (values
    ('public.zella_text_keyword(uuid,text,text)', '339536487477bb2f1cf969243c147561'),
    ('public.zella_text_looks_spam(uuid,text,text)', '8c98a8fa67e5fbd2e28d96d7ffadc8d2'),
    ('public.zella_text_sender_lead(uuid)', '147a7c5f547d7896634b36ab60ad1845'),
    ('public.zella_text_sender_link(uuid,uuid,text)', '98ef25e875f04292236a56c671efd082'),
    ('public.zella_text_sender_known_trg()', '7feb6ab6cbe1d13d2caad127d621b54b'),
    ('public.zella_text_suggestion_end(uuid,text)', '0ed2d66b144dcacabd281635deab9df0'),
    ('public.zella_text_suggestion_block(uuid)', '1ca9976c8ab592fa5fa09f7179d80ac3'),
    ('public.zella_text_suggestion_ask(uuid)', '49e31a2542d6d734421a9afa95774b34'),
    ('public.zella_text_suggestion_sms_trg()', '284cf5991d3d8a40116ba64cca0cfd06'),
    ('public.zella_text_suggestion_reply_trg()', 'fc557cb373d311cb502495dae3902bfe'),
    ('public.zella_text_suggestion_message_trg()', 'fd22808a45950418aca72c98b5809792'),
    ('public.zella_text_suggestion_conversation_trg()', 'd01351a0f434b06fb0c52932bb11c44e'),
    ('public.zella_text_suggestion_opt_out_trg()', '1a23e7528d4fc43be5b6fd4fe16335d0'),
    ('public.zella_text_has_price_or_promotion(text)', 'c11d63d6a5b1bd2a4bc3eb64d8f70259'),
    ('public.zella_text_suggestion_failed(uuid,text)', '42806d150debab34cfbfd9891c1ef01e'),
    ('public.zella_text_suggestion_claim(integer)', '59dd9883c90c791ca2f920f95dc99960'),
    ('public.zella_text_suggestion_report(uuid,uuid,jsonb)', 'b650f0d54b03e3d0d5de2a756f901d48'),
    ('public.zella_dispatch_text_suggestions()', '28c5057867072118ab968ed3514a2791'),
    ('public.zella_kick_text_suggestions()', '3f58a74b30522095d8e997b7876127c6')
  ) x(sig, ours) loop
    if to_regprocedure(e.sig) is not null and md5(pg_get_functiondef(to_regprocedure(e.sig))) <> e.ours then raise exception 'ROLLBACK_DRIFT: % has changed since this file', e.sig; end if;
  end loop;
  -- never while a suggestion or its history would be lost (DB-4): nothing changes
  if to_regclass('public.text_suggestion_jobs') is not null then
    execute 'lock table public.text_suggestion_jobs, public.message_drafts in access exclusive mode';
    execute 'select case when exists (select 1 from public.text_suggestion_jobs) or exists (select 1 from public.message_drafts where conversation_id is not null or status = ''superseded'') then 1 end' into v;
    if v is not null then raise exception 'ROLLBACK_DATA: suggested replies exist; switch text_suggestions_live off instead, or have the owner approve removing them'; end if;
  end if;
  update public.platform_settings set value = 'false'::jsonb where key = 'text_suggestions_live';
  if to_regnamespace('cron') is not null and exists (select 1 from cron.job where jobname = 'zella_text_suggestions') then perform cron.unschedule('zella_text_suggestions'); end if;
  drop trigger if exists zella_text_suggestion on public.sms_messages;
  drop trigger if exists zella_text_suggestion on public.ai_text_replies;
  drop trigger if exists zella_text_suggestion on public.conversation_messages;
  drop trigger if exists zella_text_suggestion on public.conversations;
  drop trigger if exists zzz_zella_text_suggestion on public.contact_consents;
  drop trigger if exists zella_text_sender_known on public.customers;
  drop index if exists public.sms_messages_unknown_sender_idx;
  for e in select * from (values
    ('public.zella_ai_text_enqueue_trg()', '6765bc6af7c0bd545cea8af651380cf0', 'ec715072a61e3a20f4dc3c0157d7d583'),
    ('public.zella_list_drafts(uuid)', 'cf533602b130849210e0a2af565c2a6a', '01943ec2c8812f93618ac459c872f356'),
    ('public.zella_decide_draft(uuid,boolean,text)', 'c9d5059c26f3e9f872527e5e8a8c76fb', 'fbc5e5cb88180e385d982e66936af8b4'),
    ('public.zella_ai_text_decide(uuid)', '28bdd49b77030661072829ef6702387e', 'a01e9ea310c72c56a66576b30b51769d'),
    ('public.zella_ai_text_report(uuid,uuid,jsonb)', 'c6a1b9b3eeb6706ad8b29d62d3d93984', '439b9cf983c4cc351045a1b4af83c2f5'),
    ('public.zella_ai_text_answers(uuid,uuid)', 'db13f8aac38c2886f9b32520cd57c55c', '9141514d019674dbdceb072f1f2efbcf')
  ) x(sig, ours, was) loop
    if md5(pg_get_functiondef(to_regprocedure(e.sig))) = e.ours then
      select z.definition into d from public.zella_function_archive z where z.migration = 'zella_message_suggestions' and z.signature = e.sig and z.definition_md5 = e.was;
      execute d;
      if md5(pg_get_functiondef(to_regprocedure(e.sig))) <> e.was then raise exception 'ROLLBACK_DRIFT: % came out different', e.sig; end if;
    end if;
  end loop;
  -- its own name comes out of the export list; what other files added since stays
  d := pg_get_functiondef(to_regprocedure('public.zella_export_left_out()'));
  if position('''text_suggestion_jobs''' in d) > 0 then
    execute replace(d, '''store_lookup_guards'', ''text_suggestion_jobs'',', '''store_lookup_guards'',');
    if position('text_suggestion_jobs' in pg_get_functiondef(to_regprocedure('public.zella_export_left_out()'))) > 0 then raise exception 'ROLLBACK_DRIFT: public.zella_export_left_out() has changed since this file'; end if;
  end if;
  drop table if exists public.text_suggestion_jobs;
  for e in select * from (values
    ('public.zella_text_keyword(uuid,text,text)', ''),
    ('public.zella_text_looks_spam(uuid,text,text)', ''),
    ('public.zella_text_sender_lead(uuid)', ''),
    ('public.zella_text_sender_link(uuid,uuid,text)', ''),
    ('public.zella_text_sender_known_trg()', ''),
    ('public.zella_text_suggestion_end(uuid,text)', ''),
    ('public.zella_text_suggestion_block(uuid)', ''),
    ('public.zella_text_suggestion_ask(uuid)', ''),
    ('public.zella_text_suggestion_sms_trg()', ''),
    ('public.zella_text_suggestion_reply_trg()', ''),
    ('public.zella_text_suggestion_message_trg()', ''),
    ('public.zella_text_suggestion_conversation_trg()', ''),
    ('public.zella_text_suggestion_opt_out_trg()', ''),
    ('public.zella_text_has_price_or_promotion(text)', ''),
    ('public.zella_text_suggestion_failed(uuid,text)', ''),
    ('public.zella_text_suggestion_claim(integer)', ''),
    ('public.zella_text_suggestion_report(uuid,uuid,jsonb)', ''),
    ('public.zella_dispatch_text_suggestions()', ''),
    ('public.zella_kick_text_suggestions()', '')
  ) x(sig, nothing) loop execute format('drop function if exists %s', e.sig); end loop;
  if exists (select 1 from pg_constraint where conname = 'message_drafts_conversation_same_biz') then
    alter table public.message_drafts drop constraint message_drafts_status_check,
      add constraint message_drafts_status_check check (status = any (array['pending', 'sent', 'dismissed']));
  end if;
  alter table public.message_drafts drop column if exists conversation_id, drop column if exists inbound_sms_id;
  delete from public.live_switch_catalog where key = 'text_suggestions_live';
  delete from public.platform_settings where key in ('text_suggestions_live', 'text_suggestions_daily_cap');
  delete from public.zella_function_archive where migration = 'zella_message_suggestions';
end $$;
commit;
