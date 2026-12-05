-- Zella Voice: the Create Business plan step, finished (owner approval of the plan step design and owner decisions of
-- 4 Dec 2026; REQ-BIL-01, ARCHITECTURE §17.1a, §23.1f; BIL-1, BIZ-7, NN-6, ARC-7, SEC-18, DB-3, DB-13).
-- Purpose:
--   1. The Stripe guard, merged. sql/zella_stripe_plan_guard.sql (built, never applied) and sql/zella_plan_catalog_lock.sql
--      refuse each other in either order (each pins the version of zella_admin_plan_save and zella_admin_plan_get it
--      replaces). This file supersedes the guard: on the catalog-locked functions, zella_admin_plan_save refuses a new
--      plan version or Custom request while the business has a Stripe subscription that isn't cancelled or expired
--      (STRIPE_PLAN_MANAGED; checked after the retry checks, so a retry of a save already made still answers duplicate),
--      and zella_admin_custom_plan_decide refuses to approve one then too (Stripe may have started after the request).
--      Both also refuse while a Stripe Checkout for the business is in flight (CHECKOUT_IN_PROGRESS): before Stripe's
--      subscription row exists, billing_checkouts preparing, open, expiring or completed (Stripe took the payment, our
--      first invoice.paid not processed yet) means Stripe may bill the plan the checkout started for. One rule,
--      zella_billing_checkout_in_flight (server only); the business row lock serializes it with a checkout start.
--      Expired, failed and paid checkouts don't hold the plan. zella_admin_plan_get says checkout_in_progress.
--   2. The plan step's one read: zella_admin_plan_get adds stripe_managed, read_only_reason (no_permission,
--      stripe_managed, checkout_in_progress or null), can_set_trial, options (zella_plan_step_options: Core, Nova and Apex, monthly and yearly,
--      priced by zella_plan_evaluate_internal itself, so what is shown is exactly what is saved; Custom's from prices,
--      defaults, minimum and needs_approval), custom_request (the newest request with its status and the written reason
--      when below the minimum), and each version's id (supersedes sql/zella_admin_plan_version_ids.sql on the
--      business-manage branches).
--   3. Owner decisions of 4 Dec 2026:
--      - Trial: no plan includes one (trial_enabled defaults to false); only an approver turns a trial on, on any plan
--        (TRIAL_OWNER_ONLY for anyone else). A trial already on in the plan in force may be kept by a later save.
--      - Discounts: every plan-fee discount waits for an approver: billing_discount_policy.approval_above_bp becomes 0
--        (default 0), and zella_admin_discount_policy_save accepts only 0 (INVALID_INPUT otherwise). The value before
--        is kept in zella_function_archive for the rollback. The approvers' alert (zella_discount_approval_request)
--        now says "Every discount needs approval".
--      - Profit check (D-72): costs and margins only for the Zella Voice owner and the partner (costs_visible), never
--        for a delegated approver (an admin granted approvals.decide) or any other admin, in zella_plan_evaluate,
--        zella_admin_plan_get, zella_admin_plan_save and zella_admin_approvals_page. One rule, zella_can_see_costs:
--        zella_platform_approver_kind(user) is 'owner' or 'partner' when sql/zella_platform_approvers.sql is applied;
--        until it is (built, not applied), it fails closed to the Zella Voice owner only (zella_is_zella_owner).
--        Delegated approvers still approve trials, Custom prices and discounts; only the cost and profit fields are hidden.
--      - Custom below the minimum: the minimum is at least eligibility_min_users users AND (at least
--        eligibility_min_locations locations OR at least eligibility_min_minutes minutes a month) (price list v11: 10,
--        4, 3,000; confirmed by the owner, 4 Dec 2026). Below it,
--        zella_plan_evaluate_internal warns custom_below_minimum; the save needs a written reason (5 to 500 characters,
--        acknowledgement custom_below_minimum) or refuses CUSTOM_REASON_REQUIRED. The reason is kept on the request
--        (acknowledged_warnings), in its audit record (below_minimum_reason), on the approved plan version, in the
--        approvers' list (detail.below_minimum_reason) and in the plan step's read.
--        Approval checks the minimum again on the price list in force: a request below it now (the minimum was raised
--        after it was made) needs a written reason. The requester's counts; without one, the approver writes it while
--        approving (owner, 4 Dec 2026, option A): zella_admin_custom_plan_decide(uuid, text, text, text), the fourth
--        argument the reason, 5 to 500 characters once trimmed (CUSTOM_REASON_REQUIRED without, INVALID_INPUT over 500).
--        It is added to the request's acknowledged_warnings with given_by and given_on (a requester's reason is never
--        replaced), kept on the approved version and in the billing.custom_plan_decided audit record
--        (below_minimum_reason, below_minimum_reason_by; DB-13). It can still be declined without one. The
--        three-argument function stays for its callers and calls the four-argument one with no reason.
--        The minimum is the BUSINESS'S real size, never the allowances typed (owner, 4 Dec 2026): a Custom request must
--        state business_users (1 to 100,000), business_locations (1 to 10,000) and business_minutes_per_month (0 to
--        10,000,000), whole numbers (INVALID_PLAN otherwise). Users and locations count as the greater of the stated
--        figure and what the business has today (zella_business_actuals: active members; active locations once
--        sql/zella_locations.sql is applied), set by the server only (a caller's business_actuals is ignored;
--        zella_plan_evaluate takes an optional business_id). The size and the actuals are kept with the request's
--        values, so the audit record, the approvers' list and custom_request show them.
--      - "Why Custom": a Custom request must carry custom_reason, text of 5 to 1,000 characters once trimmed (INVALID_PLAN
--        with custom_reason in errors otherwise); kept with the request's values (audit, approvers' list, custom_request).
--        Ready plans ignore it.
--      - A Custom plan can have a plan-fee discount, approved like every discount (owner, 4 Dec 2026; nothing refuses it).
--      - Who approves Custom prices, discounts and trials: one rule, zella_can_approve (a Zella Voice owner, or the
--        admin the owner granted approvals.decide). sql/zella_platform_approvers.sql (the partner) is built, not
--        applied; when it is, zella_can_approve should ask it, so all three follow at once (ARC-7).
--      - Spanish has no price: nothing here or in the price list prices a language (tested).
--   4. CodeRabbit review 6201866631 on #227: approval checks the minimum on the business's size today
--      (zella_business_actuals), never the snapshot kept with the request (the request's values stay unchanged); a
--      Core, Nova or Apex save that names catalog_version (the price list version the admin reviewed) is refused
--      PRICE_LOCKED when another version is current; zella_plan_step_options adds each tier's published limits
--      (concurrent_calls, crm_contacts, max_call_minutes, automation_runs, custom_fields, spend_limit_cents: "unlimited"
--      when uncapped, absent when not set); zella_admin_plan_discount_set's retry (duplicate) and unchanged answers name
--      the approval of the discount they refer to, so one still waiting is never shown as saved. CodeAnt on #227: a
--      below-minimum reason over 500 characters is refused (INVALID_PLAN, detail custom_below_minimum), never cut short.
-- Dependencies: sql/zella_pricing_v11.sql ... sql/zella_pricing_versions.sql (docs/admin/DEPLOY_ORDER.md, Plans and
-- offers steps 1 to 9; built, not applied: apply them first). This is step 9a.
-- Who can do what after it: billing.manage saves Core, Nova and Apex from the price list and asks for Custom; only an
-- approver turns a trial on, approves a Custom price or a discount (never their own); only the Zella Voice owner and the
-- partner see costs and profit (D-72); billing.view reads.
-- Business members get nothing new.
-- Version guard (DB-3): each function changed must be the version zella_plan_catalog_lock.sql / zella_plan_discount_rule.sql
-- left (md5 below) or exactly this file's; the function it makes absent or this file's. Otherwise VERSION_MISMATCH and
-- nothing changes. Safe to run twice (DB-2). Runs only at read committed (ISOLATION_REQUIRED) and takes the billing chain
-- lock (zella_billing_chain) before the version check, so an apply and a rollback that overlap run one after the other.
-- Verify: tests/plan_step_guard/run.sh. Rollback: sql/rollback/zella_plan_step_guard_rollback.sql (restores every function
-- and the discount threshold exactly, its column default included, or no default; keeps every request, plan version
-- and discount, DB-4).
-- Needs the owner's approval before it is applied to production (NN-4). Nothing here calls Stripe or charges anyone.
begin;
-- read committed only, so the version check after the lock sees what an earlier apply or rollback committed
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));   -- the billing chain lock: one apply or rollback of the chain at a time (docs/admin/DEPLOY_ORDER.md)

