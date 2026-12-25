-- Made up people, businesses, usage, invoices and charges for tests/billing_page/run.sh (SEC-4): an isolated test database only (QA-1).
-- Variables: Z (id prefix), U (user id prefix). A: Maple (America/Los_Angeles, USD), B: Banyan (Asia/Kolkata, INR), C: Cedar (nothing at all), S: Sequoia (scale.sql).
-- People: 01 A's owner, 02 Admin (has a second step), 03 manager, 04 staff, 05 viewer, 06 left, 07 Zella Voice admin who reads billing, 08 C's owner,
-- 09 B's owner (has a second step), 10 Zella Voice admin who doesn't read billing, 11 S's owner.
\set ON_ERROR_STOP on
set client_min_messages = warning;
select :'Z' || 'a1' as "A", :'Z' || 'b1' as "B", :'Z' || 'c1' as "C", :'Z' || 'd1' as "S" \gset
select (now() at time zone 'America/Los_Angeles')::date as "TA", (now() at time zone 'Asia/Kolkata')::date as "TB" \gset
create schema if not exists zbp;
-- a moment on a business's own clock
create or replace function zbp.at(p_day date, p_time time, p_zone text) returns timestamptz language sql immutable as $$ select (p_day + p_time) at time zone p_zone $$;

set session_replication_role = replica;
insert into auth.users (id, email, email_confirmed_at) select (:'U' || lpad(n::text, 2, '0'))::uuid, 'p' || n || '@billing.test', now() from generate_series(1, 11) n;
insert into auth.mfa_factors (user_id, friendly_name, factor_type, status) values ((:'U' || '02')::uuid, 'Test code', 'totp', 'verified'), ((:'U' || '09')::uuid, 'Test code', 'totp', 'verified');
insert into public.businesses (id, name, timezone, is_active, onboarding_status, country) values
  (:'A', 'Maple Test Salon', 'America/Los_Angeles', true, 'active', 'US'), (:'B', 'Banyan Test Clinic', 'Asia/Kolkata', true, 'active', 'IN'),
  (:'C', 'Cedar Test Studio', 'America/New_York', true, 'active', 'US'), (:'S', 'Sequoia Test Garage', 'America/Los_Angeles', true, 'active', 'US');
insert into public.business_members (business_id, user_id, role, status) values
  (:'A', (:'U' || '01')::uuid, 'owner', 'active'), (:'A', (:'U' || '02')::uuid, 'admin', 'active'), (:'A', (:'U' || '03')::uuid, 'manager', 'active'),
  (:'A', (:'U' || '04')::uuid, 'staff', 'active'), (:'A', (:'U' || '05')::uuid, 'viewer', 'active'), (:'A', (:'U' || '06')::uuid, 'staff', 'suspended'),
  (:'C', (:'U' || '08')::uuid, 'owner', 'active'), (:'B', (:'U' || '09')::uuid, 'owner', 'active'), (:'S', (:'U' || '11')::uuid, 'owner', 'active');
insert into public.platform_admins (user_id, role, is_active) values ((:'U' || '07')::uuid, 'billing_admin', true), ((:'U' || '10')::uuid, 'security_admin', true);
delete from public.platform_role_permissions where role in ('billing_admin', 'security_admin');
insert into public.platform_role_permissions (role, permission) values ('billing_admin', 'billing.view');
insert into public.customers (id, business_id, first_name, last_name, phone, email) values ((:'Z' || 'e1')::uuid, :'A', 'Ana', 'Example', '+15555550131', 'ana@example.test');
insert into public.locations (id, business_id, name) values ((:'Z' || 'e2')::uuid, :'A', 'Main Street');

-- plans and the month each business is in. A's began at 11:30 PM nine days ago on its own clock, B's at 12:15 AM four days ago on its own
insert into public.business_plans (id, business_id, version, tier, billing_interval, price_cents, minutes, texts, emails, team_seats, phone_numbers, locations, languages,
    overage_cents_per_minute, effective_from, idempotency_key, values_hash) values
  ((:'Z' || '01')::uuid, :'A', 1, 'nova', 'monthly', 49900, 30, 100, 50, 5, 1, 1, '{en}', 35, now() - interval '90 days', 'billing-page-plan-a1', 'test'),
  ((:'Z' || '02')::uuid, :'A', 2, 'apex', 'monthly', 79900, 60, 200, 100, 5, 1, 1, '{en}', 35, now() + interval '300 days', 'billing-page-plan-a2', 'test'),
  ((:'Z' || '03')::uuid, :'B', 1, 'core', 'monthly', 29900, 20, 50, 50, 3, 1, 1, '{en}', 35, now() - interval '90 days', 'billing-page-plan-b1', 'test');
