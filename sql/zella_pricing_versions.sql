-- Zella Voice: the owner edits the price list from the admin (owner decision O5, 2 Dec 2026; BIL-1, BIZ-7, SEC-18, DB-13,
-- NN-3, NN-4). Before: a price change was a hand-written migration (docs/admin/PRICING_BUILD.md section 3).
-- Purpose:
--   1. Each price list version has a status: draft, scheduled, published (the one current version) or superseded, with
--      who created and published it, the scope chosen, an optional scheduled date and the version it was copied from.
--      Rows of a draft can be changed; every other version's rows stay frozen (zella_pricing_immutable_trg, replaced:
--      drafts editable, lifecycle columns of a version movable by these functions only, discounts still never edited).
--   2. Owner only, with a two step sign in, each step audited with the person and before and after:
--      zella_admin_pricing_draft_create (copies the current version into the next one, one draft at a time),
--      zella_admin_pricing_draft_save (plan fees and plan limits of the draft), zella_admin_pricing_draft_discard,
--      zella_admin_pricing_publish (scope new_only, the default: new businesses get the new prices at once and every
--      existing business keeps its saved price; or move_all: also a price change notice per business on Core, Nova or
--      Apex whose price changes, with the 12 month hold end and an effective date at least 30 days after the notice.
--      Records only: nothing is sent and no plan is changed here, NN-3), optionally on a scheduled date (the offers job
--      publishes it when due, zella_pricing_publish_due), with a second confirmation (the version typed again, SEC-18),
--      bound to what was reviewed (owner decision, 4 Dec 2026): the review's review_hash (zella_pricing_content_hash,
--      every row of the draft) must still match, so any edit after the review needs a new review (REVIEW_STALE),
--      and zella_admin_pricing_restore (roll back as a new forward publish: an earlier version's prices copied into a
--      new version and published for new businesses; scheduled notices of the version it replaces are cancelled).
--   3. Reads (billing.view and a two step sign in): zella_admin_pricing_review(version) (every change from the current
--      version, old to new, and the businesses on each plan) and zella_admin_pricing_history().
-- Not here (listed for the owner): moving businesses on their effective date (a later job; until then a notice records
-- the date only), price change emails (behind their own switch, off), editing add-ons, packs and overage in a draft
-- (they are copied unchanged; a later file).
-- Dependencies: sql/zella_pricing_v11.sql, sql/zella_plan_catalog_lock.sql, sql/zella_discount_controls.sql (built, not
-- applied: apply them first), zella_function_archive, zella_admin_require, zella_mfa_satisfied, zella_is_zella_owner.
-- Version guard (DB-3): zella_pricing_immutable_trg and zella_offers_tick must be the versions this file was written
-- against or this file's; new functions absent or this file's. Otherwise VERSION_MISMATCH and nothing changes.
-- Safe to run twice. Verify: tests/pricing_versions/run.sh. Rollback: sql/rollback/zella_pricing_versions_rollback.sql
-- (refuses once a version besides v11 or a notice exists, so no record is lost, DB-4).
-- Needs the owner's approval before it is applied to production (NN-4). Nothing here calls Stripe or sends a message.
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

create or replace function pg_temp.zella_pricing_versions_swap(p_sig text, p_md5 text, p_old text, p_new text) returns void
language plpgsql as $$
declare d text := pg_get_functiondef(p_sig::regprocedure);
begin
  if position(p_new in d) > 0 then return; end if;
  if md5(d) <> p_md5 and not exists (select 1 from public.zella_function_archive a where a.migration = 'zella_pricing_versions'
                                       and a.signature = p_sig and a.definition_md5 = p_md5) then
    raise exception 'VERSION_MISMATCH: % is not a version this file was written for', p_sig;
  end if;
  if (length(d) - length(replace(d, p_old, ''))) / length(p_old) <> 1 then raise exception 'VERSION_MISMATCH: % block not found once', p_sig; end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  values ('zella_pricing_versions', p_sig, d, md5(d)) on conflict (migration, signature) do nothing;
  execute replace(d, p_old, p_new);
end $$;

