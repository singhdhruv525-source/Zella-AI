-- Zella Voice: locations, step 4. Adding, renaming, pausing, resuming, closing and choosing the main location; the
-- plan's location allowance (LO1, LO2) and the refusal of a downgrade below the count (LO6); paid extra locations as a
-- request the owner or the partner approves (AA1, AA3, AA11); the closed location's number held 30 days, then the
-- business owner chooses (LO13); and the days an extra location is live, recorded as metered data only (LO5).
-- Nothing here changes what a receptionist knows or reaches the real world: no call, text, email, number purchase,
-- number release or charge. Stripe stays off.
-- Purpose:
--   1. Allowance (zella_location_allowance): included = the business's latest saved plan's locations (business_plans,
--      the plan the owner set; 1 with no plan: every business has its main location); extras from the current price
--      list (pricing_addon_plans, extra_location): Core none, Nova up to 2 at $39, Apex no limit at $39, Custom up to 5
--      at $20 (LO1). Its number is included in its price (LO2): no separate number line. used = locations not closed;
--      a paused location counts (LO6). Old base and pro plans: no extras.
--   2. zella_location_add(business, name, time_zone, address, copy_from, reason): only while the business is the LO14
--      pilot (zella_location_pilot_on), else LOCATIONS_NOT_ENABLED. Within the included count: the business's owner or
--      admin, or a platform admin with businesses.manage, a two step sign in and a reason (LO9); the new location starts
--      "setting_up", optionally copying another location's changed settings. Past it, where extras are allowed: only
--      the business's owner (AA3) or a platform admin (AA11) can ask; it becomes a location_requests row for the owner
--      or the partner to approve (zella_location_request_decide; zella_platform_is_approver, never the asker). Past the
--      plan's most: LOCATION_LIMIT_REACHED.
--   3. zella_location_rename (the main location only while the business is the pilot with the switch on:
--      MAIN_RENAME_NOT_ENABLED, owner decision 3 Dec 2026), zella_location_pause (until a date or until resumed; never the
--      last active location),
--      zella_location_resume, zella_location_make_main: owner or admin, or a platform admin with a reason.
--      zella_location_resume_due() resumes paused locations whose date has passed (database scheduled job, ARC-5).
--   4. zella_location_close(location, typed name, reason): the business's owner only, or a platform admin with a reason
--      (LO9, SEC-18). Refused while it is the main (MAIN_LOCATION: make another main first), while it has future bookings
--      (FUTURE_BOOKINGS), open callbacks (OPEN_CALLBACKS), members limited only to it (MEMBERS_ONLY_HERE) or, once
--      sql/zella_location_screens.sql is applied, active staff linked only to it (STAFF_ONLY_HERE): the business
--      chooses what happens to each first, nothing is cancelled for it (design "Close" steps 2 and 4). Its numbers are
--      held 30 days (location_number_holds); afterwards the hold shows as a decision for the business owner:
--      zella_location_number_decide(hold, keep | move | release, target, reason). keep = the main location, move = another
--      open location of the same business, release = recorded as asked for (a person releases it with the provider).
--      A number that moves to another business ends the old business's hold (number_left, trigger
--      zella_location_hold_number_left); a keep or move that changes no number row is refused (NUMBER_NOT_IN_BUSINESS).
--   5. location_extra_periods: an extra location is live from go-live (opened by sql/zella_location_go_live.sql) to the
--      end of the billing period it closes in (LO5); zella_location_extra_days(business, from, to) counts its days.
--   6. A trigger on business_plans refuses a new plan version whose most is below the business's open locations
--      (LOCATION_COUNT_OVER_PLAN, LO6). Every business has one location today, so no plan save changes.
-- Every write is audited with who, the business, before and after (DB-13). Stable codes (DB-12).
-- Dependencies: sql/zella_locations.sql, sql/zella_location_pilot.sql, sql/zella_pricing_v11.sql,
-- sql/zella_platform_approvers.sql; zella_billing_plan_current, zella_billing_period_bounds (live).
-- Version guard (DB-3): every function here must be absent or exactly this file's. Safe to run twice.
-- Verify: tests/location_lifecycle/run.sh. Rollback: sql/rollback/zella_location_lifecycle_rollback.sql (refuses while
-- requests, holds or extra periods exist: customer and billing data, DB-4).
-- Needs the owner's approval before it is applied to production (NN-4).
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- businesses and business_phone_numbers carry the voice and call path: wait at most 2 seconds for a lock on them, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';

do $$
declare f record;
  owned constant jsonb := '{
    "public.zella_location_limits(uuid,text,integer)": "918ee0fafde7d593714eae3518d19efe",
    "public.zella_location_allowance(uuid)": "16309d15281aaa6f7fa88c9c0ff5696e",
    "public.zella_location_create(uuid,text,text,jsonb,uuid,uuid,boolean)": "419bdefc1972aa2ab48a037dc3cf8bc7",
    "public.zella_location_add(uuid,text,text,jsonb,uuid,text)": "1ad31e887dc67d1c68e13a5103d83a42",
    "public.zella_location_request_decide(uuid,boolean,text)": "0adc52db4b28a5386b83f18d55e94f0b",
    "public.zella_location_request_cancel(uuid,text)": "538563159b1d967eb25a5e337c14dfab",
    "public.zella_location_requests(uuid)": "fd894352400973af1c965de4e9bc15f6",
    "public.zella_location_rename(uuid,text,text)": "6f5ae4fe5b308f8ff469221603123807",
    "public.zella_location_pause(uuid,timestamptz,text)": "f51fc152171cfedca781f7260a715088",
    "public.zella_location_resume(uuid,text)": "7d0a0180ada1456794293dcee6cb0b2b",
    "public.zella_location_resume_due()": "d8d92524522b11637daf3d34f457f60a",
    "public.zella_location_make_main(uuid,text)": "9cd5655a927b142eabc4b5ba5f8cb431",
    "public.zella_location_close(uuid,text,text)": "640d9aad66352f784285e22eda71389c",
    "public.zella_location_number_holds(uuid)": "fd42325d2b1e8591e442639cf0d426a5",
    "public.zella_location_number_decide(uuid,text,uuid,text)": "4303e8cbd499189998aa219b63ce4cf4",
    "public.zella_location_extra_open(uuid)": "f0df85e8b789e8050340ed016ee25a97",
    "public.zella_location_extra_days(uuid,date,date)": "5113c729c1ef1283d92b6a849b3e46f5",
    "public.zella_location_plan_guard_trg()": "ae3fa3f915ce978fa0b2204f6bce0331",
    "public.zella_location_hold_number_left_trg()": "8bb8123f993512cf99ac7d232aee85fb"
  }';
