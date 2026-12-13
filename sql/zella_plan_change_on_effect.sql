-- Zella Voice: a plan change writes the new plan version only when it takes effect (owner decision, 13 Dec 2026,
-- conflict 1 option A; docs/PAYMENTS_ARCHITECTURE.md §6.6, docs/DECISIONS.md D-290).
-- PURPOSE
--   Before this file the change flow needed the target business_plans version saved first. The plan a period uses is
--   chosen by date only (zella_billing_plan_at), so an upgrade that was never paid, or a downgrade that was cancelled,
--   still changed the business's allowances at the next period while Stripe billed the old price (proved on an isolated
--   copy: tests/plan_change_on_effect/run.sh, the "c1" case). And a business paying through Stripe had no supported way
--   to get that version at all (zella_admin_plan_save refuses STRIPE_PLAN_MANAGED).
--   1. A change names a TIER (Core, Nova or Apex; Custom is quoted and refused, CUSTOM_IS_QUOTED). Its values come from
--      the current price list through the same evaluator the plan step uses (zella_plan_evaluate_internal), kept on the
--      change (to_values, catalog_version, to_price_cents). Nobody types a price (BIZ-7, BIL-1). The interval stays.
--   2. The change's Stripe Price is made for the change (key price:change:<id>), linked as plan_change_price to the
--      change, never to a plan version, until the version exists.
--   3. The version is written (zella_plan_change_write_version, key plan-change:<change id>, idempotent) only:
--        - upgrade: inside the paid-invoice grant (zella_stripe_grant_plan_change_paid), effective at the proration time
--          the charge used;
--        - downgrade: once Stripe's schedule is in place (zella_stripe_after_schedule), effective from the period end.
--      The Price's link then points at that version (renewals bind to it, zella_stripe_bind_lines).
--   4. zella_billing_plan_current never returns a version that starts in the future (a scheduled downgrade), so it and
--      the period opener (zella_billing_plan_at) never see an unpaid, cancelled or not-yet-started target.
--   5. Cancelling a scheduled downgrade before the period end (once Stripe released the schedule) restores the old plan:
--      a new version with the old values from the same moment (key plan-change-restore:<change id>), the current Price's
--      link moved to it, and the add-on stops that downgrade had scheduled are taken back. A downgrade cancelled before
--      its version was written writes nothing.
--   6. When a change is paid or scheduled, the Zella Voice team is told: an info platform alert (kind plan_changed) and
--      a billing.* audit row, which is the admin billing timeline's entry (zella_admin_billing_timeline).
--   7. One shared start (zella_plan_change_begin, server only) for the owner (sql/zella_owner_plan_change.sql) and the
--      verified phone path. With payments off it changes nothing and records a dry run (audit billing.plan_change_dry_run,
--      ARC-8). The old admin start by version id (zella_admin_plan_change_start(uuid,uuid,text)) is refused
--      (OWNER_VERIFICATION_REQUIRED): only the owner changes the plan (owner decision 1), by phone only once verified.
--   8. The owner's confirm needs automatic payment on (AUTO_DEBIT_OFF otherwise; Stripe's pending update needs
--      charge_automatically, as for extra lines) and uses the change's own Price.
--   One shared release for a scheduled downgrade (zella_plan_change_release) serves the admin cancel and the owner.
-- DEPENDS ON: sql/zella_stripe_plan_change.sql, sql/zella_location_number_billing.sql, sql/zella_extra_line_money_rules.sql,
--   sql/zella_stripe_owner_pay.sql, sql/zella_plan_step_guard.sql (all in production).
-- WHO CAN DO WHAT AFTER: nobody gains a right. Business owners: the confirm (unchanged rights) and the read. Admins: the
--   downgrade cancel as before; the start by version id is refused. Everything new is server only.
-- VERSION GUARD (DB-3): each replaced function must be production's version (md5 below; archived first) or this file's;
--   each new function absent or this file's. Otherwise VERSION_MISMATCH and nothing changes. SAFE TO RUN TWICE (DB-2).
-- VERIFY: tests/plan_change_on_effect/run.sh (isolated copy only).
-- ROLLBACK (DB-4, NN-10): sql/rollback/zella_plan_change_on_effect_rollback.sql restores every function exactly and the
--   table as it was; it refuses (ROLLBACK_HAS_DATA) while a change or plan version made by this flow exists.
-- Nothing here calls Stripe, charges anyone or sends anything: payments stay off (payments_live). Owner approval before
-- production (NN-4). Rules: BIL-1..9, BIZ-7, NN-3, NN-6, NN-11, ARC-2, ARC-7, ARC-8, TEN-1, TEN-3, DB-1..13, SEC-5..9.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text; d text;
  -- [production's version, this file's version]
  known constant jsonb := '{
    "public.zella_billing_plan_current(uuid)": ["5c7df01ae4b8677d8a9ba9c26ed6e1ff", "f43971ed6a43fadfef9c775609be3137"],
    "public.zella_admin_plan_change_start(uuid,uuid,text)": ["613fbf10d8d84d39afac99a905f21a5e", "d0dd9a5b2aeaeb83933ddecfdb060447"],
    "public.zella_plan_change_next(uuid)": ["df0864c9ce6b9246aca4d0698ec5f0c1", "b49324e68a9692d596db2af4e91515a6"],
    "public.zella_stripe_after_change_price(billing_outbox)": ["54ef182d2bffa4cd0eddde655ced000c", "f4c3963e3f3bfcd631d2ac8ee5137a4d"],
    "public.zella_owner_plan_change(uuid)": ["dda2436517e55a9f269d49d45609ff67", "0f2e6adb87e272b6b08d692d0a5a9230"],
    "public.zella_owner_plan_change_confirm(uuid,uuid)": ["c48b353eb0ceff16706d2a0560eb2bc0", "d42877cb47dc7d92d678690128501918"],
    "public.zella_stripe_grant_plan_change_paid(jsonb,jsonb)": ["530d6d5e482dad424605ddd0c4eb1dab", "cf56504c05ab69677dc3d174228e8880"],
    "public.zella_stripe_after_schedule(billing_outbox)": ["7d2aa47f22bcdcac52cb4f524782d9fd", "39cce7f21d0fed2ad34d8d7274434845"],
    "public.zella_extra_schedule_phases(billing_plan_changes)": ["bc72e3c0db99da7539faef3717897249", "0a2f0c0b7bb2086fe045c29ed04cb60a"],
    "public.zella_stripe_on_customer_subscription_updated(billing_events,jsonb)": ["e64306267ea6a37c57961973e2575d95", "f3cc69be3959cba672e57684a2108ff6"],
    "public.zella_admin_plan_change_cancel(uuid,text)": ["39dcd2be8df1710e6d6f3a2e8097b041", "d6c7c8c0ee8d818ee6efa6fa88446a7b"],
    "public.zella_stripe_after_schedule_release(billing_outbox)": ["326b8dbf19d29fdd543d12ac11a6d5ff", "f7e0e7aa59b1d788786f93d12808fe0d"]
  }';
  owned constant jsonb := '{
    "public.zella_plan_change_target(uuid,text,business_plans)": "f0fb2dd46f1f07c64b74c274adce9e79",
    "public.zella_plan_change_begin(uuid,text,text,text,uuid)": "21a11af44806c6f33327e7ed3cf9293a",
    "public.zella_plan_change_write_version(uuid,timestamp with time zone)": "01785dc7ab1dfd5361ff7bdd5088961c",
    "public.zella_plan_change_restore(uuid)": "9c5bdc3a89c305ca8d6504aa913befac",
    "public.zella_plan_change_tell_team(uuid,text)": "70e16d34d7bbe26afe655d37a6b5fc48",
    "public.zella_plan_change_release(uuid,text,uuid)": "8241a58ea2b8519e49b97d9636581bce",
    "public.zella_plan_change_cancel_preparing(uuid,uuid,text,text)": "f25ba757cc199d7fa53f5d02d394df8e",
    "public.zella_plan_change_subscription_ok(uuid)": "4156fcbd6f742f2d16f8519dd457b18b"
  }';
