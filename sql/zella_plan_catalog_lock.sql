-- Zella Voice: Core, Nova and Apex locked to the price list; Custom priced per business by the owner; plan costs and
-- margins for the owner only, after the discount (owner decisions "Plans and offers (2 Dec 2026)" O3 and O4; BIL-1,
-- BIZ-7, DB-6, DB-11). The contract step for the old base and pro tiers (docs/admin/PRICING_BUILD.md section 2, step 3)
-- is part of it: they can no longer be chosen for a new plan version (old versions stay as history, untouched).
-- Purpose:
--   1. business_plans.catalog_version: the price list version a plan version was priced from (null for history saved
--      before this file). Rows are never edited (the existing immutable trigger); a new version records it.
--   2. zella_plan_evaluate_internal(values) (server only): the checks and the estimate.
--      - tier: core, nova, apex or custom only (base and pro: error "tier").
--      - core, nova, apex: the current catalog fills price (monthly or yearly), setup fee, minutes, texts, emails, users
--        (unlimited = the column's maximum, 1,000), numbers, locations and the pay as you go minute rate. A value sent
--        that differs is listed in "locked" (the save refuses PRICE_LOCKED). Languages, trial and contact limits stay
--        the admin's choice. Only the setup discount or an offer makes them lower (O4).
--      - custom: any values, never below the catalog's "from" prices: monthly fee at least the from price, yearly at
--        least ten times it (the price list's yearly rule: 10 months' price for 12), setup fee at least its from price
--        ("below_from_price"; the save refuses BELOW_FROM_PRICE).
--      - optional discount_bp (0 to 10000): the margin is worked out on the fee after that discount (O3).
--      - the target margin is the platform setting only (billing_rules.target_margin_percent, set by the owner); with
--        none set there is no target and no "below target" warning. The hard-coded 60 is removed from
--        zella_billing_settings (it did not match the owner's own figure; no margin value is kept in the repository).
--   3. zella_plan_evaluate(values): the same answer for a Zella Voice owner; for every other admin, prices only: no
--      cost, margin, target or cost-based warning (O3).
--   4. zella_admin_plan_save: Core, Nova and Apex are filled from the catalog and refuse edits (PRICE_LOCKED); base and
--      pro are refused (TIER_RETIRED); Custom is saved only by a Zella Voice owner, which is the owner's approval
--      (R1: a Custom price is a request, custom_plan_requests, saved as a plan version only when an approver other than the
--      requester approves it with zella_admin_custom_plan_decide), never below its from price (BELOW_FROM_PRICE); the plan
--      records catalog_version. zella_admin_approvals_page lists every waiting discount and Custom price for approvers.
--      Owner decisions of 4 Dec 2026: saving Core, Nova or Apex withdraws the business's waiting Custom request (audited,
--      billing.custom_plan_withdrawn), so an older request can never replace a newer plan; a new Custom price while one
--      waits is refused (PENDING_REQUEST_EXISTS, detail: its id) unless the admin confirmed replacing that very request
--      (acknowledgement replace_pending_request = its id); zella_admin_plan_get returns it as pending_request (no cost).
--      Cost-based warnings are acknowledged only by the owner (a locked tier's list price is the owner's own price);
--      the answer and the audit row carry no cost or margin.
--   5. zella_admin_plan_get: estimate, target and the margin after the discount in force for the owner only.
-- Dependencies: sql/zella_pricing_v11.sql and sql/zella_plan_discount_rule.sql (built, not applied: apply them first),
-- zella_billing_allowances.sql (live), zella_function_archive.
-- Who can do what after it: billing.manage saves Core, Nova and Apex from the catalog; only a Zella Voice owner saves
-- Custom; billing.view reads prices; only the owner reads costs and margins. Business members get nothing new.
-- Version guard (DB-3): each replaced function must be the version this file was written against (md5 below) or this
-- file's, and each function it makes absent or exactly this file's; otherwise VERSION_MISMATCH and nothing changes.
-- Safe to run twice.
-- Verify: tests/plan_catalog_lock/run.sh. Rollback: sql/rollback/zella_plan_catalog_lock_rollback.sql (refuses while a
-- plan version records a catalog version, so no record is lost, DB-4).
-- Needs the owner's approval before it is applied to production (NN-4). Nothing here calls Stripe or charges anyone.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- businesses carries the voice and call path: wait at most 2 seconds for a lock on it, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';

do $$
declare s text; d text;
  known constant jsonb := '{
    "public.zella_plan_evaluate(jsonb)": ["0790d268193e351f5b651d22abc42d9d", "5600b52b78fae899728f2b7ec97b22d8"],
    "public.zella_admin_plan_save(uuid,jsonb,jsonb,text)": ["0a9ebb399b601fbfbbf996e4559a9ab7", "6447fcf1487134aa0b22cc1b07c6911d"],
    "public.zella_admin_plan_get(uuid)": ["27b42308c30f31f7cdf36980bc6c39b4", "667ee782ea52c23eee80b8efb94aaf3f"],
    "public.zella_billing_settings()": ["74ec2b0d21ed49411990429d5c9b6179", "6888ccdac714dde962f213c4f6aacf4a"]
  }';
  -- the functions this file makes, with this file's fingerprint: on a re-run each one present must still be exactly this
  -- file's, so a later change (to the internal evaluator, say) is never overwritten
  owned constant jsonb := '{
    "public.zella_plan_evaluate_internal(jsonb)": "4471415fa820f2989957f50521a6d2f5",
    "public.zella_admin_custom_plan_decide(uuid,text,text)": "165fca3d1e636f76ff5651154a3cb00b",
    "public.zella_admin_approvals_page(jsonb)": "e1fc20f4c526a7c089919d8db004019b",
    "public.zella_custom_plan_withdraw(uuid,uuid,text)": "b815f74c4c9743f0e7a53a09c95e40be"
  }';
