-- Zella Voice: every call minute a person sees is the minute that was charged (REQ-BIL-14, NN-6, NN-11; audit R5-1, 23 Dec 2026).
-- WHAT WAS WRONG: charging was and stays right (zella_billing_charge_call: whole minutes, rounded up; spam, our failed calls and calls
--   under 15 seconds are free). But the Calling usage page, the admin's list and the plan facts added up usage_records.quantity, made
--   with another rule (the setting call_usage_policy: to the second, nothing left out). An owner could see 1.02 minutes there and
--   2 taken from the balance, or minutes for a spam call that was free. The notices at 80% and 100% of a priced plan already read the
--   balance; those of a business without one read the wrong total.
-- WHAT IT DOES:
--   zella_call_minutes(calls) (new, server only): each record's minutes as charged, from usage_charges, a call marked spam later
--     included; without a billing period, by the charging rule.
--   zella_call_usage_totals, zella_call_usage_records, zella_admin_call_usage, zella_usage_counts (the plan facts), zella_platform_metrics:
--     use it. Raw seconds are unchanged.
--   zella_call_allowance: a business with a saved plan reads its balance, as before. The other way in it (a subscription on an old shared
--     plan row, no saved plan: nobody, and no code makes one) counts the same way now, and never says "used up" sooner than the real
--     call time did, because the call gate reads that.
--   zella_call_usage_summary: also says how calls are counted ("counting").
--   zella_usage_policy: the charging rule itself (60 second steps, up, min_call_seconds from billing_rules), so new records and the
--     admin's card agree. The setting call_usage_policy is no longer read. Its row in production is left as it is: nothing uses it.
-- NOT CHANGED: what is charged, balances, stored records, settings. Production had no usage record and no subscription on 23 Dec 2026 (read only).
-- VERSION GUARD (DB-3): each function is production's or this file's; originals in zella_function_archive.
-- TESTS: tests/usage_as_charged/run.sh (isolated Postgres only). ROLLBACK: sql/rollback/zella_usage_as_charged_rollback.sql (exact).
-- Read committed only, under the zella_schema_change lock, 2 second lock wait, safe to run twice (DB-2). Grants unchanged.
-- Needs the owner's approval before it is applied to production (NN-4).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
set local client_min_messages = warning;

do $$
declare s text; d text;
  known constant jsonb := '{
    "public.zella_usage_policy()": [
        "65ac9fd723c74129614dff8d6a9d5dfb",
        "ae4d7e936010391c4d7a494b5a1a3cfb"
    ],
    "public.zella_call_usage_totals(uuid,timestamp with time zone,timestamp with time zone)": [
        "39656e9fa783f87462a785eac268f0ec",
        "10cd8571b8bd695ecca340cc6e24830a"
    ],
    "public.zella_call_usage_records(uuid,timestamp with time zone,timestamp with time zone,integer,integer)": [
        "22039e6e2f803d73ca1c172e10d9a9a3",
        "3f1f4c518ee87420185f35af9b170d05"
    ],
    "public.zella_call_usage_summary(uuid,timestamp with time zone,timestamp with time zone)": [
        "43d91d29e3108ed7df48c37927ae9519",
        "36ca17c51bd08a0eb9f314bb967e1287"
    ],
    "public.zella_admin_call_usage(uuid,timestamp with time zone,timestamp with time zone,integer,integer)": [
        "fd0d8f36034c9dd2545087a85bfddb2c",
        "d68f0ef5daf17ff8aa392d5e492d26c5"
    ],
    "public.zella_usage_counts(uuid,timestamp with time zone,timestamp with time zone)": [
        "e686cfe0717090f2241755db6c194d99",
        "5b07bbd37dd0958d3be96fa625aeeaa5"
    ],
    "public.zella_call_allowance(uuid)": [
        "1ba3b3e9c193c28713f066166887d2e3",
        "cd641a68496d7799fd6a791dbab41221"
    ],
    "public.zella_platform_metrics(timestamp with time zone,timestamp with time zone)": [
        "715fb8e29bbb0a3b9b60cc32cada793d",
        "d63f5e6bdc3587122099a5592f66475d"
    ]
  }';   -- production's version, this file's
  made constant jsonb := '{
    "public.zella_call_minutes(uuid[])": "73289d8e2f7d24a7011518502fdb14c4"
  }';
