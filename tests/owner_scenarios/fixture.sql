-- Test data for tests/owner_scenarios/reminders_run.sh (isolated copy only; fake data, SEC-4). Two salons the owner's notes
-- name: one in New York, one in Los Angeles, each open all day every day, each with two stylists (Kim and Lee), one
-- styling chair (a resource that takes one booking at a time), one customer with no time zone of their own (so the
-- business's is used), and text reminders on at 24 and 2 hours. Every booking in the test is made by a new caller
-- (customer), as in real life: one customer booking a dozen times a day is held by the spam check (booking_limit).
\set ON_ERROR_STOP 1
reset role;
insert into public.businesses (id, name, industry_id, timezone, is_active, onboarding_status)
select v.id::uuid, v.name, i.id, v.tz, true, 'active'
  from (values
    ('e1000000-0000-0000-0000-000000000001', 'Owner Notes New York Salon',    'America/New_York'),
    ('e1000000-0000-0000-0000-000000000002', 'Owner Notes Los Angeles Salon', 'America/Los_Angeles')
  ) v(id, name, tz), public.industries i where i.slug = 'beauty-salon';
-- open 00:00-23:59 local every day, so every test time is inside opening hours
insert into public.business_hours (business_id, weekday, opens, closes)
select ('e1000000-0000-0000-0000-00000000000' || n)::uuid, d, '00:00', '23:59' from generate_series(1, 2) n, generate_series(0, 6) d;
-- stylists: e2..n1 = Kim, e2..n2 = Lee (n = business digit)
insert into public.staff_members (id, business_id, name, is_active, working_hours)
select ('e2000000-0000-0000-0000-0000000000' || n || s)::uuid, ('e1000000-0000-0000-0000-00000000000' || n)::uuid,
       case s when 1 then 'Kim' else 'Lee' end, true, '{}'::jsonb
  from generate_series(1, 2) n, generate_series(1, 2) s;
-- one styling chair per business, one booking at a time
insert into public.resources (id, business_id, name, kind, capacity)
select ('e3000000-0000-0000-0000-00000000000' || n)::uuid, ('e1000000-0000-0000-0000-00000000000' || n)::uuid, 'Chair 1', 'chair', 1
  from generate_series(1, 2) n;
-- a fresh fake phone number for each new caller (+1 555 555 0100 and up), safe under concurrent sessions
create schema if not exists owner_test;
create sequence if not exists owner_test.phone start 100;
-- reminders on, by text, at 24 and 2 hours (the beauty salon industry default)
insert into public.automations (business_id, name, trigger_type, status, trigger_config)
select ('e1000000-0000-0000-0000-00000000000' || n)::uuid, 'Appointment reminders', 'appointment_reminder', 'active', '{"hours_before": [24, 2], "channel": "sms"}'
  from generate_series(1, 2) n;
