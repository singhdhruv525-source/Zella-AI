-- Exact rollback of sql/zella_billing_page.sql: its three reads go (zella_billing_usage_days, zella_billing_period_charges, zella_charges_summary).
-- Nothing else was changed by that file, so nothing else is put back, and no data is touched.
-- Safe to run twice.
-- The web app before this file goes first: the Billing page asks for these reads.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
set local client_min_messages = warning;

create or replace function pg_temp.news() returns text[] language sql as $$ select array['zella_billing_usage_days', 'zella_billing_period_charges', 'zella_charges_summary'] $$;
create or replace function pg_temp.newsum() returns text language sql as $$ select count(*) || ' ' || md5(coalesce(string_agg(md5(pg_get_functiondef(oid)), ',' order by oid::regprocedure::text collate "C"), ''))
  from pg_proc where pronamespace = 'public'::regnamespace and proname = any (pg_temp.news()) $$;
do $$
declare v_new text := pg_temp.newsum();
begin
  if v_new like '0 %' then return; end if;   -- rolled back already
  if v_new <> '3 1a604797850ba31d94ae8441a4fd4a74' then raise exception 'ROLLBACK_DRIFT: a function is not this file''s; nothing was changed'; end if;
  drop function public.zella_billing_usage_days(uuid), public.zella_billing_period_charges(uuid), public.zella_charges_summary(uuid);
end $$;
commit;
