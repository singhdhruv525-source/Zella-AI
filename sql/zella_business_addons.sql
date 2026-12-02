-- Zella Voice: a business's add-ons (owner decision O7, 2 Dec 2026). Creating a business gets an Add ons step after the
-- plan step, and add-ons can be changed later from the business page. Prices always come from the catalog
-- (sql/zella_pricing_v11.sql), never typed (O4, BIZ-7, BIL-1).
-- Purpose:
--   1. business_addons: one row per add-on a business has (business_id, TEN-1): catalog version and add-on code (a
--      composite key into the catalog, so a row can't name an add-on that doesn't exist), quantity, status (chosen in
--      setup, active, stopped), starts at, a scheduled stop or decrease at the period end, who and when. Row security:
--      the business's own owners and admins may read their rows (no prices are stored here); writes go through the
--      functions below only. business_addon_requests keeps each save's idempotency key and answer (server only).
--   2. Rules, in the database (ARC-2): only add-ons the plan allows (not available, included and Custom contract prices
--      are refused), the most a plan allows of each (pricing_addon_plans.max_quantity), Core's automation cap (2 packs
--      or 4 single automations; a pack uses half of it) and its minute-pack caps (2 packs and 500 minutes; Nova 1,500,
--      Apex 3,000), extra locations refused while multi-location isn't sold (E8), AI call-back never sold as an add-on,
--      usage packs one-off (90 days, P9; chosen in setup only, bought later through the pack flow).
--   3. A quote read (billing.view + MFA) for a business's saved add-ons or for a draft selection: the plan fee, the
--      discount on the plan fee only (O1 to O3; above 10% shown as waiting for approval, O2), each add-on with its
--      monthly price, one-off packs separately, the setup fee, totals for a month and for the first month. Integer
--      cents; the only rounding is the plan fee's discount (zella_plan_fee_after_discount, half up). Always marked
--      not charged: nothing here charges anyone.
--   4. Saves (billing.manage + MFA + idempotency key; audit row with before and after in the same transaction, DB-13):
--      zella_admin_setup_save_addons (the setup wizard's step; records setup_data.saved_steps.addons) and
--      zella_admin_business_addons_set (the business page: a start or an increase is immediate; a stop or a decrease
--      runs to the end of the month, the price list's rule).
--   5. Triggers: a new plan version stops paying for add-ons the new plan includes (in setup at once; on a live business
--      at the period end), and going live turns chosen monthly add-ons active.
-- Dependencies: sql/zella_pricing_v11.sql (built, not applied: apply it first), zella_billing_allowances.sql,
-- zella_admin_mfa.sql, zella_admin_ops.sql (all live).
-- Who can do what after it: admins with billing.view + MFA read quotes; billing.manage + MFA save add-ons; a business's
-- owners and admins read their own add-on rows; nobody else reads or writes anything new.
-- Version guard (DB-3): zella_plan_fee_after_discount and zella_billing_plan_current must be the versions this file was
-- written against (md5 below); every new function must be absent or exactly this file's. Otherwise VERSION_MISMATCH and
-- nothing changes. Safe to run twice (DB-2).
-- Verify: tests/business_addons/run.sh. Rollback: sql/rollback/zella_business_addons_rollback.sql (refuses while any
-- business has an add-on row or a saved request, so no customer data is deleted, DB-4).
-- Needs the owner's approval before it is applied to production (NN-4). Nothing here calls Stripe or charges anyone.
begin;

do $$
declare s text;
  needed constant jsonb := '{
    "public.zella_plan_fee_after_discount(bigint,integer)": "843ffa2041263b41560db8d2c457b8f1",
    "public.zella_billing_plan_current(uuid)": "5c7df01ae4b8677d8a9ba9c26ed6e1ff"
  }';
  owned constant jsonb := '{
    "public.zella_addons_normalize(jsonb,integer)": "645942a2ba4b2c05d271e90ae7ddd617",
    "public.zella_addons_plan(uuid)": "a3c34d8ffbfba172c063a45a8f7079b6",
    "public.zella_addons_check(text,text,jsonb,text[],boolean)": "8cadb08121f15501c5dde0895dcb3544",
    "public.zella_business_addons_lines(uuid)": "98cf08e61f9f6bbfd5bbba92ccb4149a",
    "public.zella_business_addons_settle(uuid)": "306e851e4871761e4e6881befe0c093b",
    "public.zella_business_addons_period_end(uuid)": "907c5d3f00b10241459642a73f4c8f9e",
    "public.zella_addons_quote_build(uuid,jsonb,text)": "89039f061a93552c14d40b44c75bd3bd",
    "public.zella_admin_addons_quote(uuid,jsonb)": "561c4bf3efa952af6f35b8df2f36ddec",
    "public.zella_admin_setup_save_addons(uuid,jsonb,text)": "d3ef22c611edcd27806de73fb0bceafa",
    "public.zella_admin_business_addons_set(uuid,jsonb,text,text)": "aa14251a2d4cadba7ecee59734ded91f",
    "public.zella_business_addons_plan_trg()": "0bfc48bb1370a59f0acfd8d436a971e7",
    "public.zella_business_addons_live_trg()": "4c07d0a88a1367dedfce2f4d4321ed68"
  }';
