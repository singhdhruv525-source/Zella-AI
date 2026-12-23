-- The business owner raises their own monthly spend cap, with no maximum (owner decision D-277, 9 Dec 2026,
-- sql/zella_spend_cap_owner.sql). Needs the price list v11 and sql/zella_auto_reload_cap_max.sql first (run.sh).
-- Fake values only (SEC-4). Rolled back.
\set ON_ERROR_STOP on
begin;
insert into auth.users (id, email, email_confirmed_at, invited_at) values
  ('5c000000-0000-0000-0000-000000000001', 'zv-owner@spendcap.test', now(), now());
insert into auth.users (id, email, email_confirmed_at) values
  ('5c000000-0000-0000-0000-000000000011', 'owner-a@spendcap.test', now()),
  ('5c000000-0000-0000-0000-000000000012', 'admin-a@spendcap.test', now()),
  ('5c000000-0000-0000-0000-000000000013', 'manager-a@spendcap.test', now()),
  ('5c000000-0000-0000-0000-000000000014', 'staff-a@spendcap.test', now()),
  ('5c000000-0000-0000-0000-000000000015', 'viewer-a@spendcap.test', now()),
  ('5c000000-0000-0000-0000-000000000016', 'old-owner-a@spendcap.test', now()),
  ('5c000000-0000-0000-0000-000000000021', 'owner-b@spendcap.test', now()),
  ('5c000000-0000-0000-0000-000000000031', 'owner-c@spendcap.test', now()),
  ('5c000000-0000-0000-0000-000000000041', 'owner-d@spendcap.test', now()),
  ('5c000000-0000-0000-0000-000000000059', 'owner-overdue@spendcap.test', now());
insert into public.profiles (id) select id from auth.users where id::text like '5c000000%' on conflict do nothing;
insert into public.platform_admins (user_id, role, is_active) values ('5c000000-0000-0000-0000-000000000001', 'zella_owner', true);
insert into public.businesses (id, name, timezone, is_active, onboarding_status) values
  ('5c000000-0000-0000-0000-0000000000a1', 'Nova shop', 'UTC', true, 'active'),
  ('5c000000-0000-0000-0000-0000000000b1', 'Core shop', 'UTC', true, 'active'),
  ('5c000000-0000-0000-0000-0000000000c1', 'Base shop', 'UTC', true, 'active'),
  ('5c000000-0000-0000-0000-0000000000d1', 'Paused shop', 'UTC', true, 'active'),
  ('5c000000-0000-0000-0000-0000000000e9', 'Overdue shop', 'UTC', true, 'active');
update public.businesses set suspended_at = now() where id = '5c000000-0000-0000-0000-0000000000d1';
-- paused for a failed payment (the overdue sweep's own words, sql/zella_workflows.sql)
update public.businesses set suspended_at = now(), suspension_reason = 'Payment overdue' where id = '5c000000-0000-0000-0000-0000000000e9';
insert into public.business_members (business_id, user_id, role, status) values
  ('5c000000-0000-0000-0000-0000000000a1', '5c000000-0000-0000-0000-000000000011', 'owner', 'active'),
  ('5c000000-0000-0000-0000-0000000000a1', '5c000000-0000-0000-0000-000000000012', 'admin', 'active'),
  ('5c000000-0000-0000-0000-0000000000a1', '5c000000-0000-0000-0000-000000000013', 'manager', 'active'),
  ('5c000000-0000-0000-0000-0000000000a1', '5c000000-0000-0000-0000-000000000014', 'staff', 'active'),
  ('5c000000-0000-0000-0000-0000000000a1', '5c000000-0000-0000-0000-000000000015', 'viewer', 'active'),
  ('5c000000-0000-0000-0000-0000000000a1', '5c000000-0000-0000-0000-000000000016', 'owner', 'suspended'),
  ('5c000000-0000-0000-0000-0000000000b1', '5c000000-0000-0000-0000-000000000021', 'owner', 'active'),
  ('5c000000-0000-0000-0000-0000000000c1', '5c000000-0000-0000-0000-000000000031', 'owner', 'active'),
  ('5c000000-0000-0000-0000-0000000000d1', '5c000000-0000-0000-0000-000000000041', 'owner', 'active'),
  ('5c000000-0000-0000-0000-0000000000e9', '5c000000-0000-0000-0000-000000000059', 'owner', 'active');
insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, minutes, texts, emails, team_seats,
                                   phone_numbers, locations, languages, idempotency_key, values_hash, effective_from)
