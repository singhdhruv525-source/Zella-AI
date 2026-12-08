-- Zella Voice: the price list v11 and add-ons v3 as platform configuration (ARC-6), the new plan tiers, and the plan-fee
-- discount entered when a business is created (owner decisions "Pricing (2 Dec 2026)" P1 to P6 and L1 to L6).
-- Purpose:
--   1. Tiers (expand step of DB-6): business_plans.tier accepts core, nova, apex and custom besides base and pro.
--      zella_plan_evaluate accepts the six (exact text replacement), and zella_admin_plans_page filters and counts them.
--      Existing base and pro rows (test data only) keep working. The contract step is a later file:
--      docs/admin/PRICING_BUILD.md section 2.
--   2. The catalog, version "v11", written once here and never edited (rows are immutable; a later price change is a
--      new catalog version, applied by the owner and audited): plans (pricing_plans), their limits
--      (pricing_plan_limits), add-ons and usage packs (pricing_addons) with per-plan availability
--      (pricing_addon_plans), overage (pricing_overage, in thousandths of a cent, L5) and the 44 automations
--      (pricing_automation_packs, pricing_automation_pack_plans, pricing_automations, P1). Customer prices and limits
--      only: no internal cost, margin or vendor rate is stored anywhere (owner's privacy rule).
--      The pack prices the existing pack grant uses (billing_pack_catalog) are set to the v11 list (PRC p23), so there
--      is one price per pack (ARC-7); a pack already granted keeps the price it was recorded with.
--   3. The discount (P3): business_plan_discounts (append-only; who entered it and when), zella_admin_plan_discount_set
--      (billing.manage, the permission of the setup's plan step, and a two step sign in; any percent 0 to 100 in basis
--      points; audit row with before and after in the same transaction) and zella_plan_effective_prices: the plan fee
--      after the discount, the setup fee (never discounted) and the currency. One rounding rule: integer cents, half
--      up (DB-11). Usage, packs and add-ons are never discounted. business_plan_discount_receipts keeps the key of a
--      save that changed nothing, so its retry answers the same and never undoes a newer change.
--      Publishing a later catalog version: insert it, then move is_current in the same transaction (the only change
--      the catalog's immutability trigger allows).
--   4. Reads (billing.view and a two step sign in): zella_admin_pricing_catalog() and zella_admin_plan_pricing(business).
-- Sources (cited per value below): PRC = Pricing v11, ADI/ADC = Add-ons v3 (internal / customer copies), page numbers as
-- printed; OWNER = docs/admin/OWNER_DECISIONS.md "Pricing (2 Dec 2026)", which overrides the documents.
-- Dependencies: zella_billing_allowances.sql (live), zella_admin_mfa.sql (live), zella_admin_ops (zella_admin_require,
-- live), zella_function_archive (live), and sql/zella_admin_plans_page.sql (built, not applied: apply it first).
-- Who can do what after it: billing.view + MFA reads the catalog and a business's effective prices; billing.manage +
-- MFA enters a discount; nobody edits the catalog (no grants, immutable rows); business members get nothing new.
-- Version guard (DB-3): zella_plan_evaluate and zella_admin_plans_page must be the versions this file was written
-- against (md5 below) or already this file's; billing_pack_catalog must hold the old prices or the v11 ones; every new
-- function must be absent or exactly this file's. Otherwise VERSION_MISMATCH and nothing changes. Safe to run twice.
-- Verify: tests/pricing_v11/run.sh. Rollback: sql/rollback/zella_pricing_v11_rollback.sql (refuses while a business has
-- a plan on a new tier or a discount, so no customer data is ever deleted, DB-4).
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

-- replace one exact, unique block of a function; skip when the function already holds the new text
create or replace function pg_temp.zella_pricing_v11_swap(p_sig text, p_md5 text, p_old text, p_new text) returns void
language plpgsql as $$
declare d text := pg_get_functiondef(p_sig::regprocedure);
begin
  if position(p_new in d) > 0 then return; end if;
  if md5(d) <> p_md5 and not exists (select 1 from public.zella_function_archive a where a.migration = 'zella_pricing_v11'
                                       and a.signature = p_sig and a.definition_md5 = p_md5) then
    raise exception 'VERSION_MISMATCH: % is not a version this file was written for', p_sig;
  end if;
  if (length(d) - length(replace(d, p_old, ''))) / length(p_old) <> 1 then raise exception 'VERSION_MISMATCH: % block not found once', p_sig; end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  values ('zella_pricing_v11', p_sig, d, md5(d)) on conflict (migration, signature) do nothing;
  execute replace(d, p_old, p_new);
end $$;

do $$
declare s text;
  changed constant jsonb := '{
    "public.zella_plan_evaluate(jsonb)": ["4f92ab836b6f715e25606e4d2b8eb3c7", "0790d268193e351f5b651d22abc42d9d"],
    "public.zella_admin_plans_page(jsonb)": ["2a8cb5af336f389d61503bc0f665905b", "53f927fbde5f08c5acf7015c5bace588"]
  }';
  owned constant jsonb := '{
    "public.zella_plan_fee_after_discount(bigint,integer)": "843ffa2041263b41560db8d2c457b8f1",
    "public.zella_plan_effective_prices(uuid)": "555895d605d0ee92703c67cc632bc324",
    "public.zella_admin_plan_discount_set(uuid,integer,text)": "675d44f78c6504a6e002f93ff7b0fe23",
    "public.zella_admin_plan_pricing(uuid)": "dd85ce133461e92282e8c607f978d22d",
    "public.zella_admin_pricing_catalog()": "afb1efea1c57a4b65b3a0be096c5f236",
    "public.zella_pricing_immutable_trg()": "b3d38bce56cfdb3d4ef25a8cc6f68783"
  }';
  v_old_packs constant text := 'emails_10000:2500,emails_25000:5900,emails_50000:11500,minutes_100:2900,minutes_1000:26900,minutes_250:8900,minutes_500:14900,texts_1000:3400,texts_2500:8000,texts_500:1800,texts_5000:15000';
  v_new_packs constant text := 'emails_10000:1000,emails_25000:2200,emails_50000:4000,minutes_100:3000,minutes_1000:25000,minutes_250:7000,minutes_500:13000,texts_1000:3400,texts_2500:8000,texts_500:1800,texts_5000:15000';
  v_packs text;
