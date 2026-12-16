-- Zella Voice: the business owner raises their own monthly spend cap, with no maximum (owner decision D-277, 9 Dec 2026,
-- "Owner raises, no maximum"; item 6 of the plan limits comparison. Supersedes D-106 for the spend cap. REQ-BIL-01,
-- REQ-BIL-23, REQ-BIL-32, BIL-5, BIL-8, TEN-1, TEN-5, TEN-9, DB-3, DB-5, DB-13, SEC-17).
-- WHY: sql/zella_auto_reload_cap_max.sql (D-106, applied 8 Dec 2026) made the plan's default spend cap (the price list's
--   default_spend_cap_cents: $100 Core, $300 Nova, $600 Apex) the highest monthly limit a business may save for auto
--   reload, which only a Zella Voice owner could raise for one business, and never above $100,000 (the platform
--   maximum, also hard-coded in zella_auto_reload_save). The owner decided the business owner raises it, with no
--   maximum. The plan's default stays the starting value.
-- WHAT CHANGES:
--   zella_owner_spend_cap_set(business, cap_cents)  new: the business's ACTIVE OWNER only (role owner; admin, manager,
--     staff and viewer are refused NOT_ALLOWED; another business's owner too), in a session that meets the two step
--     sign in rule (zella_onboarding_authorize, checked again once it holds the business's row, so a suspension or an
--     owner change that commits while it waits counts), on a business that isn't canceled or suspended (a business paused for a failed payment, suspension
--     reason 'Payment overdue', is allowed and stays paused: owner, 16 Dec 2026). Any whole number of
--     cents from 0 up, no maximum. Saved as the business's spend cap (auto_reload_cap_overrides, set_by_kind
--     business_owner). Auto reload limits saved above a lower cap come down to it (a cap of 0 switches auto reload
--     off), so the cap the owner sets is the one that applies. One audit row, billing.spend_cap_set, in the same
--     transaction: who (user_id), the old value and its source, the new value, the plan's default, and any auto reload
--     limit it lowered. Saving the value already set changes nothing (result unchanged, no audit row), unless an auto
--     reload limit is above it (a Zella Voice owner's lower cap leaves limits as saved): then they come down to it.
--   zella_auto_reload_cap_max_for(business)  replaced (archived): { max_cents, source, plan_default_cents }; source
--     owner (the business owner set it), override (a Zella Voice owner set it), plan (the price list's default), or none
--     (no plan default: Custom, the old base and pro plans, no plan) with max_cents null: no maximum. The $100,000
--     platform maximum is gone.
--   zella_admin_set_auto_reload_cap_max  replaced (archived): a Zella Voice owner keeps exactly the ability they had
--     (two step sign in, a reason, audited), now any amount from 0 up; their value is recorded as set_by_kind zella_voice.
--   zella_auto_reload_save  one exact text change (archived): the hard-coded $100,000 is removed. The check against the
--     spend cap (CAP_ABOVE_PLAN) stays, and passes when there is no maximum.
--   auto_reload_cap_overrides  the column set_by_kind (zella_voice or business_owner, default zella_voice, so every row
--     saved before stays a Zella Voice owner's); the check on max_cap_cents is 0 or more (was 1 to 10,000,000).
--   business_usage_preferences  the check on spend_limit_cents (the pay as you go and auto top up monthly limit the
--     owner already sets) is 0 or more (was 0 to 100,000,000, a $1,000,000 platform maximum).
-- NOT CHANGED: zella_auto_reload_cap_max(business) (the owner's read; staff and viewers still get NOT_ALLOWED, TEN-9),
--   zella_save_usage_preferences (owner only), the reload itself (zella_billing_maybe_reload counts against each saved
--   auto reload limit), the plan defaults in the price list. The auto reload cap maximum is not a separate concept: it
--   IS the spend cap maximum D-106 made (it reads default_spend_cap_cents), so it is the one changed here.
-- DATA (DB-5): no saved value is rewritten by this file. Only the owner's own later save lowers their auto reload limits.
-- WHO CAN DO WHAT AFTER: the business's active owner reads and sets the spend cap (any amount from 0); a Zella Voice
--   owner still sets it for one business; nobody else reads or writes it (TEN-5, TEN-9).
-- VERSION GUARD (DB-3): each replaced function must be production's version (md5 below, applied 8 Dec 2026 by
--   sql/zella_auto_reload_cap_max.sql) or this file's; the new function absent or this file's; the two checks
--   production's or this file's. Otherwise VERSION_MISMATCH and nothing changes. Safe to run twice (DB-2).
-- LOCKS: read committed, then the billing chain's (zella_billing_chain) and the schema change lock, in that order, as
--   sql/zella_auto_reload_cap_max.sql takes them.
-- TESTS: tests/spend_cap_owner/run.sh. ROLLBACK: sql/rollback/zella_spend_cap_owner_rollback.sql (exact; refuses while
--   a business owner's cap, or a value outside the old bounds, is saved).
-- Needs the owner's approval before it is applied to production (NN-4). Deploy the web app with it or after it.
-- Nothing here charges anyone: reloads and pay as you go need payments, which are off.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare d text; n text; s text;
  save_sig constant text := 'public.zella_auto_reload_save(uuid,text,boolean,integer,text,bigint)';
  old_text constant text := $o$  if p_monthly_cap_cents is null or p_monthly_cap_cents < c.price_cents or p_monthly_cap_cents > 10000000 then$o$;
  new_text constant text := $n$  if p_monthly_cap_cents is null or p_monthly_cap_cents < c.price_cents then   /* zella_spend_cap_owner (D-277): no platform maximum */$n$;
  -- signature: [production's md5, this file's md5]
  replaced constant jsonb := '{
    "public.zella_auto_reload_cap_max_for(uuid)": ["3ef46658c72e6c79c8af06528ae5b7a6", "b12a7dc103b7a8f1b3ddadee63fc0b72"],
    "public.zella_admin_set_auto_reload_cap_max(uuid,bigint,text)": ["0838d7605cf1a5912adfb29a4524cd9e", "845045de6d1d91f54dcf8c90e5cc71b4"]
  }';
  v_cap_check text; v_pref_check text;
begin
  if to_regclass('public.zella_function_archive') is null or to_regclass('public.auto_reload_cap_overrides') is null
     or to_regclass('public.auto_reload_settings') is null or to_regclass('public.business_usage_preferences') is null
     or to_regprocedure('public.zella_auto_reload_cap_max(uuid)') is null
     or to_regprocedure('public.zella_onboarding_authorize(uuid,boolean,boolean)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing (apply sql/zella_auto_reload_cap_max.sql first)';
  end if;
  if md5(pg_get_functiondef('public.zella_auto_reload_cap_max(uuid)'::regprocedure)) <> '6a25882804d52cb550ff05cac9455702' then
    raise exception 'VERSION_MISMATCH: zella_auto_reload_cap_max is not the version this file was written against';
  end if;
  if md5(pg_get_functiondef('public.zella_onboarding_authorize(uuid,boolean,boolean)'::regprocedure)) <> '131fcdd02bb663785d5e73d3d6444ab0' then
    raise exception 'VERSION_MISMATCH: zella_onboarding_authorize is not the version this file was written against';
  end if;
  if to_regprocedure('public.zella_owner_spend_cap_set(uuid,bigint)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_owner_spend_cap_set(uuid,bigint)'))) <> '736ab045c2c88e05208c88b56bee36e7' then
    raise exception 'VERSION_MISMATCH: a different zella_owner_spend_cap_set already exists';
  end if;
  for s in select jsonb_object_keys(replaced) loop
    if md5(pg_get_functiondef(s::regprocedure)) not in (replaced -> s ->> 0, replaced -> s ->> 1) then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', s;
    end if;
  end loop;
  select pg_get_constraintdef(oid) into v_cap_check from pg_constraint
   where conrelid = 'public.auto_reload_cap_overrides'::regclass and conname = 'auto_reload_cap_overrides_max_cap_cents_check';
  if v_cap_check is distinct from 'CHECK (((max_cap_cents > 0) AND (max_cap_cents <= 10000000)))' and v_cap_check is distinct from 'CHECK ((max_cap_cents >= 0))' then
    raise exception 'VERSION_MISMATCH: auto_reload_cap_overrides has a check this file was not written for (%)', v_cap_check;
  end if;
  select pg_get_constraintdef(oid) into v_pref_check from pg_constraint
   where conrelid = 'public.business_usage_preferences'::regclass and conname = 'business_usage_preferences_spend_limit_cents_check';
  if v_pref_check is distinct from 'CHECK (((spend_limit_cents IS NULL) OR ((spend_limit_cents >= 0) AND (spend_limit_cents <= 100000000))))'
     and v_pref_check is distinct from 'CHECK (((spend_limit_cents IS NULL) OR (spend_limit_cents >= 0)))' then
    raise exception 'VERSION_MISMATCH: business_usage_preferences has a check this file was not written for (%)', v_pref_check;
  end if;
  -- zella_auto_reload_save: production's version, or already this file's
  d := pg_get_functiondef(save_sig::regprocedure);
  if md5(d) <> '0f6f20c84de62c4cce4d385e3550fd91' then
    n := replace(d, old_text, new_text);
    if md5(d) <> 'aa86e2cf3eb40d375c88bf1476d7199f' or md5(n) <> '0f6f20c84de62c4cce4d385e3550fd91' then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', save_sig;
    end if;
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_spend_cap_owner', save_sig, d, md5(d)) on conflict (migration, signature) do nothing;
    execute n;
  end if;
  -- the two replaced whole below: archive production's version first
  for s in select jsonb_object_keys(replaced) loop
    d := pg_get_functiondef(s::regprocedure);
    if md5(d) = replaced -> s ->> 0 then
      insert into public.zella_function_archive (migration, signature, definition, definition_md5)
      values ('zella_spend_cap_owner', s, d, md5(d)) on conflict (migration, signature) do nothing;
    end if;
  end loop;
end $$;

-- who set the cap: a Zella Voice owner (every row saved before this file) or the business owner
alter table public.auto_reload_cap_overrides add column if not exists set_by_kind text not null default 'zella_voice';
do $$ begin
  if not exists (select 1 from pg_constraint where conrelid = 'public.auto_reload_cap_overrides'::regclass and conname = 'auto_reload_cap_overrides_set_by_kind_check') then
    alter table public.auto_reload_cap_overrides add constraint auto_reload_cap_overrides_set_by_kind_check check (set_by_kind in ('zella_voice', 'business_owner'));
  end if;
  -- no platform maximum (D-277): 0 or more
  if (select pg_get_constraintdef(oid) from pg_constraint where conrelid = 'public.auto_reload_cap_overrides'::regclass
        and conname = 'auto_reload_cap_overrides_max_cap_cents_check') <> 'CHECK ((max_cap_cents >= 0))' then
    alter table public.auto_reload_cap_overrides drop constraint auto_reload_cap_overrides_max_cap_cents_check;
    alter table public.auto_reload_cap_overrides add constraint auto_reload_cap_overrides_max_cap_cents_check check (max_cap_cents >= 0);
  end if;
  if (select pg_get_constraintdef(oid) from pg_constraint where conrelid = 'public.business_usage_preferences'::regclass
        and conname = 'business_usage_preferences_spend_limit_cents_check') <> 'CHECK (((spend_limit_cents IS NULL) OR (spend_limit_cents >= 0)))' then
    alter table public.business_usage_preferences drop constraint business_usage_preferences_spend_limit_cents_check;
    alter table public.business_usage_preferences add constraint business_usage_preferences_spend_limit_cents_check check (spend_limit_cents is null or spend_limit_cents >= 0);
  end if;
end $$;

-- the spend cap for a business (internal: no access check; the save, the owner's and the admin's functions use it)
create or replace function public.zella_auto_reload_cap_max_for(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare o public.auto_reload_cap_overrides; p public.business_plans; v_cv text; v_lim bigint; bnd jsonb;
begin
  -- the plan in effect, as zella_plan_limits reads it: the version the current period started with (a downgrade
  -- applies from the next billing date); before the first period, the latest saved version
  bnd := public.zella_billing_period_bounds(p_business_id, now());
  p := case when bnd is not null then public.zella_billing_plan_at(p_business_id, (bnd ->> 'from')::timestamptz)
            else public.zella_billing_plan_current(p_business_id) end;
  if p.tier in ('core', 'nova', 'apex') and to_regclass('public.pricing_plan_limits') is not null then
    -- the plan's own price list version when it records one, else the current one
    v_cv := coalesce(to_jsonb(p) ->> 'catalog_version', (select c.version from public.pricing_catalog_versions c where c.is_current));
    select l.value into v_lim from public.pricing_plan_limits l
     where l.catalog_version = v_cv and l.plan_code = 'plan_' || p.tier and l.limit_key = 'default_spend_cap_cents' and not l.unlimited;
  end if;
  select * into o from public.auto_reload_cap_overrides x where x.business_id = p_business_id;
  if o.business_id is not null then
    return jsonb_build_object('max_cents', o.max_cap_cents, 'source', case when o.set_by_kind = 'business_owner' then 'owner' else 'override' end,
                              'plan_default_cents', v_lim);
  end if;
  if v_lim is not null then return jsonb_build_object('max_cents', v_lim, 'source', 'plan', 'plan_default_cents', v_lim); end if;
  -- no plan default (Custom, whose cap is in its contract; the old base and pro plans; no plan): no maximum (D-277)
  return jsonb_build_object('max_cents', null, 'source', 'none', 'plan_default_cents', null);
end $$;
revoke execute on function public.zella_auto_reload_cap_max_for(uuid) from public, anon, authenticated;
grant execute on function public.zella_auto_reload_cap_max_for(uuid) to service_role;

-- a Zella Voice owner keeps their ability (D-80, D-106), with no maximum now (D-277)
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
  if p_max_cents is not null and p_max_cents < 0 then raise exception 'BAD_INPUT' using detail = 'max_cents'; end if;
  if length(v_reason) < 3 or length(v_reason) > 500 then raise exception 'REASON_REQUIRED'; end if;
  perform 1 from public.businesses b where b.id = p_business_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  select o.max_cap_cents into v_old from public.auto_reload_cap_overrides o where o.business_id = p_business_id;
  if p_max_cents is null then
    delete from public.auto_reload_cap_overrides where business_id = p_business_id;
  else
    insert into public.auto_reload_cap_overrides (business_id, max_cap_cents, reason, set_by, set_at, set_by_kind)
    values (p_business_id, p_max_cents, v_reason, v_uid, now(), 'zella_voice')
    on conflict (business_id) do update set max_cap_cents = excluded.max_cap_cents, reason = excluded.reason, set_by = excluded.set_by,
      set_at = now(), set_by_kind = excluded.set_by_kind;
  end if;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (p_business_id, v_uid, 'billing.auto_reload_cap_max_set', 'business', p_business_id,
          jsonb_build_object('max_cents', v_old), jsonb_build_object('max_cents', p_max_cents, 'reason', v_reason));
  return jsonb_build_object('result', 'saved') || public.zella_auto_reload_cap_max_for(p_business_id);
end $$;
revoke execute on function public.zella_admin_set_auto_reload_cap_max(uuid, bigint, text) from public, anon;
grant execute on function public.zella_admin_set_auto_reload_cap_max(uuid, bigint, text) to authenticated, service_role;

-- the business owner sets their own monthly spend cap, any amount from 0, no maximum (D-277). Codes: NOT_SIGNED_IN,
-- NOT_ALLOWED (not this business's active owner), MFA_REQUIRED, BUSINESS_NOT_AVAILABLE (canceled, or suspended for a reason other than a failed payment), BAD_INPUT
create or replace function public.zella_owner_spend_cap_set(p_business_id uuid, p_cap_cents bigint) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_old jsonb; v_set boolean; v_lowered jsonb;
begin
  -- the active owner of THIS business; the business's state is checked below, not here: a business paused for a failed
  -- payment still has its cap changed by its owner (owner, 16 Dec 2026)
  perform public.zella_onboarding_authorize(p_business_id, false, false);
  if p_cap_cents is null or p_cap_cents < 0 then raise exception 'BAD_INPUT' using detail = 'cap_cents'; end if;
  -- one change at a time per business: the auto reload save holds this row (share) while it checks the cap, and a
  -- Zella Voice owner's change locks it the same way
  perform 1 from public.businesses b where b.id = p_business_id for update;
  -- checked again under the lock: a suspension, cancellation or owner change that committed while this waited counts
  perform public.zella_onboarding_authorize(p_business_id, false, false);
  -- canceled, or suspended for any reason but a failed payment: refused. Paused for a failed payment ('Payment overdue',
  -- the overdue sweep's words): allowed, and the business stays paused; only the payment going through restarts it
  if exists (select 1 from public.businesses b where b.id = p_business_id
              and (b.cancelled_at is not null or (b.suspended_at is not null and b.suspension_reason is distinct from 'Payment overdue'))) then
    raise exception 'BUSINESS_NOT_AVAILABLE';
  end if;
  v_old := public.zella_auto_reload_cap_max_for(p_business_id);
  v_set := exists (select 1 from public.auto_reload_cap_overrides o where o.business_id = p_business_id);
  -- unchanged only when no auto reload limit is above it: a Zella Voice owner's lower cap leaves limits as they were
  -- saved, so saving that same cap here still brings them down (CodeAnt on #758)
  if v_set and (v_old ->> 'max_cents')::bigint = p_cap_cents
     and not exists (select 1 from public.auto_reload_settings a
                      where a.business_id = p_business_id and (a.monthly_cap_cents > p_cap_cents or (a.enabled and p_cap_cents < greatest(coalesce((select c.price_cents from public.billing_pack_catalog c where c.code = a.pack_code), 0), 1)))) then
    return jsonb_build_object('result', 'unchanged', 'auto_reload_lowered', '[]'::jsonb) || v_old;
  end if;
  insert into public.auto_reload_cap_overrides (business_id, max_cap_cents, reason, set_by, set_at, set_by_kind)
  values (p_business_id, p_cap_cents, 'Set by the business owner in Billing settings', v_uid, now(), 'business_owner')
  on conflict (business_id) do update set max_cap_cents = excluded.max_cap_cents, reason = excluded.reason, set_by = excluded.set_by,
    set_at = now(), set_by_kind = excluded.set_by_kind;
  -- auto reload limits above the new cap come down to it; a cap of 0, or one below the price of the pack auto reload
  -- buys, switches that auto reload off (it could never buy the pack; CodeAnt on #758; the limit itself must stay above
  -- 0), so nothing is bought automatically above what the owner just set
  select coalesce(jsonb_agg(jsonb_build_object('resource', a.resource, 'old_cents', a.monthly_cap_cents, 'new_cents', case when p_cap_cents > 0 then p_cap_cents else a.monthly_cap_cents end,
                                               'enabled', a.enabled and p_cap_cents >= greatest(coalesce((select c.price_cents from public.billing_pack_catalog c where c.code = a.pack_code), 0), 1)) order by a.resource), '[]'::jsonb)
    into v_lowered from public.auto_reload_settings a
   where a.business_id = p_business_id and (a.monthly_cap_cents > p_cap_cents or (a.enabled and p_cap_cents < greatest(coalesce((select c.price_cents from public.billing_pack_catalog c where c.code = a.pack_code), 0), 1)));
  update public.auto_reload_settings a
     set monthly_cap_cents = case when p_cap_cents > 0 then p_cap_cents else a.monthly_cap_cents end,
         enabled = a.enabled and p_cap_cents >= greatest(coalesce((select c.price_cents from public.billing_pack_catalog c where c.code = a.pack_code), 0), 1), updated_by = v_uid, updated_at = now()
   where a.business_id = p_business_id and (a.monthly_cap_cents > p_cap_cents or (a.enabled and p_cap_cents < greatest(coalesce((select c.price_cents from public.billing_pack_catalog c where c.code = a.pack_code), 0), 1)));
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (p_business_id, v_uid, 'billing.spend_cap_set', 'business', p_business_id,
          jsonb_build_object('max_cents', v_old -> 'max_cents', 'source', v_old ->> 'source'),
          jsonb_build_object('max_cents', p_cap_cents, 'source', 'owner', 'by', 'business_owner',
                             'plan_default_cents', v_old -> 'plan_default_cents', 'auto_reload_lowered', v_lowered));
  return jsonb_build_object('result', 'saved', 'auto_reload_lowered', v_lowered) || public.zella_auto_reload_cap_max_for(p_business_id);
end $$;
revoke execute on function public.zella_owner_spend_cap_set(uuid, bigint) from public, anon;
grant execute on function public.zella_owner_spend_cap_set(uuid, bigint) to authenticated, service_role;

-- every changed function is now exactly this file's version
do $$
declare s text;
  mine constant jsonb := '{
    "public.zella_auto_reload_save(uuid,text,boolean,integer,text,bigint)": "0f6f20c84de62c4cce4d385e3550fd91",
    "public.zella_auto_reload_cap_max_for(uuid)": "b12a7dc103b7a8f1b3ddadee63fc0b72",
    "public.zella_admin_set_auto_reload_cap_max(uuid,bigint,text)": "845045de6d1d91f54dcf8c90e5cc71b4",
    "public.zella_owner_spend_cap_set(uuid,bigint)": "736ab045c2c88e05208c88b56bee36e7"
  }';
begin
  for s in select jsonb_object_keys(mine) loop
    if md5(pg_get_functiondef(s::regprocedure)) <> mine ->> s then raise exception 'VERSION_MISMATCH: % after the change is not this file''s version', s; end if;
  end loop;
end $$;
commit;
