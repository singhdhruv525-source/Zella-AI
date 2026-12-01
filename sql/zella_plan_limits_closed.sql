-- Zella Voice: plan limits come from each business's own saved plan, with or without a subscription, and never mean
-- "unlimited" (owner controls audit for Plans, 1 Dec 2026, item 2; SEC-9 fails closed, BIL-8, TEN-7).
-- Before: team seats and phone numbers were checked only while a subscription existed (zella_entitlement_allows
-- returned true without one, so before payments nothing was limited), a number moved to another business by changing
-- business_id skipped the check, and languages were counted (a two-language plan allowed Hindi) and unlimited without a
-- subscription.
-- After:
--   zella_entitlement_allows(business, key, add): the limit is the plan in force (zella_plan_limits: the business's own
--     plan version, else a shared plan through its subscription). No limit known (no plan of its own, no subscription,
--     a shared plan without that key, or an unreadable value) = refused. Usage is counted in the subscription's period,
--     or the calendar month without one (seats and numbers are current counts either way).
--   zella_team_capacity_trg / zella_phone_capacity_trg: refuse PLAN_REQUIRED when the business has no plan of its own
--     and no subscription (seats and numbers have no documented default: ARCHITECTURE §9.3 item 8, REQ-BIL-01), else
--     TEAM_LIMIT_REACHED / PHONE_NUMBER_LIMIT_REACHED as before. Owner invitations are still never counted. The phone
--     trigger now also runs when business_id changes (an active number moved to another business is counted there).
--   zella_language_plan_info: every source names its languages. Own plan: its languages (unchanged). Shared plan: English
--     and Spanish (E2) up to its count; an unreadable count is English only. No plan and no subscription: English and
--     Spanish, 2 (E2, the platform's own limit until plans add more). allowance is never null.
--   zella_language_allowance: the allowance above, with or without a subscription; never null (null meant unlimited).
--   zella_business_language_plan (exact text replacement): at call time, extra languages the plan doesn't include are
--     dropped before the count cap.
-- No limit value, price or ceiling is added or changed (BIZ-7): every number comes from the business's saved plan or an
-- existing shared plan. Each function must be production's version (md5 below, read from the isolated copy built by
-- tests/lib/build_live.sh) or exactly this file's, otherwise VERSION_MISMATCH and nothing changes; the originals are
-- archived in zella_function_archive. Safe to run twice.
-- Who is affected: a business with no saved plan can't invite staff or activate a number until its plan is saved; a
-- business over its own plan's seats or numbers can't add more (nothing existing is removed or switched off).
-- Needs the owner's approval before it is applied to production. Rollback: sql/rollback/zella_plan_limits_closed_rollback.sql.
-- Tests: tests/plan_limits_closed/run.sh.
begin;

do $$
declare s text; d text;
  known constant jsonb := '{
    "public.zella_entitlement_allows(uuid,text,numeric)": ["a7780d565d9ca6063b05225d0ceb3ed8", "71a1b5e02bec12fd51cec23cc9dde8b6"],
    "public.zella_team_capacity_trg()": ["3cfa845dc9e75f1bc7ad6dd6b30dfe03", "bb23e60619175afd02f825d045c7a8c0"],
    "public.zella_phone_capacity_trg()": ["af9b2976f9d865cc43f84f71df349d81", "9741183e12b470c6ea8a4b699b9c5d56"],
    "public.zella_language_plan_info(uuid)": ["c5efd6a0c146d9a95355cea3338ddd1e", "7307826cf5a789171541815e319d73b8"],
    "public.zella_language_allowance(uuid)": ["9af7cabc1b5d46c9bee041f89d718732", "6a61958954a932bd61eb0bc506a804bf"],
    "public.zella_business_language_plan(uuid)": ["199aa9a1b62fb2ef519e04e1b6547ac4", "4eb32357c9ce4356d05fb8b7174c8921"]
  }';