begin
  if to_regclass('public.billing_plan_changes') is null or to_regclass('public.zella_function_archive') is null
     or to_regclass('public.billing_extra_lines') is null or to_regclass('public.pricing_catalog_versions') is null
     or to_regprocedure('public.zella_plan_evaluate_internal(jsonb)') is null
     or to_regprocedure('public.zella_extra_auto_debit_on(uuid)') is null
     or to_regprocedure('public.zella_location_limits(uuid,text,integer)') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  for s in select jsonb_object_keys(known) loop
    d := pg_get_functiondef(s::regprocedure);
    if md5(d) = known -> s ->> 0 then
      insert into public.zella_function_archive (migration, signature, definition, definition_md5)
      values ('zella_plan_change_on_effect', s, d, md5(d)) on conflict (migration, signature) do nothing;
    elsif md5(d) <> known -> s ->> 1 then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'VERSION_MISMATCH: a different % already exists', s;
    end if;
  end loop;
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 1. The change names a tier; the version comes later (expand only: DB-6)
-- ---------------------------------------------------------------------------------------------------------------
alter table public.billing_plan_changes alter column to_plan_id drop not null;
alter table public.billing_plan_changes add column if not exists to_tier text;
alter table public.billing_plan_changes add column if not exists to_interval text;
alter table public.billing_plan_changes add column if not exists to_values jsonb;
alter table public.billing_plan_changes add column if not exists catalog_version text;
alter table public.billing_plan_changes add column if not exists to_price_cents bigint;
alter table public.billing_plan_changes add column if not exists to_stripe_price text;
alter table public.billing_plan_changes add column if not exists origin text not null default 'admin';
alter table public.billing_plan_changes add column if not exists restore_plan_id uuid references public.business_plans(id) on delete restrict;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'billing_plan_changes_target_check') then
    alter table public.billing_plan_changes add constraint billing_plan_changes_target_check check (
      (to_plan_id is not null or to_values is not null)
      and (to_values is null or (to_tier in ('core', 'nova', 'apex') and to_interval in ('monthly', 'yearly')
                                 and to_price_cents >= 0 and catalog_version is not null)));
  end if;
  if not exists (select 1 from pg_constraint where conname = 'billing_plan_changes_origin_check') then
    alter table public.billing_plan_changes add constraint billing_plan_changes_origin_check check (origin in ('admin', 'owner', 'phone'));
  end if;
  -- TEN-5: rows that point at a change carry its business too (sql/zella_owner_plan_change.sql)
  if not exists (select 1 from pg_constraint where conname = 'billing_plan_changes_id_business_key') then
    alter table public.billing_plan_changes add constraint billing_plan_changes_id_business_key unique (id, business_id);
  end if;
end $$;
create index if not exists billing_plan_changes_business_idx on public.billing_plan_changes (business_id, created_at desc);
create index if not exists billing_plan_changes_restore_idx on public.billing_plan_changes (restore_plan_id) where restore_plan_id is not null;

-- ---------------------------------------------------------------------------------------------------------------
-- 2. The plan in force never shows a version that starts later (a scheduled downgrade)
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_billing_plan_current(p_business_id uuid) returns public.business_plans
language sql stable security definer set search_path = public as $$
  -- zella_plan_change_on_effect: the newest version already in effect; one that starts in the future (a downgrade from
  -- the period end) is not current yet. A business whose only versions start later gets the earliest of them.
  select * from public.business_plans where business_id = p_business_id
   order by (effective_from <= now()) desc, case when effective_from <= now() then version else -version end desc limit 1;
$$;

-- ---------------------------------------------------------------------------------------------------------------
-- 3. Server-only parts of the flow
-- ---------------------------------------------------------------------------------------------------------------
-- The target plan's values: Core, Nova or Apex from the current price list, the same interval, the business's own
-- languages and contact limits kept. Custom is quoted per business and never offered here.
create or replace function public.zella_plan_change_target(p_business_id uuid, p_tier text, p_from public.business_plans) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare cv text; r jsonb;
begin
  if p_tier = 'custom' then raise exception 'CUSTOM_IS_QUOTED'; end if;
  if coalesce(p_tier, '') not in ('core', 'nova', 'apex') or p_from.id is null then raise exception 'INVALID_INPUT'; end if;
  select version into cv from public.pricing_catalog_versions where is_current;
  if cv is null then raise exception 'NO_PRICE_LIST'; end if;
  if not exists (select 1 from public.pricing_plans where catalog_version = cv and tier = p_tier) then raise exception 'TIER_NOT_OFFERED'; end if;
  r := public.zella_plan_evaluate_internal(jsonb_build_object('tier', p_tier, 'billing_interval', p_from.billing_interval,
         'languages', to_jsonb(p_from.languages), 'contact_limits', p_from.contact_limits, 'catalog_version', cv));
  if not coalesce((r ->> 'ok')::boolean, false) or jsonb_array_length(coalesce(r -> 'locked', '[]'::jsonb)) > 0 then
    raise exception 'INVALID_PLAN' using detail = coalesce(r -> 'errors', '[]'::jsonb)::text;
  end if;
  return (r -> 'values') || jsonb_build_object('catalog_version', cv);
end $$;

