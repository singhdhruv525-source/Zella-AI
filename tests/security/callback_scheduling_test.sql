-- Callback writes require staff or above. Run on an isolated database with zella_callback_scheduling_edit applied.
\set ON_ERROR_STOP on
begin;
insert into auth.users (id, email, email_confirmed_at) values
  ('cb000000-0000-0000-0000-000000000001', 'staff@callback.test', now()),
  ('cb000000-0000-0000-0000-000000000002', 'viewer@callback.test', now());
insert into public.profiles (id) select id from auth.users where email like '%@callback.test' on conflict do nothing;
insert into public.businesses (id, name, timezone, is_active, onboarding_status) values
  ('cb000000-0000-0000-0000-000000000010', 'Callbacks A', 'UTC', true, 'active'),
  ('cb000000-0000-0000-0000-000000000020', 'Callbacks B', 'UTC', true, 'active');
insert into public.business_members (business_id, user_id, role, status) values
  ('cb000000-0000-0000-0000-000000000010', 'cb000000-0000-0000-0000-000000000001', 'staff', 'active'),
  ('cb000000-0000-0000-0000-000000000010', 'cb000000-0000-0000-0000-000000000002', 'viewer', 'active');
insert into public.calls (id, business_id, direction, status, from_number) values
  ('cb000000-0000-0000-0000-000000000011', 'cb000000-0000-0000-0000-000000000010', 'inbound', 'completed', '+12025550101'),
  ('cb000000-0000-0000-0000-000000000021', 'cb000000-0000-0000-0000-000000000020', 'inbound', 'completed', '+12025550102');

create function pg_temp.expect_not_allowed(p_sql text) returns void language plpgsql as $$
begin
  execute p_sql;
  raise exception 'Expected NOT_ALLOWED';
exception when raise_exception then
  if sqlerrm <> 'NOT_ALLOWED' then raise; end if;
end $$;

set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"cb000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
do $$
declare v_id uuid;
begin
  v_id := public.zella_staff_create_callback('cb000000-0000-0000-0000-000000000010', '+12025550101', 'Staff callback');
  assert v_id is not null, 'staff can create a callback';
  assert public.zella_call_schedule_callback('cb000000-0000-0000-0000-000000000011', p_summary => 'Staff call callback') = v_id,
    'staff can schedule from a call and the matching callback is reused';
end $$;
select pg_temp.expect_not_allowed($q$select public.zella_call_schedule_callback('cb000000-0000-0000-0000-000000000021')$q$);
select pg_temp.expect_not_allowed($q$select public.zella_staff_create_callback('cb000000-0000-0000-0000-000000000020', '+12025550102')$q$);

select set_config('request.jwt.claims', '{"sub":"cb000000-0000-0000-0000-000000000002","role":"authenticated","aal":"aal2"}', true);
do $$ begin assert public.zella_is_member('cb000000-0000-0000-0000-000000000010'), 'viewer is an active member'; end $$;
select pg_temp.expect_not_allowed($q$select public.zella_staff_create_callback('cb000000-0000-0000-0000-000000000010', '+12025550103')$q$);
select pg_temp.expect_not_allowed($q$select public.zella_call_schedule_callback('cb000000-0000-0000-0000-000000000011')$q$);

-- An RPC grant with no signed-in business member must not bypass the existing membership check.
set local role service_role;
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
select pg_temp.expect_not_allowed($q$select public.zella_staff_create_callback('cb000000-0000-0000-0000-000000000010', '+12025550103')$q$);
select pg_temp.expect_not_allowed($q$select public.zella_call_schedule_callback('cb000000-0000-0000-0000-000000000011')$q$);

reset role;
do $$ begin
  assert (select count(*) from public.callbacks where business_id in ('cb000000-0000-0000-0000-000000000010', 'cb000000-0000-0000-0000-000000000020')) = 1,
    'denied writes did not add callbacks';
  assert exists (select 1 from public.callbacks where call_id = 'cb000000-0000-0000-0000-000000000011' and summary = 'Staff call callback'),
    'the matched callback retains the staff update';
  assert (select count(*) from public.staff_notifications
          where business_id in ('cb000000-0000-0000-0000-000000000010', 'cb000000-0000-0000-0000-000000000020') and kind = 'callback') = 2,
    'only the two staff actions emitted callback notifications';
end $$;
select 'PASS callback RPCs allow staff, deny viewers and nonmembers, and preserve callback and notification behavior';
rollback;
