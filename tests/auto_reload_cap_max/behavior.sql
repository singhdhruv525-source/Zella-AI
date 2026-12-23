-- The auto reload monthly limit can't go above the plan's (owner decision PL4, 5 Dec 2026, D-106): Core $100, Nova
-- $300, Apex $600 from the price list; a Zella Voice owner may raise it for one business, audited; every other case
-- keeps today's $100,000. Needs the price list v11 applied first (run.sh). Fake values only (SEC-4). Rolled back.
-- now=1 (production now, run.sh): since sql/zella_spend_cap_owner.sql the answer also names the plan's own amount, and a
-- business whose plan has none (Custom, the old base and pro plans) has no maximum (D-277)
\set ON_ERROR_STOP on
\if :{?now}
\else
\set now 0
\endif
begin;
insert into auth.users (id, email, email_confirmed_at, invited_at) values   -- invited, not signed in: may be made an admin
  ('ad000000-0000-0000-0000-000000000001', 'owner@zella.test', now(), now()),
  ('ad000000-0000-0000-0000-000000000002', 'billing@zella.test', now(), now());
insert into auth.users (id, email, email_confirmed_at) values
  ('ad000000-0000-0000-0000-000000000011', 'core-owner@reload.test', now()),
  ('ad000000-0000-0000-0000-000000000012', 'core-admin@reload.test', now()),
  ('ad000000-0000-0000-0000-000000000021', 'nova-owner@reload.test', now()),
  ('ad000000-0000-0000-0000-000000000031', 'apex-owner@reload.test', now()),
  ('ad000000-0000-0000-0000-000000000041', 'base-owner@reload.test', now()),
  ('ad000000-0000-0000-0000-000000000051', 'custom-owner@reload.test', now());
insert into public.profiles (id) select id from auth.users where id::text like 'ad000000%' on conflict do nothing;
insert into public.platform_admins (user_id, role, is_active) values
  ('ad000000-0000-0000-0000-000000000001', 'zella_owner', true), ('ad000000-0000-0000-0000-000000000002', 'super_admin', true);
insert into public.businesses (id, name, timezone, is_active, onboarding_status) values
  ('ad000000-0000-0000-0000-0000000000c1', 'Core shop', 'UTC', true, 'active'), ('ad000000-0000-0000-0000-0000000000a5', 'Nova shop', 'UTC', true, 'active'),
  ('ad000000-0000-0000-0000-0000000000a1', 'Apex shop', 'UTC', true, 'active'), ('ad000000-0000-0000-0000-0000000000b0', 'Base shop', 'UTC', true, 'active'),
  ('ad000000-0000-0000-0000-0000000000cc', 'Custom shop', 'UTC', true, 'active');
insert into public.business_members (business_id, user_id, role, status) values
  ('ad000000-0000-0000-0000-0000000000c1', 'ad000000-0000-0000-0000-000000000011', 'owner', 'active'),
  ('ad000000-0000-0000-0000-0000000000c1', 'ad000000-0000-0000-0000-000000000012', 'admin', 'active'),
  ('ad000000-0000-0000-0000-0000000000a5', 'ad000000-0000-0000-0000-000000000021', 'owner', 'active'),
  ('ad000000-0000-0000-0000-0000000000a1', 'ad000000-0000-0000-0000-000000000031', 'owner', 'active'),
  ('ad000000-0000-0000-0000-0000000000b0', 'ad000000-0000-0000-0000-000000000041', 'owner', 'active'),
  ('ad000000-0000-0000-0000-0000000000cc', 'ad000000-0000-0000-0000-000000000051', 'owner', 'active');
insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, minutes, texts, emails, team_seats,
                                   phone_numbers, locations, languages, idempotency_key, values_hash, effective_from)
