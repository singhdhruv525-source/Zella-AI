-- Rollback of sql/zella_closures_local_day.sql: puts zella_brain_context back exactly as archived (production's
-- version) and removes zella_brain_closures. Refuses (ROLLBACK_DRIFT) if zella_brain_context is neither that file's
-- version nor production's. Deletes no customer data. Safe to run twice.
begin;

do $$
declare s text; d text;
  known constant jsonb := '{
    "public.zella_brain_context(uuid)": ["7a874aecaf328a72caa59638cf13445a", "dc1b2a0247fd05cffd11698fccd9ea9b"]
  }';
begin
  for s in select jsonb_object_keys(known) loop
    d := pg_get_functiondef(s::regprocedure);
    if md5(d) = known -> s ->> 0 then continue; end if;
    if md5(d) <> known -> s ->> 1 then raise exception 'ROLLBACK_DRIFT: % is not the version zella_closures_local_day.sql made', s; end if;
    select definition into d from public.zella_function_archive
     where migration = 'zella_closures_local_day' and signature = s and definition_md5 = known -> s ->> 0;
    if d is null then raise exception 'ROLLBACK_DRIFT: the archived % is missing', s; end if;
    execute d;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_closures_local_day';
end $$;

drop function if exists public.zella_brain_closures(uuid, timestamptz);

commit;