do $$
declare s text;
  changed constant jsonb := '{
    "public.zella_pricing_immutable_trg()": ["b3d38bce56cfdb3d4ef25a8cc6f68783", "36761562f15321a3eeda9d9d570b2cae"],
    "public.zella_offers_tick(text)": ["b201020bb3cf8ae10964b90e300993dd", "4d46fdda4548d70e1445c7d0b5e3c46b"]
  }';
  owned constant text[] := array['public.zella_admin_pricing_draft_create(text)', 'public.zella_admin_pricing_draft_save(text,jsonb)',
    'public.zella_admin_pricing_draft_discard(text)', 'public.zella_admin_pricing_publish(text,text,timestamp with time zone,text,text)', 'public.zella_pricing_content_hash(text)',
    'public.zella_admin_pricing_restore(text,text)', 'public.zella_admin_pricing_review(text)', 'public.zella_admin_pricing_history()',
    'public.zella_pricing_publish_now(text,uuid)', 'public.zella_pricing_publish_due()', 'public.zella_pricing_copy(text,text)',
    'public.zella_pricing_owner()'];
begin
  if to_regclass('public.pricing_catalog_versions') is null or to_regprocedure('public.zella_plan_evaluate_internal(jsonb)') is null
     or to_regprocedure('public.zella_offer_hold_may_lapse(uuid,timestamp with time zone)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_pricing_v11.sql, sql/zella_plan_catalog_lock.sql and sql/zella_discount_controls.sql first';
  end if;
  for s in select jsonb_object_keys(changed) loop
    if md5(pg_get_functiondef(s::regprocedure)) not in (changed -> s ->> 0, changed -> s ->> 1) then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', s;
    end if;
  end loop;
  if exists (select 1 from unnest(owned) f where to_regprocedure(f) is not null)
     and not exists (select 1 from public.zella_function_archive where migration = 'zella_pricing_versions') then
    raise exception 'VERSION_MISMATCH: a function this file makes already exists';
  end if;
  -- the trigger function is replaced whole below: archive the original first
  if md5(pg_get_functiondef('public.zella_pricing_immutable_trg()'::regprocedure)) = 'b3d38bce56cfdb3d4ef25a8cc6f68783' then
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_pricing_versions', 'public.zella_pricing_immutable_trg()', pg_get_functiondef('public.zella_pricing_immutable_trg()'::regprocedure),
            'b3d38bce56cfdb3d4ef25a8cc6f68783') on conflict (migration, signature) do nothing;
  end if;
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 1. Version lifecycle and price change notices
-- ---------------------------------------------------------------------------------------------------------------
alter table public.pricing_catalog_versions add column if not exists status text not null default 'published';
alter table public.pricing_catalog_versions add column if not exists based_on text references public.pricing_catalog_versions (version);
alter table public.pricing_catalog_versions add column if not exists created_by uuid;
alter table public.pricing_catalog_versions add column if not exists created_at timestamptz not null default now();
alter table public.pricing_catalog_versions add column if not exists published_by uuid;
alter table public.pricing_catalog_versions add column if not exists publish_scope text;
alter table public.pricing_catalog_versions add column if not exists scheduled_for timestamptz;
alter table public.pricing_catalog_versions add column if not exists superseded_at timestamptz;
alter table public.pricing_catalog_versions add column if not exists note text;
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'pricing_catalog_versions_status_check') then
    alter table public.pricing_catalog_versions add constraint pricing_catalog_versions_status_check
      check (status in ('draft', 'scheduled', 'published', 'superseded') and (is_current = (status = 'published'))
             and (publish_scope is null or publish_scope in ('new_only', 'move_all')) and (note is null or length(note) <= 500));
  end if;
end $$;
create unique index if not exists pricing_catalog_versions_one_draft_idx on public.pricing_catalog_versions ((true)) where status in ('draft', 'scheduled');

create table if not exists public.price_change_notices (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses (id) on delete cascade,
  from_version text references public.pricing_catalog_versions (version),
  to_version text not null references public.pricing_catalog_versions (version),
  plan_id uuid,
  tier text not null,
  billing_interval text not null,
  old_price_minor bigint not null,
  new_price_minor bigint not null,
  currency text not null default 'USD',
  notice_recorded_at timestamptz not null default now(),
  hold_until timestamptz not null,           -- the price list's 12 month hold of the business's current price
  effective_at timestamptz not null,         -- never sooner than 30 days after the notice, nor before the hold ends
  status text not null default 'scheduled' check (status in ('scheduled', 'cancelled', 'applied')),
  cancelled_reason text check (cancelled_reason is null or length(cancelled_reason) <= 200),
  check (effective_at >= notice_recorded_at + interval '30 days' and effective_at >= hold_until),
  unique (business_id, to_version)
);
create index if not exists price_change_notices_status_idx on public.price_change_notices (status, effective_at);
alter table public.price_change_notices enable row level security;
revoke all on public.price_change_notices from public, anon, authenticated;
grant all on public.price_change_notices to service_role;