select b, 1, t, 'monthly', 10000, 200, 400, 1000, 2, 1, 1, array['en'], 'plan-key-' || t, md5(t), now() - interval '1 day'
  from (values ('ad000000-0000-0000-0000-0000000000c1'::uuid, 'core'), ('ad000000-0000-0000-0000-0000000000a5', 'nova'),
               ('ad000000-0000-0000-0000-0000000000a1', 'apex'), ('ad000000-0000-0000-0000-0000000000b0', 'base'),
               ('ad000000-0000-0000-0000-0000000000cc', 'custom')) v(b, t);
-- a Core business that saved $250 before this change
insert into public.auto_reload_settings (business_id, resource, enabled, threshold, pack_code, monthly_cap_cents)
values ('ad000000-0000-0000-0000-0000000000c1', 'texts', false, 50, 'texts_500', 25000);

create function pg_temp.refused(p_sql text, p_code text) returns boolean language plpgsql as $$
begin
  execute p_sql;
  return false;
exception when others then
  return sqlerrm like p_code || '%';
end $$;
create function pg_temp.as_user(p_user text, p_aal text default 'aal2') returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_user, 'role', 'authenticated', 'aal', p_aal)::text, true) $$;
create function pg_temp.save(p_biz text, p_cap bigint) returns text language sql as $$
  select public.zella_auto_reload_save(p_biz::uuid, 'minutes', true, 10, 'minutes_100', p_cap) ->> 'result' $$;

-- 1. each plan's highest, read by the business's owner
set local role authenticated;
select pg_temp.as_user('ad000000-0000-0000-0000-000000000011');
do $$ begin
  assert public.zella_auto_reload_cap_max('ad000000-0000-0000-0000-0000000000c1') - 'plan_default_cents' = '{"max_cents": 10000, "source": "plan"}', 'Core: $100';
  assert pg_temp.save('ad000000-0000-0000-0000-0000000000c1', 10000) = 'saved', 'Core: $100 saves';
  assert pg_temp.refused($q$select pg_temp.save('ad000000-0000-0000-0000-0000000000c1', 10001)$q$, 'CAP_ABOVE_PLAN'), 'Core: $100.01 is refused';
  assert pg_temp.refused($q$select public.zella_auto_reload_cap_max('ad000000-0000-0000-0000-0000000000a5')$q$, 'NOT_ALLOWED'), 'another business''s maximum: refused';
  assert pg_temp.refused($q$select pg_temp.save('ad000000-0000-0000-0000-0000000000a5', 100)$q$, 'NOT_ALLOWED'), 'another business''s save: refused as before';
end $$;
select pg_temp.as_user('ad000000-0000-0000-0000-000000000012');
do $$ begin
  assert pg_temp.refused($q$select public.zella_auto_reload_cap_max('ad000000-0000-0000-0000-0000000000c1')$q$, 'NOT_ALLOWED'), 'an admin of the business (not its owner): refused';
end $$;
select pg_temp.as_user('ad000000-0000-0000-0000-000000000021');
do $$ begin
  assert pg_temp.save('ad000000-0000-0000-0000-0000000000a5', 30000) = 'saved', 'Nova: $300 saves';
  assert pg_temp.refused($q$select pg_temp.save('ad000000-0000-0000-0000-0000000000a5', 30001)$q$, 'CAP_ABOVE_PLAN'), 'Nova: above $300 refused';
end $$;
select pg_temp.as_user('ad000000-0000-0000-0000-000000000031');
do $$ begin
  assert pg_temp.save('ad000000-0000-0000-0000-0000000000a1', 60000) = 'saved', 'Apex: $600 saves';
  assert pg_temp.refused($q$select pg_temp.save('ad000000-0000-0000-0000-0000000000a1', 60001)$q$, 'CAP_ABOVE_PLAN'), 'Apex: above $600 refused';
end $$;
select pg_temp.as_user('ad000000-0000-0000-0000-000000000041');
\if :now
do $$ begin
  assert public.zella_auto_reload_cap_max('ad000000-0000-0000-0000-0000000000b0') = '{"max_cents": null, "source": "none", "plan_default_cents": null}', 'base: no maximum';
  assert pg_temp.save('ad000000-0000-0000-0000-0000000000b0', 10000001) = 'saved', 'base: any amount saves';
