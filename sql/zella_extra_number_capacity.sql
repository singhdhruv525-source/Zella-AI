-- Zella Voice: a paid extra number gives its business one more number it can assign (owner decision R8 of 3 Dec 2026,
-- on the review of sql/zella_location_number_billing.sql, PR #185; ARC-7: one place for the rule).
-- Before: the number limit checked by zella_phone_capacity_trg (through zella_entitlement_allows, from
-- sql/zella_plan_limits_closed.sql) was the plan's phone_numbers only, so an owner at the included limit who paid for an
-- extra number still got PHONE_NUMBER_LIMIT_REACHED.
-- After:
--   zella_extra_numbers_paid(business) (new, server only): the business's paid extra numbers in force: extra_phone_number
--     lines that are active, or ending and not yet at their end (already paid to the period end).
--   zella_entitlement_allows(business, 'phone_numbers', add): the plan's limit plus those lines. Nothing else changes:
--     a business with no saved plan is still not limited (BIL-8), a saved plan without a readable value still refuses
--     (SEC-9), other limits are untouched.
--   zella_plan_limit_state(business): the phone number limit shown is the same sum (never a number that isn't enforced).
-- No price, limit or ceiling is added or changed (BIZ-7). Each replaced function must be sql/zella_plan_limits_closed.sql's
-- version (archived first) or this file's, otherwise VERSION_MISMATCH and nothing changes. Safe to run twice.
-- zella_entitlement_allows is that file's version rebuilt on sql/zella_usage_month.sql (a205b26b..., 5 Dec 2026): the
-- usage month without a subscription stays the business's own (owner decision T5); only the R8 line is added here.
-- Dependencies: sql/zella_plan_limits_closed.sql, sql/zella_location_number_billing.sql (both built, not applied).
-- Rollback: sql/rollback/zella_extra_number_capacity_rollback.sql (exact; no row is touched).
-- Tests: tests/extra_line_money_rules/run.sh (R8). Needs the owner's approval before production (NN-4).
begin;

do $$
declare s text; d text;
  known constant jsonb := '{
    "public.zella_entitlement_allows(uuid,text,numeric)": ["a205b26bbf20bd19a315aa75773114dc", "14ce759609e94c688c5bc799a94a0794"],
    "public.zella_plan_limit_state(uuid)": ["64fb7533e21aed5965d5b2e4c369c8e8", "04b29e2e5ba2f02b1c953190c079602e"]
  }';
  owned constant jsonb := '{
    "public.zella_extra_numbers_paid(uuid)": "9a58a11c1970357ca7f85024b42e5a0f"
  }';
