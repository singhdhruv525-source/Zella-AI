-- Undoes sql/zella_payments_read_access.sql exactly: the baseline policy "business members can view payments" (SELECT,
-- to authenticated, is_business_member(business_id)) and the SELECT grant to authenticated come back. No rows change.
-- Safe to run twice: when the policy is already there nothing changes. Run with sql/rollback/run.sh, with the
-- owner's approval (it reopens member reads of payment amounts).
begin;

do $$
begin
  if not exists (
    select 1 from pg_catalog.pg_policies
     where schemaname = 'public' and tablename = 'payments' and policyname = 'business members can view payments'
  ) then
    create policy "business members can view payments" on public.payments as permissive for select to authenticated
      using (public.is_business_member(business_id));
    grant select on table public.payments to authenticated;
  end if;
end $$;

commit;