begin
  if to_regclass('public.zella_function_archive') is null or to_regprocedure('public.zella_billing_charge_call(uuid)') is null or to_regclass('public.usage_charges') is null then raise exception 'VERSION_MISMATCH: something this file needs is missing'; end if;
  for s in select jsonb_object_keys(made) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> made ->> s then raise exception 'VERSION_MISMATCH: a different % already exists', s; end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
    d := pg_get_functiondef(s::regprocedure);
    if md5(d) = known -> s ->> 0 then
      insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_usage_as_charged', s, d, md5(d)) on conflict (migration, signature) do nothing;
    elsif md5(d) <> known -> s ->> 1 then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', s;
    end if;
    if not exists (select 1 from public.zella_function_archive z where z.migration = 'zella_usage_as_charged' and z.signature = s
                    and z.definition_md5 = known -> s ->> 0 and md5(z.definition) = known -> s ->> 0) then
      raise exception 'VERSION_MISMATCH: the archived original of % is missing or different', s;
    end if;
  end loop;
end $$;

create or replace function public.zella_call_minutes(p_calls uuid[]) returns table(record_id uuid, minutes numeric)
language sql stable security definer set search_path = public as $$
  -- The minutes of each usage record of these calls, as they were taken from the balance (usage_charges, all changes to the
  -- call included, so one marked spam later is 0). What was charged for a call is split over its records by the charging rule
  -- (zella_billing_charge_call) on the seconds each added; if the two differ (a charge that failed), the call's first record
  -- has what was charged. A call outside any billing period has no charge: the rule alone gives its minutes.
  with u as (
    select r.id, r.business_id, r.call_id, r.entry_kind = 'usage' as first, r.duration_seconds as secs, c.status = 'failed' or c.outcome = 'spam'
             or lower(coalesce(c.metadata ->> 'spam', c.metadata ->> 'is_spam', '')) in ('true', 'yes') as free,
           sum(r.duration_seconds) over (partition by r.call_id order by (r.entry_kind <> 'usage'), r.created_at, r.id) as upto,
           sum(r.duration_seconds) over (partition by r.call_id) as total, min(r.occurred_at) over (partition by r.call_id) as at
      from public.usage_records r left join public.calls c on c.id = r.call_id
     where r.call_id = any (p_calls) and r.usage_type = 'ai_call' and r.status = 'recorded' and r.entry_kind in ('usage', 'adjustment')),
  k as (select (public.zella_billing_settings() ->> 'min_call_seconds')::int as least),
  m as (
    select u.*, case when coalesce(u.free, false) or u.upto < k.least then 0 else ceil(u.upto / 60.0) end as after_it,
           case when coalesce(u.free, false) or u.upto - u.secs < k.least then 0 else ceil((u.upto - u.secs) / 60.0) end as before_it,
           case when coalesce(u.free, false) or u.total < k.least then 0 else ceil(u.total / 60.0) end as by_rule
      from u, k),
  h as (
    select x.call_id, coalesce(g.quantity, case when exists (select 1 from public.billing_periods p where p.business_id = x.business_id
                                                    and p.period_start <= x.at and p.period_end > x.at) then 0 end) as charged
      from (select distinct call_id, business_id, at from u) x
      left join lateral (select sum(z.quantity) as quantity from public.usage_charges z where z.source_kind = 'call' and z.source_id = x.call_id and z.resource = 'minutes') g on true)
  select m.id, (case when h.charged is null or h.charged = m.by_rule then m.after_it - m.before_it when m.first then h.charged else 0 end)::numeric
    from m join h on h.call_id = m.call_id;
$$;
revoke all on function public.zella_call_minutes(uuid[]) from public, anon, authenticated;

CREATE OR REPLACE FUNCTION public.zella_usage_policy()
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  -- how a call is counted, as zella_billing_charge_call charges it (REQ-BIL-14): whole minutes, rounded up; a call shorter
  -- than billing_rules.min_call_seconds isn't counted. The setting call_usage_policy is no longer read: two rules could disagree
  select jsonb_build_object('increment_seconds', 60, 'rounding', 'up', 'minimum_billable_seconds', 0,
                            'ignore_under_seconds', (public.zella_billing_settings() ->> 'min_call_seconds')::int);
