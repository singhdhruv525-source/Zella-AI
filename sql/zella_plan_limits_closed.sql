-- Zella Voice: plan limits come from each business's own saved plan, with or without a subscription, and never mean
-- "unlimited" (owner controls audit for Plans, 1 Dec 2026, item 2; SEC-9 fails closed, BIL-8, TEN-7).
-- Before: team seats and phone numbers were checked only while a subscription existed (zella_entitlement_allows
-- returned true without one, so before payments nothing was limited), a number moved to another business by changing
-- business_id skipped the check, and languages were counted (a two-language plan allowed Hindi) and unlimited without a
-- subscription.
-- After:
--   zella_entitlement_allows(business, key, add): a business with a saved plan of its own is limited by that plan (the
--     version in force, zella_plan_limits) whether or not a subscription exists; a missing or unreadable value there is
--     refused (SEC-9). A business with no saved plan keeps today's behavior: no plan-based limit (BIL-8: "until plans
--     exist, the documented defaults apply and no plan-based limit is enforced"), or its shared plan's through a
--     subscription. Usage is counted in the subscription's period, or without one the business's own calendar month
--     (zella_business_month, sql/zella_usage_month.sql, owner decision T5; that file's line is kept as it is).
--   zella_phone_capacity_trg: also runs when business_id changes (an active number moved to another business is counted
--     there). Refusal codes are unchanged (TEAM_LIMIT_REACHED, PHONE_NUMBER_LIMIT_REACHED).
--   zella_phone_capacity_trg and zella_team_capacity_trg (production's 3cfa845d, archived first) take a per-business
--     transaction advisory lock (zella_plan_numbers|<business>, zella_plan_seats|<business>) before they count, so two
--     adds at the same moment can't both take the last seat or number (CodeAnt on #288); the count runs after the lock,
--     in its own statement, so it sees an add that committed meanwhile (read committed, as every caller runs).
--   Lock waits (AI-12; the reviews of 10bdb5e5): business_phone_numbers is read on every inbound call
--     (zella_business_for_number), so its triggers are replaced in place (create or replace trigger: share row
--     exclusive, which a call's read never waits for), never dropped and made again (a drop takes access exclusive);
--     the invitation trigger the same way. Every table lock this file takes waits at most 2 seconds (lock_timeout): a
--     busy table fails the file and changes nothing, rather than queueing calls behind it. The rollback has the same
--     limit (its drop of the two statement triggers takes access exclusive for at most that long).
--   zella_plan_seats_stmt_trg and zella_plan_numbers_stmt_trg (new): one lock per statement, before any row's business
--     lock, and the same one for both tables (zella_plan_adds; on business_invitations before insert, on
--     business_phone_numbers before insert or update of status, business_id), held to the end of the transaction. A
--     statement that adds rows for several businesses takes their business locks in row order; without it, two such
--     statements with the rows in opposite orders could each hold one business and wait for the other, and PostgreSQL
--     aborts one with a deadlock (CodeAnt nitpick on #288). One lock for both tables, not one per table: a transaction
--     that invites a member and then adds a number, against one that adds a number and then invites, would otherwise
--     each hold one table's lock and wait for the other's, a deadlock too (CodeAnt on #288, 8 Dec 2026). Every business
--     lock of these two kinds is now taken under that one lock, so they are always taken one transaction at a time. The trade-off, accepted (8 Dec 2026): adds of seats or numbers
--     queue across all businesses for the length of an earlier such transaction. These are low-volume admin writes
--     (invitations, number activations and moves); a call only reads business_phone_numbers, and a read never waits for
--     these advisory locks, so the wait is short and rare. Nothing else
--     takes these locks.
--   zella_plan_limit_state(business) (new, read only; a member of that business or an admin with billing.view): what is
--     enforced, so screens never show a number that isn't: { status: plan | shared_plan | no_plan, plan_version,
--     team_seats: { limit, used }, phone_numbers: { limit, used }, languages: { limit, allowed } }. With no_plan, the
--     seat and number limits are null ("No plan saved, so no limit is enforced").
--   zella_language_plan_info: every source names its languages. Own plan: its languages (unchanged). Shared plan: English
--     and Spanish (E2) up to its count; an unreadable count is English only. No plan and no subscription: English and
--     Spanish, 2 (E2, the platform's own limit until plans add more). allowance is never null.
--   zella_language_allowance: the allowance above, with or without a subscription; never null (null meant unlimited).
--   zella_business_language_plan (exact text replacement): at call time, extra languages the plan doesn't include are
--     dropped before the count cap.
-- No limit value, price or ceiling is added or changed (BIZ-7): every number comes from the business's saved plan or an
-- existing shared plan. Each function must be production's version (md5 below, read from the isolated copy built by
-- tests/lib/build_live.sh) or exactly this file's, otherwise VERSION_MISMATCH and nothing changes; the originals are
-- archived in zella_function_archive. Safe to run twice. zella_entitlement_allows must be sql/zella_usage_month.sql's
-- version (07da4511..., before this file in docs/admin/deploy-order.txt; rebuilt on it on 5 Dec 2026), so that file is
-- applied first.
-- Who is affected: only a business with a saved plan and no subscription that is over its plan's seats or numbers (it
-- can't add more; nothing existing is removed or switched off). Businesses with no saved plan are not limited.
-- Needs the owner's approval before it is applied to production. Rollback: sql/rollback/zella_plan_limits_closed_rollback.sql.
-- Tests: tests/plan_limits_closed/run.sh.
begin;
-- read committed only, then the schema change lock, before the version check (one schema change at a time; the release
-- rehearsal's lock check, backend review of #288)
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text; d text;
  known constant jsonb := '{
    "public.zella_entitlement_allows(uuid,text,numeric)": ["07da4511fcc637e856e9ba3ac1835937", "a205b26bbf20bd19a315aa75773114dc"],
    "public.zella_phone_capacity_trg()": ["af9b2976f9d865cc43f84f71df349d81", "f68cdceb46e3e92ee5dbe2f63d95f133"],
    "public.zella_team_capacity_trg()": ["3cfa845dc9e75f1bc7ad6dd6b30dfe03", "e2aef1499424c6417161b00f8f020e68"],
    "public.zella_language_plan_info(uuid)": ["c5efd6a0c146d9a95355cea3338ddd1e", "7307826cf5a789171541815e319d73b8"],
    "public.zella_language_allowance(uuid)": ["9af7cabc1b5d46c9bee041f89d718732", "6a61958954a932bd61eb0bc506a804bf"],
    "public.zella_business_language_plan(uuid)": ["199aa9a1b62fb2ef519e04e1b6547ac4", "4eb32357c9ce4356d05fb8b7174c8921"]
  }';
begin
  if to_regclass('public.zella_function_archive') is null or to_regprocedure('public.zella_language_family(text)') is null
     or to_regprocedure('public.zella_plan_limits(uuid)') is null
     or to_regprocedure('public.zella_business_month(uuid,timestamp with time zone)') is null then
    raise exception 'VERSION_MISMATCH: zella_function_archive, zella_language_family, zella_plan_limits or zella_business_month (apply sql/zella_usage_month.sql first) is missing';
  end if;
  if to_regprocedure('public.zella_plan_limit_state(uuid)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_plan_limit_state(uuid)'))) <> '64fb7533e21aed5965d5b2e4c369c8e8' then
    raise exception 'VERSION_MISMATCH: a different zella_plan_limit_state already exists';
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
  m := public.zella_business_month(p_business_id, now());   /* zella_usage_month */
  v_used := coalesce((public.zella_usage_counts(p_business_id, coalesce(s.current_period_start, m.month_start),
                       coalesce(s.current_period_end, m.month_end)) ->> p_key)::numeric, 0);
  return v_used + coalesce(p_add, 0) <= v_limit;
end $function$;

create or replace function public.zella_phone_capacity_trg()
 returns trigger
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
begin
  -- also when an active number is moved to another business: it is counted there /* zella_plan_limits_closed */
  if new.status = 'active' and (tg_op = 'INSERT' or old.status is distinct from 'active' or old.business_id is distinct from new.business_id) then
    -- one add at a time per business (CodeAnt on #288): two adds at the same moment can't both see the last number free.
    -- The count below runs after this lock, in its own statement, so it sees an add that committed while this waited
    perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('zella_plan_numbers|' || new.business_id::text, 0));
    if not public.zella_entitlement_allows(new.business_id, 'phone_numbers', 1) then
      raise exception 'PHONE_NUMBER_LIMIT_REACHED';
    end if;
  end if;
  return new;
end $function$;

create or replace function public.zella_team_capacity_trg()
 returns trigger
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
begin
  if new.role <> 'owner' then
    -- the one lock for seat and number adds first (zella_plan_adds, as the statement triggers take it), so an invitation
    -- sent again (an update, which has no statement trigger) takes its business lock in the same order as an insert
    -- (the coordinator's ruling on #688's thread)
    perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('zella_plan_adds', 0));
    -- one invitation at a time per business (CodeAnt on #288) /* zella_plan_limits_closed */: two at the same moment
    -- can't both see the last seat free. The count below runs after this lock, so it sees one that committed meanwhile
    perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('zella_plan_seats|' || new.business_id::text, 0));
    if not public.zella_entitlement_allows(new.business_id, 'team_members', 1) then
      raise exception 'TEAM_LIMIT_REACHED';
    end if;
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
  if v_status <> 'no_plan' and l ->> 'phone_numbers' ~ '^\s*[0-9]{1,9}\s*$' then v_num := (l ->> 'phone_numbers')::numeric;
  elsif v_status = 'plan' then v_num := 0; end if;
  return jsonb_build_object('status', v_status, 'plan_version', b.version,
    'team_seats', jsonb_build_object('limit', v_seat, 'used', coalesce((u ->> 'team_members')::int, 0)),
    'phone_numbers', jsonb_build_object('limit', v_num, 'used', coalesce((u ->> 'phone_numbers')::int, 0)),
    'languages', jsonb_build_object('limit', (i ->> 'allowance')::int, 'allowed', i -> 'plan_languages'));
end $$;
revoke all on function public.zella_plan_limit_state(uuid) from public, anon;
grant execute on function public.zella_plan_limit_state(uuid) to authenticated, service_role;

-- business_phone_numbers is read on every inbound call: each table lock below waits at most 2 seconds, and the triggers
-- are replaced in place, never dropped (see the header; AI-12)
set local lock_timeout = '2s';
create or replace trigger zella_phone_capacity_trg before insert or update of status, business_id on public.business_phone_numbers
  for each row execute function public.zella_phone_capacity_trg();

-- one lock per statement before any row's business lock (CodeAnt nitpick on #288), the same one lock for seats and
-- numbers (CodeAnt on #288, the deadlock between an invitation and a number add): see the header
create or replace function public.zella_plan_seats_stmt_trg()
 returns trigger
 language plpgsql
 set search_path to ''
as $function$
begin
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('zella_plan_adds', 0));
  return null;
end $function$;
create or replace function public.zella_plan_numbers_stmt_trg()
 returns trigger
 language plpgsql
 set search_path to ''
as $function$
begin
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('zella_plan_adds', 0));
  return null;
