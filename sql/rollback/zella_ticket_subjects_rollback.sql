-- Exact rollback of sql/zella_ticket_subjects.sql: the three replaced functions as before, from zella_function_archive; the policy zella_ticket_alert_words and the two new
-- functions removed. No row changes: an alert written while that file was applied keeps its detail without the subject and its mark (meta.words). After it an alert again
-- holds the start of the ticket's subject and every admin reads it: only for a fault in that file, and roll owner-provision-business and the web app back with it (the bell asks for
-- zella_admin_alerts_left_out and goes on without it). Refuses, changing nothing: ROLLBACK_DRIFT when a function isn't that file's version; ROLLBACK_ARCHIVE when an original
-- is missing or altered. Read committed only, under the zella_schema_change lock. Safe to run twice.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
set local client_min_messages = warning;
do $do$
declare r record; a public.zella_function_archive; v_olds int;
begin
  select count(*) into v_olds from (values
    ('public.zella_support_ticket_alert_trg()', '7c1e68b078a07f8f175eaf593ec52eb2'),
    ('public.zella_claim_admin_alert_email(integer)', '224ecd27748d6316b3902750ef74b8f6'),
    ('public.zella_admin_call_detail(uuid,boolean)', '46b664673910a9f7a5af58ec6bd34b79')) x(sig, old)
   where md5(pg_get_functiondef(to_regprocedure(x.sig))) = x.old;
  if v_olds = 3 and not exists (select 1 from public.zella_function_archive where migration = 'zella_ticket_subjects')
     and to_regprocedure('public.zella_alert_ticket_words(text,jsonb)') is null and to_regprocedure('public.zella_admin_alerts_left_out()') is null
     and not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'platform_alerts' and policyname = 'zella_ticket_alert_words') then return; end if;   -- rolled back already
  -- everything is checked before anything is undone
  for r in select * from (values
    ('public.zella_support_ticket_alert_trg()', '7c1e68b078a07f8f175eaf593ec52eb2', 'd514cb683156b026123b1a2e61cbd6df'),
    ('public.zella_claim_admin_alert_email(integer)', '224ecd27748d6316b3902750ef74b8f6', '87e07a45f0e4b1fd806c62ca612c32db'),
    ('public.zella_admin_call_detail(uuid,boolean)', '46b664673910a9f7a5af58ec6bd34b79', 'c3c58e29eac01c24169d0ae36c32f464')) x(sig, old, new) loop
    if md5(pg_get_functiondef(to_regprocedure(r.sig))) is distinct from r.new then raise exception 'ROLLBACK_DRIFT: % is not the version that file made', r.sig; end if;
    select * into a from public.zella_function_archive where migration = 'zella_ticket_subjects' and signature = r.sig;
    if a.signature is null or a.definition_md5 <> r.old or md5(a.definition) <> r.old then raise exception 'ROLLBACK_ARCHIVE: the original % is missing or altered', r.sig; end if;
  end loop;
  for r in select * from (values ('public.zella_alert_ticket_words(text,jsonb)', '6bc2edaf22a1bd97238e46abe6d9370f'), ('public.zella_admin_alerts_left_out()', 'e19060f981fa7d9e5573be7e76cde3cc')) x(sig, new) loop
    if md5(pg_get_functiondef(to_regprocedure(r.sig))) is distinct from r.new then raise exception 'ROLLBACK_DRIFT: % is not the version that file made', r.sig; end if;
  end loop;
  -- the policy first (it calls zella_alert_ticket_words), then the email claim (it calls it too) with the other originals, then the two new functions
  drop policy if exists zella_ticket_alert_words on public.platform_alerts;
  for r in select * from (values
    ('public.zella_support_ticket_alert_trg()', '7c1e68b078a07f8f175eaf593ec52eb2'),
    ('public.zella_claim_admin_alert_email(integer)', '224ecd27748d6316b3902750ef74b8f6'),
    ('public.zella_admin_call_detail(uuid,boolean)', '46b664673910a9f7a5af58ec6bd34b79')) x(sig, old) loop
    select * into a from public.zella_function_archive where migration = 'zella_ticket_subjects' and signature = r.sig;
    execute a.definition;
    if md5(pg_get_functiondef(to_regprocedure(r.sig))) <> r.old then raise exception 'ROLLBACK_ARCHIVE: the original % did not come back exactly', r.sig; end if;
  end loop;
  drop function public.zella_admin_alerts_left_out();
  drop function public.zella_alert_ticket_words(text, jsonb);
  delete from public.zella_function_archive where migration = 'zella_ticket_subjects';
end $do$;
commit;
