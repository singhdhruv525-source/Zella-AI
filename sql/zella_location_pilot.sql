-- Zella Voice: locations, step 3. The LO14 pilot switch: Locations works for one business only, named by the owner or
-- the partner, and only while the "Locations pilot" live switch is on, which needs both of them (AA2, AA13).
-- Until then nothing about a business can change: no business can add a second location (step 4 asks
-- zella_location_pilot_on first), and no receptionist reads anything of a location.
-- Purpose:
--   1. The switch: live switch catalog key locations_pilot_enabled, off (platform_settings false). Turning it on and off
--      goes through the existing live switch functions (sql/zella_live_switches.sql, sql/zella_platform_approvers.sql):
--      on needs the owner and the partner, off is the owner or the partner (AA12). Nothing is copied here (ARC-7).
--   2. The pilot business: platform_settings locations_pilot_business, set by zella_location_pilot_set(business, reason)
--      only by the owner or the partner (zella_platform_is_approver) with a two step sign in, only while the switch is
--      off, and only for a business that is (LO14, AA11, I4): on an Apex plan, in an industry that is known and not
--      regulated (industries.sensitive, plus insurance and childcare by name, the BIZ-8 list), with the locations
--      migration in place for at least 14 days (the main locations' creation time; "runs silently for 2 weeks").
--      Clearing it (business null) is also theirs. Audited (location.pilot_set, location.pilot_cleared).
--   3. zella_location_pilot_on(business): true only when the switch is on, this is the named business, and it still
--      passes every rule above except the 14 days (checked once, when named). Fails closed (SEC-9). Server helper.
--   4. zella_location_pilot_state(): the switch, the named business, its eligibility in words, for platform admins
--      with businesses.view and a two step sign in.
-- Dependencies: sql/zella_locations.sql, sql/zella_pricing_v11.sql (tiers), sql/zella_live_switches.sql and
-- sql/zella_platform_approvers.sql (built, not applied: apply those first).
-- Proof that no receptionist changed during the 2 weeks (a before and after comparison of each business's assistant
-- configuration) is an operational check the owner runs; it is not automated here.
-- Version guard (DB-3): every function here must be absent or exactly this file's. Safe to run twice; the switch is
-- never turned on by this file. Verify: tests/location_pilot/run.sh. Rollback: sql/rollback/zella_location_pilot_rollback.sql.
-- Needs the owner's approval before it is applied to production (NN-4).
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare f record;
  owned constant jsonb := '{
    "public.zella_business_regulated(uuid)": "043ee8c8dc16da4187bfbd01f3983254",
    "public.zella_location_pilot_problem(uuid,boolean)": "1d164adc7b5d7654d8b3eabd11c76a67",
    "public.zella_location_pilot_on(uuid)": "927752311e1d57f1cf6de32d41c056bf",
    "public.zella_location_pilot_set(uuid,text)": "0ea940dc660a09cd10b4bcd49e9687f6",
    "public.zella_location_pilot_state()": "561a20c9dc7967c0ecc1d20ce5099d3e"
  }';
begin
  if to_regclass('public.locations') is null or to_regclass('public.live_switch_catalog') is null
     or to_regprocedure('public.zella_platform_is_approver(uuid)') is null or to_regprocedure('public.zella_billing_plan_current(uuid)') is null
     or to_regclass('public.pricing_plans') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_locations.sql, sql/zella_pricing_v11.sql, sql/zella_live_switches.sql and sql/zella_platform_approvers.sql first';
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(owned) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', f.sig;
    end if;
  end loop;
end $$;

insert into public.live_switch_catalog (key, sort) values ('locations_pilot_enabled', 180) on conflict (key) do nothing;
insert into public.platform_settings (key, value) values ('locations_pilot_enabled', 'false'::jsonb) on conflict (key) do nothing;
insert into public.platform_settings (key, value) values ('locations_pilot_business', 'null'::jsonb) on conflict (key) do nothing;

-- the BIZ-8 regulated list (I4) in one place: industries marked sensitive, plus insurance and childcare by name;
-- a business with no industry counts as regulated (fails closed). Server helper.
create or replace function public.zella_business_regulated(p_business uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select i.sensitive or i.slug in ('healthcare', 'dental', 'legal', 'financial-services', 'insurance', 'childcare')
                     from public.businesses b join public.industries i on i.id = b.industry_id where b.id = p_business), true);
$$;
revoke all on function public.zella_business_regulated(uuid) from public, anon, authenticated;

