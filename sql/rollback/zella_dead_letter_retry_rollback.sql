-- Exact rollback of sql/zella_dead_letter_retry.sql: the three functions as before, from zella_function_archive. No row changes: a dead letter that file's "Mark as reviewed"
-- dismissed stays dismissed. After it a dead letter's retry again sends back an event that already ran, "Mark as reviewed" again fails on a run with a dead letter, and the Health
-- tab again counts every dead letter: only for a fault in that file. Refuses, changing nothing: ROLLBACK_DRIFT when a function isn't that file's version; ROLLBACK_ARCHIVE when an original is missing or altered.
-- Read committed only, under the zella_schema_change lock. Safe to run twice.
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
declare r record; a public.zella_function_archive;
begin
  if not exists (select 1 from public.zella_function_archive where migration = 'zella_dead_letter_retry')
     and md5(pg_get_functiondef(to_regprocedure('public.zella_retry_dead_letter(uuid)'))) = '105644f8f8ef2967df706687e2d8d71a' and md5(pg_get_functiondef(to_regprocedure('public.zella_admin_run_reviewed(text,uuid,text)'))) = 'bf8c049cf183522c82e3cffb05bd7fd7'
     and md5(pg_get_functiondef(to_regprocedure('public.zella_admin_automation_overview(timestamp with time zone,timestamp with time zone)'))) = 'a70eb26fdbedbbc9eacf3ee4d8e976a6' then return; end if;   -- rolled back already
  for r in select * from (values ('public.zella_retry_dead_letter(uuid)', '105644f8f8ef2967df706687e2d8d71a', '3650ab4eb18d876fc0f14137cfc95966'), ('public.zella_admin_run_reviewed(text,uuid,text)', 'bf8c049cf183522c82e3cffb05bd7fd7', 'd5f4b5c98194a13bc3fd07c58d411467'),
                              ('public.zella_admin_automation_overview(timestamp with time zone,timestamp with time zone)', 'a70eb26fdbedbbc9eacf3ee4d8e976a6', '5c2b889619d5486aa2996b268a3ec93a')) x(sig, old, new) loop
    if md5(pg_get_functiondef(to_regprocedure(r.sig))) is distinct from r.new then raise exception 'ROLLBACK_DRIFT: % is not the version that file made', r.sig; end if;
    select * into a from public.zella_function_archive where migration = 'zella_dead_letter_retry' and signature = r.sig;
    if a.signature is null or a.definition_md5 <> r.old or md5(a.definition) <> r.old then raise exception 'ROLLBACK_ARCHIVE: the original % is missing or altered', r.sig; end if;
  end loop;
  for r in select * from (values ('public.zella_retry_dead_letter(uuid)', '105644f8f8ef2967df706687e2d8d71a'), ('public.zella_admin_run_reviewed(text,uuid,text)', 'bf8c049cf183522c82e3cffb05bd7fd7'),
                              ('public.zella_admin_automation_overview(timestamp with time zone,timestamp with time zone)', 'a70eb26fdbedbbc9eacf3ee4d8e976a6')) x(sig, old) loop
    select * into a from public.zella_function_archive where migration = 'zella_dead_letter_retry' and signature = r.sig;
    execute a.definition;
    if md5(pg_get_functiondef(to_regprocedure(r.sig))) <> r.old then raise exception 'ROLLBACK_ARCHIVE: the original % did not come back exactly', r.sig; end if;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_dead_letter_retry';
end $do$;
commit;
