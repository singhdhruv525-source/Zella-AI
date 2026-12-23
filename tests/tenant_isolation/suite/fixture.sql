-- Three business suite fixture (TEN-15, ARCHITECTURE §6.12): Businesses A, B and C, each with an owner, an admin, a
-- manager, a staff member and a viewer, one customer, one call, one appointment and one number. Fake values only
-- (SEC-4). Loaded inside each test's transaction; every test rolls back.
-- IDs: businesses 7e000000-0000-4000-8000-00000000000{a,b,c}; users ...0000{a,b,c}{1..5} (1 owner, 2 admin,
-- 3 manager, 4 staff, 5 viewer); customers ...00000c{a,b,c}; calls ...0001c{a,b,c}; appointments ...0002c{a,b,c}.
insert into public.industries (id, name, slug) values ('7e000000-0000-4000-8000-000000000001', 'Tenant suite industry', 'zti-suite') on conflict do nothing;
-- launched where the launch gate exists: since zella_industry_launch_gate a business can't be made in an industry that
-- isn't (INDUSTRY_NOT_LAUNCHED); a copy from before the gate has no launch_state yet
do $zti$ begin
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'industries' and column_name = 'launch_state') then
    execute $q$update public.industries set launch_state = 'launched' where id = '7e000000-0000-4000-8000-000000000001'$q$;
  end if;
end $zti$;
insert into auth.users (id, email, email_confirmed_at)
select ('7e000000-0000-4000-8000-0000000000' || b || r)::uuid, 'user-' || b || r || '@example.com', now()
  from unnest(array['a', 'b', 'c']) b, generate_series(1, 5) r;
insert into public.businesses (id, name, timezone, is_active, onboarding_status, industry_id)
select ('7e000000-0000-4000-8000-00000000000' || b)::uuid, 'Business ' || upper(b), 'UTC', true, 'active', '7e000000-0000-4000-8000-000000000001'
  from unnest(array['a', 'b', 'c']) b;
insert into public.business_members (business_id, user_id, role, status)
select ('7e000000-0000-4000-8000-00000000000' || b)::uuid, ('7e000000-0000-4000-8000-0000000000' || b || r)::uuid,
       (array['owner', 'admin', 'manager', 'staff', 'viewer'])[r], 'active'
  from unnest(array['a', 'b', 'c']) b, generate_series(1, 5) r;
insert into public.customers (id, business_id, first_name, phone)
select ('7e000000-0000-4000-8000-0000000000c' || b)::uuid, ('7e000000-0000-4000-8000-00000000000' || b)::uuid, 'Customer ' || upper(b),
       '+1555555010' || (ascii(b) - 96)
  from unnest(array['a', 'b', 'c']) b;
insert into public.calls (id, business_id, direction, status, from_number)
select ('7e000000-0000-4000-8000-0000000001c' || b)::uuid, ('7e000000-0000-4000-8000-00000000000' || b)::uuid, 'inbound', 'completed', '+1555555010' || (ascii(b) - 96)
  from unnest(array['a', 'b', 'c']) b;
insert into public.appointments (id, business_id, customer_id, title, start_time, end_time)
select ('7e000000-0000-4000-8000-0000000002c' || b)::uuid, ('7e000000-0000-4000-8000-00000000000' || b)::uuid, ('7e000000-0000-4000-8000-0000000000c' || b)::uuid,
       'Visit ' || upper(b), now() + interval '2 days', now() + interval '2 days 1 hour'
  from unnest(array['a', 'b', 'c']) b;
insert into public.business_phone_numbers (business_id, e164, vapi_phone_number_id, status)
select ('7e000000-0000-4000-8000-00000000000' || b)::uuid, '+1555555011' || (ascii(b) - 96), 'zti-suite-vapi-' || b, 'active'
  from unnest(array['a', 'b', 'c']) b;
-- zti_as(user): act as that signed in user (two step sign in done)
create or replace function pg_temp.zti_as(p_user uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_user, 'role', 'authenticated', 'aal', 'aal2')::text, true)::text, null::void $$;
