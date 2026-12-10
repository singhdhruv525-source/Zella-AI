-- Rollback of sql/zella_pricing_v11.sql: puts zella_plan_evaluate and zella_admin_plans_page back exactly as archived,
-- the tier check back to base and pro, the pack grant prices back to the earlier list, and drops the v11 catalog
-- tables, the discount and receipt tables and the five new functions.
-- Refuses, changing nothing:
--   ROLLBACK_DRIFT    a function is neither that file's version nor the original, or a pack price is neither list's
--   ROLLBACK_BLOCKED  a business has a plan version on core, nova, apex or custom, a discount was entered, or a discount
--                     save left a receipt: that is customer data and a rollback never deletes it (DB-4). The owner
--                     decides first.
-- The catalog itself is platform configuration written by the migration, so it is dropped with its tables. Audit rows
-- are never removed: the rollback adds a pricing.catalog_withdrawn row. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text; d text;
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
  v_packs text; v_has_discounts boolean; v_had_catalog boolean := to_regclass('public.pricing_catalog_versions') is not null;
begin
  -- a discount entered while this runs waits until it ends, so it can't pass the check below and then be dropped
  if to_regclass('public.business_plan_discounts') is not null then lock table public.business_plan_discounts in exclusive mode; end if;
  if to_regclass('public.business_plan_discount_receipts') is not null then lock table public.business_plan_discount_receipts in exclusive mode; end if;
  -- every check first, so a refusal changes nothing
  for s in select jsonb_object_keys(changed) loop
    if to_regprocedure(s) is null or md5(pg_get_functiondef(s::regprocedure)) not in (changed -> s ->> 0, changed -> s ->> 1) then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_pricing_v11.sql made', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> owned ->> s then
      raise exception 'ROLLBACK_DRIFT: % has changed since zella_pricing_v11.sql', s;
    end if;
  end loop;
  select string_agg(code || ':' || price_cents, ',' order by code) into v_packs from public.billing_pack_catalog;
  if v_packs is distinct from v_old_packs and v_packs is distinct from v_new_packs then
    raise exception 'ROLLBACK_DRIFT: billing_pack_catalog holds prices neither list has';
  end if;
  if exists (select 1 from public.business_plans where tier not in ('base', 'pro')) then
    raise exception 'ROLLBACK_BLOCKED: a business has a plan on core, nova, apex or custom; the owner decides before a rollback';
  end if;
  if to_regclass('public.business_plan_discounts') is not null then
    execute 'select exists (select 1 from public.business_plan_discounts)' into v_has_discounts;
    if v_has_discounts then raise exception 'ROLLBACK_BLOCKED: a plan discount was entered for a business; the owner decides before a rollback'; end if;
  end if;
  -- a receipt is the record of a discount save that changed nothing (a first 0% save leaves one and no discount); it is
  -- customer data too, never dropped (DB-4)
  if to_regclass('public.business_plan_discount_receipts') is not null then
    execute 'select exists (select 1 from public.business_plan_discount_receipts)' into v_has_discounts;
    if v_has_discounts then raise exception 'ROLLBACK_BLOCKED: a discount save receipt exists for a business; the owner decides before a rollback'; end if;
  end if;

  for s in select jsonb_object_keys(changed) loop
    if md5(pg_get_functiondef(s::regprocedure)) = changed -> s ->> 0 then continue; end if;
    select definition into d from public.zella_function_archive where migration = 'zella_pricing_v11' and signature = s and definition_md5 = changed -> s ->> 0;
    if d is null then raise exception 'ROLLBACK_DRIFT: the archived % is missing', s; end if;
    execute d;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_pricing_v11';

  alter table public.business_plans drop constraint if exists business_plans_tier_check;
  alter table public.business_plans add constraint business_plans_tier_check check (tier in ('base', 'pro'));

  update public.billing_pack_catalog c set price_cents = o.p
    from (values ('minutes_100', 2900), ('minutes_250', 8900), ('minutes_500', 14900), ('minutes_1000', 26900),
                 ('emails_10000', 2500), ('emails_25000', 5900), ('emails_50000', 11500)) o(code, p)
   where c.code = o.code and c.price_cents <> o.p;

  drop function if exists public.zella_admin_pricing_catalog();
  drop function if exists public.zella_admin_plan_pricing(uuid);
  drop function if exists public.zella_admin_plan_discount_set(uuid, integer, text);
  drop function if exists public.zella_plan_effective_prices(uuid);
  drop function if exists public.zella_plan_fee_after_discount(bigint, integer);
  drop table if exists public.business_plan_discount_receipts;   -- empty: checked above
  drop table if exists public.business_plan_discounts;
  drop table if exists public.pricing_automations;
  drop table if exists public.pricing_automation_pack_plans;
  drop table if exists public.pricing_automation_packs;
  drop table if exists public.pricing_overage;
  drop table if exists public.pricing_addon_plans;
  drop table if exists public.pricing_addons;
  drop table if exists public.pricing_plan_limits;
  drop table if exists public.pricing_plans;
  drop table if exists public.pricing_catalog_versions;
  drop function if exists public.zella_pricing_immutable_trg();

  if v_had_catalog then
    insert into public.audit_logs (action, entity_type, new_data)
    values ('pricing.catalog_withdrawn', 'pricing_catalog', jsonb_build_object('version', 'v11', 'by', 'sql/rollback/zella_pricing_v11_rollback.sql'));
  end if;
end $$;

commit;