create or replace function pg_temp.zella_plan_step_swap(p_sig text, p_md5 text, p_old text, p_new text) returns void
language plpgsql as $$
declare d text := pg_get_functiondef(p_sig::regprocedure);
begin
  if position(p_new in d) > 0 then return; end if;
  if md5(d) <> p_md5 and not exists (select 1 from public.zella_function_archive a where a.migration = 'zella_plan_step_guard'
                                       and a.signature = p_sig and a.definition_md5 = p_md5) then
    raise exception 'VERSION_MISMATCH: % is not a version this file was written for', p_sig;
  end if;
  if (length(d) - length(replace(d, p_old, ''))) / length(p_old) <> 1 then raise exception 'VERSION_MISMATCH: % block not found once', p_sig; end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  values ('zella_plan_step_guard', p_sig, d, md5(d)) on conflict (migration, signature) do nothing;
  execute replace(d, p_old, p_new);
end $$;

do $$
declare s text;
  -- [the version this file was written against, this file's version]
  changed constant jsonb := '{
    "public.zella_plan_evaluate_internal(jsonb)": ["4471415fa820f2989957f50521a6d2f5", "8374ce32766ae16d1f6f23f7edf5b098"],
    "public.zella_plan_evaluate(jsonb)": ["5600b52b78fae899728f2b7ec97b22d8", "8e8aac29b2af7049ff42563941865d39"],
    "public.zella_admin_plan_save(uuid,jsonb,jsonb,text)": ["6447fcf1487134aa0b22cc1b07c6911d", "cd933153048125f9e3973829538ed054"],
    "public.zella_admin_plan_get(uuid)": ["667ee782ea52c23eee80b8efb94aaf3f", "f69e75dc15d056a321086ab9bdbbe42a"],
    "public.zella_admin_custom_plan_decide(uuid,text,text)": ["165fca3d1e636f76ff5651154a3cb00b", "2e447fd831f96b62a2c12cb6b79f2599"],
    "public.zella_admin_approvals_page(jsonb)": ["e1fc20f4c526a7c089919d8db004019b", "464d1b21630557eff78caeba16f14e64"],
    "public.zella_admin_discount_policy_save(jsonb)": ["1d0158d5e78d19293b4b42633c3d6d0a", "067da21422ab7713a12054700d815203"],
    "public.zella_discount_approval_request(uuid,text,uuid,uuid,integer,bigint,text,uuid)": ["33ce4cf01c5ea5cc29a4609d220eb6ab", "0d86e2ef3e0a25489c054d5d548b3f8d"],
    "public.zella_admin_plan_discount_set(uuid,integer,text)": ["607ffb394eb043ec388a537565c4d6f6", "a96e5766eb4cbc88e705ada6a2c105dc"]
  }';
  owned constant jsonb := '{"public.zella_plan_step_options()": "dc6e24b050abc34ffacd2d8e2a7552aa", "public.zella_business_actuals(uuid)": "404374e151560a3adb00d1fa2434a996",
                            "public.zella_can_see_costs()": "1d6671eb7a8743ddddaf293b3eae9992",
                            "public.zella_billing_checkout_in_flight(uuid)": "c43f2a61202b650b095159402d088569",
                            "public.zella_admin_custom_plan_decide(uuid,text,text,text)": "49bab5399c6f4bc2090751369626149a"}';