begin
  if to_regclass('public.zella_function_archive') is null or to_regclass('public.business_plans') is null
     or to_regclass('public.billing_pack_catalog') is null or to_regclass('public.audit_logs') is null
     or to_regprocedure('public.zella_admin_require(text)') is null or to_regprocedure('public.zella_mfa_satisfied()') is null
     or to_regprocedure('public.zella_admin_can(text)') is null or to_regprocedure('public.zella_billing_plan_current(uuid)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  if to_regprocedure('public.zella_admin_plans_page(jsonb)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_admin_plans_page.sql first';
  end if;
  for s in select jsonb_object_keys(changed) loop
    if md5(pg_get_functiondef(s::regprocedure)) not in (changed -> s ->> 0, changed -> s ->> 1) then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> owned ->> s then
      raise exception 'VERSION_MISMATCH: a different % already exists', s;
    end if;
  end loop;
  select string_agg(code || ':' || price_cents, ',' order by code) into v_packs from public.billing_pack_catalog;
  if v_packs is distinct from v_old_packs and v_packs is distinct from v_new_packs then
    raise exception 'VERSION_MISMATCH: billing_pack_catalog does not hold the prices this file was written against';
  end if;
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 1. Tiers: expand (DB-6). Old base and pro rows stay valid; new saves may use the four new tiers.
-- ---------------------------------------------------------------------------------------------------------------
alter table public.business_plans drop constraint if exists business_plans_tier_check;
alter table public.business_plans add constraint business_plans_tier_check
  check (tier in ('base', 'pro', 'core', 'nova', 'apex', 'custom'));

do $$ begin
  perform pg_temp.zella_pricing_v11_swap('public.zella_plan_evaluate(jsonb)', '4f92ab836b6f715e25606e4d2b8eb3c7',
    E'if coalesce(p_values ->> ''tier'', '''') not in (''base'', ''pro'') then',
    E'if coalesce(p_values ->> ''tier'', '''') not in (''base'', ''pro'', ''core'', ''nova'', ''apex'', ''custom'') then');
  perform pg_temp.zella_pricing_v11_swap('public.zella_admin_plans_page(jsonb)', '2a8cb5af336f389d61503bc0f665905b',
    E'or v_tier not in (''base'',''pro'')',
    E'or v_tier not in (''base'',''pro'',''core'',''nova'',''apex'',''custom'')');
  perform pg_temp.zella_pricing_v11_swap('public.zella_admin_plans_page(jsonb)', '2a8cb5af336f389d61503bc0f665905b',
    E'''by_tier'', jsonb_build_object(''base'', count(*) filter (where tier = ''base''), ''pro'', count(*) filter (where tier = ''pro'')),',
    E'''by_tier'', jsonb_build_object(''base'', count(*) filter (where tier = ''base''), ''pro'', count(*) filter (where tier = ''pro''),\n'
    || E'             ''core'', count(*) filter (where tier = ''core''), ''nova'', count(*) filter (where tier = ''nova''),\n'
    || E'             ''apex'', count(*) filter (where tier = ''apex''), ''custom'', count(*) filter (where tier = ''custom'')),');
  perform pg_temp.zella_pricing_v11_swap('public.zella_admin_plans_page(jsonb)', '2a8cb5af336f389d61503bc0f665905b',
    E'''name'', case (r.cur).tier when ''pro'' then ''Pro'' else ''Base'' end,',
    E'''name'', case (r.cur).tier when ''core'' then ''Core'' when ''nova'' then ''Nova'' when ''apex'' then ''Apex''\n'
    || E'                       when ''custom'' then ''Custom'' when ''pro'' then ''Pro'' else ''Base'' end,');
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 2. The catalog tables (platform owned, TEN-10: no business_id, written only by migrations; row security on, no grants)
-- ---------------------------------------------------------------------------------------------------------------
create table if not exists public.pricing_catalog_versions (
  version text primary key check (version ~ '^v[0-9]{1,4}$'),
  currency text not null default 'USD' check (currency = 'USD'),
  is_current boolean not null default false,
  published_at timestamptz not null default now()
);
create unique index if not exists pricing_catalog_versions_current_idx on public.pricing_catalog_versions (is_current) where is_current;

create table if not exists public.pricing_plans (
  catalog_version text not null references public.pricing_catalog_versions (version),
  plan_code text not null check (plan_code in ('plan_core', 'plan_nova', 'plan_apex', 'plan_custom')),
  tier text not null check (tier in ('core', 'nova', 'apex', 'custom')),
  name text not null check (length(name) between 1 and 40),
  sort_order integer not null,
  priced_per_business boolean not null default false,       -- Custom: the prices are "from" prices, quoted per business
  monthly_price_cents bigint not null check (monthly_price_cents > 0),
  yearly_price_cents bigint check (yearly_price_cents > 0), -- null: quoted per business
  setup_fee_cents bigint not null check (setup_fee_cents >= 0),
  currency text not null default 'USD' check (currency = 'USD'),
  rollover_applies_to text not null check (rollover_applies_to in ('monthly_and_yearly')),
  primary key (catalog_version, plan_code),
  unique (catalog_version, tier),
  check ((plan_code = 'plan_' || tier))
);

-- one row per limit a plan states; a limit the documents don't state has no row. value null = unlimited.
create table if not exists public.pricing_plan_limits (
  catalog_version text not null,
  plan_code text not null,
  limit_key text not null check (limit_key in (
    'minutes', 'texts', 'emails', 'automation_runs', 'users', 'locations_included', 'phone_numbers_included',
    'concurrent_calls', 'ai_voices', 'max_call_minutes', 'crm_contacts', 'custom_fields', 'knowledge_words',
    'texts_per_day', 'default_spend_cap_cents', 'rollover_percent', 'rollover_max_minutes',
    'recording_retention_days', 'activation_business_days_min', 'activation_business_days_max',
    'minute_packs_per_month_max', 'pack_minutes_per_month_max', 'automation_packs_max', 'single_automations_max',
    'eligibility_min_users', 'eligibility_min_locations', 'eligibility_min_minutes')),
  value bigint check (value >= 0),
  unlimited boolean not null default false,
  primary key (catalog_version, plan_code, limit_key),
  foreign key (catalog_version, plan_code) references public.pricing_plans (catalog_version, plan_code),
  check (unlimited = (value is null))
);

create table if not exists public.pricing_addons (
  catalog_version text not null references public.pricing_catalog_versions (version),
  addon_code text not null check (addon_code ~ '^[a-z][a-z0-9_]{1,60}$'),
  kind text not null check (kind in ('automation', 'service', 'pack')),
  name text not null check (length(name) between 1 and 80),
  sort_order integer not null,
  price_cents bigint not null check (price_cents >= 0),
  currency text not null default 'USD' check (currency = 'USD'),
  billing text not null check (billing in ('monthly', 'per_pack')),
  unit_quantity integer check (unit_quantity > 0),          -- extra CRM contacts: 10,000 per unit
  pack_resource text check (pack_resource in ('minutes', 'texts', 'emails', 'automation_runs')),
  pack_quantity integer check (pack_quantity > 0),
  pack_valid_days integer check (pack_valid_days > 0),
  popular boolean not null default false,
  primary key (catalog_version, addon_code),
  check ((kind = 'pack') = (pack_resource is not null and pack_quantity is not null and pack_valid_days is not null and billing = 'per_pack'))
);

-- availability of each add-on on each plan: included, a price, not available, included when it is the business's own
-- industry (else the price), or priced in the Custom contract
create table if not exists public.pricing_addon_plans (
  catalog_version text not null,
  addon_code text not null,
  plan_code text not null,
  availability text not null check (availability in ('included', 'price', 'not_available', 'if_own_industry', 'contract')),
  price_cents bigint check (price_cents >= 0),
  max_quantity integer check (max_quantity > 0),             -- null: no limit stated
  primary key (catalog_version, addon_code, plan_code),
  foreign key (catalog_version, addon_code) references public.pricing_addons (catalog_version, addon_code),
  foreign key (catalog_version, plan_code) references public.pricing_plans (catalog_version, plan_code),
  check ((availability in ('price', 'if_own_industry')) = (price_cents is not null)),
  check (availability in ('price') or max_quantity is null)
);
create index if not exists pricing_addon_plans_plan_idx on public.pricing_addon_plans (catalog_version, plan_code);

-- overage past the allowance and packs, up to the spend cap, in thousandths of a cent so $0.003 an email is exact (L5)
create table if not exists public.pricing_overage (
  catalog_version text not null,
  plan_code text not null,
  resource text not null check (resource in ('minutes', 'texts', 'emails')),
  unit_price_millicents bigint not null check (unit_price_millicents > 0),
  currency text not null default 'USD' check (currency = 'USD'),
  primary key (catalog_version, plan_code, resource),
  foreign key (catalog_version, plan_code) references public.pricing_plans (catalog_version, plan_code)
);

create table if not exists public.pricing_automation_packs (
  catalog_version text not null references public.pricing_catalog_versions (version),
  pack_code text not null check (pack_code ~ '^[a-z][a-z0-9_]{1,60}$'),
  name text not null,
  sort_order integer not null,
  addon_code text,                                           -- the add-on that buys it where it isn't included
  primary key (catalog_version, pack_code),
  foreign key (catalog_version, addon_code) references public.pricing_addons (catalog_version, addon_code)
);
create index if not exists pricing_automation_packs_addon_idx on public.pricing_automation_packs (catalog_version, addon_code);

create table if not exists public.pricing_automation_pack_plans (
  catalog_version text not null,
  pack_code text not null,
  plan_code text not null,
  inclusion text not null check (inclusion in ('included', 'add_on', 'if_own_industry', 'not_available')),
  primary key (catalog_version, pack_code, plan_code),
  foreign key (catalog_version, pack_code) references public.pricing_automation_packs (catalog_version, pack_code),
  foreign key (catalog_version, plan_code) references public.pricing_plans (catalog_version, plan_code)
);
create index if not exists pricing_automation_pack_plans_plan_idx on public.pricing_automation_pack_plans (catalog_version, plan_code);

create table if not exists public.pricing_automations (
  catalog_version text not null,
  automation_code text not null check (automation_code ~ '^[a-z][a-z0-9_]{1,60}$'),
  name text not null,
  pack_code text not null,
  sort_order integer not null,
  primary key (catalog_version, automation_code),
  foreign key (catalog_version, pack_code) references public.pricing_automation_packs (catalog_version, pack_code)
);
create index if not exists pricing_automations_pack_idx on public.pricing_automations (catalog_version, pack_code);

-- the plan-fee discount entered when a business is created (P3); append-only: the newest row is the one that applies
create table if not exists public.business_plan_discounts (
  id uuid primary key default gen_random_uuid(),
  seq bigint generated always as identity,
  business_id uuid not null references public.businesses (id) on delete cascade,
  percent_bp integer not null check (percent_bp between 0 and 10000),   -- basis points: 1000 = 10%
  applies_to text not null default 'plan_fee' check (applies_to = 'plan_fee'),
  entered_by uuid not null,
  entered_at timestamptz not null default now(),
  idempotency_key text not null check (length(idempotency_key) between 8 and 100),
  unique (business_id, idempotency_key),
  unique (business_id, id),
  unique (seq)
);
create index if not exists business_plan_discounts_business_idx on public.business_plan_discounts (business_id, seq desc);

-- A save that changed nothing ("unchanged") still holds its key here, so a late retry of it answers the same and never
-- undoes a newer change (BE-4). No discount history is written for it. Same business only (TEN-5).
create table if not exists public.business_plan_discount_receipts (
  business_id uuid not null references public.businesses (id) on delete cascade,
  idempotency_key text not null check (length(idempotency_key) between 8 and 100),
  percent_bp integer not null check (percent_bp between 0 and 10000),
  discount_id uuid,                                                     -- the discount in force then; null: none yet
  created_at timestamptz not null default now(),
  primary key (business_id, idempotency_key),
  foreign key (business_id, discount_id) references public.business_plan_discounts (business_id, id) on delete cascade
);
create index if not exists business_plan_discount_receipts_discount_idx on public.business_plan_discount_receipts (business_id, discount_id);

do $$ declare t text; begin
  foreach t in array array['pricing_catalog_versions', 'pricing_plans', 'pricing_plan_limits', 'pricing_addons', 'pricing_addon_plans',
                           'pricing_overage', 'pricing_automation_packs', 'pricing_automation_pack_plans', 'pricing_automations',
                           'business_plan_discounts', 'business_plan_discount_receipts'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from public, anon, authenticated', t);
    execute format('grant all on public.%I to service_role', t);
  end loop;
end $$;

-- prices are written once: a catalog row is never edited or removed (a change is a new catalog version)
create or replace function public.zella_pricing_immutable_trg() returns trigger
language plpgsql set search_path = public as $$
begin
  -- the one change allowed: which catalog version is current, so a later migration publishes a new version by moving
  -- the flag in one transaction; a version's own values and every price row stay as written
  if tg_op = 'UPDATE' and tg_table_name = 'pricing_catalog_versions' and (to_jsonb(new) - 'is_current') = (to_jsonb(old) - 'is_current') then
    return new;
  end if;
  raise exception 'IMMUTABLE: % rows are never changed', tg_table_name;
end $$;
do $$ declare t text; begin
  foreach t in array array['pricing_catalog_versions', 'pricing_plans', 'pricing_plan_limits', 'pricing_addons', 'pricing_addon_plans',
                           'pricing_overage', 'pricing_automation_packs', 'pricing_automation_pack_plans', 'pricing_automations'] loop
    execute format('drop trigger if exists zella_pricing_immutable on public.%I', t);
    execute format('create trigger zella_pricing_immutable before update or delete on public.%I for each row execute function public.zella_pricing_immutable_trg()', t);
  end loop;
  -- a discount is history too: a new percent is a new row (a business's deletion still cascades)
  drop trigger if exists zella_pricing_immutable on public.business_plan_discounts;
  create trigger zella_pricing_immutable before update on public.business_plan_discounts for each row execute function public.zella_pricing_immutable_trg();
  drop trigger if exists zella_pricing_immutable on public.business_plan_discount_receipts;
  create trigger zella_pricing_immutable before update on public.business_plan_discount_receipts for each row execute function public.zella_pricing_immutable_trg();
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 3. The v11 catalog (written once; skipped when already there)
-- ---------------------------------------------------------------------------------------------------------------
do $$
begin
  if exists (select 1 from public.pricing_catalog_versions where version = 'v11') then return; end if;
  insert into public.pricing_catalog_versions (version, is_current) values ('v11', true);

  -- prices: PRC p3 (Core, Nova), OWNER P5 (Apex $1,099 a month, $10,990 a year), PRC p20 (Custom "from" prices, quoted
  -- per business; its yearly price is quoted, so null). Yearly = 10 months' price (PRC p3, p32). Setup fees PRC p3, p20.
  -- Rollover: minutes only, monthly and yearly plans (OWNER P7, final, which overrides "yearly only" in PRC p8); Custom
  -- "the same as other plans" (PRC p20). Texts, emails and everything else never roll over.
  insert into public.pricing_plans (catalog_version, plan_code, tier, name, sort_order, priced_per_business, monthly_price_cents,
                                    yearly_price_cents, setup_fee_cents, rollover_applies_to) values
    ('v11', 'plan_core',   'core',   'Core',   1, false,  23900,  239000,  19900, 'monthly_and_yearly'),
    ('v11', 'plan_nova',   'nova',   'Nova',   2, false,  49900,  499000,  34900, 'monthly_and_yearly'),
    ('v11', 'plan_apex',   'apex',   'Apex',   3, false, 109900, 1099000,  79900, 'monthly_and_yearly'),
    ('v11', 'plan_custom', 'custom', 'Custom', 4, true,  249900,    null, 199900, 'monthly_and_yearly');

  -- limits (value null + unlimited = no limit). Sources:
  --   minutes, texts, emails: PRC p3, p21; Apex minutes 1,750 (OWNER P5); Custom PRC p20
  --   automation runs: PRC p15, p17, p19, p22 (Custom not stated)
  --   users: PRC p3, p21; Custom "10 or more, no upper limit" PRC p20
  --   locations and numbers included: PRC p3, p21; Apex 3 (PRC p3, p18, OWNER L2); Custom 5 (PRC p20, L2)
  --   calls at the same time: PRC p6, p21; AI voices PRC p3, p21 (Custom 12, PRC p6); longest call 10 minutes PRC p3, p20, p21
  --   CRM contacts PRC p4, p21, p20; custom fields PRC p21, p17, p19; knowledge words PRC p15, p17, p19
  --   texts per day, default spend cap: PRC p21 (Custom: set in the contract, PRC p20)
  --   rollover: minutes only, 20%, capped at 20% of the plan's minutes (OWNER P7): Core 40, Nova 120, Apex 350 (20% of
  --     1,750, P5); Custom 20% (PRC p20), its cap follows its own quoted minutes, so none is stored
  --   recording retention: OWNER P4 (Nova 30, Apex 90, Custom 365 days; Core by add-on). Recording stays switched off
  --     until counsel reviews consent and disclosures (P4, PRV-4): nothing here turns it on
  --   activation: PRC p3, p22 (Custom 10 to 15 business days, PRC p20)
  --   minute packs a month: Core up to 2 (PRC p21, p23); pack minutes a month 500 / 1,500 / 3,000 (PRC p21, OWNER L3)
  --   Core automation add-ons: up to 2 packs or up to 4 single automations (ADI/ADC p8, p13)
  --   Custom eligibility: at least 10 users and 4 or more locations or 3,000 or more minutes a month (OWNER L4, PRC p20)
  insert into public.pricing_plan_limits (catalog_version, plan_code, limit_key, value, unlimited)
  select 'v11', 'plan_' || t, k, v, v is null from (values
    ('core', 'minutes', 200), ('nova', 'minutes', 600), ('apex', 'minutes', 1750), ('custom', 'minutes', 4000),
    ('core', 'texts', 400), ('nova', 'texts', 800), ('apex', 'texts', 1750), ('custom', 'texts', 3500),
    ('core', 'emails', 1000), ('nova', 'emails', 2500), ('apex', 'emails', 5000), ('custom', 'emails', 10000),
    ('core', 'automation_runs', 1000), ('nova', 'automation_runs', 2500), ('apex', 'automation_runs', 6000),
    ('core', 'users', 2), ('nova', 'users', 5), ('apex', 'users', null), ('custom', 'users', null),
    ('core', 'locations_included', 1), ('nova', 'locations_included', 1), ('apex', 'locations_included', 3), ('custom', 'locations_included', 5),
    ('core', 'phone_numbers_included', 1), ('nova', 'phone_numbers_included', 1), ('apex', 'phone_numbers_included', 3), ('custom', 'phone_numbers_included', 5),
    ('core', 'concurrent_calls', 2), ('nova', 'concurrent_calls', 5), ('apex', 'concurrent_calls', 10), ('custom', 'concurrent_calls', 20),
    ('core', 'ai_voices', 2), ('nova', 'ai_voices', 6), ('apex', 'ai_voices', 12), ('custom', 'ai_voices', 12),
    ('core', 'max_call_minutes', 10), ('nova', 'max_call_minutes', 10), ('apex', 'max_call_minutes', 10), ('custom', 'max_call_minutes', 10),
    ('core', 'crm_contacts', 1000), ('nova', 'crm_contacts', 10000), ('apex', 'crm_contacts', 50000), ('custom', 'crm_contacts', 100000),
    ('core', 'custom_fields', 0), ('nova', 'custom_fields', 20), ('apex', 'custom_fields', null),
    ('core', 'knowledge_words', 5000), ('nova', 'knowledge_words', 20000), ('apex', 'knowledge_words', 50000),
    ('core', 'texts_per_day', 100), ('nova', 'texts_per_day', 300), ('apex', 'texts_per_day', 750),
    ('core', 'default_spend_cap_cents', 10000), ('nova', 'default_spend_cap_cents', 30000), ('apex', 'default_spend_cap_cents', 60000),
    ('core', 'rollover_percent', 20), ('nova', 'rollover_percent', 20), ('apex', 'rollover_percent', 20), ('custom', 'rollover_percent', 20),
    ('core', 'rollover_max_minutes', 40), ('nova', 'rollover_max_minutes', 120), ('apex', 'rollover_max_minutes', 350),
    ('nova', 'recording_retention_days', 30), ('apex', 'recording_retention_days', 90), ('custom', 'recording_retention_days', 365),
    ('core', 'activation_business_days_min', 3), ('nova', 'activation_business_days_min', 5), ('apex', 'activation_business_days_min', 7), ('custom', 'activation_business_days_min', 10),
    ('core', 'activation_business_days_max', 3), ('nova', 'activation_business_days_max', 5), ('apex', 'activation_business_days_max', 7), ('custom', 'activation_business_days_max', 15),
    ('core', 'minute_packs_per_month_max', 2), ('nova', 'minute_packs_per_month_max', null), ('apex', 'minute_packs_per_month_max', null),
    ('core', 'pack_minutes_per_month_max', 500), ('nova', 'pack_minutes_per_month_max', 1500), ('apex', 'pack_minutes_per_month_max', 3000),
    ('core', 'automation_packs_max', 2), ('core', 'single_automations_max', 4),
    ('custom', 'eligibility_min_users', 10), ('custom', 'eligibility_min_locations', 4), ('custom', 'eligibility_min_minutes', 3000)
  ) x(t, k, v);

  -- add-ons: automation add-ons ADI/ADC p8; service add-ons ADI/ADC p9 to p10; usage packs PRC p23, ADI/ADC p12 (each
  -- pack lasts 90 days, PRC p23). "Popular" ADI/ADC p8, p9. Names in American English (BRD-3).
  insert into public.pricing_addons (catalog_version, addon_code, kind, name, sort_order, price_cents, billing, unit_quantity,
                                     pack_resource, pack_quantity, pack_valid_days, popular)
  select 'v11', c, k, n, row_number() over (), p, case when k = 'pack' then 'per_pack' else 'monthly' end, u, r, q,
         case when k = 'pack' then 90 end, pop
    from (values
    ('follow_up_plus_pack', 'automation', 'Follow-up Plus pack (6 automations)', 1900, null::int, null::text, null::int, true),
    ('win_back_recall_pack', 'automation', 'Win-back and recall pack (7 automations)', 2900, null, null, null, true),
    ('membership_package_pack', 'automation', 'Membership and package pack (6 automations)', 1900, null, null, null, false),
    ('extra_industry_pack', 'automation', 'Extra industry pack', 1900, null, null, null, false),
    ('single_automation', 'automation', 'Single automation', 700, null, null, null, false),
    ('extra_custom_workflow', 'automation', 'Extra custom workflow', 4900, null, null, null, false),
    ('call_recordings', 'service', 'Call recordings and transcripts', 1900, null, null, null, true),
    ('recording_storage_1_year', 'service', 'Longer recording storage (kept 1 year)', 1500, null, null, null, false),
    ('call_intelligence', 'service', 'Call intelligence', 2500, null, null, null, true),
    ('auto_knowledge_refresh', 'service', 'Auto knowledge refresh', 1500, null, null, null, false),
    ('custom_brand_voice', 'service', 'Custom brand voice', 3900, null, null, null, false),
    ('extra_call_line', 'service', 'Extra call line', 2500, null, null, null, false),
    ('advanced_spam_protection', 'service', 'Advanced spam protection', 900, null, null, null, false),
    ('website_google_leads', 'service', 'Website and Google leads', 1900, null, null, null, true),
    ('facebook_instagram_leads', 'service', 'Facebook and Instagram leads', 3900, null, null, null, true),
    ('inbound_email_assistant', 'service', 'Inbound email assistant (up to 1,000 emails a month)', 3900, null, null, null, false),
    ('online_store_connection', 'service', 'Online store connection', 2900, null, null, null, false),
    ('extra_phone_number', 'service', 'Extra phone number', 1500, null, null, null, true),
    ('toll_free_number', 'service', 'Toll-free number', 1900, null, null, null, false),
    ('number_porting', 'service', 'Keep your existing number', 0, null, null, null, false),
    ('extra_location', 'service', 'Extra location', 3900, null, null, null, false),
    ('extra_user', 'service', 'Extra user', 1500, null, null, null, true),
    ('extra_synced_calendar', 'service', 'Extra synced calendar', 900, null, null, null, false),
    ('extra_crm_contacts', 'service', 'Extra CRM contacts (10,000 more)', 2500, 10000, null, null, false),
    ('daily_owner_summary', 'service', 'Daily owner summary', 1500, null, null, null, false),
    ('detailed_reports', 'service', 'Detailed reports', 2900, null, null, null, false),
    ('extra_connector', 'service', 'Extra connector', 4900, null, null, null, false),
    ('custom_integration', 'service', 'Custom integration (two-way sync)', 14900, null, null, null, false),
    ('minutes_100', 'pack', '100 minutes', 3000, null, 'minutes', 100, false),
    ('minutes_250', 'pack', '250 minutes', 7000, null, 'minutes', 250, false),
    ('minutes_500', 'pack', '500 minutes', 13000, null, 'minutes', 500, false),
    ('minutes_1000', 'pack', '1,000 minutes', 25000, null, 'minutes', 1000, false),
    ('texts_500', 'pack', '500 texts', 1800, null, 'texts', 500, false),
    ('texts_1000', 'pack', '1,000 texts', 3400, null, 'texts', 1000, false),
    ('texts_2500', 'pack', '2,500 texts', 8000, null, 'texts', 2500, false),
    ('texts_5000', 'pack', '5,000 texts', 15000, null, 'texts', 5000, false),
    ('emails_10000', 'pack', '10,000 emails', 1000, null, 'emails', 10000, false),
    ('emails_25000', 'pack', '25,000 emails', 2200, null, 'emails', 25000, false),
    ('emails_50000', 'pack', '50,000 emails', 4000, null, 'emails', 50000, false),
    ('automation_runs_1000', 'pack', '1,000 automation runs', 3500, null, 'automation_runs', 1000, false)
  ) x(c, k, n, p, u, r, q, pop);

  -- availability per plan. Codes: i = included, $ = the add-on's price, - = not available, own = included for the
  -- business's own industry (else the price), c = priced in the Custom contract (ADI/ADC p14). A number after "$"
  -- is the most a business may add (ADI/ADC p13, PRC p21). Exceptions to "one price on every plan" (ADI/ADC p7):
  -- Custom extra location $20 up to 5 more (10 in all; PRC p20, OWNER L2) and Custom extra phone number $15 (PRC p6).
  -- Custom includes all 44 automations (OWNER P1), recordings kept 1 year (P4), a brand voice (PRC p6, p20), spam
  -- protection per location (PRC p6), detailed reports (PRC p20) and users without limit (PRC p20).
  insert into public.pricing_addon_plans (catalog_version, addon_code, plan_code, availability, price_cents, max_quantity)
  select 'v11', x.c, 'plan_' || pl.t,
         case split_part(pl.code, ':', 1) when 'i' then 'included' when '$' then 'price' when '-' then 'not_available'
              when 'own' then 'if_own_industry' when 'c' then 'contract' when '$20' then 'price' when '$15' then 'price' end,
         case split_part(pl.code, ':', 1) when '$' then a.price_cents when 'own' then a.price_cents when '$20' then 2000 when '$15' then 1500 end,
         nullif(split_part(pl.code, ':', 2), '')::int
    from (values
      ('follow_up_plus_pack', '$', 'i', 'i', 'i'), ('win_back_recall_pack', '$', 'i', 'i', 'i'), ('membership_package_pack', '$', 'i', 'i', 'i'),
      ('extra_industry_pack', '$', '$', 'i', 'i'), ('single_automation', '$', '$', 'i', 'i'), ('extra_custom_workflow', '-', '-', '$', 'c'),
      ('call_recordings', '$', 'i', 'i', 'i'), ('recording_storage_1_year', '-', '$', '$', 'i'), ('call_intelligence', '$', '$', 'i', 'c'),
      ('auto_knowledge_refresh', '$', '$', 'i', 'c'), ('custom_brand_voice', '-', '$', '$', 'i'), ('extra_call_line', '$:2', '$:5', '$:10', 'c'),
      ('advanced_spam_protection', '$', 'i', 'i', 'i'), ('website_google_leads', '$', 'i', 'i', 'c'), ('facebook_instagram_leads', '$', '$', 'i', 'c'),
      ('inbound_email_assistant', '$', '$', 'i', 'c'), ('online_store_connection', '$', '$', 'i', 'c'),
      ('extra_phone_number', '$:2', '$:5', '$:10', '$15'), ('toll_free_number', '$', '$', '$', 'c'), ('number_porting', '$', '$', '$', 'c'),
      ('extra_location', '-', '$:2', '$', '$20:5'), ('extra_user', '$:3', '$:10', 'i', 'i'), ('extra_synced_calendar', '$:3', '$:10', 'i', 'c'),
      ('extra_crm_contacts', '$:1', '$:4', '$:10', 'c'), ('daily_owner_summary', '$', 'i', 'i', 'c'), ('detailed_reports', '$', 'i', 'i', 'i'),
      ('extra_connector', '-', '$', '$', 'c'), ('custom_integration', '-', '-', '$', 'c'),
      ('minutes_100', '$', '$', '$', 'c'), ('minutes_250', '$', '$', '$', 'c'), ('minutes_500', '$', '$', '$', 'c'), ('minutes_1000', '$', '$', '$', 'c'),
      ('texts_500', '$', '$', '$', 'c'), ('texts_1000', '$', '$', '$', 'c'), ('texts_2500', '$', '$', '$', 'c'), ('texts_5000', '$', '$', '$', 'c'),
      ('emails_10000', '$', '$', '$', 'c'), ('emails_25000', '$', '$', '$', 'c'), ('emails_50000', '$', '$', '$', 'c'),
      ('automation_runs_1000', '$', '$', '$', 'c')
    ) x(c, core, nova, apex, custom)
    join public.pricing_addons a on a.catalog_version = 'v11' and a.addon_code = x.c
    cross join lateral (values ('core', x.core), ('nova', x.nova), ('apex', x.apex), ('custom', x.custom)) pl(t, code);

  -- overage, in thousandths of a cent: minute $0.40 (PRC p5, p23), Custom $0.30 (PRC p20); text $0.05 and email $0.003
  -- (PRC p5, p23; L5). Custom texts and emails, and automation runs on any plan, have no stated overage: no row.
  insert into public.pricing_overage (catalog_version, plan_code, resource, unit_price_millicents)
  select 'v11', 'plan_' || t, r, p from (values
    ('core', 'minutes', 40000), ('nova', 'minutes', 40000), ('apex', 'minutes', 40000), ('custom', 'minutes', 30000),
    ('core', 'texts', 5000), ('nova', 'texts', 5000), ('apex', 'texts', 5000),
    ('core', 'emails', 300), ('nova', 'emails', 300), ('apex', 'emails', 300)) x(t, r, p);

  -- the 44 automations (OWNER P1; ADI/ADC p3 to p6, p8)
  insert into public.pricing_automation_packs (catalog_version, pack_code, name, sort_order, addon_code) values
    ('v11', 'essentials', 'Essentials', 1, null),
    ('v11', 'follow_up_plus', 'Follow-up Plus', 2, 'follow_up_plus_pack'),
    ('v11', 'win_back_recall', 'Win-back and recall', 3, 'win_back_recall_pack'),
    ('v11', 'membership_package', 'Membership and package', 4, 'membership_package_pack'),
    ('v11', 'industry_events', 'Industry pack: Events', 5, 'extra_industry_pack'),
    ('v11', 'industry_restaurants_walk_ins', 'Industry pack: Restaurants and walk-ins', 6, 'extra_industry_pack'),
    ('v11', 'industry_education_tours', 'Industry pack: Education and tours', 7, 'extra_industry_pack'),
    ('v11', 'ai_call_back', 'AI call-back', 8, null);
  -- AI call-back stays off until counsel approves the consent wording (OWNER L1); "included" is the plan's promise,
  -- not a switch.
  insert into public.pricing_automation_pack_plans (catalog_version, pack_code, plan_code, inclusion)
  select 'v11', p, 'plan_' || t, i from (values
    ('essentials', 'core', 'included'), ('essentials', 'nova', 'included'), ('essentials', 'apex', 'included'), ('essentials', 'custom', 'included'),
    ('follow_up_plus', 'core', 'add_on'), ('follow_up_plus', 'nova', 'included'), ('follow_up_plus', 'apex', 'included'), ('follow_up_plus', 'custom', 'included'),
    ('win_back_recall', 'core', 'add_on'), ('win_back_recall', 'nova', 'included'), ('win_back_recall', 'apex', 'included'), ('win_back_recall', 'custom', 'included'),
    ('membership_package', 'core', 'add_on'), ('membership_package', 'nova', 'included'), ('membership_package', 'apex', 'included'), ('membership_package', 'custom', 'included'),
    ('industry_events', 'core', 'if_own_industry'), ('industry_events', 'nova', 'if_own_industry'), ('industry_events', 'apex', 'included'), ('industry_events', 'custom', 'included'),
    ('industry_restaurants_walk_ins', 'core', 'if_own_industry'), ('industry_restaurants_walk_ins', 'nova', 'if_own_industry'), ('industry_restaurants_walk_ins', 'apex', 'included'), ('industry_restaurants_walk_ins', 'custom', 'included'),
    ('industry_education_tours', 'core', 'if_own_industry'), ('industry_education_tours', 'nova', 'if_own_industry'), ('industry_education_tours', 'apex', 'included'), ('industry_education_tours', 'custom', 'included'),
    ('ai_call_back', 'core', 'not_available'), ('ai_call_back', 'nova', 'not_available'), ('ai_call_back', 'apex', 'included'), ('ai_call_back', 'custom', 'included')
  ) x(p, t, i);

  insert into public.pricing_automations (catalog_version, automation_code, name, pack_code, sort_order)
  select 'v11', c, n, p, row_number() over () from (values
    ('appointment_confirmation', 'Appointment confirmation', 'essentials'), ('appointment_reminders', 'Appointment reminders', 'essentials'),
    ('after_appointment_follow_up', 'After-appointment follow-up', 'essentials'), ('no_show_follow_up', 'No-show follow-up', 'essentials'),
    ('missed_call_recovery', 'Missed-call recovery', 'essentials'), ('new_inquiry', 'New inquiry', 'essentials'),
    ('inquiry_follow_up', 'Inquiry follow-up', 'essentials'), ('inquiry_not_answered', 'Inquiry not answered', 'essentials'),
    ('review_request', 'Review request', 'essentials'),
    ('treatment_follow_up', 'Treatment follow-up', 'follow_up_plus'), ('aftercare_check_in', 'Aftercare check-in', 'follow_up_plus'),
    ('rebooking_reminder', 'Rebooking reminder', 'follow_up_plus'), ('visit_feedback_request', 'Visit feedback request', 'follow_up_plus'),
    ('replied_inquiry_follow_up', 'Replied inquiry follow-up', 'follow_up_plus'), ('request_not_handled', 'Request not handled', 'follow_up_plus'),
    ('six_month_check_in', 'Six-month check-in', 'win_back_recall'), ('long_gap_check_in', 'Long-gap check-in', 'win_back_recall'),
    ('patient_recall', 'Patient recall', 'win_back_recall'), ('recall_due_contact', 'Recall due contact', 'win_back_recall'),
    ('recall_not_booked', 'Recall not booked', 'win_back_recall'), ('overdue_recall', 'Overdue recall', 'win_back_recall'),
    ('declined_recall_revisit', 'Declined recall revisit', 'win_back_recall'),
    ('membership_welcome', 'Membership welcome', 'membership_package'), ('membership_renewal_reminder', 'Membership renewal reminder', 'membership_package'),
    ('membership_ended', 'Membership ended', 'membership_package'), ('membership_paused_check_in', 'Membership paused check-in', 'membership_package'),
    ('package_expiry_reminder', 'Package expiry reminder', 'membership_package'), ('package_used_up', 'Package used up', 'membership_package'),
    ('event_inquiry_received', 'Event inquiry received', 'industry_events'), ('event_quote_chase', 'Event quote chase', 'industry_events'),
    ('event_confirmed', 'Event confirmed', 'industry_events'), ('event_reminder', 'Event reminder', 'industry_events'),
    ('event_thank_you', 'Event thank you', 'industry_events'),
    ('table_ready', 'Table ready', 'industry_restaurants_walk_ins'), ('notified_party_not_seated', 'Notified party not seated', 'industry_restaurants_walk_ins'),
    ('walk_in_waiting_too_long', 'Walk-in waiting too long', 'industry_restaurants_walk_ins'), ('walk_in_did_not_return', 'Walk-in did not return', 'industry_restaurants_walk_ins'),
    ('waitlist_update', 'Waitlist update', 'industry_restaurants_walk_ins'),
    ('enrollment_welcome', 'Enrollment welcome', 'industry_education_tours'), ('start_date_reminder', 'Start date reminder', 'industry_education_tours'),
    ('tour_booked', 'Tour booked', 'industry_education_tours'), ('tour_follow_up', 'Tour follow-up', 'industry_education_tours'),
    ('withdrawn_follow_up', 'Withdrawn follow-up', 'industry_education_tours'),
    ('new_lead_callback', 'New lead callback', 'ai_call_back')
  ) x(c, n, p);

  -- the pack prices the existing pack grant records: the v11 list (PRC p23), so there is one price per pack (ARC-7)
  update public.billing_pack_catalog c set price_cents = a.price_cents
    from public.pricing_addons a where a.catalog_version = 'v11' and a.addon_code = c.code and c.price_cents <> a.price_cents;

  -- the publication is audited (DB-13): who applied it is the owner who approved this migration (NN-4)
  insert into public.audit_logs (action, entity_type, new_data)
  values ('pricing.catalog_published', 'pricing_catalog', jsonb_build_object('version', 'v11', 'plans', 4, 'add_ons', 28, 'packs', 12,
          'automations', 44, 'sources', 'Pricing v11, Add-ons v3, owner decisions 2 Dec 2026'));
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 4. The discount and effective prices
-- ---------------------------------------------------------------------------------------------------------------
-- the plan fee after a discount: integer cents, half up, the only rounding rule (DB-11)
create or replace function public.zella_plan_fee_after_discount(p_list_cents bigint, p_discount_bp integer) returns bigint
language sql immutable set search_path = public as $$
  select case when p_list_cents is null or p_list_cents < 0 or p_discount_bp is null or p_discount_bp not between 0 and 10000 then null
              else (p_list_cents * (10000 - p_discount_bp) + 5000) / 10000 end;
$$;

-- what a business pays: its newest saved plan's fee after its discount, the setup fee (never discounted) and the
-- currency. Server only (callers go through zella_admin_plan_pricing or zella_admin_plan_discount_set).
create or replace function public.zella_plan_effective_prices(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare b public.business_plans; d public.business_plan_discounts; v_bp integer; v_fee bigint;
begin
  b := public.zella_billing_plan_current(p_business_id);
  select * into d from public.business_plan_discounts where business_id = p_business_id order by seq desc limit 1;
  v_bp := coalesce(d.percent_bp, 0);
  v_fee := public.zella_plan_fee_after_discount(b.price_cents, v_bp);
  return jsonb_build_object(
    'business_id', p_business_id, 'currency', 'USD', 'rounding', 'half_up_cents',
    'plan', case when b.id is null then null else jsonb_build_object('id', b.id, 'version', b.version, 'tier', b.tier,
              'billing_interval', b.billing_interval) end,
    'plan_fee', case when b.id is null then null else jsonb_build_object('list_minor', b.price_cents, 'discount_minor', b.price_cents - v_fee,
              'amount_minor', v_fee, 'currency', b.currency, 'interval', b.billing_interval) end,
    'setup_fee', case when b.id is null then null else jsonb_build_object('amount_minor', b.setup_fee_cents, 'currency', b.currency) end,
    'discount', case when d.id is null then null else jsonb_build_object('percent_bp', d.percent_bp, 'applies_to', d.applies_to,
              'entered_at', d.entered_at, 'entered_by', jsonb_build_object('id', d.entered_by,
              'email', (select u.email from auth.users u where u.id = d.entered_by))) end);
end $$;

-- P3: the admin creating a business enters its plan-fee discount, any percent from 0 to 100 (basis points 0 to 10000).
-- billing.manage (the setup's plan step) and a two step sign in. The same key with the same percent answers the first
-- result; with another percent, IDEMPOTENCY_CONFLICT. The same percent as now changes nothing (result unchanged).
-- Codes: NOT_ALLOWED, MFA_REQUIRED, INVALID_INPUT, NOT_FOUND, IDEMPOTENCY_CONFLICT.
create or replace function public.zella_admin_plan_discount_set(p_business_id uuid, p_percent_bp integer, p_idempotency_key text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_uid uuid; prev public.business_plan_discounts; dup public.business_plan_discounts; v_new public.business_plan_discounts;
  rec public.business_plan_discount_receipts;
begin
  v_uid := public.zella_admin_require('billing.manage');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if p_business_id is null or p_percent_bp is null or p_percent_bp not between 0 and 10000
     or p_idempotency_key is null or length(p_idempotency_key) not between 8 and 100 then raise exception 'INVALID_INPUT'; end if;
  if not exists (select 1 from public.businesses where id = p_business_id) then raise exception 'NOT_FOUND'; end if;
  perform pg_advisory_xact_lock(hashtextextended('zella_business_plan:' || p_business_id::text, 0));
  select * into dup from public.business_plan_discounts where business_id = p_business_id and idempotency_key = p_idempotency_key;
  if dup.id is not null then
    if dup.percent_bp <> p_percent_bp then raise exception 'IDEMPOTENCY_CONFLICT'; end if;
    return jsonb_build_object('result', 'duplicate', 'discount_id', dup.id, 'percent_bp', dup.percent_bp,
                              'prices', public.zella_plan_effective_prices(p_business_id));
  end if;
  -- a retry of a save that changed nothing answers the same, even after a newer change
  select * into rec from public.business_plan_discount_receipts where business_id = p_business_id and idempotency_key = p_idempotency_key;
  if rec.business_id is not null then
    if rec.percent_bp <> p_percent_bp then raise exception 'IDEMPOTENCY_CONFLICT'; end if;
    return jsonb_build_object('result', 'unchanged', 'discount_id', rec.discount_id, 'percent_bp', rec.percent_bp,
                              'prices', public.zella_plan_effective_prices(p_business_id));
  end if;
  select * into prev from public.business_plan_discounts where business_id = p_business_id order by seq desc limit 1;
  if coalesce(prev.percent_bp, 0) = p_percent_bp and (prev.id is not null or p_percent_bp = 0) then
    insert into public.business_plan_discount_receipts (business_id, idempotency_key, percent_bp, discount_id)
    values (p_business_id, p_idempotency_key, p_percent_bp, prev.id);
    return jsonb_build_object('result', 'unchanged', 'discount_id', prev.id, 'percent_bp', p_percent_bp,
                              'prices', public.zella_plan_effective_prices(p_business_id));
  end if;
  insert into public.business_plan_discounts (business_id, percent_bp, entered_by, idempotency_key)
  values (p_business_id, p_percent_bp, v_uid, p_idempotency_key) returning * into v_new;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (p_business_id, v_uid, 'billing.plan_discount_set', 'business_plan_discount', v_new.id,
          case when prev.id is null then null else jsonb_build_object('percent_bp', prev.percent_bp, 'applies_to', prev.applies_to,
               'entered_by', prev.entered_by, 'entered_at', prev.entered_at) end,
          jsonb_build_object('percent_bp', v_new.percent_bp, 'applies_to', v_new.applies_to));
  return jsonb_build_object('result', 'saved', 'discount_id', v_new.id, 'percent_bp', v_new.percent_bp,
                            'prices', public.zella_plan_effective_prices(p_business_id));
end $$;

-- a business's effective prices for an admin with billing.view and a two step sign in. Codes: NOT_ALLOWED,
-- MFA_REQUIRED, NOT_FOUND.
create or replace function public.zella_admin_plan_pricing(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.zella_admin_require('billing.view');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if p_business_id is null or not exists (select 1 from public.businesses where id = p_business_id) then raise exception 'NOT_FOUND'; end if;
  return public.zella_plan_effective_prices(p_business_id);
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 5. The catalog read for the Plans page (billing.view and a two step sign in). Bounded by the catalog (4 plans,
--    40 add-ons and packs, 44 automations), so it is one answer, not pages (SCL-1). Contract: docs/admin/PRICING_BUILD.md.
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_admin_pricing_catalog() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v text;
begin
  perform public.zella_admin_require('billing.view');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  select version into v from public.pricing_catalog_versions where is_current;
  if v is null then raise exception 'NOT_FOUND'; end if;
  return jsonb_build_object(
    'catalog_version', v, 'currency', 'USD',
    'plans', (select jsonb_agg(jsonb_build_object(
        'code', p.plan_code, 'tier', p.tier, 'name', p.name, 'priced_per_business', p.priced_per_business,
        'monthly', jsonb_build_object('amount_minor', p.monthly_price_cents, 'currency', p.currency),
        'yearly', case when p.yearly_price_cents is null then null else jsonb_build_object('amount_minor', p.yearly_price_cents, 'currency', p.currency) end,
        'setup_fee', jsonb_build_object('amount_minor', p.setup_fee_cents, 'currency', p.currency),
        'rollover_applies_to', p.rollover_applies_to,
        'limits', coalesce((select jsonb_object_agg(l.limit_key, case when l.unlimited then to_jsonb('unlimited'::text) else to_jsonb(l.value) end)
                              from public.pricing_plan_limits l where l.catalog_version = v and l.plan_code = p.plan_code), '{}'::jsonb),
        'overage', coalesce((select jsonb_object_agg(o.resource, jsonb_build_object('amount_millicents', o.unit_price_millicents, 'currency', o.currency))
                               from public.pricing_overage o where o.catalog_version = v and o.plan_code = p.plan_code), '{}'::jsonb))
        order by p.sort_order) from public.pricing_plans p where p.catalog_version = v),
    'addons', (select jsonb_agg(jsonb_build_object(
        'code', a.addon_code, 'kind', a.kind, 'name', a.name, 'popular', a.popular,
        'price', jsonb_build_object('amount_minor', a.price_cents, 'currency', a.currency), 'billing', a.billing,
        'unit_quantity', a.unit_quantity,
        'pack', case when a.kind = 'pack' then jsonb_build_object('resource', a.pack_resource, 'quantity', a.pack_quantity, 'valid_days', a.pack_valid_days) end,
        'plans', (select jsonb_object_agg(pp.tier, jsonb_build_object('availability', ap.availability,
                    'price', case when ap.price_cents is null then null else jsonb_build_object('amount_minor', ap.price_cents, 'currency', 'USD') end,
                    'max_quantity', ap.max_quantity))
                    from public.pricing_addon_plans ap join public.pricing_plans pp on pp.catalog_version = ap.catalog_version and pp.plan_code = ap.plan_code
                   where ap.catalog_version = v and ap.addon_code = a.addon_code))
        order by a.sort_order) from public.pricing_addons a where a.catalog_version = v),
    'automations', jsonb_build_object(
      'total', (select count(*) from public.pricing_automations x where x.catalog_version = v),
      'packs', (select jsonb_agg(jsonb_build_object(
          'code', k.pack_code, 'name', k.name, 'addon_code', k.addon_code,
          'plans', (select jsonb_object_agg(pp.tier, kp.inclusion) from public.pricing_automation_pack_plans kp
                      join public.pricing_plans pp on pp.catalog_version = kp.catalog_version and pp.plan_code = kp.plan_code
                     where kp.catalog_version = v and kp.pack_code = k.pack_code),
          'automations', (select jsonb_agg(jsonb_build_object('code', x.automation_code, 'name', x.name) order by x.sort_order)
                            from public.pricing_automations x where x.catalog_version = v and x.pack_code = k.pack_code))
          order by k.sort_order) from public.pricing_automation_packs k where k.catalog_version = v)));
end $$;

revoke all on function public.zella_plan_fee_after_discount(bigint, integer) from public, anon, authenticated;
revoke all on function public.zella_plan_effective_prices(uuid) from public, anon, authenticated;
revoke all on function public.zella_pricing_immutable_trg() from public, anon, authenticated;
revoke all on function public.zella_admin_plan_discount_set(uuid, integer, text) from public, anon;
revoke all on function public.zella_admin_plan_pricing(uuid) from public, anon;
revoke all on function public.zella_admin_pricing_catalog() from public, anon;
grant execute on function public.zella_plan_fee_after_discount(bigint, integer) to service_role;
grant execute on function public.zella_plan_effective_prices(uuid) to service_role;
grant execute on function public.zella_admin_plan_discount_set(uuid, integer, text) to authenticated, service_role;
grant execute on function public.zella_admin_plan_pricing(uuid) to authenticated, service_role;
grant execute on function public.zella_admin_pricing_catalog() to authenticated, service_role;

-- every changed function is now exactly this file's version
do $$
declare s text;
  changed constant jsonb := '{
    "public.zella_plan_evaluate(jsonb)": "0790d268193e351f5b651d22abc42d9d",
    "public.zella_admin_plans_page(jsonb)": "53f927fbde5f08c5acf7015c5bace588"
  }';
begin
  for s in select jsonb_object_keys(changed) loop
    if md5(pg_get_functiondef(s::regprocedure)) <> changed ->> s then raise exception 'VERSION_MISMATCH: % after the change is not this file''s version', s; end if;
  end loop;
end $$;

commit;