select b, 1, t, 'monthly', 10000, 200, 400, 1000, 2, 1, 1, array['en'], 'plan-key-' || t || b, md5(t || b), now() - interval '1 day'
  from (values ('5c000000-0000-0000-0000-0000000000a1'::uuid, 'nova'), ('5c000000-0000-0000-0000-0000000000b1', 'core'),
               ('5c000000-0000-0000-0000-0000000000c1', 'base'), ('5c000000-0000-0000-0000-0000000000d1', 'apex'),
               ('5c000000-0000-0000-0000-0000000000e9', 'nova')) v(b, t);

create function pg_temp.refused(p_sql text, p_code text) returns boolean language plpgsql as $$
begin
  execute p_sql;
  return false;
exception when others then
  return sqlerrm like p_code || '%';
end $$;
create function pg_temp.as_user(p_user text, p_aal text default 'aal1') returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_user, 'role', 'authenticated', 'aal', p_aal)::text, true) $$;
create function pg_temp.cap(p_biz text, p_cents bigint) returns jsonb language sql as $$
  select public.zella_owner_spend_cap_set(p_biz::uuid, p_cents) $$;
create function pg_temp.reload(p_biz text, p_cap bigint) returns text language sql as $$
  select public.zella_auto_reload_save(p_biz::uuid, 'minutes', true, 10, 'minutes_100', p_cap) ->> 'result' $$;

-- 1. the owner raises their own cap, with no maximum, and auto reload follows it
set local role authenticated;
select pg_temp.as_user('5c000000-0000-0000-0000-000000000011');
do $$ declare r jsonb; begin
  assert public.zella_auto_reload_cap_max('5c000000-0000-0000-0000-0000000000a1') = '{"max_cents": 30000, "source": "plan", "plan_default_cents": 30000}',
    'Nova starts at the plan''s default, $300: ' || public.zella_auto_reload_cap_max('5c000000-0000-0000-0000-0000000000a1')::text;
  assert pg_temp.refused($q$select pg_temp.reload('5c000000-0000-0000-0000-0000000000a1', 30001)$q$, 'CAP_ABOVE_PLAN'), 'above the cap, auto reload is still refused';
  r := pg_temp.cap('5c000000-0000-0000-0000-0000000000a1', 5000000);
  assert r ->> 'result' = 'saved' and r ->> 'source' = 'owner' and (r ->> 'max_cents')::bigint = 5000000 and (r ->> 'plan_default_cents')::bigint = 30000, 'raised to $50,000: ' || r::text;
  r := pg_temp.cap('5c000000-0000-0000-0000-0000000000a1', 50000000000);
  assert r ->> 'result' = 'saved' and (r ->> 'max_cents')::bigint = 50000000000, 'raised to $500,000,000: no maximum';
  assert pg_temp.reload('5c000000-0000-0000-0000-0000000000a1', 20000000) = 'saved', 'auto reload saves $200,000 a month, above the old $100,000 platform maximum';
  r := pg_temp.cap('5c000000-0000-0000-0000-0000000000a1', 50000000000);
  assert r ->> 'result' = 'unchanged', 'the same value again changes nothing';
  assert pg_temp.refused($q$select pg_temp.cap('5c000000-0000-0000-0000-0000000000a1', -1)$q$, 'BAD_INPUT'), 'a negative amount: refused';
  assert pg_temp.refused($q$select pg_temp.cap('5c000000-0000-0000-0000-0000000000a1', null)$q$, 'BAD_INPUT'), 'no amount: refused';
