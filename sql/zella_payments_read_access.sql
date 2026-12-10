-- Zella Voice: close direct client reads of recorded payments (TEN-9, PRV-2, SEC-8).
--
-- WHY: the baseline policy "business members can view payments" (sql/baseline/09_policies.sql) plus the baseline
-- SELECT grant to authenticated let every active member of a business, viewers and staff included, read the
-- business's payment amounts straight from the table. TEN-9: viewers never see amounts; staff never see money
-- settings. No browser code reads public.payments: the admin edge function reads it with the server key
-- (owner-provision-business/settings.ts), and owners read their invoices through zella_owner_invoices.
-- WHAT: drops that one policy and revokes SELECT on public.payments from authenticated. No business rows, functions or other
-- policies change; zella_mfa_required stays. It writes only its own mark in zella_migration_values.
-- VERSION GUARD (DB-3): the policy must be exactly the baseline's (permissive, SELECT, to authenticated,
-- is_business_member(business_id)) with the plain SELECT grant, or already gone; otherwise VERSION_MISMATCH and
-- nothing changes. After it, authenticated and anon must hold no SELECT on any column and service_role must keep SELECT.
-- SAFE TO RUN TWICE (DB-2): a second run finds no policy and only re-checks the privileges. When it removes the policy
-- and grant it records that in zella_migration_values (member_read_removed), the rollback's evidence.
-- WHO CAN DO WHAT AFTER: owners read invoices through zella_owner_invoices, platform billing readers through
-- zella_admin_invoices (billing.view), the server (service_role) as before; no signed-in member reads the table.
-- VERIFY: select count(*) from pg_policies where tablename = 'payments' and policyname = 'business members can view payments';  -- 0
--         select has_table_privilege('authenticated', 'public.payments', 'SELECT');  -- false
-- TESTS: tests/payments_read_access/run.sh (isolated local test database only).
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_payments_read_access_rollback.sql restores the policy and the grant exactly.
-- DEPLOY: database only, with the owner's approval (NN-4). Rules: TEN-2, TEN-9, SEC-8, DB-1 to DB-4, QA-1.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local search_path = pg_catalog, public;

do $$
declare p record;
begin
  if to_regclass('public.zella_migration_values') is null then raise exception 'VERSION_MISMATCH: zella_migration_values is missing'; end if;
  select * into p from pg_catalog.pg_policies
   where schemaname = 'public' and tablename = 'payments' and policyname = 'business members can view payments';
  if found then
    if p.permissive <> 'PERMISSIVE' or p.cmd <> 'SELECT'
       or p.roles <> array['authenticated'::name]
       or p.qual is distinct from 'is_business_member(business_id)' or p.with_check is not null
       or not has_table_privilege('authenticated', 'public.payments', 'SELECT')
       or has_table_privilege('authenticated', 'public.payments', 'SELECT WITH GRANT OPTION') then
      raise exception 'VERSION_MISMATCH: unexpected payments read policy or grant';
    end if;
    drop policy "business members can view payments" on public.payments;
    revoke select on table public.payments from authenticated;
    -- the rollback's evidence: only a database this file changed gets member reads back
    if not exists (select 1 from public.zella_migration_values where migration = 'zella_payments_read_access' and key = 'member_read_removed') then
      insert into public.zella_migration_values (migration, key, value)
      values ('zella_payments_read_access', 'member_read_removed', jsonb_build_object('policy', 'business members can view payments', 'grant', 'SELECT'));
    end if;
  end if;

  -- Check effective privileges too, including column grants and inherited grants.
  if has_any_column_privilege('authenticated', 'public.payments', 'SELECT')
     or has_any_column_privilege('anon', 'public.payments', 'SELECT')
     or not has_table_privilege('service_role', 'public.payments', 'SELECT') then
    raise exception 'VERSION_MISMATCH: unexpected effective payments read privileges';
  end if;
end $$;

commit;
