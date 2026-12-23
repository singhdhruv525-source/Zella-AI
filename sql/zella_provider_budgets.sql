-- Zella Voice: a monthly budget for each outside service, with warnings at 80% and 100%, and six months of costs (the
-- Providers page, owner, 16 Dec 2026: "yes add everything").
-- Before: the two Zella Voice owners can type in a service's monthly bill (sql/zella_provider_checks_more.sql,
-- provider_bills); voice costs are estimated by zella_voice_usage_summary. Nothing compares them with a limit, and there
-- is no read of past months.
-- After (new objects only; nothing existing is changed):
--   1. provider_budgets: one row per outside service, the monthly budget an owner set. Server only (row security on, no
--      policies, no grants to signed in people).
--   2. zella_provider_budget_set(actor, provider, monthly_cents, currency): either Zella Voice owner (the approver check
--      zella_provider_bill_set uses); 0 to $1,000,000 a month; one of the price currencies; null monthly_cents removes
--      the budget. Audited as billing.provider_budget_set (or billing.provider_budget_removed) with the old and the new
--      row, in the same transaction.
--   3. zella_provider_budgets(actor): every budget with this month's spend so far and the share used, for the same owners.
--   4. zella_provider_month_spend(month): server only. This month's spend per service in cents and currency: the bill
--      an owner typed in, plus, for Vapi and Telnyx, the voice estimate (zella_voice_usage_summary) in the same currency.
--   5. zella_provider_budget_check(): server only, nothing scheduled. Raises a platform alert (zella_platform_alert,
--      kind provider_budget) once a service passes 80% of its budget (warning) and again at 100% (urgent), one alert per
--      service, month and level (dedupe key provider_budget:<service>:<YYYY-MM>:<80|100>). Returns what it raised.
--      Run it from the page's server action or a job a Zella Voice owner switches on later.
--   6. zella_provider_cost_history(actor, months): the last 1 to 12 months (this month included) of typed bills and voice
--      estimates per service, for the same two owners.
-- Every function is absent or exactly this file's version, otherwise VERSION_MISMATCH and nothing changes.
-- Nothing is sent anywhere (NN-3): an alert email only goes out once Zella Voice emails are live.
-- Needs sql/zella_provider_checks_more.sql first (provider_bills). Safe to run twice. Needs the owner's approval (NN-4).
-- Rollback: sql/rollback/zella_provider_budgets_rollback.sql (the five functions dropped; provider_budgets and any
-- alerts kept, DB-4).
-- Tests: tests/provider_budgets/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare r record; m text;
begin
  if to_regclass('public.provider_bills') is null then
    raise exception 'VERSION_MISMATCH: needs sql/zella_provider_checks_more.sql first (provider_bills)';
  end if;
  for r in select * from (values
      ('public.zella_platform_is_approver(uuid)'), ('public.zella_actor_audit(uuid,text,text,uuid,uuid,jsonb,jsonb)'),
      ('public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)'), ('public.zella_voice_usage_summary(timestamptz,timestamptz)')) v(sig)
  loop
    if to_regprocedure(r.sig) is null then raise exception 'VERSION_MISMATCH: needs %', r.sig; end if;
  end loop;
  if to_regclass('public.provider_budgets') is not null and not exists (select 1 from information_schema.columns
       where table_schema = 'public' and table_name = 'provider_budgets' and column_name = 'monthly_cents') then
    raise exception 'VERSION_MISMATCH: a different provider_budgets table already exists';
  end if;
  -- each new function is absent or exactly this file's version 
  for r in select * from (values
      ('public.zella_provider_budget_set(uuid,text,bigint,text)', '5939f547993ba44716c7acf362eb143e'),
      ('public.zella_provider_budgets(uuid)', 'a0469d41e0f4899b33ba08add35cb367'),
      ('public.zella_provider_month_spend(date)', '9b249a6a169b8f0a3709ed4a665688a8'),
      ('public.zella_provider_budget_check()', 'e3895abd1408e7d99b998eaa9a23bd4e'),
      ('public.zella_provider_cost_history(uuid,integer)', '5111b176d81f00d7ff74932a785ea0b8')) v(sig, want)
  loop
    if to_regprocedure(r.sig) is not null then
      m := md5(pg_get_functiondef(r.sig::regprocedure));
      if m <> r.want then raise exception 'VERSION_MISMATCH: % is not this file''s version', r.sig; end if;
    end if;
  end loop;
end $$;