insert into public.subscriptions (business_id, status, billing_interval, provider, current_period_start, current_period_end) values
  (:'A', 'active', 'monthly', 'stripe', zbp.at(:'TA'::date - 9, '23:30', 'America/Los_Angeles'), zbp.at(:'TA'::date + 21, '23:30', 'America/Los_Angeles')),
  (:'B', 'active', 'monthly', 'stripe', zbp.at(:'TB'::date - 4, '00:15', 'Asia/Kolkata'), zbp.at(:'TB'::date + 26, '00:15', 'Asia/Kolkata'));
set session_replication_role = origin;

-- usage, through the one function that records it (the balances and the ledger move together, as in production)
select public.zella_billing_open_period(:'A', now()) is not null as a, public.zella_billing_open_period(:'B', now()) is not null as b \gset per_
select public.zella_usage_consume(:'A', 'minutes', 12.5, 'bp-call-a-0001', 'call', (:'Z' || 'f1')::uuid, null, zbp.at(:'TA'::date - 9, '23:45', 'America/Los_Angeles')) ->> 'result' as r1,
       public.zella_usage_consume(:'A', 'minutes', 10, 'bp-call-a-0002', 'call', (:'Z' || 'f2')::uuid, null, zbp.at(:'TA'::date - 2, '23:30', 'America/Los_Angeles')) ->> 'result' as r2,
       public.zella_usage_consume(:'A', 'minutes', 20, 'bp-call-a-0003', 'call', (:'Z' || 'f3')::uuid, null, zbp.at(:'TA'::date - 1, '00:30', 'America/Los_Angeles')) ->> 'result' as r3 \gset
select public.zella_usage_release(:'A', 'minutes', 2, 'bp-call-a-0003-back', 'call', (:'Z' || 'f3')::uuid) ->> 'result' as r4,   -- two minutes of yesterday's call given back today
       public.zella_usage_consume(:'A', 'texts', 40, 'bp-sms-a-0001', 'sms', (:'Z' || 'f4')::uuid, 'routine', zbp.at(:'TA'::date - 3, '12:00', 'America/Los_Angeles')) ->> 'result' as r5,
       public.zella_usage_consume(:'A', 'texts', 70, 'bp-sms-a-0002', 'sms', (:'Z' || 'f5')::uuid, 'appointment', zbp.at(:'TA'::date - 1, '18:00', 'America/Los_Angeles')) ->> 'result' as r6,
       public.zella_usage_consume(:'A', 'emails', 31, 'bp-email-a-0001', 'email', (:'Z' || 'f6')::uuid, 'routine', zbp.at(:'TA'::date - 1, '09:00', 'America/Los_Angeles')) ->> 'result' as r7,
       -- the same moment as A's second call: another day on B's clock
       public.zella_usage_consume(:'B', 'minutes', 7, 'bp-call-b-0001', 'call', (:'Z' || 'f7')::uuid, null, zbp.at(:'TA'::date - 2, '23:30', 'America/Los_Angeles')) ->> 'result' as r8 \gset
select :'r1' || :'r2' || :'r3' || :'r4' || :'r5' || :'r6' || :'r7' || :'r8' = 'recordedrecordedrecordedreleasedrecordedrecordedrecordedrecorded' as usage_ok \gset
\if :usage_ok
\else
  do $$ begin raise exception 'USAGE_NOT_RECORDED'; end $$;
\endif

