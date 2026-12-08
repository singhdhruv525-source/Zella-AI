-- Rollback of sql/zella_plan_limits_closed.sql: drops zella_plan_limit_state and the two per-statement lock triggers
-- (zella_team_capacity_stmt_trg, zella_phone_capacity_stmt_trg) with their functions, puts the six functions back
-- exactly as archived and the phone trigger back to "insert or update of status". Refuses (ROLLBACK_DRIFT) if a function is neither that file's version nor the
-- original, and changes nothing then. No row is touched (DB-4). Safe to run twice. zella_entitlement_allows goes back
-- to sql/zella_usage_month.sql's version (07da4511...), which that file was applied on.
begin;
-- read committed only, then the schema change lock, before the version check (one schema change at a time; the release
-- rehearsal's lock check, backend review of #288)
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- business_phone_numbers is read on every inbound call (zella_business_for_number): every table lock below waits at
-- most 2 seconds, then the rollback fails and changes nothing (AI-12); the phone trigger is replaced in place
set local lock_timeout = '2s';

do $$
declare s text; d text;
  known constant jsonb := '{
    "public.zella_entitlement_allows(uuid,text,numeric)": ["07da4511fcc637e856e9ba3ac1835937", "a205b26bbf20bd19a315aa75773114dc"],
    "public.zella_phone_capacity_trg()": ["af9b2976f9d865cc43f84f71df349d81", "f68cdceb46e3e92ee5dbe2f63d95f133"],
    "public.zella_team_capacity_trg()": ["3cfa845dc9e75f1bc7ad6dd6b30dfe03", "1cbbd21fe24280aa25df38fabbe59f95"],
    "public.zella_language_plan_info(uuid)": ["c5efd6a0c146d9a95355cea3338ddd1e", "7307826cf5a789171541815e319d73b8"],
    "public.zella_language_allowance(uuid)": ["9af7cabc1b5d46c9bee041f89d718732", "6a61958954a932bd61eb0bc506a804bf"],
    "public.zella_business_language_plan(uuid)": ["199aa9a1b62fb2ef519e04e1b6547ac4", "4eb32357c9ce4356d05fb8b7174c8921"]
  }';
begin
  for s in select jsonb_object_keys(known) loop   -- check every function first, so a drift changes nothing
    d := pg_get_functiondef(s::regprocedure);
    if md5(d) not in (known -> s ->> 0, known -> s ->> 1) then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_plan_limits_closed.sql made', s;
    end if;
  end loop;
  if to_regprocedure('public.zella_plan_limit_state(uuid)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_plan_limit_state(uuid)'))) <> '64fb7533e21aed5965d5b2e4c369c8e8' then
    raise exception 'ROLLBACK_DRIFT: zella_plan_limit_state is not the version zella_plan_limits_closed.sql made';
  end if;
  if to_regprocedure('public.zella_plan_seats_stmt_trg()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_plan_seats_stmt_trg()'))) <> '630c06c381dd6d7174c1534037ee423e' then
    raise exception 'ROLLBACK_DRIFT: zella_plan_seats_stmt_trg is not the version zella_plan_limits_closed.sql made';
  end if;
  if to_regprocedure('public.zella_plan_numbers_stmt_trg()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_plan_numbers_stmt_trg()'))) <> '1bc9f9ee211b7ca751ce7c14391152e5' then
    raise exception 'ROLLBACK_DRIFT: zella_plan_numbers_stmt_trg is not the version zella_plan_limits_closed.sql made';
  end if;
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) = known -> s ->> 0 then continue; end if;
    select definition into d from public.zella_function_archive where migration = 'zella_plan_limits_closed' and signature = s and definition_md5 = known -> s ->> 0;
    if d is null then raise exception 'ROLLBACK_DRIFT: the archived % is missing', s; end if;
    execute d;
  end loop;
  drop function if exists public.zella_plan_limit_state(uuid);
  drop trigger if exists zella_team_capacity_stmt_trg on public.business_invitations;
  drop trigger if exists zella_phone_capacity_stmt_trg on public.business_phone_numbers;
  drop function if exists public.zella_plan_seats_stmt_trg();
  drop function if exists public.zella_plan_numbers_stmt_trg();
  create or replace trigger zella_phone_capacity_trg before insert or update of status on public.business_phone_numbers
    for each row execute function public.zella_phone_capacity_trg();
  delete from public.zella_function_archive where migration = 'zella_plan_limits_closed';
end $$;

commit;