begin
  if to_regclass('public.zella_function_archive') is null or to_regprocedure('public.zella_language_family(text)') is null
     or to_regprocedure('public.zella_plan_limits(uuid)') is null then
    raise exception 'VERSION_MISMATCH: zella_function_archive, zella_language_family or zella_plan_limits is missing';
  end if;
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
    d := pg_get_functiondef(s::regprocedure);
    if md5(d) = known -> s ->> 0 then
      insert into public.zella_function_archive (migration, signature, definition, definition_md5)
      values ('zella_plan_limits_closed', s, d, md5(d)) on conflict (migration, signature) do nothing;
    elsif md5(d) <> known -> s ->> 1 then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', s;
    end if;
  end loop;
end $$;

create or replace function public.zella_entitlement_allows(p_business_id uuid, p_key text, p_add numeric default 1)
 returns boolean
 language plpgsql
 stable security definer
 set search_path to 'public'
as $function$
declare s public.subscriptions; v_raw text; v_limit numeric; v_used numeric;
begin
  -- the plan in force: the business's own saved plan, else a shared plan through its subscription (zella_plan_limits);
  -- no limit known = refused, never unlimited (SEC-9, BIL-8) /* zella_plan_limits_closed */
  v_raw := public.zella_plan_limits(p_business_id) ->> p_key;
  if v_raw is null or v_raw !~ '^\s*[0-9]{1,9}(\.[0-9]+)?\s*$' then return false; end if;
  v_limit := v_raw::numeric;
  s := public.zella_current_subscription(p_business_id);
  v_used := coalesce((public.zella_usage_counts(p_business_id, coalesce(s.current_period_start, date_trunc('month', now())),
                       coalesce(s.current_period_end, date_trunc('month', now()) + interval '1 month')) ->> p_key)::numeric, 0);
  return v_used + coalesce(p_add, 0) <= v_limit;
end $function$;

create or replace function public.zella_team_capacity_trg()
 returns trigger
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
begin
  if new.role <> 'owner' and not public.zella_entitlement_allows(new.business_id, 'team_members', 1) then
    -- no plan of its own and no subscription: seats have no default (ARCHITECTURE §9.3 item 8) /* zella_plan_limits_closed */
    if public.zella_billing_plan_current(new.business_id) is null and public.zella_current_subscription(new.business_id) is null then
      raise exception 'PLAN_REQUIRED';
    end if;
    raise exception 'TEAM_LIMIT_REACHED';
  end if;
  return new;
end $function$;

create or replace function public.zella_phone_capacity_trg()
 returns trigger
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
begin
  -- also when an active number is moved to another business: it is counted there /* zella_plan_limits_closed */
  if new.status = 'active' and (tg_op = 'INSERT' or old.status is distinct from 'active' or old.business_id is distinct from new.business_id)
     and not public.zella_entitlement_allows(new.business_id, 'phone_numbers', 1) then
    if public.zella_billing_plan_current(new.business_id) is null and public.zella_current_subscription(new.business_id) is null then
      raise exception 'PLAN_REQUIRED';
    end if;
    raise exception 'PHONE_NUMBER_LIMIT_REACHED';
  end if;
  return new;
end $function$;

create or replace function public.zella_language_plan_info(p_business_id uuid)
 returns jsonb
 language plpgsql
 stable security definer
 set search_path to ''
