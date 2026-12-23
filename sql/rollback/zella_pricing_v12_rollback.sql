-- Exact rollback of sql/zella_pricing_v12.sql (owner decisions D-277 and D-313): v11 becomes the current price list
-- again, exactly as it was before (with sql/zella_pricing_versions.sql: status published, not superseded), and every v12
-- row (the ai_texting add-on rows included) and the v12 version row are removed. The catalog is platform configuration the migration wrote, so it goes with it.
-- Refuses, changing nothing:
--   ROLLBACK_DRIFT    v12's rows are not the migration's, or v11's rows changed
--   ROLLBACK_BLOCKED  something points at v12: a business's plan (business_plans.catalog_version), a business's add-on
--                     (business_addons.catalog_version; a chosen ai_texting add-on too), a price change notice, or a later version based on it or made
--                     after it, or v12 is no longer the current version. That is customer data or the owner's own price
--                     list work, and a rollback never deletes it (DB-4). The owner decides first.
-- Audit rows are never removed: the rollback adds a pricing.catalog_withdrawn row. The catalog trigger refuses every
-- delete, so it is switched off for the deletes and back on in the same transaction (an exclusive lock on each table,
-- so nothing else writes them meanwhile; taken NOWAIT and retried for up to 10 s, LOCK_BUSY, so it never deadlocks a
-- plan or add-on write). Safe to run twice. Run it with sql/rollback/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
select pg_advisory_xact_lock(hashtextextended('zella_pricing_versions', 0));

-- the file's own content text, sorted with collate "C" as there (production's own collation sorts the rows differently)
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
  tabs constant text[] := array['pricing_automations', 'pricing_automation_pack_plans', 'pricing_automation_packs', 'pricing_overage',
                                'pricing_addon_plans', 'pricing_addons', 'pricing_plan_limits', 'pricing_plans', 'pricing_catalog_versions'];
  t text; v_status boolean; v_used boolean; i integer := 0;
begin
  -- two steps: PostgreSQL resolves the whole condition before it runs, so a missing table would fail the subquery
  if to_regclass('public.pricing_catalog_versions') is null then
    raise notice 'zella_pricing_v12: already rolled back, nothing to do';
    return;
  end if;
  if not exists (select 1 from public.pricing_catalog_versions where version = 'v12') then
    raise notice 'zella_pricing_v12: already rolled back, nothing to do';
    return;
  end if;
  -- nothing may start pointing at v12 or edit the catalog between the checks and the deletes. Every lock is taken
  -- NOWAIT, all of them again after a short pause when one is busy: a plan or add-on write holds its own table and then
  -- needs the catalog for its foreign key, so waiting here while holding the catalog would deadlock it (CodeAnt on
  -- #758). After 10 s it stops (LOCK_BUSY) and nothing changes.
  loop
    begin
      foreach t in array tabs loop execute format('lock table public.%I in access exclusive mode nowait', t); end loop;
      if to_regclass('public.business_plans') is not null then lock table public.business_plans in exclusive mode nowait; end if;
      if to_regclass('public.business_addons') is not null then lock table public.business_addons in exclusive mode nowait; end if;
      if to_regclass('public.price_change_notices') is not null then lock table public.price_change_notices in exclusive mode nowait; end if;
      exit;
    exception when lock_not_available then
      i := i + 1;
      if i >= 100 then
        raise exception 'LOCK_BUSY: the price list or the plans and add-ons that point at it stayed in use for 10 seconds. Nothing was changed; run this file again.';
      end if;
      perform pg_sleep(0.1);
    end;
  end loop;

  v_status := exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'pricing_catalog_versions' and column_name = 'status');
  if not exists (select 1 from public.pricing_catalog_versions where version = 'v12' and is_current) then
    raise exception 'ROLLBACK_BLOCKED: v12 is no longer the current price list';
  end if;
  if exists (select 1 from public.pricing_catalog_versions where version <> all (array['v11', 'v12'])
              and substr(version, 2)::int > 12) then
    raise exception 'ROLLBACK_BLOCKED: a later price list version exists';
  end if;
  if v_status then
    execute $q$select exists (select 1 from public.pricing_catalog_versions where based_on = 'v12')$q$ into v_used;
    if v_used then raise exception 'ROLLBACK_BLOCKED: a version is based on v12'; end if;
  end if;
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'business_plans' and column_name = 'catalog_version') then
    execute $q$select exists (select 1 from public.business_plans where catalog_version = 'v12')$q$ into v_used;
    if v_used then raise exception 'ROLLBACK_BLOCKED: a business has a plan saved on v12'; end if;
  end if;
  if to_regclass('public.business_addons') is not null then
    execute $q$select exists (select 1 from public.business_addons where catalog_version = 'v12')$q$ into v_used;
    if v_used then raise exception 'ROLLBACK_BLOCKED: a business has an add-on chosen on v12'; end if;
  end if;
  if to_regclass('public.price_change_notices') is not null then
    execute $q$select exists (select 1 from public.price_change_notices where to_version = 'v12' or from_version = 'v12')$q$ into v_used;
    if v_used then raise exception 'ROLLBACK_BLOCKED: a price change notice names v12'; end if;
  end if;
  if md5(pg_temp.zella_pricing_v12_content('v12')) <> v12_md5 then raise exception 'ROLLBACK_DRIFT: the v12 rows are not the migration''s'; end if;
  if md5(pg_temp.zella_pricing_v12_content('v11')) <> v11_md5 then raise exception 'ROLLBACK_DRIFT: the v11 rows have changed'; end if;

  foreach t in array tabs loop execute format('alter table public.%I disable trigger zella_pricing_immutable', t); end loop;
  foreach t in array tabs loop
    if t <> 'pricing_catalog_versions' then execute format('delete from public.%I where catalog_version = ''v12''', t); end if;
  end loop;
  delete from public.pricing_catalog_versions where version = 'v12';
  if v_status then
    execute $q$update public.pricing_catalog_versions set status = 'published', is_current = true, superseded_at = null where version = 'v11'$q$;
  else
    update public.pricing_catalog_versions set is_current = true where version = 'v11';
  end if;
  foreach t in array tabs loop execute format('alter table public.%I enable trigger zella_pricing_immutable', t); end loop;
  insert into public.audit_logs (action, entity_type, old_data, new_data)
  values ('pricing.catalog_withdrawn', 'pricing_catalog', jsonb_build_object('current_version', 'v12'),
          jsonb_build_object('version', 'v12', 'current_version', 'v11', 'by', 'sql/rollback/zella_pricing_v12_rollback.sql'));
end $$;
commit;
