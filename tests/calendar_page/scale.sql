-- 200,000 bookings of five years in one business with 30 people, 60 requests, 300 waiting, 3,000 blocked times; made up
set session_replication_role = replica;
insert into public.businesses (id, name, timezone, is_active, onboarding_status) values ('6c900000-0000-4000-8000-0000000000e1', 'Large Test Salon', 'America/New_York', true, 'active');
insert into auth.users (id, email, email_confirmed_at) values ('6c900000-0000-4000-8000-0000000001e1', 'large@calendar.test', now());
insert into public.business_members (business_id, user_id, role, status) values ('6c900000-0000-4000-8000-0000000000e1', '6c900000-0000-4000-8000-0000000001e1', 'owner', 'active');
insert into public.business_hours (business_id, weekday, opens, closes) select '6c900000-0000-4000-8000-0000000000e1', d, '08:00', '20:00' from generate_series(0, 6) d;
insert into public.staff_members (id, business_id, name, is_active, sort_order, working_hours) select ('6c900000-0000-4000-9000-0000000000' || lpad(n::text, 2, '0'))::uuid, '6c900000-0000-4000-8000-0000000000e1', 'Staff ' || n, true, n,
  case when n % 2 = 0 then (select jsonb_object_agg(d, '{"on": true, "start": "09:00", "end": "17:00", "break_start": "12:00", "break_end": "12:45"}'::jsonb) from unnest(array['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun']) d) else '{}' end from generate_series(1, 30) n;
insert into public.customers (id, business_id, first_name, last_name, phone) select ('6c900000-0000-4000-a000-' || lpad(n::text, 12, '0'))::uuid, '6c900000-0000-4000-8000-0000000000e1', 'First' || n, 'Last', '+1212' || lpad(n::text, 7, '0') from generate_series(1, 5000) n;
insert into public.appointments (business_id, customer_id, title, status, booking_state, start_time, end_time, staff_id)
select '6c900000-0000-4000-8000-0000000000e1', ('6c900000-0000-4000-a000-' || lpad((1 + n % 5000)::text, 12, '0'))::uuid, 'Cut', case when n % 20 = 0 then 'cancelled' when n % 3 = 0 then 'completed' else 'confirmed' end, 'confirmed', s, s + interval '45 minutes',
       ('6c900000-0000-4000-9000-0000000000' || lpad((1 + n % 30)::text, 2, '0'))::uuid
  from generate_series(1, 200000) n cross join lateral (select date_trunc('day', now()) + interval '45 days' - (n / 120) * interval '1 day' + interval '13 hours' + (n % 40) * interval '15 minutes' s) t;
insert into public.appointments (business_id, customer_id, title, status, booking_state, start_time, end_time) select '6c900000-0000-4000-8000-0000000000e1', ('6c900000-0000-4000-a000-' || lpad(n::text, 12, '0'))::uuid, 'Asked', 'scheduled', 'requested', date_trunc('hour', now()) + n * interval '9 hours', date_trunc('hour', now()) + n * interval '9 hours' + interval '1 hour' from generate_series(1, 60) n;
insert into public.waitlist_entries (business_id, customer_id, title, duration_minutes, status, created_at) select '6c900000-0000-4000-8000-0000000000e1', ('6c900000-0000-4000-a000-' || lpad(n::text, 12, '0'))::uuid, 'Cut', 60, 'waiting', now() - n * interval '1 hour' from generate_series(1, 300) n;
insert into public.blocked_times (business_id, title, start_time, end_time, staff_id) select '6c900000-0000-4000-8000-0000000000e1', 'Meeting', now() + (n - 2000) * interval '1 hour', now() + (n - 2000) * interval '1 hour' + interval '30 minutes', ('6c900000-0000-4000-9000-0000000000' || lpad((1 + n % 30)::text, 2, '0'))::uuid from generate_series(1, 3000) n;
set session_replication_role = origin;
vacuum analyze public.appointments; analyze public.customers; analyze public.blocked_times; analyze public.waitlist_entries;