begin
  if to_regclass('public.pricing_catalog_versions') is null or to_regclass('public.pricing_addons') is null
     or to_regclass('public.pricing_addon_plans') is null or to_regclass('public.pricing_plan_limits') is null
     or to_regclass('public.pricing_automation_packs') is null or to_regclass('public.business_plan_discounts') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_pricing_v11.sql first';
  end if;
  if to_regclass('public.business_plans') is null or to_regclass('public.billing_periods') is null or to_regclass('public.audit_logs') is null
     or to_regprocedure('public.zella_admin_require(text)') is null or to_regprocedure('public.zella_mfa_satisfied()') is null
     or to_regprocedure('public.zella_has_role(uuid,text[])') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  if not exists (select 1 from public.pricing_catalog_versions where is_current) then
    raise exception 'VERSION_MISMATCH: no current price list';
  end if;
  for s in select jsonb_object_keys(needed) loop
    if to_regprocedure(s) is null or md5(pg_get_functiondef(to_regprocedure(s))) <> needed ->> s then
      raise exception 'VERSION_MISMATCH: % is not the version this file was written against', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> owned ->> s then
      raise exception 'VERSION_MISMATCH: a different % already exists', s;
    end if;
  end loop;
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 1. Tables (tenant owned, TEN-10)
-- ---------------------------------------------------------------------------------------------------------------
create table if not exists public.business_addons (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses (id) on delete cascade,
  catalog_version text not null,                       -- the price list the add-on was chosen on; its price stays (O5)
  addon_code text not null,
  quantity integer not null check (quantity between 1 and 1000),
  status text not null check (status in ('chosen', 'active', 'stopped')),
  starts_at timestamptz,                               -- when it started being paid for (null while chosen in setup)
  stop_at timestamptz,                                 -- a scheduled stop or decrease (the period end)
  quantity_after_stop integer check (quantity_after_stop between 0 and 999),   -- 0: stops at stop_at
  stop_reason text check (stop_reason in ('removed', 'included_in_plan')),
  stopped_at timestamptz,
  created_by uuid,
  created_at timestamptz not null default now(),
  updated_by uuid,
  updated_at timestamptz not null default now(),
  foreign key (catalog_version, addon_code) references public.pricing_addons (catalog_version, addon_code),
  unique (business_id, id),                            -- for composite keys from later tenant rows (TEN-5)
  check (status <> 'active' or starts_at is not null),
  check ((stop_at is null) = (quantity_after_stop is null)),
  check (quantity_after_stop is null or quantity_after_stop < quantity),
  check ((status = 'stopped') = (stopped_at is not null)),
  check (status <> 'stopped' or stop_at is null)
);
-- one current row per add-on per business; stopped rows are history
create unique index if not exists business_addons_current_idx on public.business_addons (business_id, addon_code) where status <> 'stopped';
create index if not exists business_addons_catalog_idx on public.business_addons (catalog_version, addon_code);

create table if not exists public.business_addon_requests (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses (id) on delete cascade,
  idempotency_key text not null check (length(idempotency_key) between 8 and 100),
  action text not null check (action in ('setup_save', 'set')),
  request_hash text not null,
  result jsonb not null,
  created_by uuid not null,
  created_at timestamptz not null default now(),
  unique (business_id, idempotency_key)
);

alter table public.business_addons enable row level security;
alter table public.business_addon_requests enable row level security;
revoke all on public.business_addons from public, anon, authenticated;
revoke all on public.business_addon_requests from public, anon, authenticated;
grant all on public.business_addons to service_role;
grant all on public.business_addon_requests to service_role;
grant select on public.business_addons to authenticated;
drop policy if exists business_addons_owner_read on public.business_addons;
create policy business_addons_owner_read on public.business_addons for select to authenticated
  using (public.zella_has_role(business_id, array['owner', 'admin']));

-- ---------------------------------------------------------------------------------------------------------------
-- 2. Helpers (server only)
-- ---------------------------------------------------------------------------------------------------------------
-- [{code, quantity}] from the request into {code: quantity}. Only these two keys (SEC-13), whole quantities from
-- p_min to 1000, no code twice, at most 60 items.
create or replace function public.zella_addons_normalize(p_items jsonb, p_min integer) returns jsonb
language plpgsql immutable set search_path = public as $$
declare e jsonb; v_out jsonb := '{}'; c text; q numeric;
begin
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) > 60 then raise exception 'INVALID_INPUT'; end if;
  for e in select x from jsonb_array_elements(p_items) x loop
    if jsonb_typeof(e) <> 'object' or exists (select 1 from jsonb_object_keys(e) k where k not in ('code', 'quantity'))
       or coalesce(jsonb_typeof(e -> 'code'), '') <> 'string' or coalesce(jsonb_typeof(e -> 'quantity'), '') <> 'number' then
      raise exception 'INVALID_INPUT';
    end if;
    c := e ->> 'code'; q := (e ->> 'quantity')::numeric;
    if c !~ '^[a-z][a-z0-9_]{1,60}$' or q <> trunc(q) or q < p_min or q > 1000 or v_out ? c then raise exception 'INVALID_INPUT'; end if;
    v_out := v_out || jsonb_build_object(c, q::integer);
  end loop;
  return v_out;
end $$;

-- the business's newest saved plan, which must be on the price list. Codes: PLAN_REQUIRED, PLAN_NOT_IN_CATALOG.
create or replace function public.zella_addons_plan(p_business_id uuid) returns public.business_plans
language plpgsql stable security definer set search_path = public as $$
declare b public.business_plans;
begin
  b := public.zella_billing_plan_current(p_business_id);
  if b.id is null then raise exception 'PLAN_REQUIRED'; end if;
  if b.tier not in ('core', 'nova', 'apex', 'custom') then raise exception 'PLAN_NOT_IN_CATALOG'; end if;
  return b;
end $$;

-- The rules (ARC-2). p_target: every add-on as it will be ({code: quantity}); p_codes: the add-ons being added or
-- raised, the only ones checked one by one (a stop or a decrease is never refused). The plan-wide caps are checked
-- when an add-on they count is being raised. Codes (detail = the add-on): NOT_SOLD_AS_ADDON, UNKNOWN_ADDON,
-- LOCATIONS_NOT_SOLD, INCLUDED_IN_PLAN, NOT_AVAILABLE_ON_PLAN, CONTRACT_PRICED, PACK_ONE_OFF, QUANTITY_LIMIT,
-- AUTOMATION_LIMIT, PACK_LIMIT.
create or replace function public.zella_addons_check(p_catalog text, p_plan_code text, p_target jsonb, p_codes text[], p_setup boolean)
returns void language plpgsql stable security definer set search_path = public as $$
declare c text; q integer; a public.pricing_addons; ap public.pricing_addon_plans; v_auto text[];
  v_pmax bigint; v_smax bigint; v_packs bigint; v_singles bigint; v_count bigint; v_minutes bigint; v_lim bigint;
