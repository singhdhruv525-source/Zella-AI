-- Zella Voice: undo sql/zella_custom_no_minimum.sql exactly: zella_plan_evaluate_internal(jsonb) and
-- zella_plan_catalog_differences(business_plans) come back from zella_function_archive (the versions the file was
-- applied over). Each must be this file's result (or already the original), otherwise ROLLBACK_DRIFT and nothing
-- changes; this file's result with its archived original gone or changed is ROLLBACK_ARCHIVE_MISSING. Every check runs
-- before anything is restored. Read committed only, under the zella_schema_change lock. Safe to run twice. Note: a
-- Custom plan saved below the old floor while the file was applied stays saved (DB-5); the restored rule only flags it.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
do $$
declare s text; v text; a record;
  made constant jsonb := '{
    "public.zella_plan_evaluate_internal(jsonb)": ["1229601b108cc3cbae68fa522407e6ad", "8374ce32766ae16d1f6f23f7edf5b098"],
    "public.zella_plan_catalog_differences(business_plans)": ["088d1e84cd1b24d3a4c129be295214ba", "4f25b6c88681b37238fbc97c7e854449"]
  }';
begin
  for s in select jsonb_object_keys(made) loop
    if to_regprocedure(s) is null then raise exception 'ROLLBACK_DRIFT: % is missing', s; end if;
    v := md5(pg_get_functiondef(s::regprocedure));
    if v = made -> s ->> 0 then
      if to_regclass('public.zella_function_archive') is null then raise exception 'ROLLBACK_ARCHIVE_MISSING: the archive table is missing'; end if;
      select definition, definition_md5 into a from public.zella_function_archive where migration = 'zella_custom_no_minimum' and signature = s;
      if not found or a.definition_md5 is distinct from made -> s ->> 1 or md5(a.definition) is distinct from made -> s ->> 1 then
        raise exception 'ROLLBACK_ARCHIVE_MISSING: the archived original of % is missing or changed', s;
      end if;
    elsif v <> made -> s ->> 1 then
      raise exception 'ROLLBACK_DRIFT: % changed since (md5 %)', s, v;
    end if;
  end loop;
  for s in select jsonb_object_keys(made) loop
    if md5(pg_get_functiondef(s::regprocedure)) = made -> s ->> 0 then
      execute (select definition from public.zella_function_archive where migration = 'zella_custom_no_minimum' and signature = s);
      if md5(pg_get_functiondef(s::regprocedure)) <> made -> s ->> 1 then raise exception 'ROLLBACK_DRIFT: % did not go back exactly', s; end if;
    end if;
  end loop;
  if to_regclass('public.zella_function_archive') is not null then
    delete from public.zella_function_archive where migration = 'zella_custom_no_minimum';
  end if;
end $$;
commit;
