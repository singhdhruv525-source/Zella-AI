set plpgsql.check_asserts = on;
insert into public.businesses (id, name) values
  ('aa000000-0000-4000-8000-000000000001', 'Audit test'),
  ('aa000000-0000-4000-8000-000000000002', 'Other tenant');
insert into auth.users (id, email, email_confirmed_at) values
  ('aa100000-0000-4000-8000-000000000001', 'staff@audit.test', now()),
  ('aa100000-0000-4000-8000-000000000002', 'billing-admin@audit.test', now()),
  ('aa100000-0000-4000-8000-000000000003', 'owner@audit.test', now());
insert into auth.identities (user_id, provider, email, identity_data) values
  ('aa100000-0000-4000-8000-000000000002', 'email', 'billing-admin@audit.test',
   '{"email":"billing-admin@audit.test","email_verified":true}');
insert into public.platform_admins (user_id, role, is_active) values
  ('aa100000-0000-4000-8000-000000000002', 'super_admin', true);
insert into public.business_members (business_id, user_id, role) values
  ('aa000000-0000-4000-8000-000000000001', 'aa100000-0000-4000-8000-000000000001', 'staff'),
  ('aa000000-0000-4000-8000-000000000001', 'aa100000-0000-4000-8000-000000000003', 'owner');
insert into public.audit_logs (business_id, action, entity_type, new_data) values
  ('aa000000-0000-4000-8000-000000000001', 'automation.updated', 'automation', '{"enabled":true}'),
  ('aa000000-0000-4000-8000-000000000002', 'automation.updated', 'automation', '{"enabled":false}');

set role authenticated;
set request.jwt.claims = '{"sub":"aa100000-0000-4000-8000-000000000002","role":"authenticated","aal":"aal2"}';
do $$
declare
  biz uuid := 'aa000000-0000-4000-8000-000000000001';
  plan jsonb := '{"tier":"base","billing_interval":"monthly","price_cents":0,"setup_fee_cents":0,"minutes":500,"texts":1000,"emails":10000,"team_seats":2,"phone_numbers":1,"locations":1,"languages":["en"],"trial_enabled":false}';
  acks jsonb := '{"costs_not_configured":"Synthetic test","price_zero":"Synthetic test","loss":"Synthetic test","below_target_margin":"Synthetic test"}';
begin
  assert public.zella_admin_plan_save(biz, plan, acks, 'audit-test-plan-v1')->>'result' = 'saved';
  assert public.zella_admin_plan_save(biz, plan || '{"minutes":600}', acks, 'audit-test-plan-v2')->>'result' = 'saved';
end $$;
set request.jwt.claims = '{"sub":"aa100000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}';
do $$ begin
  assert exists (
    select 1 from public.audit_logs where action = 'billing.plan_saved'
      and old_data->>'minutes' = '500' and new_data#>>'{values,minutes}' = '600'
      and new_data ? 'estimate' and new_data->'acknowledged_warnings' @> '[{"reason":"Synthetic test"}]'
  ), 'pre-migration fixture must expose the prior and new plan payloads to staff';
end $$;
reset role;
reset request.jwt.claims;

\ir ../../sql/zella_plan_audit_access.sql
\ir ../../sql/zella_plan_audit_access.sql
set role authenticated;
set request.jwt.claims = '{"sub":"aa100000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}';
do $$ begin
  assert not exists (select 1 from public.audit_logs where action = 'billing.plan_saved'), 'staff saw a plan audit row';
  assert (select count(*) from public.audit_logs where action = 'automation.updated' and entity_type = 'automation') = 1, 'ordinary history lost or tenant isolation broken';
  assert (select new_data->>'enabled' from public.audit_logs where action = 'automation.updated') = 'true', 'automation history lost its payload';
end $$;
set request.jwt.claims = '{"sub":"aa100000-0000-4000-8000-000000000003","role":"authenticated","aal":"aal2"}';
do $$ begin
  assert not exists (select 1 from public.audit_logs where action = 'billing.plan_saved'), 'owner saw internal plan estimates in the audit table';
  assert public.zella_billing_overview('aa000000-0000-4000-8000-000000000001')#>>'{plan,minutes}' = '600', 'owner lost billing read';
end $$;
set request.jwt.claims = '{"sub":"aa100000-0000-4000-8000-000000000002","role":"authenticated","aal":"aal2"}';
do $$ begin
  assert public.zella_admin_plan_get('aa000000-0000-4000-8000-000000000001')#>>'{plan,minutes}' = '600', 'admin lost billing read';
end $$;
reset role;
reset request.jwt.claims;
set role service_role;
do $$ begin
  assert (select count(*) from public.audit_logs where action = 'billing.plan_saved') = 2;
  assert exists (
    select 1 from public.audit_logs where action = 'billing.plan_saved'
      and old_data->>'minutes' = '500' and new_data#>>'{values,minutes}' = '600' and new_data ? 'estimate'
  ), 'service reader lost the original audit payloads';
end $$;
reset role;

\ir ../../sql/rollback/zella_plan_audit_access_rollback.sql
\ir ../../sql/rollback/zella_plan_audit_access_rollback.sql
set role authenticated;
set request.jwt.claims = '{"sub":"aa100000-0000-4000-8000-000000000001","role":"authenticated","aal":"aal2"}';
do $$ begin
  assert (select count(*) from public.audit_logs where action = 'billing.plan_saved') = 2, 'rollback did not restore the original access';
end $$;
reset role;
reset request.jwt.claims;
\ir ../../sql/zella_plan_audit_access.sql
\echo PASS plan audit access, tenant isolation, billing readers, service visibility, and rollback
