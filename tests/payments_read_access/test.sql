-- Two businesses (TEN-7): business 2's owner must never reach business 1's payments or invoices.
insert into public.businesses (id, name)
values ('b7000000-0000-0000-0000-000000000001', 'Test Payments Co'),
       ('b7000000-0000-0000-0000-000000000002', 'Other Payments Co');
insert into auth.users (id, email) values
  ('a7000000-0000-0000-0000-000000000001', 'viewer@payments.test'),
  ('a7000000-0000-0000-0000-000000000002', 'staff@payments.test'),
  ('a7000000-0000-0000-0000-000000000003', 'owner@payments.test'),
  ('a7000000-0000-0000-0000-000000000004', 'admin@payments.test'),
  ('a7000000-0000-0000-0000-000000000005', 'other-owner@payments.test');
insert into public.business_members (business_id, user_id, role, status)
select 'b7000000-0000-0000-0000-000000000001', id, role, 'active'
from (values ('a7000000-0000-0000-0000-000000000001'::uuid, 'viewer'),
             ('a7000000-0000-0000-0000-000000000002'::uuid, 'staff'),
             ('a7000000-0000-0000-0000-000000000003'::uuid, 'owner')) people(id, role);
insert into public.business_members (business_id, user_id, role, status)
values ('b7000000-0000-0000-0000-000000000002', 'a7000000-0000-0000-0000-000000000005', 'owner', 'active');
update auth.users set invited_at = now() where id = 'a7000000-0000-0000-0000-000000000004';
insert into public.platform_admins (user_id, role)
values ('a7000000-0000-0000-0000-000000000004', 'billing_admin');
insert into public.platform_role_permissions (role, permission)
values ('billing_admin', 'billing.view') on conflict do nothing;

-- Use the server role for the write, as with a real payment event.
set role service_role;
insert into public.payments (business_id, amount, amount_minor, status)
values ('b7000000-0000-0000-0000-000000000001', 42.50, 4250, 'succeeded');
reset role;
insert into public.billing_invoices
  (business_id, stripe_invoice_id, kind, status, total_minor, amount_paid_minor, livemode)
values ('b7000000-0000-0000-0000-000000000001', 'in_test_payments_access', 'renewal', 'paid', 4250, 4250, false);

\ir ../../sql/zella_payments_read_access.sql
\ir ../../sql/zella_payments_read_access.sql

set role authenticated;
do $$
declare person uuid;
begin
  foreach person in array array['a7000000-0000-0000-0000-000000000005'::uuid,
                                'a7000000-0000-0000-0000-000000000001'::uuid,
                                'a7000000-0000-0000-0000-000000000002'::uuid,
                                'a7000000-0000-0000-0000-000000000003'::uuid] loop
    perform set_config('request.jwt.claims', jsonb_build_object('sub', person, 'aal', 'aal2')::text, true);
    begin
      perform amount_minor from public.payments;
      raise exception 'Client % can query payments directly', person;
    exception when insufficient_privilege then
      null;
    end;
  end loop;
  -- Wrong role and wrong business: the viewer, the staff member and another business's owner get no invoices.
  foreach person in array array['a7000000-0000-0000-0000-000000000001'::uuid,
                                'a7000000-0000-0000-0000-000000000002'::uuid,
                                'a7000000-0000-0000-0000-000000000005'::uuid] loop
    perform set_config('request.jwt.claims', jsonb_build_object('sub', person, 'aal', 'aal2')::text, true);
    begin
      perform public.zella_owner_invoices('b7000000-0000-0000-0000-000000000001');
      raise exception 'Person % read another role''s or business''s invoices', person;
    exception when others then
      if sqlerrm <> 'NOT_ALLOWED' then raise; end if;   -- only the stable refusal code passes (DB-12)
    end;
  end loop;
  perform set_config('request.jwt.claims', '{"sub":"a7000000-0000-0000-0000-000000000003","aal":"aal2"}', true);
  -- The active owner, whose supported reader still returns the paid invoice.
  if (public.zella_owner_invoices('b7000000-0000-0000-0000-000000000001') -> 0 ->> 'amount_paid_minor')
     is distinct from '4250' then
    raise exception 'Owner cannot read the paid invoice through the billing reader';
  end if;
  perform set_config('request.jwt.claims', '{"sub":"a7000000-0000-0000-0000-000000000004","aal":"aal2"}', true);
  if (public.zella_admin_invoices('b7000000-0000-0000-0000-000000000001') -> 0 ->> 'amount_paid_minor')
     is distinct from '4250' then
    raise exception 'Billing admin cannot read the paid invoice through the billing reader';
  end if;
end $$;
reset role;
set role service_role;
do $$ begin
  if (select amount_minor from public.payments where business_id = 'b7000000-0000-0000-0000-000000000001')
     is distinct from 4250 then
    raise exception 'Server cannot read the payment';
  end if;
end $$;
reset role;

\ir ../../sql/rollback/zella_payments_read_access_rollback.sql
\ir ../../sql/rollback/zella_payments_read_access_rollback.sql
set role authenticated;
do $$ begin
  perform set_config('request.jwt.claims', '{"sub":"a7000000-0000-0000-0000-000000000001","aal":"aal2"}', true);
  if (select amount_minor from public.payments where business_id = 'b7000000-0000-0000-0000-000000000001')
     is distinct from 4250 then
    raise exception 'Rollback did not restore the original read policy and grant';
  end if;
end $$;
reset role;
\ir ../../sql/zella_payments_read_access.sql
\echo PASS payments table access, owner and admin billing readers, server access and rollback
