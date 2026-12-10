-- Undoes sql/zella_payments_read_access.sql exactly: the baseline policy "business members can view payments" (SELECT,
-- to authenticated, is_business_member(business_id)) and the SELECT grant to authenticated come back. No business
-- data changes; only its own mark in zella_migration_values is removed.
-- It runs only where the migration removed them (its member_read_removed mark), otherwise ROLLBACK_BLOCKED, and checks
-- the result; a drifted policy or grant stops it (ROLLBACK_DRIFT). Safe to run twice: when the exact baseline policy and
-- grant are already there nothing changes. Run with sql/rollback/run.sh, with the
-- owner's approval (it reopens member reads of payment amounts).
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare
  marked boolean := to_regclass('public.zella_migration_values') is not null and exists (select 1 from public.zella_migration_values
                      where migration = 'zella_payments_read_access' and key = 'member_read_removed');
  -- the baseline policy and grant, exactly
  restored constant text := $q$select exists (select 1 from pg_catalog.pg_policies where schemaname = 'public' and tablename = 'payments'
      and policyname = 'business members can view payments' and permissive = 'PERMISSIVE' and cmd = 'SELECT'
      and roles = array['authenticated'::name] and qual = 'is_business_member(business_id)' and with_check is null)
    and has_table_privilege('authenticated', 'public.payments', 'SELECT')
    and not has_table_privilege('authenticated', 'public.payments', 'SELECT WITH GRANT OPTION')$q$;
  ok boolean;
  present boolean := exists (select 1 from pg_catalog.pg_policies where schemaname = 'public' and tablename = 'payments'
                               and policyname = 'business members can view payments');
begin
  if not marked then
    if present then   -- already rolled back (or never applied): only the exact baseline policy and grant pass
      execute restored into ok;
      if not ok then raise exception 'ROLLBACK_DRIFT: the payments read policy or its grant is not the baseline''s'; end if;
      return;
    end if;
    raise exception 'ROLLBACK_BLOCKED: this migration did not remove member reads of payments on this database, so the rollback does not add them';
  end if;
  if present then raise exception 'ROLLBACK_DRIFT: a payments read policy of that name was created after the migration'; end if;
  create policy "business members can view payments" on public.payments as permissive for select to authenticated
    using (public.is_business_member(business_id));
  grant select on table public.payments to authenticated;
  execute restored into ok;
  if not ok then raise exception 'ROLLBACK_DRIFT: the payments read policy or its grant was not restored exactly'; end if;
  delete from public.zella_migration_values where migration = 'zella_payments_read_access' and key = 'member_read_removed';
end $$;

commit;
