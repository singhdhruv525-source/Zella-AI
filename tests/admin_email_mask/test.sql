-- A customer's email address is masked on the admin dashboard (sql/zella_admin_email_mask.sql; owner, 20 Dec 2026), on
-- an ISOLATED copy of production (tests/admin_email_mask/run.sh). Fake addresses only (SEC-4). Everything is rolled back.
\set ON_ERROR_STOP on
begin;
insert into public.businesses (id, name, industry_id, onboarding_status, timezone) values
  ('aaaaaaaa-0000-4000-8000-0000000e3a11', 'Mask Test', (select id from public.industries i order by coalesce(to_jsonb(i) ->> 'launch_state', 'launched') = 'launched' desc, i.name limit 1), 'active', 'UTC');
insert into auth.users (id, email, invited_at) values ('c4000000-0000-0000-0000-0000000e3a11', 'owner@mask.test', now());
insert into public.platform_admins (user_id, role) values ('c4000000-0000-0000-0000-0000000e3a11', 'zella_owner');
insert into public.email_messages (id, business_id, direction, status, to_email, from_email, subject, created_at) values
  ('aaaaaaaa-2222-4000-8000-0000000e3a11', 'aaaaaaaa-0000-4000-8000-0000000e3a11', 'inbound', 'received', 'desk@business.test', 'jordan.customer@example.com', 'Question', now() - interval '1 hour');
select set_config('request.jwt.claims', json_build_object('sub', 'c4000000-0000-0000-0000-0000000e3a11', 'role', 'authenticated', 'aal', 'aal2')::text, true);
set local role authenticated;
do $$
declare l jsonb; d jsonb;
begin
  l := public.zella_admin_messages('email', now() - interval '1 day', null, null, null, null, null, null, 25, 0);
  if l::text like '%jordan.customer@%' then raise exception 'FAIL the list shows the customer''s full address'; end if;
  if (l #>> '{rows,0,from}') is distinct from 'j…@example.com' then raise exception 'FAIL the list''s from is %', l #>> '{rows,0,from}'; end if;
  raise notice 'PASS the list masks the sender address (j…@example.com)';
  d := public.zella_admin_message_detail('email', 'aaaaaaaa-2222-4000-8000-0000000e3a11', false);
  if d::text like '%jordan.customer@%' then raise exception 'FAIL the detail shows the customer''s full address'; end if;
  if (d #>> '{message,from}') is distinct from 'j…@example.com' then raise exception 'FAIL the detail''s from is %', d #>> '{message,from}'; end if;
  raise notice 'PASS the detail masks the sender address';
  -- searching for one full address still finds it; the result shows it masked
  l := public.zella_admin_messages('email', now() - interval '1 day', null, null, null, null, null, 'jordan.customer@example.com', 25, 0);
  if (l ->> 'total')::int <> 1 or l::text like '%jordan.customer@%' then raise exception 'FAIL search by the full address: %', l; end if;
  raise notice 'PASS a search for the full address finds it and shows it masked';
end $$;
rollback;
