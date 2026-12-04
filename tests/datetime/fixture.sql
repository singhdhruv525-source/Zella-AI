-- Test data for tests/datetime/run.sh (isolated copy only; fake data, SEC-4).
--   1 New York, 2 Chicago, 3 Los Angeles, 4 Phoenix (no daylight saving), 5 Honolulu (no daylight saving; the UTC
--   date turns at 14:00 local): no opening hours set
--   6 New York locksmith, open 24/7 (every day 00:00-23:59)
--   7 Chicago bar, open every day 18:00 to 02:00 the next morning (set by run.sh once overnight hours are allowed)
-- Customers d2..n1 have no zone of their own; d2..n2 live in Los Angeles (New York for business 3).
\set ON_ERROR_STOP 1
reset role;
insert into public.businesses (id, name, industry_id, timezone, is_active, onboarding_status)
select v.id::uuid, v.name, i.id, v.tz, true, 'active'
  from (values
    ('d1000000-0000-0000-0000-000000000001', 'DT New York Dental',   'America/New_York'),
    ('d1000000-0000-0000-0000-000000000002', 'DT Chicago Salon',     'America/Chicago'),
    ('d1000000-0000-0000-0000-000000000003', 'DT Los Angeles Salon', 'America/Los_Angeles'),
    ('d1000000-0000-0000-0000-000000000004', 'DT Phoenix Salon',     'America/Phoenix'),
    ('d1000000-0000-0000-0000-000000000005', 'DT Honolulu Salon',    'Pacific/Honolulu'),
    ('d1000000-0000-0000-0000-000000000006', 'DT New York 24/7',     'America/New_York'),
    ('d1000000-0000-0000-0000-000000000007', 'DT Chicago Bar',       'America/Chicago')
  ) v(id, name, tz), public.industries i where i.slug = 'beauty-salon';
insert into public.business_hours (business_id, weekday, opens, closes)
select 'd1000000-0000-0000-0000-000000000006', d, time '00:00', time '23:59' from generate_series(0, 6) d;
insert into public.customers (id, business_id, first_name, phone, email, timezone)
select ('d2000000-0000-0000-0000-0000000000' || n || k)::uuid, ('d1000000-0000-0000-0000-00000000000' || n)::uuid, 'Ana ' || n || k,
       '+155555502' || n || k, 'ana' || n || k || '@example.com',
       case when k = 2 then case when n = 3 then 'America/New_York' else 'America/Los_Angeles' end end
  from generate_series(1, 7) n, generate_series(1, 2) k;
insert into auth.users (id, email, invited_at)
select ('d4000000-0000-0000-0000-00000000000' || n)::uuid, 'dt-owner' || n || '@example.com', now() from generate_series(1, 7) n;
insert into public.business_members (business_id, user_id, role, status)
select ('d1000000-0000-0000-0000-00000000000' || n)::uuid, ('d4000000-0000-0000-0000-00000000000' || n)::uuid, 'owner', 'active' from generate_series(1, 7) n;