create table if not exists public.provider_budgets (
  provider text primary key check (provider in ('supabase', 'telnyx', 'vapi', 'deepgram', 'anthropic', 'cartesia', 'elevenlabs',
    'stripe', 'resend', 'n8n', 'google', 'microsoft', 'google-business', 'google-ads', 'meta', 'shopify')),
  monthly_cents bigint not null check (monthly_cents between 0 and 100000000),
  currency text not null default 'USD' check (currency in ('USD', 'CAD', 'GBP', 'EUR', 'AUD')),
  set_by uuid,
  set_at timestamptz not null default now()
);
alter table public.provider_budgets enable row level security;
revoke all on table public.provider_budgets from public, anon, authenticated;
grant all on table public.provider_budgets to service_role;

create or replace function public.zella_provider_budget_set(p_actor uuid, p_provider text, p_monthly_cents bigint,
  p_currency text default 'USD') returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_before public.provider_budgets; v public.provider_budgets;
begin
  if not public.zella_platform_is_approver(p_actor) then raise exception 'APPROVER_REQUIRED'; end if;
  if p_provider is null or p_provider not in ('supabase', 'telnyx', 'vapi', 'deepgram', 'anthropic', 'cartesia', 'elevenlabs',
      'stripe', 'resend', 'n8n', 'google', 'microsoft', 'google-business', 'google-ads', 'meta', 'shopify') then
    raise exception 'INVALID_PROVIDER';
  end if;
  select * into v_before from public.provider_budgets where provider = p_provider for update;
  if p_monthly_cents is null then
    if v_before.provider is null then return jsonb_build_object('provider', p_provider, 'removed', false); end if;
    delete from public.provider_budgets where provider = p_provider;
    perform public.zella_actor_audit(p_actor, 'billing.provider_budget_removed', 'provider_budget', null, null, to_jsonb(v_before), null);
    return jsonb_build_object('provider', p_provider, 'removed', true);
  end if;
  if p_monthly_cents < 0 or p_monthly_cents > 100000000 then raise exception 'INVALID_AMOUNT'; end if;
  if coalesce(p_currency, 'USD') not in ('USD', 'CAD', 'GBP', 'EUR', 'AUD') then raise exception 'INVALID_CURRENCY'; end if;
  insert into public.provider_budgets (provider, monthly_cents, currency, set_by, set_at)
  values (p_provider, p_monthly_cents, coalesce(p_currency, 'USD'), p_actor, now())
  on conflict (provider) do update set monthly_cents = excluded.monthly_cents, currency = excluded.currency,
    set_by = excluded.set_by, set_at = excluded.set_at
  returning * into v;
  perform public.zella_actor_audit(p_actor, 'billing.provider_budget_set', 'provider_budget', null, null,
    case when v_before.provider is null then null else to_jsonb(v_before) end, to_jsonb(v));
  return to_jsonb(v);
end $$;

