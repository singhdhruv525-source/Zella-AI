-- Rollback of sql/zella_plan_limits_closed.sql: puts the six functions back exactly as archived and the phone trigger
-- back to "insert or update of status". Refuses (ROLLBACK_DRIFT) if a function is neither that file's version nor the
-- original, and changes nothing then. No row is touched (DB-4). Safe to run twice.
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
  for s in select jsonb_object_keys(known) loop   -- check every function first, so a drift changes nothing
    d := pg_get_functiondef(s::regprocedure);
    if md5(d) not in (known -> s ->> 0, known -> s ->> 1) then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_plan_limits_closed.sql made', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) = known -> s ->> 0 then continue; end if;
    select definition into d from public.zella_function_archive where migration = 'zella_plan_limits_closed' and signature = s and definition_md5 = known -> s ->> 0;
    if d is null then raise exception 'ROLLBACK_DRIFT: the archived % is missing', s; end if;
    execute d;
  end loop;
  drop trigger if exists zella_phone_capacity_trg on public.business_phone_numbers;
  create trigger zella_phone_capacity_trg before insert or update of status on public.business_phone_numbers
    for each row execute function public.zella_phone_capacity_trg();
  delete from public.zella_function_archive where migration = 'zella_plan_limits_closed';
end $$;

commit;
