-- Calls at the same time come from the plan (owner decision PL3, 5 Dec 2026, D-105): Core 2, Nova 5, Apex 10 from the
-- price list; Custom set per business by a Zella Voice owner (else the price list's Custom value); a business on
-- another tier (production's base and pro today) keeps today's rule. Needs the price list v11 applied first (run.sh).
-- Fake values only (SEC-4). One transaction, rolled back at the end.
\set ON_ERROR_STOP on
begin;
insert into auth.users (id, email, email_confirmed_at, invited_at) values   -- invited, not signed in yet: may be made an admin
  ('cc000000-0000-0000-0000-000000000001', 'owner@zella.test', now(), now()),
  ('cc000000-0000-0000-0000-000000000002', 'billing@zella.test', now(), now()),
  ('cc000000-0000-0000-0000-000000000003', 'bizowner@calls.test', now(), null);
insert into public.profiles (id) select id from auth.users where email like '%.test' and id::text like 'cc000000%' on conflict do nothing;
insert into public.platform_admins (user_id, role, is_active) values
  ('cc000000-0000-0000-0000-000000000001', 'zella_owner', true),
  ('cc000000-0000-0000-0000-000000000002', 'super_admin', true);
insert into public.businesses (id, name, timezone, is_active, onboarding_status) values
  ('cc000000-0000-0000-0000-0000000000c1', 'Core shop', 'UTC', true, 'active'),
  ('cc000000-0000-0000-0000-0000000000a5', 'Nova shop', 'UTC', true, 'active'),
  ('cc000000-0000-0000-0000-0000000000a1', 'Apex shop', 'UTC', true, 'active'),
  ('cc000000-0000-0000-0000-0000000000cc', 'Custom shop', 'UTC', true, 'active'),
  ('cc000000-0000-0000-0000-0000000000b0', 'Base shop', 'UTC', true, 'active'),
  ('cc000000-0000-0000-0000-0000000000f0', 'No plan shop', 'UTC', true, 'active');
insert into public.business_members (business_id, user_id, role, status) values
  ('cc000000-0000-0000-0000-0000000000cc', 'cc000000-0000-0000-0000-000000000003', 'owner', 'active');
insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, minutes, texts, emails, team_seats,
                                   phone_numbers, locations, languages, idempotency_key, values_hash, effective_from)
select b, 1, t, 'monthly', 10000, 200, 400, 1000, 2, 1, 1, array['en'], 'plan-key-' || t, md5(t), now() - interval '1 day'
  from (values ('cc000000-0000-0000-0000-0000000000c1'::uuid, 'core'), ('cc000000-0000-0000-0000-0000000000a5', 'nova'),
               ('cc000000-0000-0000-0000-0000000000a1', 'apex'), ('cc000000-0000-0000-0000-0000000000cc', 'custom'),
               ('cc000000-0000-0000-0000-0000000000b0', 'base')) v(b, t);

create function pg_temp.refused(p_sql text, p_code text) returns boolean language plpgsql as $$
begin
  execute p_sql;
  return false;
exception when others then
  return sqlerrm like p_code || '%';
end $$;

-- 1. the limit for each plan
update public.platform_settings set value = '10' where key = 'voice_max_concurrent_calls';
do $$ begin
  assert public.zella_concurrent_call_limit('cc000000-0000-0000-0000-0000000000c1') = 2, 'Core: 2';
  assert public.zella_concurrent_call_limit('cc000000-0000-0000-0000-0000000000a5') = 5, 'Nova: 5';
  assert public.zella_concurrent_call_limit('cc000000-0000-0000-0000-0000000000a1') = 10, 'Apex: 10';
  assert public.zella_concurrent_call_limit('cc000000-0000-0000-0000-0000000000cc') = 20, 'Custom with no value set: the price list''s 20';
  assert public.zella_concurrent_call_limit('cc000000-0000-0000-0000-0000000000b0') = 10, 'base: today''s platform setting';
  assert public.zella_concurrent_call_limit('cc000000-0000-0000-0000-0000000000f0') = 10, 'no plan: today''s platform setting';
end $$;
update public.businesses set voice_max_concurrent_calls = 4 where id in ('cc000000-0000-0000-0000-0000000000c1', 'cc000000-0000-0000-0000-0000000000b0');
do $$ begin
  assert public.zella_concurrent_call_limit('cc000000-0000-0000-0000-0000000000c1') = 2, 'Core: a per business value never changes a standard plan';
  assert public.zella_concurrent_call_limit('cc000000-0000-0000-0000-0000000000b0') = 4, 'base: a per business value wins, as today';
end $$;
update public.businesses set voice_max_concurrent_calls = null where id in ('cc000000-0000-0000-0000-0000000000c1', 'cc000000-0000-0000-0000-0000000000b0');
select 'PASS Core 2, Nova 5, Apex 10, Custom 20 unless set; other tiers and no plan keep today''s rule';

-- 2. the receptionist answers at most the plan's calls at once (a Core business: the third waiting call is refused)
create or replace function public.zella_call_entitlement_check(p_business_id uuid) returns jsonb language sql stable as $f$ select '{"status":"active"}'::jsonb $f$;
create or replace function public.zella_business_for_number(p_called_number text, p_vapi_phone_number_id text default null, p_fallback uuid default null)
  returns uuid language sql stable as $f$ select case p_called_number when '+15555550190' then 'cc000000-0000-0000-0000-0000000000c1'::uuid
                                                                       when '+15555550191' then 'cc000000-0000-0000-0000-0000000000b0'::uuid end $f$;
create or replace function public.zella_assistant_config(p_business_id uuid) returns jsonb language sql stable as $f$ select '{"ready_to_send": true, "assistant": {"name": "stub"}}'::jsonb $f$;
do $$ begin
  assert public.zella_assistant_for_call('+15555550190', null, 'core-1') ->> 'outcome' = 'served', 'Core: first call';
  assert public.zella_assistant_for_call('+15555550190', null, 'core-2') ->> 'outcome' = 'served', 'Core: second call';
  assert public.zella_assistant_for_call('+15555550190', null, 'core-3') ->> 'reason' = 'over_call_limit', 'Core: the third at the same time is refused';
  for i in 1..3 loop
    assert public.zella_assistant_for_call('+15555550191', null, 'base-' || i) ->> 'outcome' = 'served', 'base: today''s 10';
  end loop;
end $$;
select 'PASS a Core business answers 2 calls at once and refuses the third; a base business keeps today''s 10';

-- 3. only a Zella Voice owner sets a Custom business's value, with a reason, audited
set local role authenticated;
select set_config('request.jwt.claims', '{"sub":"cc000000-0000-0000-0000-000000000002","role":"authenticated","aal":"aal2"}', true);
do $$ begin
  assert pg_temp.refused($q$select public.zella_admin_set_concurrent_calls('cc000000-0000-0000-0000-0000000000cc', 7, 'contract')$q$, 'NOT_ALLOWED'), 'a super admin who is not an owner is refused';
end $$;
select set_config('request.jwt.claims', '{"sub":"cc000000-0000-0000-0000-000000000003","role":"authenticated","aal":"aal2"}', true);
do $$ begin
  assert pg_temp.refused($q$select public.zella_admin_set_concurrent_calls('cc000000-0000-0000-0000-0000000000cc', 7, 'contract')$q$, 'NOT_ALLOWED'), 'the business''s own owner is refused';
end $$;
select set_config('request.jwt.claims', '{"sub":"cc000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal1"}', true);
do $$ begin
  assert pg_temp.refused($q$select public.zella_admin_set_concurrent_calls('cc000000-0000-0000-0000-0000000000cc', 7, 'contract')$q$, 'MFA_REQUIRED'), 'an owner without two step sign in is refused';
end $$;
select set_config('request.jwt.claims', '{"sub":"cc000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
do $$ begin
  assert pg_temp.refused($q$select public.zella_admin_set_concurrent_calls('cc000000-0000-0000-0000-0000000000c1', 7, 'contract')$q$, 'NOT_CUSTOM'), 'a Core business takes its plan''s value';
  assert pg_temp.refused($q$select public.zella_admin_set_concurrent_calls('cc000000-0000-0000-0000-0000000000cc', 7, ' ')$q$, 'REASON_REQUIRED'), 'a reason is required';
  assert pg_temp.refused($q$select public.zella_admin_set_concurrent_calls('cc000000-0000-0000-0000-0000000000cc', 0, 'contract')$q$, 'BAD_INPUT'), 'at least 1';
  assert pg_temp.refused($q$select public.zella_admin_set_concurrent_calls('cc000000-0000-0000-0000-0000000000cc', 101, 'contract')$q$, 'BAD_INPUT'), 'at most 100';
  assert (public.zella_admin_set_concurrent_calls('cc000000-0000-0000-0000-0000000000cc', 7, 'Contract of 1 Dec') ->> 'limit')::int = 7, 'an owner sets 7';
end $$;
reset role;
select set_config('request.jwt.claims', '{"role":"service_role"}', true);
do $$ begin
  assert public.zella_concurrent_call_limit('cc000000-0000-0000-0000-0000000000cc') = 7, 'Custom: the owner''s value';
  assert (select count(*) from public.audit_logs where business_id = 'cc000000-0000-0000-0000-0000000000cc' and action = 'billing.concurrent_calls_set'
            and user_id = 'cc000000-0000-0000-0000-000000000001' and old_data ->> 'limit' is null and new_data ->> 'limit' = '7'
            and new_data ->> 'reason' = 'Contract of 1 Dec') = 1, 'one audit row with before, after and the reason';
  assert pg_temp.refused($q$select public.zella_admin_set_concurrent_calls('cc000000-0000-0000-0000-0000000000cc', 7, 'x')$q$, 'NOT_ALLOWED'), 'no session: refused';
end $$;
select 'PASS only a Zella Voice owner with two step sign in sets a Custom business''s value, with a reason, audited; others refused';
rollback;
