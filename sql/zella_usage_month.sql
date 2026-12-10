-- Zella Voice: the usage month of a business without a subscription is its own calendar month in its own time zone
-- (owner decision T5, 1 Dec 2026, docs/admin/OWNER_DECISIONS.md; DB-10; docs/admin/TIMEZONE_AUDIT.md section 3).
-- Before: date_trunc('month', now()) in the server's zone (UTC), so a New York business's month turned at 19:00 or
-- 20:00 on the last day, a Los Angeles one's at 16:00 or 17:00.
--   zella_business_month(p_business_id, p_at default now()) -> (month_start, month_end): the calendar month holding p_at
--     in the business's zone (America/New_York when the stored zone is missing or not a real one). Across a
--     daylight-saving change the month is an hour shorter or longer. A month-start midnight that happens twice
--     (Havana, 1 Nov 2037) starts the month at the first one, and the month before ends there. Server only.
-- Replaced (each must be exactly production's version of 1 Dec 2026 or this file's, else VERSION_MISMATCH, DB-3); only
-- the fallback when there is no subscription period changes, a subscription's own period is used as before:
--   zella_business_entitlements(uuid)           (members and admins; the plan page)
--   zella_business_entitlements_internal(uuid)  (server)
--   zella_entitlement_allows(uuid, text, numeric) (server; returns early without a subscription, so only a subscription
--                                                 with no period stored reaches the month)
-- Grants are kept as they are (create or replace). No table or row changes. Safe to run twice (DB-2).
-- Not changed here (subscription businesses or platform caps; listed in the audit): the auto-reload count, the call
-- gate, AI insight and spam AI caps.
-- Verify: select * from public.zella_business_month(<business>, timestamptz '2027-02-01 04:30Z'); for a New York
--   business -> 2027-01-01 05:00Z to 2027-02-01 05:00Z.
-- Needs the owner's approval before it is applied to production. Rollback: sql/rollback/zella_usage_month_rollback.sql.
-- Tests: tests/usage_month/run.sh.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text;
  replaced constant jsonb := '{
    "public.zella_business_entitlements(uuid)": ["7de57aaf3a6389baaada4b01fcfcd9e2", "06a2b3a40377f3d3526f2d21ebab625a"],
    "public.zella_business_entitlements_internal(uuid)": ["a744faf7ccb53edf3d81d1d82c66647c", "8e84251648f15b5c749874f1a69b4659"],
    "public.zella_entitlement_allows(uuid,text,numeric)": ["a7780d565d9ca6063b05225d0ceb3ed8", "07da4511fcc637e856e9ba3ac1835937"]
  }';
  added constant jsonb := '{
    "public.zella_business_month(uuid,timestamp with time zone)": "ee836bc3504085ced49d5bc6a6ac7890"
  }';
begin
  for s in select jsonb_object_keys(replaced) loop
    if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
    if not (md5(pg_get_functiondef(to_regprocedure(s))) in (replaced -> s ->> 0, replaced -> s ->> 1)) then
      raise exception 'VERSION_MISMATCH: % is not the version this file was written against', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(added) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> added ->> s then
      raise exception 'VERSION_MISMATCH: a different % already exists', s;
    end if;
  end loop;
end $$;

create or replace function public.zella_business_month(p_business_id uuid, p_at timestamptz default now(),
  out month_start timestamptz, out month_end timestamptz)
language plpgsql stable security definer set search_path = public as $$
declare v_tz text; v_local timestamp; v_first timestamptz; v_off interval;
begin
  select nullif(trim(b.timezone), '') into v_tz from public.businesses b where b.id = p_business_id;
  v_tz := coalesce(v_tz, 'America/New_York');
  begin perform p_at at time zone v_tz; exception when others then v_tz := 'America/New_York'; end;
  v_local := date_trunc('month', p_at at time zone v_tz);
  month_start := v_local at time zone v_tz;
  month_end := (v_local + interval '1 month') at time zone v_tz;
  -- a midnight that happens twice (Havana falls back from 01:00 to 00:00 on 1 Nov 2037: 04:00Z and 05:00Z) is read by
  -- Postgres as the second one; a month starts, and the one before it ends, at the first, so nothing in the repeated
  -- hour is left out of either month. The offset three hours earlier gives that first midnight when there is one
  v_off := ((month_start - interval '3 hours') at time zone v_tz) - ((month_start - interval '3 hours') at time zone 'UTC');
  v_first := (v_local - v_off) at time zone 'UTC';
  if v_first < month_start and v_first at time zone v_tz = v_local then month_start := v_first; end if;
  v_off := ((month_end - interval '3 hours') at time zone v_tz) - ((month_end - interval '3 hours') at time zone 'UTC');
  v_first := ((v_local + interval '1 month') - v_off) at time zone 'UTC';
  if v_first < month_end and v_first at time zone v_tz = v_local + interval '1 month' then month_end := v_first; end if;
