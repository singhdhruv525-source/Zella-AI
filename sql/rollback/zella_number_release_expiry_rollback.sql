-- Rollback of sql/zella_number_release_expiry.sql: drops zella_number_release_expire_due,
-- zella_number_orders_report_connection, the zella_number_release_expiry job and the number_orders_connected setting
-- (a status the server reports, no customer data). Roll back owner-provision-business first or with it: without the
-- function its report fails and is ignored. Every order (including those it closed) and every audit row stays (DB-4).
-- Refuses (ROLLBACK_DRIFT) if a function isn't exactly that file's version. Safe to run twice.
begin;
do $$
declare f constant text := 'public.zella_number_release_expire_due(integer)'; r constant text := 'public.zella_number_orders_report_connection(boolean)';
begin
  if to_regprocedure(r) is not null and md5(pg_get_functiondef(to_regprocedure(r))) <> 'e0cc5e565a15925d4953f74c01acf899' then
    raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_number_release_expiry.sql made', r;
  end if;
  if to_regprocedure(f) is not null and md5(pg_get_functiondef(to_regprocedure(f))) <> '17b04ef53bbcef25911485d08d46665a' then
    raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_number_release_expiry.sql made', f;
  end if;
  if to_regnamespace('cron') is not null then   -- cron.job only named once pg_cron is known to be there
    if exists (select 1 from cron.job where jobname = 'zella_number_release_expiry') then
      perform cron.unschedule('zella_number_release_expiry');
    end if;
  end if;
end $$;
drop function if exists public.zella_number_release_expire_due(integer);
drop function if exists public.zella_number_orders_report_connection(boolean);
delete from public.platform_settings where key = 'number_orders_connected';
commit;