-- what Zella Voice billed. Prices are known through billing_stripe_links only
set session_replication_role = replica;
select current_period_start as "PA" from public.subscriptions where business_id = :'A' \gset
select current_period_start as "PB" from public.subscriptions where business_id = :'B' \gset
insert into public.billing_checkout_addons (id, checkout_id, business_id, pack_code, resource, quantity, price_cents) values ((:'Z' || 'e3')::uuid, (:'Z' || 'e4')::uuid, :'A', 'minutes_100', 'minutes', 100, 3000);
insert into public.billing_stripe_links (stripe_id, kind, business_id, livemode, local_kind, local_id, expected_amount_minor) values
  ('price_bpA_plan', 'price', :'A', false, 'plan_price', (:'Z' || '01')::uuid, 49900), ('price_bpA_apex', 'price', :'A', false, 'plan_price', (:'Z' || '02')::uuid, 79900),
  ('price_bpA_addon', 'price', :'A', false, 'plan_addon_price', null, 3400), ('price_bpA_pack', 'price', :'A', false, 'addon_price', (:'Z' || 'e3')::uuid, 3000),
  ('price_bpA_extra', 'price', :'A', false, 'extra_phone_number_price', null, 1500), ('price_bpB_plan', 'price', :'B', false, 'plan_price', (:'Z' || '03')::uuid, 29900);
insert into public.billing_extra_lines (business_id, kind, location_id, catalog_version, price_cents, status, reason, requested_by, requested_as, stripe_price, activated_at, stripe_invoice_id)
values (:'A', 'extra_phone_number', (:'Z' || 'e2')::uuid, 'v11', 1500, 'active', 'Test line', (:'U' || '01')::uuid, 'business_owner', 'price_bpA_extra', now(), 'in_bpA_8');
insert into public.billing_invoices (business_id, stripe_invoice_id, kind, status, number, total_minor, amount_due_minor, amount_paid_minor, lines, livemode, stripe_created_at) values
  -- in A's month: the plan with an add on, paid
  (:'A', 'in_bpA_1', 'renewal', 'paid', 'ZV-0002', 53300, 0, 53300, '[{"amount": 49900, "description": "Plan", "price": "price_bpA_plan"}, {"amount": 3400, "description": "Add on", "price": "price_bpA_addon"}]', false, :'PA'::timestamptz + interval '1 hour'),
  -- before it: the first bill, with the setup fee and a pack
  (:'A', 'in_bpA_2', 'first', 'paid', 'ZV-0001', 62800, 0, 62800, '[{"amount": 49900, "price": "price_bpA_plan"}, {"amount": 9900, "description": "Setup fee", "kind": "setup_fee"}, {"amount": 3000, "price": "price_bpA_pack"}]', false, :'PA'::timestamptz - interval '30 days'),
  -- in A's month, not paid: its only line carries a Price that is another business's, so it is nobody's plan here
  (:'A', 'in_bpA_3', 'other', 'payment_failed', 'ZV-0003', 1500, 1500, 0, '[{"amount": 1500, "price": "price_bpB_plan"}]', false, :'PA'::timestamptz + interval '2 days'),
  -- in A's month, void: listed, never counted
  (:'A', 'in_bpA_4', 'renewal', 'void', 'ZV-0004', 49900, 0, 0, '[{"amount": 49900, "price": "price_bpA_plan"}]', false, :'PA'::timestamptz + interval '3 hours'),
  -- a draft: not listed, not counted
  (:'A', 'in_bpA_5', 'renewal', 'draft', null, 77700, 77700, 0, '[{"amount": 77700, "price": "price_bpA_plan"}]', false, :'PA'::timestamptz + interval '4 hours'),
  -- before it, with no lines kept
  (:'A', 'in_bpA_7', 'final', 'paid', 'ZV-0000', 1100, 0, 1100, '[]', false, :'PA'::timestamptz - interval '60 days'),
  -- in A's month: an extra number
  (:'A', 'in_bpA_8', 'other', 'paid', 'ZV-0005', 1500, 0, 1500, '[{"amount": 1500, "price": "price_bpA_extra"}]', false, :'PA'::timestamptz + interval '5 hours'),
  (:'B', 'in_bpB_1', 'renewal', 'paid', 'ZV-0001', 29900, 0, 29900, '[{"amount": 29900, "price": "price_bpB_plan"}]', false, :'PB'::timestamptz + interval '1 hour');
