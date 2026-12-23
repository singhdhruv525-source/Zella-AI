-- Calls at the same time come from the plan (owner decision PL3, 5 Dec 2026, D-105): Core 2, Nova 5, Apex 10 from the
-- price list; Custom set per business by a Zella Voice owner (else the price list's Custom value); a business on
-- another tier (production's base and pro today) keeps today's rule. Needs the price list v11 applied first (run.sh).
-- Fake values only (SEC-4). One transaction, rolled back at the end.
\set ON_ERROR_STOP on
begin;
insert into auth.users (id, email, email_confirmed_at, invited_at) values   -- invited, not signed in yet: may be made an admin
  ('cc000000-0000-0000-0000-000000000001', 'owner@zella.test', now(), now()),
  ('cc000000-0000-0000-0000-000000000002', 'billing@zella.test', now(), now()),
  ('cc000000-0000-0000-0000-000000000003', 'bizowner@calls.test', now(), null),
  ('cc000000-0000-0000-0000-000000000004', 'bizviewer@calls.test', now(), null),
  ('cc000000-0000-0000-0000-000000000005', 'bizstaff@calls.test', now(), null);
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
  ('cc000000-0000-0000-0000-0000000000cc', 'cc000000-0000-0000-0000-000000000003', 'owner', 'active'),
  ('cc000000-0000-0000-0000-0000000000cc', 'cc000000-0000-0000-0000-000000000004', 'viewer', 'active'),
  ('cc000000-0000-0000-0000-0000000000cc', 'cc000000-0000-0000-0000-000000000005', 'staff', 'active');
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

-- 1b. the plan in force is the one the current billing period started with, as zella_plan_limits reads it: a change
--     saved during a paid period applies from the next one (CodeAnt P2 on #287). Apex, then Core saved an hour ago in
--     a period that began 5 days ago: still Apex's 10. Custom, then Core saved mid-period: still Custom for the setter
--     (checked in section 3). Before any period, the latest saved version, as zella_plan_limits.
insert into public.plans (id, name, slug, is_active) values ('cc000000-0000-0000-0000-0000000000e1', 'Shared', 'cc-shared', true);
insert into public.businesses (id, name, timezone, is_active, onboarding_status) values
  ('cc000000-0000-0000-0000-0000000000d2', 'Downgrade shop', 'UTC', true, 'active'),
  ('cc000000-0000-0000-0000-0000000000d3', 'Custom then core shop', 'UTC', true, 'active'),
  ('cc000000-0000-0000-0000-0000000000d4', 'No period yet shop', 'UTC', true, 'active');
insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, minutes, texts, emails, team_seats,
                                   phone_numbers, locations, languages, idempotency_key, values_hash, effective_from)
select b, v, t, 'monthly', 10000, 200, 400, 1000, 2, 1, 1, array['en'], 'plan-key-' || b || '-' || v, md5(b::text || v), e
  from (values ('cc000000-0000-0000-0000-0000000000d2'::uuid, 1, 'apex', now() - interval '10 days'),
               ('cc000000-0000-0000-0000-0000000000d2', 2, 'core', now() - interval '1 hour'),
               ('cc000000-0000-0000-0000-0000000000d3', 1, 'custom', now() - interval '10 days'),
               ('cc000000-0000-0000-0000-0000000000d3', 2, 'core', now() - interval '1 hour'),
               ('cc000000-0000-0000-0000-0000000000d4', 1, 'apex', now() - interval '10 days'),
               ('cc000000-0000-0000-0000-0000000000d4', 2, 'core', now() - interval '1 hour')) x(b, v, t, e);
insert into public.subscriptions (business_id, plan_id, status, billing_interval, current_period_start, current_period_end)
select b, 'cc000000-0000-0000-0000-0000000000e1', 'active', 'monthly', now() - interval '5 days', now() + interval '25 days'
  from (values ('cc000000-0000-0000-0000-0000000000d2'::uuid), ('cc000000-0000-0000-0000-0000000000d3')) x(b);
do $$ begin
  assert public.zella_concurrent_call_limit('cc000000-0000-0000-0000-0000000000d2') = 10, 'a downgrade saved mid-period: the period''s Apex 10 until the next period';
  assert public.zella_concurrent_call_limit('cc000000-0000-0000-0000-0000000000d4') = 2, 'no period yet: the latest saved version (Core 2), as zella_plan_limits';
end $$;
select 'PASS the plan in force is the one the current period started with; before any period, the latest saved version';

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
  assert pg_temp.refused($q$select public.zella_admin_set_concurrent_calls('cc000000-0000-0000-0000-0000000000d4', 7, 'contract')$q$, 'NOT_CUSTOM'), 'Core saved before any period: not Custom';
  assert (public.zella_admin_set_concurrent_calls('cc000000-0000-0000-0000-0000000000d3', 9, 'Contract until renewal') ->> 'limit')::int = 9, 'Custom for this period, though Core is saved for the next: an owner sets it';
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
            and new_data = '{"limit": 7, "reason_given": true}'::jsonb) = 1, 'one audit row with before, after and only that a reason was given (TEN-9)';
  assert (select count(*) from public.audit_logs where business_id = 'cc000000-0000-0000-0000-0000000000cc'
            and (coalesce(old_data::text, '') || coalesce(new_data::text, '')) like '%Contract of 1 Dec%') = 0, 'the reason text is in no business audit row';
  assert (select count(*) from public.concurrent_call_limit_reasons where business_id = 'cc000000-0000-0000-0000-0000000000cc'
            and set_by = 'cc000000-0000-0000-0000-000000000001' and old_limit is null and new_limit = 7 and reason = 'Contract of 1 Dec'
            and audit_log_id = (select a.id from public.audit_logs a where a.business_id = 'cc000000-0000-0000-0000-0000000000cc' and a.action = 'billing.concurrent_calls_set')) = 1,
         'the reason is kept with its audit row, in the record only Zella Voice owners read';
  assert pg_temp.refused($q$select public.zella_admin_set_concurrent_calls('cc000000-0000-0000-0000-0000000000cc', 7, 'x')$q$, 'NOT_ALLOWED'), 'no session: refused';
end $$;
select 'PASS only a Zella Voice owner with two step sign in sets a Custom business''s value, with a reason, audited; others refused';

-- 4. the reason is the Zella Voice owner's own words: the business's viewer, staff and owner see the change and that a
--    reason was given, never the reason (TEN-9, CodeAnt and the tenant review on #287); a Zella Voice owner reads it
set local role authenticated;
do $$
declare u text; n integer; seen integer;
begin
  foreach u in array array['cc000000-0000-0000-0000-000000000004', 'cc000000-0000-0000-0000-000000000005', 'cc000000-0000-0000-0000-000000000003'] loop
    perform set_config('request.jwt.claims', json_build_object('sub', u, 'role', 'authenticated', 'aal', 'aal2')::text, true);
    select count(*), count(*) filter (where (coalesce(old_data::text, '') || coalesce(new_data::text, '')) like '%Contract of 1 Dec%') into n, seen
      from public.audit_logs where business_id = 'cc000000-0000-0000-0000-0000000000cc' and action = 'billing.concurrent_calls_set';
    assert n = 1 and seen = 0, format('member %s sees the audit row (%s) but not the reason (%s)', u, n, seen);
    assert pg_temp.refused($q$select count(*) from public.concurrent_call_limit_reasons$q$, 'permission denied'), format('member %s can''t read the reasons table', u);
    assert pg_temp.refused($q$select public.zella_admin_concurrent_call_reasons('cc000000-0000-0000-0000-0000000000cc')$q$, 'NOT_ALLOWED'), format('member %s can''t call the reader', u);
  end loop;
  perform set_config('request.jwt.claims', '{"sub":"cc000000-0000-0000-0000-000000000002","role":"authenticated","aal":"aal2"}', true);
  assert pg_temp.refused($q$select public.zella_admin_concurrent_call_reasons('cc000000-0000-0000-0000-0000000000cc')$q$, 'NOT_ALLOWED'), 'a super admin who is not an owner can''t read it';
  perform set_config('request.jwt.claims', '{"sub":"cc000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal1"}', true);
  assert pg_temp.refused($q$select public.zella_admin_concurrent_call_reasons('cc000000-0000-0000-0000-0000000000cc')$q$, 'MFA_REQUIRED'), 'an owner without two step sign in can''t read it';
  perform set_config('request.jwt.claims', '{"sub":"cc000000-0000-0000-0000-000000000001","role":"authenticated","aal":"aal2"}', true);
  assert public.zella_admin_concurrent_call_reasons('cc000000-0000-0000-0000-0000000000cc') #>> '{0,reason}' = 'Contract of 1 Dec', 'a Zella Voice owner reads the reason';
  assert jsonb_array_length(public.zella_admin_concurrent_call_reasons('cc000000-0000-0000-0000-0000000000c1')) = 0, 'another business: none of these reasons';
  -- pages never skip a reason that shares its time with the last one shown (CodeAnt P2 on #287): the cursor is the
  -- time and the id. Two more changes in this transaction, so all three reasons have the same created_at (now()).
  perform public.zella_admin_set_concurrent_calls('cc000000-0000-0000-0000-0000000000cc', 8, 'Second change');
  perform public.zella_admin_set_concurrent_calls('cc000000-0000-0000-0000-0000000000cc', 9, 'Third change');
  declare p1 jsonb; p2 jsonb; p3 jsonb;
  begin
    p1 := public.zella_admin_concurrent_call_reasons('cc000000-0000-0000-0000-0000000000cc', p_limit => 2);
    p2 := public.zella_admin_concurrent_call_reasons('cc000000-0000-0000-0000-0000000000cc', p_before => (p1 #>> '{1,at}')::timestamptz,
                                                     p_limit => 2, p_before_id => (p1 #>> '{1,id}')::uuid);
    p3 := public.zella_admin_concurrent_call_reasons('cc000000-0000-0000-0000-0000000000cc', p_before => (p2 #>> '{0,at}')::timestamptz,
                                                     p_limit => 2, p_before_id => (p2 #>> '{0,id}')::uuid);
    assert jsonb_array_length(p1) = 2 and jsonb_array_length(p2) = 1 and jsonb_array_length(p3) = 0,
           format('pages of 2: 2, then 1, then none (got %s, %s, %s)', jsonb_array_length(p1), jsonb_array_length(p2), jsonb_array_length(p3));
    assert (select count(distinct x ->> 'id') from jsonb_array_elements(p1 || p2) x) = 3
       and (select array_agg(x ->> 'reason' order by x ->> 'reason') from jsonb_array_elements(p1 || p2) x)
           = array['Contract of 1 Dec', 'Second change', 'Third change'], 'every reason once, none skipped across the tie';
    assert (select count(distinct x ->> 'at') from jsonb_array_elements(p1 || p2) x) = 1, 'the three reasons share one time (the tie this case needs)';
  end;
end $$;
reset role;
do $$ begin
  assert not has_table_privilege('anon', 'public.concurrent_call_limit_reasons', 'select'), 'anon can''t read the reasons table';
  assert not has_function_privilege('anon', 'public.zella_admin_concurrent_call_reasons(uuid,timestamptz,integer,uuid)', 'execute'), 'anon can''t call the reader';
  -- row security on, not forced: like every other table here, so the two functions (security definer, run as the
  -- table's owner) keep working where the owner has no BYPASSRLS; no grant and no permissive policy keep members out
  assert (select relrowsecurity and not relforcerowsecurity from pg_class where oid = 'public.concurrent_call_limit_reasons'::regclass), 'row security on, not forced';
  assert (select string_agg(policyname || ':' || permissive, ',') from pg_policies where schemaname = 'public' and tablename = 'concurrent_call_limit_reasons')
         = 'zella_mfa_required:RESTRICTIVE', 'only the platform''s two step sign in policy, as on every table (no policy lets anyone read)';
end $$;
select 'PASS the business''s viewer, staff and owner see that a reason was given, never the reason; only a Zella Voice owner with two step sign in reads it';
rollback;
