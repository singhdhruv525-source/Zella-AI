-- Rollback of sql/zella_number_release_expiry.sql: drops zella_number_release_expire_due and the
-- zella_number_release_expiry job. Every order (including those it closed) and every audit row stays (DB-4).
-- Refuses (ROLLBACK_DRIFT) if the function isn't exactly that file's version. Safe to run twice.
begin;
do $$
declare f constant text := 'public.zella_number_release_expire_due(integer)';
begin
  if to_regprocedure(f) is not null and md5(pg_get_functiondef(to_regprocedure(f))) <> 'a7981aba2eb011c154779d1029e7f218' then
    raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_number_release_expiry.sql made', f;
  end if;
  if to_regnamespace('cron') is not null and exists (select 1 from cron.job where jobname = 'zella_number_release_expiry') then
    perform cron.unschedule('zella_number_release_expiry');
  end if;
end $$;
drop function if exists public.zella_number_release_expire_due(integer);
commit;