-- packs: only one the owner or an automatic reload paid for in this month is a charge on the card
insert into public.pack_purchases (business_id, pack_code, resource, quantity, price_cents, status, source, reason, period_id, idempotency_key, purchased_at, settled_at)
select x.b, x.code, x.res, x.qty, x.price, x.status, x.source, 'Test pack', (select id from public.billing_periods p where p.business_id = x.b), x.key, x.at, case when x.status = 'granted' then x.at end
  from (values (:'A'::uuid, 'minutes_100', 'minutes', 100, 3000::bigint, 'granted', 'owner_purchase', 'bp-pack-a-0001', :'PA'::timestamptz + interval '6 hours'),
               (:'A'::uuid, 'texts_500', 'texts', 500, 1800::bigint, 'granted', 'auto_reload', 'bp-pack-a-0002', :'PA'::timestamptz - interval '1 day'),   -- the month before
               (:'A'::uuid, 'texts_500', 'texts', 500, 1800::bigint, 'granted', 'admin_grant', 'bp-pack-a-0003', :'PA'::timestamptz + interval '7 hours'),  -- given, not charged
               (:'A'::uuid, 'texts_500', 'texts', 500, 1800::bigint, 'pending', 'owner_purchase', 'bp-pack-a-0004', :'PA'::timestamptz + interval '8 hours'), -- not paid yet
               (:'A'::uuid, 'minutes_100', 'minutes', 100, 3000::bigint, 'granted', 'checkout_addon', 'bp-pack-a-0005', :'PA'::timestamptz + interval '9 hours'), -- an invoice's line
               (:'B'::uuid, 'texts_500', 'texts', 500, 1800::bigint, 'granted', 'owner_purchase', 'bp-pack-b-0001', :'PB'::timestamptz + interval '6 hours')) x(b, code, res, qty, price, status, source, key, at);

-- the business's own customer charges. M: the first day of this month on the business's clock
select date_trunc('month', :'TA'::date)::date as "MA", date_trunc('month', :'TB'::date)::date as "MB" \gset
insert into public.customer_charges (id, business_id, kind, number, description, amount_minor, currency, status, customer_id, due_on) values
  ((:'Z' || '11')::uuid, :'A', 'invoice', 'INV-1001', 'Color', 10000, 'USD', 'open', (:'Z' || 'e1')::uuid, :'TA'::date - 40),
  ((:'Z' || '12')::uuid, :'A', 'invoice', 'INV-1002', 'Cut', 8000, 'USD', 'open', null, :'TA'::date - 3),
  ((:'Z' || '13')::uuid, :'A', 'deposit', 'D-1001', 'Deposit', 5000, 'USD', 'open', null, null),
  ((:'Z' || '14')::uuid, :'A', 'no_show_fee', 'F-1001', 'Missed visit', 2500, 'USD', 'open', null, :'TA'::date - 8),
  ((:'Z' || '15')::uuid, :'A', 'invoice', 'INV-1003', 'Due today', 1200, 'USD', 'open', null, :'TA'::date),
  ((:'Z' || '16')::uuid, :'A', 'invoice', 'INV-1004', 'A week late', 700, 'USD', 'open', null, :'TA'::date - 7),
  ((:'Z' || '17')::uuid, :'A', 'invoice', 'INV-1005', 'Thirty days late', 300, 'USD', 'open', null, :'TA'::date - 30),
  ((:'Z' || '18')::uuid, :'A', 'invoice', 'INV-1006', 'Thirty one days late', 100, 'USD', 'open', null, :'TA'::date - 31),
  ((:'Z' || '19')::uuid, :'A', 'gift_card', 'GC-1001', 'Gift card not sold yet', 20000, 'USD', 'open', null, :'TA'::date - 50),
  ((:'Z' || '20')::uuid, :'A', 'gift_card', 'GC-1002', 'Gift card', 6000, 'USD', 'open', null, null),
  ((:'Z' || '21')::uuid, :'A', 'estimate', 'E-1001', 'Estimate', 30000, 'USD', 'proposed', null, null),
  ((:'Z' || '22')::uuid, :'A', 'estimate', 'E-1002', 'Estimate', 7000, 'USD', 'accepted', null, null),
  ((:'Z' || '23')::uuid, :'A', 'estimate', 'E-1003', 'Estimate', 900, 'USD', 'declined', null, null),
  ((:'Z' || '24')::uuid, :'A', 'estimate', 'E-1004', 'Estimate', 4100, 'USD', 'proposed', null, :'TA'::date - 9),
  ((:'Z' || '25')::uuid, :'A', 'invoice', 'INV-1007', 'Void', 9999, 'USD', 'void', null, :'TA'::date - 60),
  ((:'Z' || '26')::uuid, :'A', 'invoice', 'INV-1008', 'Paid and refunded', 4000, 'USD', 'open', null, :'TA'::date - 20),
  ((:'Z' || '27')::uuid, :'A', 'invoice', 'INV-1009', 'Paid, part refunded', 9000, 'USD', 'open', null, :'TA'::date - 10),
  ((:'Z' || '28')::uuid, :'A', 'invoice', 'INV-1010', 'Four months ago', 6000, 'USD', 'open', null, null),
  ((:'Z' || '29')::uuid, :'A', 'invoice', 'INV-1011', 'Six months ago', 5500, 'USD', 'open', null, null),
  ((:'Z' || '30')::uuid, :'A', 'invoice', 'INV-1012', 'In euros', 7700, 'EUR', 'open', null, :'TA'::date - 5),
  ((:'Z' || '31')::uuid, :'A', 'invoice', 'INV-1013', 'Paid this month', 2200, 'USD', 'open', null, null),
  ((:'Z' || '32')::uuid, :'A', 'invoice', 'INV-1014', 'Paid with a gift card', 1500, 'USD', 'open', null, null),
  ((:'Z' || '41')::uuid, :'B', 'invoice', 'INV-1001', 'Consultation', 111100, 'INR', 'open', null, :'TB'::date - 2);