-- ---------------------------------------------------------------------------------------------------------------
-- 2. Frozen rows, except a draft's (replaces v11's trigger function; the same function guards discounts, never edited)
-- ---------------------------------------------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.zella_pricing_immutable_trg()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
declare r record; v text;
begin
  -- zella_pricing_versions (O5): a draft's rows can change; a version's lifecycle columns move only through the owner's
  -- functions (they set zella.pricing_lifecycle for their transaction); everything else is frozen
  if tg_table_name = 'pricing_catalog_versions' then
    if tg_op = 'UPDATE' and current_setting('zella.pricing_lifecycle', true) = 'on'
       and (to_jsonb(new) - array['status', 'is_current', 'published_at', 'published_by', 'publish_scope', 'scheduled_for', 'superseded_at'])
           = (to_jsonb(old) - array['status', 'is_current', 'published_at', 'published_by', 'publish_scope', 'scheduled_for', 'superseded_at']) then
      return new;
    end if;
    if tg_op = 'DELETE' and old.status = 'draft' and current_setting('zella.pricing_lifecycle', true) = 'on' then return old; end if;
  elsif tg_table_name <> 'business_plan_discounts' then
    r := case when tg_op = 'DELETE' then old else new end;
    v := to_jsonb(r) ->> 'catalog_version';
    if (select status from public.pricing_catalog_versions where version = v) = 'draft'
       and (tg_op = 'DELETE' or to_jsonb(old) ->> 'catalog_version' = v) then
      return case when tg_op = 'DELETE' then old else new end;
    end if;
  end if;
  raise exception 'IMMUTABLE: % rows are never changed', tg_table_name;
end $function$;

-- ---------------------------------------------------------------------------------------------------------------
-- 3. Helpers (server only)
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_pricing_owner() returns uuid
language plpgsql stable security definer set search_path = public as $$
declare v_uid uuid := public.zella_admin_require('billing.view');
begin
  if not public.zella_is_zella_owner() then raise exception 'OWNER_ONLY'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  return v_uid;
end $$;