begin
  if to_regprocedure('public.zella_location_pilot_on(uuid)') is null or to_regprocedure('public.zella_location_actor(uuid,text[],text,text)') is null
     or to_regprocedure('public.zella_platform_is_approver(uuid)') is null or to_regclass('public.pricing_addon_plans') is null
     or to_regprocedure('public.zella_billing_plan_current(uuid)') is null or to_regprocedure('public.zella_billing_period_bounds(uuid,timestamptz)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_locations.sql, sql/zella_location_pilot.sql, sql/zella_pricing_v11.sql and sql/zella_platform_approvers.sql first';
  end if;
  for f in select key as sig, value #>> '{}' as want from jsonb_each(owned) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', f.sig;
    end if;
  end loop;
end $$;

alter table public.locations add column if not exists is_extra boolean not null default false;
alter table public.locations add column if not exists went_live_at timestamptz;

create table if not exists public.location_requests (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses (id) on delete cascade,
  name text not null check (length(name) between 1 and 80 and name = btrim(name)),
  time_zone text,
  address jsonb,
  copy_from uuid,
  price_cents bigint not null check (price_cents >= 0),
  currency text not null default 'USD' check (currency = 'USD'),
  reason text not null check (length(reason) between 3 and 300),
  requested_by uuid not null,
  requested_as text not null check (requested_as in ('business_owner', 'platform_admin')),
  status text not null default 'requested' check (status in ('requested', 'approved', 'rejected', 'cancelled', 'expired')),
  decided_by uuid,
  decided_at timestamptz,
  decision_reason text check (decision_reason is null or length(decision_reason) <= 300),
  location_id uuid,
  created_at timestamptz not null default now(),
  expires_at timestamptz not null default now() + interval '7 days',
  constraint location_requests_business_id_id_key unique (business_id, id),
  constraint location_requests_location_fkey foreign key (business_id, location_id) references public.locations (business_id, id),
  constraint location_requests_copy_fkey foreign key (business_id, copy_from) references public.locations (business_id, id)
);
comment on table public.location_requests is 'Zella Voice paid extra locations asked for, approved by the owner or the partner (sql/zella_location_lifecycle.sql)';
create unique index if not exists location_requests_one_open_name on public.location_requests (business_id, lower(name)) where status = 'requested';
create index if not exists location_requests_open_idx on public.location_requests (status, created_at) where status = 'requested';
alter table public.location_requests enable row level security;
revoke all on table public.location_requests from public, anon, authenticated;

create table if not exists public.location_number_holds (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null,
  location_id uuid not null,
  number_id uuid not null references public.business_phone_numbers (id) on delete cascade,
  held_until timestamptz not null,
  status text not null default 'held' check (status in ('held', 'kept', 'moved', 'release_asked', 'number_left')),
  target_location_id uuid,
  decided_by uuid,
  decided_at timestamptz,
  created_at timestamptz not null default now(),
  constraint location_number_holds_location_fkey foreign key (business_id, location_id) references public.locations (business_id, id),
  constraint location_number_holds_target_fkey foreign key (business_id, target_location_id) references public.locations (business_id, id)
);
comment on table public.location_number_holds is 'Zella Voice numbers of closed locations, held 30 days, then the business owner decides (sql/zella_location_lifecycle.sql)';
create unique index if not exists location_number_holds_open on public.location_number_holds (number_id) where status = 'held';
create index if not exists location_number_holds_business_idx on public.location_number_holds (business_id, status, held_until);
alter table public.location_number_holds enable row level security;
revoke all on table public.location_number_holds from public, anon, authenticated;

create table if not exists public.location_extra_periods (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null,
  location_id uuid not null,
  starts_at timestamptz not null,
  ends_at timestamptz,
  price_cents_per_month bigint not null check (price_cents_per_month >= 0),
  currency text not null default 'USD' check (currency = 'USD'),
  created_at timestamptz not null default now(),
  constraint location_extra_periods_location_fkey foreign key (business_id, location_id) references public.locations (business_id, id),
  constraint location_extra_periods_order check (ends_at is null or ends_at > starts_at)
);
comment on table public.location_extra_periods is 'Zella Voice days an extra location is live, metered only, never charged here (sql/zella_location_lifecycle.sql)';
create unique index if not exists location_extra_periods_open on public.location_extra_periods (location_id) where ends_at is null;
create index if not exists location_extra_periods_business_idx on public.location_extra_periods (business_id, starts_at);
alter table public.location_extra_periods enable row level security;
revoke all on table public.location_extra_periods from public, anon, authenticated;

-- ---------------------------------------------------------------------------------------------------------------
-- 1. allowance (one place for LO1, used by the read, the add and the downgrade guard)
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_location_limits(p_business uuid, p_tier text, p_included integer)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_avail text; v_price bigint; v_max integer; v_inc integer := greatest(coalesce(p_included, 1), 1);
begin
  select ap.availability, ap.price_cents, ap.max_quantity into v_avail, v_price, v_max
    from public.pricing_addon_plans ap join public.pricing_catalog_versions v on v.version = ap.catalog_version and v.is_current
   where ap.addon_code = 'extra_location' and ap.plan_code = 'plan_' || coalesce(p_tier, '-');
  if v_avail is distinct from 'price' then
    return jsonb_build_object('tier', p_tier, 'included', v_inc, 'extras_allowed', false, 'extra_price_cents', null, 'extra_max', 0,
                              'most', v_inc, 'currency', 'USD', 'number_included', true);
  end if;
  return jsonb_build_object('tier', p_tier, 'included', v_inc, 'extras_allowed', true, 'extra_price_cents', v_price, 'extra_max', v_max,
                            'most', case when v_max is null then null else v_inc + v_max end, 'currency', 'USD', 'number_included', true);
end $$;
revoke all on function public.zella_location_limits(uuid, text, integer) from public, anon, authenticated;

create or replace function public.zella_location_allowance(p_business uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare a jsonb; pl public.business_plans; l jsonb; v_used integer; v_paused integer; v_open integer;
begin
  a := public.zella_location_actor(p_business, array['owner', 'admin', 'manager'], 'businesses.view', null);
  pl := public.zella_billing_plan_current(p_business);
  l := public.zella_location_limits(p_business, pl.tier, pl.locations);
  select count(*) filter (where status <> 'closed'), count(*) filter (where status = 'paused') into v_used, v_paused
    from public.locations where business_id = p_business;
  select count(*) into v_open from public.location_requests where business_id = p_business and status = 'requested' and expires_at > now();
  return l || jsonb_build_object('business_id', p_business, 'plan_saved', pl.id is not null, 'used', v_used, 'paused', v_paused,
    'requests_open', v_open, 'feature_on', public.zella_location_pilot_on(p_business),
    'next', case when not public.zella_location_pilot_on(p_business) then 'not_enabled'
                 when v_used < (l ->> 'included')::int then 'included'
                 when (l ->> 'extras_allowed')::boolean and (l ->> 'most' is null or v_used + v_open < (l ->> 'most')::int) then 'paid'
                 else 'limit_reached' end);
end $$;
revoke all on function public.zella_location_allowance(uuid) from public, anon;
grant execute on function public.zella_location_allowance(uuid) to authenticated;

-- creates the row (no authorization: callers authorize first). Copies the changed settings of p_copy_from.
create or replace function public.zella_location_create(p_business uuid, p_name text, p_time_zone text, p_address jsonb, p_copy_from uuid,
                                                        p_actor uuid, p_extra boolean)
returns uuid language plpgsql security definer set search_path = public as $$
declare v_id uuid; v_name text := btrim(coalesce(p_name, ''));
begin
  if length(v_name) not between 1 and 80 then raise exception 'NAME_REQUIRED'; end if;
  if exists (select 1 from public.locations where business_id = p_business and status <> 'closed' and lower(name) = lower(v_name)) then raise exception 'LOCATION_NAME_TAKEN'; end if;
  if p_copy_from is not null and not exists (select 1 from public.locations where id = p_copy_from and business_id = p_business and status <> 'closed') then
    raise exception 'LOCATION_NOT_IN_BUSINESS';
  end if;
  insert into public.locations (business_id, name, status, is_extra, created_by) values (p_business, v_name, 'setting_up', coalesce(p_extra, false), p_actor) returning id into v_id;
  if p_copy_from is not null then
    insert into public.location_settings (business_id, location_id, setting_key, value, updated_by)
    select p_business, v_id, s.setting_key, s.value, p_actor from public.location_settings s where s.location_id = p_copy_from and s.setting_key <> 'knowledge';
  end if;
  if p_time_zone is not null then
    insert into public.location_settings (business_id, location_id, setting_key, value, updated_by)
    values (p_business, v_id, 'time_zone', public.zella_location_setting_check(p_business, 'time_zone', to_jsonb(p_time_zone)), p_actor)
    on conflict (location_id, setting_key) do update set value = excluded.value;
  end if;
  if p_address is not null then
    insert into public.location_settings (business_id, location_id, setting_key, value, updated_by)
    values (p_business, v_id, 'address', public.zella_location_setting_check(p_business, 'address', p_address), p_actor)
    on conflict (location_id, setting_key) do update set value = excluded.value;
  end if;
  return v_id;
end $$;
revoke all on function public.zella_location_create(uuid, text, text, jsonb, uuid, uuid, boolean) from public, anon, authenticated;

create or replace function public.zella_location_add(p_business uuid, p_name text, p_time_zone text default null, p_address jsonb default null,
                                                     p_copy_from uuid default null, p_reason text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare a jsonb; al jsonb; v_id uuid; v_req uuid; v_name text := btrim(coalesce(p_name, ''));
begin
  a := public.zella_location_actor(p_business, array['owner', 'admin'], 'businesses.manage', p_reason);
  -- a platform admin also needs businesses.view: adding reads the allowance (zella_location_allowance)
  if a ->> 'kind' = 'platform' and not public.zella_admin_can('businesses.view') then raise exception 'NOT_ALLOWED'; end if;
  perform 1 from public.businesses where id = p_business for update;   -- one add at a time per business
  -- requests past their expiry are retired here, so their names are free again (the allowance already stopped counting them)
  update public.location_requests set status = 'expired' where business_id = p_business and status = 'requested' and expires_at <= now();
  if not public.zella_location_pilot_on(p_business) then raise exception 'LOCATIONS_NOT_ENABLED'; end if;
  al := public.zella_location_allowance(p_business);
  -- a name held by a pending paid request is taken for both kinds of add
  if exists (select 1 from public.location_requests where business_id = p_business and status = 'requested' and lower(name) = lower(v_name)) then
    raise exception 'LOCATION_NAME_TAKEN';
  end if;
  if al ->> 'next' = 'included' then
    v_id := public.zella_location_create(p_business, v_name, p_time_zone, p_address, p_copy_from, auth.uid(), false);
    perform public.zella_actor_audit(auth.uid(), 'location.added', 'location', v_id, p_business, null,
      jsonb_build_object('name', v_name, 'status', 'setting_up', 'copy_from', p_copy_from, 'by', a ->> 'kind', 'reason', a ->> 'reason',
                         'used', (al ->> 'used')::int + 1, 'included', (al ->> 'included')::int));
    return jsonb_build_object('result', 'added', 'location_id', v_id, 'status', 'setting_up');
  end if;
  if al ->> 'next' = 'paid' then
    if a ->> 'kind' = 'member' and a ->> 'role' <> 'owner' then raise exception 'PAID_LOCATION_NEEDS_OWNER'; end if;   -- AA3
    if length(v_name) not between 1 and 80 then raise exception 'NAME_REQUIRED'; end if;
    if exists (select 1 from public.locations where business_id = p_business and status <> 'closed' and lower(name) = lower(v_name))
       or exists (select 1 from public.location_requests where business_id = p_business and status = 'requested' and lower(name) = lower(v_name)) then
      raise exception 'LOCATION_NAME_TAKEN';
    end if;
    if p_time_zone is not null then perform public.zella_location_setting_check(p_business, 'time_zone', to_jsonb(p_time_zone)); end if;
    if p_address is not null then perform public.zella_location_setting_check(p_business, 'address', p_address); end if;
    if p_copy_from is not null and not exists (select 1 from public.locations where id = p_copy_from and business_id = p_business and status <> 'closed') then
      raise exception 'LOCATION_NOT_IN_BUSINESS';
    end if;
    insert into public.location_requests (business_id, name, time_zone, address, copy_from, price_cents, reason, requested_by, requested_as)
    values (p_business, v_name, p_time_zone, p_address, p_copy_from, (al ->> 'extra_price_cents')::bigint, public.zella_admin_reason(p_reason), auth.uid(),
            case when a ->> 'kind' = 'member' then 'business_owner' else 'platform_admin' end)
    returning id into v_req;
    perform public.zella_actor_audit(auth.uid(), 'location.extra_requested', 'location_request', v_req, p_business, null,
      jsonb_build_object('name', v_name, 'price_cents', (al ->> 'extra_price_cents')::bigint, 'currency', 'USD', 'by', a ->> 'kind', 'reason', btrim(p_reason)));
    return jsonb_build_object('result', 'requested', 'request_id', v_req, 'price_cents', (al ->> 'extra_price_cents')::bigint, 'currency', 'USD');
  end if;
  raise exception 'LOCATION_LIMIT_REACHED';
end $$;
revoke all on function public.zella_location_add(uuid, text, text, jsonb, uuid, text) from public, anon;
grant execute on function public.zella_location_add(uuid, text, text, jsonb, uuid, text) to authenticated;

-- the owner or the partner approves or rejects a paid extra location (AA1, AA11); never the person who asked
create or replace function public.zella_location_request_decide(p_request uuid, p_approve boolean, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r public.location_requests; v_reason text; al jsonb; v_id uuid;
begin
  if auth.uid() is null or not public.zella_platform_is_approver(auth.uid()) or not public.zella_mfa_satisfied() then raise exception 'APPROVER_REQUIRED'; end if;
  if p_approve is null then raise exception 'DECISION_REQUIRED'; end if;
  v_reason := public.zella_admin_reason(p_reason);
  -- the lock order an add uses (business, then its requests), so an add retiring this request never deadlocks with it
  select * into r from public.location_requests where id = p_request;
  if r.id is null then raise exception 'NOT_FOUND'; end if;
  perform 1 from public.businesses where id = r.business_id for update;
  select * into r from public.location_requests where id = p_request for update;   -- read again under both locks
  if r.status <> 'requested' then raise exception 'NOT_REQUESTED'; end if;
  if r.requested_by = auth.uid() then raise exception 'OWN_REQUEST'; end if;
  if r.expires_at <= clock_timestamp() then   -- the moment of the decision, after the locks (not the call's start)
    update public.location_requests set status = 'expired' where id = r.id;
    raise exception 'REQUEST_EXPIRED';
  end if;
  if p_approve then
    if not public.zella_location_pilot_on(r.business_id) then raise exception 'LOCATIONS_NOT_ENABLED'; end if;
    al := public.zella_location_limits(r.business_id, (public.zella_billing_plan_current(r.business_id)).tier, (public.zella_billing_plan_current(r.business_id)).locations);
    if not (al ->> 'extras_allowed')::boolean
       or (al ->> 'most' is not null and (select count(*) from public.locations where business_id = r.business_id and status <> 'closed') >= (al ->> 'most')::int) then
      raise exception 'LOCATION_LIMIT_REACHED';
    end if;
    v_id := public.zella_location_create(r.business_id, r.name, r.time_zone, r.address, r.copy_from, r.requested_by, true);
  end if;
  update public.location_requests set status = case when p_approve then 'approved' else 'rejected' end, decided_by = auth.uid(), decided_at = now(),
         decision_reason = v_reason, location_id = v_id where id = r.id;
  perform public.zella_actor_audit(auth.uid(), case when p_approve then 'location.extra_approved' else 'location.extra_rejected' end,
    'location_request', r.id, r.business_id, jsonb_build_object('status', 'requested'),
    jsonb_build_object('status', case when p_approve then 'approved' else 'rejected' end, 'location_id', v_id, 'reason', v_reason,
                       'by', public.zella_platform_approver_kind(auth.uid()), 'price_cents', r.price_cents));
  return jsonb_build_object('result', case when p_approve then 'approved' else 'rejected' end, 'request_id', r.id, 'location_id', v_id);
end $$;
revoke all on function public.zella_location_request_decide(uuid, boolean, text) from public, anon;
grant execute on function public.zella_location_request_decide(uuid, boolean, text) to authenticated;

create or replace function public.zella_location_request_cancel(p_request uuid, p_reason text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r public.location_requests; a jsonb;
begin
  select * into r from public.location_requests where id = p_request for update;
  if r.id is null then raise exception 'NOT_ALLOWED'; end if;
  a := public.zella_location_actor(r.business_id, array['owner'], 'businesses.manage', p_reason);
  if r.status <> 'requested' then raise exception 'NOT_REQUESTED'; end if;
  update public.location_requests set status = 'cancelled', decided_by = auth.uid(), decided_at = now(), decision_reason = a ->> 'reason' where id = r.id;
  perform public.zella_actor_audit(auth.uid(), 'location.extra_request_cancelled', 'location_request', r.id, r.business_id,
    jsonb_build_object('status', 'requested'), jsonb_build_object('status', 'cancelled', 'by', a ->> 'kind', 'reason', a ->> 'reason'));
  return jsonb_build_object('result', 'cancelled', 'request_id', r.id);
end $$;
revoke all on function public.zella_location_request_cancel(uuid, text) from public, anon;
grant execute on function public.zella_location_request_cancel(uuid, text) to authenticated;

-- a business's requests (its owner and admins; platform admins with businesses.view), or with null every open request
-- across businesses for the owner and the partner (their approval list)
create or replace function public.zella_location_requests(p_business uuid default null)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  if p_business is null then
    if auth.uid() is null or not public.zella_platform_is_approver(auth.uid()) or not public.zella_mfa_satisfied() then raise exception 'NOT_ALLOWED'; end if;
  else
    perform public.zella_location_actor(p_business, array['owner', 'admin'], 'businesses.view', null);
  end if;
  return jsonb_build_object('items', coalesce((
    select jsonb_agg(jsonb_build_object('id', r.id, 'business_id', r.business_id, 'business_name', b.name, 'name', r.name, 'price_cents', r.price_cents,
             'currency', r.currency, 'reason', r.reason, 'requested_as', r.requested_as, 'status', case when r.status = 'requested' and r.expires_at < now() then 'expired' else r.status end,
             'created_at', r.created_at, 'expires_at', r.expires_at, 'decided_at', r.decided_at, 'location_id', r.location_id,
             'can_decide', r.status = 'requested' and r.expires_at > now() and r.requested_by <> auth.uid() and public.zella_platform_is_approver(auth.uid()))
             order by r.created_at desc)
      from (select * from public.location_requests x
             -- the approvers' list: only requests that can still be decided (an expired one stays in the business's history)
             where (p_business is null and x.status = 'requested' and x.expires_at > now()) or x.business_id = p_business
             order by x.created_at desc limit 100) r join public.businesses b on b.id = r.business_id), '[]'));
end $$;
revoke all on function public.zella_location_requests(uuid) from public, anon;
grant execute on function public.zella_location_requests(uuid) to authenticated;

-- ---------------------------------------------------------------------------------------------------------------
-- 3. rename, pause, resume, main
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_location_rename(p_location uuid, p_name text, p_reason text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare l public.locations; a jsonb; v_name text := btrim(coalesce(p_name, ''));
begin
  select * into l from public.locations where id = p_location;
  if l.id is null then raise exception 'NOT_ALLOWED'; end if;
  a := public.zella_location_actor(l.business_id, array['owner', 'admin'], 'businesses.manage', p_reason);
  perform 1 from public.businesses where id = l.business_id for update;   -- the lock add and approval take: names are checked one at a time
  select * into l from public.locations where id = p_location for update;
  if l.status = 'closed' then raise exception 'LOCATION_CLOSED'; end if;
  if length(v_name) not between 1 and 80 then raise exception 'NAME_REQUIRED'; end if;
  if v_name = l.name then return jsonb_build_object('result', 'unchanged', 'location_id', l.id); end if;
  -- owner decision (3 Dec 2026): the main location keeps its name unless this business is the Locations pilot with the
  -- switch on (a main renamed outside the pilot would block the shared core rollback, sql/rollback/zella_locations_rollback.sql)
  if l.is_main and not public.zella_location_pilot_on(l.business_id) then raise exception 'MAIN_RENAME_NOT_ENABLED'; end if;
  if exists (select 1 from public.locations where business_id = l.business_id and id <> l.id and status <> 'closed' and lower(name) = lower(v_name))
     -- a name a paid request still waiting for approval holds (an expired one frees it)
     or exists (select 1 from public.location_requests where business_id = l.business_id and status = 'requested' and expires_at > now() and lower(name) = lower(v_name)) then
    raise exception 'LOCATION_NAME_TAKEN';
  end if;
  update public.locations set name = v_name, updated_at = now() where id = l.id;
  perform public.zella_actor_audit(auth.uid(), 'location.renamed', 'location', l.id, l.business_id, jsonb_build_object('name', l.name),
    jsonb_build_object('name', v_name, 'by', a ->> 'kind', 'reason', a ->> 'reason'));
  return jsonb_build_object('result', 'renamed', 'location_id', l.id, 'name', v_name);
end $$;
revoke all on function public.zella_location_rename(uuid, text, text) from public, anon;
grant execute on function public.zella_location_rename(uuid, text, text) to authenticated;

create or replace function public.zella_location_pause(p_location uuid, p_until timestamptz, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare l public.locations; a jsonb; v_reason text;
begin
  select * into l from public.locations where id = p_location;
  if l.id is null then raise exception 'NOT_ALLOWED'; end if;
  a := public.zella_location_actor(l.business_id, array['owner', 'admin'], 'businesses.manage', p_reason);
  v_reason := public.zella_admin_reason(p_reason);   -- every pause has a reason (design 2.5)
  perform 1 from public.businesses where id = l.business_id for update;
  select * into l from public.locations where id = p_location for update;
  if l.status <> 'active' then raise exception 'NOT_ACTIVE'; end if;
  if p_until is not null and p_until <= now() then raise exception 'BAD_DATE'; end if;
  if not exists (select 1 from public.locations where business_id = l.business_id and id <> l.id and status = 'active') then
    raise exception 'ONLY_ACTIVE_LOCATION' using hint = 'A business always has one location answering. To stop the business, use Manage on the business.';
  end if;
  update public.locations set status = 'paused', paused_at = now(), paused_until = p_until, pause_reason = v_reason, updated_at = now() where id = l.id;
  perform public.zella_actor_audit(auth.uid(), 'location.paused', 'location', l.id, l.business_id, jsonb_build_object('status', l.status),
    jsonb_build_object('status', 'paused', 'until', p_until, 'by', a ->> 'kind', 'reason', v_reason));
  return jsonb_build_object('result', 'paused', 'location_id', l.id, 'until', p_until,
    'future_bookings', (select count(*) from public.appointments ap where ap.business_id = l.business_id and ap.location_id = l.id
                         and public.zella_appointment_holds_time(ap.status, ap.booking_state, ap.hold_expires_at) and ap.end_time > now()));
end $$;
revoke all on function public.zella_location_pause(uuid, timestamptz, text) from public, anon;
grant execute on function public.zella_location_pause(uuid, timestamptz, text) to authenticated;

create or replace function public.zella_location_resume(p_location uuid, p_reason text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare l public.locations; a jsonb;
begin
  select * into l from public.locations where id = p_location for update;
  if l.id is null then raise exception 'NOT_ALLOWED'; end if;
  a := public.zella_location_actor(l.business_id, array['owner', 'admin'], 'businesses.manage', p_reason);
  if l.status <> 'paused' then raise exception 'NOT_PAUSED'; end if;
  update public.locations set status = 'active', paused_at = null, paused_until = null, pause_reason = null, updated_at = now() where id = l.id;
  perform public.zella_actor_audit(auth.uid(), 'location.resumed', 'location', l.id, l.business_id,
    jsonb_build_object('status', 'paused', 'since', l.paused_at), jsonb_build_object('status', 'active', 'by', a ->> 'kind', 'reason', a ->> 'reason'));
  return jsonb_build_object('result', 'resumed', 'location_id', l.id);
end $$;
revoke all on function public.zella_location_resume(uuid, text) from public, anon;
grant execute on function public.zella_location_resume(uuid, text) to authenticated;

-- database scheduled job (ARC-5): a pause "until" a date ends on that date. Server only.
create or replace function public.zella_location_resume_due()
returns integer language plpgsql security definer set search_path = public as $$
declare r record; n integer := 0;
begin
  for r in select id, business_id, paused_at from public.locations where status = 'paused' and paused_until is not null and paused_until <= now()
            order by paused_until limit 500 for update skip locked loop
    update public.locations set status = 'active', paused_at = null, paused_until = null, pause_reason = null, updated_at = now() where id = r.id;
    perform public.zella_actor_audit(null, 'location.resumed', 'location', r.id, r.business_id,
      jsonb_build_object('status', 'paused', 'since', r.paused_at), jsonb_build_object('status', 'active', 'by', 'schedule'));
    n := n + 1;
  end loop;
  return n;
end $$;
revoke all on function public.zella_location_resume_due() from public, anon, authenticated;

create or replace function public.zella_location_make_main(p_location uuid, p_reason text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare l public.locations; a jsonb; v_old uuid;
begin
  select * into l from public.locations where id = p_location;
  if l.id is null then raise exception 'NOT_ALLOWED'; end if;
  a := public.zella_location_actor(l.business_id, array['owner', 'admin'], 'businesses.manage', p_reason);
  perform 1 from public.businesses where id = l.business_id for update;
  select * into l from public.locations where id = p_location for update;
  if l.is_main then return jsonb_build_object('result', 'unchanged', 'location_id', l.id); end if;
  if l.status <> 'active' then raise exception 'NOT_ACTIVE'; end if;
  select id into v_old from public.locations where business_id = l.business_id and is_main for update;
  update public.locations set is_main = false, updated_at = now() where id = v_old;
  update public.locations set is_main = true, updated_at = now() where id = l.id;
  perform public.zella_actor_audit(auth.uid(), 'location.main_changed', 'location', l.id, l.business_id, jsonb_build_object('main', v_old),
    jsonb_build_object('main', l.id, 'by', a ->> 'kind', 'reason', a ->> 'reason'));
  return jsonb_build_object('result', 'main_changed', 'location_id', l.id, 'previous', v_old);
end $$;
revoke all on function public.zella_location_make_main(uuid, text) from public, anon;
grant execute on function public.zella_location_make_main(uuid, text) to authenticated;

-- ---------------------------------------------------------------------------------------------------------------
-- 4. close, number holds
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_location_close(p_location uuid, p_confirm_name text, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare l public.locations; a jsonb; v_reason text; v_n integer; v_end timestamptz; v_bnd jsonb; v_tz text; v_holds integer;
begin
  select * into l from public.locations where id = p_location;
  if l.id is null then raise exception 'NOT_ALLOWED'; end if;
  a := public.zella_location_actor(l.business_id, array['owner'], 'businesses.manage', p_reason);   -- LO9: the owner closes
  v_reason := public.zella_admin_reason(p_reason);
  perform 1 from public.businesses where id = l.business_id for update;
  select * into l from public.locations where id = p_location for update;
  if l.status = 'closed' then raise exception 'LOCATION_CLOSED'; end if;
  if p_confirm_name is null or btrim(p_confirm_name) <> l.name then raise exception 'CONFIRM_NAME_MISMATCH'; end if;
  if l.is_main then raise exception 'MAIN_LOCATION' using hint = 'Choose another main location first.'; end if;
  if l.status = 'active' and not exists (select 1 from public.locations where business_id = l.business_id and id <> l.id and status = 'active') then
    raise exception 'ONLY_ACTIVE_LOCATION' using hint = 'A business always has one location answering. Resume another location first.';
  end if;
  select count(*) into v_n from public.appointments ap where ap.business_id = l.business_id and ap.location_id = l.id
     and public.zella_appointment_holds_time(ap.status, ap.booking_state, ap.hold_expires_at) and ap.end_time > now();
  if v_n > 0 then raise exception 'FUTURE_BOOKINGS' using detail = v_n || ' future bookings: move or cancel them first'; end if;
  select count(*) into v_n from public.callbacks c where c.business_id = l.business_id and c.location_id = l.id and c.status not in ('completed', 'cancelled');
  if v_n > 0 then raise exception 'OPEN_CALLBACKS' using detail = v_n || ' open callbacks: move or close them first'; end if;
  if exists (select 1 from public.member_locations x where x.location_id = l.id
              and not exists (select 1 from public.member_locations y join public.locations o on o.id = y.location_id
                               where y.member_id = x.member_id and y.location_id <> l.id and o.status <> 'closed')) then
    raise exception 'MEMBERS_ONLY_HERE' using detail = 'give them another location or end their access first';
  end if;
  -- staff linked only here (sql/zella_location_screens.sql): no links at all means every location, so their last link is
  -- never removed for them; they are given another open location first (nested: the table exists only once that file is applied)
  if to_regclass('public.staff_locations') is not null then
    if exists (select 1 from public.staff_locations x join public.staff_members s on s.id = x.staff_id and s.business_id = x.business_id
                where x.business_id = l.business_id and x.location_id = l.id and s.is_active
                  and not exists (select 1 from public.staff_locations y join public.locations o on o.id = y.location_id
                                   where y.staff_id = x.staff_id and y.location_id <> l.id and o.status <> 'closed')) then
      raise exception 'STAFF_ONLY_HERE' using detail = 'give them another location first';
    end if;
  end if;
  delete from public.member_locations where location_id = l.id;
  update public.locations set status = 'closed', closed_at = now(), close_reason = v_reason, paused_at = null, paused_until = null, pause_reason = null,
         updated_at = now() where id = l.id;
  insert into public.location_number_holds (business_id, location_id, number_id, held_until)
  select l.business_id, l.id, n.id, now() + interval '30 days' from public.business_phone_numbers n
   where n.business_id = l.business_id and n.location_id = l.id and n.status = 'active'
     and not exists (select 1 from public.location_number_holds h where h.number_id = n.id and h.status = 'held');
  get diagnostics v_holds = row_count;
  if l.is_extra then   -- LO5: charged to the end of the period it closes in
    v_bnd := public.zella_billing_period_bounds(l.business_id, now());
    -- the business's clock, as zella_location_extra_days counts the days
    select coalesce(b.timezone, 'America/New_York') into v_tz from public.businesses b where b.id = l.business_id;
    v_end := coalesce((v_bnd ->> 'to')::timestamptz, (date_trunc('month', now() at time zone v_tz) + interval '1 month') at time zone v_tz);
    update public.location_extra_periods set ends_at = greatest(v_end, starts_at + interval '1 second') where location_id = l.id and ends_at is null;
  end if;
  perform public.zella_actor_audit(auth.uid(), 'location.closed', 'location', l.id, l.business_id, jsonb_build_object('status', l.status, 'name', l.name),
    jsonb_build_object('status', 'closed', 'numbers_held', v_holds, 'by', a ->> 'kind', 'reason', v_reason));
  return jsonb_build_object('result', 'closed', 'location_id', l.id, 'numbers_held', v_holds, 'held_until', now() + interval '30 days',
                            'extra_ends_at', v_end);
end $$;
revoke all on function public.zella_location_close(uuid, text, text) from public, anon;
grant execute on function public.zella_location_close(uuid, text, text) to authenticated;

create or replace function public.zella_location_number_holds(p_business uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
begin
  perform public.zella_location_actor(p_business, array['owner', 'admin'], 'businesses.view', null);
  return jsonb_build_object('items', coalesce((
    select jsonb_agg(jsonb_build_object('id', h.id, 'location_id', h.location_id, 'location_name', l.name, 'number_id', h.number_id, 'e164', n.e164,
             'held_until', h.held_until, 'status', case when h.status = 'held' and h.held_until <= now() then 'decision_due' else h.status end,
             'target_location_id', h.target_location_id, 'decided_at', h.decided_at) order by h.held_until)
      from public.location_number_holds h join public.locations l on l.id = h.location_id and l.business_id = h.business_id
      join public.business_phone_numbers n on n.id = h.number_id and n.business_id = h.business_id
     where h.business_id = p_business), '[]'));
end $$;
revoke all on function public.zella_location_number_holds(uuid) from public, anon;
grant execute on function public.zella_location_number_holds(uuid) to authenticated;

create or replace function public.zella_location_number_decide(p_hold uuid, p_choice text, p_target uuid, p_reason text default null)
returns jsonb language plpgsql security definer set search_path = public as $$
declare h public.location_number_holds; a jsonb; v_to uuid; v_n integer;
begin
  select * into h from public.location_number_holds where id = p_hold;
  if h.id is null then raise exception 'NOT_ALLOWED'; end if;
  a := public.zella_location_actor(h.business_id, array['owner'], 'businesses.manage', p_reason);   -- LO13: the business owner chooses
  if p_choice is null or p_choice not in ('keep', 'move', 'release') then raise exception 'BAD_CHOICE'; end if;
  perform 1 from public.businesses where id = h.business_id for update;   -- the lock a close takes: the target can't close meanwhile
  select * into h from public.location_number_holds where id = p_hold for update;
  if h.status <> 'held' then raise exception 'ALREADY_DECIDED'; end if;
  if h.held_until > now() then raise exception 'HOLD_NOT_OVER'; end if;
  if p_choice = 'keep' then v_to := public.zella_location_main(h.business_id);
  elsif p_choice = 'move' then
    if not exists (select 1 from public.locations where id = p_target and business_id = h.business_id and status <> 'closed') then raise exception 'LOCATION_NOT_IN_BUSINESS'; end if;
    v_to := p_target;
  elsif p_choice <> 'release' then raise exception 'BAD_CHOICE';
  end if;
  if v_to is not null then
    update public.business_phone_numbers set location_id = v_to where id = h.number_id and business_id = h.business_id;
    get diagnostics v_n = row_count;
    if v_n <> 1 then raise exception 'NUMBER_NOT_IN_BUSINESS'; end if;   -- the number left the business: nothing is recorded
  end if;
  update public.location_number_holds set status = case p_choice when 'keep' then 'kept' when 'move' then 'moved' else 'release_asked' end,
         target_location_id = v_to, decided_by = auth.uid(), decided_at = now() where id = h.id;
  perform public.zella_actor_audit(auth.uid(), 'location.number_decided', 'location_number_hold', h.id, h.business_id, jsonb_build_object('status', 'held'),
    jsonb_build_object('choice', p_choice, 'target', v_to, 'by', a ->> 'kind', 'reason', a ->> 'reason'));
  return jsonb_build_object('result', p_choice, 'hold_id', h.id, 'location_id', v_to);
end $$;
revoke all on function public.zella_location_number_decide(uuid, text, uuid, text) from public, anon;
grant execute on function public.zella_location_number_decide(uuid, text, uuid, text) to authenticated;

-- a number that moves to another business ends the old business's hold on it (status number_left): it is no longer that
-- business's to decide, and the new business's own close can hold it (one hold per number at a time)
create or replace function public.zella_location_hold_number_left_trg()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  update public.location_number_holds set status = 'number_left', decided_at = now()
   where number_id = new.id and status = 'held' and business_id <> new.business_id;
  return null;
end $$;
revoke all on function public.zella_location_hold_number_left_trg() from public, anon, authenticated;
drop trigger if exists zella_location_hold_number_left on public.business_phone_numbers;
create trigger zella_location_hold_number_left after update of business_id on public.business_phone_numbers
  for each row when (new.business_id is distinct from old.business_id) execute function public.zella_location_hold_number_left_trg();

-- ---------------------------------------------------------------------------------------------------------------
-- 5. extra location days (metered only; LO5). Opened at go-live by sql/zella_location_go_live.sql. Server only.
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_location_extra_open(p_location uuid)
returns void language plpgsql security definer set search_path = public as $$
declare l public.locations; v_price bigint;
begin
  select * into l from public.locations where id = p_location;
  if l.id is null or not l.is_extra or l.status = 'closed' then return; end if;
  v_price := coalesce((select r.price_cents from public.location_requests r where r.location_id = l.id and r.status = 'approved' limit 1),
                      (public.zella_location_limits(l.business_id, (public.zella_billing_plan_current(l.business_id)).tier, 1) ->> 'extra_price_cents')::bigint, 0);
  insert into public.location_extra_periods (business_id, location_id, starts_at, price_cents_per_month)
  select l.business_id, l.id, now(), v_price where not exists (select 1 from public.location_extra_periods where location_id = l.id and ends_at is null);
end $$;
revoke all on function public.zella_location_extra_open(uuid) from public, anon, authenticated;

create or replace function public.zella_location_extra_days(p_business uuid, p_from date, p_to date)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare v_tz text;
begin
  if auth.uid() is null or not (public.zella_has_role(p_business, array['owner'])
                                or (public.zella_admin_can('billing.view') and public.zella_mfa_satisfied())) then raise exception 'NOT_ALLOWED'; end if;
  if p_from is null or p_to is null or p_to < p_from or p_to - p_from > 366 then raise exception 'BAD_INPUT'; end if;
  select coalesce(timezone, 'America/New_York') into v_tz from public.businesses where id = p_business;
  return jsonb_build_object('business_id', p_business, 'from', p_from, 'to', p_to, 'charged', false, 'currency', 'USD', 'items', coalesce((
    select jsonb_agg(jsonb_build_object('location_id', x.location_id, 'name', l.name, 'price_cents_per_month', x.price_cents_per_month, 'days', x.days) order by l.name)
      from (select e.location_id, e.price_cents_per_month,
                   sum(greatest(0, (least(coalesce((e.ends_at at time zone v_tz)::date, p_to + 1), p_to + 1)
                                    - greatest((e.starts_at at time zone v_tz)::date, p_from)))) as days
              from public.location_extra_periods e where e.business_id = p_business group by e.location_id, e.price_cents_per_month) x
      join public.locations l on l.id = x.location_id where x.days > 0), '[]'));
end $$;
revoke all on function public.zella_location_extra_days(uuid, date, date) from public, anon;
grant execute on function public.zella_location_extra_days(uuid, date, date) to authenticated;

-- ---------------------------------------------------------------------------------------------------------------
-- 6. LO6: a new plan version below the open locations is refused; nothing is ever closed for it
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_location_plan_guard_trg()
returns trigger language plpgsql security definer set search_path = public as $$
declare l jsonb; v_used integer;
begin
  perform 1 from public.businesses where id = new.business_id for update;   -- the lock an add takes: no add slips past a downgrade
  select count(*) into v_used from public.locations where business_id = new.business_id and status <> 'closed';
  if v_used <= 1 then return new; end if;
  l := public.zella_location_limits(new.business_id, new.tier, new.locations);
  if l ->> 'most' is not null and v_used > (l ->> 'most')::int then
    raise exception 'LOCATION_COUNT_OVER_PLAN' using detail = v_used || ' locations are open or paused; this plan allows ' || (l ->> 'most'),
      hint = 'Close locations first; paused locations still count (LO6).';
  end if;
  return new;
end $$;
revoke all on function public.zella_location_plan_guard_trg() from public, anon, authenticated;
drop trigger if exists zella_location_plan_guard on public.business_plans;
create trigger zella_location_plan_guard before insert on public.business_plans for each row execute function public.zella_location_plan_guard_trg();

do $$ begin
  if to_regclass('cron.job') is not null then   -- nested: cron.job is read only where pg_cron is installed
    if not exists (select 1 from cron.job where jobname = 'zella_location_resume_due') then
      perform cron.schedule('zella_location_resume_due', '23 * * * *', 'select public.zella_location_resume_due()');
    end if;
  end if;
end $$;

commit;