end $$;
reset role;
do $$ declare a public.audit_logs; begin
  assert (select count(*) from public.audit_logs where action = 'billing.spend_cap_set' and business_id = '5c000000-0000-0000-0000-0000000000a1') = 2,
    'two changes, two audit rows (the unchanged save wrote none)';
  select * into a from public.audit_logs where action = 'billing.spend_cap_set' and business_id = '5c000000-0000-0000-0000-0000000000a1'
   order by created_at, (new_data ->> 'max_cents')::bigint limit 1;
  assert a.user_id = '5c000000-0000-0000-0000-000000000011', 'who: the business owner';
  assert a.old_data = '{"source": "plan", "max_cents": 30000}', 'the old value and where it came from: ' || a.old_data::text;
  assert a.new_data ->> 'max_cents' = '5000000' and a.new_data ->> 'by' = 'business_owner' and a.new_data ->> 'plan_default_cents' = '30000', 'the new value: ' || a.new_data::text;
  assert (select set_by_kind || ':' || set_by from public.auto_reload_cap_overrides where business_id = '5c000000-0000-0000-0000-0000000000a1')
         = 'business_owner:5c000000-0000-0000-0000-000000000011', 'saved as the business owner''s cap';
end $$;
select 'PASS the owner raises their own spend cap with no maximum ($500,000,000), audited with who, the old and the new value; auto reload follows it';

-- 2. lowering: auto reload above the new cap comes down to it; 0 switches auto reload off
set local role authenticated;
select pg_temp.as_user('5c000000-0000-0000-0000-000000000011');
do $$ declare r jsonb; begin
  r := pg_temp.cap('5c000000-0000-0000-0000-0000000000a1', 10000);
  assert r -> 'auto_reload_lowered' = '[{"enabled": true, "new_cents": 10000, "old_cents": 20000000, "resource": "minutes"}]', 'the limit it lowered: ' || r::text;
  r := pg_temp.cap('5c000000-0000-0000-0000-0000000000a1', 0);
  assert r ->> 'result' = 'saved' and (r ->> 'max_cents')::bigint = 0, 'a cap of $0';
  assert pg_temp.refused($q$select pg_temp.reload('5c000000-0000-0000-0000-0000000000a1', 3000)$q$, 'CAP_ABOVE_PLAN'), 'with a $0 cap nothing reloads';
end $$;
reset role;
do $$ begin
  assert (select monthly_cap_cents || ':' || enabled from public.auto_reload_settings where business_id = '5c000000-0000-0000-0000-0000000000a1' and resource = 'minutes')
         = '10000:false', 'auto reload: lowered to $100, then switched off at $0';
end $$;
select 'PASS lowering the cap lowers auto reload limits above it, and $0 switches auto reload off';

-- 3. nobody else: admin, manager, staff, viewer, a removed owner, another business's owner, signed out
set local role authenticated;
do $$ declare u text; begin
  foreach u in array array['5c000000-0000-0000-0000-000000000012', '5c000000-0000-0000-0000-000000000013', '5c000000-0000-0000-0000-000000000014',
                           '5c000000-0000-0000-0000-000000000015', '5c000000-0000-0000-0000-000000000016', '5c000000-0000-0000-0000-000000000021'] loop
    perform pg_temp.as_user(u, 'aal2');
    assert pg_temp.refused($q$select pg_temp.cap('5c000000-0000-0000-0000-0000000000a1', 99999999)$q$, 'NOT_ALLOWED'), u || ': setting is refused';
    assert pg_temp.refused($q$select public.zella_auto_reload_cap_max('5c000000-0000-0000-0000-0000000000a1')$q$, 'NOT_ALLOWED'), u || ': reading is refused';
  end loop;
end $$;
select set_config('request.jwt.claims', '', true);
do $$ begin
  assert pg_temp.refused($q$select pg_temp.cap('5c000000-0000-0000-0000-0000000000a1', 99999999)$q$, 'NOT_SIGNED_IN'), 'signed out: refused';
end $$;
reset role;
set local role anon;
do $$ begin
  assert pg_temp.refused($q$select public.zella_owner_spend_cap_set('5c000000-0000-0000-0000-0000000000a1', 99999999)$q$, 'permission denied'), 'anon: no grant';
end $$;
reset role;
do $$ begin
  assert (select max_cap_cents from public.auto_reload_cap_overrides where business_id = '5c000000-0000-0000-0000-0000000000a1') = 0, 'A''s cap is unchanged by every refused call';
  assert not exists (select 1 from public.auto_reload_cap_overrides where business_id = '5c000000-0000-0000-0000-0000000000b1'), 'B has no cap of its own';
