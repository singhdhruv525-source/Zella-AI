-- Date and time zone browser checks: test people and businesses (isolated database zdt_ui only; fake data, SEC-4).
-- The checks run the page clock at 2027-03-15 00:30Z: Sunday 14 Mar 20:30 EDT in New York, 17:30 PDT in Los Angeles,
-- 19:30 CDT in Chicago, 17:30 MST in Phoenix, 14:30 HST in Honolulu.
begin;
insert into auth.users (id, email, email_confirmed_at, invited_at) values
 ('c0000000-0000-0000-0000-000000000001', 'owner-ny@dt.test', now(), now()),
 ('c0000000-0000-0000-0000-000000000002', 'owner-la@dt.test', now(), now()),
 ('c0000000-0000-0000-0000-000000000003', 'owner-chi@dt.test', now(), now());
insert into public.businesses (id, name, industry_id, timezone, email, phone, city, state, country, onboarding_status, is_active, business_size)
select v.id::uuid, v.name, i.id, v.tz, v.email, v.phone, v.city, v.st, 'US', 'active', true, 'small'
  from (values
    ('c1000000-0000-0000-0000-000000000001', 'Bright Smile Dental', 'dental', 'America/New_York', 'front@smile.test', '+15555550111', 'Boston', 'MA'),
    ('c1000000-0000-0000-0000-000000000002', 'Sunset Salon', 'beauty-salon', 'America/Los_Angeles', 'hi@sunset.test', '+15555550112', 'Los Angeles', 'CA'),
    ('c1000000-0000-0000-0000-000000000003', 'Lakeside Salon', 'beauty-salon', 'America/Chicago', 'hi@lakeside.test', '+15555550113', 'Chicago', 'IL')
  ) v(id, name, slug, tz, email, phone, city, st) join public.industries i on i.slug = v.slug;
insert into public.business_members (business_id, user_id, role, status) values
 ('c1000000-0000-0000-0000-000000000001', 'c0000000-0000-0000-0000-000000000001', 'owner', 'active'),
 ('c1000000-0000-0000-0000-000000000002', 'c0000000-0000-0000-0000-000000000002', 'owner', 'active'),
 ('c1000000-0000-0000-0000-000000000003', 'c0000000-0000-0000-0000-000000000003', 'owner', 'active');
insert into public.customers (id, business_id, first_name, last_name, phone, email)
select ('c2000000-0000-0000-0000-00000000000' || n)::uuid, ('c1000000-0000-0000-0000-00000000000' || n)::uuid, 'Ana', 'Rivera', '+1555555020' || n, 'ana' || n || '@example.com'
  from generate_series(1, 3) n;
-- appointments: 21:00 local on Sunday 14 Mar (today on the business's clock) and 09:00 on Monday 15 Mar (tomorrow)
insert into public.appointments (business_id, customer_id, title, start_time, end_time, status)
select ('c1000000-0000-0000-0000-00000000000' || n)::uuid, ('c2000000-0000-0000-0000-00000000000' || n)::uuid, t.title,
       t.local::timestamp at time zone tz.z, (t.local::timestamp + interval '30 minutes') at time zone tz.z, 'scheduled'
  from generate_series(1, 3) n
  join (values (1, 'America/New_York'), (2, 'America/Los_Angeles'), (3, 'America/Chicago')) tz(i, z) on tz.i = n,
       (values ('Evening check', '2027-03-14 21:00'), ('Morning cleaning', '2027-03-15 09:00')) t(title, local);
commit;
