-- Roll back zella_payments_read_access.sql. This restores the former membership-based read access.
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
