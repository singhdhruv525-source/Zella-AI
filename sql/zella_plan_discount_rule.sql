-- Zella Voice: one plan-fee discount at a time, owner approval above 10%, and the effective plan price (owner decisions
-- "Plans and offers (2 Dec 2026)" O1 and O2, refining P3; owner controls audit for Offers, Must 4 to 6; BIL-1, BIZ-7,
-- REQ-BIL-27, SEC-18, DB-11).
-- Purpose:
--   1. The owner's rules as settings (billing_discount_policy, one platform row, owner only to change, audited):
--      offer_with_setup_discount false (O1: a business with a setup discount can't claim an offer),
--      setup_counts_one_per_year true (O1: the setup discount counts toward one discount a year),
--      approval_above_bp 1000 (O2: above 10% waits for the owner's approval; 10% or less applies at once).
--   2. Approval requests (discount_approvals): one row per setup discount or offer claim above the threshold, pending
--      until a Zella Voice owner approves or declines it (zella_admin_discount_decide, owner and a two step sign in,
--      audited before and after in the same transaction). A discount a Zella Voice owner enters is approved at once.
--      A declined offer claim is cancelled, so it no longer counts toward one a year.
--   3. zella_admin_plan_discount_set (P3), by exact text replacement: the setup discount is locked after the business's
--      first paid plan invoice (DISCOUNT_LOCKED); refused while the business holds an offer (OFFER_HELD) or used one in
--      the last 12 months (ONE_PER_YEAR); above the threshold it is saved as pending approval (an earlier pending one is
--      withdrawn); the answer and audit row say so.
--   4. zella_offer_redeem_core, by exact text replacement: refuses has_setup_discount (or one_per_year when the owner
--      allows both) while a setup discount above 0 exists; a claim above the threshold is saved with a pending approval.
--      zella_offer_reason_text gains the words.
--   5. zella_plan_effective_price(business), server only: the one place that combines them. List price (the newest saved
--      plan's fee), then the setup discount in force (the newest one not waiting for or refused approval), then the
--      offer in force (a held claim, approved when it needed approval, still running: pending, or confirmed and
--      repeating or forever). Plan fee only; never the setup fee, usage, packs or add-ons. At most one applies (O1): the
--      setup discount wins; among offers the larger. Integer cents, one rounding rule (zella_plan_fee_after_discount:
--      half up). A fixed offer never takes the fee below 0. Full breakdown; charged_by_stripe is always false today.
--      zella_plan_effective_prices (P3's read) now uses the setup discount in force, and zella_admin_plan_pricing adds
--      the breakdown as "effective".
--   6. Reads and the owner's switch: zella_admin_discount_policy() (billing.view + MFA), zella_admin_discount_policy_save
--      (owner + MFA, audited), zella_admin_effective_plan_price(business) (billing.view + MFA).
-- Dependencies: sql/zella_pricing_v11.sql and sql/zella_offers_owner_only.sql (both built, not applied: apply them
-- first), zella_function_archive, zella_admin_require, zella_mfa_satisfied, zella_is_zella_owner, zella_platform_alert.
-- Who can do what after it: billing.manage + MFA enters a setup discount (above the threshold it waits); a Zella Voice
-- owner + MFA approves or declines and changes the rules; billing.view + MFA reads; business members get nothing new.
-- Version guard (DB-3): each changed function must be the version this file was written against or already this
-- file's; each new function absent or exactly this file's (md5 of each, so a later change to one is never overwritten
-- by a re-run). Otherwise VERSION_MISMATCH and nothing changes. Safe to run twice.
-- Re-running an earlier file of the chain after this one refuses (its own guard): roll back newest first.
-- Verify: tests/plan_discount_rule/run.sh. Rollback: sql/rollback/zella_plan_discount_rule_rollback.sql (refuses while an
-- approval request exists or a setup discount is waiting, so no record is lost, DB-4).
-- Needs the owner's approval before it is applied to production (NN-4). Nothing here calls Stripe or charges anyone.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- businesses and offers carry the voice and call path: wait at most 2 seconds for a lock on them, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';

create or replace function pg_temp.zella_plan_discount_rule_swap(p_sig text, p_md5 text, p_old text, p_new text) returns void
language plpgsql as $$
declare d text := pg_get_functiondef(p_sig::regprocedure);
begin
  if position(p_new in d) > 0 then return; end if;
  if md5(d) <> p_md5 and not exists (select 1 from public.zella_function_archive a where a.migration = 'zella_plan_discount_rule'
                                       and a.signature = p_sig and a.definition_md5 = p_md5) then
    raise exception 'VERSION_MISMATCH: % is not a version this file was written for', p_sig;
  end if;
  if (length(d) - length(replace(d, p_old, ''))) / length(p_old) <> 1 then raise exception 'VERSION_MISMATCH: % block not found once', p_sig; end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  values ('zella_plan_discount_rule', p_sig, d, md5(d)) on conflict (migration, signature) do nothing;
  execute replace(d, p_old, p_new);
end $$;

do $$
declare s text;
  changed constant jsonb := '{
    "public.zella_admin_plan_discount_set(uuid,integer,text)": ["675d44f78c6504a6e002f93ff7b0fe23", "607ffb394eb043ec388a537565c4d6f6"],
    "public.zella_plan_effective_prices(uuid)": ["555895d605d0ee92703c67cc632bc324", "f10aa376982e05f490a9108963a31d5d"],
    "public.zella_admin_plan_pricing(uuid)": ["dd85ce133461e92282e8c607f978d22d", "2caf72f4690a13261bc3ec125835644a"],
    "public.zella_offer_redeem_core(uuid,uuid,text,text,text)": ["d1617bad35a3e0f3a12ab22476b3b851", "e1a624906222638dd66caa3b6a6dda04"],
    "public.zella_offer_reason_text(text)": ["961a7b6246f6a9c49252615d3afe9070", "cd23fbfa7eb0cadd5109ea58a3abc99a"]
  }';
  -- every function this file makes, with this file's fingerprint: on a re-run each one present must still be exactly
  -- this file's, so a later change to one is never overwritten (the postflight below proves the fingerprints current)
  owned constant jsonb := '{
    "public.zella_discount_policy()": "ef6a7616eb3d4aa6cba4a7a2b3c3d6af",
    "public.zella_plan_discount_in_force(uuid)": "9921bcd5a8699b5f759ca7fda56f832e",
    "public.zella_plan_discount_pending(uuid)": "8eac9fe904576bb1554661abe2316562",
    "public.zella_offer_redemption_running(public.offer_redemptions)": "0c12b975c7b3fc8da4282e104aa970a5",
    "public.zella_plan_invoice_paid(uuid)": "825f40beb476f23a5c519369f9030bb3",
    "public.zella_offer_discount_block(uuid,public.offers)": "f17d2cc09d435b7ca65687ae36f072da",
    "public.zella_offer_for_yearly(jsonb)": "377e8a83b25c46abca3e6abf595a4dda",
    "public.zella_discount_approvals_sweep()": "349f9daece07119aae3001d6a2081dad",
    "public.zella_discount_daily_digest()": "e20de108bded110aa93c6efbc0398e11",
    "public.zella_plan_discount_limit_trg()": "8e4cc091469896d4ac3a33b85019d1fe",
    "public.zella_offer_terms_guard_trg()": "d8873c66489241390f5bd05c4609a649",
    "public.zella_offer_claim_needs_approval(public.offer_redemptions)": "09a16613c6c98fc2a4356da53d5f953d",
    "public.zella_plan_effective_price(uuid)": "9baff25bf412f8cb111f4bd6c636169c",
    "public.zella_admin_effective_plan_price(uuid)": "0ad3870b7a5688e3c91b5a178007764c",
    "public.zella_admin_discount_decide(uuid,text,text)": "8ea9d01a69f574f896c2442e2a78e820",
    "public.zella_admin_discount_policy()": "0aaf811a945f0f4f22826e8b5c0c4d3f",
    "public.zella_admin_discount_policy_save(jsonb)": "1d0158d5e78d19293b4b42633c3d6d0a",
    "public.zella_discount_approval_request(uuid,text,uuid,uuid,integer,bigint,text,uuid)": "33ce4cf01c5ea5cc29a4609d220eb6ab",
    "public.zella_can_approve(uuid)": "3100aaba49e53f520bec13460dae0038",
    "public.zella_admin_approver_grant(uuid,boolean,text)": "b388af9addbfcfeac09137db07120c0a",
    "public.zella_admin_approver_status()": "63a3cce3db9894dd47457fe22d404161"
  }';
begin
  if to_regclass('public.zella_function_archive') is null or to_regclass('public.business_plan_discounts') is null
     or to_regprocedure('public.zella_plan_fee_after_discount(bigint,integer)') is null
     or to_regprocedure('public.zella_is_zella_owner()') is null or to_regprocedure('public.zella_mfa_satisfied()') is null
     or to_regprocedure('public.zella_admin_require(text)') is null
     or to_regprocedure('public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_pricing_v11.sql and sql/zella_offers_owner_only.sql first';
  end if;
  for s in select jsonb_object_keys(changed) loop
    if to_regprocedure(s) is null or md5(pg_get_functiondef(s::regprocedure)) not in (changed -> s ->> 0, changed -> s ->> 1) then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', s;
    end if;
  end loop;
  if to_regclass('public.discount_approvals') is not null and not exists (
       select 1 from public.zella_function_archive where migration = 'zella_plan_discount_rule') then
    raise exception 'VERSION_MISMATCH: a discount_approvals table this file did not make already exists';
  end if;
  -- every new function is absent, or this file made it (its archive rows exist) and it is still exactly this file's
  if exists (select 1 from jsonb_object_keys(owned) f where to_regprocedure(f) is not null)
     and not exists (select 1 from public.zella_function_archive where migration = 'zella_plan_discount_rule') then
    raise exception 'VERSION_MISMATCH: a function this file makes already exists';
  end if;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'VERSION_MISMATCH: % changed after this file made it', s;
    end if;
  end loop;
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 1. The owner's rules (platform owned, one row; TEN-10) and the approval requests (tenant owned)
-- ---------------------------------------------------------------------------------------------------------------
create table if not exists public.billing_discount_policy (
  id boolean primary key default true check (id),
  offer_with_setup_discount boolean not null default false,   -- O1: false = a business with a setup discount can't claim an offer
  setup_counts_one_per_year boolean not null default true,    -- O1: the setup discount counts toward one discount a year
  approval_above_bp integer not null default 1000 check (approval_above_bp between 0 and 10000),   -- O2: above 10% waits
  -- proposals the owner may change (the owner review's recommendations, sections 8 and 9 of the missing-controls report):
  approval_expire_days integer not null default 14 check (approval_expire_days between 1 and 90),   -- a request waits at most this long
  offer_approval_at_offer boolean not null default true,      -- an offer a Zella Voice owner made or approved needs no approval per claim
  yearly_offer_rule text not null default 'refuse' check (yearly_offer_rule in ('refuse', 'first_month_equivalent')),
                                                             -- offers on yearly plans: refused unless made for yearly plans, or one month's worth
  forever_offers_allowed boolean not null default false,      -- "forever" offers; when allowed, every claim still waits for the owner
  admin_daily_discount_limit integer not null default 10 check (admin_daily_discount_limit between 0 and 1000),
                                                             -- setup discounts one admin (not an owner) may enter in 24 hours
  updated_by uuid,
  updated_at timestamptz not null default now()
);
insert into public.billing_discount_policy (id) values (true) on conflict (id) do nothing;

create table if not exists public.discount_approvals (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses (id) on delete cascade,
  source text not null check (source in ('setup', 'offer')),
  plan_discount_id uuid unique references public.business_plan_discounts (id) on delete cascade,
  redemption_id uuid unique references public.offer_redemptions (id) on delete cascade,
  percent_bp integer check (percent_bp between 0 and 10000),
  amount_off_minor bigint check (amount_off_minor > 0),
  currency text check (currency ~ '^[A-Z]{3}$'),
  status text not null default 'pending' check (status in ('pending', 'approved', 'declined', 'withdrawn', 'expired')),
  expires_at timestamptz,
  requested_by uuid,
  requested_at timestamptz not null default now(),
  decided_by uuid,
  decided_at timestamptz,
  note text check (note is null or length(note) <= 500),
  check ((source = 'setup') = (plan_discount_id is not null) and (source = 'offer') = (redemption_id is not null)),
  check ((percent_bp is null) <> (amount_off_minor is null)),
  check ((status in ('pending', 'withdrawn', 'expired')) = (decided_at is null) or status in ('withdrawn', 'expired'))
);
create index if not exists discount_approvals_status_idx on public.discount_approvals (status, requested_at);
create index if not exists discount_approvals_business_idx on public.discount_approvals (business_id, requested_at desc);

-- R1 (owner decision, Running the platform): the owner grants chosen admins the right to approve what the owner approves.
-- A grant per admin, not per role (so super_admin doesn't inherit it); granted and revoked only by a Zella Voice owner.
-- No existing permission covered approvals (role permissions are per role, and zella_admin_can lets super_admin hold every
-- non-owner permission), hence this table.
create table if not exists public.platform_admin_grants (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.platform_admins (user_id) on delete cascade,
  grant_key text not null check (grant_key in ('approvals.decide')),
  granted_by uuid not null,
  granted_at timestamptz not null default now(),
  revoked_by uuid,
  revoked_at timestamptz,
  note text check (note is null or length(note) <= 500)
);
create unique index if not exists platform_admin_grants_active_idx on public.platform_admin_grants (user_id, grant_key) where revoked_at is null;

do $$ declare t text; begin
  foreach t in array array['billing_discount_policy', 'discount_approvals', 'platform_admin_grants'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from public, anon, authenticated', t);
    execute format('grant all on public.%I to service_role', t);
  end loop;
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 2. Helpers (server only)
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_discount_policy() returns public.billing_discount_policy
language sql stable security definer set search_path = public as $$
  select * from public.billing_discount_policy where id;
$$;

-- the setup discount in force: the newest one that isn't waiting for or refused approval (a row with 0% removes it)
create or replace function public.zella_plan_discount_in_force(p_business_id uuid) returns public.business_plan_discounts
language sql stable security definer set search_path = public as $$
  select d.* from public.business_plan_discounts d left join public.discount_approvals a on a.plan_discount_id = d.id
   where d.business_id = p_business_id and (a.id is null or a.status = 'approved')
   order by d.seq desc limit 1;
$$;

-- a setup discount waiting for the owner, when it is the newest one entered
create or replace function public.zella_plan_discount_pending(p_business_id uuid) returns public.discount_approvals
language sql stable security definer set search_path = public as $$
  select a.* from public.discount_approvals a join public.business_plan_discounts d on d.id = a.plan_discount_id
   where a.business_id = p_business_id and a.status = 'pending'
     and d.seq = (select max(x.seq) from public.business_plan_discounts x where x.business_id = p_business_id)
   limit 1;
$$;

-- a claim still taking money off: waiting for its first plan invoice, or confirmed and repeating (within its months)
-- or forever. A confirmed "once" claim has been used.
create or replace function public.zella_offer_redemption_running(r public.offer_redemptions) returns boolean
language sql stable set search_path = public as $$
  select r.status = 'pending'
      or (r.status = 'confirmed' and (r.terms ->> 'duration' = 'forever'
          or (r.terms ->> 'duration' = 'repeating' and r.confirmed_at
              + make_interval(months => coalesce((r.terms ->> 'duration_months')::int, 0)) > now())));
$$;

-- P3 lock: the business has paid a plan invoice (a Stripe invoice for its subscription, not a pack or a setup-only charge)
create or replace function public.zella_plan_invoice_paid(p_business_id uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.payments p where p.business_id = p_business_id and p.status in ('succeeded', 'refunded')
                   and p.metadata ->> 'billing_reason' in ('subscription_create', 'subscription_cycle', 'subscription_update'));
$$;

-- an offer made for yearly plans: its eligibility requires the yearly billing interval (match all)
create or replace function public.zella_offer_for_yearly(p_eligibility jsonb) returns boolean
language sql immutable set search_path = public as $$
  select coalesce(p_eligibility ->> 'match', 'all') = 'all' and exists (
    select 1 from jsonb_array_elements(coalesce(p_eligibility -> 'rules', '[]'::jsonb)) r
     where r ->> 'field' = 'billing_interval' and r -> 'values' = '["yearly"]'::jsonb);
$$;

-- O1 for offers: a setup discount above 0 (in force or waiting) blocks a claim, unless the owner allows both; then it
-- still counts toward one a year for 12 months from when it was entered. Yearly plans: an offer not made for them is
-- refused while the owner's rule says so (the price list: no extra discount on top of yearly billing).
create or replace function public.zella_offer_discount_block(p_business_id uuid, p_offer public.offers) returns text
language plpgsql stable security definer set search_path = public as $$
declare pol public.billing_discount_policy := public.zella_discount_policy(); d public.business_plan_discounts;
        b public.business_plans := public.zella_billing_plan_current(p_business_id);
begin
  if b.billing_interval = 'yearly' and pol.yearly_offer_rule = 'refuse' and not public.zella_offer_for_yearly(p_offer.eligibility) then
    return 'not_on_yearly_plans';
  end if;
  select x.* into d from public.business_plan_discounts x left join public.discount_approvals a on a.plan_discount_id = x.id
   where x.business_id = p_business_id and (a.id is null or a.status in ('approved', 'pending'))
   order by x.seq desc limit 1;
  if d.id is null or d.percent_bp = 0 then return null; end if;
  if not coalesce(pol.offer_with_setup_discount, false) then return 'has_setup_discount'; end if;
  if coalesce(pol.setup_counts_one_per_year, true) and d.entered_at > now() - interval '1 year' then return 'one_per_year'; end if;
  return null;
end $$;

-- O2 for offers: a claim above the threshold of the plan fee (a fixed amount against the saved plan's fee; with no plan
-- saved a fixed amount always waits). 100% and "forever" always wait. With offer_approval_at_offer, an offer a Zella
-- Voice owner made or approved is already the owner's approval.
create or replace function public.zella_offer_claim_needs_approval(r public.offer_redemptions) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare pol public.billing_discount_policy := public.zella_discount_policy(); b public.business_plans; o public.offers;
begin
  if coalesce((r.terms ->> 'percent_off_bp')::int, 0) >= 10000 or r.terms ->> 'duration' = 'forever' then return true; end if;
  select * into o from public.offers where id = r.offer_id;
  -- R1: the offer's own approval counts only when it came from an approver other than the person claiming
  if pol.offer_approval_at_offer and exists (select 1 from unnest(array[o.approved_by, o.created_by]) x(u)
       where x.u is not null and x.u is distinct from r.claimed_by and public.zella_can_approve(x.u)) then return false; end if;
  if r.terms ->> 'discount_kind' = 'percent' then
    return coalesce((r.terms ->> 'percent_off_bp')::int, 0) > pol.approval_above_bp;
  end if;
  b := public.zella_billing_plan_current(r.business_id);
  return b.id is null or b.price_cents is null or b.price_cents = 0
      or coalesce((r.terms ->> 'amount_off_cents')::bigint, 0) * 10000 > pol.approval_above_bp::bigint * b.price_cents;
end $$;

-- R1: who may approve: a Zella Voice owner, or an active admin the owner granted approvals.decide
create or replace function public.zella_can_approve(p_user uuid default auth.uid()) returns boolean
language sql stable security definer set search_path = public as $$
  select p_user is not null and exists (select 1 from public.platform_admins pa where pa.user_id = p_user and pa.is_active
    and (pa.role = 'zella_owner' or exists (select 1 from public.platform_admin_grants g where g.user_id = p_user
                                              and g.grant_key = 'approvals.decide' and g.revoked_at is null)));
$$;

-- R1: every platform admin's approver status by the same rule as zella_can_approve, for the admins list (the edge reads
-- it with the service key after its own security.view check): approver true with via "owner" or "grant", else false.
-- Server only (SEC-7).
create or replace function public.zella_admin_approver_status() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('admins', coalesce(jsonb_agg(jsonb_build_object(
      'user_id', pa.user_id,
      'approver', public.zella_can_approve(pa.user_id),
      'via', case when not public.zella_can_approve(pa.user_id) then null when pa.role = 'zella_owner' then 'owner' else 'grant' end,
      'granted_at', (select max(g.granted_at) from public.platform_admin_grants g where g.user_id = pa.user_id
                        and g.grant_key = 'approvals.decide' and g.revoked_at is null)) order by pa.created_at, pa.user_id), '[]'::jsonb))
    from public.platform_admins pa;
$$;

-- R1: a Zella Voice owner grants or revokes approvals.decide for another admin (two step sign in, audited before and
-- after). Codes: NOT_ALLOWED, OWNER_ONLY, MFA_REQUIRED, INVALID_INPUT, NOT_FOUND.
create or replace function public.zella_admin_approver_grant(p_user_id uuid, p_grant boolean, p_note text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_had boolean;
begin
  if v_uid is null or public.zella_admin_role() is null then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_is_zella_owner() then raise exception 'OWNER_ONLY'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if p_user_id is null or p_grant is null or length(coalesce(p_note, '')) > 500 then raise exception 'INVALID_INPUT'; end if;
  if not exists (select 1 from public.platform_admins where user_id = p_user_id and is_active and role <> 'zella_owner') then raise exception 'NOT_FOUND'; end if;
  v_had := exists (select 1 from public.platform_admin_grants where user_id = p_user_id and grant_key = 'approvals.decide' and revoked_at is null);
  if v_had = p_grant then return jsonb_build_object('result', 'unchanged', 'user_id', p_user_id, 'approver', p_grant); end if;
  if p_grant then
    insert into public.platform_admin_grants (user_id, grant_key, granted_by, note) values (p_user_id, 'approvals.decide', v_uid, nullif(btrim(p_note), ''));
  else
    update public.platform_admin_grants set revoked_by = v_uid, revoked_at = now()
     where user_id = p_user_id and grant_key = 'approvals.decide' and revoked_at is null;
  end if;
  insert into public.audit_logs (user_id, action, entity_type, entity_id, old_data, new_data)
  values (v_uid, case when p_grant then 'admins.approver_granted' else 'admins.approver_revoked' end, 'platform_admin', p_user_id,
          jsonb_build_object('approver', v_had), jsonb_build_object('approver', p_grant, 'note', nullif(btrim(p_note), '')));
  return jsonb_build_object('result', 'saved', 'user_id', p_user_id, 'approver', p_grant);
end $$;

-- O2 and R1: one approval request, always pending (nobody approves their own request, not even the owner), with the
-- approvers alerted; its audit row in the same transaction
create or replace function public.zella_discount_approval_request(p_business_id uuid, p_source text, p_plan_discount_id uuid,
  p_redemption_id uuid, p_percent_bp integer, p_amount_off_minor bigint, p_currency text, p_by uuid) returns public.discount_approvals
language plpgsql security definer set search_path = public as $$
declare a public.discount_approvals;
begin
  insert into public.discount_approvals (business_id, source, plan_discount_id, redemption_id, percent_bp, amount_off_minor, currency, status,
                                         requested_by, expires_at)
  values (p_business_id, p_source, p_plan_discount_id, p_redemption_id, p_percent_bp, p_amount_off_minor, p_currency, 'pending', p_by,
          now() + make_interval(days => (public.zella_discount_policy()).approval_expire_days))
  returning * into a;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (p_business_id, p_by, 'billing.discount_approval_requested', 'discount_approval', a.id,
          jsonb_build_object('source', p_source, 'percent_bp', p_percent_bp, 'amount_off_minor', p_amount_off_minor, 'status', a.status));
  if a.status = 'pending' then
    perform public.zella_platform_alert('discount_approval_needed', 'A discount is waiting for your approval',
      'A discount above the approval limit was entered. It applies only once an approver (the owner or an admin the owner chose) approves it.', 'info', p_business_id,
      'discount_approval:' || a.id, '{}'::jsonb);
  end if;
  return a;
end $$;

-- fraud limit (owner review 9.3): an admin who isn't a Zella Voice owner may enter at most admin_daily_discount_limit
-- setup discounts above 0 in 24 hours (DAILY_LIMIT_REACHED); the owner's digest lists every one
create or replace function public.zella_plan_discount_limit_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_limit int := (public.zella_discount_policy()).admin_daily_discount_limit;
begin
  if new.percent_bp > 0 and not exists (select 1 from public.platform_admins pa where pa.user_id = new.entered_by and pa.is_active and pa.role = 'zella_owner') then
    -- one admin's saves are counted one at a time, across businesses (a save holds only its own business's locks), so
    -- two overlapping saves can't both see room for one more; the count below runs after the lock, on a fresh snapshot
    perform pg_advisory_xact_lock(hashtextextended('zella_discount_daily:' || coalesce(new.entered_by::text, ''), 0));
    if (select count(*) from public.business_plan_discounts d where d.entered_by = new.entered_by and d.percent_bp > 0
         and d.entered_at > now() - interval '24 hours') >= v_limit then
      raise exception 'DAILY_LIMIT_REACHED';
    end if;
  end if;
  return new;
end $$;
drop trigger if exists zella_plan_discount_limit on public.business_plan_discounts;
create trigger zella_plan_discount_limit before insert on public.business_plan_discounts for each row execute function public.zella_plan_discount_limit_trg();

-- 100% and "forever" (owner review 9.2): a 100% offer must end (duration repeating, so it has an end), and "forever" is
-- refused unless the owner allows it (claims of either always wait for the owner). Checked when terms are written only,
-- so pausing or ending an existing offer is never blocked.
create or replace function public.zella_offer_terms_guard_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'UPDATE' and new.percent_off_bp is not distinct from old.percent_off_bp and new.duration is not distinct from old.duration then return new; end if;
  if new.percent_off_bp >= 10000 and new.duration <> 'repeating' then raise exception 'END_REQUIRED'; end if;
  if new.duration = 'forever' and not (public.zella_discount_policy()).forever_offers_allowed then raise exception 'FOREVER_NOT_ALLOWED'; end if;
  return new;
end $$;
drop trigger if exists zella_offer_terms_guard on public.offers;
create trigger zella_offer_terms_guard before insert or update of percent_off_bp, duration on public.offers for each row execute function public.zella_offer_terms_guard_trg();

-- approvals don't wait forever (owner review 4): a request older than its expiry is expired (a setup discount never comes
-- into force; an offer claim is cancelled) with an audit row, and while any waits the owner gets one reminder record a
-- day (a platform alert, never a message: NN-3). Server only; zella_offers_tick runs it (zella_discount_controls.sql).
create or replace function public.zella_discount_approvals_sweep() returns jsonb
language plpgsql security definer set search_path = public as $$
declare a public.discount_approvals; n int := 0; w int;
begin
  for a in select * from public.discount_approvals where status = 'pending' and expires_at <= now() order by expires_at for update skip locked limit 500 loop
    update public.discount_approvals set status = 'expired', note = 'Not approved in time' where id = a.id;
    insert into public.audit_logs (business_id, action, entity_type, entity_id, old_data, new_data)
    values (a.business_id, 'billing.discount_approval_expired', 'discount_approval', a.id, jsonb_build_object('status', 'pending'),
            jsonb_build_object('status', 'expired', 'expires_at', a.expires_at));
    if a.redemption_id is not null then
      update public.offer_redemptions set status = 'cancelled', ended_at = now(), note = 'Approval expired', updated_at = now()
       where id = a.redemption_id and status = 'pending';
    end if;
    n := n + 1;
  end loop;
  select count(*) into w from public.discount_approvals where status = 'pending';
  if w > 0 then
    perform public.zella_platform_alert('discount_approvals_waiting', 'Discounts are waiting for your approval',
      format('%s discount(s) wait for a Zella Voice owner. Each expires if not approved in time.', w), 'info', null,
      'discount_waiting:' || to_char(now() at time zone 'UTC', 'YYYY-MM-DD'), '{}'::jsonb);
  end if;
  return jsonb_build_object('expired', n, 'waiting', w);
end $$;

-- the owner's daily digest of every discount granted (owner review 9.3): one record a day (a platform alert, never a
-- message), counting setup discounts entered, by whom, self-approved ones and offer claims in the last 24 hours
create or replace function public.zella_discount_daily_digest() returns jsonb
language plpgsql security definer set search_path = public as $$
declare v jsonb;
begin
  select jsonb_build_object(
      'setup_discounts', (select count(*) from public.business_plan_discounts where percent_bp > 0 and entered_at > now() - interval '24 hours'),
      'by_admin', coalesce((select jsonb_object_agg(coalesce(u.email, d.entered_by::text), d.n) from (
          select entered_by, count(*) as n from public.business_plan_discounts where percent_bp > 0 and entered_at > now() - interval '24 hours'
           group by entered_by) d left join auth.users u on u.id = d.entered_by), '{}'::jsonb),
      'approved', (select count(*) from public.discount_approvals where status = 'approved' and decided_at > now() - interval '24 hours'),
      'offer_claims', (select count(*) from public.offer_redemptions where created_at > now() - interval '24 hours'),
      'waiting', (select count(*) from public.discount_approvals where status = 'pending'),
      'expired', (select count(*) from public.discount_approvals where status = 'expired' and requested_at > now() - interval '15 days'))
    into v;
  if (v ->> 'setup_discounts')::int + (v ->> 'offer_claims')::int > 0 then
    perform public.zella_platform_alert('discount_digest', 'Discounts granted in the last 24 hours',
      format('%s setup discount(s), %s offer claim(s), %s approved, %s waiting.', v ->> 'setup_discounts', v ->> 'offer_claims',
             v ->> 'approved', v ->> 'waiting'), 'info', null, 'discount_digest:' || to_char(now() at time zone 'UTC', 'YYYY-MM-DD'), v);
  end if;
  return v;
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 3. The effective plan price: list, then the setup discount, then the offer, by the rule (server only)
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_plan_effective_price(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare b public.business_plans; d public.business_plan_discounts; pa public.discount_approvals; pol public.billing_discount_policy;
        v_list bigint; v_after bigint; v_setup bigint := 0; v_steps jsonb := '[]'; v_offers jsonb := '[]'; v_best jsonb; o jsonb;
        r public.offer_redemptions; v_approval text; v_off bigint; v_reason text; v_applied text; v_yearly text;
begin
  pol := public.zella_discount_policy();
  b := public.zella_billing_plan_current(p_business_id);
  v_list := b.price_cents; v_after := v_list;
  d := public.zella_plan_discount_in_force(p_business_id);
  pa := public.zella_plan_discount_pending(p_business_id);

  -- 1. the setup discount (P3), when one above 0 is in force
  if d.id is not null and d.percent_bp > 0 then
    v_setup := case when v_list is null then null else v_list - public.zella_plan_fee_after_discount(v_list, d.percent_bp) end;
    v_after := case when v_list is null then null else v_list - v_setup end;
    v_applied := 'setup';
    v_steps := v_steps || jsonb_build_object('source', 'setup', 'discount_id', d.id, 'percent_bp', d.percent_bp, 'applied', true,
      'discount_minor', v_setup, 'after_minor', v_after, 'entered_at', d.entered_at,
      'entered_by', jsonb_build_object('id', d.entered_by, 'email', (select u.email from auth.users u where u.id = d.entered_by)),
      'approved_by', (select case when a.decided_by is null then null else jsonb_build_object('id', a.decided_by,
                        'email', (select u.email from auth.users u where u.id = a.decided_by)) end
                        from public.discount_approvals a where a.plan_discount_id = d.id));
  end if;

  -- 2. offers the business holds; the larger one that may apply is chosen, every other one says why not
  for r in select x.* from public.offer_redemptions x
            where x.business_id = p_business_id and x.status in ('pending', 'confirmed') order by x.created_at desc limit 50 loop
    -- at most the 50 newest held claims (SCL-2): one discount a year means a business normally holds one
    if not public.zella_offer_redemption_running(r) then continue; end if;
    v_approval := (select a.status from public.discount_approvals a where a.redemption_id = r.id);
    v_off := case when v_list is null then null
                  when r.terms ->> 'discount_kind' = 'percent' then v_list - public.zella_plan_fee_after_discount(v_list, (r.terms ->> 'percent_off_bp')::int)
                  when upper(coalesce(r.terms ->> 'currency', '')) <> b.currency then null
                  else least((r.terms ->> 'amount_off_cents')::bigint, v_list) end;
    -- yearly plans (the owner's yearly_offer_rule): refused, or one month's worth of the discount, unless made for yearly plans
    v_yearly := null;
    if b.billing_interval = 'yearly' and v_off is not null
       and not public.zella_offer_for_yearly((select x.eligibility from public.offers x where x.id = r.offer_id)) then
      if pol.yearly_offer_rule = 'refuse' then v_yearly := 'not_on_yearly_plans'; else v_off := (v_off + 6) / 12; end if;
    end if;
    v_reason := case when v_approval = 'pending' then 'waiting_for_approval'
                     when v_approval = 'declined' then 'declined'
                     when v_list is null then 'no_plan_saved'
                     when v_approval = 'expired' then 'approval_expired'
                     when v_off is null then 'currency_differs'
                     when v_yearly is not null then v_yearly end;
    v_offers := v_offers || jsonb_build_object('source', 'offer', 'redemption_id', r.id, 'offer_id', r.offer_id, 'offer_name', r.terms ->> 'offer_name',
      'status', r.status, 'approval', v_approval, 'kind', r.terms ->> 'discount_kind', 'percent_off_bp', (r.terms ->> 'percent_off_bp')::int,
      'amount_off_minor', (r.terms ->> 'amount_off_cents')::bigint, 'duration', r.terms ->> 'duration',
      'duration_months', (r.terms ->> 'duration_months')::int, 'claimed_at', r.created_at, 'discount_minor', v_off, 'reason', v_reason);
  end loop;
  select x.value into v_best from jsonb_array_elements(v_offers) as x(value) where x.value ->> 'reason' is null
   order by (x.value ->> 'discount_minor')::bigint desc, x.value ->> 'claimed_at' desc limit 1;
  for o in select x.value from jsonb_array_elements(v_offers) as x(value) loop
    if o ->> 'reason' is null and v_applied = 'setup' then
      o := o || jsonb_build_object('applied', false, 'reason', 'setup_discount_wins', 'discount_minor', 0, 'after_minor', v_after);
    elsif o ->> 'reason' is null and o ->> 'redemption_id' = v_best ->> 'redemption_id' then
      v_after := v_after - (o ->> 'discount_minor')::bigint; v_applied := 'offer';
      o := o || jsonb_build_object('applied', true, 'after_minor', v_after);
    elsif o ->> 'reason' is null then
      o := o || jsonb_build_object('applied', false, 'reason', 'one_discount_at_a_time', 'discount_minor', 0, 'after_minor', v_after);
    else
      o := o || jsonb_build_object('applied', false, 'discount_minor', 0, 'after_minor', v_after);
    end if;
    v_steps := v_steps || o;
  end loop;

  return jsonb_build_object(
    'business_id', p_business_id, 'currency', coalesce(b.currency, 'USD'), 'rounding', 'half_up_cents', 'applies_to', 'plan_fee',
    'rule', jsonb_build_object('one_discount_at_a_time', not pol.offer_with_setup_discount, 'setup_discount_wins', true,
              'setup_counts_one_per_year', pol.setup_counts_one_per_year, 'approval_above_bp', pol.approval_above_bp),
    'plan', case when b.id is null then null else jsonb_build_object('id', b.id, 'version', b.version, 'tier', b.tier,
              'billing_interval', b.billing_interval) end,
    'list_minor', v_list, 'discount_minor', case when v_list is null then null else v_list - v_after end, 'amount_minor', v_after,
    'interval', b.billing_interval, 'applied', v_applied,
    'setup_fee', case when b.id is null then null else jsonb_build_object('amount_minor', b.setup_fee_cents, 'currency', b.currency) end,
    'steps', v_steps,
    'pending_setup_discount', case when pa.id is null then null else jsonb_build_object('approval_id', pa.id, 'percent_bp', pa.percent_bp,
              'requested_at', pa.requested_at) end,
    -- nothing sends a discount to Stripe yet (docs/admin/OFFERS_BACKEND_MAP.md section 5): what a business would pay
    'charged_by_stripe', false);
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 4. P3 setup discount: locked after the first paid plan invoice, one discount at a time, approval above the threshold
-- ---------------------------------------------------------------------------------------------------------------
do $$ begin
  perform pg_temp.zella_plan_discount_rule_swap('public.zella_admin_plan_discount_set(uuid,integer,text)', '675d44f78c6504a6e002f93ff7b0fe23',
    E'declare v_uid uuid; prev public.business_plan_discounts; dup public.business_plan_discounts; v_new public.business_plan_discounts;\n',
    E'declare v_uid uuid; prev public.business_plan_discounts; dup public.business_plan_discounts; v_new public.business_plan_discounts;\n'
    || E'        v_pol public.billing_discount_policy := public.zella_discount_policy(); v_appr public.discount_approvals;   /* zella_plan_discount_rule */\n');
  perform pg_temp.zella_plan_discount_rule_swap('public.zella_admin_plan_discount_set(uuid,integer,text)', '675d44f78c6504a6e002f93ff7b0fe23',
    E'  insert into public.business_plan_discounts (business_id, percent_bp, entered_by, idempotency_key)\n'
    || E'  values (p_business_id, p_percent_bp, v_uid, p_idempotency_key) returning * into v_new;\n',
    E'  -- zella_plan_discount_rule (O1, O2): one discount at a time; locked after the first paid plan invoice; above the\n'
    || E'  -- threshold it waits for a Zella Voice owner (an owner''s own entry is approved at once)\n'
    || E'  perform pg_advisory_xact_lock(hashtextextended(''zella_offer_business:'' || p_business_id::text, 0));\n'
    || E'  if public.zella_plan_invoice_paid(p_business_id) then raise exception ''DISCOUNT_LOCKED''; end if;\n'
    || E'  if p_percent_bp > 0 and not v_pol.offer_with_setup_discount and exists (select 1 from public.offer_redemptions x\n'
    || E'       where x.business_id = p_business_id and public.zella_offer_redemption_running(x)) then raise exception ''OFFER_HELD''; end if;\n'
    || E'  if p_percent_bp > 0 and v_pol.setup_counts_one_per_year and exists (select 1 from public.offer_redemptions x\n'
    || E'       where x.business_id = p_business_id and x.status in (''pending'', ''confirmed'') and x.created_at > now() - interval ''1 year'') then\n'
    || E'    raise exception ''ONE_PER_YEAR'';\n'
    || E'  end if;\n'
    || E'  insert into public.business_plan_discounts (business_id, percent_bp, entered_by, idempotency_key)\n'
    || E'  values (p_business_id, p_percent_bp, v_uid, p_idempotency_key) returning * into v_new;\n'
    || E'  update public.discount_approvals set status = ''withdrawn'', note = ''A newer discount was entered''\n'
    || E'   where business_id = p_business_id and source = ''setup'' and status = ''pending'';\n'
    || E'  if p_percent_bp > v_pol.approval_above_bp then\n'
    || E'    v_appr := public.zella_discount_approval_request(p_business_id, ''setup'', v_new.id, null, p_percent_bp, null, null, v_uid);\n'
    || E'  end if;\n');
  perform pg_temp.zella_plan_discount_rule_swap('public.zella_admin_plan_discount_set(uuid,integer,text)', '675d44f78c6504a6e002f93ff7b0fe23',
    E'          jsonb_build_object(''percent_bp'', v_new.percent_bp, ''applies_to'', v_new.applies_to));\n',
    E'          jsonb_build_object(''percent_bp'', v_new.percent_bp, ''applies_to'', v_new.applies_to, ''approval'', v_appr.status));\n');
  perform pg_temp.zella_plan_discount_rule_swap('public.zella_admin_plan_discount_set(uuid,integer,text)', '675d44f78c6504a6e002f93ff7b0fe23',
    E'  return jsonb_build_object(''result'', ''saved'', ''discount_id'', v_new.id, ''percent_bp'', v_new.percent_bp,\n',
    E'  return jsonb_build_object(''result'', ''saved'', ''discount_id'', v_new.id, ''percent_bp'', v_new.percent_bp,\n'
    || E'                            ''approval'', case when v_appr.id is null then null else jsonb_build_object(''id'', v_appr.id, ''status'', v_appr.status) end,\n');

  -- the same percent as the newest entry answers "unchanged" only while that entry stands (in force, or waiting); after
  -- its request was declined, expired or withdrawn, a new key asks again (a new entry and, above the threshold, a new request)
  perform pg_temp.zella_plan_discount_rule_swap('public.zella_admin_plan_discount_set(uuid,integer,text)', '675d44f78c6504a6e002f93ff7b0fe23',
    E'  if coalesce(prev.percent_bp, 0) = p_percent_bp and (prev.id is not null or p_percent_bp = 0) then\n',
    E'  if coalesce(prev.percent_bp, 0) = p_percent_bp and (prev.id is not null or p_percent_bp = 0)\n'
    || E'     and not exists (select 1 from public.discount_approvals a where a.plan_discount_id = prev.id\n'
    || E'                       and a.status in (''declined'', ''expired'', ''withdrawn'')) then   /* zella_plan_discount_rule */\n');

  -- P3's read shows the setup discount in force (never one waiting for or refused approval)
  perform pg_temp.zella_plan_discount_rule_swap('public.zella_plan_effective_prices(uuid)', '555895d605d0ee92703c67cc632bc324',
    E'  select * into d from public.business_plan_discounts where business_id = p_business_id order by seq desc limit 1;\n',
    E'  d := public.zella_plan_discount_in_force(p_business_id);   /* zella_plan_discount_rule: approved or not needing approval */\n');
  perform pg_temp.zella_plan_discount_rule_swap('public.zella_admin_plan_pricing(uuid)', 'dd85ce133461e92282e8c607f978d22d',
    E'  return public.zella_plan_effective_prices(p_business_id);\n',
    E'  return public.zella_plan_effective_prices(p_business_id)\n'
    || E'      || jsonb_build_object(''effective'', public.zella_plan_effective_price(p_business_id));   /* zella_plan_discount_rule */\n');

  -- offers: a setup discount blocks a claim (O1); a claim above the threshold waits for the owner (O2)
  perform pg_temp.zella_plan_discount_rule_swap('public.zella_offer_redeem_core(uuid,uuid,text,text,text)', 'd1617bad35a3e0f3a12ab22476b3b851',
    E'      v_reason := ''one_per_year'';\n',
    E'      v_reason := ''one_per_year'';\n'
    || E'    -- O1: one discount at a time; the setup discount wins and counts toward one a year /* zella_plan_discount_rule */\n'
    || E'    elsif public.zella_offer_discount_block(p_business, o) is not null then\n'
    || E'      v_reason := public.zella_offer_discount_block(p_business, o);\n');
  perform pg_temp.zella_plan_discount_rule_swap('public.zella_offer_redeem_core(uuid,uuid,text,text,text)', 'd1617bad35a3e0f3a12ab22476b3b851',
    E'  perform public.zella_offer_log(o.id, ''claimed'', null, null, jsonb_build_object(''source'', p_source, ''redemption_id'', r.id), p_business);\n',
    E'  perform public.zella_offer_log(o.id, ''claimed'', null, null, jsonb_build_object(''source'', p_source, ''redemption_id'', r.id), p_business);\n'
    || E'  -- O2: above the threshold the claim waits for a Zella Voice owner /* zella_plan_discount_rule */\n'
    || E'  if public.zella_offer_claim_needs_approval(r) then\n'
    || E'    perform public.zella_discount_approval_request(p_business, ''offer'', null, r.id,\n'
    || E'      case when r.terms ->> ''discount_kind'' = ''percent'' then (r.terms ->> ''percent_off_bp'')::int end,\n'
    || E'      case when r.terms ->> ''discount_kind'' = ''fixed'' then (r.terms ->> ''amount_off_cents'')::bigint end,\n'
    || E'      case when r.terms ->> ''discount_kind'' = ''fixed'' then upper(r.terms ->> ''currency'') end, auth.uid());\n'
    || E'  end if;\n');
  perform pg_temp.zella_plan_discount_rule_swap('public.zella_offer_redeem_core(uuid,uuid,text,text,text)', 'd1617bad35a3e0f3a12ab22476b3b851',
    E'  return jsonb_build_object(''ok'', true, ''status'', r.status, ''redemption_id'', r.id, ''hold_until'', r.hold_until);\n',
    E'  return jsonb_build_object(''ok'', true, ''status'', r.status, ''redemption_id'', r.id, ''hold_until'', r.hold_until,\n'
    || E'    ''approval'', (select a.status from public.discount_approvals a where a.redemption_id = r.id));   /* zella_plan_discount_rule */\n');
  perform pg_temp.zella_plan_discount_rule_swap('public.zella_offer_reason_text(text)', '961a7b6246f6a9c49252615d3afe9070',
    E'    when ''too_many_attempts'' then',
    E'    when ''has_setup_discount'' then ''Your business already has a discount on its plan fee, and only one discount can be used at a time.''\n'
    || E'    when ''not_on_yearly_plans'' then ''This offer is not available on yearly plans, which already include a discount.''\n'
    || E'    when ''too_many_attempts'' then');
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 5. Reads, the owner's decision on a request, and the owner's rules
-- ---------------------------------------------------------------------------------------------------------------
-- one business's effective plan price with its breakdown. billing.view and a two step sign in. Codes: NOT_ALLOWED,
-- MFA_REQUIRED, NOT_FOUND.
create or replace function public.zella_admin_effective_plan_price(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.zella_admin_require('billing.view');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if p_business_id is null or not exists (select 1 from public.businesses where id = p_business_id) then raise exception 'NOT_FOUND'; end if;
  return public.zella_plan_effective_price(p_business_id);
end $$;

-- O2 and R1: an approver (a Zella Voice owner or an admin granted approvals.decide) approves or declines a waiting
-- discount, never their own request (SECOND_PERSON_REQUIRED). Two step sign in; the decision and its audit row (before
-- and after) are one transaction. A declined offer claim is cancelled (it no longer counts toward one a year).
-- Codes: NOT_ALLOWED, APPROVER_ONLY, MFA_REQUIRED, INVALID_INPUT, NOT_FOUND, NOT_PENDING, SECOND_PERSON_REQUIRED,
-- DISCOUNT_LOCKED (approving a setup discount after the first paid plan invoice; a decline still works), APPROVAL_EXPIRED
-- (approving after the request's deadline: it stays pending until the sweep expires it; a decline still works).
create or replace function public.zella_admin_discount_decide(p_id uuid, p_decision text, p_note text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid; a public.discount_approvals; v_to text; r public.offer_redemptions; v_biz uuid;
begin
  v_uid := auth.uid();
  if v_uid is null or public.zella_admin_role() is null then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_can_approve(v_uid) then raise exception 'APPROVER_ONLY'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  v_to := case p_decision when 'approve' then 'approved' when 'decline' then 'declined' end;
  if p_id is null or v_to is null or length(coalesce(p_note, '')) > 500 then raise exception 'INVALID_INPUT'; end if;
  -- the business lock first, then the request row (the order a save takes them, when it withdraws a waiting request),
  -- so the two never deadlock; the row is read again under the lock
  select business_id into v_biz from public.discount_approvals where id = p_id;
  if v_biz is null then raise exception 'NOT_FOUND'; end if;
  perform pg_advisory_xact_lock(hashtextextended('zella_offer_business:' || v_biz::text, 0));
  select * into a from public.discount_approvals where id = p_id and business_id = v_biz for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  if a.status <> 'pending' then raise exception 'NOT_PENDING'; end if;
  -- R1: approval always comes from a different person than the one who asked (or claimed, for an offer)
  if a.requested_by = v_uid or (a.redemption_id is not null and (select claimed_by from public.offer_redemptions where id = a.redemption_id) = v_uid) then
    raise exception 'SECOND_PERSON_REQUIRED';
  end if;
  -- a request past its deadline can't be approved (the sweep expires it); declining it still works. The clock is read
  -- here, after the locks: now() is the transaction's start, so a lock wait could carry an approval past the deadline
  if v_to = 'approved' and a.expires_at is not null and a.expires_at <= clock_timestamp() then raise exception 'APPROVAL_EXPIRED'; end if;
  -- P3: the setup discount is locked after the first paid plan invoice, so one waiting then can only be declined
  if v_to = 'approved' and a.source = 'setup' and public.zella_plan_invoice_paid(a.business_id) then raise exception 'DISCOUNT_LOCKED'; end if;
  update public.discount_approvals set status = v_to, decided_by = v_uid, decided_at = now(), note = nullif(btrim(p_note), '')
   where id = a.id;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (a.business_id, v_uid, 'billing.discount_approval_decided', 'discount_approval', a.id,
          jsonb_build_object('status', a.status, 'source', a.source, 'percent_bp', a.percent_bp, 'amount_off_minor', a.amount_off_minor),
          jsonb_build_object('status', v_to, 'note', nullif(btrim(p_note), '')));
  if v_to = 'declined' and a.redemption_id is not null then
    select * into r from public.offer_redemptions where id = a.redemption_id for update;
    if r.status = 'pending' then
      update public.offer_redemptions set status = 'cancelled', ended_at = now(), note = 'Declined by an approver', updated_at = now() where id = r.id;
      perform public.zella_offer_log(r.offer_id, 'claim_cancelled', 'pending', 'cancelled', jsonb_build_object('redemption_id', r.id, 'why', 'declined'), r.business_id);
    end if;
  end if;
  perform public.zella_resolve_platform_alerts('discount_approval_needed', a.business_id,
    'discount_approval:' || a.id::text, case v_to when 'approved' then 'Approved' else 'Declined' end)
    where to_regprocedure('public.zella_resolve_platform_alerts(text,uuid,text,text)') is not null;
  return jsonb_build_object('id', a.id, 'status', v_to, 'business_id', a.business_id, 'prices', public.zella_plan_effective_price(a.business_id));
end $$;

-- the rules in force, and who last changed them. billing.view and a two step sign in.
create or replace function public.zella_admin_discount_policy() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare pol public.billing_discount_policy;
begin
  perform public.zella_admin_require('billing.view');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  pol := public.zella_discount_policy();
  return jsonb_build_object('offer_with_setup_discount', pol.offer_with_setup_discount, 'setup_counts_one_per_year', pol.setup_counts_one_per_year,
    'approval_above_bp', pol.approval_above_bp, 'approval_expire_days', pol.approval_expire_days,
    'offer_approval_at_offer', pol.offer_approval_at_offer, 'yearly_offer_rule', pol.yearly_offer_rule,
    'forever_offers_allowed', pol.forever_offers_allowed, 'admin_daily_discount_limit', pol.admin_daily_discount_limit,
    'can_change', public.zella_is_zella_owner(), 'can_approve', public.zella_can_approve(), 'updated_at', pol.updated_at,
    'updated_by', case when pol.updated_by is null then null else jsonb_build_object('id', pol.updated_by,
                  'email', (select u.email from auth.users u where u.id = pol.updated_by)) end,
    'pending_approvals', (select count(*) from public.discount_approvals where status = 'pending'));
end $$;

-- a Zella Voice owner changes the rules (owner decisions O1, O2 are the defaults). p: any of offer_with_setup_discount
-- (boolean), setup_counts_one_per_year (boolean), approval_above_bp (whole number 0 to 10000); nothing else.
-- Audited before and after in the same transaction. Codes: NOT_ALLOWED, OWNER_ONLY, MFA_REQUIRED, INVALID_INPUT.
create or replace function public.zella_admin_discount_policy_save(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid; old jsonb; v_new jsonb; k text;
  c_bool constant text[] := array['offer_with_setup_discount', 'setup_counts_one_per_year', 'offer_approval_at_offer', 'forever_offers_allowed'];
  c_int constant jsonb := '{"approval_above_bp": [0, 10000], "approval_expire_days": [1, 90], "admin_daily_discount_limit": [0, 1000]}';
begin
  v_uid := public.zella_admin_require('billing.view');
  if not public.zella_is_zella_owner() then raise exception 'OWNER_ONLY'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if p is null or jsonb_typeof(p) <> 'object' or p = '{}'::jsonb then raise exception 'INVALID_INPUT'; end if;
  for k in select jsonb_object_keys(p) loop
    if k = any (c_bool) then
      if jsonb_typeof(p -> k) <> 'boolean' then raise exception 'INVALID_INPUT'; end if;
    elsif c_int ? k then
      if jsonb_typeof(p -> k) <> 'number' or (p ->> k) !~ '^[0-9]{1,5}$'
         or (p ->> k)::int not between (c_int -> k ->> 0)::int and (c_int -> k ->> 1)::int then raise exception 'INVALID_INPUT'; end if;
    elsif k = 'yearly_offer_rule' then
      if coalesce(p ->> k, '') not in ('refuse', 'first_month_equivalent') then raise exception 'INVALID_INPUT'; end if;
    else
      raise exception 'INVALID_INPUT';
    end if;
  end loop;
  select to_jsonb(x) - 'id' - 'updated_by' - 'updated_at' into old from public.billing_discount_policy x where id for update;
  update public.billing_discount_policy set
    offer_with_setup_discount = coalesce((p ->> 'offer_with_setup_discount')::boolean, offer_with_setup_discount),
    setup_counts_one_per_year = coalesce((p ->> 'setup_counts_one_per_year')::boolean, setup_counts_one_per_year),
    approval_above_bp = coalesce((p ->> 'approval_above_bp')::int, approval_above_bp),
    approval_expire_days = coalesce((p ->> 'approval_expire_days')::int, approval_expire_days),
    offer_approval_at_offer = coalesce((p ->> 'offer_approval_at_offer')::boolean, offer_approval_at_offer),
    yearly_offer_rule = coalesce(p ->> 'yearly_offer_rule', yearly_offer_rule),
    forever_offers_allowed = coalesce((p ->> 'forever_offers_allowed')::boolean, forever_offers_allowed),
    admin_daily_discount_limit = coalesce((p ->> 'admin_daily_discount_limit')::int, admin_daily_discount_limit)
   where id;
  select to_jsonb(x) - 'id' - 'updated_by' - 'updated_at' into v_new from public.billing_discount_policy x where id;
  if v_new = old then return jsonb_build_object('result', 'unchanged') || public.zella_admin_discount_policy(); end if;
  update public.billing_discount_policy set updated_by = v_uid, updated_at = now() where id;
  insert into public.audit_logs (user_id, action, entity_type, old_data, new_data)
  values (v_uid, 'billing.discount_policy_saved', 'platform_setting', old, v_new);
  return jsonb_build_object('result', 'saved') || public.zella_admin_discount_policy();
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 6. Grants (SEC-6, SEC-7): helpers and the combined price are server only; the admin reads and writes check inside
-- ---------------------------------------------------------------------------------------------------------------
revoke all on function public.zella_discount_policy() from public, anon, authenticated;
revoke all on function public.zella_plan_discount_limit_trg() from public, anon, authenticated;
revoke all on function public.zella_offer_terms_guard_trg() from public, anon, authenticated;
revoke all on function public.zella_discount_approvals_sweep() from public, anon, authenticated;
revoke all on function public.zella_discount_daily_digest() from public, anon, authenticated;
revoke all on function public.zella_plan_discount_in_force(uuid) from public, anon, authenticated;
revoke all on function public.zella_plan_discount_pending(uuid) from public, anon, authenticated;
revoke all on function public.zella_offer_redemption_running(public.offer_redemptions) from public, anon, authenticated;
revoke all on function public.zella_plan_invoice_paid(uuid) from public, anon, authenticated;
revoke all on function public.zella_offer_discount_block(uuid, public.offers) from public, anon, authenticated;
revoke all on function public.zella_offer_for_yearly(jsonb) from public, anon, authenticated;
revoke all on function public.zella_offer_claim_needs_approval(public.offer_redemptions) from public, anon, authenticated;
revoke all on function public.zella_plan_effective_price(uuid) from public, anon, authenticated;
revoke all on function public.zella_discount_approval_request(uuid, text, uuid, uuid, integer, bigint, text, uuid) from public, anon, authenticated;
revoke all on function public.zella_admin_effective_plan_price(uuid) from public, anon;
revoke all on function public.zella_admin_discount_decide(uuid, text, text) from public, anon;
revoke all on function public.zella_can_approve(uuid) from public, anon, authenticated;
revoke all on function public.zella_admin_approver_grant(uuid, boolean, text) from public, anon;
revoke all on function public.zella_admin_approver_status() from public, anon, authenticated;
grant execute on function public.zella_admin_approver_status() to service_role;
grant execute on function public.zella_admin_approver_grant(uuid, boolean, text) to authenticated, service_role;
revoke all on function public.zella_admin_discount_policy() from public, anon;
revoke all on function public.zella_admin_discount_policy_save(jsonb) from public, anon;
grant execute on function public.zella_plan_effective_price(uuid) to service_role;
grant execute on function public.zella_admin_effective_plan_price(uuid) to authenticated, service_role;
grant execute on function public.zella_admin_discount_decide(uuid, text, text) to authenticated, service_role;
grant execute on function public.zella_admin_discount_policy() to authenticated, service_role;
grant execute on function public.zella_admin_discount_policy_save(jsonb) to authenticated, service_role;

-- every changed and every new function is now exactly this file's version
do $$
declare s text;
  changed constant jsonb := '{
    "public.zella_admin_plan_discount_set(uuid,integer,text)": "607ffb394eb043ec388a537565c4d6f6",
    "public.zella_plan_effective_prices(uuid)": "f10aa376982e05f490a9108963a31d5d",
    "public.zella_admin_plan_pricing(uuid)": "2caf72f4690a13261bc3ec125835644a",
    "public.zella_offer_redeem_core(uuid,uuid,text,text,text)": "e1a624906222638dd66caa3b6a6dda04",
    "public.zella_offer_reason_text(text)": "cd23fbfa7eb0cadd5109ea58a3abc99a"
  }';
  owned constant jsonb := '{
    "public.zella_discount_policy()": "ef6a7616eb3d4aa6cba4a7a2b3c3d6af",
    "public.zella_plan_discount_in_force(uuid)": "9921bcd5a8699b5f759ca7fda56f832e",
    "public.zella_plan_discount_pending(uuid)": "8eac9fe904576bb1554661abe2316562",
    "public.zella_offer_redemption_running(public.offer_redemptions)": "0c12b975c7b3fc8da4282e104aa970a5",
    "public.zella_plan_invoice_paid(uuid)": "825f40beb476f23a5c519369f9030bb3",
    "public.zella_offer_discount_block(uuid,public.offers)": "f17d2cc09d435b7ca65687ae36f072da",
    "public.zella_offer_for_yearly(jsonb)": "377e8a83b25c46abca3e6abf595a4dda",
    "public.zella_discount_approvals_sweep()": "349f9daece07119aae3001d6a2081dad",
    "public.zella_discount_daily_digest()": "e20de108bded110aa93c6efbc0398e11",
    "public.zella_plan_discount_limit_trg()": "8e4cc091469896d4ac3a33b85019d1fe",
    "public.zella_offer_terms_guard_trg()": "d8873c66489241390f5bd05c4609a649",
    "public.zella_offer_claim_needs_approval(public.offer_redemptions)": "09a16613c6c98fc2a4356da53d5f953d",
    "public.zella_plan_effective_price(uuid)": "9baff25bf412f8cb111f4bd6c636169c",
    "public.zella_admin_effective_plan_price(uuid)": "0ad3870b7a5688e3c91b5a178007764c",
    "public.zella_admin_discount_decide(uuid,text,text)": "8ea9d01a69f574f896c2442e2a78e820",
    "public.zella_admin_discount_policy()": "0aaf811a945f0f4f22826e8b5c0c4d3f",
    "public.zella_admin_discount_policy_save(jsonb)": "1d0158d5e78d19293b4b42633c3d6d0a",
    "public.zella_discount_approval_request(uuid,text,uuid,uuid,integer,bigint,text,uuid)": "33ce4cf01c5ea5cc29a4609d220eb6ab",
    "public.zella_can_approve(uuid)": "3100aaba49e53f520bec13460dae0038",
    "public.zella_admin_approver_grant(uuid,boolean,text)": "b388af9addbfcfeac09137db07120c0a",
    "public.zella_admin_approver_status()": "63a3cce3db9894dd47457fe22d404161"
  }';
begin
  for s in select jsonb_object_keys(changed) loop
    if md5(pg_get_functiondef(s::regprocedure)) <> changed ->> s then raise exception 'VERSION_MISMATCH: % after the change is not this file''s version', s; end if;
  end loop;
  for s in select jsonb_object_keys(owned) loop
    if md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then raise exception 'VERSION_MISMATCH: % is not this file''s version', s; end if;
  end loop;
end $$;

commit;