-- One rule (ARC-7): a change can be started at Stripe only for an active Stripe subscription whose plan item we know.
-- The start refuses otherwise (NO_ACTIVE_SUBSCRIPTION); the owner's and the admin's reads say it up front (CodeAnt on #811).
create or replace function public.zella_plan_change_subscription_ok(p_business_id uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.subscriptions s where s.business_id = p_business_id and s.provider = 'stripe'
                   and s.status = 'active' and s.metadata ->> 'stripe_item' is not null);
$$;

-- Starts a change for a tier (owner or verified phone path; the callers check who). Payments off: nothing changes, a
-- dry run is recorded. Returns what the caller shows.
create or replace function public.zella_plan_change_begin(p_business_id uuid, p_tier text, p_origin text, p_reason text, p_actor uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare s public.subscriptions; o public.business_plans; v jsonb; c public.billing_plan_changes; v_dir text; l jsonb; v_used int;
begin
  if p_business_id is null or p_actor is null or p_origin not in ('owner', 'phone') or length(trim(coalesce(p_reason, ''))) < 5 then
    raise exception 'INVALID_INPUT';
  end if;
  perform 1 from public.businesses where id = p_business_id for update;   -- one start at a time per business
  if not public.zella_payments_live() then
    -- ARC-8: switched off, so nothing is changed or sent; the plan that would have been chosen is recorded
    o := public.zella_billing_plan_current(p_business_id);
    if o.id is null then raise exception 'NO_PLAN'; end if;
    v := public.zella_plan_change_target(p_business_id, p_tier, o);
    if v ->> 'tier' = o.tier and v ->> 'billing_interval' = o.billing_interval then raise exception 'SAME_PLAN'; end if;
    v_dir := case when (v ->> 'price_cents')::bigint > o.price_cents then 'up' when (v ->> 'price_cents')::bigint < o.price_cents then 'down' end;
    if v_dir is null then raise exception 'SAME_PRICE'; end if;
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
    values (p_business_id, p_actor, 'billing.plan_change_dry_run', 'business', p_business_id, jsonb_build_object('origin', p_origin,
      'direction', v_dir, 'from_tier', o.tier, 'to_tier', v ->> 'tier', 'to_price_cents', (v ->> 'price_cents')::bigint, 'reason', left(trim(p_reason), 500),
      'note', 'payments are off: nothing was changed, charged or sent'));
    return jsonb_build_object('dry_run', true, 'direction', v_dir, 'status', 'dry_run', 'to_tier', v ->> 'tier');
  end if;
  select * into s from public.subscriptions where business_id = p_business_id and provider = 'stripe' for update;
  if s.id is null or not public.zella_plan_change_subscription_ok(p_business_id) then raise exception 'NO_ACTIVE_SUBSCRIPTION'; end if;
  -- the plan Stripe bills now: the version its Price is linked to
  select b.* into o from public.billing_stripe_links k join public.business_plans b on b.id = k.local_id and b.business_id = k.business_id
   where k.stripe_id = s.metadata ->> 'stripe_price' and k.kind = 'price' and k.local_kind = 'plan_price' and k.business_id = p_business_id;
  if o.id is null then raise exception 'INVALID_INPUT'; end if;
  v := public.zella_plan_change_target(p_business_id, p_tier, o);
  if v ->> 'tier' = o.tier then raise exception 'SAME_PLAN'; end if;
  v_dir := case when (v ->> 'price_cents')::bigint > o.price_cents then 'up' when (v ->> 'price_cents')::bigint < o.price_cents then 'down' end;
  if v_dir is null then raise exception 'SAME_PRICE'; end if;
  -- LO6: a smaller plan must fit the locations open or paused now (the same rule the version insert checks)
  if v_dir = 'down' then
    select count(*) into v_used from public.locations where business_id = p_business_id and status <> 'closed';
    l := public.zella_location_limits(p_business_id, v ->> 'tier', (v ->> 'locations')::int);
    if v_used > 1 and l ->> 'most' is not null and v_used > (l ->> 'most')::int then raise exception 'LOCATION_COUNT_OVER_PLAN'; end if;
  end if;
  update public.billing_plan_changes set status = 'expired', updated_at = now()
   where subscription_id = s.id and status = 'previewed' and preview_expires_at <= now();
  if exists (select 1 from public.billing_plan_changes where subscription_id = s.id and status = 'scheduled') then raise exception 'DOWNGRADE_SCHEDULED'; end if;
  if exists (select 1 from public.billing_plan_changes where subscription_id = s.id and status in ('preparing', 'previewed', 'confirmed')) then raise exception 'CHANGE_OPEN'; end if;
  if exists (select 1 from public.billing_extra_lines x where x.business_id = p_business_id
               and x.status in ('preparing', 'previewed', 'confirmed', 'payment_failed', 'cancelling')) then raise exception 'LINE_CHANGE_OPEN'; end if;
  insert into public.billing_plan_changes (business_id, subscription_id, from_plan_id, to_plan_id, direction, reason, created_by,
      to_tier, to_interval, to_values, catalog_version, to_price_cents, origin)
  values (p_business_id, s.id, o.id, null, v_dir, left(trim(p_reason), 500), p_actor,
      v ->> 'tier', v ->> 'billing_interval', v, v ->> 'catalog_version', (v ->> 'price_cents')::bigint, p_origin)
  returning * into c;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (p_business_id, p_actor, 'billing.plan_change_started', 'billing_plan_change', c.id, jsonb_build_object('origin', p_origin,
    'direction', v_dir, 'from', o.version, 'from_tier', o.tier, 'to_tier', c.to_tier, 'to_price_cents', c.to_price_cents,
    'catalog_version', c.catalog_version, 'reason', c.reason));
  perform public.zella_plan_change_next(c.id);
  select * into c from public.billing_plan_changes where id = c.id;
  return jsonb_build_object('dry_run', false, 'change_id', c.id, 'direction', c.direction, 'status', c.status, 'to_tier', c.to_tier);
end $$;

-- Writes the change's plan version, once (key plan-change:<change id>), and points the change's Stripe Price at it.
create or replace function public.zella_plan_change_write_version(p_change_id uuid, p_effective timestamptz) returns public.business_plans
language plpgsql security definer set search_path = public as $$
declare c public.billing_plan_changes; v public.business_plans; x jsonb;
begin
  select * into c from public.billing_plan_changes where id = p_change_id for update;
  if c.id is null or p_effective is null then raise exception 'INVALID_INPUT'; end if;
  if c.to_plan_id is not null then select * into v from public.business_plans where id = c.to_plan_id; return v; end if;
  select * into v from public.business_plans where business_id = c.business_id and idempotency_key = 'plan-change:' || c.id;
  if v.id is null then
    perform 1 from public.businesses where id = c.business_id for update;   -- versions are numbered one at a time
    x := c.to_values;
    insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, setup_fee_cents, minutes, texts, emails,
        team_seats, phone_numbers, locations, languages, trial_enabled, overage_cents_per_minute, contact_limits, estimate, acknowledged_warnings,
        effective_from, idempotency_key, values_hash, created_by, catalog_version)
    values (c.business_id, coalesce((select max(version) from public.business_plans where business_id = c.business_id), 0) + 1,
        x ->> 'tier', x ->> 'billing_interval', (x ->> 'price_cents')::bigint, (x ->> 'setup_fee_cents')::bigint, (x ->> 'minutes')::int,
        (x ->> 'texts')::int, (x ->> 'emails')::int, (x ->> 'team_seats')::int, (x ->> 'phone_numbers')::int, (x ->> 'locations')::int,
        array(select jsonb_array_elements_text(x -> 'languages')), false, (x ->> 'overage_cents_per_minute')::int,
        coalesce(x -> 'contact_limits', '{}'::jsonb), '{}'::jsonb, '[]'::jsonb, p_effective, 'plan-change:' || c.id, md5(x::text), c.created_by, c.catalog_version)
    returning * into v;
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
    values (c.business_id, c.created_by, 'billing.plan_version_written', 'business_plan', v.id, jsonb_build_object('change_id', c.id,
      'origin', c.origin, 'version', v.version, 'tier', v.tier, 'price_cents', v.price_cents, 'effective_from', v.effective_from));
  end if;
  update public.billing_stripe_links set local_kind = 'plan_price', local_id = v.id
   where stripe_id = c.to_stripe_price and business_id = c.business_id and kind = 'price' and local_kind = 'plan_change_price' and local_id = c.id;
  update public.billing_plan_changes set to_plan_id = v.id, updated_at = now() where id = c.id;
  return v;
end $$;

-- A scheduled downgrade cancelled before its period end: the old plan again from the same moment. Nothing written
-- yet: nothing to restore (returns null). Too late (the lower plan already started): refused, a person decides.
create or replace function public.zella_plan_change_restore(p_change_id uuid) returns public.business_plans
language plpgsql security definer set search_path = public as $$
declare c public.billing_plan_changes; nv public.business_plans; po public.business_plans; r public.business_plans; n record;
begin
  select * into c from public.billing_plan_changes where id = p_change_id for update;
  if c.id is null or c.direction <> 'down' or c.to_plan_id is null or c.to_values is null then return null; end if;
  select * into r from public.business_plans where business_id = c.business_id and idempotency_key = 'plan-change-restore:' || c.id;
  if r.id is not null then return r; end if;
  select * into nv from public.business_plans where id = c.to_plan_id;
  if nv.effective_from <= now() then raise exception 'ALREADY_IN_EFFECT'; end if;
  select * into po from public.business_plans where id = c.from_plan_id;
  perform 1 from public.businesses where id = c.business_id for update;
  insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, setup_fee_cents, minutes, texts, emails,
      team_seats, phone_numbers, locations, languages, trial_enabled, overage_cents_per_minute, contact_limits, estimate, acknowledged_warnings,
      effective_from, idempotency_key, values_hash, created_by, catalog_version)
  values (c.business_id, coalesce((select max(version) from public.business_plans where business_id = c.business_id), 0) + 1,
      po.tier, po.billing_interval, po.price_cents, po.setup_fee_cents, po.minutes, po.texts, po.emails, po.team_seats, po.phone_numbers, po.locations,
      po.languages, po.trial_enabled, po.overage_cents_per_minute, po.contact_limits, po.estimate, po.acknowledged_warnings,
      nv.effective_from, 'plan-change-restore:' || c.id, po.values_hash, c.created_by, po.catalog_version)
  returning * into r;
  -- the Price Stripe keeps billing now belongs to the restored version, so the renewal binds to it
  update public.billing_stripe_links set local_id = r.id
   where business_id = c.business_id and kind = 'price' and local_kind = 'plan_price' and local_id = c.from_plan_id;
  -- the add-on stops the downgrade scheduled for its start are taken back (only those, only while still ahead)
  for n in select * from public.business_addon_notices where business_id = c.business_id and kind = 'downgrade_stop'
            and detail ->> 'plan_version' = nv.version::text and effective_at > now() loop
    update public.business_addons set stop_at = null, quantity_after_stop = null, stop_reason = null, updated_at = now()
     where business_id = c.business_id and addon_code = n.addon_code and stop_at = n.effective_at;
  end loop;
  update public.billing_plan_changes set restore_plan_id = r.id, updated_at = now() where id = c.id;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (c.business_id, c.created_by, 'billing.plan_version_restored', 'business_plan', r.id, jsonb_build_object('change_id', c.id,
    'version', r.version, 'tier', r.tier, 'effective_from', r.effective_from, 'replaces_version', nv.version));
  return r;
