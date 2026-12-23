-- Rollback of sql/zella_plan_limits_closed.sql: drops zella_plan_limit_state, puts the five functions back exactly as archived and the phone trigger
-- back to "insert or update of status". Refuses (ROLLBACK_DRIFT) if a function is neither that file's version nor the
-- original, and changes nothing then. No row is touched (DB-4). Safe to run twice.
begin;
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
    "public.zella_phone_capacity_trg()": ["af9b2976f9d865cc43f84f71df349d81", "67edf31ddc3fba7f23bdd8e32aca42bd"],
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
     and md5(pg_get_functiondef(to_regprocedure('public.zella_plan_limit_state(uuid)'))) <> '96a7ed537625b29195dd74f209dba309' then
    raise exception 'ROLLBACK_DRIFT: zella_plan_limit_state is not the version zella_plan_limits_closed.sql made';
  end if;
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) = known -> s ->> 0 then continue; end if;
    select definition into d from public.zella_function_archive where migration = 'zella_plan_limits_closed' and signature = s and definition_md5 = known -> s ->> 0;
    if d is null then raise exception 'ROLLBACK_DRIFT: the archived % is missing', s; end if;
    execute d;
  end loop;
  drop function if exists public.zella_plan_limit_state(uuid);
  drop trigger if exists zella_phone_capacity_trg on public.business_phone_numbers;
  create trigger zella_phone_capacity_trg before insert or update of status on public.business_phone_numbers
    for each row execute function public.zella_phone_capacity_trg();
  delete from public.zella_function_archive where migration = 'zella_plan_limits_closed';
end $$;

commit;