-- copies every catalog row of one version into another (the version row must exist)
create or replace function public.zella_pricing_copy(p_from text, p_to text) returns void
language plpgsql security definer set search_path = public as $$
declare t text;
begin
  foreach t in array array['pricing_plans', 'pricing_plan_limits', 'pricing_addons', 'pricing_addon_plans', 'pricing_overage',
                           'pricing_automation_packs', 'pricing_automation_pack_plans', 'pricing_automations'] loop
    execute format('insert into public.%1$I select (jsonb_populate_record(null::public.%1$I, to_jsonb(x) || jsonb_build_object(''catalog_version'', $2))).*
                      from public.%1$I x where x.catalog_version = $1', t) using p_from, p_to;
  end loop;
end $$;

-- makes a version current now: the old one superseded; with move_all, a notice per business whose locked price changes
create or replace function public.zella_pricing_publish_now(p_version text, p_by uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare cur public.pricing_catalog_versions; nv public.pricing_catalog_versions; n int := 0;
begin
  perform set_config('zella.pricing_lifecycle', 'on', true);
  select * into cur from public.pricing_catalog_versions where is_current for update;
  select * into nv from public.pricing_catalog_versions where version = p_version for update;
  update public.pricing_catalog_versions set status = 'superseded', is_current = false, superseded_at = now() where version = cur.version;
  update public.pricing_catalog_versions set status = 'published', is_current = true, published_at = now(), published_by = coalesce(p_by, published_by)
   where version = p_version;
  if nv.publish_scope = 'move_all' then
    insert into public.price_change_notices (business_id, from_version, to_version, plan_id, tier, billing_interval, old_price_minor, new_price_minor,
                                             hold_until, effective_at)
    select b.business_id, b.catalog_version, p_version, b.id, b.tier, b.billing_interval, b.price_cents, np.price,
           b.effective_from + interval '12 months', greatest(now() + interval '30 days', b.effective_from + interval '12 months')
      from public.businesses x
      cross join lateral public.zella_billing_plan_current(x.id) b
      join lateral (select case when b.billing_interval = 'yearly' then pp.yearly_price_cents else pp.monthly_price_cents end as price
                      from public.pricing_plans pp where pp.catalog_version = p_version and pp.tier = b.tier) np on true
     where b.id is not null and b.tier in ('core', 'nova', 'apex') and np.price is distinct from b.price_cents
    on conflict (business_id, to_version) do nothing;
    get diagnostics n = row_count;
  end if;
  insert into public.audit_logs (user_id, action, entity_type, old_data, new_data)
  values (p_by, 'pricing.version_published', 'pricing_catalog_version',
          jsonb_build_object('current_version', cur.version),
          jsonb_build_object('current_version', p_version, 'scope', nv.publish_scope, 'notices', n, 'scheduled_for', nv.scheduled_for));
  return jsonb_build_object('version', p_version, 'replaced', cur.version, 'scope', nv.publish_scope, 'notices', n);
end $$;

-- the offers job publishes a scheduled version once its date has come (ARC-5)
create or replace function public.zella_pricing_publish_due() returns jsonb
language plpgsql security definer set search_path = public as $$
declare v public.pricing_catalog_versions;
begin
  select * into v from public.pricing_catalog_versions where status = 'scheduled' and scheduled_for <= now() for update skip locked;
  if v.version is null then return null; end if;
  perform public.zella_platform_alert('price_list_published', 'A new price list is now current', 'Version ' || v.version || ' was published on its scheduled date.',
    'info', null, 'price_list:' || v.version, '{}'::jsonb);
  return public.zella_pricing_publish_now(v.version, v.published_by);
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 4. The owner's steps (owner + two step sign in; each audited with the person, before and after)
-- ---------------------------------------------------------------------------------------------------------------
-- Codes (all): NOT_ALLOWED, OWNER_ONLY, MFA_REQUIRED, INVALID_INPUT, NOT_FOUND, DRAFT_EXISTS, NOT_DRAFT, CONFIRM_MISMATCH.
create or replace function public.zella_admin_pricing_draft_create(p_note text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := public.zella_pricing_owner(); cur text; nv text;
begin
  if length(coalesce(p_note, '')) > 500 then raise exception 'INVALID_INPUT'; end if;
  perform pg_advisory_xact_lock(hashtextextended('zella_pricing_versions', 0));
  if exists (select 1 from public.pricing_catalog_versions where status in ('draft', 'scheduled')) then raise exception 'DRAFT_EXISTS'; end if;
  select version into cur from public.pricing_catalog_versions where is_current;
  select 'v' || (max(substr(version, 2)::int) + 1) into nv from public.pricing_catalog_versions;
  insert into public.pricing_catalog_versions (version, currency, is_current, status, based_on, created_by, published_at, note)
  values (nv, 'USD', false, 'draft', cur, v_uid, now(), nullif(btrim(p_note), ''));
  perform public.zella_pricing_copy(cur, nv);
  insert into public.audit_logs (user_id, action, entity_type, new_data)
  values (v_uid, 'pricing.draft_created', 'pricing_catalog_version', jsonb_build_object('version', nv, 'copied_from', cur));
  return jsonb_build_object('version', nv, 'based_on', cur, 'status', 'draft');
end $$;

-- p: { plans: { "<plan_code>": { monthly_price_cents?, yearly_price_cents?, setup_fee_cents?, limits?: { "<limit_key>": n | "unlimited" } } } }
-- Whole cents, 1 to 100,000,000; a limit a whole number or "unlimited" for a key the plan already states.
create or replace function public.zella_admin_pricing_draft_save(p_version text, p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := public.zella_pricing_owner(); pc text; f text; k text; pl jsonb; old_p public.pricing_plans; b jsonb := '{}'; a jsonb := '{}'; n int := 0;
begin
  -- the version row is locked before its status is read and stays locked to the end: a publish waits for this save, and
  -- a save that waits for a publish then sees it published (NOT_DRAFT) and writes nothing
  perform 1 from public.pricing_catalog_versions where version = p_version for update;
  if (select status from public.pricing_catalog_versions where version = p_version) is distinct from 'draft' then
    if not exists (select 1 from public.pricing_catalog_versions where version = p_version) then raise exception 'NOT_FOUND'; end if;
    raise exception 'NOT_DRAFT';
  end if;
  if p is null or jsonb_typeof(p -> 'plans') <> 'object' or exists (select 1 from jsonb_object_keys(p) x where x <> 'plans') then raise exception 'INVALID_INPUT'; end if;
  for pc, pl in select * from jsonb_each(p -> 'plans') loop
    select * into old_p from public.pricing_plans where catalog_version = p_version and plan_code = pc for update;
    if old_p.plan_code is null or jsonb_typeof(pl) <> 'object' then raise exception 'INVALID_INPUT'; end if;
    for f in select jsonb_object_keys(pl) loop
      if f in ('monthly_price_cents', 'yearly_price_cents', 'setup_fee_cents') then
        if jsonb_typeof(pl -> f) <> 'number' or (pl ->> f) !~ '^[0-9]{1,9}$' or (pl ->> f)::bigint > 100000000
           or ((pl ->> f)::bigint < 1 and f <> 'setup_fee_cents') or (f = 'yearly_price_cents' and old_p.yearly_price_cents is null) then
          raise exception 'INVALID_INPUT';
        end if;
        if (to_jsonb(old_p) -> f) is distinct from (pl -> f) then
          execute format('update public.pricing_plans set %I = $1 where catalog_version = $2 and plan_code = $3', f) using (pl ->> f)::bigint, p_version, pc;
          b := b || jsonb_build_object(pc || '.' || f, to_jsonb(old_p) -> f); a := a || jsonb_build_object(pc || '.' || f, pl -> f); n := n + 1;
        end if;
      elsif f = 'limits' and jsonb_typeof(pl -> f) = 'object' then
        for k in select jsonb_object_keys(pl -> f) loop
          if not exists (select 1 from public.pricing_plan_limits where catalog_version = p_version and plan_code = pc and limit_key = k)
             or not (pl -> f ->> k = 'unlimited' or (jsonb_typeof(pl -> f -> k) = 'number' and (pl -> f ->> k) ~ '^[0-9]{1,12}$')) then
            raise exception 'INVALID_INPUT';
          end if;
          b := b || coalesce((select jsonb_build_object(pc || '.' || k, case when unlimited then '"unlimited"'::jsonb else to_jsonb(value) end)
                                from public.pricing_plan_limits where catalog_version = p_version and plan_code = pc and limit_key = k
                                 and (case when unlimited then '"unlimited"'::jsonb else to_jsonb(value) end) is distinct from (pl -> f -> k)), '{}');
          update public.pricing_plan_limits set unlimited = (pl -> f ->> k = 'unlimited'),
                 value = case when pl -> f ->> k = 'unlimited' then null else (pl -> f ->> k)::bigint end
           where catalog_version = p_version and plan_code = pc and limit_key = k
             and (case when unlimited then '"unlimited"'::jsonb else to_jsonb(value) end) is distinct from (pl -> f -> k);
          if found then a := a || jsonb_build_object(pc || '.' || k, pl -> f -> k); n := n + 1; end if;
        end loop;
      else
        raise exception 'INVALID_INPUT';
      end if;
    end loop;
  end loop;
  if n > 0 then
    insert into public.audit_logs (user_id, action, entity_type, old_data, new_data)
    values (v_uid, 'pricing.draft_changed', 'pricing_catalog_version', b || jsonb_build_object('version', p_version), a || jsonb_build_object('version', p_version));
  end if;
  return jsonb_build_object('version', p_version, 'changed', n);
end $$;

create or replace function public.zella_admin_pricing_draft_discard(p_version text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := public.zella_pricing_owner(); t text; v public.pricing_catalog_versions;
begin
  select * into v from public.pricing_catalog_versions where version = p_version for update;
  if v.version is null then raise exception 'NOT_FOUND'; end if;
  if v.status not in ('draft', 'scheduled') then raise exception 'NOT_DRAFT'; end if;
  perform set_config('zella.pricing_lifecycle', 'on', true);
  if v.status = 'scheduled' then update public.pricing_catalog_versions set status = 'draft', scheduled_for = null, publish_scope = null where version = p_version; end if;
  foreach t in array array['pricing_automations', 'pricing_automation_pack_plans', 'pricing_automation_packs', 'pricing_overage',
                           'pricing_addon_plans', 'pricing_addons', 'pricing_plan_limits', 'pricing_plans'] loop
    execute format('delete from public.%I where catalog_version = $1', t) using p_version;
  end loop;
  delete from public.pricing_catalog_versions where version = p_version;
  insert into public.audit_logs (user_id, action, entity_type, old_data)
  values (v_uid, 'pricing.draft_discarded', 'pricing_catalog_version', jsonb_build_object('version', p_version, 'status', v.status, 'scheduled_for', v.scheduled_for));
  return jsonb_build_object('version', p_version, 'discarded', true);
end $$;

-- publish a draft now or on a date; scope new_only (default) or move_all; p_confirm must repeat the version (SEC-18)
-- a fingerprint of every row of one price list version (each catalog table, without the version column), so publication
-- is bound to exactly what was reviewed (server only)
create or replace function public.zella_pricing_content_hash(p_version text) returns text
language plpgsql stable security definer set search_path = public as $$
declare t text; v text; acc text := '';
begin
  foreach t in array array['pricing_plans', 'pricing_plan_limits', 'pricing_addons', 'pricing_addon_plans', 'pricing_overage',
                           'pricing_automation_packs', 'pricing_automation_pack_plans', 'pricing_automations'] loop
    if to_regclass('public.' || t) is null then continue; end if;
    execute format('select coalesce(string_agg(x::text, ''|'' order by x::text), '''') from (select to_jsonb(y) - ''catalog_version'' as x '
                   || 'from public.%I y where catalog_version = $1) z', t) into v using p_version;
    acc := acc || t || ':' || md5(v) || ';';
  end loop;
  return md5(acc);
end $$;

create or replace function public.zella_admin_pricing_publish(p_version text, p_scope text default 'new_only', p_scheduled_for timestamptz default null,
                                                              p_confirm text default null, p_review_hash text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := public.zella_pricing_owner(); v public.pricing_catalog_versions;
begin
  if coalesce(p_scope, 'new_only') not in ('new_only', 'move_all') or (p_scheduled_for is not null and p_scheduled_for <= now() + interval '5 minutes')
     or p_scheduled_for > now() + interval '1 year' then raise exception 'INVALID_INPUT'; end if;
  perform pg_advisory_xact_lock(hashtextextended('zella_pricing_versions', 0));
  select * into v from public.pricing_catalog_versions where version = p_version for update;
  if v.version is null then raise exception 'NOT_FOUND'; end if;
  if v.status <> 'draft' then raise exception 'NOT_DRAFT'; end if;
  if p_confirm is distinct from p_version then raise exception 'CONFIRM_MISMATCH'; end if;
  -- what is published is what was reviewed: the draft's rows are read under the version row lock (a draft save waits)
  if p_review_hash is null or p_review_hash is distinct from public.zella_pricing_content_hash(p_version) then raise exception 'REVIEW_STALE'; end if;
  perform set_config('zella.pricing_lifecycle', 'on', true);
  update public.pricing_catalog_versions set publish_scope = coalesce(p_scope, 'new_only'), published_by = v_uid,
         scheduled_for = p_scheduled_for, status = case when p_scheduled_for is null then status else 'scheduled' end
   where version = p_version;
  if p_scheduled_for is not null then
    insert into public.audit_logs (user_id, action, entity_type, old_data, new_data)
    values (v_uid, 'pricing.version_scheduled', 'pricing_catalog_version', jsonb_build_object('version', p_version, 'status', 'draft'),
            jsonb_build_object('version', p_version, 'status', 'scheduled', 'scheduled_for', p_scheduled_for, 'scope', coalesce(p_scope, 'new_only')));
    return jsonb_build_object('version', p_version, 'status', 'scheduled', 'scheduled_for', p_scheduled_for, 'scope', coalesce(p_scope, 'new_only'));
  end if;
  return public.zella_pricing_publish_now(p_version, v_uid) || jsonb_build_object('status', 'published');
end $$;

-- roll back as a forward publish: an earlier version's rows copied into a new version, published for new businesses;
-- scheduled notices of the version it replaces are cancelled (nobody is moved to a price that no longer applies)
create or replace function public.zella_admin_pricing_restore(p_version text, p_confirm text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := public.zella_pricing_owner(); cur text; nv text; n int; r jsonb;
begin
  perform pg_advisory_xact_lock(hashtextextended('zella_pricing_versions', 0));
  if not exists (select 1 from public.pricing_catalog_versions where version = p_version and status in ('published', 'superseded')) then raise exception 'NOT_FOUND'; end if;
  if p_confirm is distinct from p_version then raise exception 'CONFIRM_MISMATCH'; end if;
  if exists (select 1 from public.pricing_catalog_versions where status in ('draft', 'scheduled')) then raise exception 'DRAFT_EXISTS'; end if;
  select version into cur from public.pricing_catalog_versions where is_current;
  if cur = p_version then raise exception 'INVALID_INPUT'; end if;
  select 'v' || (max(substr(version, 2)::int) + 1) into nv from public.pricing_catalog_versions;
  insert into public.pricing_catalog_versions (version, currency, is_current, status, based_on, created_by, published_at, publish_scope, note)
  values (nv, 'USD', false, 'draft', p_version, v_uid, now(), 'new_only', 'Restores the prices of ' || p_version);
  perform public.zella_pricing_copy(p_version, nv);
  update public.price_change_notices set status = 'cancelled', cancelled_reason = 'Price list restored to ' || p_version
   where to_version = cur and status = 'scheduled';
  get diagnostics n = row_count;
  insert into public.audit_logs (user_id, action, entity_type, old_data, new_data)
  values (v_uid, 'pricing.version_restored', 'pricing_catalog_version', jsonb_build_object('current_version', cur),
          jsonb_build_object('restored_from', p_version, 'new_version', nv, 'notices_cancelled', n));
  r := public.zella_pricing_publish_now(nv, v_uid);
  return r || jsonb_build_object('restored_from', p_version, 'notices_cancelled', n, 'status', 'published');
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 5. Reads (billing.view and a two step sign in)
-- ---------------------------------------------------------------------------------------------------------------
-- every change from the current version, old to new, and the businesses on each plan (with a saved plan on that tier)
create or replace function public.zella_admin_pricing_review(p_version text) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare cur text; v public.pricing_catalog_versions; ch jsonb; t text; d jsonb; n_cnt int;
begin
  perform public.zella_admin_require('billing.view');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  select * into v from public.pricing_catalog_versions where version = p_version;
  if v.version is null then raise exception 'NOT_FOUND'; end if;
  select version into cur from public.pricing_catalog_versions where is_current;
  -- plans: fees one by one
  select coalesce(jsonb_agg(jsonb_build_object('plan_code', n.plan_code, 'field', f.k, 'old', to_jsonb(o) -> f.k, 'new', to_jsonb(n) -> f.k) order by n.sort_order, f.k), '[]')
    into ch
    from public.pricing_plans n join public.pricing_plans o on o.catalog_version = cur and o.plan_code = n.plan_code
    cross join (values ('monthly_price_cents'), ('yearly_price_cents'), ('setup_fee_cents')) f(k)
   where n.catalog_version = p_version and (to_jsonb(o) -> f.k) is distinct from (to_jsonb(n) -> f.k);
  -- limits
  ch := ch || coalesce((select jsonb_agg(jsonb_build_object('plan_code', coalesce(n.plan_code, o.plan_code), 'field', coalesce(n.limit_key, o.limit_key),
              'old', case when o.plan_code is null then null when o.unlimited then '"unlimited"'::jsonb else to_jsonb(o.value) end,
              'new', case when n.plan_code is null then null when n.unlimited then '"unlimited"'::jsonb else to_jsonb(n.value) end)
            order by coalesce(n.plan_code, o.plan_code), coalesce(n.limit_key, o.limit_key))
         from (select * from public.pricing_plan_limits where catalog_version = p_version) n
         full join (select * from public.pricing_plan_limits where catalog_version = cur) o on o.plan_code = n.plan_code and o.limit_key = n.limit_key
        where n.plan_code is null or o.plan_code is null or n.unlimited <> o.unlimited or n.value is distinct from o.value), '[]');
  -- other tables: rows that differ, counted (they are copied unchanged by the draft editor)
  d := '{}';
  foreach t in array array['pricing_addons', 'pricing_addon_plans', 'pricing_overage', 'pricing_automation_packs', 'pricing_automation_pack_plans', 'pricing_automations'] loop
    execute format('select count(*) from ((select to_jsonb(x) - ''catalog_version'' from public.%1$I x where catalog_version = $1)
                      except (select to_jsonb(y) - ''catalog_version'' from public.%1$I y where catalog_version = $2)) z', t) into n_cnt using p_version, cur;
    d := d || jsonb_build_object(t, n_cnt);
  end loop;
  return jsonb_build_object('version', p_version, 'status', v.status, 'current_version', cur, 'based_on', v.based_on, 'changes', ch,
    'review_hash', public.zella_pricing_content_hash(p_version),
    'other_rows_changed', d, 'businesses_by_plan', coalesce((select jsonb_object_agg(x.tier, x.n) from (
        select b.tier, count(*) as n from public.businesses z cross join lateral public.zella_billing_plan_current(z.id) b
         where b.id is not null group by b.tier) x), '{}'),
    'businesses_on_older_price', (select count(*) from public.businesses z cross join lateral public.zella_billing_plan_current(z.id) b
         where b.id is not null and b.catalog_version is distinct from cur and b.tier in ('core', 'nova', 'apex')),
    'note', 'New businesses get these prices at once; existing businesses keep their price unless you choose to move everyone, with 30 days'' notice after their 12 month hold.');
end $$;

create or replace function public.zella_admin_pricing_history() returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.zella_admin_require('billing.view');
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  return jsonb_build_object('versions', coalesce((select jsonb_agg(jsonb_build_object('version', v.version, 'status', v.status, 'is_current', v.is_current,
      'based_on', v.based_on, 'note', v.note, 'created_at', v.created_at,
      'created_by', (select jsonb_build_object('id', u.id, 'email', u.email) from auth.users u where u.id = v.created_by),
      'published_at', case when v.status in ('published', 'superseded') then v.published_at end,
      'published_by', (select jsonb_build_object('id', u.id, 'email', u.email) from auth.users u where u.id = v.published_by),
      'scope', v.publish_scope, 'scheduled_for', v.scheduled_for, 'superseded_at', v.superseded_at,
      'notices', jsonb_build_object('scheduled', (select count(*) from public.price_change_notices n where n.to_version = v.version and n.status = 'scheduled'),
                                    'cancelled', (select count(*) from public.price_change_notices n where n.to_version = v.version and n.status = 'cancelled')))
      order by substr(v.version, 2)::int desc) from public.pricing_catalog_versions v), '[]'));
end $$;

-- the offers job publishes a scheduled price list when due (zella_offers_tick, exact text replacement)
do $$ begin
  perform pg_temp.zella_pricing_versions_swap('public.zella_offers_tick(text)', 'b201020bb3cf8ae10964b90e300993dd',
    E'  perform public.zella_discount_approvals_sweep();\n',
    E'  perform public.zella_discount_approvals_sweep();\n'
    || E'  perform public.zella_pricing_publish_due();   /* zella_pricing_versions: a scheduled price list, when its date has come */\n');
end $$;

revoke all on function public.zella_pricing_owner() from public, anon, authenticated;
revoke all on function public.zella_pricing_copy(text, text) from public, anon, authenticated;
revoke all on function public.zella_pricing_publish_now(text, uuid) from public, anon, authenticated;
revoke all on function public.zella_pricing_publish_due() from public, anon, authenticated;
revoke all on function public.zella_admin_pricing_draft_create(text) from public, anon;
revoke all on function public.zella_admin_pricing_draft_save(text, jsonb) from public, anon;
revoke all on function public.zella_admin_pricing_draft_discard(text) from public, anon;
revoke all on function public.zella_admin_pricing_publish(text, text, timestamptz, text, text) from public, anon;
revoke all on function public.zella_pricing_content_hash(text) from public, anon, authenticated;
revoke all on function public.zella_admin_pricing_restore(text, text) from public, anon;
revoke all on function public.zella_admin_pricing_review(text) from public, anon;
revoke all on function public.zella_admin_pricing_history() from public, anon;
grant execute on function public.zella_admin_pricing_draft_create(text), public.zella_admin_pricing_draft_save(text, jsonb),
  public.zella_admin_pricing_draft_discard(text), public.zella_admin_pricing_publish(text, text, timestamptz, text, text),
  public.zella_admin_pricing_restore(text, text), public.zella_admin_pricing_review(text), public.zella_admin_pricing_history() to authenticated, service_role;

do $$
declare s text;
  changed constant jsonb := '{
    "public.zella_pricing_immutable_trg()": "36761562f15321a3eeda9d9d570b2cae",
    "public.zella_offers_tick(text)": "4d46fdda4548d70e1445c7d0b5e3c46b"
  }';
begin
  for s in select jsonb_object_keys(changed) loop
    if md5(pg_get_functiondef(s::regprocedure)) <> changed ->> s then raise exception 'VERSION_MISMATCH: % after the change is not this file''s version', s; end if;
  end loop;
end $$;

commit;