end $$;
select pg_temp.as_user('ad000000-0000-0000-0000-000000000051');
do $$ begin
  assert public.zella_auto_reload_cap_max('ad000000-0000-0000-0000-0000000000cc') = '{"max_cents": null, "source": "none", "plan_default_cents": null}', 'Custom: no maximum';
end $$;
\else
do $$ begin
  assert public.zella_auto_reload_cap_max('ad000000-0000-0000-0000-0000000000b0') ->> 'source' = 'platform', 'base: today''s rule';
  assert pg_temp.save('ad000000-0000-0000-0000-0000000000b0', 10000000) = 'saved', 'base: $100,000 still saves';
  assert pg_temp.refused($q$select pg_temp.save('ad000000-0000-0000-0000-0000000000b0', 10000001)$q$, 'BAD_INPUT'), 'base: above $100,000 refused as before';
end $$;
select pg_temp.as_user('ad000000-0000-0000-0000-000000000051');
do $$ begin
  assert public.zella_auto_reload_cap_max('ad000000-0000-0000-0000-0000000000cc') - 'plan_default_cents' = '{"max_cents": 10000000, "source": "platform"}', 'Custom without a value set: today''s rule';
end $$;
\endif
select 'PASS Core $100, Nova $300, Apex $600 are the highest; base and Custom ' || case when :now = 1 then 'have none' else 'keep today''s $100,000' end || '; only the business''s owner reads it';

-- 2. a saved limit above the new maximum is kept as it was (DB-5)
reset role;
do $$ begin
  assert (select monthly_cap_cents from public.auto_reload_settings where business_id = 'ad000000-0000-0000-0000-0000000000c1' and resource = 'texts') = 25000,
    'the $250 saved before is not rewritten';
end $$;
select 'PASS a saved limit above the maximum is kept as it was, not rewritten';

-- 3. only a Zella Voice owner raises it for one business, with two step sign in and a reason, audited
set local role authenticated;
select pg_temp.as_user('ad000000-0000-0000-0000-000000000002');
do $$ begin
  assert pg_temp.refused($q$select public.zella_admin_set_auto_reload_cap_max('ad000000-0000-0000-0000-0000000000c1', 50000, 'asked for more')$q$, 'NOT_ALLOWED'), 'a super admin: refused';
end $$;
select pg_temp.as_user('ad000000-0000-0000-0000-000000000011');
do $$ begin
  assert pg_temp.refused($q$select public.zella_admin_set_auto_reload_cap_max('ad000000-0000-0000-0000-0000000000c1', 50000, 'asked for more')$q$, 'NOT_ALLOWED'), 'the business''s owner: refused';
end $$;
select pg_temp.as_user('ad000000-0000-0000-0000-000000000001', 'aal1');
do $$ begin
  assert pg_temp.refused($q$select public.zella_admin_set_auto_reload_cap_max('ad000000-0000-0000-0000-0000000000c1', 50000, 'asked for more')$q$, 'MFA_REQUIRED'), 'without two step sign in: refused';
end $$;
select pg_temp.as_user('ad000000-0000-0000-0000-000000000001');
\if :now
do $$ begin
  assert pg_temp.refused($q$select public.zella_admin_set_auto_reload_cap_max('ad000000-0000-0000-0000-0000000000c1', -1, 'asked for more')$q$, 'BAD_INPUT'), 'never below zero';
end $$;
\else
do $$ begin
  assert pg_temp.refused($q$select public.zella_admin_set_auto_reload_cap_max('ad000000-0000-0000-0000-0000000000c1', 10000001, 'asked for more')$q$, 'BAD_INPUT'), 'at most $100,000';
