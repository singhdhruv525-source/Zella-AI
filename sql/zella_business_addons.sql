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
--      discount on the plan fee only (O1 to O3; waiting or in force by the approval rule, O2), each add-on with its
--      monthly price, one-off packs separately, the setup fee, totals for a month and for the first month. Integer
--      cents; the only rounding is the plan fee's discount (zella_plan_fee_after_discount, half up). Always marked
--      not charged: nothing here charges anyone.
--   4. Saves (billing.manage + MFA + idempotency key; audit row with before and after in the same transaction, DB-13):
--      zella_admin_setup_save_addons (the setup wizard's step; records setup_data.saved_steps.addons) and
--      zella_admin_business_addons_set (the business page: a start or an increase is immediate; a stop or a decrease
--      runs to the end of the month, the price list's rule).
--   5. Triggers: a new plan version stops paying for add-ons the new plan includes (in setup at once; on a live business
--      at the period end), and going live turns chosen monthly add-ons active.
--   6. Owner decisions AD1 to AD4 (2 Dec 2026):
--      AD1 Core's automation allowance is shared, a pack using half (zella_addons_check).
--      AD2 extra users and extra numbers take effect: zella_plan_limits (exact text replacement, original archived) adds
--          a business's current extra users to team_members and extra numbers to phone_numbers, so the seat and number
--          checks (zella_entitlement_allows, invites, zella_plan_limit_state) enforce them. Each extra number added asks
--          for a number order through zella_number_order_request (purchase request only; a different Zella Voice owner
--          approves it before anything is bought, zella_number_order_decide). A stop or decrease lowers the limit at the
--          period end, never removes a member or a number, and records an over_seat_limit or over_number_limit notice
--          when the business would be over.
--      AD3 usage packs chosen in setup are granted when the business goes live (or when its first billing period
--          opens, if it has none yet): a pack purchase (status granted, never charged here) and a 90 day balance from then
--          (P9), audited as billing.pack_granted.
--      AD4 a new plan version that doesn't offer an add-on (or allows fewer) stops it (or lowers it to the plan's most)
--          at the end of the billing period (at once in setup), with a downgrade_stop notice record. Notices are records
--          only: nothing is sent to anyone (NN-3).
-- Dependencies: sql/zella_pricing_v11.sql (built, not applied: apply it first), zella_billing_allowances.sql,
-- zella_number_orders.sql, zella_admin_mfa.sql, zella_admin_ops.sql (all live). Apply sql/zella_pack_90_days.sql first too, so
-- a granted pack carries from month to month for its 90 days (without it a pack's balance ends with its billing period).
-- Who can do what after it: admins with billing.view + MFA read quotes; billing.manage + MFA save add-ons; a business's
-- owners and admins read their own add-on rows; nobody else reads or writes anything new.
-- Version guard (DB-3): zella_plan_fee_after_discount, zella_billing_plan_current, zella_usage_counts and
-- zella_number_order_request must be versions this file was written against (md5 below), and zella_plan_limits
-- production's version or already this file's; every new function must be absent or exactly this file's. Otherwise VERSION_MISMATCH and
-- nothing changes. Safe to run twice (DB-2).
-- Verify: tests/business_addons/run.sh. Rollback: sql/rollback/zella_business_addons_rollback.sql (refuses while any
-- business has an add-on row or a saved request, so no customer data is deleted, DB-4).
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
declare s text;
  needed constant jsonb := '{
    "public.zella_plan_fee_after_discount(bigint,integer)": "843ffa2041263b41560db8d2c457b8f1",
    "public.zella_billing_plan_current(uuid)": "5c7df01ae4b8677d8a9ba9c26ed6e1ff",
    "public.zella_usage_counts(uuid,timestamp with time zone,timestamp with time zone)": "e686cfe0717090f2241755db6c194d99"
  }';
  -- production's version, or the one sql/zella_number_order_requests_off.sql (A4) makes: both take the same arguments
  order_request constant text[] := array['6b077df156b56b6b2f12e89b926ff295', '7eeb98fcab1d72c99222738cb3273031'];
  plan_limits constant text[] := array['8c445bf24273abe4971faba3bab53432', 'e4eeff5513172db1ace23dfec64ecfc8'];
  owned constant jsonb := '{
    "public.zella_addons_normalize(jsonb,integer)": "8c6a27a90c54217d546114977fc5791f",
    "public.zella_addons_plan(uuid)": "a3c34d8ffbfba172c063a45a8f7079b6",
    "public.zella_addons_check(text,text,jsonb,text[],boolean)": "fd487b2750674d7d5a42cf4ec60e1b00",
    "public.zella_business_addons_lines(uuid)": "98cf08e61f9f6bbfd5bbba92ccb4149a",
    "public.zella_business_addons_settle(uuid)": "306e851e4871761e4e6881befe0c093b",
    "public.zella_business_addons_period_end(uuid)": "907c5d3f00b10241459642a73f4c8f9e",
    "public.zella_addons_quote_build(uuid,jsonb,text)": "0625c1240a90f1af4a727c7c577c564e",
    "public.zella_admin_addons_quote(uuid,jsonb)": "561c4bf3efa952af6f35b8df2f36ddec",
    "public.zella_admin_setup_save_addons(uuid,jsonb,text)": "7f16f8e4b06e980372abc48aa863ff61",
    "public.zella_admin_business_addons_set(uuid,jsonb,text,text)": "0cdd4ee32d8493802cf3e155e8686fff",
    "public.zella_business_addons_plan_trg()": "51a593c361f170a895aede4a1e3a7209",
    "public.zella_addons_numbers(jsonb)": "0b453007adddd3616315077b5da62563",
    "public.zella_business_addons_extra(uuid,text)": "9d0d2787a03944e9f27e066c6276fecd",
    "public.zella_addons_request_numbers(uuid,uuid,jsonb,text)": "f0b8d2bcf3aaffeca28fd1a0de901e7a",
    "public.zella_addons_flag_limit(uuid,text,integer,integer,timestamp with time zone)": "1cb62c56bcdb5d71a221ead0e0e01562",
    "public.zella_addons_resolve_limit(uuid,text,timestamp with time zone)": "1393668ceeb862fd99a4e0ab774514a2",
    "public.zella_business_addons_grant_packs(uuid,uuid)": "892e7a7ec19d74d2f3d6d80713a4c53e",
    "public.zella_business_addons_period_trg()": "035a8e3315db29241c651a2d4c84d15b",
    "public.zella_business_addons_live_trg()": "9c873f69bf57f957c5331512c96f5d78",
    "public.zella_addons_number_live(uuid)": "99d8fc1ed3502bd77ed48031797082e1",
    "public.zella_addons_number_orders_sync(uuid,uuid,integer)": "a0306c2814db50197175aea8fb0cbcdf",
    "public.zella_addons_number_changes(jsonb,jsonb,jsonb,integer)": "dabcee58f43e2793bf77caff0a61c435"
  }';