-- This month's (or a given month's) spend per service: typed bills plus the Vapi and Telnyx voice estimates.
-- [{ provider, currency, cents, from_bill, from_voice }]
create or replace function public.zella_provider_month_spend(p_month date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_from timestamptz; v_to timestamptz; v_voice jsonb;
begin
  if p_month is null or p_month <> date_trunc('month', p_month)::date then raise exception 'INVALID_MONTH'; end if;
  v_from := p_month::timestamptz;
  v_to := least((p_month + interval '1 month')::timestamptz, now());
  v_voice := case when v_to > v_from then public.zella_voice_usage_summary(v_from, v_to) -> 'by_provider' else '[]'::jsonb end;
  return coalesce((
    select jsonb_agg(jsonb_build_object('provider', g.provider, 'currency', g.currency, 'cents', g.cents,
             'from_bill', g.from_bill, 'from_voice', g.from_voice) order by g.provider, g.currency)
      from (
        select s.provider, s.currency, sum(s.cents)::bigint cents, bool_or(s.src = 'bill') from_bill, bool_or(s.src = 'voice') from_voice
          from (
            select b.provider, b.currency, b.amount_cents::numeric cents, 'bill' src from public.provider_bills b where b.month = p_month
            union all
            select x ->> 'provider', upper(x ->> 'currency'), round((x ->> 'estimated_cost')::numeric * 100), 'voice'
              from jsonb_array_elements(coalesce(v_voice, '[]'::jsonb)) x
             where x ->> 'provider' in ('vapi', 'telnyx') and (x ->> 'estimated_cost') ~ '^-?[0-9]+(\.[0-9]+)?$'
          ) s group by s.provider, s.currency) g), '[]'::jsonb);
end $$;

create or replace function public.zella_provider_budgets(p_actor uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_spend jsonb;
begin
  if not public.zella_platform_is_approver(p_actor) then raise exception 'APPROVER_REQUIRED'; end if;
  v_spend := public.zella_provider_month_spend(date_trunc('month', now())::date);
  return jsonb_build_object('month', date_trunc('month', now())::date, 'rows', coalesce((
    select jsonb_agg(jsonb_build_object('provider', b.provider, 'monthly_cents', b.monthly_cents, 'currency', b.currency,
             'set_at', b.set_at, 'spent_cents', coalesce(s.cents, 0),
             'used_percent', case when b.monthly_cents > 0 then round(coalesce(s.cents, 0) * 100.0 / b.monthly_cents) end)
           order by b.provider)
      from public.provider_budgets b
      left join lateral (select sum((x ->> 'cents')::bigint) cents from jsonb_array_elements(v_spend) x
                          where x ->> 'provider' = b.provider and x ->> 'currency' = b.currency) s on true), '[]'::jsonb));
end $$;

create or replace function public.zella_provider_budget_check() returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_month date := date_trunc('month', now())::date; v_spend jsonb; r record; v_out jsonb := '[]'::jsonb; v_level int;
begin
  v_spend := public.zella_provider_month_spend(v_month);
  for r in
    select b.provider, b.monthly_cents, b.currency, coalesce(s.cents, 0) spent
      from public.provider_budgets b
      left join lateral (select sum((x ->> 'cents')::bigint) cents from jsonb_array_elements(v_spend) x
                          where x ->> 'provider' = b.provider and x ->> 'currency' = b.currency) s on true
     where b.monthly_cents > 0
  loop
    v_level := case when r.spent >= r.monthly_cents then 100 when r.spent * 100 >= r.monthly_cents * 80 then 80 else 0 end;
    continue when v_level = 0;
    perform public.zella_platform_alert('provider_budget',
      initcap(r.provider) || case when v_level = 100 then ' is over its monthly budget' else ' has used 80% of its monthly budget' end,
      'Spent ' || to_char(r.spent / 100.0, 'FM999999990.00') || ' ' || r.currency || ' of ' || to_char(r.monthly_cents / 100.0, 'FM999999990.00')
        || ' ' || r.currency || ' this month.',
      case when v_level = 100 then 'urgent' else 'warning' end, null,
      'provider_budget:' || r.provider || ':' || to_char(v_month, 'YYYY-MM') || ':' || v_level,
      jsonb_build_object('provider', r.provider, 'spent_cents', r.spent, 'monthly_cents', r.monthly_cents, 'currency', r.currency));
    v_out := v_out || jsonb_build_array(jsonb_build_object('provider', r.provider, 'level', v_level));
  end loop;
  return v_out;
end $$;

create or replace function public.zella_provider_cost_history(p_actor uuid, p_months integer default 6) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_n int; v_first date; m date; v_rows jsonb := '[]'::jsonb;
begin
  if not public.zella_platform_is_approver(p_actor) then raise exception 'APPROVER_REQUIRED'; end if;
  if p_months is null or p_months < 1 or p_months > 12 then raise exception 'INVALID_MONTHS'; end if;
  v_n := p_months;
  v_first := (date_trunc('month', now()) - make_interval(months => v_n - 1))::date;
  for m in select generate_series(v_first, date_trunc('month', now())::date, interval '1 month')::date loop
    v_rows := v_rows || jsonb_build_array(jsonb_build_object('month', m, 'spend', public.zella_provider_month_spend(m)));
  end loop;
  return jsonb_build_object('months', v_rows);
end $$;

revoke all on function public.zella_provider_budget_set(uuid, text, bigint, text), public.zella_provider_budgets(uuid),
  public.zella_provider_month_spend(date), public.zella_provider_budget_check(), public.zella_provider_cost_history(uuid, integer)
  from public, anon, authenticated;
grant execute on function public.zella_provider_budget_set(uuid, text, bigint, text), public.zella_provider_budgets(uuid),
  public.zella_provider_month_spend(date), public.zella_provider_budget_check(), public.zella_provider_cost_history(uuid, integer)
  to service_role;

do $$
declare r record;
begin
  for r in select * from (values
      ('public.zella_provider_budget_set(uuid,text,bigint,text)', '5939f547993ba44716c7acf362eb143e'),
      ('public.zella_provider_budgets(uuid)', 'a0469d41e0f4899b33ba08add35cb367'),
      ('public.zella_provider_month_spend(date)', '9b249a6a169b8f0a3709ed4a665688a8'),
      ('public.zella_provider_budget_check()', 'e3895abd1408e7d99b998eaa9a23bd4e'),
      ('public.zella_provider_cost_history(uuid,integer)', '5111b176d81f00d7ff74932a785ea0b8')) v(sig, want)
  loop
    if md5(pg_get_functiondef(r.sig::regprocedure)) <> r.want then raise exception 'VERSION_MISMATCH: % came out different', r.sig; end if;
  end loop;
end $$;
commit;