end $$;
\endif
do $$ begin
  assert pg_temp.refused($q$select public.zella_admin_set_auto_reload_cap_max('ad000000-0000-0000-0000-0000000000c1', 50000, '')$q$, 'REASON_REQUIRED'), 'a reason is required';
  assert public.zella_admin_set_auto_reload_cap_max('ad000000-0000-0000-0000-0000000000c1', 50000, 'Asked for more, 5 Dec') - 'plan_default_cents' = '{"result": "saved", "source": "override", "max_cents": 50000}', 'an owner raises Core to $500';
end $$;
select pg_temp.as_user('ad000000-0000-0000-0000-000000000011');
do $$ begin
  assert pg_temp.save('ad000000-0000-0000-0000-0000000000c1', 50000) = 'saved', 'the business can now save $500';
  assert pg_temp.refused($q$select pg_temp.save('ad000000-0000-0000-0000-0000000000c1', 50001)$q$, 'CAP_ABOVE_PLAN'), 'and no more';
end $$;
select pg_temp.as_user('ad000000-0000-0000-0000-000000000001');
do $$ begin
  assert public.zella_admin_set_auto_reload_cap_max('ad000000-0000-0000-0000-0000000000c1', null, 'Back to the plan') ->> 'source' = 'plan', 'cleared: the plan''s again';
end $$;
reset role;
do $$ begin
  assert (select count(*) from public.audit_logs where business_id = 'ad000000-0000-0000-0000-0000000000c1' and action = 'billing.auto_reload_cap_max_set'
            and user_id = 'ad000000-0000-0000-0000-000000000001') = 2, 'each change is audited';
  assert (select new_data ->> 'reason' from public.audit_logs where action = 'billing.auto_reload_cap_max_set' and new_data ->> 'max_cents' = '50000') = 'Asked for more, 5 Dec', 'with its reason';
  assert (select old_data ->> 'max_cents' from public.audit_logs where action = 'billing.auto_reload_cap_max_set' and new_data ->> 'max_cents' is null) = '50000', 'and the value before';
end $$;
select 'PASS only a Zella Voice owner with two step sign in raises one business''s highest, with a reason, audited; it can be cleared';

-- 4. the plan in effect is the one the current billing period started with, as every other plan limit reads it
-- (zella_plan_limits): a downgrade saved mid period lowers the highest only from the next billing date (CodeAnt, PR #289)
insert into public.subscriptions (business_id, status, billing_interval, current_period_start, current_period_end)
values ('ad000000-0000-0000-0000-0000000000a1', 'active', 'monthly', now() - interval '10 days', now() + interval '20 days');
insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, minutes, texts, emails, team_seats,
                                   phone_numbers, locations, languages, idempotency_key, values_hash, effective_from)
values ('ad000000-0000-0000-0000-0000000000a1', 2, 'core', 'monthly', 10000, 200, 400, 1000, 2, 1, 1, array['en'], 'plan-key-apex-down', md5('apex-down'), now() - interval '1 hour');
set local role authenticated;
select pg_temp.as_user('ad000000-0000-0000-0000-000000000031');
do $$ begin
  assert public.zella_auto_reload_cap_max('ad000000-0000-0000-0000-0000000000a1') - 'plan_default_cents' = '{"max_cents": 60000, "source": "plan"}', 'mid period after a downgrade: still Apex''s $600';
  assert pg_temp.save('ad000000-0000-0000-0000-0000000000a1', 60000) = 'saved', 'and $600 still saves';
end $$;
reset role;
update public.subscriptions set current_period_start = now() - interval '1 minute' where business_id = 'ad000000-0000-0000-0000-0000000000a1';
set local role authenticated;
do $$ begin
  assert public.zella_auto_reload_cap_max('ad000000-0000-0000-0000-0000000000a1') - 'plan_default_cents' = '{"max_cents": 10000, "source": "plan"}', 'from the next period: Core''s $100';
end $$;
reset role;
select 'PASS a downgrade lowers the highest from the next billing period, as the plan''s other limits do';
rollback;