end $function$;
revoke all on function public.zella_plan_seats_stmt_trg() from public, anon, authenticated;
revoke all on function public.zella_plan_numbers_stmt_trg() from public, anon, authenticated;
create or replace trigger zella_team_capacity_stmt_trg before insert on public.business_invitations
  for each statement execute function public.zella_plan_seats_stmt_trg();
create or replace trigger zella_phone_capacity_stmt_trg before insert or update of status, business_id on public.business_phone_numbers
  for each statement execute function public.zella_plan_numbers_stmt_trg();
-- an invitation sent again (failed or expired back to pending or sent) holds a seat again, so it takes the same seat check
-- as a new one (TEAM_LIMIT_REACHED; an owner invitation is never counted). Only those updates fire it (the coordinator's
-- ruling on #688's thread, CodeAnt on #688: Resend reopened an invitation past the plan's seats)
create or replace trigger zella_team_capacity_reopen_trg before update of status on public.business_invitations
  for each row when (old.status not in ('pending', 'sent') and new.status in ('pending', 'sent') and new.role <> 'owner')
  execute function public.zella_team_capacity_trg();

do $$
declare s text; known constant jsonb := '{
    "public.zella_entitlement_allows(uuid,text,numeric)": "a205b26bbf20bd19a315aa75773114dc",
    "public.zella_phone_capacity_trg()": "f68cdceb46e3e92ee5dbe2f63d95f133",
    "public.zella_team_capacity_trg()": "e2aef1499424c6417161b00f8f020e68",
    "public.zella_language_plan_info(uuid)": "7307826cf5a789171541815e319d73b8",
    "public.zella_language_allowance(uuid)": "6a61958954a932bd61eb0bc506a804bf",
    "public.zella_business_language_plan(uuid)": "4eb32357c9ce4356d05fb8b7174c8921",
    "public.zella_plan_limit_state(uuid)": "64fb7533e21aed5965d5b2e4c369c8e8",
    "public.zella_plan_seats_stmt_trg()": "630c06c381dd6d7174c1534037ee423e",
    "public.zella_plan_numbers_stmt_trg()": "1bc9f9ee211b7ca751ce7c14391152e5"
  }';
begin
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) <> known ->> s then raise exception 'VERSION_MISMATCH: % after the change is not this file''s version', s; end if;
  end loop;
end $$;

commit;
