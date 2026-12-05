-- Zella Voice: undo sql/zella_number_release_expiry.sql exactly (#169 rebuild R3): removes the job
-- zella_number_release_expiry and drops zella_number_release_expire_due. Every order and audit row is kept (requests it
-- closed stay cancelled). A function that isn't this file's version stops it (ROLLBACK_DRIFT) and nothing changes. Safe
-- to run twice, also without pg_cron. Read committed only, under the zella_schema_change lock.
-- Verify: tests/number_release_expiry/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare f constant text := 'public.zella_number_release_expire_due(integer)';
begin
  if to_regprocedure(f) is not null and md5(pg_get_functiondef(to_regprocedure(f))) <> 'a4bfbeae5cec5a95d33946cd64ebc244' then
    raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_number_release_expiry.sql installed', f;
  end if;
end $$;
do $$ begin
  if to_regnamespace('cron') is not null then
    if exists (select 1 from cron.job where jobname = 'zella_number_release_expiry') then
      perform cron.unschedule('zella_number_release_expiry');
    end if;
  end if;
end $$;
drop function if exists public.zella_number_release_expire_due(integer);
commit;
