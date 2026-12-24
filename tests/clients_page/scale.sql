-- 20,000 clients and 200,000 bookings in one business, 2,000 leads, 6,000 calls, 10,000 texts; made up
set session_replication_role = replica;
insert into public.businesses (id, name, timezone, is_active, onboarding_status, industry_id) values ('5d900000-0000-4000-8000-0000000000c1', 'Large Test Salon', 'America/New_York', true, 'active', (select industry_id from public.industry_modules where slug = 'calls' and is_active limit 1));
insert into auth.users (id, email, email_confirmed_at) values ('5d900000-0000-4000-8000-0000000001c1', 'large@clients.test', now());
insert into public.business_members (business_id, user_id, role, status) values ('5d900000-0000-4000-8000-0000000000c1', '5d900000-0000-4000-8000-0000000001c1', 'owner', 'active');
insert into public.business_modules (business_id, module_id, enabled) select b.id, m.id, true from public.businesses b join public.industry_modules m on m.industry_id = b.industry_id and m.slug = 'calls' where b.id = '5d900000-0000-4000-8000-0000000000c1' on conflict do nothing;
insert into public.staff_members (id, business_id, name) select ('5d900000-0000-4000-8000-0000000002' || lpad(n::text, 2, '0'))::uuid, '5d900000-0000-4000-8000-0000000000c1', 'Staff ' || n from generate_series(1, 9) n;
insert into public.customers (id, business_id, first_name, last_name, phone, email, source, tags, lead_stage, date_of_birth, created_at, converted_at)
select ('5d900000-0000-4000-9000-' || lpad(n::text, 12, '0'))::uuid, '5d900000-0000-4000-8000-0000000000c1', 'First' || n, 'Last' || n % 997, '+1555' || lpad(n::text, 7, '0'), 'p' || n || '@example.com',
       (array['phone', 'website', 'staff', null])[1 + n % 4], case when n % 5 = 0 then array['Color', 'Member'] else '{}' end,
       case when n > 20000 then (array['new', 'contacted', 'qualified', 'lost'])[1 + n % 4] when n % 3 = 0 then 'won' end, date '1980-01-01' + n % 9000, now() - (n % 900) * interval '1 day', case when n <= 20000 and n % 3 = 0 then now() - (n % 800) * interval '1 day' end
  from generate_series(1, 22000) n;
insert into public.appointments (business_id, customer_id, title, status, booking_state, start_time, end_time, staff_id)
select '5d900000-0000-4000-8000-0000000000c1', ('5d900000-0000-4000-9000-' || lpad((1 + n % 20000)::text, 12, '0'))::uuid, 'Cut', case when n % 20 = 0 then 'cancelled' when n % 33 = 0 then 'no_show' else 'completed' end, 'confirmed', s, s + interval '45 minutes',
       ('5d900000-0000-4000-8000-0000000002' || lpad((1 + n % 9)::text, 2, '0'))::uuid
  from generate_series(1, 200000) n cross join lateral (select now() - ((n * 7919) % 1000000) * interval '1 minute' - (n % 700) * interval '1 day' s) t;
update public.appointments set status = 'confirmed', start_time = now() + interval '3 days', end_time = now() + interval '3 days 1 hour' where business_id = '5d900000-0000-4000-8000-0000000000c1' and id in (select id from public.appointments where business_id = '5d900000-0000-4000-8000-0000000000c1' limit 2000);
insert into public.calls (business_id, customer_id, status, direction, started_at, created_at, duration_seconds, summary) select '5d900000-0000-4000-8000-0000000000c1', ('5d900000-0000-4000-9000-' || lpad((16001 + n)::text, 12, '0'))::uuid, 'completed', 'inbound', now() - n * interval '9 minutes', now() - n * interval '9 minutes', 60, 'Asked about prices.' from generate_series(1, 5999) n;
insert into public.conversations (id, business_id, customer_id, channel, status, last_message_at) select ('5d900000-0000-4000-a000-' || lpad(n::text, 12, '0'))::uuid, '5d900000-0000-4000-8000-0000000000c1', ('5d900000-0000-4000-9000-' || lpad((20000 + n)::text, 12, '0'))::uuid, 'sms', 'open', now() from generate_series(1, 2000) n;
insert into public.conversation_messages (conversation_id, business_id, sender_type, message_type, content, created_at) select ('5d900000-0000-4000-a000-' || lpad((1 + n % 2000)::text, 12, '0'))::uuid, '5d900000-0000-4000-8000-0000000000c1', case when n % 2 = 0 then 'customer' else 'agent' end, 'text', 'Hello ' || n, now() - n * interval '3 minutes' from generate_series(1, 10000) n;
set session_replication_role = origin;
vacuum analyze public.customers; vacuum analyze public.appointments; analyze public.conversations; analyze public.conversation_messages; analyze public.calls;
