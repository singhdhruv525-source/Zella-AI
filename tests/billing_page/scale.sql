-- Many rows for one business (S), for the timing of zella_charges_summary in tests/billing_page/run.sh: 20,000 charges and 30,000 payments, made up
-- (SEC-4), in an isolated test database only (QA-1). Two in five are open, one in five part paid (half of those with a part refund), two in five paid.
\set ON_ERROR_STOP on
set client_min_messages = warning;
set session_replication_role = replica;
insert into public.customer_charges (id, business_id, kind, number, amount_minor, currency, status, due_on, created_at)
select md5('bp-scale-charge-' || i)::uuid, :'S'::uuid, 'invoice', 'INV-' || (1000 + i), 10000, 'USD',
       case when i % 5 < 2 then 'open' when i % 5 = 2 then 'partially_paid' else 'paid' end,
       (now() at time zone 'America/Los_Angeles')::date - (i % 90), now() - (i % 240) * interval '1 day'
  from generate_series(1, 20000) i;
insert into public.customer_charge_payments (charge_id, business_id, kind, amount_minor, method, source, created_at)
select md5('bp-scale-charge-' || i)::uuid, :'S'::uuid, 'payment', 5000, 'cash', 'manual', now() - (i % 200) * interval '1 day' from generate_series(1, 20000) i where i % 5 = 2
union all
select md5('bp-scale-charge-' || i)::uuid, :'S'::uuid, 'refund', 1000, 'cash', 'manual', now() - (i % 200) * interval '1 day' from generate_series(1, 20000) i where i % 10 = 2
union all
select md5('bp-scale-charge-' || i)::uuid, :'S'::uuid, 'payment', case k when 1 then 3334 else 3333 end, (array['cash', 'card_terminal', 'bank_transfer'])[k], 'manual', now() - ((i + k) % 200) * interval '1 day'
  from generate_series(1, 20000) i cross join generate_series(1, 3) k where i % 5 > 2;
set session_replication_role = origin;
analyze public.customer_charges;
analyze public.customer_charge_payments;
select (select count(*) from public.customer_charges where business_id = :'S') || ' charges, ' || (select count(*) from public.customer_charge_payments where business_id = :'S') || ' payments';