insert into public.customer_charge_payments (charge_id, business_id, kind, amount_minor, method, source, created_at) values
  ((:'Z' || '12')::uuid, :'A', 'payment', 3000, 'cash', 'manual', zbp.at(:'MA', '00:30', 'America/Los_Angeles')),
  -- 11:30 PM on the last day of last month, on A's clock: last month's (in UTC it is already this month)
  ((:'Z' || '20')::uuid, :'A', 'payment', 6000, 'card_terminal', 'manual', zbp.at(:'MA'::date - 1, '23:30', 'America/Los_Angeles')),
  ((:'Z' || '20')::uuid, :'A', 'redemption', 2500, 'gift_card', 'manual', zbp.at(:'MA', '00:40', 'America/Los_Angeles')),
  ((:'Z' || '26')::uuid, :'A', 'payment', 4000, 'bank_transfer', 'manual', zbp.at(:'MA', '01:00', 'America/Los_Angeles')),
  ((:'Z' || '26')::uuid, :'A', 'refund', 4000, 'bank_transfer', 'manual', zbp.at(:'MA', '02:00', 'America/Los_Angeles')),
  ((:'Z' || '27')::uuid, :'A', 'payment', 9000, 'card_terminal', 'manual', zbp.at(:'MA'::date - 10, '12:00', 'America/Los_Angeles')),
  ((:'Z' || '27')::uuid, :'A', 'refund', 2000, 'cash', 'manual', zbp.at(:'MA', '03:00', 'America/Los_Angeles')),
  ((:'Z' || '28')::uuid, :'A', 'payment', 6000, 'check', 'manual', zbp.at((:'MA'::date - interval '4 months')::date + 5, '12:00', 'America/Los_Angeles')),
  ((:'Z' || '29')::uuid, :'A', 'payment', 5500, 'cash', 'manual', zbp.at((:'MA'::date - interval '6 months')::date + 5, '12:00', 'America/Los_Angeles')),
  ((:'Z' || '31')::uuid, :'A', 'payment', 2200, 'other', 'manual', zbp.at(:'MA', '00:50', 'America/Los_Angeles')),
  -- an invoice paid with a gift card: the card's sale was the money in, so this is not received again (and is no slice of "Paid by")
  ((:'Z' || '32')::uuid, :'A', 'payment', 1500, 'gift_card', 'manual', zbp.at(:'MA', '00:55', 'America/Los_Angeles')),
  -- half past midnight on the first of this month, on B's clock: this month's (in UTC it is still last month)
  ((:'Z' || '41')::uuid, :'B', 'payment', 1100, 'other', 'manual', zbp.at(:'MB', '00:30', 'Asia/Kolkata'));
set session_replication_role = origin;
-- each charge's status from its payments, by the function that always sets it
select count(public.zella_charge_refresh_status(id)) from public.customer_charges where business_id in (:'A', :'B') \gset n_