begin
  select coalesce(array_agg(addon_code), '{}') into v_auto from public.pricing_automation_packs where catalog_version = p_catalog and addon_code is not null;
  for c in select x from unnest(coalesce(p_codes, '{}')) x order by 1 loop
    q := (p_target ->> c)::integer;
    if coalesce(q, 0) = 0 then continue; end if;
    -- AI call-back (and the essentials) are part of a plan, never an add-on (owner decisions P1, L1)
    if exists (select 1 from public.pricing_automation_packs where catalog_version = p_catalog and pack_code = c and addon_code is null) then
      raise exception 'NOT_SOLD_AS_ADDON' using detail = c;
    end if;
    select * into a from public.pricing_addons where catalog_version = p_catalog and addon_code = c;
    if a.addon_code is null then raise exception 'UNKNOWN_ADDON' using detail = c; end if;
    -- E8: multi-location isn't sold at launch
    if c = 'extra_location' then raise exception 'LOCATIONS_NOT_SOLD' using detail = c; end if;
    select * into ap from public.pricing_addon_plans where catalog_version = p_catalog and addon_code = c and plan_code = p_plan_code;
    if ap.availability = 'included' then raise exception 'INCLUDED_IN_PLAN' using detail = c; end if;
    if ap.availability = 'contract' then raise exception 'CONTRACT_PRICED' using detail = c; end if;
    if ap.availability is null or ap.availability not in ('price', 'if_own_industry') then raise exception 'NOT_AVAILABLE_ON_PLAN' using detail = c; end if;
    if a.kind = 'pack' and not p_setup then raise exception 'PACK_ONE_OFF' using detail = c; end if;
    if ap.max_quantity is not null and q > ap.max_quantity then raise exception 'QUANTITY_LIMIT' using detail = c; end if;
  end loop;

  -- Core: up to 2 automation packs or up to 4 single automations (a pack uses half of the allowance)
  if coalesce(p_codes, '{}') && (v_auto || 'single_automation'::text) then
    select value into v_pmax from public.pricing_plan_limits where catalog_version = p_catalog and plan_code = p_plan_code and limit_key = 'automation_packs_max' and not unlimited;
    select value into v_smax from public.pricing_plan_limits where catalog_version = p_catalog and plan_code = p_plan_code and limit_key = 'single_automations_max' and not unlimited;
    select coalesce(sum((p_target ->> x)::bigint), 0) into v_packs from unnest(v_auto) x;
    v_singles := coalesce((p_target ->> 'single_automation')::bigint, 0);
    if (v_pmax is not null and v_smax is not null and v_packs * v_smax + v_singles * v_pmax > v_pmax * v_smax)
       or (v_pmax is not null and v_smax is null and v_packs > v_pmax) or (v_smax is not null and v_pmax is null and v_singles > v_smax) then
      raise exception 'AUTOMATION_LIMIT' using detail = (select x from unnest(p_codes) x where x = any (v_auto || 'single_automation'::text) order by 1 limit 1);
    end if;
  end if;

  -- minute packs a month: Core up to 2; pack minutes 500 / 1,500 / 3,000 (PRC p21, OWNER L3)
  if exists (select 1 from unnest(coalesce(p_codes, '{}')) x join public.pricing_addons pa on pa.catalog_version = p_catalog and pa.addon_code = x
              where pa.kind = 'pack' and pa.pack_resource = 'minutes') then
    select coalesce(sum((p_target ->> pa.addon_code)::bigint), 0), coalesce(sum((p_target ->> pa.addon_code)::bigint * pa.pack_quantity), 0)
      into v_count, v_minutes
      from public.pricing_addons pa where pa.catalog_version = p_catalog and pa.kind = 'pack' and pa.pack_resource = 'minutes' and p_target ? pa.addon_code;
    select value into v_lim from public.pricing_plan_limits where catalog_version = p_catalog and plan_code = p_plan_code and limit_key = 'minute_packs_per_month_max' and not unlimited;
    if v_lim is not null and v_count > v_lim then raise exception 'PACK_LIMIT' using detail = 'minute_packs_per_month_max'; end if;
    v_lim := null;
    select value into v_lim from public.pricing_plan_limits where catalog_version = p_catalog and plan_code = p_plan_code and limit_key = 'pack_minutes_per_month_max' and not unlimited;
    if v_lim is not null and v_minutes > v_lim then raise exception 'PACK_LIMIT' using detail = 'pack_minutes_per_month_max'; end if;
  end if;
end $$;

