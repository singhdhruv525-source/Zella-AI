-- Zella Voice: what each plan sets for the later Create Business steps (the Plan and pricing step, now step 2; owner,
-- 15 Dec 2026: "plan step should come at very first bcz there are phone number locsation everything is according to
-- the plan"; the mock-up create-plan approved: "yes i apprrove the plan and pricing mockups").
--   zella_plan_step_next_steps (new, read only): for each plan of the current price list, from the price list only:
--     phone numbers included and an extra number's price, locations included and an extra location's price or that it
--     isn't offered, users (null, with users_unlimited, when unlimited; null without it when the price list has no users
--     limit: CodeAnt on #848) and an extra user's price (each extra with the most a business may add,
--     null when none is stated), AI voices, calls at once, automation runs (null, with automation_runs_unlimited, when
--     unlimited), call recordings (included and kept how long, a price, or not offered) and every automation pack
--     (included, an add on and its price, for the business's own industry, or not available). Nothing is typed in;
--     nothing is changed.
-- Who can call it: a signed in Zella Voice admin with billing.view, as zella_admin_plan_get (NOT_ALLOWED otherwise).
-- A new function only: if one of this name exists and isn't this file's, VERSION_MISMATCH. Safe to run twice. Read
-- committed, under the zella_schema_change lock. Needs the owner's approval (NN-4). Verify:
-- tests/plan_step_next_steps/run.sh. Rollback: sql/rollback/zella_plan_step_next_steps_rollback.sql (exact).
begin;
set local client_min_messages = warning;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';

do $$
declare t text;
begin
  foreach t in array array['public.pricing_catalog_versions', 'public.pricing_plans', 'public.pricing_plan_limits', 'public.pricing_addon_plans',
                           'public.pricing_automation_packs', 'public.pricing_automation_pack_plans'] loop
    if to_regclass(t) is null then raise exception 'VERSION_MISMATCH: % is missing', t; end if;
  end loop;
  if to_regprocedure('public.zella_admin_can(text)') is null then raise exception 'VERSION_MISMATCH: zella_admin_can(text) is missing'; end if;
  if to_regprocedure('public.zella_plan_step_next_steps()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_plan_step_next_steps()'))) <> 'a6547973f8cb40b29a2d2c469a2a6e77' then
    raise exception 'VERSION_MISMATCH: zella_plan_step_next_steps() exists and is not this file''s';
  end if;
end $$;

CREATE OR REPLACE FUNCTION public.zella_plan_step_next_steps()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text;
begin
  if auth.uid() is null or not public.zella_admin_can('billing.view') then raise exception 'NOT_ALLOWED'; end if;
  select c.version into v from public.pricing_catalog_versions c where c.is_current limit 1;
  if v is null then return jsonb_build_object('catalog_version', null, 'plans', '{}'::jsonb); end if;
  return jsonb_build_object('catalog_version', v, 'plans', coalesce((
    select jsonb_object_agg(p.tier, jsonb_build_object(
      'phone_numbers', lim.phone_numbers, 'locations', lim.locations, 'users', lim.users, 'ai_voices', lim.ai_voices,
      'concurrent_calls', lim.concurrent_calls, 'automation_runs', lim.automation_runs, 'automation_runs_unlimited', lim.runs_unlimited,
      'users_unlimited', lim.users_unlimited,
      'extra_phone_number', ad.number_, 'extra_location', ad.location_, 'extra_user', ad.user_,
      'recordings', jsonb_build_object('availability', ad.rec ->> 'availability', 'price_cents', ad.rec -> 'price_cents', 'retention_days', lim.retention),
      'packs', coalesce((
        select jsonb_agg(jsonb_build_object('code', k.pack_code, 'name', k.name, 'inclusion', kp.inclusion,
                 'price_cents', (select ap.price_cents from public.pricing_addon_plans ap
                                  where ap.catalog_version = v and ap.addon_code = k.addon_code and ap.plan_code = p.plan_code
                                    and kp.inclusion in ('add_on', 'if_own_industry')))
               order by k.sort_order, k.pack_code)
        from public.pricing_automation_packs k
        left join public.pricing_automation_pack_plans kp on kp.catalog_version = v and kp.pack_code = k.pack_code and kp.plan_code = p.plan_code   -- a pack with no row for a plan is listed, with no inclusion (CodeAnt on #848)
        where k.catalog_version = v), '[]'::jsonb)))
    from public.pricing_plans p
    cross join lateral (
      select max(case when l.limit_key = 'phone_numbers_included' then l.value end) as phone_numbers,
             max(case when l.limit_key = 'locations_included' then l.value end) as locations,
             max(case when l.limit_key = 'users' and not l.unlimited then l.value end) as users,
             max(case when l.limit_key = 'ai_voices' then l.value end) as ai_voices,
             max(case when l.limit_key = 'concurrent_calls' then l.value end) as concurrent_calls,
             max(case when l.limit_key = 'automation_runs' and not l.unlimited then l.value end) as automation_runs,
             coalesce(bool_or(l.limit_key = 'automation_runs' and l.unlimited), false) as runs_unlimited,
             coalesce(bool_or(l.limit_key = 'users' and l.unlimited), false) as users_unlimited,
             max(case when l.limit_key = 'recording_retention_days' then l.value end) as retention
      from public.pricing_plan_limits l where l.catalog_version = v and l.plan_code = p.plan_code) lim
    cross join lateral (
      select max(case when a.addon_code = 'extra_phone_number' then jsonb_build_object('availability', a.availability, 'price_cents', a.price_cents, 'max_quantity', a.max_quantity)::text end)::jsonb as number_,
             max(case when a.addon_code = 'extra_location' then jsonb_build_object('availability', a.availability, 'price_cents', a.price_cents, 'max_quantity', a.max_quantity)::text end)::jsonb as location_,
             max(case when a.addon_code = 'extra_user' then jsonb_build_object('availability', a.availability, 'price_cents', a.price_cents, 'max_quantity', a.max_quantity)::text end)::jsonb as user_,
             max(case when a.addon_code = 'call_recordings' then jsonb_build_object('availability', a.availability, 'price_cents', a.price_cents)::text end)::jsonb as rec
      from public.pricing_addon_plans a where a.catalog_version = v and a.plan_code = p.plan_code) ad
    where p.catalog_version = v), '{}'::jsonb));
end $function$;
revoke all on function public.zella_plan_step_next_steps() from public, anon;
grant execute on function public.zella_plan_step_next_steps() to authenticated, service_role;

do $$ begin
  if md5(pg_get_functiondef(to_regprocedure('public.zella_plan_step_next_steps()'))) <> 'a6547973f8cb40b29a2d2c469a2a6e77' then
    raise exception 'VERSION_MISMATCH: zella_plan_step_next_steps() is not this file''s after applying it';
  end if;
end $$;
commit;
