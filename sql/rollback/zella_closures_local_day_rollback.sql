-- Rollback of sql/zella_closures_local_day.sql: puts zella_brain_context back exactly as archived (production's
-- version) and removes zella_brain_closures. When the file found sql/zella_business_clock.sql's zella_brain_context
-- (bbbffb62) it kept it, so that one stays as it is and only the helper goes. Refuses (ROLLBACK_DRIFT) if
-- zella_brain_context is none of these. Deletes no customer data. Safe to run twice.
begin;
-- one schema change at a time: read committed, then the project's schema change lock, before the version check
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text; d text;
  known constant jsonb := '{
    "public.zella_brain_context(uuid)": ["7a874aecaf328a72caa59638cf13445a", "dc1b2a0247fd05cffd11698fccd9ea9b"]
  }';
  kept constant jsonb := '{"public.zella_brain_context(uuid)": "bbbffb620a5a6a4ea953412f290f267b"}';   -- business clock's
begin
  for s in select jsonb_object_keys(known) loop
    d := pg_get_functiondef(s::regprocedure);
    if md5(d) = known -> s ->> 0 then continue; end if;
    if md5(d) = kept ->> s then continue; end if;   -- the file kept business clock's version: nothing to put back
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