-- the business's current add-ons, as they are now: a stop or decrease whose time has come counts as done even before
-- zella_business_addons_settle writes it
create or replace function public.zella_business_addons_lines(p_business_id uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select coalesce(jsonb_agg(jsonb_build_object(
      'id', r.id, 'code', r.addon_code, 'catalog_version', r.catalog_version,
      'quantity', case when r.stop_at <= now() then r.quantity_after_stop else r.quantity end,
      'status', r.status, 'starts_at', r.starts_at,
      'stop_at', case when r.stop_at <= now() then null else r.stop_at end,
      'quantity_after_stop', case when r.stop_at <= now() then null else r.quantity_after_stop end,
      'stop_reason', case when r.stop_at <= now() then null else r.stop_reason end) order by r.addon_code), '[]'::jsonb)
    from public.business_addons r
   where r.business_id = p_business_id and r.status <> 'stopped' and not coalesce(r.stop_at <= now() and r.quantity_after_stop = 0, false);
$$;

-- writes the stops and decreases whose time has come (each was audited when it was scheduled)
create or replace function public.zella_business_addons_settle(p_business_id uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  update public.business_addons set status = 'stopped', stopped_at = stop_at, stop_at = null, quantity_after_stop = null, updated_at = now()
   where business_id = p_business_id and status <> 'stopped' and stop_at <= now() and quantity_after_stop = 0;
  update public.business_addons set quantity = quantity_after_stop, stop_at = null, quantity_after_stop = null, stop_reason = null, updated_at = now()
   where business_id = p_business_id and status <> 'stopped' and stop_at <= now() and quantity_after_stop > 0;
end $$;

-- the end of the month a stop runs to: the business's billing period in progress, else the end of its own calendar
-- month in its own time zone (DB-10, T5); a time zone Postgres doesn't know counts as UTC
create or replace function public.zella_business_addons_period_end(p_business_id uuid) returns timestamptz
language plpgsql stable security definer set search_path = public as $$
declare v_end timestamptz; v_tz text;
begin
  select period_end into v_end from public.billing_periods
   where business_id = p_business_id and period_start <= now() and period_end > now() order by period_start desc limit 1;
  if v_end is not null then return v_end; end if;
  select timezone into v_tz from public.businesses where id = p_business_id;
  if v_tz is null or not exists (select 1 from pg_timezone_names where name = v_tz) then v_tz := 'UTC'; end if;
  return (date_trunc('month', now() at time zone v_tz) + interval '1 month') at time zone v_tz;
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 3. The quote. p_lines: [{code, quantity, catalog_version, status, starts_at, stop_at, quantity_after_stop}]. The
--    plan fee and setup fee come from the business's saved plan (O4: on Core, Nova and Apex those are the price list's),
--    each add-on's price from its own catalog version on the business's plan. Integer cents throughout.
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_addons_quote_build(p_business_id uuid, p_lines jsonb, p_source text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare b public.business_plans; d public.business_plan_discounts; v_plan text; v_cat text; v_bp integer; v_fee bigint; v_live boolean;
  v_monthly jsonb; v_packs jsonb; v_included jsonb; v_addons bigint; v_pack_total bigint; v_complete boolean;
  v_plan_month bigint; v_plan_disc_month bigint; v_name text;
begin
  b := public.zella_addons_plan(p_business_id);
  v_plan := 'plan_' || b.tier;
  select version into v_cat from public.pricing_catalog_versions where is_current;
  select name into v_name from public.pricing_plans where catalog_version = v_cat and plan_code = v_plan;
  select onboarding_status = 'active' into v_live from public.businesses where id = p_business_id;
  select * into d from public.business_plan_discounts where business_id = p_business_id order by seq desc limit 1;
  v_bp := coalesce(d.percent_bp, 0);
  v_fee := public.zella_plan_fee_after_discount(b.price_cents, v_bp);

  with l as (
    select x.code, x.quantity, x.catalog_version, x.status, x.starts_at, x.stop_at, x.quantity_after_stop, x.stop_reason,
           a.name, a.kind, a.billing, a.sort_order, a.pack_resource, a.pack_quantity, a.pack_valid_days, a.unit_quantity,
           ap.availability, ap.max_quantity,
           case when ap.availability in ('price', 'if_own_industry') then ap.price_cents when ap.availability = 'included' then 0 end as unit_cents
      from jsonb_to_recordset(coalesce(p_lines, '[]'::jsonb)) x(code text, quantity integer, catalog_version text, status text, starts_at timestamptz,
                                                              stop_at timestamptz, quantity_after_stop integer, stop_reason text)
      join public.pricing_addons a on a.catalog_version = x.catalog_version and a.addon_code = x.code
      left join public.pricing_addon_plans ap on ap.catalog_version = x.catalog_version and ap.addon_code = x.code and ap.plan_code = v_plan
  ), j as (
    select l.*, jsonb_build_object(
        'code', l.code, 'name', l.name, 'kind', l.kind, 'billing', case when l.billing = 'monthly' then 'monthly' else 'one_off' end,
        'catalog_version', l.catalog_version, 'quantity', l.quantity, 'unit_quantity', l.unit_quantity,
        'status', l.status, 'starts_at', l.starts_at, 'stop_at', l.stop_at, 'quantity_after_stop', l.quantity_after_stop, 'stop_reason', l.stop_reason,
        'included_in_plan', l.availability = 'included', 'max_quantity', l.max_quantity,
        'pack', case when l.kind = 'pack' then jsonb_build_object('resource', l.pack_resource, 'quantity', l.pack_quantity, 'valid_days', l.pack_valid_days) end,
        'unit_price', case when l.unit_cents is null then null else jsonb_build_object('amount_minor', l.unit_cents, 'currency', 'USD') end,
        'amount', case when l.unit_cents is null then null else jsonb_build_object('amount_minor', l.unit_cents * l.quantity, 'currency', 'USD') end,
        'warning', case when l.availability = 'included' then 'INCLUDED_IN_PLAN' when l.availability = 'contract' then 'CONTRACT_PRICED'
                        when l.unit_cents is null then 'NOT_AVAILABLE_ON_PLAN'
                        when l.max_quantity is not null and l.quantity > l.max_quantity then 'QUANTITY_LIMIT' end) as line
      from l
  )
  select coalesce(jsonb_agg(line order by sort_order) filter (where billing = 'monthly'), '[]'::jsonb),
         coalesce(jsonb_agg(line order by sort_order) filter (where billing <> 'monthly'), '[]'::jsonb),
         coalesce(sum(unit_cents * quantity) filter (where billing = 'monthly'), 0),
         coalesce(sum(unit_cents * quantity) filter (where billing <> 'monthly'), 0),
         coalesce(bool_and(unit_cents is not null), true)
    into v_monthly, v_packs, v_addons, v_pack_total, v_complete
    from j;

  select coalesce(jsonb_agg(jsonb_build_object('code', a.addon_code, 'name', a.name, 'kind', a.kind) order by a.sort_order), '[]'::jsonb)
    into v_included
    from public.pricing_addon_plans ap join public.pricing_addons a on a.catalog_version = ap.catalog_version and a.addon_code = ap.addon_code
   where ap.catalog_version = v_cat and ap.plan_code = v_plan and ap.availability = 'included';

  -- add-ons are monthly on monthly and yearly plans; a yearly plan's fee is in the first month only
  v_plan_month := case when b.billing_interval = 'monthly' then b.price_cents else 0 end;
  v_plan_disc_month := case when b.billing_interval = 'monthly' then b.price_cents - v_fee else 0 end;
  return jsonb_build_object(
    'business_id', p_business_id, 'source', p_source, 'business_state', case when v_live then 'live' else 'setup' end,
    'catalog_version', v_cat, 'currency', 'USD', 'rounding', 'half_up_cents', 'charging', 'not_charged',
    'plan', jsonb_build_object('id', b.id, 'version', b.version, 'tier', b.tier, 'plan_code', v_plan, 'name', v_name, 'billing_interval', b.billing_interval),
    'plan_fee', jsonb_build_object('list_minor', b.price_cents, 'discount_minor', b.price_cents - v_fee, 'amount_minor', v_fee,
                                   'currency', b.currency, 'interval', b.billing_interval),
    'discount', case when d.id is null or d.percent_bp = 0 then null else jsonb_build_object('percent_bp', d.percent_bp, 'applies_to', d.applies_to,
                  'status', case when d.percent_bp > 1000 then 'waiting_for_approval' else 'applies' end, 'entered_at', d.entered_at) end,
    'setup_fee', jsonb_build_object('amount_minor', b.setup_fee_cents, 'currency', b.currency),
    'monthly_addons', v_monthly,
    'one_off_packs', v_packs,
    'included', v_included,
    'totals', jsonb_build_object(
      'currency', 'USD', 'complete', v_complete,
      'monthly', jsonb_build_object('plan_fee_minor', v_plan_month, 'addons_minor', v_addons,
                                    'before_discount_minor', v_plan_month + v_addons, 'discount_minor', v_plan_disc_month,
                                    'after_discount_minor', v_plan_month + v_addons - v_plan_disc_month),
      'first_month', jsonb_build_object('plan_fee_minor', b.price_cents, 'addons_minor', v_addons, 'packs_minor', v_pack_total,
                                        'setup_fee_minor', b.setup_fee_cents,
                                        'before_discount_minor', b.price_cents + v_addons + v_pack_total + b.setup_fee_cents,
                                        'discount_minor', b.price_cents - v_fee,
                                        'after_discount_minor', v_fee + v_addons + v_pack_total + b.setup_fee_cents)));
end $$;

-- the quote read for an admin (billing.view + MFA): a business's saved add-ons, or, with p_selection, a draft
-- ([{code, quantity}], every add-on as it would be; checked by the same rules, nothing written).
-- Codes: NOT_ALLOWED, MFA_REQUIRED, INVALID_INPUT, NOT_FOUND, PLAN_REQUIRED, PLAN_NOT_IN_CATALOG and the rule codes.
create or replace function public.zella_admin_addons_quote(p_business_id uuid, p_selection jsonb default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare b public.business_plans; v_cat text; v_target jsonb; v_lines jsonb;
begin
  perform public.zella_admin_require('billing.view');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if p_business_id is null or not exists (select 1 from public.businesses where id = p_business_id) then raise exception 'NOT_FOUND'; end if;
  b := public.zella_addons_plan(p_business_id);
  if p_selection is null or jsonb_typeof(p_selection) = 'null' then
    return public.zella_addons_quote_build(p_business_id, public.zella_business_addons_lines(p_business_id), 'saved');
  end if;
  select version into v_cat from public.pricing_catalog_versions where is_current;
  v_target := public.zella_addons_normalize(p_selection, 1);
  perform public.zella_addons_check(v_cat, 'plan_' || b.tier, v_target, array(select jsonb_object_keys(v_target)), true);
  select coalesce(jsonb_agg(jsonb_build_object('code', key, 'quantity', value::integer, 'catalog_version', v_cat, 'status', 'draft')), '[]'::jsonb)
    into v_lines from jsonb_each_text(v_target);
  return public.zella_addons_quote_build(p_business_id, v_lines, 'draft');
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 4. Saves
-- ---------------------------------------------------------------------------------------------------------------
-- The setup wizard's Add ons step: p_addons is every add-on the business wants ([{code, quantity}], quantity 1 to
-- 1000; [] = none). Rows are chosen, not active: nothing is paid until the business goes live. The step is recorded
-- in setup_data.saved_steps.addons (as the edge's other setup saves record theirs), in the same transaction.
-- billing.manage + MFA. Codes: NOT_ALLOWED, MFA_REQUIRED, INVALID_INPUT, NOT_FOUND, IDEMPOTENCY_CONFLICT,
-- BUSINESS_CLOSED, NOT_IN_SETUP (the business is live: use zella_admin_business_addons_set), PLAN_REQUIRED,
-- PLAN_NOT_IN_CATALOG and the rule codes.
create or replace function public.zella_admin_setup_save_addons(p_business_id uuid, p_addons jsonb, p_idempotency_key text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid; v_target jsonb; v_hash text; req public.business_addon_requests; bz public.businesses; b public.business_plans;
  v_cat text; v_before jsonb; v_after jsonb; v_changes jsonb := '[]'; r public.business_addons; k text; q integer; v_now timestamptz := now(); v_result jsonb;
begin
  v_uid := public.zella_admin_require('billing.manage');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if p_business_id is null or p_idempotency_key is null or length(p_idempotency_key) not between 8 and 100 then raise exception 'INVALID_INPUT'; end if;
  v_target := public.zella_addons_normalize(p_addons, 1);
  select * into bz from public.businesses where id = p_business_id;
  if bz.id is null then raise exception 'NOT_FOUND'; end if;
  perform pg_advisory_xact_lock(hashtextextended('zella_business_plan:' || p_business_id::text, 0));
  v_hash := md5('setup_save:' || v_target::text);
  select * into req from public.business_addon_requests where business_id = p_business_id and idempotency_key = p_idempotency_key;
  if req.id is not null then
    if req.request_hash <> v_hash then raise exception 'IDEMPOTENCY_CONFLICT'; end if;
    return req.result || jsonb_build_object('result', 'duplicate',
             'quote', public.zella_addons_quote_build(p_business_id, public.zella_business_addons_lines(p_business_id), 'saved'));
  end if;
  if bz.cancelled_at is not null then raise exception 'BUSINESS_CLOSED'; end if;
  if bz.onboarding_status = 'active' then raise exception 'NOT_IN_SETUP'; end if;
  b := public.zella_addons_plan(p_business_id);
  select version into v_cat from public.pricing_catalog_versions where is_current;
  perform public.zella_addons_check(v_cat, 'plan_' || b.tier, v_target, array(select jsonb_object_keys(v_target)), true);

  perform public.zella_business_addons_settle(p_business_id);
  v_before := public.zella_business_addons_lines(p_business_id);
  for r in select * from public.business_addons where business_id = p_business_id and status <> 'stopped' and not (v_target ? addon_code) order by addon_code loop
    update public.business_addons set status = 'stopped', stopped_at = v_now, stop_reason = 'removed', stop_at = null, quantity_after_stop = null,
           updated_by = v_uid, updated_at = v_now where id = r.id;
    v_changes := v_changes || jsonb_build_object('code', r.addon_code, 'from', r.quantity, 'to', 0, 'effective', 'now');
  end loop;
  for k, q in select key, value::integer from jsonb_each_text(v_target) order by key loop
    select * into r from public.business_addons where business_id = p_business_id and addon_code = k and status <> 'stopped';
    if r.id is null then
      insert into public.business_addons (business_id, catalog_version, addon_code, quantity, status, created_by, updated_by)
      values (p_business_id, v_cat, k, q, 'chosen', v_uid, v_uid);
      v_changes := v_changes || jsonb_build_object('code', k, 'from', 0, 'to', q, 'effective', 'now');
    elsif r.quantity <> q or r.stop_at is not null then
      update public.business_addons set quantity = q, stop_at = null, quantity_after_stop = null, stop_reason = null, updated_by = v_uid, updated_at = v_now
       where id = r.id;
      v_changes := v_changes || jsonb_build_object('code', k, 'from', r.quantity, 'to', q, 'effective', 'now');
    end if;
  end loop;

  -- the step was saved (businesses.setup_data.saved_steps = { <step>: <time> }; every other key is kept)
  update public.businesses
     set setup_data = jsonb_set(coalesce(setup_data, '{}'::jsonb), '{saved_steps}',
                                case when jsonb_typeof(setup_data -> 'saved_steps') = 'object' then setup_data -> 'saved_steps' else '{}'::jsonb end
                                || jsonb_build_object('addons', v_now)),
         updated_at = v_now
   where id = p_business_id;

  v_after := public.zella_business_addons_lines(p_business_id);
  if jsonb_array_length(v_changes) > 0 then
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
    values (p_business_id, v_uid, 'billing.addons_setup_saved', 'business', p_business_id,
            jsonb_build_object('addons', v_before), jsonb_build_object('addons', v_after, 'changes', v_changes, 'plan_version', b.version, 'catalog_version', v_cat));
  end if;
  v_result := jsonb_build_object('result', case when jsonb_array_length(v_changes) > 0 then 'saved' else 'unchanged' end,
                                 'changes', v_changes, 'saved_step', 'addons');
  insert into public.business_addon_requests (business_id, idempotency_key, action, request_hash, result, created_by)
  values (p_business_id, p_idempotency_key, 'setup_save', v_hash, v_result, v_uid);
  return v_result || jsonb_build_object('quote', public.zella_addons_quote_build(p_business_id, v_after, 'saved'));
end $$;

-- The business page: p_changes sets the quantity of each named add-on ([{code, quantity}], 0 = stop; other add-ons
-- are kept). On a live business a start or an increase is immediate; a stop or a decrease runs to the end of the
-- month (zella_business_addons_period_end); setting the quantity it has now cancels a scheduled stop. While the
-- business is still in setup every change is immediate. Usage packs are one-off: the business page grants or buys
-- them through the pack flow (PACK_ONE_OFF). p_reason: the business's request, 5 to 300 characters.
-- billing.manage + MFA. Codes: NOT_ALLOWED, MFA_REQUIRED, INVALID_INPUT, REASON_REQUIRED, NOT_FOUND,
-- IDEMPOTENCY_CONFLICT, BUSINESS_CLOSED, PLAN_REQUIRED, PLAN_NOT_IN_CATALOG and the rule codes.
create or replace function public.zella_admin_business_addons_set(p_business_id uuid, p_changes jsonb, p_reason text, p_idempotency_key text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid; v_req jsonb; v_hash text; req public.business_addon_requests; bz public.businesses; b public.business_plans; v_cat text;
  v_live boolean; v_end timestamptz; v_target jsonb := '{}'; v_raise text[] := '{}'; v_before jsonb; v_after jsonb; v_changes jsonb := '[]';
  r public.business_addons; k text; q integer; v_now timestamptz := now(); v_result jsonb; v_reason text := trim(coalesce(p_reason, ''));
begin
  v_uid := public.zella_admin_require('billing.manage');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if p_business_id is null or p_idempotency_key is null or length(p_idempotency_key) not between 8 and 100 then raise exception 'INVALID_INPUT'; end if;
  if length(v_reason) not between 5 and 300 then raise exception 'REASON_REQUIRED'; end if;
  v_req := public.zella_addons_normalize(p_changes, 0);
  if v_req = '{}'::jsonb then raise exception 'INVALID_INPUT'; end if;
  select * into bz from public.businesses where id = p_business_id;
  if bz.id is null then raise exception 'NOT_FOUND'; end if;
  perform pg_advisory_xact_lock(hashtextextended('zella_business_plan:' || p_business_id::text, 0));
  v_hash := md5('set:' || v_req::text || ':' || v_reason);
  select * into req from public.business_addon_requests where business_id = p_business_id and idempotency_key = p_idempotency_key;
  if req.id is not null then
    if req.request_hash <> v_hash then raise exception 'IDEMPOTENCY_CONFLICT'; end if;
    return req.result || jsonb_build_object('result', 'duplicate',
             'quote', public.zella_addons_quote_build(p_business_id, public.zella_business_addons_lines(p_business_id), 'saved'));
  end if;
  if bz.cancelled_at is not null then raise exception 'BUSINESS_CLOSED'; end if;
  b := public.zella_addons_plan(p_business_id);
  select version into v_cat from public.pricing_catalog_versions where is_current;
  v_live := bz.onboarding_status = 'active';

  perform public.zella_business_addons_settle(p_business_id);
  v_before := public.zella_business_addons_lines(p_business_id);
  -- every add-on as it will be (after any scheduled change), with the requested quantities on top
  select coalesce(jsonb_object_agg(addon_code, coalesce(quantity_after_stop, quantity)), '{}'::jsonb) into v_target
    from public.business_addons where business_id = p_business_id and status <> 'stopped';
  for k, q in select key, value::integer from jsonb_each_text(v_req) loop
    if q > coalesce((select quantity from public.business_addons where business_id = p_business_id and addon_code = k and status <> 'stopped'), 0) then
      v_raise := v_raise || k;
    end if;
  end loop;
  v_target := v_target || v_req;
  perform public.zella_addons_check(v_cat, 'plan_' || b.tier, v_target, v_raise, false);

  for k, q in select key, value::integer from jsonb_each_text(v_req) order by key loop
    select * into r from public.business_addons where business_id = p_business_id and addon_code = k and status <> 'stopped';
    if r.id is null then
      if q = 0 then continue; end if;
      insert into public.business_addons (business_id, catalog_version, addon_code, quantity, status, starts_at, created_by, updated_by)
      values (p_business_id, v_cat, k, q, case when v_live then 'active' else 'chosen' end, case when v_live then v_now end, v_uid, v_uid);
      v_changes := v_changes || jsonb_build_object('code', k, 'from', 0, 'to', q, 'effective', 'now');
    elsif r.status = 'chosen' or not v_live or q > r.quantity then
      -- immediate: a row not yet paid for, a business still in setup, or an increase
      if q = 0 then
        update public.business_addons set status = 'stopped', stopped_at = v_now, stop_reason = 'removed', stop_at = null, quantity_after_stop = null,
               updated_by = v_uid, updated_at = v_now where id = r.id;
      elsif q <> r.quantity or r.stop_at is not null then
        update public.business_addons set quantity = q, stop_at = null, quantity_after_stop = null, stop_reason = null, updated_by = v_uid, updated_at = v_now
         where id = r.id;
      else
        continue;
      end if;
      v_changes := v_changes || jsonb_build_object('code', k, 'from', r.quantity, 'to', q, 'effective', 'now');
    elsif q = r.quantity then
      if r.stop_at is null then continue; end if;   -- unchanged
      update public.business_addons set stop_at = null, quantity_after_stop = null, stop_reason = null, updated_by = v_uid, updated_at = v_now where id = r.id;
      v_changes := v_changes || jsonb_build_object('code', k, 'from', r.quantity, 'to', q, 'effective', 'now', 'cancelled_stop_at', r.stop_at);
    else
      -- a stop or a decrease on a live business runs to the end of the month
      if r.stop_at is not null and r.quantity_after_stop = q then continue; end if;
      v_end := coalesce(v_end, public.zella_business_addons_period_end(p_business_id));
      update public.business_addons set stop_at = v_end, quantity_after_stop = q, stop_reason = case when q = 0 then 'removed' end,
             updated_by = v_uid, updated_at = v_now where id = r.id;
      v_changes := v_changes || jsonb_build_object('code', k, 'from', r.quantity, 'to', q, 'effective', 'period_end', 'at', v_end);
    end if;
  end loop;

  v_after := public.zella_business_addons_lines(p_business_id);
  if jsonb_array_length(v_changes) > 0 then
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
    values (p_business_id, v_uid, 'billing.addons_changed', 'business', p_business_id,
            jsonb_build_object('addons', v_before),
            jsonb_build_object('addons', v_after, 'changes', v_changes, 'reason', v_reason, 'plan_version', b.version, 'catalog_version', v_cat));
  end if;
  v_result := jsonb_build_object('result', case when jsonb_array_length(v_changes) > 0 then 'saved' else 'unchanged' end, 'changes', v_changes);
  insert into public.business_addon_requests (business_id, idempotency_key, action, request_hash, result, created_by)
  values (p_business_id, p_idempotency_key, 'set', v_hash, v_result, v_uid);
  return v_result || jsonb_build_object('quote', public.zella_addons_quote_build(p_business_id, v_after, 'saved'));
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 5. Triggers
-- ---------------------------------------------------------------------------------------------------------------
-- A new plan version: add-ons the new plan includes stop being paid for. In setup they stop at once; on a live business
-- they run to the end of the month, when the new plan's period starts (the plan step's "applies from the next billing
-- date"). Audited with before and after.
create or replace function public.zella_business_addons_plan_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_live boolean; v_end timestamptz; v_before jsonb; v_codes text[]; v_now timestamptz := now();
begin
  if new.tier not in ('core', 'nova', 'apex', 'custom') then return null; end if;
  perform public.zella_business_addons_settle(new.business_id);
  select coalesce(array_agg(a.addon_code order by a.addon_code), '{}') into v_codes
    from public.business_addons a
    join public.pricing_addon_plans ap on ap.catalog_version = a.catalog_version and ap.addon_code = a.addon_code
                                      and ap.plan_code = 'plan_' || new.tier and ap.availability = 'included'
   where a.business_id = new.business_id and a.status <> 'stopped'
     and not (a.stop_at is not null and a.quantity_after_stop = 0);
  if cardinality(v_codes) = 0 then return null; end if;
  v_before := public.zella_business_addons_lines(new.business_id);
  select onboarding_status = 'active' into v_live from public.businesses where id = new.business_id;
  if v_live then v_end := public.zella_business_addons_period_end(new.business_id); end if;
  update public.business_addons
     set status = case when status = 'chosen' or not v_live then 'stopped' else status end,
         stopped_at = case when status = 'chosen' or not v_live then v_now end,
         stop_at = case when status = 'chosen' or not v_live then null else v_end end,
         quantity_after_stop = case when status = 'chosen' or not v_live then null else 0 end,
         stop_reason = 'included_in_plan', updated_by = auth.uid(), updated_at = v_now
   where business_id = new.business_id and status <> 'stopped' and addon_code = any (v_codes);
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (new.business_id, auth.uid(), 'billing.addons_included_in_plan', 'business', new.business_id,
          jsonb_build_object('addons', v_before),
          jsonb_build_object('addons', public.zella_business_addons_lines(new.business_id), 'included', to_jsonb(v_codes),
                             'plan_version', new.version, 'tier', new.tier, 'effective', case when v_live then 'period_end' else 'now' end, 'at', coalesce(v_end, v_now)));
  return null;
end $$;

drop trigger if exists zella_business_addons_on_plan on public.business_plans;
create trigger zella_business_addons_on_plan after insert on public.business_plans
  for each row execute function public.zella_business_addons_plan_trg();

-- Going live: the monthly add-ons chosen in setup start (usage packs stay chosen until they are bought). Audited.
create or replace function public.zella_business_addons_live_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_before jsonb; v_now timestamptz := now();
begin
  if not exists (select 1 from public.business_addons a join public.pricing_addons pa on pa.catalog_version = a.catalog_version and pa.addon_code = a.addon_code
                  where a.business_id = new.id and a.status = 'chosen' and pa.billing = 'monthly') then
    return null;
  end if;
  v_before := public.zella_business_addons_lines(new.id);
  update public.business_addons a set status = 'active', starts_at = v_now, updated_by = auth.uid(), updated_at = v_now
    from public.pricing_addons pa
   where pa.catalog_version = a.catalog_version and pa.addon_code = a.addon_code and pa.billing = 'monthly'
     and a.business_id = new.id and a.status = 'chosen';
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (new.id, auth.uid(), 'billing.addons_activated', 'business', new.id,
          jsonb_build_object('addons', v_before), jsonb_build_object('addons', public.zella_business_addons_lines(new.id)));
  return null;
end $$;

drop trigger if exists zella_business_addons_on_live on public.businesses;
create trigger zella_business_addons_on_live after update of onboarding_status on public.businesses
  for each row when (new.onboarding_status = 'active' and old.onboarding_status is distinct from 'active')
  execute function public.zella_business_addons_live_trg();

-- ---------------------------------------------------------------------------------------------------------------
-- 6. Execute rights (SEC-6, SEC-7): helpers and triggers are server only; the three admin calls check inside
-- ---------------------------------------------------------------------------------------------------------------
revoke all on function public.zella_addons_normalize(jsonb, integer) from public, anon, authenticated;
revoke all on function public.zella_addons_plan(uuid) from public, anon, authenticated;
revoke all on function public.zella_addons_check(text, text, jsonb, text[], boolean) from public, anon, authenticated;
revoke all on function public.zella_business_addons_lines(uuid) from public, anon, authenticated;
revoke all on function public.zella_business_addons_settle(uuid) from public, anon, authenticated;
revoke all on function public.zella_business_addons_period_end(uuid) from public, anon, authenticated;
revoke all on function public.zella_addons_quote_build(uuid, jsonb, text) from public, anon, authenticated;
revoke all on function public.zella_business_addons_plan_trg() from public, anon, authenticated;
revoke all on function public.zella_business_addons_live_trg() from public, anon, authenticated;
revoke all on function public.zella_admin_addons_quote(uuid, jsonb) from public, anon;
revoke all on function public.zella_admin_setup_save_addons(uuid, jsonb, text) from public, anon;
revoke all on function public.zella_admin_business_addons_set(uuid, jsonb, text, text) from public, anon;
grant execute on function public.zella_addons_normalize(jsonb, integer) to service_role;
grant execute on function public.zella_addons_plan(uuid) to service_role;
grant execute on function public.zella_addons_check(text, text, jsonb, text[], boolean) to service_role;
grant execute on function public.zella_business_addons_lines(uuid) to service_role;
grant execute on function public.zella_business_addons_settle(uuid) to service_role;
grant execute on function public.zella_business_addons_period_end(uuid) to service_role;
grant execute on function public.zella_addons_quote_build(uuid, jsonb, text) to service_role;
grant execute on function public.zella_admin_addons_quote(uuid, jsonb) to authenticated, service_role;
grant execute on function public.zella_admin_setup_save_addons(uuid, jsonb, text) to authenticated, service_role;
grant execute on function public.zella_admin_business_addons_set(uuid, jsonb, text, text) to authenticated, service_role;

commit;