$function$;

CREATE OR REPLACE FUNCTION public.zella_call_usage_totals(p_business_id uuid, p_from timestamp with time zone, p_to timestamp with time zone)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  with u as (select * from public.usage_records u where u.business_id = p_business_id and u.usage_type = 'ai_call' and u.status = 'recorded'
                and u.occurred_at >= p_from and u.occurred_at < p_to),
  r as (select u.*, coalesce(m.minutes, u.quantity) as minutes   /* zella_usage_as_charged */
          from u left join public.zella_call_minutes((select array_agg(distinct x.call_id) from u x)) m on m.record_id = u.id)
  select jsonb_build_object(
    'calls', (select count(*) from r where entry_kind = 'usage'),
    'calls_not_counted', (select count(*) from (select 1 from r group by coalesce(call_id, id) having sum(minutes) = 0) z),
    'duration_seconds', coalesce((select sum(duration_seconds) from r), 0),
    'billable_seconds', coalesce((select sum(minutes) * 60 from r), 0)::bigint,
    'usage_minutes', coalesce((select sum(minutes) from r), 0),
    'by_category', coalesce((select jsonb_object_agg(usage_category, jsonb_build_object('calls', n, 'minutes', m)) from
        (select usage_category, count(*) filter (where entry_kind = 'usage') n, sum(minutes) m from r group by usage_category) x), '{}'::jsonb),
    'adjustments', jsonb_build_object('count', (select count(*) from r where entry_kind = 'adjustment'),
                                      'minutes', coalesce((select sum(minutes) from r where entry_kind = 'adjustment'), 0)),
    'last_processed_at', (select max(created_at) from public.usage_records u where u.business_id = p_business_id and u.usage_type = 'ai_call'));
$function$;