begin
  if to_regclass('public.zella_function_archive') is null or to_regclass('public.custom_plan_requests') is null
     or to_regclass('public.billing_discount_policy') is null or to_regclass('public.billing_checkouts') is null
     or to_regprocedure('public.zella_admin_pricing_publish(text,text,timestamp with time zone,text,text)') is null then
    raise exception 'VERSION_MISMATCH: apply the Plans and offers files 1 to 9 first (docs/admin/DEPLOY_ORDER.md)';
  end if;
  for s in select jsonb_object_keys(changed) loop
    if md5(pg_get_functiondef(s::regprocedure)) not in (changed -> s ->> 0, changed -> s ->> 1) then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'VERSION_MISMATCH: a different % already exists', s;
    end if;
  end loop;
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 1. Every plan-fee discount waits for an approver (the threshold before is kept for the rollback)
-- ---------------------------------------------------------------------------------------------------------------
insert into public.zella_function_archive (migration, signature, definition, definition_md5)
select 'zella_plan_step_guard', 'data:billing_discount_policy.approval_above_bp',
       jsonb_build_object('value', p.approval_above_bp,
                          'default', (select column_default from information_schema.columns where table_schema = 'public'
                                       and table_name = 'billing_discount_policy' and column_name = 'approval_above_bp'))::text,
       md5(p.approval_above_bp::text)
  from public.billing_discount_policy p where p.id
on conflict (migration, signature) do nothing;
update public.billing_discount_policy set approval_above_bp = 0 where id and approval_above_bp <> 0;
alter table public.billing_discount_policy alter column approval_above_bp set default 0;
select pg_temp.zella_plan_step_swap('public.zella_admin_discount_policy_save(jsonb)', '1d0158d5e78d19293b4b42633c3d6d0a',
  $o$"approval_above_bp": [0, 10000]$o$,
  $n$"approval_above_bp": [0, 0]$n$);