begin
  if to_regclass('public.zella_function_archive') is null or to_regclass('public.pricing_plans') is null
     or to_regprocedure('public.zella_plan_effective_price(uuid)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_pricing_v11.sql and sql/zella_plan_discount_rule.sql first';
  end if;
  for s in select jsonb_object_keys(known) loop
    d := pg_get_functiondef(s::regprocedure);
    if md5(d) not in (known -> s ->> 0, known -> s ->> 1) then raise exception 'VERSION_MISMATCH: % is not a version this file was written for', s; end if;
    if md5(d) = known -> s ->> 0 then
      insert into public.zella_function_archive (migration, signature, definition, definition_md5)
      values ('zella_plan_catalog_lock', s, d, md5(d)) on conflict (migration, signature) do nothing;
    end if;
  end loop;
  if (to_regprocedure('public.zella_plan_evaluate_internal(jsonb)') is not null or to_regclass('public.custom_plan_requests') is not null)
     and not exists (select 1 from public.zella_function_archive where migration = 'zella_plan_catalog_lock') then
    raise exception 'VERSION_MISMATCH: a zella_plan_evaluate_internal this file did not make already exists';
  end if;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'VERSION_MISMATCH: % changed after this file made it', s;
    end if;
  end loop;
end $$;

-- 1. the price list version each new plan version was priced from
alter table public.business_plans add column if not exists catalog_version text references public.pricing_catalog_versions (version);
create index if not exists business_plans_catalog_version_idx on public.business_plans (catalog_version) where catalog_version is not null;
-- the fingerprint of the save request that made a plan version (the values sent, before the catalog fills them), so a
-- retry after a new price list is current still answers duplicate (BE-4); null for history saved before this file
alter table public.business_plans add column if not exists request_hash text;

-- 2. billing rules: the target margin comes only from the owner's platform setting (no number kept here)
CREATE OR REPLACE FUNCTION public.zella_billing_settings()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v jsonb := coalesce(public.zella_setting('billing_rules', '{}'::jsonb), '{}'::jsonb); r jsonb; k text;
begin
  if jsonb_typeof(v) <> 'object' then v := '{}'::jsonb; end if;
  -- target_margin_percent: only the owner's setting, null when not set (zella_plan_catalog_lock, O3)
  r := jsonb_build_object(
    'rollover_percent', 20, 'buffer_percent', 5, 'alert_percents', jsonb_build_array(80, 100),
    'target_margin_percent', null, 'max_minutes_warning', 10000, 'min_call_seconds', 15,
    'trial_days', 5, 'trial_minutes', 20, 'trial_texts', 5, 'trial_emails', 5) || (v - 'unit_costs' - 'alert_percents');
  foreach k in array array['rollover_percent', 'buffer_percent', 'target_margin_percent', 'max_minutes_warning', 'min_call_seconds',
                           'trial_days', 'trial_minutes', 'trial_texts', 'trial_emails'] loop
    if k = 'target_margin_percent' and coalesce(jsonb_typeof(r -> k), 'null') = 'null' then continue; end if;
    if coalesce(jsonb_typeof(r -> k), '') <> 'number' or (r ->> k)::numeric < 0 or (r ->> k)::numeric > 1000000 then raise exception 'BAD_BILLING_RULES: %', k; end if;
  end loop;
  if (r ->> 'rollover_percent')::numeric > 100 or (r ->> 'buffer_percent')::numeric > 100 or coalesce((r ->> 'target_margin_percent')::numeric, 0) > 100 then
    raise exception 'BAD_BILLING_RULES: percent';
  end if;
  -- unit costs in US cents (sms_part, email, phone_number_month, texting_registration_month); unset = not known
  return r || jsonb_build_object('unit_costs', case when jsonb_typeof(v -> 'unit_costs') = 'object' then v -> 'unit_costs' else '{}'::jsonb end);
end $function$;

-- 3. the checks, the catalog lock and the estimate (server only)
create or replace function public.zella_plan_evaluate_internal(p_values jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s jsonb := public.zella_billing_settings(); c jsonb; e text[] := '{}'; w jsonb := '[]'; v jsonb := '{}'; k text;
        v_voice numeric; v_cost numeric := 0; v_rev numeric; v_fee numeric; v_margin numeric; v_missing text[] := '{}'; v_lang jsonb;
        cv text; pp public.pricing_plans; lim jsonb; cat jsonb := '{}'; v_locked text[] := '{}'; v_below text[] := '{}'; v_bp int; v_ov bigint; v_unit numeric;
begin
  if p_values is null or jsonb_typeof(p_values) <> 'object' then return jsonb_build_object('ok', false, 'errors', jsonb_build_array('values')); end if;
  c := s -> 'unit_costs';
  v := jsonb_build_object('tier', p_values ->> 'tier', 'billing_interval', p_values ->> 'billing_interval',
                          'trial_enabled', coalesce(p_values -> 'trial_enabled', 'false'::jsonb));
  -- O4: the price list's plans only; base and pro can no longer be chosen (their old versions stay as history)
  if coalesce(p_values ->> 'tier', '') not in ('core', 'nova', 'apex', 'custom') then e := e || 'tier'::text; end if;
  if coalesce(p_values ->> 'billing_interval', '') not in ('monthly', 'yearly') then e := e || 'billing_interval'::text; end if;
  if coalesce(jsonb_typeof(v -> 'trial_enabled'), '') <> 'boolean' then e := e || 'trial_enabled'::text; end if;
  select version into cv from public.pricing_catalog_versions where is_current;
  if cardinality(e) = 0 then
    select * into pp from public.pricing_plans where catalog_version = cv and tier = p_values ->> 'tier';
    if pp.plan_code is null then e := e || 'catalog'::text; end if;
  end if;
  if cardinality(e) = 0 and pp.tier <> 'custom' then
    -- O4: Core, Nova and Apex come from the price list; a value sent that differs is locked
    select jsonb_object_agg(limit_key, case when unlimited then null else to_jsonb(value) end) into lim
      from public.pricing_plan_limits where catalog_version = cv and plan_code = pp.plan_code;
    select unit_price_millicents into v_ov from public.pricing_overage where catalog_version = cv and plan_code = pp.plan_code and resource = 'minutes';
    cat := jsonb_build_object(
      'price_cents', case when p_values ->> 'billing_interval' = 'yearly' then pp.yearly_price_cents else pp.monthly_price_cents end,
      'setup_fee_cents', pp.setup_fee_cents, 'minutes', lim -> 'minutes', 'texts', lim -> 'texts', 'emails', lim -> 'emails',
      'team_seats', coalesce(nullif(lim -> 'users', 'null'::jsonb), '1000'::jsonb), 'phone_numbers', lim -> 'phone_numbers_included',
      'locations', lim -> 'locations_included',
      'overage_cents_per_minute', case when v_ov is not null and v_ov % 1000 = 0 then to_jsonb(v_ov / 1000) end);
    for k in select jsonb_object_keys(cat) loop
      if p_values ? k and coalesce(jsonb_typeof(p_values -> k), 'null') <> 'null' and (p_values -> k) is distinct from (cat -> k) then
        v_locked := v_locked || k;
      end if;
    end loop;
    p_values := p_values || cat;
  end if;
  foreach k in array array['price_cents', 'setup_fee_cents', 'minutes', 'texts', 'emails', 'team_seats', 'phone_numbers', 'locations'] loop
    if coalesce(jsonb_typeof(p_values -> k), '') <> 'number' or coalesce(p_values ->> k, '') !~ '^[0-9]{1,12}$'
       or (k in ('team_seats', 'phone_numbers', 'locations') and (p_values ->> k)::bigint < 1)
       or (k = 'minutes' and (p_values ->> k)::bigint > 1000000) or (k = 'texts' and (p_values ->> k)::bigint > 10000000)
       or (k = 'emails' and (p_values ->> k)::bigint > 100000000) or (k = 'team_seats' and (p_values ->> k)::bigint > 1000)
       or (k in ('phone_numbers', 'locations') and (p_values ->> k)::bigint > 100) then
      e := e || k;
    else
      v := v || jsonb_build_object(k, (p_values ->> k)::bigint);
    end if;
  end loop;
  -- O4: Custom never below its "from" prices (yearly: ten times the monthly from price)
  if cardinality(e) = 0 and pp.tier = 'custom' then
    if (v ->> 'price_cents')::bigint < (case when v ->> 'billing_interval' = 'yearly' then pp.monthly_price_cents * 10 else pp.monthly_price_cents end) then
      v_below := v_below || 'price_cents'::text;
    end if;
    if (v ->> 'setup_fee_cents')::bigint < pp.setup_fee_cents then v_below := v_below || 'setup_fee_cents'::text; end if;
  end if;
  v_lang := p_values -> 'languages';
  if coalesce(jsonb_typeof(v_lang), '') <> 'array' or jsonb_array_length(v_lang) not between 1 and 2
     or exists (select 1 from jsonb_array_elements(v_lang) x where jsonb_typeof(x) <> 'string' or x #>> '{}' not in ('en', 'es'))
     or (select count(distinct x #>> '{}') from jsonb_array_elements(v_lang) x) <> jsonb_array_length(v_lang) then
    e := e || 'languages'::text;
  else
    v := v || jsonb_build_object('languages', v_lang);
  end if;
  if p_values ? 'contact_limits' and jsonb_typeof(p_values -> 'contact_limits') <> 'object' then e := e || 'contact_limits'::text; end if;
  if coalesce(jsonb_typeof(p_values -> 'overage_cents_per_minute'), 'null') = 'null' then
    v := v || jsonb_build_object('overage_cents_per_minute', null);
  elsif jsonb_typeof(p_values -> 'overage_cents_per_minute') <> 'number' or (p_values ->> 'overage_cents_per_minute') !~ '^[0-9]{1,4}$'
        or (p_values ->> 'overage_cents_per_minute')::int not between 1 and 1000 then
    e := e || 'overage_cents_per_minute'::text;
  else
    v := v || jsonb_build_object('overage_cents_per_minute', (p_values ->> 'overage_cents_per_minute')::int);
  end if;
  v := v || jsonb_build_object('contact_limits', coalesce(case when jsonb_typeof(p_values -> 'contact_limits') = 'object' then p_values -> 'contact_limits' end, '{}'::jsonb));
  if coalesce(jsonb_typeof(p_values -> 'discount_bp'), 'null') <> 'null' then
    if jsonb_typeof(p_values -> 'discount_bp') <> 'number' or (p_values ->> 'discount_bp') !~ '^[0-9]{1,5}$' or (p_values ->> 'discount_bp')::int > 10000 then
      e := e || 'discount_bp'::text;
    else
      v_bp := (p_values ->> 'discount_bp')::int;
    end if;
  end if;
  if cardinality(e) > 0 then
    return jsonb_build_object('ok', false, 'errors', to_jsonb(e), 'values', v, 'locked', to_jsonb(v_locked), 'below_from_price', to_jsonb(v_below));
  end if;
  v := v || jsonb_build_object('catalog_version', cv);

  -- estimated monthly cost (US cents): minutes at today's voice rates, texts as one part each, emails, numbers, registration
  select sum(x.unit_cost) * 100 into v_voice from (
    select distinct on (provider) unit_cost from public.voice_pricing where component = 'per_minute' and currency = 'USD' and effective_from <= now()
     order by provider, effective_from desc) x;
  if v_voice is null then v_missing := v_missing || 'voice_minute'::text; else v_cost := v_cost + v_voice * (v ->> 'minutes')::numeric; end if;
  -- each unit cost counts only when it is a number of at least 0 (0 included); a missing, text or negative one is left
  -- out, never cast or added, and makes the estimate incomplete
  foreach k in array array['sms_part', 'email', 'phone_number_month', 'texting_registration_month'] loop
    v_unit := case when jsonb_typeof(c -> k) = 'number' and (c ->> k) ~ '^[0-9.eE+-]+$' then (c ->> k)::numeric end;
    if v_unit is not null and v_unit >= 0 then
      v_cost := v_cost + v_unit * (v ->> case k when 'sms_part' then 'texts' when 'email' then 'emails'
                                                             when 'phone_number_month' then 'phone_numbers' else 'locations' end)::numeric;
    else
      v_missing := v_missing || k;
    end if;
  end loop;
  -- O3: revenue is the plan fee after the discount, when one is given (integer cents, the one rounding rule)
  v_fee := coalesce(public.zella_plan_fee_after_discount((v ->> 'price_cents')::bigint, v_bp), (v ->> 'price_cents')::bigint);
  v_rev := case when v ->> 'billing_interval' = 'yearly' then v_fee / 12 else v_fee end;
  v_margin := case when v_rev > 0 then round((v_rev - v_cost) * 100 / v_rev, 1) end;

  if cardinality(v_missing) > 0 then
    w := w || jsonb_build_object('code', 'costs_not_configured', 'level', 'caution', 'detail', to_jsonb(v_missing));
  end if;
  if (v ->> 'price_cents')::bigint = 0 then w := w || jsonb_build_object('code', 'price_zero', 'level', 'red'); end if;
  if v_margin is not null and v_margin < 0 then w := w || jsonb_build_object('code', 'loss', 'level', 'red', 'margin_percent', v_margin);
  elsif v_margin is not null and (s ->> 'target_margin_percent') is not null and v_margin < (s ->> 'target_margin_percent')::numeric then
    w := w || jsonb_build_object('code', 'below_target_margin', 'level', 'caution', 'margin_percent', v_margin, 'target', (s ->> 'target_margin_percent')::numeric);
  end if;
  if v_voice is not null and (v ->> 'overage_cents_per_minute') is not null and (v ->> 'overage_cents_per_minute')::numeric < v_voice then
    w := w || jsonb_build_object('code', 'overage_below_cost', 'level', 'red', 'cost_cents', round(v_voice, 2));
  end if;
  if (v ->> 'minutes')::numeric > (s ->> 'max_minutes_warning')::numeric then
    w := w || jsonb_build_object('code', 'minutes_high', 'level', 'red', 'limit', (s ->> 'max_minutes_warning')::numeric);
  end if;
  return jsonb_build_object('ok', true, 'errors', '[]'::jsonb, 'values', v, 'warnings', w, 'locked', to_jsonb(v_locked),
    'below_from_price', to_jsonb(v_below), 'catalog_version', cv, 'tier_locked', pp.tier <> 'custom',
    'estimate', jsonb_build_object('monthly_cost_cents', round(v_cost), 'monthly_revenue_cents', round(v_rev), 'margin_percent', v_margin,
                                   'discount_bp', v_bp, 'target_margin_percent', (s ->> 'target_margin_percent')::numeric,
                                   'setup_fee_cents', (v ->> 'setup_fee_cents')::bigint, 'costs_complete', cardinality(v_missing) = 0));
end $$;

-- 4. what an admin sees: the owner everything; anyone else prices only (O3)
CREATE OR REPLACE FUNCTION public.zella_plan_evaluate(p_values jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r jsonb;
begin
  if auth.uid() is not null and not (public.zella_admin_can('billing.view') or public.zella_admin_can('billing.manage')) then raise exception 'NOT_ALLOWED'; end if;
  r := public.zella_plan_evaluate_internal(p_values);
  -- O3: plan costs and margins are the owner's only (zella_plan_catalog_lock); no signed-in user = the server
  if auth.uid() is null or public.zella_is_zella_owner() then return r || jsonb_build_object('costs_visible', true); end if;
  return r || jsonb_build_object('costs_visible', false,
    'warnings', coalesce((select jsonb_agg(x) from jsonb_array_elements(r -> 'warnings') x
                           where x ->> 'code' not in ('costs_not_configured', 'loss', 'below_target_margin', 'overage_below_cost')), '[]'::jsonb),
    'estimate', case when r ? 'estimate' then jsonb_build_object('monthly_revenue_cents', r #> '{estimate,monthly_revenue_cents}',
                  'setup_fee_cents', r #> '{estimate,setup_fee_cents}', 'discount_bp', r #> '{estimate,discount_bp}') end);
end $function$;

-- Custom price requests (O4, R1): saved as a plan version only when an approver other than the requester approves
create table if not exists public.custom_plan_requests (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses (id) on delete cascade,
  plan_values jsonb not null,
  acknowledged_warnings jsonb not null default '[]',
  estimate jsonb not null default '{}',          -- costs: shown to the owner only
  idempotency_key text not null check (length(idempotency_key) between 8 and 100),
  values_hash text not null,
  request_hash text,                              -- the save request's fingerprint, as on business_plans
  requested_by uuid not null,
  requested_at timestamptz not null default now(),
  status text not null default 'pending' check (status in ('pending', 'approved', 'declined', 'withdrawn')),
  decided_by uuid,
  decided_at timestamptz,
  note text check (note is null or length(note) <= 500),
  plan_id uuid references public.business_plans (id),
  unique (business_id, idempotency_key)
);
create index if not exists custom_plan_requests_status_idx on public.custom_plan_requests (status, requested_at);
alter table public.custom_plan_requests enable row level security;
revoke all on public.custom_plan_requests from public, anon, authenticated;
grant all on public.custom_plan_requests to service_role;

-- an approver (owner or approvals.decide) approves or declines a Custom price, never their own request; approval saves
-- the plan version (created by the requester, catalog version recorded) with its audit rows in the same transaction.
-- Codes: NOT_ALLOWED, APPROVER_ONLY, MFA_REQUIRED, INVALID_INPUT, NOT_FOUND, NOT_PENDING, SECOND_PERSON_REQUIRED,
-- BELOW_FROM_PRICE (the price list changed since the request).
create or replace function public.zella_admin_custom_plan_decide(p_id uuid, p_decision text, p_note text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); c public.custom_plan_requests; v_to text; r jsonb; v jsonb; v_new public.business_plans; v_biz uuid;
begin
  if v_uid is null or public.zella_admin_role() is null then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_can_approve(v_uid) then raise exception 'APPROVER_ONLY'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  v_to := case p_decision when 'approve' then 'approved' when 'decline' then 'declined' end;
  if p_id is null or v_to is null or length(coalesce(p_note, '')) > 500 then raise exception 'INVALID_INPUT'; end if;
  -- the business's plan lock first, then the request row (the order a save takes them), so the two never deadlock
  select business_id into v_biz from public.custom_plan_requests where id = p_id;
  if v_biz is null then raise exception 'NOT_FOUND'; end if;
  perform pg_advisory_xact_lock(hashtextextended('zella_business_plan:' || v_biz::text, 0));
  select * into c from public.custom_plan_requests where id = p_id and business_id = v_biz for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  if c.status <> 'pending' then raise exception 'NOT_PENDING'; end if;
  if c.requested_by = v_uid then raise exception 'SECOND_PERSON_REQUIRED'; end if;
  if v_to = 'approved' then
    r := public.zella_plan_evaluate_internal(c.plan_values - 'catalog_version');
    if not (r ->> 'ok')::boolean or jsonb_array_length(coalesce(r -> 'below_from_price', '[]')) > 0 then raise exception 'BELOW_FROM_PRICE'; end if;
    v := r -> 'values';
    insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, setup_fee_cents, minutes, texts, emails,
        team_seats, phone_numbers, locations, languages, trial_enabled, overage_cents_per_minute, contact_limits, estimate, acknowledged_warnings,
        idempotency_key, values_hash, created_by, catalog_version)
    values (c.business_id, coalesce((select max(version) from public.business_plans where business_id = c.business_id), 0) + 1,
        v ->> 'tier', v ->> 'billing_interval', (v ->> 'price_cents')::bigint, (v ->> 'setup_fee_cents')::bigint, (v ->> 'minutes')::int,
        (v ->> 'texts')::int, (v ->> 'emails')::int, (v ->> 'team_seats')::int, (v ->> 'phone_numbers')::int, (v ->> 'locations')::int,
        array(select jsonb_array_elements_text(v -> 'languages')), (v ->> 'trial_enabled')::boolean, (v ->> 'overage_cents_per_minute')::int,
        v -> 'contact_limits', r -> 'estimate', c.acknowledged_warnings, 'custom:' || c.id, md5(v::text), c.requested_by, v ->> 'catalog_version')
    returning * into v_new;
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
    values (c.business_id, v_uid, 'billing.plan_saved', 'business_plan', v_new.id,
            case when v_new.version > 1 then (select to_jsonb(b) - 'values_hash' - 'estimate' - 'acknowledged_warnings' from public.business_plans b
                                               where b.business_id = c.business_id and b.version = v_new.version - 1) end,
            jsonb_build_object('version', v_new.version, 'values', v, 'catalog_version', v_new.catalog_version, 'requested_by', c.requested_by,
                               'approved_by', v_uid, 'request_id', c.id));
  end if;
  update public.custom_plan_requests set status = v_to, decided_by = v_uid, decided_at = now(), note = nullif(btrim(p_note), ''), plan_id = v_new.id
   where id = c.id;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (c.business_id, v_uid, 'billing.custom_plan_decided', 'custom_plan_request', c.id, jsonb_build_object('status', 'pending'),
          jsonb_build_object('status', v_to, 'note', nullif(btrim(p_note), ''), 'plan_id', v_new.id));
  perform public.zella_resolve_platform_alerts('custom_plan_approval_needed', c.business_id, 'custom_plan:' || c.id::text,
    case v_to when 'approved' then 'Approved' else 'Declined' end)
    where to_regprocedure('public.zella_resolve_platform_alerts(text,uuid,text,text)') is not null;
  return jsonb_build_object('id', c.id, 'status', v_to, 'business_id', c.business_id, 'plan_id', v_new.id, 'version', v_new.version);
end $$;

-- withdraws a business's waiting Custom price requests (server only), each with its audit row, and resolves their
-- alerts: when a standard tier is saved (owner decision, 4 Dec 2026: a request can never replace a plan saved after it),
-- or when the admin confirmed replacing it with a new Custom price. Returns the newest one withdrawn, or null.
create or replace function public.zella_custom_plan_withdraw(p_business_id uuid, p_by uuid, p_why text) returns uuid
language plpgsql security definer set search_path = public as $$
declare c public.custom_plan_requests; v_last uuid;
begin
  for c in select * from public.custom_plan_requests where business_id = p_business_id and status = 'pending' order by requested_at for update loop
    update public.custom_plan_requests set status = 'withdrawn',
           note = case p_why when 'replaced' then 'A newer Custom price was asked for' else 'A standard plan was saved' end
     where id = c.id;
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
    values (p_business_id, p_by, 'billing.custom_plan_withdrawn', 'custom_plan_request', c.id, jsonb_build_object('status', 'pending'),
            jsonb_build_object('status', 'withdrawn', 'why', p_why));
    perform public.zella_resolve_platform_alerts('custom_plan_approval_needed', p_business_id, 'custom_plan:' || c.id::text, 'Withdrawn')
      where to_regprocedure('public.zella_resolve_platform_alerts(text,uuid,text,text)') is not null;
    v_last := c.id;
  end loop;
  return v_last;
end $$;

-- the approvers' queue (R1): every waiting discount and Custom price, oldest first, one page at a time; costs only for the
-- owner; mine = requests the caller made (they can't decide those). billing.view or approver, and a two step sign in.
create or replace function public.zella_admin_approvals_page(p jsonb default '{}'::jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_size int; v_page int := 0; v_total int; v_rows jsonb; v_owner boolean := public.zella_is_zella_owner();
begin
  if v_uid is null or not (public.zella_admin_can('billing.view') or public.zella_can_approve(v_uid)) then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if p is null or jsonb_typeof(p) <> 'object' then raise exception 'INVALID_INPUT'; end if;
  v_size := case when p ->> 'size' in ('25', '50', '100') then (p ->> 'size')::int else 25 end;
  if coalesce(p ->> 'page', '') ~ '^\d{1,9}$' then v_page := least(100000, (p ->> 'page')::int); end if;
  with q as (
    select 'discount' as kind, a.id, a.business_id, a.requested_by, a.requested_at, a.expires_at,
           jsonb_build_object('source', a.source, 'percent_bp', a.percent_bp, 'amount_off_minor', a.amount_off_minor, 'currency', a.currency) as detail
      from public.discount_approvals a where a.status = 'pending'
    union all
    select 'custom_plan', c.id, c.business_id, c.requested_by, c.requested_at, null,
           (c.plan_values - 'contact_limits') || case when v_owner then jsonb_build_object('estimate', c.estimate) else '{}'::jsonb end
      from public.custom_plan_requests c where c.status = 'pending')
  select count(*), coalesce(jsonb_agg(jsonb_build_object('kind', x.kind, 'id', x.id, 'business_id', x.business_id, 'business_name', b.name,
           'requested_at', x.requested_at, 'expires_at', x.expires_at, 'requested_by', jsonb_build_object('id', x.requested_by, 'email', u.email),
           'mine', x.requested_by = v_uid, 'can_decide', public.zella_can_approve(v_uid) and x.requested_by is distinct from v_uid, 'detail', x.detail)
         order by x.requested_at, x.id) filter (where x.rn > v_page * v_size and x.rn <= (v_page + 1) * v_size), '[]'::jsonb)
    into v_total, v_rows
    from (select q.*, row_number() over (order by q.requested_at, q.id) as rn from q) x
    join public.businesses b on b.id = x.business_id left join auth.users u on u.id = x.requested_by;
  return jsonb_build_object('page', v_page, 'size', v_size, 'total', v_total, 'can_approve', public.zella_can_approve(v_uid), 'rows', v_rows);
end $$;

revoke all on function public.zella_custom_plan_withdraw(uuid, uuid, text) from public, anon, authenticated;
revoke all on function public.zella_admin_custom_plan_decide(uuid, text, text) from public, anon;
revoke all on function public.zella_admin_approvals_page(jsonb) from public, anon;
grant execute on function public.zella_admin_custom_plan_decide(uuid, text, text) to authenticated, service_role;
grant execute on function public.zella_admin_approvals_page(jsonb) to authenticated, service_role;

-- 5. saving a plan version: locked tiers from the catalog, Custom by the owner, no cost in the answer or audit row
CREATE OR REPLACE FUNCTION public.zella_admin_plan_save(p_business_id uuid, p_values jsonb, p_acknowledgements jsonb, p_idempotency_key text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r jsonb; v jsonb; w jsonb; x jsonb; v_hash text; prev public.business_plans; v_new public.business_plans; acks jsonb := '[]'; v_req text;
        v_owner boolean := public.zella_is_zella_owner(); cr public.custom_plan_requests; v_pending uuid; v_withdrawn uuid;
        c_cost constant text[] := array['costs_not_configured', 'loss', 'below_target_margin', 'overage_below_cost'];
begin
  if auth.uid() is null or not public.zella_admin_can('billing.manage') then raise exception 'NOT_ALLOWED'; end if;
  if p_idempotency_key is null or length(p_idempotency_key) not between 8 and 100 then raise exception 'BAD_IDEMPOTENCY_KEY'; end if;
  if not exists (select 1 from public.businesses where id = p_business_id) then raise exception 'NOT_FOUND'; end if;
  perform pg_advisory_xact_lock(hashtextextended('zella_business_plan:' || p_business_id::text, 0));
  -- a retry is recognized from the request itself, before the current price list fills or checks it: the same request
  -- answers duplicate even after a new price list is current; a different one with the same key conflicts (BE-4)
  v_req := md5('plan_save:' || coalesce((p_values - 'discount_bp')::text, ''));
  select * into prev from public.business_plans where business_id = p_business_id and idempotency_key = p_idempotency_key;
  if prev.request_hash is not null then
    if prev.request_hash <> v_req then raise exception 'IDEMPOTENCY_CONFLICT'; end if;
    return jsonb_build_object('result', 'duplicate', 'plan_id', prev.id, 'version', prev.version);
  end if;
  select * into cr from public.custom_plan_requests where business_id = p_business_id and idempotency_key = p_idempotency_key;
  if cr.request_hash is not null then
    if cr.request_hash <> v_req then raise exception 'IDEMPOTENCY_CONFLICT'; end if;
    return jsonb_build_object('result', 'duplicate', 'request_id', cr.id, 'status', cr.status);
  end if;
  -- a version saved before this file (no request fingerprint) and retried after it: the same key answers duplicate when
  -- the request matches the saved version and conflicts otherwise, before the retired tier check below could refuse a
  -- retry of a base or pro save that already committed (BE-4)
  if prev.id is not null then
    if prev.tier = p_values ->> 'tier' and prev.billing_interval = p_values ->> 'billing_interval'
       and not exists (select 1 from unnest(array['price_cents', 'setup_fee_cents', 'minutes', 'texts', 'emails', 'team_seats',
                                                  'phone_numbers', 'locations']) k
                        where p_values ? k and (p_values ->> k) is distinct from (to_jsonb(prev) ->> k)) then
      return jsonb_build_object('result', 'duplicate', 'plan_id', prev.id, 'version', prev.version);
    end if;
    raise exception 'IDEMPOTENCY_CONFLICT';
  end if;
  prev := null; cr := null;
  -- O4 (zella_plan_catalog_lock): base and pro are retired; Custom is priced by the owner (saving it is the approval)
  if coalesce(p_values ->> 'tier', '') in ('base', 'pro') then raise exception 'TIER_RETIRED'; end if;
  r := public.zella_plan_evaluate_internal(p_values - 'discount_bp');
  if jsonb_array_length(coalesce(r -> 'locked', '[]')) > 0 then raise exception 'PRICE_LOCKED' using detail = (r -> 'locked')::text; end if;
  if not (r ->> 'ok')::boolean then raise exception 'INVALID_PLAN' using detail = (r -> 'errors')::text; end if;
  if jsonb_array_length(coalesce(r -> 'below_from_price', '[]')) > 0 then raise exception 'BELOW_FROM_PRICE' using detail = (r -> 'below_from_price')::text; end if;
  v := r -> 'values'; w := r -> 'warnings';
  v_hash := md5(v::text);
  select * into prev from public.business_plans where business_id = p_business_id and idempotency_key = p_idempotency_key;
  if prev.id is not null then
    if prev.values_hash <> v_hash then raise exception 'IDEMPOTENCY_CONFLICT'; end if;
    return jsonb_build_object('result', 'duplicate', 'plan_id', prev.id, 'version', prev.version);
  end if;
  for x in select * from jsonb_array_elements(w) loop
    -- cost warnings are the owner's: a locked tier's list price is the owner's own, only the owner sees costs (O3), and a
    -- Custom price is checked by its approver
    if x ->> 'code' = any (c_cost) and (not v_owner or (r ->> 'tier_locked')::boolean or v ->> 'tier' = 'custom') then continue; end if;
    if coalesce(jsonb_typeof(p_acknowledgements -> (x ->> 'code')), '') <> 'string' or coalesce(length(trim(p_acknowledgements ->> (x ->> 'code'))), 0) < 5 then
      raise exception 'WARNING_NOT_ACKNOWLEDGED' using detail = x ->> 'code';
    end if;
    acks := acks || (x || jsonb_build_object('reason', left(trim(p_acknowledgements ->> (x ->> 'code')), 500)));
  end loop;
  -- O4 and R1: a Custom price is a request; an approver other than the person asking saves it (zella_admin_custom_plan_decide)
  if v ->> 'tier' = 'custom' then
    select * into cr from public.custom_plan_requests where business_id = p_business_id and idempotency_key = p_idempotency_key;
    if cr.id is not null then
      if cr.values_hash <> v_hash then raise exception 'IDEMPOTENCY_CONFLICT'; end if;
      return jsonb_build_object('result', 'duplicate', 'request_id', cr.id, 'status', cr.status);
    end if;
    -- a Custom price already waiting is replaced only when the admin confirmed replacing that very request (owner
    -- decision, 4 Dec 2026: no silent withdraw); the plan step shows it (zella_admin_plan_get pending_request)
    select id into v_pending from public.custom_plan_requests where business_id = p_business_id and status = 'pending'
     order by requested_at desc limit 1;
    if v_pending is not null and coalesce(p_acknowledgements ->> 'replace_pending_request', '') is distinct from v_pending::text then
      raise exception 'PENDING_REQUEST_EXISTS' using detail = v_pending::text;
    end if;
    v_withdrawn := public.zella_custom_plan_withdraw(p_business_id, auth.uid(), 'replaced');
    insert into public.custom_plan_requests (business_id, plan_values, acknowledged_warnings, estimate, idempotency_key, values_hash, request_hash, requested_by)
    values (p_business_id, v, acks, r -> 'estimate', p_idempotency_key, v_hash, v_req, auth.uid()) returning * into cr;
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
    values (p_business_id, auth.uid(), 'billing.custom_plan_requested', 'custom_plan_request', cr.id,
            jsonb_build_object('values', v, 'acknowledged_warnings', (select coalesce(jsonb_agg(a ->> 'code'), '[]'::jsonb) from jsonb_array_elements(acks) a)));
    perform public.zella_platform_alert('custom_plan_approval_needed', 'A Custom price is waiting for approval',
      'A Custom plan price was entered. It is saved only once an approver (the owner or an admin the owner chose) approves it.', 'info',
      p_business_id, 'custom_plan:' || cr.id, '{}'::jsonb);
    return jsonb_build_object('result', 'pending_approval', 'request_id', cr.id, 'status', 'pending', 'withdrawn_request_id', v_withdrawn);
  end if;
  insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, setup_fee_cents, minutes, texts, emails,
      team_seats, phone_numbers, locations, languages, trial_enabled, overage_cents_per_minute, contact_limits, estimate, acknowledged_warnings, idempotency_key,
      values_hash, created_by, catalog_version, request_hash)
  values (p_business_id, coalesce((select max(version) from public.business_plans where business_id = p_business_id), 0) + 1,
      v ->> 'tier', v ->> 'billing_interval', (v ->> 'price_cents')::bigint, (v ->> 'setup_fee_cents')::bigint, (v ->> 'minutes')::int,
      (v ->> 'texts')::int, (v ->> 'emails')::int, (v ->> 'team_seats')::int, (v ->> 'phone_numbers')::int, (v ->> 'locations')::int,
      array(select jsonb_array_elements_text(v -> 'languages')), (v ->> 'trial_enabled')::boolean, (v ->> 'overage_cents_per_minute')::int, v -> 'contact_limits', r -> 'estimate',
      acks, p_idempotency_key, v_hash, auth.uid(), v ->> 'catalog_version', v_req)
  returning * into v_new;
  -- a standard tier saved while a Custom price waits withdraws it, so an older request can't replace this plan later
  v_withdrawn := public.zella_custom_plan_withdraw(p_business_id, auth.uid(), 'standard_plan_saved');
  -- the audit row keeps the plan, never its cost or margin (O3: audit readers aren't all the owner)
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (p_business_id, auth.uid(), 'billing.plan_saved', 'business_plan', v_new.id,
          case when v_new.version > 1 then (select to_jsonb(b) - 'values_hash' - 'estimate' - 'acknowledged_warnings' from public.business_plans b
                                             where b.business_id = p_business_id and b.version = v_new.version - 1) end,
          jsonb_build_object('version', v_new.version, 'values', v, 'catalog_version', v_new.catalog_version,
                             'acknowledged_warnings', (select coalesce(jsonb_agg(a ->> 'code'), '[]'::jsonb) from jsonb_array_elements(acks) a)));
  return jsonb_build_object('result', 'saved', 'plan_id', v_new.id, 'version', v_new.version, 'catalog_version', v_new.catalog_version,
    'withdrawn_request_id', v_withdrawn,
    'estimate', case when v_owner then r -> 'estimate' end, 'acknowledged_warnings', case when v_owner then acks
      else (select coalesce(jsonb_agg(a) filter (where not (a ->> 'code' = any (c_cost))), '[]'::jsonb) from jsonb_array_elements(acks) a) end);
end $function$;

-- 6. one business's plan for the plan step: costs, target and the margin after the discount for the owner only
CREATE OR REPLACE FUNCTION public.zella_admin_plan_get(p_business_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare b public.business_plans; v_owner boolean := public.zella_is_zella_owner(); ep jsonb; v_rev numeric; v_cost numeric;
begin
  if auth.uid() is null or not public.zella_admin_can('billing.view') then raise exception 'NOT_ALLOWED'; end if;
  b := public.zella_billing_plan_current(p_business_id);
  if v_owner and b.id is not null then
    ep := public.zella_plan_effective_price(p_business_id);
    v_rev := case when b.billing_interval = 'yearly' then (ep ->> 'amount_minor')::numeric / 12 else (ep ->> 'amount_minor')::numeric end;
    v_cost := (b.estimate ->> 'monthly_cost_cents')::numeric;
  end if;
  return jsonb_build_object('can_edit', public.zella_admin_can('billing.manage'), 'costs_visible', v_owner,
    'can_approve', public.zella_can_approve(),
    'settings', public.zella_billing_settings() - 'unit_costs' - case when v_owner then '' else 'target_margin_percent' end,
    'plan', case when b.id is not null then jsonb_build_object('version', b.version, 'tier', b.tier, 'billing_interval', b.billing_interval,
      'price_cents', b.price_cents, 'setup_fee_cents', b.setup_fee_cents, 'minutes', b.minutes, 'texts', b.texts, 'emails', b.emails,
      'team_seats', b.team_seats, 'phone_numbers', b.phone_numbers, 'locations', b.locations, 'languages', to_jsonb(b.languages),
      'trial_enabled', b.trial_enabled, 'overage_cents_per_minute', b.overage_cents_per_minute, 'catalog_version', b.catalog_version,
      'estimate', case when v_owner then b.estimate end,
      'margin_after_discount', case when v_owner and v_rev > 0 and v_cost is not null then jsonb_build_object(
          'monthly_revenue_cents', round(v_rev), 'monthly_cost_cents', round(v_cost), 'margin_percent', round((v_rev - v_cost) * 100 / v_rev, 1),
          'discount_minor', ep -> 'discount_minor') end,
      'acknowledged_warnings', case when v_owner then b.acknowledged_warnings
        else (select coalesce(jsonb_agg(a), '[]'::jsonb) from jsonb_array_elements(b.acknowledged_warnings) a
               where a ->> 'code' not in ('costs_not_configured', 'loss', 'below_target_margin', 'overage_below_cost')) end,
      'saved_at', b.created_at) end,
    -- a Custom price waiting for approval (the plan step shows it, and asks before a new one replaces it); no cost
    'pending_request', (select jsonb_build_object('id', c.id, 'requested_at', c.requested_at,
        'requested_by', jsonb_build_object('id', c.requested_by, 'email', (select u.email from auth.users u where u.id = c.requested_by)),
        'values', c.plan_values - 'contact_limits' - 'estimate')
      from public.custom_plan_requests c where c.business_id = p_business_id and c.status = 'pending' order by c.requested_at desc limit 1),
    'versions', coalesce((select jsonb_agg(jsonb_build_object('version', v.version, 'tier', v.tier, 'price_cents', v.price_cents,
        'billing_interval', v.billing_interval, 'catalog_version', v.catalog_version, 'saved_at', v.created_at) order by v.version desc)
      from public.business_plans v where v.business_id = p_business_id), '[]'::jsonb));
end $function$;

revoke all on function public.zella_plan_evaluate_internal(jsonb) from public, anon, authenticated;
grant execute on function public.zella_plan_evaluate_internal(jsonb) to service_role;

do $$
declare s text;
  known constant jsonb := '{
    "public.zella_plan_evaluate(jsonb)": "5600b52b78fae899728f2b7ec97b22d8",
    "public.zella_admin_plan_save(uuid,jsonb,jsonb,text)": "6447fcf1487134aa0b22cc1b07c6911d",
    "public.zella_admin_plan_get(uuid)": "667ee782ea52c23eee80b8efb94aaf3f",
    "public.zella_billing_settings()": "6888ccdac714dde962f213c4f6aacf4a"
  }';
  owned constant jsonb := '{
    "public.zella_plan_evaluate_internal(jsonb)": "4471415fa820f2989957f50521a6d2f5",
    "public.zella_admin_custom_plan_decide(uuid,text,text)": "165fca3d1e636f76ff5651154a3cb00b",
    "public.zella_admin_approvals_page(jsonb)": "e1fc20f4c526a7c089919d8db004019b",
    "public.zella_custom_plan_withdraw(uuid,uuid,text)": "b815f74c4c9743f0e7a53a09c95e40be"
  }';
begin
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) <> known ->> s then raise exception 'VERSION_MISMATCH: % after the change is not this file''s version', s; end if;
  end loop;
  for s in select jsonb_object_keys(owned) loop
    if md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then raise exception 'VERSION_MISMATCH: % is not this file''s version', s; end if;
  end loop;
end $$;

commit;
