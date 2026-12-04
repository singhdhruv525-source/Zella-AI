-- Test data for tests/contact_window/run.sh (isolated copy only; fake data, SEC-4).
--   1 New York, 2 Chicago, 3 Los Angeles: no opening hours set (calls use 08:00-21:00, the 24/7 rule)
--   4 New York, open 24/7 (every day 00:00-23:59)
--   5 New York, open Monday to Friday 10:00-18:00
--   6 and 7: "day" and "night" businesses; run.sh gives them whole-hour zones where it is now day or night
-- Customers: e2..n1 has no zone of its own (the business's is used); e2..n2 lives in another zone (12: Los Angeles,
-- 22: Los Angeles, 32: New York, 42: Los Angeles, 52: Los Angeles); 61, 62, 71, 72 are set by run.sh.
\set ON_ERROR_STOP 1
reset role;
insert into public.businesses (id, name, industry_id, timezone, is_active, onboarding_status)
select v.id::uuid, v.name, i.id, v.tz, true, 'active'
  from (values
    ('e1000000-0000-0000-0000-000000000001', 'CW New York Salon',     'America/New_York'),
    ('e1000000-0000-0000-0000-000000000002', 'CW Chicago Salon',      'America/Chicago'),
    ('e1000000-0000-0000-0000-000000000003', 'CW Los Angeles Salon',  'America/Los_Angeles'),
    ('e1000000-0000-0000-0000-000000000004', 'CW New York 24/7',      'America/New_York'),
    ('e1000000-0000-0000-0000-000000000005', 'CW New York Office',    'America/New_York'),
    ('e1000000-0000-0000-0000-000000000006', 'CW Day Salon',          'America/New_York'),
    ('e1000000-0000-0000-0000-000000000007', 'CW Night Salon',        'America/New_York')
  ) v(id, name, tz), public.industries i where i.slug = 'beauty-salon';
insert into public.business_hours (business_id, weekday, opens, closes)
select 'e1000000-0000-0000-0000-000000000004', d, time '00:00', time '23:59' from generate_series(0, 6) d;
insert into public.business_hours (business_id, weekday, opens, closes)
select 'e1000000-0000-0000-0000-000000000005', d, time '10:00', time '18:00' from generate_series(1, 5) d;
insert into public.customers (id, business_id, first_name, phone, email, timezone)
select ('e2000000-0000-0000-0000-0000000000' || n || k)::uuid, ('e1000000-0000-0000-0000-00000000000' || n)::uuid, 'Pat ' || n || k,
       '+155555501' || n || k, 'pat' || n || k || '@example.com',
       case when k = 2 then case when n = 3 then 'America/New_York' else 'America/Los_Angeles' end end
  from generate_series(1, 7) n, generate_series(1, 2) k;
insert into public.staff_members (id, business_id, name)
select ('e5000000-0000-0000-0000-00000000000' || n)::uuid, ('e1000000-0000-0000-0000-00000000000' || n)::uuid, 'Kim ' || n from generate_series(1, 7) n;
-- the automations these tests exercise, on for every business
insert into public.automations (business_id, name, trigger_type, status, trigger_config)
select ('e1000000-0000-0000-0000-00000000000' || n)::uuid, t.name, t.trigger_type, 'active', t.cfg::jsonb
  from generate_series(1, 7) n, (values
    ('Missed calls', 'missed_call_follow_up', '{"channel": "call", "max_attempts": 2, "retry_delay_minutes": 120, "fallback_sms": true}'),
    ('New leads', 'new_lead_callback', '{"channel": "call", "max_attempts": 2}'),
    ('No-shows', 'no_show_follow_up', '{"channel": "sms", "minutes_after": 15}'),
    ('After the visit', 'post_appointment_follow_up', '{"channel": "sms", "hours_after": 24}'),
    ('Waitlist', 'waitlist_offer', '{"channel": "sms", "offers": 1, "offer_minutes": 30}'),
    ('Quotes', 'quote_follow_up', '{"channel": "sms"}'),
    ('Reactivation', 'lead_reactivation', '{"channel": "sms", "days_inactive": 60}'),
    ('Staff away', 'staff_unavailable', '{"channel": "sms"}')
  ) t(name, trigger_type, cfg);