begin
  if to_regclass('public.billing_extra_lines') is null or to_regprocedure('public.zella_plan_limit_state(uuid)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_plan_limits_closed.sql and sql/zella_location_number_billing.sql first';
  end if;
  for s in select jsonb_object_keys(known) loop
    d := pg_get_functiondef(s::regprocedure);
    if md5(d) = known -> s ->> 0 then
      insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_extra_number_capacity', s, d, md5(d))
      on conflict (migration, signature) do nothing;
    elsif md5(d) <> known -> s ->> 1 then raise exception 'VERSION_MISMATCH: % is not a version this file was written for', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'VERSION_MISMATCH: % is not the version this file makes', s;
    end if;
  end loop;
end $$;

-- The paid extra numbers in force: active, or ending and still paid to the period end.
create or replace function public.zella_extra_numbers_paid(p_business_id uuid) returns integer
language sql stable security definer set search_path = public as $$
  select count(*)::integer from public.billing_extra_lines
   where business_id = p_business_id and kind = 'extra_phone_number' and (status = 'active' or (status = 'ending' and ends_at > now()));
$$;
revoke all on function public.zella_extra_numbers_paid(uuid) from public, anon, authenticated;
grant execute on function public.zella_extra_numbers_paid(uuid) to service_role;

create or replace function public.zella_entitlement_allows(p_business_id uuid, p_key text, p_add numeric default 1)
 returns boolean
 language plpgsql
 stable security definer
 set search_path to 'public'
as $function$
declare b public.business_plans; s public.subscriptions; v_raw text; v_limit numeric; v_used numeric; m record;
begin
  b := public.zella_billing_plan_current(p_business_id);
  s := public.zella_current_subscription(p_business_id);
  v_raw := public.zella_plan_limits(p_business_id) ->> p_key;
  if b.id is not null then
    -- a saved plan of its own limits the business with or without a subscription; a missing or unreadable value is
    -- refused, never unlimited (SEC-9) /* zella_plan_limits_closed */
    if v_raw is null or v_raw !~ '^\s*[0-9]{1,9}(\.[0-9]+)?\s*$' then return false; end if;
  else
    -- no saved plan: no plan-based limit (BIL-8), or the shared plan's through a subscription, as before
    if s.id is null or v_raw is null or v_raw !~ '^\s*[0-9]{1,9}(\.[0-9]+)?\s*$' then return true; end if;
  end if;
  v_limit := v_raw::numeric;
  -- each paid extra number gives one more number on top of the plan's (owner decision R8) /* zella_extra_number_capacity */
  if p_key = 'phone_numbers' then v_limit := v_limit + public.zella_extra_numbers_paid(p_business_id); end if;
  m := public.zella_business_month(p_business_id, now());   /* zella_usage_month */
  v_used := coalesce((public.zella_usage_counts(p_business_id, coalesce(s.current_period_start, m.month_start),
                       coalesce(s.current_period_end, m.month_end)) ->> p_key)::numeric, 0);
  return v_used + coalesce(p_add, 0) <= v_limit;
end $function$;

create or replace function public.zella_plan_limit_state(p_business_id uuid)
returns jsonb language plpgsql stable security definer set search_path = public as $$
declare b public.business_plans; s public.subscriptions; l jsonb; u jsonb; i jsonb; v_status text; v_seat numeric; v_num numeric; m record;
begin
  if auth.uid() is null or not (public.zella_has_role(p_business_id, array['owner','admin','manager','staff','viewer'])
                                or public.zella_admin_can('billing.view')) then raise exception 'NOT_ALLOWED'; end if;
  b := public.zella_billing_plan_current(p_business_id);
  s := public.zella_current_subscription(p_business_id);
  l := public.zella_plan_limits(p_business_id);
  i := public.zella_language_plan_info(p_business_id);
  -- the same window zella_entitlement_allows enforces: the subscription's period, else the business's own month
  -- (zella_business_month), never the server's (CodeAnt on #288)
  m := public.zella_business_month(p_business_id, now());
  u := public.zella_usage_counts(p_business_id, coalesce(s.current_period_start, m.month_start), coalesce(s.current_period_end, m.month_end));
  v_status := case when b.id is not null then 'plan' when s.id is not null then 'shared_plan' else 'no_plan' end;
  -- the limit the database enforces, or null when none is (never a number that isn't enforced)
  if v_status <> 'no_plan' and l ->> 'team_members' ~ '^\s*[0-9]{1,9}\s*$' then v_seat := (l ->> 'team_members')::numeric;
  elsif v_status = 'plan' then v_seat := 0; end if;   -- a saved plan without a value refuses every seat
  if v_status <> 'no_plan' and l ->> 'phone_numbers' ~ '^\s*[0-9]{1,9}\s*$' then v_num := (l ->> 'phone_numbers')::numeric + public.zella_extra_numbers_paid(p_business_id);
  elsif v_status = 'plan' then v_num := 0; end if;
  return jsonb_build_object('status', v_status, 'plan_version', b.version,
    'team_seats', jsonb_build_object('limit', v_seat, 'used', coalesce((u ->> 'team_members')::int, 0)),
    'phone_numbers', jsonb_build_object('limit', v_num, 'used', coalesce((u ->> 'phone_numbers')::int, 0)),
    'languages', jsonb_build_object('limit', (i ->> 'allowance')::int, 'allowed', i -> 'plan_languages'));
end $$;

-- the replaced functions must now be exactly this file's
do $$
declare s text; known constant jsonb := '{
    "public.zella_entitlement_allows(uuid,text,numeric)": "14ce759609e94c688c5bc799a94a0794",
    "public.zella_plan_limit_state(uuid)": "04b29e2e5ba2f02b1c953190c079602e",
    "public.zella_extra_numbers_paid(uuid)": "9a58a11c1970357ca7f85024b42e5a0f"
  }';
begin
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) <> known ->> s then raise exception 'VERSION_MISMATCH: % after the change is not this file''s version (md5 %)', s, md5(pg_get_functiondef(s::regprocedure)); end if;
  end loop;
end $$;

commit;
