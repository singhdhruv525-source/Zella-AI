-- Zella Voice: the auto reload monthly spending limit can't go above the plan's (owner decision PL4, 5 Dec 2026,
-- D-106; REQ-BIL-01, REQ-BIL-23, BIL-5, BIL-8, BIZ-7, DB-3, DB-5, DB-13, TEN-6, SEC-17, SEC-18).
-- WHY: docs/admin/PLAN_LIMITS_AUDIT.md (PR #280) section 4 row 4. zella_auto_reload_save (sql/zella_billing_allowances.sql)
-- accepted any monthly limit up to $100,000, with no link to the plan.
-- WHAT CHANGES:
--   zella_auto_reload_cap_max_for(business)  new, server only: { max_cents, source } for the business now.
--     override: the highest a Zella Voice owner set for this one business (auto_reload_cap_overrides);
--     plan: Core, Nova or Apex: the price list's default_spend_cap_cents (pricing_plan_limits: $100, $300, $600 in v11),
--       for the plan's own price list version when it records one, else the current version. The plan is the one in
--       effect as zella_plan_limits reads it: the version the current billing period started with (a downgrade lowers
--       the highest from the next billing date), else the latest saved;
--     platform: every other case (Custom, whose cap is in its contract, until an owner sets one; production's base and
--       pro; no plan; no price list): today's $100,000.
--   zella_auto_reload_cap_max(business)  new: the same for the business's active owner (the role that saves auto
--     reload); anyone else gets NOT_ALLOWED.
--   zella_auto_reload_save  refuses a limit above that with CAP_ABOVE_PLAN (detail: the maximum in cents), after the
--     checks it already had. It holds the business row (share) while it checks, so a change to the highest in flight
--     (zella_admin_set_auto_reload_cap_max locks that row for update) finishes first and is seen. Exact text replacement, md5 guarded, archived in zella_function_archive.
--   auto_reload_cap_overrides  new table (business_id, max_cap_cents, reason, set_by, set_at): row security on, no
--     grants; written only by zella_admin_set_auto_reload_cap_max.
--   zella_admin_set_auto_reload_cap_max(business, max_cents, reason)  new: either Zella Voice owner (D-80; before
--     sql/zella_platform_approvers.sql, platform role zella_owner), two step sign in, a reason; null clears it;
--     at most $100,000. One audit row (billing.auto_reload_cap_max_set, before, after, reason) in the same transaction.
-- DATA (DB-5, the owner's instruction): no saved limit is rewritten. A business whose saved limit is above its new
--   maximum keeps it as saved; the settings screen points it out and asks for a lower one, and its next save must be
--   within the maximum. Reloads only run once payments are live (they are off). Read only counts and the proposal for
--   those businesses: docs/admin/DEPLOY_ORDER.md ("Auto reload cap from the plan").
-- WHO CAN DO WHAT AFTER: the business's owner saves a limit up to the maximum and reads the maximum; only a Zella
--   Voice owner raises it for one business; nobody else reads or writes the overrides (TEN-6).
-- VERSION GUARD (DB-3): zella_auto_reload_save must be production's version (md5 a040212dda4efc1c3c3c2c8c73b0c51d) or
--   this file's; the new functions must be absent or exactly this file's. Otherwise VERSION_MISMATCH and nothing
--   changes. Safe to run twice (DB-2). Works before or after sql/zella_pricing_v11.sql.
-- LOCKS: the schema change lock and then the billing chain's (zella_billing_chain), in that order, the one order every
--   file that takes both uses (sql/rollback/validate.py --lock), so this file queues behind both families
--   (docs/admin/DEPLOY_ORDER.md).
-- VERIFY: select md5(pg_get_functiondef('public.zella_auto_reload_save(uuid,text,boolean,integer,text,bigint)'::regprocedure));
--   expected aa86e2cf3eb40d375c88bf1476d7199f.
-- TESTS: tests/auto_reload_cap_max/run.sh. ROLLBACK: sql/rollback/zella_auto_reload_cap_max_rollback.sql.
-- Needs the owner's approval before it is applied to production (NN-4). Deploy the web app with it or after it.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));

do $$
declare d text; n text;
  sig constant text := 'public.zella_auto_reload_save(uuid,text,boolean,integer,text,bigint)';
  old_text constant text := $o$    raise exception 'BAD_INPUT' using detail = 'monthly_cap';   -- the cap must allow at least one pack
  end if;
$o$;
  new_text constant text := $n$    raise exception 'BAD_INPUT' using detail = 'monthly_cap';   -- the cap must allow at least one pack
  end if;
  /* zella_auto_reload_cap_max (D-106): never above the plan's highest, or the one a Zella Voice owner set. The business
     row is held (share) first: a change to its highest (zella_admin_set_auto_reload_cap_max locks it for update) in
     flight finishes before the check reads it, and none starts until this save ends */
  perform 1 from public.businesses b where b.id = p_business_id for share;
  if p_monthly_cap_cents > (public.zella_auto_reload_cap_max_for(p_business_id) ->> 'max_cents')::bigint then
    raise exception 'CAP_ABOVE_PLAN' using detail = public.zella_auto_reload_cap_max_for(p_business_id) ->> 'max_cents';
  end if;
$n$;
begin
  if to_regclass('public.zella_function_archive') is null or to_regclass('public.auto_reload_settings') is null
     or to_regprocedure('public.zella_billing_plan_at(uuid,timestamptz)') is null
     or to_regprocedure('public.zella_billing_period_bounds(uuid,timestamptz)') is null
     or to_regprocedure('public.zella_billing_plan_current(uuid)') is null or to_regprocedure('public.zella_mfa_satisfied()') is null
     or to_regprocedure('public.zella_admin_role()') is null or to_regprocedure('public.zella_has_role(uuid,text[])') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  if md5(pg_get_functiondef(to_regprocedure('public.zella_auto_reload_cap_max(uuid)'))) <> '6a25882804d52cb550ff05cac9455702' then
    raise exception 'VERSION_MISMATCH: a different zella_auto_reload_cap_max already exists';
  end if;
  if md5(pg_get_functiondef(to_regprocedure('public.zella_auto_reload_cap_max_for(uuid)'))) <> '3ef46658c72e6c79c8af06528ae5b7a6' then
    raise exception 'VERSION_MISMATCH: a different zella_auto_reload_cap_max_for already exists';
  end if;
  if md5(pg_get_functiondef(to_regprocedure('public.zella_admin_set_auto_reload_cap_max(uuid,bigint,text)'))) <> '0838d7605cf1a5912adfb29a4524cd9e' then
    raise exception 'VERSION_MISMATCH: a different zella_admin_set_auto_reload_cap_max already exists';
  end if;
  d := pg_get_functiondef(sig::regprocedure);
  if md5(d) <> 'aa86e2cf3eb40d375c88bf1476d7199f' then
    n := replace(d, old_text, new_text);
    if md5(d) <> 'a040212dda4efc1c3c3c2c8c73b0c51d' or md5(n) <> 'aa86e2cf3eb40d375c88bf1476d7199f' then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', sig;
    end if;
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_auto_reload_cap_max', sig, d, md5(d)) on conflict (migration, signature) do nothing;
    execute n;   -- it calls zella_auto_reload_cap_max_for, created next in this transaction
  end if;
end $$;

create table if not exists public.auto_reload_cap_overrides (
  business_id uuid primary key references public.businesses (id) on delete cascade,
  max_cap_cents bigint not null check (max_cap_cents > 0 and max_cap_cents <= 10000000),
  reason text not null check (length(reason) between 3 and 500),
  set_by uuid not null,
  set_at timestamptz not null default now()
);
alter table public.auto_reload_cap_overrides enable row level security;
revoke all on public.auto_reload_cap_overrides from public, anon, authenticated;
grant select on public.auto_reload_cap_overrides to service_role;

-- the maximum for a business (internal: no access check; the save and the admin function use it)
create or replace function public.zella_auto_reload_cap_max_for(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_over bigint; p public.business_plans; v_cv text; v_lim bigint; bnd jsonb;
begin
  select o.max_cap_cents into v_over from public.auto_reload_cap_overrides o where o.business_id = p_business_id;
  if v_over is not null then return jsonb_build_object('max_cents', v_over, 'source', 'override'); end if;
  -- the plan in effect, as zella_plan_limits reads it: the version the current period started with (a downgrade
  -- applies from the next billing date); before the first period, the latest saved version
  bnd := public.zella_billing_period_bounds(p_business_id, now());
  p := case when bnd is not null then public.zella_billing_plan_at(p_business_id, (bnd ->> 'from')::timestamptz)
            else public.zella_billing_plan_current(p_business_id) end;
  if p.tier in ('core', 'nova', 'apex') and to_regclass('public.pricing_plan_limits') is not null then
    -- the plan's own price list version when it records one (a later file adds the column), else the current one
    v_cv := coalesce(to_jsonb(p) ->> 'catalog_version', (select c.version from public.pricing_catalog_versions c where c.is_current));
    select l.value into v_lim from public.pricing_plan_limits l
     where l.catalog_version = v_cv and l.plan_code = 'plan_' || p.tier and l.limit_key = 'default_spend_cap_cents' and not l.unlimited;
    if v_lim is not null then return jsonb_build_object('max_cents', v_lim, 'source', 'plan'); end if;
  end if;
  return jsonb_build_object('max_cents', 10000000, 'source', 'platform');   -- today's highest, unchanged
end $$;
revoke execute on function public.zella_auto_reload_cap_max_for(uuid) from public, anon, authenticated;
grant execute on function public.zella_auto_reload_cap_max_for(uuid) to service_role;

-- the same for the app: the business's active owner only (the role that saves auto reload)
create or replace function public.zella_auto_reload_cap_max(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null or not public.zella_has_role(p_business_id, array['owner']) then raise exception 'NOT_ALLOWED'; end if;
  return public.zella_auto_reload_cap_max_for(p_business_id);
end $$;
revoke execute on function public.zella_auto_reload_cap_max(uuid) from public, anon;
grant execute on function public.zella_auto_reload_cap_max(uuid) to authenticated, service_role;

create or replace function public.zella_admin_set_auto_reload_cap_max(p_business_id uuid, p_max_cents bigint, p_reason text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_owner boolean; v_old bigint; v_reason text := btrim(coalesce(p_reason, ''));
begin
  if v_uid is null then raise exception 'NOT_ALLOWED'; end if;
  -- either of the two Zella Voice owners (D-80) once sql/zella_platform_approvers.sql is applied, else role zella_owner
  if to_regprocedure('public.zella_platform_approver_kind(uuid)') is not null then
    execute 'select public.zella_platform_approver_kind($1) in (''owner'', ''partner'')' into v_owner using v_uid;
  else
    v_owner := public.zella_admin_role() = 'zella_owner';
  end if;
  if not coalesce(v_owner, false) then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if p_max_cents is not null and (p_max_cents < 1 or p_max_cents > 10000000) then raise exception 'BAD_INPUT' using detail = 'max_cents'; end if;
  if length(v_reason) < 3 or length(v_reason) > 500 then raise exception 'REASON_REQUIRED'; end if;
  perform 1 from public.businesses b where b.id = p_business_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  select o.max_cap_cents into v_old from public.auto_reload_cap_overrides o where o.business_id = p_business_id;
  if p_max_cents is null then
    delete from public.auto_reload_cap_overrides where business_id = p_business_id;
  else
    insert into public.auto_reload_cap_overrides (business_id, max_cap_cents, reason, set_by, set_at)
    values (p_business_id, p_max_cents, v_reason, v_uid, now())
    on conflict (business_id) do update set max_cap_cents = excluded.max_cap_cents, reason = excluded.reason, set_by = excluded.set_by, set_at = now();
  end if;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (p_business_id, v_uid, 'billing.auto_reload_cap_max_set', 'business', p_business_id,
          jsonb_build_object('max_cents', v_old), jsonb_build_object('max_cents', p_max_cents, 'reason', v_reason));
  return jsonb_build_object('result', 'saved') || public.zella_auto_reload_cap_max_for(p_business_id);
end $$;
revoke execute on function public.zella_admin_set_auto_reload_cap_max(uuid, bigint, text) from public, anon;
grant execute on function public.zella_admin_set_auto_reload_cap_max(uuid, bigint, text) to authenticated, service_role;
commit;
