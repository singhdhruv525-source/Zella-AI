\set ON_ERROR_STOP on
begin;
insert into auth.users (id, email, email_confirmed_at) values
  ('dc000000-0000-0000-0000-000000000001', 'viewer@example.com', now()),
  ('dc000000-0000-0000-0000-000000000002', 'staff@example.com', now());
insert into public.businesses (id, name, timezone, is_active, onboarding_status) values
  ('dc000000-0000-0000-0000-00000000000a', 'Callback A', 'UTC', true, 'active'),
  ('dc000000-0000-0000-0000-00000000000b', 'Callback B', 'UTC', true, 'active');
insert into public.business_members (business_id, user_id, role, status) values
  ('dc000000-0000-0000-0000-00000000000a', 'dc000000-0000-0000-0000-000000000001', 'viewer', 'active'),
  ('dc000000-0000-0000-0000-00000000000a', 'dc000000-0000-0000-0000-000000000002', 'staff', 'active');
insert into public.calls (id, business_id, from_number, direction) values
  ('dc000000-0000-0000-0000-0000000000c1', 'dc000000-0000-0000-0000-00000000000a', '+15555550101', 'inbound'),
  ('dc000000-0000-0000-0000-0000000000c2', 'dc000000-0000-0000-0000-00000000000b', '+15555550102', 'inbound');

create function pg_temp.expect_denied(p_statement text) returns void language plpgsql as $$
begin
  execute p_statement;
  raise exception 'Expected NOT_ALLOWED';
exception when raise_exception then
  if sqlerrm <> 'NOT_ALLOWED' then raise; end if;
end $$;

set local role authenticated;
set local request.jwt.claims = '{"sub":"dc000000-0000-0000-0000-000000000002","role":"authenticated","aal":"aal2"}';
select public.zella_staff_create_callback('dc000000-0000-0000-0000-00000000000a', '+15555550101', 'Staff summary');
select public.zella_call_schedule_callback('dc000000-0000-0000-0000-0000000000c1', p_summary => 'Staff updated summary', p_priority => 'high');
select pg_temp.expect_denied($q$select public.zella_staff_create_callback('dc000000-0000-0000-0000-00000000000b', '+15555550102')$q$);
select pg_temp.expect_denied($q$select public.zella_call_schedule_callback('dc000000-0000-0000-0000-0000000000c2')$q$);

set local request.jwt.claims = '{"sub":"dc000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}';
select pg_temp.expect_denied($q$select public.zella_staff_create_callback('dc000000-0000-0000-0000-00000000000a', '+15555550103')$q$);
select pg_temp.expect_denied($q$select public.zella_staff_create_callback('dc000000-0000-0000-0000-00000000000a', '+15555550101', 'Changed', p_priority => 'urgent')$q$);
select pg_temp.expect_denied($q$select public.zella_call_schedule_callback('dc000000-0000-0000-0000-0000000000c1', p_summary => 'Changed', p_priority => 'urgent')$q$);

reset role;
do $$
begin
  if (select count(*) from public.callbacks where business_id in ('dc000000-0000-0000-0000-00000000000a', 'dc000000-0000-0000-0000-00000000000b')) <> 1
     or not exists (select 1 from public.callbacks where call_id = 'dc000000-0000-0000-0000-0000000000c1'
                   and summary = 'Staff updated summary' and priority = 'high')
     or (select count(*) from public.staff_notifications where business_id = 'dc000000-0000-0000-0000-00000000000a' and kind = 'callback') <> 2 then
    raise exception 'Unexpected callback or notification state';
  end if;
  if has_function_privilege('authenticated', 'public.zella_create_callback(uuid,text,text,text,text,timestamptz,uuid,uuid,uuid,text,text)', 'execute') then
    raise exception 'Authenticated users can bypass the wrappers';
  end if;
end $$;

set local role service_role;
set local request.jwt.claims = '{"role":"service_role"}';
select pg_temp.expect_denied($q$select public.zella_staff_create_callback('dc000000-0000-0000-0000-00000000000a', '+15555550104')$q$);
select pg_temp.expect_denied($q$select public.zella_call_schedule_callback('dc000000-0000-0000-0000-0000000000c1')$q$);
select public.zella_create_callback('dc000000-0000-0000-0000-00000000000a', '+15555550104', p_created_by => 'system');
rollback;
select 'PASS callback authorization, side effects and service writer';