-- the approvers' alert says the rule as it now is
select pg_temp.zella_plan_step_swap('public.zella_discount_approval_request(uuid,text,uuid,uuid,integer,bigint,text,uuid)', '33ce4cf01c5ea5cc29a4609d220eb6ab',
  $o$'A discount above the approval limit was entered. It applies only once$o$,
  $n$'Every discount needs approval. A discount was entered; it applies only once$n$);
-- CodeRabbit on #227: a retry (the same key) or an unchanged entry answers the approval of the discount it refers to
-- (its newest approval, or null when none was needed), so a discount still waiting is never shown as saved
select pg_temp.zella_plan_step_swap('public.zella_admin_plan_discount_set(uuid,integer,text)', '607ffb394eb043ec388a537565c4d6f6',
  $o$return jsonb_build_object('result', 'duplicate', 'discount_id', dup.id, 'percent_bp', dup.percent_bp,$o$,
  $n$return jsonb_build_object('result', 'duplicate', 'discount_id', dup.id, 'percent_bp', dup.percent_bp,   /* zella_plan_step_guard */
                              'approval', (select jsonb_build_object('id', a.id, 'status', a.status) from public.discount_approvals a
                                            where a.plan_discount_id = dup.id order by a.requested_at desc, a.id desc limit 1),$n$);
select pg_temp.zella_plan_step_swap('public.zella_admin_plan_discount_set(uuid,integer,text)', '607ffb394eb043ec388a537565c4d6f6',
  $o$return jsonb_build_object('result', 'unchanged', 'discount_id', rec.discount_id, 'percent_bp', rec.percent_bp,$o$,
  $n$return jsonb_build_object('result', 'unchanged', 'discount_id', rec.discount_id, 'percent_bp', rec.percent_bp,   /* zella_plan_step_guard */
                              'approval', (select jsonb_build_object('id', a.id, 'status', a.status) from public.discount_approvals a
                                            where a.plan_discount_id = rec.discount_id order by a.requested_at desc, a.id desc limit 1),$n$);
select pg_temp.zella_plan_step_swap('public.zella_admin_plan_discount_set(uuid,integer,text)', '607ffb394eb043ec388a537565c4d6f6',
  $o$return jsonb_build_object('result', 'unchanged', 'discount_id', prev.id, 'percent_bp', p_percent_bp,$o$,
  $n$return jsonb_build_object('result', 'unchanged', 'discount_id', prev.id, 'percent_bp', p_percent_bp,   /* zella_plan_step_guard */
                              'approval', (select jsonb_build_object('id', a.id, 'status', a.status) from public.discount_approvals a
                                            where a.plan_discount_id = prev.id order by a.requested_at desc, a.id desc limit 1),$n$);

-- ---------------------------------------------------------------------------------------------------------------
-- 2. Custom below the minimum: a caution the save turns into a required reason
-- ---------------------------------------------------------------------------------------------------------------
select pg_temp.zella_plan_step_swap('public.zella_plan_evaluate_internal(jsonb)', '4471415fa820f2989957f50521a6d2f5',
  $o$v_unit numeric;$o$,
  $n$v_unit numeric; v_size jsonb;   /* zella_plan_step_guard */$n$);
select pg_temp.zella_plan_step_swap('public.zella_plan_evaluate_internal(jsonb)', '4471415fa820f2989957f50521a6d2f5',
$o$  if (v ->> 'minutes')::numeric > (s ->> 'max_minutes_warning')::numeric then
$o$, $n$  -- zella_plan_step_guard (owner, 4 Dec 2026): Custom below the minimum, (users AND locations) OR minutes a month, needs
  -- a written reason. The minimum is the BUSINESS'S size, never the allowances typed: the greater of the users and
  -- locations stated and what the business has today (business_actuals, set by the server only), and the minutes a
  -- month stated. A minimum missing from the price list counts as not met (fails closed)
  if v ->> 'tier' = 'custom' then
    select jsonb_object_agg(limit_key, value) into lim from public.pricing_plan_limits
     where catalog_version = cv and plan_code = pp.plan_code and limit_key in ('eligibility_min_users', 'eligibility_min_locations', 'eligibility_min_minutes');
    v_size := jsonb_build_object(
      'users', greatest((v ->> 'business_users')::bigint, (v #>> '{business_actuals,users}')::bigint),
      'locations', greatest((v ->> 'business_locations')::bigint, (v #>> '{business_actuals,locations}')::bigint),
      'minutes_per_month', (v ->> 'business_minutes_per_month')::bigint);
    if not coalesce((v_size ->> 'users')::bigint >= (lim ->> 'eligibility_min_users')::bigint
                    and ((v_size ->> 'locations')::bigint >= (lim ->> 'eligibility_min_locations')::bigint
                         or (v_size ->> 'minutes_per_month')::bigint >= (lim ->> 'eligibility_min_minutes')::bigint), false) then
      w := w || jsonb_build_object('code', 'custom_below_minimum', 'level', 'caution', 'business_size', v_size, 'minimum', jsonb_build_object(
        'min_users', lim -> 'eligibility_min_users', 'min_locations', lim -> 'eligibility_min_locations', 'min_minutes', lim -> 'eligibility_min_minutes'));
    end if;
  end if;
  if (v ->> 'minutes')::numeric > (s ->> 'max_minutes_warning')::numeric then
$n$);
select pg_temp.zella_plan_step_swap('public.zella_plan_evaluate_internal(jsonb)', '4471415fa820f2989957f50521a6d2f5',
$o$  if cardinality(e) > 0 then
$o$, $n$  -- zella_plan_step_guard (owner, 4 Dec 2026): a Custom request states the business's size: users and locations it has
  -- (1 to 100,000 and 1 to 10,000) and the minutes a month it expects (0 to 10,000,000), whole numbers, all required
  if p_values ->> 'tier' = 'custom' then
    foreach k in array array['business_users', 'business_locations', 'business_minutes_per_month'] loop
      if coalesce(jsonb_typeof(p_values -> k), '') <> 'number' or coalesce(p_values ->> k, '') !~ '^[0-9]{1,8}$'
         or (p_values ->> k)::bigint not between ('{"business_users": [1, 100000], "business_locations": [1, 10000], "business_minutes_per_month": [0, 10000000]}'::jsonb -> k ->> 0)::bigint
                                            and ('{"business_users": [1, 100000], "business_locations": [1, 10000], "business_minutes_per_month": [0, 10000000]}'::jsonb -> k ->> 1)::bigint then
        e := e || k;
      else
        v := v || jsonb_build_object(k, (p_values ->> k)::bigint);
      end if;
    end loop;
    -- "Why Custom" (owner, 4 Dec 2026): required text, 5 to 1,000 characters once trimmed
    if coalesce(jsonb_typeof(p_values -> 'custom_reason'), '') <> 'string' or length(btrim(p_values ->> 'custom_reason')) not between 5 and 1000 then
      e := e || 'custom_reason'::text;
    else
      v := v || jsonb_build_object('custom_reason', btrim(p_values ->> 'custom_reason'));
    end if;
    -- what the business has today, only as the server set it (callers strip anything else)
    if jsonb_typeof(p_values -> 'business_actuals') = 'object' then
      v := v || jsonb_build_object('business_actuals', jsonb_build_object(
        'users', case when jsonb_typeof(p_values #> '{business_actuals,users}') = 'number' then p_values #> '{business_actuals,users}' end,
        'locations', case when jsonb_typeof(p_values #> '{business_actuals,locations}') = 'number' then p_values #> '{business_actuals,locations}' end));
    end if;
  end if;
  if cardinality(e) > 0 then
$n$);

-- ---------------------------------------------------------------------------------------------------------------
-- 3. Costs and margins for the Zella Voice owner and the partner only (D-72), never a delegated approver
-- ---------------------------------------------------------------------------------------------------------------
-- the one rule (ARC-7). The partner rule (sql/zella_platform_approvers.sql) is built, not applied: until
-- zella_platform_approver_kind exists, only the Zella Voice owner sees costs (fails closed, SEC-9). Server only.
create or replace function public.zella_can_see_costs() returns boolean
language plpgsql stable security definer set search_path = public as $$
declare v_kind text;
begin
  if auth.uid() is null then return false; end if;
  if to_regprocedure('public.zella_platform_approver_kind(uuid)') is null then
    return coalesce(public.zella_is_zella_owner(), false);
  end if;
  execute 'select public.zella_platform_approver_kind($1)' into v_kind using auth.uid();
  return coalesce(v_kind in ('owner', 'partner'), false);
end $$;
revoke all on function public.zella_can_see_costs() from public, anon, authenticated;

select pg_temp.zella_plan_step_swap('public.zella_plan_evaluate(jsonb)', '5600b52b78fae899728f2b7ec97b22d8',
  $o$  if auth.uid() is null or public.zella_is_zella_owner() then$o$,
  $n$  if auth.uid() is null or public.zella_can_see_costs() /* zella_plan_step_guard: costs for the owner and the partner only (D-72) */ then$n$);
select pg_temp.zella_plan_step_swap('public.zella_plan_evaluate(jsonb)', '5600b52b78fae899728f2b7ec97b22d8',
  $o$  r := public.zella_plan_evaluate_internal(p_values);$o$,
  $n$  -- zella_plan_step_guard: the business's real size comes from the server only; business_id (optional) names it
  p_values := p_values - 'business_actuals';
  if coalesce(p_values ->> 'business_id', '') ~ '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$' then
    p_values := p_values || jsonb_build_object('business_actuals', public.zella_business_actuals((p_values ->> 'business_id')::uuid));
  end if;
  r := public.zella_plan_evaluate_internal(p_values - 'business_id');$n$);
select pg_temp.zella_plan_step_swap('public.zella_admin_approvals_page(jsonb)', 'e1fc20f4c526a7c089919d8db004019b',
  $o$v_owner boolean := public.zella_is_zella_owner();$o$,
  $n$v_owner boolean := public.zella_can_see_costs();   /* zella_plan_step_guard: costs for the owner and the partner only (D-72) */$n$);
select pg_temp.zella_plan_step_swap('public.zella_admin_approvals_page(jsonb)', 'e1fc20f4c526a7c089919d8db004019b',
  $o$           (c.plan_values - 'contact_limits') || case when v_owner then jsonb_build_object('estimate', c.estimate) else '{}'::jsonb end$o$,
  $n$           (c.plan_values - 'contact_limits') || case when v_owner then jsonb_build_object('estimate', c.estimate) else '{}'::jsonb end
           || jsonb_build_object('below_minimum_reason', (select a ->> 'reason' from jsonb_array_elements(c.acknowledged_warnings) a
                                                          where a ->> 'code' = 'custom_below_minimum' limit 1))$n$);

-- ---------------------------------------------------------------------------------------------------------------
-- 3a. A Stripe Checkout in flight holds the plan (one rule, ARC-7)
-- ---------------------------------------------------------------------------------------------------------------
-- Before Stripe's subscription row exists, a Checkout can already be paid: billing_checkouts preparing, open, expiring
-- (being expired at Stripe, may still be paid) or completed (Stripe took the payment; our first invoice.paid is not
-- processed yet). The same states as billing_checkouts_one_open_uidx. While one is in flight, no local plan version
-- or Custom approval: Stripe would bill the plan the checkout was started for. An open one past its expires_at still
-- counts until Stripe's expiry is recorded (fails closed, SEC-9). Expired, failed and paid ones don't. Server only.
create or replace function public.zella_billing_checkout_in_flight(p_business_id uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.billing_checkouts
                  where business_id = p_business_id and status in ('preparing', 'open', 'expiring', 'completed'));
$$;
revoke all on function public.zella_billing_checkout_in_flight(uuid) from public, anon, authenticated;
grant execute on function public.zella_billing_checkout_in_flight(uuid) to service_role;

-- ---------------------------------------------------------------------------------------------------------------
-- 4. Saving: costs for the owner and the partner, Stripe, trial for approvers, the reason below the minimum
-- ---------------------------------------------------------------------------------------------------------------
select pg_temp.zella_plan_step_swap('public.zella_admin_plan_save(uuid,jsonb,jsonb,text)', '6447fcf1487134aa0b22cc1b07c6911d',
  $o$v_owner boolean := public.zella_is_zella_owner();$o$,
  $n$v_owner boolean := public.zella_can_see_costs();   /* zella_plan_step_guard: costs for the owner and the partner only (D-72) */
        v_approver boolean := public.zella_can_approve();   /* zella_plan_step_guard: an approver turns a trial on */$n$);
select pg_temp.zella_plan_step_swap('public.zella_admin_plan_save(uuid,jsonb,jsonb,text)', '6447fcf1487134aa0b22cc1b07c6911d',
$o$  prev := null; cr := null;
$o$, $n$  prev := null; cr := null;
  -- zella_plan_step_guard: a business paying through Stripe gets plan changes only through Stripe. Serialized with
  -- subscription creation and status changes (row locks), after the retry checks above
  perform 1 from public.businesses where id = p_business_id for update;
  perform 1 from public.subscriptions where business_id = p_business_id for update;
  if exists (select 1 from public.subscriptions where business_id = p_business_id and provider = 'stripe' and status not in ('cancelled', 'expired')) then
    raise exception 'STRIPE_PLAN_MANAGED';
  end if;
  -- a Stripe Checkout in flight (no subscription row yet): Stripe may already have taken payment for the plan in force.
  -- A checkout starts only under the business row lock taken above, so none can start before this commits
  if public.zella_billing_checkout_in_flight(p_business_id) then raise exception 'CHECKOUT_IN_PROGRESS'; end if;
  -- zella_plan_step_guard (owner, 4 Dec 2026): the business's real size is the server's, never the caller's
  p_values := (p_values - 'business_actuals' - 'business_id') || jsonb_build_object('business_actuals', public.zella_business_actuals(p_business_id));
  -- zella_plan_step_guard (owner, 4 Dec 2026): no plan includes a trial; only an approver turns one on (one already on
  -- in the plan in force may be kept)
  if coalesce(p_values ->> 'trial_enabled', '') = 'true' and not v_approver
     and not coalesce((public.zella_billing_plan_current(p_business_id)).trial_enabled, false) then
    raise exception 'TRIAL_OWNER_ONLY';
  end if;
$n$);
-- CodeRabbit on #227: a save that names the price list version the admin reviewed (catalog_version, text) is refused
-- PRICE_LOCKED when another version is current, so a list that changed only allowances can't be saved unseen. A save
-- that names none is checked as before (its prices only). After the retry checks, so a retry still answers duplicate
select pg_temp.zella_plan_step_swap('public.zella_admin_plan_save(uuid,jsonb,jsonb,text)', '6447fcf1487134aa0b22cc1b07c6911d',
$o$  if coalesce(p_values ->> 'tier', '') in ('base', 'pro') then raise exception 'TIER_RETIRED'; end if;
$o$, $n$  if coalesce(p_values ->> 'tier', '') in ('base', 'pro') then raise exception 'TIER_RETIRED'; end if;
  -- zella_plan_step_guard: the current price list row is held (FOR SHARE) until this save commits, so a publish
  -- (which supersedes that row) waits; the version check and the evaluation below see one price list (CodeAnt on #227)
  perform 1 from public.pricing_catalog_versions where is_current for share;
  -- zella_plan_step_guard: the price list version reviewed, when named, must be the current one
  if p_values ? 'catalog_version' and (coalesce(jsonb_typeof(p_values -> 'catalog_version'), '') <> 'string'
     or (p_values ->> 'catalog_version') is distinct from (select version from public.pricing_catalog_versions where is_current)) then
    raise exception 'PRICE_LOCKED' using detail = '["catalog_version"]';
  end if;
$n$);
select pg_temp.zella_plan_step_swap('public.zella_admin_plan_save(uuid,jsonb,jsonb,text)', '6447fcf1487134aa0b22cc1b07c6911d',
$o$      raise exception 'WARNING_NOT_ACKNOWLEDGED' using detail = x ->> 'code';
$o$, $n$      if x ->> 'code' = 'custom_below_minimum' then raise exception 'CUSTOM_REASON_REQUIRED'; end if;   -- zella_plan_step_guard
      raise exception 'WARNING_NOT_ACKNOWLEDGED' using detail = x ->> 'code';
$n$);
-- CodeAnt on #227: the below-minimum reason is 5 to 500 characters once trimmed; a longer one is refused (INVALID_PLAN,
-- detail custom_below_minimum), never cut short in the record
select pg_temp.zella_plan_step_swap('public.zella_admin_plan_save(uuid,jsonb,jsonb,text)', '6447fcf1487134aa0b22cc1b07c6911d',
$o$    acks := acks || (x || jsonb_build_object('reason', left(trim(p_acknowledgements ->> (x ->> 'code')), 500)));
$o$, $n$    if x ->> 'code' = 'custom_below_minimum' and length(trim(p_acknowledgements ->> (x ->> 'code'))) > 500 then   -- zella_plan_step_guard
      raise exception 'INVALID_PLAN' using detail = '["custom_below_minimum"]';
    end if;
    acks := acks || (x || jsonb_build_object('reason', left(trim(p_acknowledgements ->> (x ->> 'code')), 500)));
$n$);
-- CodeRabbit on #227: a standard tier withdraws only the waiting Custom request the admin confirmed (acknowledgement
-- replace_pending_request = its id, as for a Custom price). A request sent meanwhile by another admin is refused with
-- PENDING_REQUEST_EXISTS (its id in the detail) and nothing is saved. Saves are serialized per business by the row lock above.
select pg_temp.zella_plan_step_swap('public.zella_admin_plan_save(uuid,jsonb,jsonb,text)', '6447fcf1487134aa0b22cc1b07c6911d',
$o$  v_withdrawn := public.zella_custom_plan_withdraw(p_business_id, auth.uid(), 'standard_plan_saved');
$o$, $n$  select id into v_pending from public.custom_plan_requests where business_id = p_business_id and status = 'pending'
   order by requested_at desc limit 1;   /* zella_plan_step_guard: the withdrawal is bound to the confirmed request */
  if v_pending is not null and coalesce(p_acknowledgements ->> 'replace_pending_request', '') is distinct from v_pending::text then
    raise exception 'PENDING_REQUEST_EXISTS' using detail = v_pending::text;
  end if;
  v_withdrawn := public.zella_custom_plan_withdraw(p_business_id, auth.uid(), 'standard_plan_saved');
$n$);
select pg_temp.zella_plan_step_swap('public.zella_admin_plan_save(uuid,jsonb,jsonb,text)', '6447fcf1487134aa0b22cc1b07c6911d',
  $o$jsonb_build_object('values', v, 'acknowledged_warnings',$o$,
  $n$jsonb_build_object('values', v, 'below_minimum_reason', (select a ->> 'reason' from jsonb_array_elements(acks) a
                                                              where a ->> 'code' = 'custom_below_minimum' limit 1), 'acknowledged_warnings',$n$);

-- ---------------------------------------------------------------------------------------------------------------
-- 5. Approving a Custom price: never a local plan version Stripe would not bill
-- ---------------------------------------------------------------------------------------------------------------
select pg_temp.zella_plan_step_swap('public.zella_admin_custom_plan_decide(uuid,text,text)', '165fca3d1e636f76ff5651154a3cb00b',
$o$  if v_to = 'approved' then
$o$, $n$  if v_to = 'approved' then
    -- zella_plan_step_guard: Stripe may have started billing, or a Checkout may be in flight, after the request
    -- (the business row lock is the one a checkout start takes, so none starts before this commits)
    perform 1 from public.businesses where id = c.business_id for update;
    perform 1 from public.subscriptions where business_id = c.business_id for update;
    if exists (select 1 from public.subscriptions where business_id = c.business_id and provider = 'stripe' and status not in ('cancelled', 'expired')) then
      raise exception 'STRIPE_PLAN_MANAGED';
    end if;
    if public.zella_billing_checkout_in_flight(c.business_id) then raise exception 'CHECKOUT_IN_PROGRESS'; end if;
$n$)
 where position('zella_plan_step_guard: the three-argument call' in pg_get_functiondef('public.zella_admin_custom_plan_decide(uuid,text,text)'::regprocedure)) = 0;
-- CodeRabbit on #227: the minimum at approval counts the business's size today (zella_business_actuals), as the save
-- does, never the snapshot kept with the request; the request's stored values stay as they are
select pg_temp.zella_plan_step_swap('public.zella_admin_custom_plan_decide(uuid,text,text)', '165fca3d1e636f76ff5651154a3cb00b',
  $o$    r := public.zella_plan_evaluate_internal(c.plan_values - 'catalog_version');$o$,
  $n$    r := public.zella_plan_evaluate_internal((c.plan_values - 'catalog_version' - 'business_actuals')   /* zella_plan_step_guard: the size today */
                                             || jsonb_build_object('business_actuals', public.zella_business_actuals(c.business_id)));$n$)
 where position('zella_plan_step_guard: the three-argument call' in pg_get_functiondef('public.zella_admin_custom_plan_decide(uuid,text,text)'::regprocedure)) = 0;
select pg_temp.zella_plan_step_swap('public.zella_admin_custom_plan_decide(uuid,text,text)', '165fca3d1e636f76ff5651154a3cb00b',
$o$    v := r -> 'values';
$o$, $n$    -- zella_plan_step_guard: the minimum checked again now (the price list may have raised it since the request);
    -- below it, approval needs the written reason the request carries (CUSTOM_REASON_REQUIRED otherwise; declining stays open)
    if exists (select 1 from jsonb_array_elements(coalesce(r -> 'warnings', '[]'::jsonb)) x where x ->> 'code' = 'custom_below_minimum')
       and not exists (select 1 from jsonb_array_elements(coalesce(c.acknowledged_warnings, '[]'::jsonb)) a
                        where a ->> 'code' = 'custom_below_minimum' and length(btrim(coalesce(a ->> 'reason', ''))) >= 5) then
      raise exception 'CUSTOM_REASON_REQUIRED';
    end if;
    v := r -> 'values';
$n$)
 where position('zella_plan_step_guard: the three-argument call' in pg_get_functiondef('public.zella_admin_custom_plan_decide(uuid,text,text)'::regprocedure)) = 0;

-- the approver's written reason (owner, 4 Dec 2026, option A): below the minimum at approval with no reason on the
-- request, the approver may write one while approving (5 to 500 characters once trimmed, as the request's reason;
-- CUSTOM_REASON_REQUIRED without, INVALID_INPUT over 500). It is added to the request's acknowledged_warnings with
-- given_by (the approver) and given_on, never replacing a reason the requester wrote; it goes to the approved version
-- and to the billing.custom_plan_decided audit record (below_minimum_reason, below_minimum_reason_by; DB-13). The
-- function takes it as a fourth argument (no default, so three-argument calls stay unambiguous); the three-argument
-- function stays, unchanged for its callers, and calls it with no reason.
do $$
declare d text; o text; n text; i int;
  s3 constant text := 'public.zella_admin_custom_plan_decide(uuid,text,text)';
begin
  d := pg_get_functiondef(s3::regprocedure);
  if position('zella_plan_step_guard: the three-argument call' in d) > 0 then return; end if;
  for i in 1 .. 5 loop
    o := (array[
      'public.zella_admin_custom_plan_decide(p_id uuid, p_decision text, p_note text DEFAULT NULL::text)',
      'v_biz uuid;',
      E'      raise exception ''CUSTOM_REASON_REQUIRED'';\n    end if;\n    v := r -> ''values'';',
      E'jsonb_build_object(''status'', v_to, ''note'', nullif(btrim(p_note), ''''), ''plan_id'', v_new.id)',
      'return jsonb_build_object(''id'', c.id, ''status'', v_to,'])[i];
    n := (array[
      'public.zella_admin_custom_plan_decide(p_id uuid, p_decision text, p_note text, p_reason text)',
      'v_biz uuid; v_given jsonb;   /* zella_plan_step_guard */',
      E'      -- zella_plan_step_guard (owner, 4 Dec 2026, option A): the approver may write the reason while approving\n'
      || E'      if length(btrim(coalesce(p_reason, ''''))) < 5 then raise exception ''CUSTOM_REASON_REQUIRED''; end if;\n'
      || E'      if length(btrim(p_reason)) > 500 then raise exception ''INVALID_INPUT''; end if;\n'
      || E'      v_given := jsonb_build_object(''code'', ''custom_below_minimum'', ''reason'', btrim(p_reason), ''given_at'', ''approval'',\n'
      || E'                                    ''given_by'', v_uid, ''given_on'', now());\n'
      || E'      c.acknowledged_warnings := coalesce(c.acknowledged_warnings, ''[]''::jsonb) || jsonb_build_array(v_given);\n'
      || E'      update public.custom_plan_requests set acknowledged_warnings = c.acknowledged_warnings where id = c.id;\n'
      || E'    end if;\n    v := r -> ''values'';',
      E'jsonb_build_object(''status'', v_to, ''note'', nullif(btrim(p_note), ''''), ''plan_id'', v_new.id,\n'
      || E'                  ''below_minimum_reason'', v_given ->> ''reason'', ''below_minimum_reason_by'', v_given ->> ''given_by'')',
      'return jsonb_build_object(''reason_saved'', v_given is not null, ''id'', c.id, ''status'', v_to,'])[i];
    if (length(d) - length(replace(d, o, ''))) / length(o) <> 1 then raise exception 'VERSION_MISMATCH: decide block % not found once', i; end if;
    d := replace(d, o, n);
  end loop;
  execute d;
  revoke all on function public.zella_admin_custom_plan_decide(uuid, text, text, text) from public, anon;
  grant execute on function public.zella_admin_custom_plan_decide(uuid, text, text, text) to authenticated, service_role;
  execute $w$create or replace function public.zella_admin_custom_plan_decide(p_id uuid, p_decision text, p_note text default null) returns jsonb
language sql security invoker set search_path = public as $b$
  -- zella_plan_step_guard: the three-argument call, as before for its callers: no reason written at approval
  select public.zella_admin_custom_plan_decide(p_id, p_decision, p_note, null::text);
$b$
$w$;
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 6. The plan step's read
-- ---------------------------------------------------------------------------------------------------------------
-- what a business has today, for the Custom minimum (owner, 4 Dec 2026): active members, and active locations once
-- sql/zella_locations.sql is applied (null before: the stated figure then counts alone). Server only.
create or replace function public.zella_business_actuals(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare n_users bigint; n_loc bigint;
begin
  select count(*) into n_users from public.business_members where business_id = p_business_id and status = 'active';
  if to_regclass('public.locations') is not null then
    execute 'select count(*) from public.locations where business_id = $1 and status = ''active''' into n_loc using p_business_id;
  end if;
  return jsonb_build_object('users', n_users, 'locations', n_loc);
end $$;
revoke all on function public.zella_business_actuals(uuid) from public, anon, authenticated;
grant execute on function public.zella_business_actuals(uuid) to service_role;

-- the choices on the current price list, priced by the evaluator the save uses (ARC-7). Server only: read through
-- zella_admin_plan_get. Holds no cost.
create or replace function public.zella_plan_step_options() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare cv text; t text; i text; r jsonb; plans jsonb := '[]'; one jsonb; cu public.pricing_plans; lim jsonb; disp jsonb;
begin
  select version into cv from public.pricing_catalog_versions where is_current;
  if cv is null then return jsonb_build_object('catalog_version', null, 'currency', 'USD', 'plans', '[]'::jsonb, 'custom', null); end if;
  foreach t in array array['core', 'nova', 'apex'] loop
    one := jsonb_build_object('tier', t, 'name', initcap(t));
    -- the limits the cards and Compare plans show, from the same price list (CodeRabbit on #227): "unlimited" when the
    -- list doesn't cap it, absent when the list doesn't set it, never 0 in place of either. Prices stay the evaluator's
    select coalesce(jsonb_object_agg(case l.limit_key when 'default_spend_cap_cents' then 'spend_limit_cents' else l.limit_key end,
                                     case when l.unlimited then to_jsonb('unlimited'::text) else to_jsonb(l.value) end), '{}'::jsonb) into disp
      from public.pricing_plan_limits l join public.pricing_plans p on p.catalog_version = l.catalog_version and p.plan_code = l.plan_code
     where l.catalog_version = cv and p.tier = t
       and l.limit_key in ('concurrent_calls', 'crm_contacts', 'max_call_minutes', 'automation_runs', 'custom_fields', 'default_spend_cap_cents');
    foreach i in array array['monthly', 'yearly'] loop
      r := public.zella_plan_evaluate_internal(jsonb_build_object('tier', t, 'billing_interval', i, 'languages', '["en"]'::jsonb, 'trial_enabled', false));
      one := one || jsonb_build_object(i, case when (r ->> 'ok')::boolean then
        disp || ((r -> 'values') - 'tier' - 'billing_interval' - 'languages' - 'trial_enabled' - 'contact_limits' - 'catalog_version') end);
    end loop;
    plans := plans || one;
  end loop;
  select * into cu from public.pricing_plans where catalog_version = cv and tier = 'custom';
  select jsonb_object_agg(limit_key, case when unlimited then null else to_jsonb(value) end) into lim
    from public.pricing_plan_limits where catalog_version = cv and plan_code = cu.plan_code;
  return jsonb_build_object('catalog_version', cv, 'currency', 'USD', 'plans', plans,
    'custom', case when cu.plan_code is not null then jsonb_build_object(
      'needs_approval', true,
      'from', jsonb_build_object('monthly_price_cents', cu.monthly_price_cents, 'yearly_price_cents', cu.monthly_price_cents * 10,
                                 'setup_fee_cents', cu.setup_fee_cents),
      'defaults', jsonb_build_object('minutes', lim -> 'minutes', 'texts', lim -> 'texts', 'emails', lim -> 'emails',
                                     'team_seats', coalesce(nullif(lim -> 'users', 'null'::jsonb), '1000'::jsonb),
                                     'phone_numbers', lim -> 'phone_numbers_included', 'locations', lim -> 'locations_included'),
      'eligibility', jsonb_build_object('min_users', lim -> 'eligibility_min_users', 'min_locations', lim -> 'eligibility_min_locations',
                                        'min_minutes', lim -> 'eligibility_min_minutes', 'rule', 'min_users and (min_locations or min_minutes)')) end);
end $$;
revoke all on function public.zella_plan_step_options() from public, anon, authenticated;
grant execute on function public.zella_plan_step_options() to service_role;

select pg_temp.zella_plan_step_swap('public.zella_admin_plan_get(uuid)', '667ee782ea52c23eee80b8efb94aaf3f',
  $o$v_owner boolean := public.zella_is_zella_owner();$o$,
  $n$v_owner boolean := public.zella_can_see_costs();   /* zella_plan_step_guard: costs for the owner and the partner only (D-72) */$n$);
select pg_temp.zella_plan_step_swap('public.zella_admin_plan_get(uuid)', '667ee782ea52c23eee80b8efb94aaf3f',
  $o$  return jsonb_build_object('can_edit', public.zella_admin_can('billing.manage'), 'costs_visible', v_owner,$o$,
  $n$  return jsonb_build_object('can_edit', public.zella_admin_can('billing.manage'), 'costs_visible', v_owner,
    -- zella_plan_step_guard: why the step is read only, the choices, the trial switch and the newest Custom request
    'stripe_managed', exists (select 1 from public.subscriptions where business_id = p_business_id and provider = 'stripe' and status not in ('cancelled', 'expired')),
    'read_only_reason', case when not public.zella_admin_can('billing.manage') then 'no_permission'
      when exists (select 1 from public.subscriptions where business_id = p_business_id and provider = 'stripe' and status not in ('cancelled', 'expired')) then 'stripe_managed'
      when public.zella_billing_checkout_in_flight(p_business_id) then 'checkout_in_progress' end,
    'can_set_trial', public.zella_can_approve() and public.zella_admin_can('billing.manage'),
    'options', public.zella_plan_step_options(),
    'business_actuals', public.zella_business_actuals(p_business_id),
    'custom_request', (select jsonb_build_object('id', c.id, 'status', c.status, 'requested_at', c.requested_at, 'decided_at', c.decided_at,
        'note', c.note, 'values', c.plan_values - 'contact_limits' - 'estimate',
        'below_minimum_reason', (select a ->> 'reason' from jsonb_array_elements(c.acknowledged_warnings) a where a ->> 'code' = 'custom_below_minimum' limit 1))
      from public.custom_plan_requests c where c.business_id = p_business_id order by c.requested_at desc, c.id desc limit 1),$n$);
select pg_temp.zella_plan_step_swap('public.zella_admin_plan_get(uuid)', '667ee782ea52c23eee80b8efb94aaf3f',
  $o$jsonb_agg(jsonb_build_object('version', v.version,$o$,
  $n$jsonb_agg(jsonb_build_object('id', v.id, 'version', v.version,$n$);

-- every function is exactly this file's version
do $$
declare s text;
  made constant jsonb := '{
    "public.zella_plan_evaluate_internal(jsonb)": "8374ce32766ae16d1f6f23f7edf5b098",
    "public.zella_plan_evaluate(jsonb)": "8e8aac29b2af7049ff42563941865d39",
    "public.zella_admin_plan_save(uuid,jsonb,jsonb,text)": "cd933153048125f9e3973829538ed054",
    "public.zella_admin_plan_get(uuid)": "f69e75dc15d056a321086ab9bdbbe42a",
    "public.zella_admin_custom_plan_decide(uuid,text,text)": "2e447fd831f96b62a2c12cb6b79f2599",
    "public.zella_admin_approvals_page(jsonb)": "464d1b21630557eff78caeba16f14e64",
    "public.zella_admin_discount_policy_save(jsonb)": "067da21422ab7713a12054700d815203",
    "public.zella_plan_step_options()": "dc6e24b050abc34ffacd2d8e2a7552aa",
    "public.zella_business_actuals(uuid)": "404374e151560a3adb00d1fa2434a996",
    "public.zella_can_see_costs()": "1d6671eb7a8743ddddaf293b3eae9992",
    "public.zella_billing_checkout_in_flight(uuid)": "c43f2a61202b650b095159402d088569",
    "public.zella_admin_custom_plan_decide(uuid,text,text,text)": "49bab5399c6f4bc2090751369626149a",
    "public.zella_discount_approval_request(uuid,text,uuid,uuid,integer,bigint,text,uuid)": "0d86e2ef3e0a25489c054d5d548b3f8d",
    "public.zella_admin_plan_discount_set(uuid,integer,text)": "a96e5766eb4cbc88e705ada6a2c105dc"
  }';
begin
  for s in select jsonb_object_keys(made) loop
    if md5(pg_get_functiondef(s::regprocedure)) <> made ->> s then raise exception 'PATCH_FAILED: % is not this file''s version', s; end if;
  end loop;
  if (select approval_above_bp from public.billing_discount_policy where id) <> 0 then raise exception 'PATCH_FAILED: discount threshold'; end if;
end $$;

commit;