end $$;

-- The Zella Voice team is told: an info alert, and the billing timeline's audit entry (billing.plan_change_<what>).
create or replace function public.zella_plan_change_tell_team(p_change_id uuid, p_what text) returns void
language plpgsql security definer set search_path = public as $$
declare c public.billing_plan_changes; po public.business_plans; v_paid bigint; v_from text; v_to text; v_who text;
begin
  select * into c from public.billing_plan_changes where id = p_change_id;
  if c.id is null or p_what not in ('paid', 'scheduled') then return; end if;
  select * into po from public.business_plans where id = c.from_plan_id;
  v_from := initcap(po.tier); v_to := initcap(coalesce(c.to_tier, (select tier from public.business_plans where id = c.to_plan_id)));
  v_who := case c.origin when 'owner' then 'The owner' when 'phone' then 'The owner (by phone)' else 'Zella Voice' end;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (c.business_id, null, 'billing.plan_change_' || p_what, 'billing_plan_change', c.id, jsonb_build_object('origin', c.origin,
    'from_tier', po.tier, 'to_tier', coalesce(c.to_tier, v_to), 'paid_minor', case when p_what = 'paid' then c.preview_total_minor end,
    'effective_from', (select effective_from from public.business_plans where id = c.to_plan_id)));
  perform public.zella_platform_alert('plan_changed',
    case p_what when 'paid' then v_who || ' upgraded ' || v_from || ' to ' || v_to
                else v_who || ' switched ' || v_from || ' to ' || v_to || ' from the period end' end,
    case p_what when 'paid' then 'Paid ' || public.zella_usd_text(c.preview_total_minor) || '. The new plan is in force now.'
                else 'Nothing is due now. The smaller plan starts at the end of the billing period.' end,
    'info', c.business_id, 'plan_change:' || c.id || ':' || p_what, jsonb_build_object('change_id', c.id, 'origin', c.origin));
end $$;

