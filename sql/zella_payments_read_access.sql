-- Zella Voice: close direct client reads of recorded payments.
-- Depends on the baseline payments table, policy and grants. Business owners and platform billing
-- readers continue to use authorized billing interfaces. The server keeps its existing table access.
-- Verify on an isolated database with tests/payments_read_access/run.sh.
-- Rollback: sql/rollback/zella_payments_read_access_rollback.sql (reopens the original access).
begin;
set local search_path = pg_catalog, public;

do $$
declare p record;
begin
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
  end if;

  -- Check effective privileges too, including column grants and inherited grants.
  if has_any_column_privilege('authenticated', 'public.payments', 'SELECT')
     or has_any_column_privilege('anon', 'public.payments', 'SELECT')
     or not has_table_privilege('service_role', 'public.payments', 'SELECT') then
    raise exception 'VERSION_MISMATCH: unexpected effective payments read privileges';
  end if;
end $$;

commit;