end $$;
revoke all on function public.zella_business_month(uuid, timestamptz) from public, anon, authenticated;

create or replace function public.zella_business_entitlements(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s public.subscriptions; p public.plans; v_from timestamptz; v_to timestamptz; m record;
begin
  if not (public.zella_is_member(p_business_id) or public.zella_admin_can('businesses.view')) then raise exception 'NOT_ALLOWED'; end if;
  s := public.zella_current_subscription(p_business_id);
  if s.id is not null then select * into p from public.plans where id = s.plan_id; end if;
  m := public.zella_business_month(p_business_id, now());   /* zella_usage_month: the business's own month */
  v_from := coalesce(s.current_period_start, m.month_start);
  v_to := coalesce(s.current_period_end, m.month_end);
  return jsonb_build_object(
    'subscription', case when s.id is null then null else jsonb_build_object('id', s.id, 'status', s.status, 'billing_interval', s.billing_interval,
       'provider', s.provider, 'trial_end_at', s.trial_end_at, 'current_period_start', s.current_period_start,
       'current_period_end', s.current_period_end, 'grace_period_end_at', s.grace_period_end_at, 'cancelled_at', s.cancelled_at) end,
    'plan', case when p.id is null then null else jsonb_build_object('id', p.id, 'name', p.name, 'slug', p.slug, 'price_monthly', p.price_monthly,
       'price_yearly', p.price_yearly, 'currency', p.currency) end,
    'limits', coalesce(p.limits, '{}'::jsonb),
    'core_crm', true,
    'period', jsonb_build_object('from', v_from, 'to', v_to, 'calendar_month', s.id is null),
    'usage', public.zella_usage_counts(p_business_id, v_from, v_to));
end $$;

create or replace function public.zella_business_entitlements_internal(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s public.subscriptions; p public.plans; v_from timestamptz; v_to timestamptz; m record;
begin
  s := public.zella_current_subscription(p_business_id);
  if s.id is not null then select * into p from public.plans where id = s.plan_id; end if;
  m := public.zella_business_month(p_business_id, now());   /* zella_usage_month */
  v_from := coalesce(s.current_period_start, m.month_start);
  v_to := coalesce(s.current_period_end, m.month_end);
  return jsonb_build_object('limits', coalesce(p.limits, '{}'::jsonb), 'period', jsonb_build_object('from', v_from, 'to', v_to),
                            'usage', public.zella_usage_counts(p_business_id, v_from, v_to));
end $$;

create or replace function public.zella_entitlement_allows(p_business_id uuid, p_key text, p_add numeric default 1) returns boolean
language plpgsql stable security definer set search_path = public as $$
declare s public.subscriptions; v_limit numeric; v_used numeric; m record;
begin
  s := public.zella_current_subscription(p_business_id);
  if s.id is null then return true; end if;
  v_limit := nullif(public.zella_plan_limits(p_business_id) ->> p_key, '')::numeric;   /* zella_billing_allowances */
  if v_limit is null then return true; end if;
  m := public.zella_business_month(p_business_id, now());   /* zella_usage_month */
  v_used := coalesce((public.zella_usage_counts(p_business_id, coalesce(s.current_period_start, m.month_start),
                       coalesce(s.current_period_end, m.month_end)) ->> p_key)::numeric, 0);
  return v_used + coalesce(p_add, 0) <= v_limit;
exception when invalid_text_representation then return true;
end $$;

commit;
