-- Made up people and work for tests/staff_own_work/run.sh (SEC-4): one business with every role, and another business's owner.
insert into auth.users (id, email, email_confirmed_at) select ('50000000-0000-4000-8000-0000000000' || n)::uuid, 'p' || n || '@own.test', now()
  from unnest(array['01', '02', '03', '04', '05', '06', '07']) n;
insert into public.businesses (id, name, timezone, is_active, onboarding_status) values
  ('50000000-0000-4000-8000-0000000000b1', 'Own Work Co', 'America/New_York', true, 'active'), ('50000000-0000-4000-8000-0000000000b2', 'Elsewhere Co', 'America/New_York', true, 'active');
insert into public.business_members (business_id, user_id, role, status) select ('50000000-0000-4000-8000-0000000000' || b)::uuid, ('50000000-0000-4000-8000-0000000000' || u)::uuid, r, 'active'
  from (values ('b1', '01', 'owner'), ('b1', '02', 'admin'), ('b1', '03', 'manager'), ('b1', '04', 'staff'), ('b1', '05', 'staff'), ('b1', '06', 'viewer'), ('b2', '07', 'owner')) v(b, u, r);
create temp table who (k text, a uuid);
insert into who values ('01', '50000000-0000-4000-8000-000000000005'), ('02', '50000000-0000-4000-8000-000000000004'), ('03', null), ('04', null);
insert into public.customers (id, business_id, first_name, phone, lead_stage) select ('61000000-0000-4000-8000-0000000000' || k)::uuid, '50000000-0000-4000-8000-0000000000b1', 'Lead ' || k, '+155555501' || k, 'new' from who;
insert into public.crm_record_types (business_id, key, singular, plural, statuses, closed_statuses, fields)
  values ('50000000-0000-4000-8000-0000000000b1', 'job', 'Job', 'Jobs', '[{"key": "open", "label": "Open"}, {"key": "done", "label": "Done"}]', '{done}', '[]');
insert into public.crm_records (id, business_id, type_key, title, status, assigned_to)
  select ('62000000-0000-4000-8000-0000000000' || k)::uuid, '50000000-0000-4000-8000-0000000000b1', 'job', 'Job ' || k, 'open', a from who where k <> '04';
insert into public.crm_tasks (id, business_id, title, assigned_to) select ('62000000-0000-4000-8000-0000000000' || k)::uuid, '50000000-0000-4000-8000-0000000000b1', 'Task ' || k, a from who where k <> '04';
delete from public.callbacks where business_id = '50000000-0000-4000-8000-0000000000b1';
insert into public.callbacks (id, business_id, customer_id, reason, status, contact_number, due_at)
  select ('60000000-0000-4000-8000-0000000000' || k)::uuid, '50000000-0000-4000-8000-0000000000b1',
         case when k = '04' then '61000000-0000-4000-8000-000000000004'::uuid end, 'other', 'new', '+155555502' || k, now() + interval '1 hour' from who;
-- the assignment rules gave some of these to someone: put each where the checks expect it
update public.customers c set assigned_to = w.a from who w where c.id = ('61000000-0000-4000-8000-0000000000' || w.k)::uuid;
update public.callbacks c set assigned_to = case when w.k = '04' then '50000000-0000-4000-8000-000000000005'::uuid else w.a end from who w where c.id = ('60000000-0000-4000-8000-0000000000' || w.k)::uuid;
