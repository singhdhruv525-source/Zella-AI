-- Exact rollback of sql/zella_integrations_page.sql: its four functions go (zella_integrations_overview, zella_other_crm_save, zella_integration_request,
-- zella_admin_integration_asks). Nothing else was changed by that file, so nothing else is put back.
-- No data is touched (DB-4): a CRM a business named stays in its settings (businesses.setup_data, "other_crm"), and the requests it sent stay support
-- tickets with their mark (metadata.tag); nothing reads either once the functions are gone.
-- Safe to run twice.
-- The web app before this file goes first: the Integrations tab and Operations, Integrations ask for these functions.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
set local client_min_messages = warning;

create or replace function pg_temp.news() returns text[] language sql as $$ select array['zella_integrations_overview', 'zella_other_crm_save', 'zella_integration_request', 'zella_admin_integration_asks'] $$;
create or replace function pg_temp.newsum() returns text language sql as $$ select count(*) || ' ' || md5(coalesce(string_agg(md5(pg_get_functiondef(oid)), ',' order by oid::regprocedure::text collate "C"), ''))
  from pg_proc where pronamespace = 'public'::regnamespace and proname = any (pg_temp.news()) $$;
do $$
declare v_new text := pg_temp.newsum();
begin
  if v_new like '0 %' then return; end if;   -- rolled back already
  if v_new <> '4 2096ddf4fa66a4c4c17676257fede2a1' then raise exception 'ROLLBACK_DRIFT: a function is not this file''s; nothing was changed'; end if;
  drop function public.zella_integrations_overview(uuid), public.zella_other_crm_save(uuid, text), public.zella_integration_request(uuid, text), public.zella_admin_integration_asks();
end $$;
commit;