-- the first rule a business breaks, or null. p_naming: also the 14 days since the migration
create or replace function public.zella_location_pilot_problem(p_business uuid, p_naming boolean)
returns text language plpgsql stable security definer set search_path = public as $$
declare v_slug text; v_sensitive boolean; v_tier text; v_since timestamptz;
begin
  if p_business is null or not exists (select 1 from public.businesses b where b.id = p_business) then return 'PILOT_UNKNOWN_BUSINESS'; end if;
  if exists (select 1 from public.businesses b where b.id = p_business and (b.cancelled_at is not null or b.suspended_at is not null or not b.is_active)) then
    return 'PILOT_BUSINESS_NOT_ACTIVE';
  end if;
  select i.slug, i.sensitive into v_slug, v_sensitive from public.businesses b join public.industries i on i.id = b.industry_id where b.id = p_business;
  if v_slug is null then return 'PILOT_INDUSTRY_UNKNOWN'; end if;
  if public.zella_business_regulated(p_business) then return 'PILOT_REGULATED'; end if;
  v_tier := (public.zella_billing_plan_current(p_business)).tier;
  if v_tier is distinct from 'apex' then return 'PILOT_NOT_APEX'; end if;
  if p_naming then
    select min(l.created_at) into v_since from public.locations l;   -- the migration's rows are the oldest; a later main doesn't move it
    if v_since is null or v_since > now() - interval '14 days' then return 'PILOT_TOO_EARLY'; end if;
  end if;
  return null;
end $$;
revoke all on function public.zella_location_pilot_problem(uuid, boolean) from public, anon, authenticated;

create or replace function public.zella_location_pilot_on(p_business uuid)
returns boolean language sql stable security definer set search_path = public as $$
  select coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'locations_pilot_enabled'), false)
     and coalesce((select value #>> '{}' from public.platform_settings where key = 'locations_pilot_business') = p_business::text, false)
     and public.zella_location_pilot_problem(p_business, false) is null;
$$;
revoke all on function public.zella_location_pilot_on(uuid) from public, anon, authenticated;

create or replace function public.zella_location_pilot_set(p_business uuid, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_reason text; v_old text; v_problem text;
begin
  if auth.uid() is null or not public.zella_platform_is_approver(auth.uid()) or not public.zella_mfa_satisfied() then raise exception 'NOT_ALLOWED'; end if;
  v_reason := public.zella_admin_reason(p_reason);
  select value #>> '{}' into v_old from public.platform_settings where key = 'locations_pilot_business' for update;
  if coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'locations_pilot_enabled' for update), false) then   -- an approval in flight finishes first
    raise exception 'PILOT_SWITCH_ON' using hint = 'Turn the Locations pilot switch off first.';
  end if;
  if p_business is not null then
    v_problem := public.zella_location_pilot_problem(p_business, true);
    if v_problem is not null then raise exception '%', v_problem; end if;
  end if;
  update public.platform_settings set value = coalesce(to_jsonb(p_business::text), 'null'::jsonb), updated_at = now() where key = 'locations_pilot_business';
  -- a request to switch the pilot on was asked for the business named then: a new name cancels it, so its approval can
  -- never switch the pilot on for another business (or none). Under the setting locks above, in the order the switch
  -- OFF takes them (setting, then request), so it never deadlocks with an OFF
  if v_old is distinct from p_business::text and to_regclass('public.live_switch_requests') is not null then
    declare x record; begin
      for x in update public.live_switch_requests set status = 'cancelled', decided_by = auth.uid(), decided_at = now(),
                      decision_reason = 'The Locations pilot business changed'
                where switch_key = 'locations_pilot_enabled' and status = 'requested' returning id loop
        perform public.zella_actor_audit(auth.uid(), 'platform.live_switch_request_cancelled', 'live_switch_request', x.id, null, null,
          jsonb_build_object('key', 'locations_pilot_enabled', 'why', 'pilot_business_changed'));
      end loop;
    end;
  end if;
  perform public.zella_actor_audit(auth.uid(), case when p_business is null then 'location.pilot_cleared' else 'location.pilot_set' end,
    'platform_setting', null, p_business, jsonb_build_object('business', v_old),
    jsonb_build_object('business', p_business, 'reason', v_reason, 'by', public.zella_platform_approver_kind(auth.uid())));
  return public.zella_location_pilot_state();
end $$;
revoke all on function public.zella_location_pilot_set(uuid, text) from public, anon;
grant execute on function public.zella_location_pilot_set(uuid, text) to authenticated;

create or replace function public.zella_location_pilot_state()
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_biz uuid; v_on boolean;
begin
  if auth.uid() is null or not (public.zella_admin_can('businesses.view') or public.zella_platform_is_approver(auth.uid())) or not public.zella_mfa_satisfied() then
    raise exception 'NOT_ALLOWED';
  end if;
  v_biz := nullif((select value #>> '{}' from public.platform_settings where key = 'locations_pilot_business'), '')::uuid;
  v_on := coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'locations_pilot_enabled'), false);
  return jsonb_build_object('switch_on', v_on, 'business_id', v_biz,
    'business_name', (select b.name from public.businesses b where b.id = v_biz),
    'problem', case when v_biz is not null then public.zella_location_pilot_problem(v_biz, false) end,
    'active', v_biz is not null and public.zella_location_pilot_on(v_biz),
    'silent_since', (select min(l.created_at) from public.locations l));
end $$;
revoke all on function public.zella_location_pilot_state() from public, anon;
grant execute on function public.zella_location_pilot_state() to authenticated;

commit;
