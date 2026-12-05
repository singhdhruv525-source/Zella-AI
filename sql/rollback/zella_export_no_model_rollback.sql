-- Undoes sql/zella_export_no_model.sql exactly: zella_export_rows comes back from zella_function_archive as production
-- had it (md5 4adac74824a52691f0c50d87b4109dbb, sql/zella_business_export.sql; CREATE OR REPLACE keeps its grants), then
-- zella_export_platform_only(text) is dropped and the archive row removed. Exports then carry the platform only columns
-- again (call_insights.model, assistant_deliveries.problems, agent_config_versions.sync_error), as before the file.
-- Every check runs before any change: zella_export_rows must be that file's version (c35c7bc3e6fccea14805b970a03dd3b1)
-- with its archived original, or already production's; zella_export_platform_only must be absent or that file's
-- version (8241a59a13e6dfb0879d46bf48d3f00c); a missing zella_export_rows refuses too (its archived original is kept).
-- Otherwise ROLLBACK_DRIFT and nothing changes. No table or row changes.
-- Read committed and the zella_schema_change lock first. Safe to run twice. Run with sql/rollback/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare
  v_rows regprocedure := to_regprocedure('public.zella_export_rows(uuid,uuid,text,text,integer)');
  v_only regprocedure := to_regprocedure('public.zella_export_platform_only(text)');
  v_orig text;
begin
  if v_only is not null and md5(pg_get_functiondef(v_only)) <> '8241a59a13e6dfb0879d46bf48d3f00c' then
    raise exception 'ROLLBACK_DRIFT: zella_export_platform_only(text) has changed since sql/zella_export_no_model.sql';
  end if;
  if v_rows is null then   -- never drop the new function or the archived original without an exporter to restore
    raise exception 'ROLLBACK_DRIFT: zella_export_rows is missing; nothing changed (the archived original is kept)';
  end if;
  if v_rows is not null and md5(pg_get_functiondef(v_rows)) = 'c35c7bc3e6fccea14805b970a03dd3b1' then
    if to_regclass('public.zella_function_archive') is not null then
      select definition into v_orig from public.zella_function_archive
       where migration = 'zella_export_no_model' and signature = 'public.zella_export_rows(uuid,uuid,text,text,integer)'
         and definition_md5 = '4adac74824a52691f0c50d87b4109dbb' and md5(definition) = definition_md5;
    end if;
    if v_orig is null then
      raise exception 'ROLLBACK_DRIFT: the archived zella_export_rows is missing; nothing changed';
    end if;
    execute v_orig;
    if md5(pg_get_functiondef(v_rows)) <> '4adac74824a52691f0c50d87b4109dbb' then
      raise exception 'ROLLBACK_DRIFT: zella_export_rows did not come back exactly; nothing changed';
    end if;
  elsif v_rows is not null and md5(pg_get_functiondef(v_rows)) <> '4adac74824a52691f0c50d87b4109dbb' then
    raise exception 'ROLLBACK_DRIFT: zella_export_rows has changed since sql/zella_export_no_model.sql';
  end if;
  drop function if exists public.zella_export_platform_only(text);
  if to_regclass('public.zella_function_archive') is not null then
    delete from public.zella_function_archive where migration = 'zella_export_no_model';
  end if;
end $$;
commit;