end $$;
select 'PASS admin, manager, staff, viewer, a removed owner, another business''s owner and a signed out caller are refused, and nothing changes';

-- 4. a business owner's cap on their own business only; a suspended business: refused
set local role authenticated;
select pg_temp.as_user('5c000000-0000-0000-0000-000000000021');
do $$ begin
  assert pg_temp.cap('5c000000-0000-0000-0000-0000000000b1', 25000) ->> 'source' = 'owner', 'B''s owner sets B''s cap';
  assert public.zella_auto_reload_cap_max('5c000000-0000-0000-0000-0000000000b1') ->> 'plan_default_cents' = '10000', 'Core''s default stays $100';
end $$;
select pg_temp.as_user('5c000000-0000-0000-0000-000000000041');
do $$ begin
  assert pg_temp.refused($q$select pg_temp.cap('5c000000-0000-0000-0000-0000000000d1', 25000)$q$, 'BUSINESS_NOT_AVAILABLE'), 'a suspended business: refused';
end $$;
-- paused for a failed payment: the owner still raises or lowers the cap, and the business stays paused (owner, 16 Dec 2026)
select pg_temp.as_user('5c000000-0000-0000-0000-000000000059');
do $$ begin
  assert pg_temp.cap('5c000000-0000-0000-0000-0000000000e9', 40000) ->> 'max_cents' = '40000', 'paused for a failed payment: the owner raises the cap';
  assert pg_temp.cap('5c000000-0000-0000-0000-0000000000e9', 5000) ->> 'max_cents' = '5000', 'paused for a failed payment: the owner lowers the cap';
end $$;
reset role;
do $$ begin
  assert (select suspended_at is not null and suspension_reason = 'Payment overdue' from public.businesses where id = '5c000000-0000-0000-0000-0000000000e9'),
    'changing the cap leaves the business paused';
end $$;
do $$ begin
  assert (select max_cap_cents from public.auto_reload_cap_overrides where business_id = '5c000000-0000-0000-0000-0000000000a1') = 0, 'A untouched by B';
end $$;
select 'PASS each owner sets only their own business''s cap; a suspended business is refused, one paused for a failed payment is not and stays paused';

-- 5. a Zella Voice owner keeps their ability, now without a maximum
set local role authenticated;
select pg_temp.as_user('5c000000-0000-0000-0000-000000000001', 'aal2');
do $$ declare r jsonb; begin
  r := public.zella_admin_set_auto_reload_cap_max('5c000000-0000-0000-0000-0000000000a1', 20000000, 'Asked by the owner on the phone');
  assert r ->> 'source' = 'override' and (r ->> 'max_cents')::bigint = 20000000, 'a Zella Voice owner sets $200,000: ' || r::text;
  r := public.zella_admin_set_auto_reload_cap_max('5c000000-0000-0000-0000-0000000000a1', 0, 'Asked by the owner on the phone');
  assert (r ->> 'max_cents')::bigint = 0, 'and $0';
  assert pg_temp.refused($q$select public.zella_admin_set_auto_reload_cap_max('5c000000-0000-0000-0000-0000000000a1', -1, 'Asked by the owner')$q$, 'BAD_INPUT'), 'never below 0';
  assert public.zella_admin_set_auto_reload_cap_max('5c000000-0000-0000-0000-0000000000a1', null, 'Back to the plan') ->> 'source' = 'plan', 'cleared: the plan''s default again';
end $$;
select pg_temp.as_user('5c000000-0000-0000-0000-000000000001', 'aal1');
do $$ begin
  assert pg_temp.refused($q$select public.zella_admin_set_auto_reload_cap_max('5c000000-0000-0000-0000-0000000000a1', 50000, 'asked')$q$, 'MFA_REQUIRED'), 'still two step sign in';
end $$;
select pg_temp.as_user('5c000000-0000-0000-0000-000000000011');
do $$ begin
  assert pg_temp.refused($q$select public.zella_admin_set_auto_reload_cap_max('5c000000-0000-0000-0000-0000000000a1', 50000, 'asked')$q$, 'NOT_ALLOWED'), 'the business owner can''t use the admin function';
end $$;
reset role;
select 'PASS a Zella Voice owner keeps their ability (two step sign in, a reason, audited), now from $0 with no maximum';