-- Cancels a change still being set up (preparing, or an upgrade waiting for the owner), for the owner's and the admin's
-- cancel (CodeAnt on #811: a downgrade whose schedule request is queued can be cancelled). Commands never sent to Stripe
-- are dropped; a schedule Stripe already made is released, and one being made is released when Stripe answers
-- (zella_stripe_after_schedule). A confirmed upgrade is refused (PAYMENT_IN_PROGRESS); a scheduled downgrade uses
-- zella_plan_change_release. Server only.
create or replace function public.zella_plan_change_cancel_preparing(p_change_id uuid, p_actor uuid, p_by text, p_reason text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c public.billing_plan_changes; v_dropped int;
begin
  select * into c from public.billing_plan_changes where id = p_change_id for update;
  if c.id is null then raise exception 'NOT_FOUND'; end if;
  if c.status = 'cancelled' then return jsonb_build_object('change_id', c.id, 'status', c.status, 'changed', false); end if;
  if c.status = 'confirmed' then raise exception 'PAYMENT_IN_PROGRESS'; end if;
  if c.status not in ('preparing', 'previewed', 'expired') then raise exception 'INVALID_INPUT'; end if;
  update public.billing_outbox set status = 'cancelled', error = 'the plan change was cancelled before this was sent', updated_at = now()
   where local_kind = 'plan_change' and local_id = c.id and status in ('pending', 'retry_wait') and attempts = 0;
  get diagnostics v_dropped = row_count;
  if c.stripe_schedule_id is not null then
    perform public.zella_billing_outbox_add(c.business_id, 'schedule_release', 'release:' || c.id, 'POST',
      '/v1/subscription_schedules/' || c.stripe_schedule_id || '/release', '{}'::jsonb, 'plan_change', c.id);
  end if;
  update public.billing_plan_changes set status = 'cancelled', updated_at = now() where id = c.id;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (c.business_id, p_actor, 'billing.plan_change_cancelled', 'billing_plan_change', c.id, jsonb_strip_nulls(jsonb_build_object('by', p_by,
    'was', c.status, 'origin', c.origin, 'direction', c.direction, 'reason', left(trim(p_reason), 500), 'commands_dropped', v_dropped,
    'schedule_released', c.stripe_schedule_id is not null)));
  return jsonb_build_object('change_id', c.id, 'status', 'cancelled', 'changed', true);
end $$;

-- A scheduled downgrade is released at Stripe first (key release:<change id>); the change is cancelled, and the old
-- plan restored, only once Stripe confirms (zella_stripe_after_schedule_release). One rule for admins and owners.
create or replace function public.zella_plan_change_release(p_change_id uuid, p_reason text, p_actor uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c public.billing_plan_changes; r public.billing_outbox;
begin
  select * into c from public.billing_plan_changes where id = p_change_id for update;
  if c.id is null then raise exception 'NOT_FOUND'; end if;
  if c.status <> 'scheduled' or c.stripe_schedule_id is null then raise exception 'INVALID_INPUT'; end if;
  if c.release_error is not null then raise exception 'RELEASE_REFUSED'; end if;
  select * into r from public.billing_outbox where idempotency_key = 'release:' || c.id;
  if r.id is not null then
    if r.status in ('held', 'cancelled') then raise exception 'RELEASE_REFUSED'; end if;
    return jsonb_build_object('change_id', c.id, 'status', 'releasing', 'changed', false);
  end if;
  r := public.zella_billing_outbox_add(c.business_id, 'schedule_release', 'release:' || c.id, 'POST',
    '/v1/subscription_schedules/' || c.stripe_schedule_id || '/release', '{}'::jsonb, 'plan_change', c.id);
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (c.business_id, p_actor, 'billing.plan_downgrade_cancelled', 'billing_plan_change', c.id, jsonb_build_object('reason', left(trim(p_reason), 500)));
  return jsonb_build_object('change_id', c.id, 'status', 'releasing', 'changed', true);
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 4. The existing flow, using the change's own Price and writing the version on effect
-- ---------------------------------------------------------------------------------------------------------------
-- Refused: a change by version id needs a version saved first (the defect this file removes), and only the owner
-- changes the plan; by phone through sql/zella_owner_plan_change.sql once the owner is verified.
create or replace function public.zella_admin_plan_change_start(p_business_id uuid, p_plan_id uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or not public.zella_admin_can('billing.manage') then raise exception 'NOT_ALLOWED'; end if;
  raise exception 'OWNER_VERIFICATION_REQUIRED';
end $$;

-- Queues the change's next command: its Stripe Price, then the preview (up) or the schedule (down).
create or replace function public.zella_plan_change_next(p_change_id uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare c public.billing_plan_changes; s public.subscriptions; p public.business_plans; v_price text; v_prod text; v_t bigint;
begin
  select * into c from public.billing_plan_changes where id = p_change_id for update;
  if c.id is null or c.status <> 'preparing' then return null; end if;
  select * into s from public.subscriptions where id = c.subscription_id;
  v_price := coalesce(c.to_stripe_price, (select stripe_id from public.billing_stripe_links where local_id = c.to_plan_id and local_kind = 'plan_price'));
  if v_price is null then
    v_prod := (select stripe_id from public.billing_stripe_links where business_id = c.business_id and kind = 'product' order by created_at limit 1);
    if v_prod is null then raise exception 'NO_STRIPE_PRODUCT'; end if;
    if c.to_values is not null then
      return (public.zella_billing_outbox_add(c.business_id, 'change_price', 'price:change:' || c.id, 'POST', '/v1/prices',
        jsonb_build_object('product', v_prod, 'currency', 'usd', 'unit_amount', c.to_price_cents,
          'recurring', jsonb_build_object('interval', case c.to_interval when 'yearly' then 'year' else 'month' end),
          'metadata', jsonb_build_object('business_id', c.business_id, 'plan_change_id', c.id, 'kind', 'plan_price')), 'plan_change', c.id)).id;
    end if;
    select * into p from public.business_plans where id = c.to_plan_id;   -- a change made before this file
    return (public.zella_billing_outbox_add(c.business_id, 'change_price', 'price:' || p.id, 'POST', '/v1/prices',
      jsonb_build_object('product', v_prod, 'currency', 'usd', 'unit_amount', p.price_cents,
        'recurring', jsonb_build_object('interval', case p.billing_interval when 'yearly' then 'year' else 'month' end),
        'metadata', jsonb_build_object('business_id', c.business_id, 'plan_version_id', p.id, 'kind', 'plan_price')), 'plan_change', c.id)).id;
  end if;
  if c.direction = 'up' then
    v_t := extract(epoch from now())::bigint;
    update public.billing_plan_changes set proration_date = v_t, updated_at = now() where id = c.id;
    return (public.zella_billing_outbox_add(c.business_id, 'preview', 'preview:' || c.id || ':' || v_t, 'POST', '/v1/invoices/create_preview',
      jsonb_build_object('customer', public.zella_stripe_customer(c.business_id), 'subscription', s.external_subscription_id,
        'subscription_details', jsonb_build_object('items', jsonb_build_array(jsonb_build_object('id', s.metadata ->> 'stripe_item', 'price', v_price)),
          'proration_behavior', 'always_invoice', 'proration_date', v_t)), 'plan_change', c.id)).id;
  end if;
  return (public.zella_billing_outbox_add(c.business_id, 'schedule', 'downgrade:' || c.id, 'POST', '/v1/subscription_schedules',
    jsonb_build_object('from_subscription', s.external_subscription_id), 'plan_change', c.id)).id;
end $$;

-- Stripe made the change's Price: its amount must be ours; linked to the change until the version is written.
create or replace function public.zella_stripe_after_change_price(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
declare v_change uuid := (r.body #>> '{metadata,plan_change_id}')::uuid;
begin
  if (r.response ->> 'unit_amount')::bigint is distinct from (r.body ->> 'unit_amount')::bigint then raise exception 'BINDING: Stripe price amount differs'; end if;
  if v_change is not null then
    if v_change is distinct from r.local_id then raise exception 'BINDING: price made for another change'; end if;
    perform public.zella_stripe_link_add(r.stripe_id, 'price', r.business_id, (r.response ->> 'livemode')::boolean, 'plan_change_price', v_change, (r.body ->> 'unit_amount')::bigint);
    update public.billing_plan_changes set to_stripe_price = r.stripe_id, updated_at = now() where id = v_change and to_stripe_price is null;
  else
    perform public.zella_stripe_link_add(r.stripe_id, 'price', r.business_id, (r.response ->> 'livemode')::boolean, 'plan_price', (r.body #>> '{metadata,plan_version_id}')::uuid, (r.body ->> 'unit_amount')::bigint);
  end if;
  perform public.zella_plan_change_next(r.local_id);
end $$;

-- What the owner sees: the open change, Stripe's previewed amount (cents) if any, and the plan it moves to.
create or replace function public.zella_owner_plan_change(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare c public.billing_plan_changes; p jsonb; po public.business_plans; s public.subscriptions; v_inv uuid;
begin
  perform public.zella_onboarding_authorize(p_business_id, false, false);
  select * into c from public.billing_plan_changes where business_id = p_business_id and status in ('preparing', 'previewed', 'confirmed', 'scheduled') order by created_at desc limit 1;
  if c.id is null then return null; end if;
  p := coalesce(c.to_values, (select to_jsonb(b) from public.business_plans b where b.id = c.to_plan_id));
  select * into po from public.business_plans where id = c.from_plan_id;
  select * into s from public.subscriptions where id = c.subscription_id;
  -- the upgrade's own invoice, while it is still open (the card failed or the bank asked to confirm): Pay now pays it
  if c.status = 'confirmed' then
    select i.id into v_inv from public.billing_invoices i where i.business_id = p_business_id and i.kind = 'upgrade'
       and i.status = 'open' and i.created_at >= c.updated_at - interval '1 hour' order by i.created_at desc limit 1;
  end if;
  return jsonb_build_object('change_id', c.id, 'direction', c.direction, 'origin', c.origin,
    'status', case when c.status = 'previewed' and c.preview_expires_at <= now() then 'expired' else c.status end,
    'amount_today_minor', c.preview_total_minor, 'currency', 'usd', 'expires_at', c.preview_expires_at,
    'starts_at', case when c.direction = 'down' then s.current_period_end end, 'pay_invoice_id', v_inv,
    'from', jsonb_build_object('tier', po.tier, 'price_cents', po.price_cents, 'minutes', po.minutes),
    'plan', jsonb_build_object('tier', p ->> 'tier', 'price_cents', (p ->> 'price_cents')::bigint, 'minutes', (p ->> 'minutes')::int,
      'texts', (p ->> 'texts')::int, 'emails', (p ->> 'emails')::int, 'billing_interval', p ->> 'billing_interval'));
end $$;

-- The owner confirms the previewed upgrade: the update is sent with the SAME proration time, so Stripe charges the
-- previewed amount to the saved card; a stale preview needs a fresh one (zella_owner_plan_change_refresh).
create or replace function public.zella_owner_plan_change_confirm(p_business_id uuid, p_change_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c public.billing_plan_changes; s public.subscriptions; v_price text;
begin
  perform public.zella_onboarding_authorize(p_business_id, true, true);
  if not public.zella_payments_live() then raise exception 'PAYMENTS_NOT_LIVE'; end if;
  select * into c from public.billing_plan_changes where id = p_change_id and business_id = p_business_id for update;
  if c.id is null or c.direction <> 'up' then raise exception 'NOT_FOUND'; end if;
  if c.status = 'confirmed' then return jsonb_build_object('change_id', c.id, 'status', c.status, 'changed', false); end if;
  if c.status <> 'previewed' then raise exception 'INVALID_INPUT'; end if;
  if c.preview_expires_at <= clock_timestamp() then raise exception 'PREVIEW_EXPIRED'; end if;
  -- Stripe's pending update charges the saved card: automatic payment must be on (as for extra lines, R4)
  if not public.zella_extra_auto_debit_on(p_business_id) then raise exception 'AUTO_DEBIT_OFF'; end if;
  select * into s from public.subscriptions where id = c.subscription_id;
  v_price := coalesce(c.to_stripe_price, (select stripe_id from public.billing_stripe_links where local_id = c.to_plan_id and local_kind = 'plan_price'));
  if v_price is null then raise exception 'INVALID_INPUT'; end if;
  update public.billing_plan_changes set status = 'confirmed', confirmed_by = auth.uid(), updated_at = now() where id = c.id;
  perform public.zella_billing_outbox_add(c.business_id, 'upgrade', 'upgrade:' || c.id, 'POST', '/v1/subscriptions/' || s.external_subscription_id,
    jsonb_build_object('items', jsonb_build_array(jsonb_build_object('id', s.metadata ->> 'stripe_item', 'price', v_price)), 'proration_behavior', 'always_invoice',
      'proration_date', c.proration_date, 'payment_behavior', 'pending_if_incomplete', 'metadata', jsonb_build_object('change_id', c.id)), 'plan_change', c.id);
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (c.business_id, auth.uid(), 'billing.plan_upgrade_confirmed', 'billing_plan_change', c.id, jsonb_build_object('amount_today_minor', c.preview_total_minor, 'origin', c.origin));
  return jsonb_build_object('change_id', c.id, 'status', 'confirmed', 'changed', true);
end $$;

-- invoice.paid, billing_reason subscription_update: the confirmed upgrade, paid at the previewed amount. The new
-- version is written here, effective at the proration time the charge used.
create or replace function public.zella_stripe_grant_plan_change_paid(o jsonb, b jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare v_biz uuid := (b ->> 'business_id')::uuid; c public.billing_plan_changes; s public.subscriptions; x jsonb; v_price text; v_new text;
  po public.business_plans; pn public.business_plans; v_left numeric; per public.billing_periods; r text; v_extra bigint; v_at timestamptz;
begin
  select * into c from public.billing_plan_changes where business_id = v_biz and status = 'confirmed' order by created_at desc limit 1 for update;
  if c.id is null then raise exception 'BINDING: a plan change invoice with no confirmed change'; end if;
  if (o ->> 'total')::bigint is distinct from c.preview_total_minor then raise exception 'BINDING: invoice total % but the preview said %', o ->> 'total', c.preview_total_minor; end if;
  v_new := coalesce(c.to_stripe_price, (select stripe_id from public.billing_stripe_links where local_id = c.to_plan_id and local_kind = 'plan_price'));
  for x in select * from jsonb_array_elements(o #> '{lines,data}') loop
    v_price := coalesce(x #>> '{pricing,price_details,price}', x #>> '{price,id}');
    if v_price is distinct from v_new and not exists (select 1 from public.billing_stripe_links where stripe_id = v_price and kind = 'price'
                                                        and business_id = v_biz and local_kind = 'plan_price' and local_id = c.from_plan_id) then
      raise exception 'BINDING: a line that is not the old or new plan price';
    end if;
  end loop;
  select * into s from public.subscriptions where id = c.subscription_id for update;
  v_at := to_timestamp(c.proration_date);
  per := public.zella_billing_open_period(v_biz, v_at);
  if per.id is null then raise exception 'BINDING: no billing period for the upgrade''s proration time'; end if;
  select * into po from public.business_plans where id = c.from_plan_id;
  pn := public.zella_plan_change_write_version(c.id, v_at);   -- only now, paid, does the new plan exist
  update public.billing_plan_changes set status = 'applied', stripe_invoice_id = o ->> 'id', updated_at = now() where id = c.id;
  update public.subscriptions set metadata = metadata || jsonb_build_object('stripe_price', v_new) where id = s.id;
  -- REQ-BIL-30: the extra allowance for the rest of the period, prorated, rounded down, from the proration time
  v_left := greatest(0, extract(epoch from per.period_end - v_at)) / nullif(extract(epoch from per.period_end - per.period_start), 0);
  foreach r in array array['minutes', 'texts', 'emails'] loop
    v_extra := floor(greatest(0, case r when 'minutes' then pn.minutes - po.minutes when 'texts' then pn.texts - po.texts else pn.emails - po.emails end) * coalesce(v_left, 0));
    if v_extra > 0 then
      update public.allowance_buckets set granted = granted + v_extra where period_id = per.id and resource = r and kind = 'plan';
      if not found then insert into public.allowance_buckets (business_id, period_id, resource, kind, granted, expires_at) values (v_biz, per.id, r, 'plan', v_extra, per.period_end); end if;
    end if;
  end loop;
  insert into public.audit_logs (business_id, action, entity_type, entity_id, new_data)
  values (v_biz, 'billing.plan_upgraded', 'billing_plan_change', c.id, jsonb_build_object('paid_minor', (o ->> 'amount_paid')::bigint, 'to_version', pn.version));
  perform public.zella_notify_owners(v_biz, 'plan_upgraded', 'Your plan is upgraded', 'Your new plan is active now, with extra allowance for the rest of this period.', 'info', 'settings');
  perform public.zella_plan_change_tell_team(c.id, 'paid');
end $$;

-- Downgrade: the schedule, then its phases; once Stripe has both, the change is scheduled and the lower version is
-- written, effective from the period end.
create or replace function public.zella_stripe_after_schedule(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
declare c public.billing_plan_changes; s public.subscriptions;
begin
  select * into c from public.billing_plan_changes where id = r.local_id for update;
  -- CodeAnt on #811: cancelled while Stripe was making the schedule or setting its phases: no phases, no plan version;
  -- the schedule Stripe made is released (key release:<change id>), so it never switches the plan
  if c.status = 'cancelled' then
    if r.path = '/v1/subscription_schedules' then
      perform public.zella_stripe_link_add(r.stripe_id, 'schedule', r.business_id, (r.response ->> 'livemode')::boolean, 'plan_change', c.id, null);
      update public.billing_plan_changes set stripe_schedule_id = r.stripe_id, updated_at = now() where id = c.id returning * into c;
    end if;
    if c.stripe_schedule_id is not null then
      perform public.zella_billing_outbox_add(c.business_id, 'schedule_release', 'release:' || c.id, 'POST',
        '/v1/subscription_schedules/' || c.stripe_schedule_id || '/release', '{}'::jsonb, 'plan_change', c.id);
    end if;
    return;
  end if;
  if r.path = '/v1/subscription_schedules' then
    perform public.zella_stripe_link_add(r.stripe_id, 'schedule', r.business_id, (r.response ->> 'livemode')::boolean, 'plan_change', c.id, null);
    update public.billing_plan_changes set stripe_schedule_id = r.stripe_id, updated_at = now() where id = c.id returning * into c;
    perform public.zella_billing_outbox_add(c.business_id, 'schedule', 'downgrade:' || c.id || ':phases', 'POST', '/v1/subscription_schedules/' || r.stripe_id,
      jsonb_build_object('end_behavior', 'release', 'phases', public.zella_extra_schedule_phases(c)), 'plan_change', c.id);
  else
    update public.billing_plan_changes set status = 'scheduled', updated_at = now() where id = c.id and status = 'preparing';
    if found then
      select * into s from public.subscriptions where id = c.subscription_id;
      perform public.zella_plan_change_write_version(c.id, s.current_period_end);
      perform public.zella_notify_owners(c.business_id, 'plan_downgrade', 'Your plan changes at your next renewal', 'Your current plan stays until the end of this period.', 'info', 'settings');
      perform public.zella_plan_change_tell_team(c.id, 'scheduled');
    end if;
  end if;
end $$;

create or replace function public.zella_extra_schedule_phases(c public.billing_plan_changes) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_array(
    jsonb_build_object('items', jsonb_build_array(jsonb_build_object('price', o.stripe_id, 'quantity', 1)) || e.items, 'start_date', extract(epoch from s.current_period_start)::bigint, 'end_date', extract(epoch from s.current_period_end)::bigint),
    jsonb_build_object('items', jsonb_build_array(jsonb_build_object('price', n.stripe_id, 'quantity', 1)) || e.items, 'iterations', 1))
    from public.subscriptions s
    cross join lateral (select stripe_id from public.billing_stripe_links where local_id = c.from_plan_id and local_kind = 'plan_price') o
    -- zella_plan_change_on_effect: the change's own Price (a change before that file: its version's Price)
    cross join lateral (select coalesce(c.to_stripe_price, (select stripe_id from public.billing_stripe_links where local_id = c.to_plan_id and local_kind = 'plan_price')) as stripe_id) n
    cross join lateral (select coalesce(jsonb_agg(jsonb_build_object('price', p, 'quantity', q) order by p), '[]'::jsonb) items
                          from (select stripe_price p, count(*) q from public.billing_extra_lines where business_id = c.business_id and status = 'active' group by stripe_price) t) e
   where s.id = c.subscription_id;
$$;

create or replace function public.zella_stripe_on_customer_subscription_updated(e public.billing_events, o jsonb) returns text
language plpgsql security definer set search_path = public as $$
declare l public.billing_stripe_links := public.zella_stripe_link(o ->> 'id', 'subscription'); s public.subscriptions; v_to text; v_plan jsonb; i jsonb;
begin
  if l.stripe_id is null then raise exception 'WAITING: subscription % is not linked yet', o ->> 'id'; end if;
  select * into s from public.subscriptions where business_id = l.business_id for update;
  if s.id is null then raise exception 'WAITING: no local subscription'; end if;
  if s.external_subscription_id is distinct from o ->> 'id' then return 'ignored'; end if;   -- an earlier, replaced Stripe subscription
  if s.billing_event_at is not null and e.event_created_at < s.billing_event_at then return 'older'; end if;
  select it into v_plan from jsonb_array_elements(coalesce(o #> '{items,data}', '[]'::jsonb)) it
   where exists (select 1 from public.billing_stripe_links k where k.stripe_id = coalesce(it #>> '{price,id}', it ->> 'price') and k.kind = 'price'
                   and k.business_id = l.business_id and k.local_kind = 'plan_price') limit 1;
  if v_plan is null and jsonb_array_length(coalesce(o #> '{items,data}', '[]'::jsonb)) = 1 then v_plan := o #> '{items,data,0}'; end if;
  -- the saved card's brand and last 4 digits only, when Stripe sent the payment method (never more, NN-9)
  update public.subscriptions set metadata = (case when jsonb_typeof(o -> 'default_payment_method') = 'object' then metadata - 'card_brand' - 'card_last4' else metadata end)
           || jsonb_strip_nulls(jsonb_build_object('card_brand', left(o #>> '{default_payment_method,card,brand}', 20),
                                                   'card_last4', substring(o #>> '{default_payment_method,card,last4}' from '^[0-9]{4}$')))
   where id = s.id;
  update public.subscriptions set metadata = metadata || jsonb_strip_nulls(jsonb_build_object('stripe_status', o ->> 'status',
           'cancel_at_period_end', (o ->> 'cancel_at_period_end')::boolean, 'stripe_trial_end', o ->> 'trial_end',
           'default_payment_method', coalesce(o #>> '{default_payment_method,id}', o ->> 'default_payment_method'),
           'days_until_due', (o ->> 'days_until_due')::int, 'stripe_item', v_plan ->> 'id', 'stripe_price', coalesce(v_plan #>> '{price,id}', v_plan ->> 'price'),
           -- R4: automatic payment on or off, as Stripe has it
           'collection_method', case when o ->> 'collection_method' in ('charge_automatically', 'send_invoice') then o ->> 'collection_method' end)),
         billing_event_at = greatest(coalesce(billing_event_at, e.event_created_at), e.event_created_at), updated_at = now()
   where id = s.id;
  for i in select * from jsonb_array_elements(coalesce(o #> '{items,data}', '[]'::jsonb)) loop
    update public.billing_extra_lines set stripe_item = i ->> 'id', updated_at = now()
     where business_id = l.business_id and stripe_price = coalesce(i #>> '{price,id}', i ->> 'price') and stripe_item is null and status in ('active', 'ending');
  end loop;
  v_to := case o ->> 'status' when 'past_due' then 'past_due' when 'unpaid' then 'past_due' else null end;   -- active comes only from a paid invoice
  if v_to is not null and s.status <> v_to and public.zella_subscription_transition_ok(s.status, v_to) then
    update public.subscriptions set status = v_to, past_due_since = coalesce(past_due_since, now()) where id = s.id;
  end if;
  perform public.zella_stripe_cancel_check(e, o);   -- the owner's latest cancel choice against Stripe's
  perform public.zella_stripe_autopay_check(e, o);   -- the owner's latest Auto pay choice against Stripe's
  -- a scheduled downgrade has taken effect once Stripe bills its lower Price: it is finished, and no longer blocks a change
  -- (zella_plan_change_on_effect: the change's own Price)
  update public.billing_plan_changes c set status = 'applied', updated_at = now()
   where c.subscription_id = s.id and c.status = 'scheduled'
     and coalesce(c.to_stripe_price, (select k.stripe_id from public.billing_stripe_links k where k.local_id = c.to_plan_id and k.local_kind = 'plan_price'))
         = coalesce(v_plan #>> '{price,id}', v_plan ->> 'price');
  update public.billing_events set business_id = l.business_id, subscription_id = s.id where id = e.id;
  return 'applied';
end $$;

create or replace function public.zella_admin_plan_change_cancel(p_change_id uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null or not public.zella_admin_can('billing.manage') then raise exception 'NOT_ALLOWED'; end if;
  if p_reason is null or length(trim(p_reason)) < 5 then raise exception 'REASON_REQUIRED'; end if;
  if not public.zella_payments_live() then raise exception 'PAYMENTS_NOT_LIVE'; end if;
  return public.zella_plan_change_release(p_change_id, p_reason, auth.uid());
end $$;

-- Stripe released the schedule: the downgrade is cancelled and the old plan restored (when its version was written).
-- Released after the lower plan already started: nothing is restored by guesswork, a person is alerted.
create or replace function public.zella_stripe_after_schedule_release(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
declare c public.billing_plan_changes; nv public.business_plans;
begin
  update public.billing_plan_changes set status = 'cancelled', updated_at = now() where id = r.local_id and status = 'scheduled' returning * into c;
  if c.id is null then return; end if;
  select * into nv from public.business_plans where id = c.to_plan_id;
  if nv.id is not null and c.to_values is not null and nv.effective_from <= now() then
    perform public.zella_platform_alert('plan_change_restore_late', 'A cancelled downgrade had already started',
      'Stripe released the schedule after the smaller plan started. Check the plan Stripe bills against the plan in force.', 'warning',
      c.business_id, 'plan_change_restore_late:' || c.id, jsonb_build_object('change_id', c.id));
  else
    perform public.zella_plan_change_restore(c.id);
  end if;
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 5. Rights: new parts server only; the replaced functions keep their grants (create or replace keeps them)
-- ---------------------------------------------------------------------------------------------------------------
do $$ declare f text; begin
  foreach f in array array['zella_plan_change_target(uuid,text,business_plans)', 'zella_plan_change_begin(uuid,text,text,text,uuid)',
    'zella_plan_change_write_version(uuid,timestamp with time zone)', 'zella_plan_change_restore(uuid)', 'zella_plan_change_tell_team(uuid,text)',
    'zella_plan_change_release(uuid,text,uuid)', 'zella_plan_change_subscription_ok(uuid)', 'zella_plan_change_cancel_preparing(uuid,uuid,text,text)'] loop
    execute format('revoke all on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
end $$;

-- this file's versions, checked after they are made (a partial apply never commits)
do $$
declare s text;
  mine constant jsonb := '{
    "public.zella_billing_plan_current(uuid)": "f43971ed6a43fadfef9c775609be3137",
    "public.zella_admin_plan_change_start(uuid,uuid,text)": "d0dd9a5b2aeaeb83933ddecfdb060447",
    "public.zella_plan_change_next(uuid)": "b49324e68a9692d596db2af4e91515a6",
    "public.zella_stripe_after_change_price(billing_outbox)": "f4c3963e3f3bfcd631d2ac8ee5137a4d",
    "public.zella_owner_plan_change(uuid)": "0f2e6adb87e272b6b08d692d0a5a9230",
    "public.zella_owner_plan_change_confirm(uuid,uuid)": "d42877cb47dc7d92d678690128501918",
    "public.zella_stripe_grant_plan_change_paid(jsonb,jsonb)": "cf56504c05ab69677dc3d174228e8880",
    "public.zella_stripe_after_schedule(billing_outbox)": "39cce7f21d0fed2ad34d8d7274434845",
    "public.zella_extra_schedule_phases(billing_plan_changes)": "0a2f0c0b7bb2086fe045c29ed04cb60a",
    "public.zella_stripe_on_customer_subscription_updated(billing_events,jsonb)": "f3cc69be3959cba672e57684a2108ff6",
    "public.zella_admin_plan_change_cancel(uuid,text)": "d6c7c8c0ee8d818ee6efa6fa88446a7b",
    "public.zella_stripe_after_schedule_release(billing_outbox)": "f7e0e7aa59b1d788786f93d12808fe0d",
    "public.zella_plan_change_target(uuid,text,business_plans)": "f0fb2dd46f1f07c64b74c274adce9e79",
    "public.zella_plan_change_begin(uuid,text,text,text,uuid)": "21a11af44806c6f33327e7ed3cf9293a",
    "public.zella_plan_change_write_version(uuid,timestamp with time zone)": "01785dc7ab1dfd5361ff7bdd5088961c",
    "public.zella_plan_change_restore(uuid)": "9c5bdc3a89c305ca8d6504aa913befac",
    "public.zella_plan_change_tell_team(uuid,text)": "70e16d34d7bbe26afe655d37a6b5fc48",
    "public.zella_plan_change_release(uuid,text,uuid)": "8241a58ea2b8519e49b97d9636581bce",
    "public.zella_plan_change_cancel_preparing(uuid,uuid,text,text)": "f25ba757cc199d7fa53f5d02d394df8e",
    "public.zella_plan_change_subscription_ok(uuid)": "4156fcbd6f742f2d16f8519dd457b18b"
  }';
begin
  for s in select jsonb_object_keys(mine) loop
    if md5(pg_get_functiondef(s::regprocedure)) <> mine ->> s then raise exception 'PATCH_FAILED: %', s; end if;
  end loop;
end $$;

commit;
