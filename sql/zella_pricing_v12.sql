-- Zella Voice: the price list v12, which is v11 with no monthly limit on pack minutes for Nova and Apex (owner decision
-- D-277, 9 Dec 2026, the owner's words "3,6 update it no limit": item 3 of the plan limits comparison) and the two way
-- AI texting add-on (owner decision D-313, 15 Dec 2026: "combine the price list", one version, not a separate one;
-- BIL-1, BIL-8, ARC-6, DB-2, DB-3, DB-4, NN-4).
-- Why: v11 (sql/zella_pricing_v11.sql, applied 9 Dec 2026 in migration zella_max_b2_part2) caps the minutes a business
--   may add from packs each month at 500 (Core), 1,500 (Nova) and 3,000 (Apex) (pack_minutes_per_month_max, owner L3).
--   The owner's "Plan limits v1, 6 Dec 2026" says Nova and Apex have no limit on minute packs, and the owner chose that.
-- What changes: a new catalog version "v12", published as the current version in this transaction. Every v11 row is
--   copied unchanged into v12 (plans, limits, add-ons, add-on availability, overage, automation packs and
--   automations), except pack_minutes_per_month_max for plan_nova and plan_apex, which become unlimited (value null,
--   unlimited true, as "no limit" is written everywhere in the catalog), and one new add-on, two way AI texting (D-313):
--   pricing_addons 'ai_texting' (a service, "Two way AI texting", $19 a month, after v11's last add-on), available on
--   Core and Nova at $19 a month, at most one per business ('price', 1900, max 1), included on Apex ('included'), and
--   decided per business in the Custom plan ('contract': "custom we will customise according to business"). The texts
--   it sends count against the plan's normal text allowance (no allowance or overage row changes). The add-on rules
--   (zella_addons_check) then sell it to Core and Nova, refuse a second one (QUANTITY_LIMIT), and refuse it on Apex
--   (INCLUDED_IN_PLAN) and Custom (CONTRACT_PRICED); sql/zella_ai_texting.sql reads these rows. Core keeps 2 minute packs a month and 500 pack
--   minutes; Nova and Apex keep no limit on the number of packs. Every other value is v11's: Apex $1,099 / $10,990 /
--   1,750 minutes, rollover (minutes only, every plan, 40 / 120 / 350), Nova's single automations (D-69), the Custom
--   threshold (10 users and 4 locations or 3,000 minutes), the default spend caps $100 / $300 / $600.
--   v11 stays as written (catalog rows are never edited); only which version is current moves. With
--   sql/zella_pricing_versions.sql applied (it is, migration zella_max_b2_part3), v11 becomes "superseded" and v12
--   "published", based on v11, scope new_only (no price changes, so no price change notice is due); without it, only
--   is_current moves, as v11's own trigger allows.
-- Who sees the change: the add-on rules (zella_addons_check, sql/zella_business_addons.sql) read the current version,
--   so a Nova or Apex business may add any number of minute packs; Core is still refused above 2 packs or 500 pack
--   minutes (PACK_LIMIT). A business whose plan records catalog version v11 keeps its prices, which are the same.
--   The Plans page reads the current version and shows "Unlimited". The add-on purchase functions also read the current
--   version, so from the publish a Core or Nova business may choose ai_texting (at most one) whatever version its plan
--   records; Apex has it included and a Custom business gets it only through its Custom plan.
-- Version guard (DB-3): the current version must be v11, with exactly the rows this file was written against
--   (content md5 below), and no draft or scheduled version may exist; or v12 must already be current with exactly this
--   file's rows (a second run changes nothing, DB-2). Otherwise VERSION_MISMATCH and nothing changes.
-- Locks: read committed, then the schema change lock and the price list versions lock (the owner's draft and publish
--   functions take it), so no draft is made or published while this runs.
-- Verify: tests/pricing_v12/run.sh. Rollback: sql/rollback/zella_pricing_v12_rollback.sql (exact; refuses once anything
--   points at v12: a business's plan or add-on, a price change notice, or a later version).
-- Needs the owner's approval before it is applied to production (NN-4). Nothing here charges anyone or sends anything.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
select pg_advisory_xact_lock(hashtextextended('zella_pricing_versions', 0));

-- every catalog row of one version, without the version, in one stable text: the content the guard compares. Sorted
-- with collate "C" (byte order), the order the md5s below were computed in: the database's own collation sorts these
-- rows differently in production (ICU), which refused the file with VERSION_MISMATCH on 21 Dec 2026, nothing changed
create or replace function pg_temp.zella_pricing_v12_content(p_version text) returns text
language plpgsql as $$
declare t text; s text; r text := '';
begin
  foreach t in array array['pricing_plans', 'pricing_plan_limits', 'pricing_addons', 'pricing_addon_plans', 'pricing_overage',
                           'pricing_automation_packs', 'pricing_automation_pack_plans', 'pricing_automations'] loop
    execute format('select coalesce(string_agg((to_jsonb(x) - ''catalog_version'')::text, E''\n'' order by (to_jsonb(x) - ''catalog_version'')::text collate "C"), '''')
                      from public.%I x where x.catalog_version = $1', t) into s using p_version;
    r := r || t || E':\n' || s || E'\n';
  end loop;
  return r;
end $$;

do $$
declare
  v11_md5 constant text := 'a2a61f10326ca1eb7cccedab3cd3e2a8';
  v12_md5 constant text := 'bb5cbc99bd90e2d2087cb4ee18e838fb';
  cur text; t text; v_status boolean;
begin
  if to_regclass('public.pricing_catalog_versions') is null or to_regclass('public.pricing_plan_limits') is null
     or to_regclass('public.audit_logs') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_pricing_v11.sql first';
  end if;
  v_status := exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'pricing_catalog_versions' and column_name = 'status');
  select version into cur from public.pricing_catalog_versions where is_current;
  -- already applied: v12 current with exactly this file's rows
  if cur = 'v12' then
    if md5(pg_temp.zella_pricing_v12_content('v12')) <> v12_md5 then
      raise exception 'VERSION_MISMATCH: the current version v12 is not the one this file publishes';
    end if;
    raise notice 'zella_pricing_v12: v12 is already the current price list, nothing to do';
    return;
  end if;
  if cur is distinct from 'v11' then raise exception 'VERSION_MISMATCH: the current price list is %, not v11', coalesce(cur, 'none'); end if;
  if exists (select 1 from public.pricing_catalog_versions where version = 'v12') then
    raise exception 'VERSION_MISMATCH: a version v12 already exists and is not current';
  end if;
  if v_status then
    execute 'select exists (select 1 from public.pricing_catalog_versions where status in (''draft'', ''scheduled''))' into v_status;
    if v_status then raise exception 'VERSION_MISMATCH: a draft or scheduled price list exists; the owner publishes or discards it first'; end if;
    v_status := true;
  end if;
  if md5(pg_temp.zella_pricing_v12_content('v11')) <> v11_md5 then
    raise exception 'VERSION_MISMATCH: the v11 rows are not the ones this file was written against';
  end if;

  -- the new version, not current yet (with the lifecycle columns: a draft until it is published below)
  if v_status then
    execute $q$insert into public.pricing_catalog_versions (version, currency, is_current, status, based_on, note)
               values ('v12', 'USD', false, 'draft', 'v11', 'Owner decisions D-277, 9 Dec 2026: no monthly limit on pack minutes for Nova and Apex; D-313, 15 Dec 2026: two way AI texting add-on')$q$;
  else
    insert into public.pricing_catalog_versions (version, currency, is_current) values ('v12', 'USD', false);
  end if;
  -- every v11 row, unchanged, in foreign key order (as zella_pricing_copy does)
  foreach t in array array['pricing_plans', 'pricing_plan_limits', 'pricing_addons', 'pricing_addon_plans', 'pricing_overage',
                           'pricing_automation_packs', 'pricing_automation_pack_plans', 'pricing_automations'] loop
    execute format('insert into public.%1$I select (jsonb_populate_record(null::public.%1$I, to_jsonb(x) || jsonb_build_object(''catalog_version'', ''v12''))).*
                      from public.%1$I x where x.catalog_version = ''v11''
                       and not (%2$L = ''pricing_plan_limits'' and to_jsonb(x) ->> ''limit_key'' = ''pack_minutes_per_month_max''
                                and to_jsonb(x) ->> ''plan_code'' in (''plan_nova'', ''plan_apex''))', t, t);
  end loop;
  -- the one change: no monthly limit on pack minutes for Nova and Apex (D-277)
  insert into public.pricing_plan_limits (catalog_version, plan_code, limit_key, value, unlimited)
  values ('v12', 'plan_nova', 'pack_minutes_per_month_max', null, true), ('v12', 'plan_apex', 'pack_minutes_per_month_max', null, true);
  -- the new add-on: two way AI texting (D-313), after v11's last add-on
  insert into public.pricing_addons (catalog_version, addon_code, kind, name, sort_order, price_cents, billing, popular)
  select 'v12', 'ai_texting', 'service', 'Two way AI texting', max(sort_order) + 1, 1900, 'monthly', false
    from public.pricing_addons where catalog_version = 'v11';
  insert into public.pricing_addon_plans (catalog_version, addon_code, plan_code, availability, price_cents, max_quantity)
  values ('v12', 'ai_texting', 'plan_core', 'price', 1900, 1), ('v12', 'ai_texting', 'plan_nova', 'price', 1900, 1),
         ('v12', 'ai_texting', 'plan_apex', 'included', null, null), ('v12', 'ai_texting', 'plan_custom', 'contract', null, null);
  if md5(pg_temp.zella_pricing_v12_content('v12')) <> v12_md5 then
    raise exception 'VERSION_MISMATCH: v12 was not written as this file intends';
  end if;

  -- publish: v11 stops being current, v12 becomes current (the only change the catalog trigger allows on a version)
  if v_status then
    perform set_config('zella.pricing_lifecycle', 'on', true);
    execute $q$update public.pricing_catalog_versions set status = 'superseded', is_current = false, superseded_at = now() where version = 'v11'$q$;
    execute $q$update public.pricing_catalog_versions set status = 'published', is_current = true, published_at = now(), publish_scope = 'new_only' where version = 'v12'$q$;
    perform set_config('zella.pricing_lifecycle', '', true);
  else
    update public.pricing_catalog_versions set is_current = false where version = 'v11';
    update public.pricing_catalog_versions set is_current = true where version = 'v12';
  end if;
  insert into public.audit_logs (action, entity_type, old_data, new_data)
  values ('pricing.catalog_published', 'pricing_catalog', jsonb_build_object('current_version', 'v11'),
          jsonb_build_object('version', 'v12', 'based_on', 'v11', 'scope', 'new_only',
            'changes', jsonb_build_array(
              jsonb_build_object('plan', 'plan_nova', 'limit', 'pack_minutes_per_month_max', 'old', 1500, 'new', 'unlimited'),
              jsonb_build_object('plan', 'plan_apex', 'limit', 'pack_minutes_per_month_max', 'old', 3000, 'new', 'unlimited'),
              jsonb_build_object('addon', 'ai_texting', 'new', jsonb_build_object('price_cents', 1900, 'billing', 'monthly',
                'plan_core', 'price, at most 1', 'plan_nova', 'price, at most 1', 'plan_apex', 'included', 'plan_custom', 'contract'))),
            'sources', 'Owner decisions D-277, 9 Dec 2026 ("3,6 update it no limit"); D-313, 15 Dec 2026 (two way AI texting: "combine the price list")'));
end $$;
commit;