-- 6. no platform maximum anywhere: a plan with no default, auto reload and the pay as you go limit
set local role authenticated;
select pg_temp.as_user('5c000000-0000-0000-0000-000000000031');
do $$ begin
  assert public.zella_auto_reload_cap_max('5c000000-0000-0000-0000-0000000000c1') = '{"source": "none", "max_cents": null, "plan_default_cents": null}', 'base: no maximum';
  assert pg_temp.reload('5c000000-0000-0000-0000-0000000000c1', 900000000) = 'saved', 'base: auto reload saves $9,000,000 a month';
  assert public.zella_save_usage_preferences('5c000000-0000-0000-0000-0000000000c1', null, 'auto_top_up', 500000000, 'take_message') ->> 'spend_limit_cents' = '500000000',
    'the auto top up and pay as you go limit saves $5,000,000 (was at most $1,000,000)';
end $$;
reset role;
select 'PASS no platform maximum: auto reload above $100,000 and the pay as you go limit above $1,000,000 save';
-- 7. CodeAnt on #758 (sql/zella_spend_cap_owner.sql:220): a Zella Voice owner lowers the cap below a saved auto reload
-- limit (their function never lowers limits); the business owner then saves that same cap: the limit comes down to
-- it, instead of "unchanged" leaving reloads above the cap
set local role authenticated;
select pg_temp.as_user('5c000000-0000-0000-0000-000000000021');
do $$ begin
  assert pg_temp.reload('5c000000-0000-0000-0000-0000000000b1', 20000) = 'saved', 'B saves auto reload at $200 under its $250 cap';
end $$;
select pg_temp.as_user('5c000000-0000-0000-0000-000000000001', 'aal2');
do $$ begin
  perform public.zella_admin_set_auto_reload_cap_max('5c000000-0000-0000-0000-0000000000b1', 10000, 'Asked by the owner on the phone');
end $$;
select pg_temp.as_user('5c000000-0000-0000-0000-000000000021');
do $$ declare r jsonb; begin
  r := pg_temp.cap('5c000000-0000-0000-0000-0000000000b1', 10000);
  assert r ->> 'result' = 'saved' and r -> 'auto_reload_lowered' = '[{"enabled": true, "new_cents": 10000, "old_cents": 20000, "resource": "minutes"}]',
    'the same cap with a limit above it lowers the limit: ' || r::text;
  r := pg_temp.cap('5c000000-0000-0000-0000-0000000000b1', 10000);
  assert r ->> 'result' = 'unchanged', 'then the same cap again changes nothing';
end $$;
reset role;
do $$ begin
  assert (select monthly_cap_cents from public.auto_reload_settings where business_id = '5c000000-0000-0000-0000-0000000000b1' and resource = 'minutes') = 10000,
    'B''s auto reload limit is at the cap';
end $$;
select 'PASS saving the cap a Zella Voice owner lowered brings auto reload limits above it down to it';
-- 5. a cap below the auto reload pack's price switches that auto reload off: it could never buy the pack (CodeAnt on #758)
set local role authenticated;
select pg_temp.as_user('5c000000-0000-0000-0000-000000000011');
do $$ declare r jsonb; begin
  r := pg_temp.cap('5c000000-0000-0000-0000-0000000000a1', 50000);
  assert pg_temp.reload('5c000000-0000-0000-0000-0000000000a1', 20000) = 'saved', 'auto reload on again, $200 limit, the $30 pack';
  r := pg_temp.cap('5c000000-0000-0000-0000-0000000000a1', 2000);
  assert r -> 'auto_reload_lowered' = '[{"enabled": false, "new_cents": 2000, "old_cents": 20000, "resource": "minutes"}]', 'below the pack: ' || r::text;
  assert pg_temp.cap('5c000000-0000-0000-0000-0000000000a1', 2000) ->> 'result' = 'unchanged', 'the same cap again changes nothing';
end $$;
reset role;
do $$ begin
  assert (select monthly_cap_cents || ':' || enabled from public.auto_reload_settings where business_id = '5c000000-0000-0000-0000-0000000000a1' and resource = 'minutes')
         = '2000:false', 'auto reload: off at a cap below the $30 pack';
end $$;
select 'PASS a cap below the auto reload pack''s price switches that auto reload off';
rollback;
