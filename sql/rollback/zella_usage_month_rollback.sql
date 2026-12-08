-- Undoes sql/zella_usage_month.sql: puts back production's versions (1 Dec 2026) of zella_business_entitlements,
-- zella_business_entitlements_internal and zella_entitlement_allows exactly (grants untouched; md5 checked by
-- tests/usage_month/run.sh) and drops zella_business_month. Only if every function is that file's version or already
-- back (otherwise ROLLBACK_DRIFT and nothing changes). No row is changed. Afterwards a business without a subscription
-- counts the UTC calendar month again. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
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
    if to_regprocedure(s) is null or not (md5(pg_get_functiondef(to_regprocedure(s))) in (replaced -> s ->> 0, replaced -> s ->> 1)) then
      raise exception 'ROLLBACK_DRIFT: % has changed since this migration', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(added) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> added ->> s then
      raise exception 'ROLLBACK_DRIFT: % has changed since this migration', s;
    end if;
  end loop;
end $$;

-- production's versions, as pg_get_functiondef printed them on 1 Dec 2026
CREATE OR REPLACE FUNCTION public.zella_business_entitlements(p_business_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare s public.subscriptions; p public.plans; v_from timestamptz; v_to timestamptz;
begin
  if not (public.zella_is_member(p_business_id) or public.zella_admin_can('businesses.view')) then raise exception 'NOT_ALLOWED'; end if;
  s := public.zella_current_subscription(p_business_id);
  if s.id is not null then select * into p from public.plans where id = s.plan_id; end if;
  v_from := coalesce(s.current_period_start, date_trunc('month', now()));
  v_to := coalesce(s.current_period_end, date_trunc('month', now()) + interval '1 month');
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
end $function$;

CREATE OR REPLACE FUNCTION public.zella_business_entitlements_internal(p_business_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare s public.subscriptions; p public.plans; v_from timestamptz; v_to timestamptz;
begin
  s := public.zella_current_subscription(p_business_id);
  if s.id is not null then select * into p from public.plans where id = s.plan_id; end if;
  v_from := coalesce(s.current_period_start, date_trunc('month', now()));
  v_to := coalesce(s.current_period_end, date_trunc('month', now()) + interval '1 month');
  return jsonb_build_object('limits', coalesce(p.limits, '{}'::jsonb), 'period', jsonb_build_object('from', v_from, 'to', v_to),
                            'usage', public.zella_usage_counts(p_business_id, v_from, v_to));
end $function$;

CREATE OR REPLACE FUNCTION public.zella_entitlement_allows(p_business_id uuid, p_key text, p_add numeric DEFAULT 1)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare s public.subscriptions; v_limit numeric; v_used numeric;
begin
  s := public.zella_current_subscription(p_business_id);
  if s.id is null then return true; end if;
  v_limit := nullif(public.zella_plan_limits(p_business_id) ->> p_key, '')::numeric;   /* zella_billing_allowances */
  if v_limit is null then return true; end if;
  v_used := coalesce((public.zella_usage_counts(p_business_id, coalesce(s.current_period_start, date_trunc('month', now())),
                       coalesce(s.current_period_end, date_trunc('month', now()) + interval '1 month')) ->> p_key)::numeric, 0);
  return v_used + coalesce(p_add, 0) <= v_limit;
exception when invalid_text_representation then return true;
end $function$;

drop function if exists public.zella_business_month(uuid, timestamptz);
commit;