begin
  if to_regclass('public.pricing_catalog_versions') is null or to_regclass('public.pricing_addons') is null
     or to_regclass('public.pricing_addon_plans') is null or to_regclass('public.pricing_plan_limits') is null
     or to_regclass('public.pricing_automation_packs') is null or to_regclass('public.business_plan_discounts') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_pricing_v11.sql first';
  end if;
  if to_regclass('public.business_plans') is null or to_regclass('public.billing_periods') is null or to_regclass('public.audit_logs') is null
     or to_regprocedure('public.zella_admin_require(text)') is null or to_regprocedure('public.zella_mfa_satisfied()') is null
     or to_regprocedure('public.zella_has_role(uuid,text[])') is null or to_regclass('public.number_orders') is null
     or to_regclass('public.pack_purchases') is null or to_regclass('public.allowance_buckets') is null or to_regclass('public.billing_pack_catalog') is null
     or to_regclass('public.zella_function_archive') is null or to_regprocedure('public.zella_number_order_decide(uuid,uuid,boolean,text)') is null
     or to_regprocedure('public.zella_billing_open_period(uuid,timestamp with time zone)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  if to_regprocedure('public.zella_number_order_request(uuid,text,text,uuid,text,text,uuid)') is null
     or md5(pg_get_functiondef('public.zella_number_order_request(uuid,text,text,uuid,text,text,uuid)'::regprocedure)) <> all (order_request) then
    raise exception 'VERSION_MISMATCH: zella_number_order_request is not a version this file was written against';
  end if;
  if to_regprocedure('public.zella_plan_limits(uuid)') is null
     or (md5(pg_get_functiondef('public.zella_plan_limits(uuid)'::regprocedure)) <> all (plan_limits)
         and not exists (select 1 from public.zella_function_archive a where a.migration = 'zella_business_addons'
                          and a.signature = 'public.zella_plan_limits(uuid)' and a.definition_md5 = plan_limits[1])) then
    raise exception 'VERSION_MISMATCH: zella_plan_limits is not a version this file was written against';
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

-- what a business should know about its add-ons: records only, nothing is sent (NN-3). kind:
--   over_seat_limit, over_number_limit  a stop or decrease will leave it over its seats or numbers (AD2)
--   downgrade_stop                      a new plan doesn't offer the add-on, or allows fewer (AD4)
--   pack_waiting_for_period             a pack chosen in setup waits for the first billing period to be granted (AD3)
create table if not exists public.business_addon_notices (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses (id) on delete cascade,
  kind text not null check (kind in ('over_seat_limit', 'over_number_limit', 'downgrade_stop', 'pack_waiting_for_period')),
  addon_code text not null check (addon_code ~ '^[a-z][a-z0-9_]{1,60}$'),
  effective_at timestamptz,
  detail jsonb not null default '{}' check (jsonb_typeof(detail) = 'object'),
  created_by uuid,
  created_at timestamptz not null default now(),
  resolved_at timestamptz
);
create index if not exists business_addon_notices_business_idx on public.business_addon_notices (business_id, created_at desc);

alter table public.business_addons enable row level security;
alter table public.business_addon_notices enable row level security;
revoke all on public.business_addon_notices from public, anon, authenticated;
grant all on public.business_addon_notices to service_role;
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
-- [{code, quantity}] from the request into {code: quantity}. Only these keys (SEC-13; "numbers" only on
-- extra_phone_number), whole quantities from p_min to 1000, no code twice, at most 60 items.
create or replace function public.zella_addons_normalize(p_items jsonb, p_min integer) returns jsonb
language plpgsql immutable set search_path = public as $$
declare e jsonb; v_out jsonb := '{}'; c text; q numeric;
begin
  if p_items is null or jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) > 60 then raise exception 'INVALID_INPUT'; end if;
  for e in select x from jsonb_array_elements(p_items) x loop
    if jsonb_typeof(e) <> 'object' or exists (select 1 from jsonb_object_keys(e) k where k not in ('code', 'quantity', 'numbers'))
       or coalesce(jsonb_typeof(e -> 'code'), '') <> 'string' or coalesce(jsonb_typeof(e -> 'quantity'), '') <> 'number' then
      raise exception 'INVALID_INPUT';
    end if;
    -- numbers: only for extra phone numbers, a list of at most 10 distinct texts (each checked by the number order)
    if e ? 'numbers' and (e ->> 'code' <> 'extra_phone_number' or jsonb_typeof(e -> 'numbers') <> 'array' or jsonb_array_length(e -> 'numbers') > 10
       or exists (select 1 from jsonb_array_elements(e -> 'numbers') n where jsonb_typeof(n) <> 'string' or length(n #>> '{}') > 20)
       or (select count(distinct n #>> '{}') from jsonb_array_elements(e -> 'numbers') n) <> jsonb_array_length(e -> 'numbers')) then
      raise exception 'INVALID_INPUT';
    end if;
    c := e ->> 'code'; q := (e ->> 'quantity')::numeric;
    if c !~ '^[a-z][a-z0-9_]{1,60}$' or q <> trunc(q) or q < p_min or q > 1000 or v_out ? c then raise exception 'INVALID_INPUT'; end if;
    v_out := v_out || jsonb_build_object(c, q::integer);
  end loop;
  return v_out;
end $$;

-- the numbers named for extra phone numbers: [] when none (zella_addons_normalize has checked the shape)
create or replace function public.zella_addons_numbers(p_items jsonb) returns jsonb
language sql immutable set search_path = public as $$
  select coalesce((select e -> 'numbers' from jsonb_array_elements(p_items) e where e ->> 'code' = 'extra_phone_number' and e ? 'numbers' limit 1), '[]'::jsonb);
$$;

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
-- LOCATIONS_NOT_SOLD, INCLUDED_IN_PLAN, NOT_AVAILABLE_ON_PLAN, CONTRACT_PRICED, PACK_ONE_OFF, PACK_NOT_AVAILABLE_YET,
-- QUANTITY_LIMIT, AUTOMATION_LIMIT, PACK_LIMIT.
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
    -- a pack is granted through the pack catalog at go live (AD3); one it doesn't hold can't be granted yet
    if a.kind = 'pack' and not exists (select 1 from public.billing_pack_catalog where code = c and active) then
      raise exception 'PACK_NOT_AVAILABLE_YET' using detail = c;
    end if;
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

-- how many of an add-on a business has now (chosen or active; a stop or decrease counts once its time has come)
create or replace function public.zella_business_addons_extra(p_business_id uuid, p_code text) returns integer
language sql stable security definer set search_path = public as $$
  select coalesce(sum(case when r.stop_at <= now() then r.quantity_after_stop else r.quantity end), 0)::integer
    from public.business_addons r
   where r.business_id = p_business_id and r.addon_code = p_code and r.status in ('chosen', 'active');
$$;

-- AD2: one number order request per extra number added, through the existing order flow (a purchase request only;
-- a different Zella Voice owner approves it before anything is bought). The request key is made from the save's key
-- and the number, so a retried save never asks twice. Codes: TELEPHONY_MANAGE_REQUIRED (the admin can't ask for
-- numbers) and the order flow's own (INVALID_NUMBER, ALREADY_OURS, ORDER_OPEN, KEY_REUSED).
create or replace function public.zella_addons_request_numbers(p_actor uuid, p_business_id uuid, p_numbers jsonb, p_key text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare n text; v_ids jsonb := '[]'; o jsonb;
begin
  for n in select x #>> '{}' from jsonb_array_elements(coalesce(p_numbers, '[]'::jsonb)) x loop
    begin
      o := public.zella_number_order_request(p_actor, 'purchase', n, p_business_id, null, 'Extra phone number add on',
                                             md5(p_business_id::text || ':' || p_key || ':' || n)::uuid);
    exception when raise_exception then
      if sqlerrm = 'NOT_ALLOWED' then raise exception 'TELEPHONY_MANAGE_REQUIRED'; end if;
      raise;
    end;
    v_ids := v_ids || jsonb_build_object('id', o ->> 'id', 'e164', o ->> 'e164', 'status', o ->> 'status');
  end loop;
  return v_ids;
end $$;

-- The extra-number add-on's number orders (owner decisions, 4 Dec 2026): the orders the add-on asked for, by business and
-- reason. "Live" ones hold a number or may still get one (requested, approved, placing, completed, needs_check); a failed,
-- rejected or cancelled one leaves its slot open, so a save can ask for a replacement.
create or replace function public.zella_addons_number_live(p_business_id uuid) returns integer
language sql stable security definer set search_path = public as $$
  select count(*)::integer from public.number_orders o
   where o.business_id = p_business_id and o.kind = 'purchase' and o.request_reason like 'Extra phone number add on%'
     and o.status in ('requested', 'approved', 'placing', 'completed', 'needs_check');
$$;

-- When the add-on is removed or lowered to p_keep, the orders beyond it that aren't placed yet (requested or approved)
-- are cancelled, newest first, each audited like a cancellation; an approved one can then never be placed
-- (zella_number_order_claim needs approved). Placing, completed and needs_check orders are never touched (the provider
-- may have acted). Nothing here calls a provider (NN-3). Returns the cancelled orders.
create or replace function public.zella_addons_number_orders_sync(p_actor uuid, p_business_id uuid, p_keep integer) returns jsonb
language plpgsql security definer set search_path = public as $$
declare o public.number_orders; v_extra integer; v_out jsonb := '[]';
begin
  v_extra := public.zella_addons_number_live(p_business_id) - greatest(coalesce(p_keep, 0), 0);
  if v_extra <= 0 then return v_out; end if;
  for o in select * from public.number_orders x
            where x.business_id = p_business_id and x.kind = 'purchase' and x.request_reason like 'Extra phone number add on%'
              and x.status in ('requested', 'approved') order by x.created_at desc, x.id limit v_extra for update loop
    update public.number_orders set status = 'cancelled', decided_by = p_actor, decided_at = now(),
           decision_reason = 'The extra number add on was removed or lowered', updated_at = now()
     where id = o.id;
    perform public.zella_actor_audit(p_actor, 'telephony.number_order_cancelled', 'number_order', o.id, o.business_id,
      jsonb_build_object('status', o.status), jsonb_build_object('status', 'cancelled', 'reason', 'The extra number add on was removed or lowered'));
    v_out := v_out || jsonb_build_object('id', o.id, 'e164', o.e164, 'status', 'cancelled', 'was', o.status);
  end loop;
  return v_out;
end $$;

-- the save's answer: the extra-number change row carries the orders asked for and cancelled; when the quantity didn't
-- change (a replacement asked for, or orders cancelled), a row with the same from and to says so
create or replace function public.zella_addons_number_changes(p_changes jsonb, p_orders jsonb, p_cancelled jsonb, p_final integer) returns jsonb
language sql immutable set search_path = public as $$
  select case when jsonb_array_length(coalesce(p_orders, '[]')) = 0 and jsonb_array_length(coalesce(p_cancelled, '[]')) = 0 then p_changes
    else (select coalesce(jsonb_agg(case when c ->> 'code' = 'extra_phone_number'
                    then c || jsonb_build_object('number_orders', p_orders, 'number_orders_cancelled', p_cancelled) else c end), '[]'::jsonb)
            from jsonb_array_elements(p_changes) c)
         || case when exists (select 1 from jsonb_array_elements(p_changes) c where c ->> 'code' = 'extra_phone_number') then '[]'::jsonb
                 else jsonb_build_array(jsonb_build_object('code', 'extra_phone_number', 'from', p_final, 'to', p_final, 'effective', 'now',
                        'number_orders', p_orders, 'number_orders_cancelled', p_cancelled)) end end;
$$;

-- AD2: a stop or decrease of extra users or numbers (from p_from to p_to, taking effect at p_at) that will leave the
-- business over its limit is recorded as a notice. Nobody and no number is removed.
create or replace function public.zella_addons_flag_limit(p_business_id uuid, p_code text, p_from integer, p_to integer, p_at timestamptz) returns void
language plpgsql security definer set search_path = public as $$
declare v_key text; v_limit numeric; v_after numeric; v_used numeric;
begin
  if p_code not in ('extra_user', 'extra_phone_number') or p_to >= p_from then return; end if;
  v_key := case p_code when 'extra_user' then 'team_members' else 'phone_numbers' end;
  begin
    v_limit := nullif(public.zella_plan_limits(p_business_id) ->> v_key, '')::numeric;
  exception when invalid_text_representation then return;
  end;
  if v_limit is null then return; end if;
  v_after := v_limit - public.zella_business_addons_extra(p_business_id, p_code) + p_to;
  v_used := coalesce((public.zella_usage_counts(p_business_id, now(), now()) ->> v_key)::numeric, 0);
  if v_used > v_after then
    insert into public.business_addon_notices (business_id, kind, addon_code, effective_at, detail, created_by)
    values (p_business_id, case p_code when 'extra_user' then 'over_seat_limit' else 'over_number_limit' end, p_code, p_at,
            jsonb_build_object('used', v_used, 'limit_after', v_after, 'from', p_from, 'to', p_to), auth.uid());
  end if;
end $$;

-- AD2: a scheduled stop or decrease that is cancelled or revised resolves the over-limit notice it recorded (same
-- business, add-on and effective time); notices of other reductions stay open. Records only (NN-3).
create or replace function public.zella_addons_resolve_limit(p_business_id uuid, p_code text, p_at timestamptz) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_at is null or p_code not in ('extra_user', 'extra_phone_number') then return; end if;
  update public.business_addon_notices set resolved_at = now()
   where business_id = p_business_id and addon_code = p_code and kind in ('over_seat_limit', 'over_number_limit')
     and effective_at = p_at and resolved_at is null;
end $$;

-- AD3: the business's chosen usage packs are granted in this billing period: one pack purchase each (status granted,
-- source admin_grant: chosen by an admin in setup; never charged here), a pack balance lasting 90 days from now (P9)
-- and a billing.pack_granted audit row each, as zella_admin_pack_grant records them. The row is then active and stops
-- by itself after the 90 days. Returns how many packs were granted.
create or replace function public.zella_business_addons_grant_packs(p_business_id uuid, p_period_id uuid) returns integer
language plpgsql security definer set search_path = public as $$
declare r public.business_addons; c public.billing_pack_catalog; v public.pack_purchases; i integer; n integer := 0;
  v_now timestamptz := now(); v_end timestamptz := now() + interval '90 days';
begin
  for r in select a.* from public.business_addons a join public.pricing_addons pa on pa.catalog_version = a.catalog_version and pa.addon_code = a.addon_code
            where a.business_id = p_business_id and a.status = 'chosen' and pa.kind = 'pack' order by a.addon_code for update of a loop
    select * into c from public.billing_pack_catalog where code = r.addon_code and active;
    if c.code is null then continue; end if;   -- refused at choice (PACK_NOT_AVAILABLE_YET); an older row waits
    for i in 1 .. r.quantity loop
      v := null;
      insert into public.pack_purchases (business_id, pack_code, resource, quantity, price_cents, status, source, reason, period_id, idempotency_key, created_by)
      values (p_business_id, c.code, c.resource, c.quantity, c.price_cents, 'granted', 'admin_grant',
              'Chosen in setup as an add on; granted when the business went live', p_period_id, 'addon-' || r.id || '-' || i, r.created_by)
      on conflict (business_id, idempotency_key) do nothing returning * into v;
      if v.id is null then continue; end if;
      insert into public.allowance_buckets (business_id, period_id, resource, kind, pack_purchase_id, granted, expires_at)
      values (p_business_id, p_period_id, c.resource, 'pack', v.id, c.quantity, v_end);
      insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
      values (p_business_id, auth.uid(), 'billing.pack_granted', 'pack_purchase', v.id,
              jsonb_build_object('pack', c.code, 'quantity', c.quantity, 'list_price_cents', c.price_cents, 'charged', false, 'reason', v.reason,
                                 'expires_at', v_end, 'source', 'addons_setup', 'chosen_by', r.created_by, 'business_addon_id', r.id));
      n := n + 1;
    end loop;
    update public.business_addons set status = 'active', starts_at = v_now, stop_at = v_end, quantity_after_stop = 0, stop_reason = null,
           updated_by = auth.uid(), updated_at = v_now where id = r.id;
  end loop;
  update public.business_addon_notices set resolved_at = v_now
   where business_id = p_business_id and kind = 'pack_waiting_for_period' and resolved_at is null
     and not exists (select 1 from public.business_addons a join public.pricing_addons pa on pa.catalog_version = a.catalog_version and pa.addon_code = a.addon_code
                      where a.business_id = p_business_id and a.status = 'chosen' and pa.kind = 'pack');
  return n;
end $$;

-- AD2: the seat and number limits every check reads (zella_entitlement_allows, the invite and number triggers,
-- zella_plan_limit_state) include the business's current extra users and extra numbers. Exact text replacement of
-- production's version; the original is archived and the rollback restores it.
create or replace function pg_temp.zella_addons_swap(p_sig text, p_md5 text, p_old text, p_new text) returns void
language plpgsql as $$
declare d text := pg_get_functiondef(p_sig::regprocedure);
begin
  if position(p_new in d) > 0 then return; end if;
  if md5(d) <> p_md5 then raise exception 'VERSION_MISMATCH: % is not a version this file was written for', p_sig; end if;
  if (length(d) - length(replace(d, p_old, ''))) / length(p_old) <> 1 then raise exception 'VERSION_MISMATCH: % block not found once', p_sig; end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  values ('zella_business_addons', p_sig, d, md5(d)) on conflict (migration, signature) do nothing;
  execute replace(d, p_old, p_new);
end $$;
do $$ begin
  perform pg_temp.zella_addons_swap('public.zella_plan_limits(uuid)', '8c445bf24273abe4971faba3bab53432',
    E'''team_members'', b.team_seats,\n      ''phone_numbers'', b.phone_numbers,',
    E'''team_members'', b.team_seats + public.zella_business_addons_extra(p_business_id, ''extra_user''),\n'
    || E'      ''phone_numbers'', b.phone_numbers + public.zella_business_addons_extra(p_business_id, ''extra_phone_number''),');
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 3. The quote. p_lines: [{code, quantity, catalog_version, status, starts_at, stop_at, quantity_after_stop}]. The
--    plan fee and setup fee come from the business's saved plan (O4: on Core, Nova and Apex those are the price list's),
--    each add-on's price from its own catalog version on the business's plan. Integer cents throughout.
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_addons_quote_build(p_business_id uuid, p_lines jsonb, p_source text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare b public.business_plans; d public.business_plan_discounts; v_plan text; v_cat text; v_bp integer; v_fee bigint; v_live boolean;
  v_waiting boolean := false; v_pending uuid; v_monthly jsonb; v_packs jsonb; v_included jsonb; v_addons bigint; v_pack_total bigint; v_complete boolean;
  v_plan_month bigint; v_plan_disc_month bigint; v_name text; v_ep jsonb; v_step jsonb; v_pend jsonb; v_disc jsonb; v_pend_out jsonb;
begin
  b := public.zella_addons_plan(p_business_id);
  v_plan := 'plan_' || b.tier;
  select version into v_cat from public.pricing_catalog_versions where is_current;
  select name into v_name from public.pricing_plans where catalog_version = v_cat and plan_code = v_plan;
  select onboarding_status = 'active' into v_live from public.businesses where id = p_business_id;
  -- the plan fee as the business would pay it (owner decision, 4 Dec 2026): with sql/zella_plan_discount_rule.sql
  -- applied, the effective price (zella_plan_effective_price: the setup discount in force, else an offer in force), so the
  -- quote always matches the real price; a setup discount still waiting for an approver is shown as waiting and never
  -- taken off. Without that file there are no approvals or offers in the price yet: the newest discount, above 10%
  -- shown as waiting (O2).
  if to_regprocedure('public.zella_plan_effective_price(uuid)') is not null then
    execute 'select public.zella_plan_effective_price($1)' into v_ep using p_business_id;
    if v_ep #>> '{plan,id}' is distinct from b.id::text or jsonb_typeof(v_ep -> 'amount_minor') <> 'number' then v_ep := null; end if;
  end if;
  if v_ep is not null then
    v_fee := (v_ep ->> 'amount_minor')::bigint;
    select x.value into v_step from jsonb_array_elements(v_ep -> 'steps') x(value) where x.value ->> 'applied' = 'true' limit 1;
    v_pend := case when jsonb_typeof(v_ep -> 'pending_setup_discount') = 'object' then v_ep -> 'pending_setup_discount' end;
    v_disc := case when v_step is not null then jsonb_build_object('source', v_step ->> 'source',
                     'percent_bp', coalesce(v_step -> 'percent_bp', v_step -> 'percent_off_bp'), 'amount_off_minor', v_step -> 'amount_off_minor',
                     'offer_name', v_step -> 'offer_name', 'applies_to', 'plan_fee', 'status', 'applies',
                     'entered_at', coalesce(v_step -> 'entered_at', v_step -> 'claimed_at'))
                   when v_pend is not null then jsonb_build_object('source', 'setup', 'percent_bp', v_pend -> 'percent_bp', 'applies_to', 'plan_fee',
                     'status', 'waiting_for_approval', 'entered_at', v_pend -> 'requested_at') end;
    v_pend_out := case when v_step is not null and v_pend is not null then jsonb_build_object('percent_bp', v_pend -> 'percent_bp',
                     'status', 'waiting_for_approval', 'requested_at', v_pend -> 'requested_at') end;
  elsif to_regprocedure('public.zella_plan_discount_in_force(uuid)') is not null and to_regprocedure('public.zella_plan_discount_pending(uuid)') is not null then
    execute 'select (public.zella_plan_discount_pending($1)).plan_discount_id' into v_pending using p_business_id;
    if v_pending is not null then
      select * into d from public.business_plan_discounts where id = v_pending and business_id = p_business_id;
      v_waiting := d.id is not null;
    end if;
    if d.id is null then
      execute 'select (public.zella_plan_discount_in_force($1)).*' into d using p_business_id;
    end if;
  else
    select * into d from public.business_plan_discounts where business_id = p_business_id order by seq desc limit 1;
    v_waiting := coalesce(d.percent_bp, 0) > 1000;
  end if;
  if v_ep is null then
    v_bp := coalesce(d.percent_bp, 0);
    v_fee := public.zella_plan_fee_after_discount(b.price_cents, v_bp);
    v_disc := case when d.id is null or d.percent_bp = 0 then null else jsonb_build_object('source', 'setup', 'percent_bp', d.percent_bp,
                'applies_to', d.applies_to, 'status', case when v_waiting then 'waiting_for_approval' else 'applies' end, 'entered_at', d.entered_at) end;
  end if;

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
         coalesce(sum(unit_cents * quantity) filter (where billing <> 'monthly' and status in ('chosen', 'draft')), 0),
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
    'discount', v_disc,
    'pending_discount', v_pend_out,
    -- the extra-number add-on's orders (newest 20) and the slots no live order holds: a failed one can be replaced by a
    -- save naming a new number (owner decision, 4 Dec 2026); nothing is bought without another owner's approval
    'number_orders', jsonb_build_object(
      'open_slots', greatest(coalesce((select sum(coalesce(a.quantity_after_stop, a.quantity)) from public.business_addons a
                      where a.business_id = p_business_id and a.addon_code = 'extra_phone_number' and a.status <> 'stopped'), 0)::integer
                    - public.zella_addons_number_live(p_business_id), 0),
      'orders', coalesce((select jsonb_agg(jsonb_build_object('id', o.id, 'e164', o.e164, 'status', o.status, 'requested_at', o.created_at)
                    order by o.created_at desc) from (select * from public.number_orders x where x.business_id = p_business_id and x.kind = 'purchase'
                    and x.request_reason like 'Extra phone number add on%' order by x.created_at desc limit 20) o), '[]'::jsonb)),
    'setup_fee', jsonb_build_object('amount_minor', b.setup_fee_cents, 'currency', b.currency),
    'monthly_addons', v_monthly,
    'one_off_packs', v_packs,
    'included', v_included,
    -- records only (NN-3): over a limit after a stop, a downgrade stop, a pack waiting for the first billing period
    'notices', coalesce((select jsonb_agg(jsonb_build_object('kind', n.kind, 'code', n.addon_code, 'effective_at', n.effective_at,
                           'detail', n.detail, 'created_at', n.created_at) order by n.created_at desc)
                          from (select * from public.business_addon_notices where business_id = p_business_id and resolved_at is null
                                   and (effective_at is null or effective_at > now() - interval '31 days') order by created_at desc limit 50) n), '[]'::jsonb),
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
  v_numbers jsonb; v_inc integer; v_orders jsonb := '[]'; v_final integer; v_room integer; v_cancelled jsonb := '[]';
begin
  v_uid := public.zella_admin_require('billing.manage');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if p_business_id is null or p_idempotency_key is null or length(p_idempotency_key) not between 8 and 100 then raise exception 'INVALID_INPUT'; end if;
  v_target := public.zella_addons_normalize(p_addons, 1);
  v_numbers := public.zella_addons_numbers(p_addons);
  if not exists (select 1 from public.businesses where id = p_business_id) then raise exception 'NOT_FOUND'; end if;
  -- the plan lock first, then the business row: go live (zella_request_activation) locks only the row, so a go live and
  -- this save run one after the other and the status read below is the one the rows are written under
  perform pg_advisory_xact_lock(hashtextextended('zella_business_plan:' || p_business_id::text, 0));
  select * into bz from public.businesses where id = p_business_id for update;
  v_hash := md5('setup_save:' || v_target::text || ':' || v_numbers::text);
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
  -- only a new or increased add-on is checked (as the business page's save does): a stop or a decrease is never
  -- refused, even when what stays is still over the plan's allowance (kept from before a downgrade)
  perform public.zella_addons_check(v_cat, 'plan_' || b.tier, v_target,
    array(select t.key from jsonb_each_text(v_target) t
           where t.value::integer > coalesce((select a.quantity from public.business_addons a where a.business_id = p_business_id
                                                and a.addon_code = t.key and a.status <> 'stopped'), 0)), true);

  perform public.zella_business_addons_settle(p_business_id);
  -- AD2: one number named for each extra number added; a save may also name replacements for failed orders, up to the
  -- slots no live order holds (owner decision, 4 Dec 2026)
  v_inc := coalesce((v_target ->> 'extra_phone_number')::integer, 0) - public.zella_business_addons_extra(p_business_id, 'extra_phone_number');
  v_final := coalesce((v_target ->> 'extra_phone_number')::integer, 0);
  v_room := greatest(v_final - least(public.zella_addons_number_live(p_business_id), v_final), 0);
  if jsonb_array_length(v_numbers) < greatest(v_inc, 0) or jsonb_array_length(v_numbers) > v_room then
    raise exception 'NUMBERS_REQUIRED' using detail = 'extra_phone_number';
  end if;
  v_before := public.zella_business_addons_lines(p_business_id);
  for r in select * from public.business_addons where business_id = p_business_id and status <> 'stopped' and not (v_target ? addon_code) order by addon_code loop
    update public.business_addons set status = 'stopped', stopped_at = v_now, stop_reason = 'removed', stop_at = null, quantity_after_stop = null,
           updated_by = v_uid, updated_at = v_now where id = r.id;
    perform public.zella_addons_flag_limit(p_business_id, r.addon_code, r.quantity, 0, v_now);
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
      perform public.zella_addons_flag_limit(p_business_id, k, r.quantity, q, v_now);
      v_changes := v_changes || jsonb_build_object('code', k, 'from', r.quantity, 'to', q, 'effective', 'now');
    end if;
  end loop;
  if jsonb_array_length(v_numbers) > 0 then
    v_orders := public.zella_addons_request_numbers(v_uid, p_business_id, v_numbers, p_idempotency_key);
  end if;
  -- removed or lowered: the orders beyond it that aren't placed yet are cancelled (approved ones too)
  v_cancelled := public.zella_addons_number_orders_sync(v_uid, p_business_id, v_final);
  v_changes := public.zella_addons_number_changes(v_changes, v_orders, v_cancelled, v_final);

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
  v_now_target jsonb := '{}'; v_now_raise text[] := '{}'; v_cur integer; v_fin integer; v_row boolean; v_chosen boolean;
  r public.business_addons; k text; q integer; v_now timestamptz := now(); v_result jsonb; v_reason text := trim(coalesce(p_reason, ''));
  v_numbers jsonb; v_inc integer := 0; v_orders jsonb := '[]'; v_final integer; v_room integer; v_cancelled jsonb := '[]';
begin
  v_uid := public.zella_admin_require('billing.manage');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if p_business_id is null or p_idempotency_key is null or length(p_idempotency_key) not between 8 and 100 then raise exception 'INVALID_INPUT'; end if;
  if length(v_reason) not between 5 and 300 then raise exception 'REASON_REQUIRED'; end if;
  v_req := public.zella_addons_normalize(p_changes, 0);
  if v_req = '{}'::jsonb then raise exception 'INVALID_INPUT'; end if;
  v_numbers := public.zella_addons_numbers(p_changes);
  if not exists (select 1 from public.businesses where id = p_business_id) then raise exception 'NOT_FOUND'; end if;
  -- the plan lock first, then the business row: go live (zella_request_activation) locks only the row, so a go live and
  -- this save run one after the other and the status read below is the one the rows are written under
  perform pg_advisory_xact_lock(hashtextextended('zella_business_plan:' || p_business_id::text, 0));
  select * into bz from public.businesses where id = p_business_id for update;
  v_hash := md5('set:' || v_req::text || ':' || v_reason || ':' || v_numbers::text);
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
  -- the rules hold for both selections a save leaves (AD1): the add-ons at the period end (after any scheduled change,
  -- the requested quantities on top) and the add-ons from now until then (a start or an increase is immediate, a stop
  -- or a decrease still runs). An increase on either one is checked; restoring a scheduled stop or decrease is an
  -- increase at the period end. A pure reduction is always allowed.
  select coalesce(jsonb_object_agg(addon_code, coalesce(quantity_after_stop, quantity)), '{}'::jsonb),
         coalesce(jsonb_object_agg(addon_code, quantity), '{}'::jsonb)
    into v_target, v_now_target
    from public.business_addons where business_id = p_business_id and status <> 'stopped';
  for k, q in select key, value::integer from jsonb_each_text(v_req) loop
    select true, quantity, coalesce(quantity_after_stop, quantity), status = 'chosen' into v_row, v_cur, v_fin, v_chosen
      from public.business_addons where business_id = p_business_id and addon_code = k and status <> 'stopped';
    if q > coalesce(v_fin, 0) then v_raise := v_raise || k; end if;
    if q > coalesce(v_cur, 0) then v_now_raise := v_now_raise || k; end if;
    if v_row is null or v_chosen or not v_live or q > v_cur then v_now_target := v_now_target || jsonb_build_object(k, q); end if;
    v_row := null; v_cur := null; v_fin := null; v_chosen := null;
  end loop;
  v_target := v_target || v_req;
  perform public.zella_addons_check(v_cat, 'plan_' || b.tier, v_target, v_raise, false);
  perform public.zella_addons_check(v_cat, 'plan_' || b.tier, v_now_target, v_now_raise, false);
  -- a pack already granted is done: it ends by itself after its 90 days
  if exists (select 1 from public.business_addons a join public.pricing_addons pa on pa.catalog_version = a.catalog_version and pa.addon_code = a.addon_code
              where a.business_id = p_business_id and a.status = 'active' and pa.kind = 'pack' and v_req ? a.addon_code) then
    raise exception 'PACK_ONE_OFF' using detail = (select a.addon_code from public.business_addons a join public.pricing_addons pa on pa.catalog_version = a.catalog_version
      and pa.addon_code = a.addon_code where a.business_id = p_business_id and a.status = 'active' and pa.kind = 'pack' and v_req ? a.addon_code order by 1 limit 1);
  end if;
  -- AD2: one number named for each extra number added
  if v_req ? 'extra_phone_number' then
    v_inc := (v_req ->> 'extra_phone_number')::integer - public.zella_business_addons_extra(p_business_id, 'extra_phone_number');
  end if;
  -- the quantity at the period end once this save is done; replacements for failed orders fit in the slots no live
  -- order holds (owner decision, 4 Dec 2026)
  v_final := coalesce((v_target ->> 'extra_phone_number')::integer, 0);
  v_room := greatest(v_final - least(public.zella_addons_number_live(p_business_id), v_final), 0);
  if jsonb_array_length(v_numbers) < greatest(v_inc, 0) or jsonb_array_length(v_numbers) > v_room then
    raise exception 'NUMBERS_REQUIRED' using detail = 'extra_phone_number';
  end if;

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
        perform public.zella_addons_flag_limit(p_business_id, k, r.quantity, 0, v_now);
      elsif q <> r.quantity or r.stop_at is not null then
        perform public.zella_addons_resolve_limit(p_business_id, k, r.stop_at);
        update public.business_addons set quantity = q, stop_at = null, quantity_after_stop = null, stop_reason = null, updated_by = v_uid, updated_at = v_now
         where id = r.id;
        perform public.zella_addons_flag_limit(p_business_id, k, r.quantity, q, v_now);
      else
        continue;
      end if;
      v_changes := v_changes || jsonb_build_object('code', k, 'from', r.quantity, 'to', q, 'effective', 'now');
    elsif q = r.quantity then
      if r.stop_at is null then continue; end if;   -- unchanged
      perform public.zella_addons_resolve_limit(p_business_id, k, r.stop_at);
      update public.business_addons set stop_at = null, quantity_after_stop = null, stop_reason = null, updated_by = v_uid, updated_at = v_now where id = r.id;
      v_changes := v_changes || jsonb_build_object('code', k, 'from', r.quantity, 'to', q, 'effective', 'now', 'cancelled_stop_at', r.stop_at);
    else
      -- a stop or a decrease on a live business runs to the end of the month
      if r.stop_at is not null and r.quantity_after_stop = q then continue; end if;
      v_end := coalesce(v_end, public.zella_business_addons_period_end(p_business_id));
      perform public.zella_addons_resolve_limit(p_business_id, k, r.stop_at);   -- a revised reduction replaces its notice
      perform public.zella_addons_flag_limit(p_business_id, k, r.quantity, q, v_end);
      update public.business_addons set stop_at = v_end, quantity_after_stop = q, stop_reason = case when q = 0 then 'removed' end,
             updated_by = v_uid, updated_at = v_now where id = r.id;
      v_changes := v_changes || jsonb_build_object('code', k, 'from', r.quantity, 'to', q, 'effective', 'period_end', 'at', v_end);
    end if;
  end loop;

  if jsonb_array_length(v_numbers) > 0 then
    v_orders := public.zella_addons_request_numbers(v_uid, p_business_id, v_numbers, p_idempotency_key);
  end if;
  -- removed or lowered (now or at the period end): the orders beyond it that aren't placed yet are cancelled at once, so
  -- no number is bought for an add-on that is going away
  v_cancelled := public.zella_addons_number_orders_sync(v_uid, p_business_id, v_final);
  v_changes := public.zella_addons_number_changes(v_changes, v_orders, v_cancelled, v_final);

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
-- A new plan version (audited with before and after):
--   included  add-ons the new plan includes stop being paid for;
--   AD4       add-ons the new plan doesn't offer stop, and ones over the new plan's most are lowered to it, each with a
--             downgrade_stop notice (records only, NN-3).
-- In setup both apply at once; on a live business they run to the end of the billing period, when the new plan's period
-- starts (the plan step's "applies from the next billing date").
create or replace function public.zella_business_addons_plan_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_live boolean; v_end timestamptz; v_before jsonb; v_codes text[]; v_now timestamptz := now(); v_plan text := 'plan_' || new.tier;
  x record; v_cut jsonb := '[]'; v_now_too boolean;
begin
  if new.tier not in ('core', 'nova', 'apex', 'custom') then return null; end if;
  perform public.zella_business_addons_settle(new.business_id);
  select onboarding_status = 'active' into v_live from public.businesses where id = new.business_id;
  if v_live then v_end := public.zella_business_addons_period_end(new.business_id); end if;

  -- included in the new plan
  select coalesce(array_agg(a.addon_code order by a.addon_code), '{}') into v_codes
    from public.business_addons a
    join public.pricing_addon_plans ap on ap.catalog_version = a.catalog_version and ap.addon_code = a.addon_code
                                      and ap.plan_code = v_plan and ap.availability = 'included'
   where a.business_id = new.business_id and a.status <> 'stopped'
     and not (a.stop_at is not null and a.quantity_after_stop = 0);
  if cardinality(v_codes) > 0 then
    v_before := public.zella_business_addons_lines(new.business_id);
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
  end if;

  -- AD4: not offered on the new plan, or more than it allows (a granted pack is left to end by itself)
  v_before := public.zella_business_addons_lines(new.business_id);
  for x in
    select a.*, case when ap.availability in ('price', 'if_own_industry') then least(coalesce(a.quantity_after_stop, a.quantity), coalesce(ap.max_quantity, 1000)) else 0 end as target,
           case when ap.availability in ('price', 'if_own_industry') then 'over_plan_limit' else 'not_on_plan' end as why
      from public.business_addons a
      join public.pricing_addons pa on pa.catalog_version = a.catalog_version and pa.addon_code = a.addon_code
      left join public.pricing_addon_plans ap on ap.catalog_version = a.catalog_version and ap.addon_code = a.addon_code and ap.plan_code = v_plan
     where a.business_id = new.business_id and a.status <> 'stopped' and not (pa.kind = 'pack' and a.status = 'active')
       and coalesce(ap.availability, 'not_available') <> 'included'
       and (coalesce(ap.availability, 'not_available') not in ('price', 'if_own_industry') or coalesce(a.quantity_after_stop, a.quantity) > coalesce(ap.max_quantity, 1000))
       and coalesce(a.quantity_after_stop, a.quantity) > 0
     order by a.addon_code
  loop
    v_now_too := x.status = 'chosen' or not v_live;
    if v_now_too and x.target = 0 then
      update public.business_addons set status = 'stopped', stopped_at = v_now, stop_at = null, quantity_after_stop = null, stop_reason = 'removed',
             updated_by = auth.uid(), updated_at = v_now where id = x.id;
    elsif v_now_too then
      update public.business_addons set quantity = x.target, stop_at = null, quantity_after_stop = null, stop_reason = null,
             updated_by = auth.uid(), updated_at = v_now where id = x.id;
    else
      update public.business_addons set stop_at = v_end, quantity_after_stop = x.target, stop_reason = case when x.target = 0 then 'removed' end,
             updated_by = auth.uid(), updated_at = v_now where id = x.id;
    end if;
    perform public.zella_addons_flag_limit(new.business_id, x.addon_code, x.quantity, x.target, coalesce(v_end, v_now));
    insert into public.business_addon_notices (business_id, kind, addon_code, effective_at, detail, created_by)
    values (new.business_id, 'downgrade_stop', x.addon_code, case when v_now_too then v_now else v_end end,
            jsonb_build_object('from', coalesce(x.quantity_after_stop, x.quantity), 'to', x.target, 'reason', x.why, 'plan_version', new.version, 'tier', new.tier), auth.uid());
    v_cut := v_cut || jsonb_build_object('code', x.addon_code, 'from', coalesce(x.quantity_after_stop, x.quantity), 'to', x.target, 'reason', x.why);
  end loop;
  if jsonb_array_length(v_cut) > 0 then
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
    values (new.business_id, auth.uid(), 'billing.addons_not_on_plan', 'business', new.business_id,
            jsonb_build_object('addons', v_before),
            jsonb_build_object('addons', public.zella_business_addons_lines(new.business_id), 'changes', v_cut,
                               'plan_version', new.version, 'tier', new.tier, 'effective', case when v_live then 'period_end' else 'now' end, 'at', coalesce(v_end, v_now)));
  end if;
  return null;
end $$;

drop trigger if exists zella_business_addons_on_plan on public.business_plans;
create trigger zella_business_addons_on_plan after insert on public.business_plans
  for each row execute function public.zella_business_addons_plan_trg();

-- Going live: the monthly add-ons chosen in setup start, and (AD3) the usage packs chosen in setup are granted in the
-- billing period in progress, for 90 days. With no billing period yet (no subscription), the packs wait, with a
-- pack_waiting_for_period notice, and are granted when the first period opens (zella_business_addons_period_trg).
-- Audited.
create or replace function public.zella_business_addons_live_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_before jsonb; v_now timestamptz := now(); p public.billing_periods;
begin
  if exists (select 1 from public.business_addons a join public.pricing_addons pa on pa.catalog_version = a.catalog_version and pa.addon_code = a.addon_code
              where a.business_id = new.id and a.status = 'chosen' and pa.billing = 'monthly') then
    v_before := public.zella_business_addons_lines(new.id);
    update public.business_addons a set status = 'active', starts_at = v_now, updated_by = auth.uid(), updated_at = v_now
      from public.pricing_addons pa
     where pa.catalog_version = a.catalog_version and pa.addon_code = a.addon_code and pa.billing = 'monthly'
       and a.business_id = new.id and a.status = 'chosen';
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
    values (new.id, auth.uid(), 'billing.addons_activated', 'business', new.id,
            jsonb_build_object('addons', v_before), jsonb_build_object('addons', public.zella_business_addons_lines(new.id)));
  end if;
  if exists (select 1 from public.business_addons a join public.pricing_addons pa on pa.catalog_version = a.catalog_version and pa.addon_code = a.addon_code
              where a.business_id = new.id and a.status = 'chosen' and pa.kind = 'pack') then
    p := public.zella_billing_open_period(new.id, v_now);   -- opening it may already grant them (the period trigger)
    if p.id is not null then
      perform public.zella_business_addons_grant_packs(new.id, p.id);
    elsif not exists (select 1 from public.business_addon_notices where business_id = new.id and kind = 'pack_waiting_for_period' and resolved_at is null) then
      insert into public.business_addon_notices (business_id, kind, addon_code, detail, created_by)
      select new.id, 'pack_waiting_for_period', min(a.addon_code), jsonb_build_object('packs', jsonb_agg(jsonb_build_object('code', a.addon_code, 'quantity', a.quantity))), auth.uid()
        from public.business_addons a join public.pricing_addons pa on pa.catalog_version = a.catalog_version and pa.addon_code = a.addon_code
       where a.business_id = new.id and a.status = 'chosen' and pa.kind = 'pack';
    end if;
  end if;
  return null;
end $$;

drop trigger if exists zella_business_addons_on_live on public.businesses;
create trigger zella_business_addons_on_live after update of onboarding_status on public.businesses
  for each row when (new.onboarding_status = 'active' and old.onboarding_status is distinct from 'active')
  execute function public.zella_business_addons_live_trg();

-- AD3: a live business's first billing period opening grants the packs that waited for it
create or replace function public.zella_business_addons_period_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.period_start <= now() and now() < new.period_end
     and exists (select 1 from public.businesses where id = new.business_id and onboarding_status = 'active')
     and exists (select 1 from public.business_addons a join public.pricing_addons pa on pa.catalog_version = a.catalog_version and pa.addon_code = a.addon_code
                  where a.business_id = new.business_id and a.status = 'chosen' and pa.kind = 'pack') then
    perform public.zella_business_addons_grant_packs(new.business_id, new.id);
  end if;
  return null;
end $$;

drop trigger if exists zella_business_addons_on_period on public.billing_periods;
create trigger zella_business_addons_on_period after insert on public.billing_periods
  for each row execute function public.zella_business_addons_period_trg();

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
revoke all on function public.zella_business_addons_period_trg() from public, anon, authenticated;
revoke all on function public.zella_addons_numbers(jsonb) from public, anon, authenticated;
revoke all on function public.zella_business_addons_extra(uuid, text) from public, anon, authenticated;
revoke all on function public.zella_addons_request_numbers(uuid, uuid, jsonb, text) from public, anon, authenticated;
revoke all on function public.zella_addons_number_live(uuid) from public, anon, authenticated;
revoke all on function public.zella_addons_number_orders_sync(uuid, uuid, integer) from public, anon, authenticated;
revoke all on function public.zella_addons_number_changes(jsonb, jsonb, jsonb, integer) from public, anon, authenticated;
revoke all on function public.zella_addons_flag_limit(uuid, text, integer, integer, timestamptz) from public, anon, authenticated;
revoke all on function public.zella_addons_resolve_limit(uuid, text, timestamptz) from public, anon, authenticated;
revoke all on function public.zella_business_addons_grant_packs(uuid, uuid) from public, anon, authenticated;
grant execute on function public.zella_addons_numbers(jsonb) to service_role;
grant execute on function public.zella_business_addons_extra(uuid, text) to service_role;
grant execute on function public.zella_addons_request_numbers(uuid, uuid, jsonb, text) to service_role;
grant execute on function public.zella_addons_flag_limit(uuid, text, integer, integer, timestamptz) to service_role;
grant execute on function public.zella_addons_resolve_limit(uuid, text, timestamptz) to service_role;
grant execute on function public.zella_business_addons_grant_packs(uuid, uuid) to service_role;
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