CREATE OR REPLACE FUNCTION public.zella_call_usage_records(p_business_id uuid, p_from timestamp with time zone, p_to timestamp with time zone, p_limit integer DEFAULT 25, p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  -- a signed-in user must belong to the business (or be a billing admin); no user = the server (anon can't execute this)
  if auth.uid() is not null and not (public.zella_is_member(p_business_id) or public.zella_admin_can('billing.view')) then raise exception 'NOT_ALLOWED'; end if;
  return jsonb_build_object('total', (select count(*) from public.usage_records u where u.business_id = p_business_id and u.usage_type = 'ai_call' and u.occurred_at >= p_from and u.occurred_at < p_to),
    'rows', coalesce((select jsonb_agg(x order by x ->> 'occurred_at' desc, x ->> 'created_at' desc) from (
      /* zella_usage_as_charged */
      select jsonb_build_object('id', u.id, 'occurred_at', u.occurred_at, 'created_at', u.created_at, 'kind', u.entry_kind, 'category', u.usage_category,
               'duration_seconds', u.duration_seconds, 'billable_seconds', (coalesce(m.minutes, u.quantity) * 60)::bigint, 'minutes', coalesce(m.minutes, u.quantity), 'status', u.status,
               'reconciliation', u.reconciliation_status, 'call_status', c.status, 'direction', c.direction,
               'caller', case when length(public.zella_digits(c.from_number)) >= 4 then '•••' || right(public.zella_digits(c.from_number), 4) end) x
        from public.usage_records u left join public.calls c on c.id = u.call_id
          left join lateral (select z.minutes from public.zella_call_minutes(array[u.call_id]) z where z.record_id = u.id) m on true
       where u.business_id = p_business_id and u.usage_type = 'ai_call' and u.occurred_at >= p_from and u.occurred_at < p_to
       order by u.occurred_at desc, u.created_at desc limit greatest(1, least(coalesce(p_limit, 25), 100)) offset greatest(0, coalesce(p_offset, 0))) y), '[]'::jsonb));
end $function$;

CREATE OR REPLACE FUNCTION public.zella_call_usage_summary(p_business_id uuid, p_from timestamp with time zone DEFAULT NULL::timestamp with time zone, p_to timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare s public.subscriptions; v_from timestamptz := p_from; v_to timestamptz := p_to; v_src text := 'range';
begin
  -- a signed-in user must belong to the business (or be a billing admin); no user = the server (anon can't execute this)
  if auth.uid() is not null and not (public.zella_is_member(p_business_id) or public.zella_admin_can('billing.view')) then raise exception 'NOT_ALLOWED'; end if;
  if v_from is null or v_to is null then
    s := public.zella_current_subscription(p_business_id);
    if s.current_period_start is null or s.current_period_end is null then
      return jsonb_build_object('period', jsonb_build_object('available', false, 'reason', 'Choose a date range: no billing period is configured.'),
                                'allowance', public.zella_call_allowance(p_business_id));
    end if;
    v_from := s.current_period_start; v_to := s.current_period_end; v_src := 'subscription';
  end if;
  if v_to <= v_from or v_to - v_from > interval '400 days' then raise exception 'BAD_RANGE'; end if;
  return jsonb_build_object(
    'period', jsonb_build_object('available', true, 'source', v_src, 'from', v_from, 'to', v_to),
    'totals', public.zella_call_usage_totals(p_business_id, v_from, v_to),
    'counting', public.zella_usage_policy(),   /* zella_usage_as_charged */
    'pending', (select count(*) from public.calls c where c.business_id = p_business_id and c.ai_handled and coalesce(c.started_at, c.created_at) >= v_from
                  and coalesce(c.started_at, c.created_at) < v_to and not exists (select 1 from public.usage_records u where u.usage_type = 'ai_call' and u.call_id = c.id)),
    'issues', jsonb_build_object('open', (select count(*) from public.usage_processing_issues i where i.business_id = p_business_id and i.status = 'open'),
                                 'escalated', (select count(*) from public.usage_processing_issues i where i.business_id = p_business_id and i.status = 'escalated')),
    'allowance', public.zella_call_allowance(p_business_id));
end $function$;

CREATE OR REPLACE FUNCTION public.zella_admin_call_usage(p_business_id uuid DEFAULT NULL::uuid, p_from timestamp with time zone DEFAULT NULL::timestamp with time zone, p_to timestamp with time zone DEFAULT NULL::timestamp with time zone, p_limit integer DEFAULT 50, p_offset integer DEFAULT 0)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_from timestamptz := coalesce(p_from, now() - interval '30 days'); v_to timestamptz := coalesce(p_to, now() + interval '1 day');
begin
  if not public.zella_admin_can('billing.view') then raise exception 'NOT_ALLOWED'; end if;
  perform public.zella_admin_note_read(p_business_id, 'call_usage', null);   /* zella_admin_reads_audited: TEN-6 */
  return jsonb_build_object(
    'records', coalesce((select jsonb_agg(x) from (
        select jsonb_build_object('id', u.id, 'business_id', u.business_id, 'business', b.name, 'occurred_at', u.occurred_at, 'kind', u.entry_kind,
                 'category', u.usage_category, 'duration_seconds', u.duration_seconds, 'billable_seconds', (coalesce(m.minutes, u.quantity) * 60)::bigint, 'minutes', coalesce(m.minutes, u.quantity),   /* zella_usage_as_charged */
                 'provider_call_id', u.provider_call_id, 'reconciliation', u.reconciliation_status, 'processed_by', u.processed_by, 'created_at', u.created_at) x
          from public.usage_records u join public.businesses b on b.id = u.business_id
               left join lateral (select z.minutes from public.zella_call_minutes(array[u.call_id]) z where z.record_id = u.id) m on true
         where u.usage_type = 'ai_call' and (p_business_id is null or u.business_id = p_business_id) and u.occurred_at >= v_from and u.occurred_at < v_to
         order by u.occurred_at desc limit greatest(1, least(coalesce(p_limit, 50), 200)) offset greatest(0, coalesce(p_offset, 0))) y), '[]'::jsonb),
    'issues', coalesce((select jsonb_agg(jsonb_build_object('id', i.id, 'business_id', i.business_id, 'business', b.name, 'call_id', i.call_id, 'kind', i.kind,
                 'status', i.status, 'attempts', i.attempts, 'last_error', i.last_error, 'detail', i.detail, 'created_at', i.created_at, 'next_attempt_at', i.next_attempt_at)
               order by i.created_at desc)
          from public.usage_processing_issues i left join public.businesses b on b.id = i.business_id
         where i.status <> 'resolved' and (p_business_id is null or i.business_id = p_business_id)), '[]'::jsonb),
    'threshold_events', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'business_id', e.business_id, 'business', b.name, 'threshold', e.threshold_key,
                 'period', e.period_key, 'event_type', e.event_type, 'usage_minutes', e.usage_minutes, 'limit_minutes', e.limit_minutes, 'created_at', e.created_at,
                 'delivery_status', n.delivery_status, 'delivery_error', n.delivery_error) order by e.created_at desc)
          from public.usage_threshold_events e join public.businesses b on b.id = e.business_id left join public.staff_notifications n on n.id = e.notification_id
         where (p_business_id is null or e.business_id = p_business_id) and e.created_at >= v_from), '[]'::jsonb),
    'audit', coalesce((select jsonb_agg(jsonb_build_object('at', a.created_at, 'action', a.action, 'business_id', a.business_id, 'user_id', a.user_id, 'detail', a.new_data) order by a.created_at desc)
          from (select * from public.audit_logs where action like 'billing.usage%' and (p_business_id is null or business_id = p_business_id) order by created_at desc limit 50) a), '[]'::jsonb),
    'policy', public.zella_usage_policy(),
    'can_retry', public.zella_admin_can('billing.manage'));
