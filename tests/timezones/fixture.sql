-- Test data for tests/timezones/run.sh (isolated copy only; fake data, SEC-4). Seven businesses, one per US time zone
-- the owner named, each with text reminders on; customers with and without their own time zone.
\set ON_ERROR_STOP 1
reset role;
insert into public.businesses (id, name, industry_id, timezone, is_active, onboarding_status)
select v.id::uuid, v.name, i.id, v.tz, true, 'active'
  from (values
    ('f1000000-0000-0000-0000-000000000001', 'TZ New York Salon',    'America/New_York'),
    ('f1000000-0000-0000-0000-000000000002', 'TZ Chicago Salon',     'America/Chicago'),
    ('f1000000-0000-0000-0000-000000000003', 'TZ Denver Salon',      'America/Denver'),
    ('f1000000-0000-0000-0000-000000000004', 'TZ Phoenix Salon',     'America/Phoenix'),
    ('f1000000-0000-0000-0000-000000000005', 'TZ Los Angeles Salon', 'America/Los_Angeles'),
    ('f1000000-0000-0000-0000-000000000006', 'TZ Anchorage Salon',   'America/Anchorage'),
    ('f1000000-0000-0000-0000-000000000007', 'TZ Honolulu Salon',    'Pacific/Honolulu')
  ) v(id, name, tz), public.industries i where i.slug = 'beauty-salon';
-- one customer per business, no time zone of their own (so the business's is used)
insert into public.customers (id, business_id, first_name, phone)
select ('f2000000-0000-0000-0000-00000000000' || n)::uuid, ('f1000000-0000-0000-0000-00000000000' || n)::uuid, 'Pat ' || n, '+1555555010' || n
  from generate_series(1, 7) n;
-- reminders on, by text, at 24 and 2 hours (the beauty salon industry default), for every business
insert into public.automations (business_id, name, trigger_type, status, trigger_config)
select ('f1000000-0000-0000-0000-00000000000' || n)::uuid, 'Appointment reminders', 'appointment_reminder', 'active', '{"hours_before": [24, 2], "channel": "sms"}'
  from generate_series(1, 7) n;
