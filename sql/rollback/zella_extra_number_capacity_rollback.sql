-- Rollback of sql/zella_extra_number_capacity.sql: puts zella_entitlement_allows and zella_plan_limit_state back exactly
-- as archived (sql/zella_plan_limits_closed.sql's versions) and drops zella_extra_numbers_paid. No row is touched
-- (DB-4). Refuses (ROLLBACK_DRIFT) if a function is neither that file's version nor the one it replaced, and changes
-- nothing then. Safe to run twice.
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
  for s in select jsonb_object_keys(known) loop
    d := md5(pg_get_functiondef(s::regprocedure));
    if d <> known -> s ->> 0 and d <> known -> s ->> 1 then raise exception 'ROLLBACK_DRIFT: % is not a version zella_extra_number_capacity.sql knows', s; end if;
    if d = known -> s ->> 1 and not exists (select 1 from public.zella_function_archive where migration = 'zella_extra_number_capacity' and signature = s and definition_md5 = known -> s ->> 0) then
      raise exception 'ROLLBACK_DRIFT: the archived % is missing', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_extra_number_capacity.sql made', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) = known -> s ->> 0 then continue; end if;
    select definition into d from public.zella_function_archive where migration = 'zella_extra_number_capacity' and signature = s and definition_md5 = known -> s ->> 0;
    execute d;
  end loop;
  drop function if exists public.zella_extra_numbers_paid(uuid);
  delete from public.zella_function_archive where migration = 'zella_extra_number_capacity';
end $$;

commit;