end $function$;

CREATE OR REPLACE FUNCTION public.zella_usage_counts(p_business_id uuid, p_from timestamp with time zone, p_to timestamp with time zone)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select jsonb_build_object(
    'voice_minutes', (public.zella_call_usage_totals(p_business_id, p_from, p_to) ->> 'usage_minutes')::numeric /* zella_usage_from_ledger, as charged */,
    'sms_messages', (select count(*) from public.sms_messages where business_id = p_business_id and direction = 'outbound'
                      and status <> 'failed' and created_at >= p_from and created_at < p_to),
    'phone_numbers', (select count(*) from public.business_phone_numbers where business_id = p_business_id and status = 'active'),
    'team_members', (select count(*) from public.business_members where business_id = p_business_id and status = 'active')
                    + (select count(*) from public.business_invitations where business_id = p_business_id and status in ('pending', 'sent') and role <> 'owner'),
    'automations', (select count(*) from public.automations where business_id = p_business_id and status = 'active'),
    'integrations', (select count(*) from public.integrations where business_id = p_business_id and status = 'active'));
$function$;

CREATE OR REPLACE FUNCTION public.zella_call_allowance(p_business_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare s public.subscriptions; v_limit numeric; v_used numeric; v_raw text; t jsonb;
begin
  s := public.zella_current_subscription(p_business_id);
  if s.id is null then return jsonb_build_object('configured', false, 'reason', 'no_active_subscription'); end if;
  if (public.zella_billing_plan_current(p_business_id)).id is not null then   /* zella_billing_allowances */
    v_raw := public.zella_billing_balance(p_business_id, 'minutes')::text;
    if not (v_raw::jsonb ->> 'configured')::boolean then return jsonb_build_object('configured', false, 'reason', v_raw::jsonb ->> 'reason', 'subscription_id', s.id); end if;
    return jsonb_build_object('configured', true, 'subscription_id', s.id, 'subscription_status', s.status, 'period_from', v_raw::jsonb ->> 'period_from',
      'period_to', v_raw::jsonb ->> 'period_to', 'included_minutes', (v_raw::jsonb ->> 'included')::numeric, 'consumed_minutes', (v_raw::jsonb ->> 'used')::numeric,
      'remaining_minutes', (v_raw::jsonb ->> 'remaining')::numeric, 'percent_used', (v_raw::jsonb ->> 'percent_used')::numeric,
      'exhausted', (v_raw::jsonb ->> 'exhausted')::boolean);
  end if;
  if s.current_period_start is null or s.current_period_end is null then return jsonb_build_object('configured', false, 'reason', 'no_billing_period', 'subscription_id', s.id); end if;
  select p.limits ->> 'voice_minutes' into v_raw from public.plans p where p.id = s.plan_id;
  if v_raw is null or v_raw !~ '^[0-9]+(\.[0-9]+)?$' then return jsonb_build_object('configured', false, 'reason', 'no_minute_allowance_in_plan', 'subscription_id', s.id); end if;
  v_limit := v_raw::numeric;
  /* zella_usage_as_charged: counted as a charge would be. "Used up" is what the call gate reads, so it also needs that much real call
     time: counting in whole minutes never closes a business's phone sooner than the seconds would */
  t := public.zella_call_usage_totals(p_business_id, s.current_period_start, s.current_period_end);
  v_used := (t ->> 'usage_minutes')::numeric;
  return jsonb_build_object('configured', true, 'subscription_id', s.id, 'subscription_status', s.status, 'period_from', s.current_period_start, 'period_to', s.current_period_end,
    'included_minutes', v_limit, 'consumed_minutes', v_used, 'remaining_minutes', greatest(v_limit - v_used, 0),
    'percent_used', case when v_limit > 0 then round(v_used * 100 / v_limit, 1) end, 'exhausted', v_limit > 0 and v_used >= v_limit and (t ->> 'duration_seconds')::numeric / 60 >= v_limit);
end $function$;

CREATE OR REPLACE FUNCTION public.zella_platform_metrics(p_from timestamp with time zone DEFAULT (now() - '7 days'::interval), p_to timestamp with time zone DEFAULT now())
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select jsonb_build_object(
    'period', jsonb_build_object('from', p_from, 'to', p_to),
    'automation_runs', (select jsonb_build_object('total', count(*), 'succeeded', count(*) filter (where status in ('completed','success')),
        'failed', count(*) filter (where status in ('failed','error')), 'waiting', count(*) filter (where status in ('running','pending','waiting')))
        from automation_runs where created_at >= p_from and created_at < p_to),
    'integrations', (select jsonb_build_object('total', count(*), 'with_errors', count(*) filter (where coalesce(error_count, 0) > 0 or status in ('error','failed','expired'))) from integrations),
    'usage', (select coalesce(jsonb_object_agg(usage_type, total), '{}'::jsonb)
        from (select r.usage_type, sum(coalesce(m.minutes, r.quantity)) total from usage_records r   /* zella_usage_as_charged */
                left join public.zella_call_minutes((select array_agg(distinct x.call_id) from usage_records x where x.usage_type = 'ai_call' and x.created_at >= p_from and x.created_at < p_to)) m on m.record_id = r.id
               where r.created_at >= p_from and r.created_at < p_to group by 1) u),
    'knowledge_sync', (select jsonb_build_object('items', count(*), 'updated_in_period', count(*) filter (where updated_at >= p_from and updated_at < p_to)) from knowledge_items),
    'businesses', (select jsonb_build_object('active', count(*) filter (where suspended_at is null and cancelled_at is null), 'suspended', count(*) filter (where suspended_at is not null)) from businesses)
  );
$function$;

-- each came out as this file's version, or nothing changes
do $$
declare s text;
  want constant jsonb := '{
    "public.zella_usage_policy()": "ae4d7e936010391c4d7a494b5a1a3cfb",
    "public.zella_call_usage_totals(uuid,timestamp with time zone,timestamp with time zone)": "10cd8571b8bd695ecca340cc6e24830a",
    "public.zella_call_usage_records(uuid,timestamp with time zone,timestamp with time zone,integer,integer)": "3f1f4c518ee87420185f35af9b170d05",
    "public.zella_call_usage_summary(uuid,timestamp with time zone,timestamp with time zone)": "36ca17c51bd08a0eb9f314bb967e1287",
    "public.zella_admin_call_usage(uuid,timestamp with time zone,timestamp with time zone,integer,integer)": "d68f0ef5daf17ff8aa392d5e492d26c5",
    "public.zella_usage_counts(uuid,timestamp with time zone,timestamp with time zone)": "5b07bbd37dd0958d3be96fa625aeeaa5",
    "public.zella_call_allowance(uuid)": "cd641a68496d7799fd6a791dbab41221",
    "public.zella_platform_metrics(timestamp with time zone,timestamp with time zone)": "d63f5e6bdc3587122099a5592f66475d",
    "public.zella_call_minutes(uuid[])": "73289d8e2f7d24a7011518502fdb14c4"
  }';
begin
  for s in select jsonb_object_keys(want) loop
    if md5(pg_get_functiondef(s::regprocedure)) <> want ->> s then raise exception 'VERSION_MISMATCH: % came out different', s; end if;
  end loop;
end $$;
commit;