as $function$
declare bnd jsonb; b public.business_plans; s public.subscriptions; v_name text; v_limit text; v_allow integer; v_langs text[];
begin
  bnd := public.zella_billing_period_bounds(p_business_id, now());
  b := case when bnd is not null then public.zella_billing_plan_at(p_business_id, (bnd ->> 'from')::timestamptz) else public.zella_billing_plan_current(p_business_id) end;
  if b.id is not null then
    v_allow := greatest(cardinality(b.languages), 1);
    return jsonb_build_object('source', 'business_plan', 'plan', initcap(b.tier) || ' v' || b.version, 'allowance', v_allow,
      'plan_languages', to_jsonb(b.languages), 'spanish_allowed', 'es' = any (b.languages), 'second_language_allowed', v_allow >= 2);
  end if;
  -- every other source names its languages too: English and Spanish only (owner decision E2), never any language;
  -- an unreadable count is English only (SEC-9) /* zella_plan_limits_closed */
  s := public.zella_current_subscription(p_business_id);
  if s.id is not null then
    select p.name, p.limits ->> 'languages' into v_name, v_limit from public.plans p where p.id = s.plan_id;
    v_allow := case when v_limit ~ '^[0-9]{1,2}$' then least(greatest(v_limit::integer, 1), 2) else 1 end;
    v_langs := case when v_allow >= 2 then array['en','es'] else array['en'] end;
    return jsonb_build_object('source', 'subscription_plan', 'plan', v_name, 'allowance', v_allow, 'plan_languages', to_jsonb(v_langs),
      'spanish_allowed', v_allow >= 2, 'second_language_allowed', v_allow >= 2);
  end if;
  return jsonb_build_object('source', 'none', 'plan', null, 'allowance', 2, 'plan_languages', to_jsonb(array['en','es']),
    'spanish_allowed', true, 'second_language_allowed', true);
end $function$;

create or replace function public.zella_language_allowance(p_business_id uuid)
 returns integer
 language plpgsql
 stable security definer
 set search_path to 'public'
as $function$
begin
  if not public.zella_has_role(p_business_id, array['owner','admin','manager','staff','viewer']) then raise exception 'NOT_ALLOWED'; end if;
  -- with or without a subscription, never null (null meant unlimited) /* zella_plan_limits_closed */
  return greatest(coalesce((public.zella_language_plan_info(p_business_id) ->> 'allowance')::integer, 1), 1);
end $function$;

-- zella_business_language_plan: only the plan's languages, then the count cap (exact text replacement of one block)
do $$
declare d text; v_old constant text := E'  if public.zella_language_allowance(p_business_id) is not null and jsonb_array_length(v_extra) > public.zella_language_allowance(p_business_id) - 1 then\n';
  v_new constant text := E'  -- only languages the plan includes (which, not only how many) /* zella_plan_limits_closed */\n'
    || E'  select coalesce(jsonb_agg(x order by i), ''[]''::jsonb) into v_extra from jsonb_array_elements(v_extra) with ordinality t(x, i)\n'
    || E'   where coalesce(public.zella_language_family(x ->> ''code''), '''') in (select jsonb_array_elements_text(public.zella_language_plan_info(p_business_id) -> ''plan_languages''));\n'
    || E'  if jsonb_array_length(v_extra) > public.zella_language_allowance(p_business_id) - 1 then\n';
begin
  d := pg_get_functiondef('public.zella_business_language_plan(uuid)'::regprocedure);
  if position(v_new in d) > 0 then return; end if;   -- already this file's version (the md5 was checked above)
  if (length(d) - length(replace(d, v_old, ''))) / length(v_old) <> 1 then raise exception 'VERSION_MISMATCH: zella_business_language_plan block not found once'; end if;
  execute replace(d, v_old, v_new);
end $$;

drop trigger if exists zella_phone_capacity_trg on public.business_phone_numbers;
create trigger zella_phone_capacity_trg before insert or update of status, business_id on public.business_phone_numbers
  for each row execute function public.zella_phone_capacity_trg();

do $$
declare s text; known constant jsonb := '{
    "public.zella_entitlement_allows(uuid,text,numeric)": "71a1b5e02bec12fd51cec23cc9dde8b6",
    "public.zella_team_capacity_trg()": "bb23e60619175afd02f825d045c7a8c0",
    "public.zella_phone_capacity_trg()": "9741183e12b470c6ea8a4b699b9c5d56",
    "public.zella_language_plan_info(uuid)": "7307826cf5a789171541815e319d73b8",
    "public.zella_language_allowance(uuid)": "6a61958954a932bd61eb0bc506a804bf",
    "public.zella_business_language_plan(uuid)": "4eb32357c9ce4356d05fb8b7174c8921"
  }';
begin
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) <> known ->> s then raise exception 'VERSION_MISMATCH: % after the change is not this file''s version', s; end if;
  end loop;
end $$;

commit;
