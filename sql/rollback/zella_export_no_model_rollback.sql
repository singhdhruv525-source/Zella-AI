-- Undoes sql/zella_export_no_model.sql exactly: zella_export_rows comes back from zella_function_archive as production
-- had it (md5 4adac74824a52691f0c50d87b4109dbb, sql/zella_business_export.sql; CREATE OR REPLACE keeps its grants), then
-- zella_export_platform_only(text) is dropped and the archive row removed. Exports then carry the platform only columns
-- again (call_insights.model, assistant_deliveries.problems, agent_config_versions.sync_error), as before the file.
-- Every check runs before any change: zella_export_rows must be that file's version (c35c7bc3e6fccea14805b970a03dd3b1)
-- with its archived original, or already production's; zella_export_platform_only must be absent or that file's
-- version (ceb37621a9d32f499a42650c77d5183b); a missing zella_export_rows refuses too (its archived original is kept;
-- a dropped function is never made again). Otherwise ROLLBACK_DRIFT and nothing changes. The archived original is run
-- only when its stored md5 and the md5 of its text are both production's (ROLLBACK_DRIFT otherwise;
-- ROLLBACK_ARCHIVE_MISSING when the exporter is this file's and the row is gone). As the file does, it takes the same
-- lock on the export jobs and refuses while an export is running or paused with copies (EXPORT_RUNNING): exports read
-- tables one at a time, so changing the exporter mid-export would mix the two rules in one export (CodeAnt, PR #283).
-- No table or row changes. Read committed and the zella_schema_change lock first. Safe to run twice. Run with
-- sql/rollback/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
lock table public.business_export_jobs in share row exclusive mode;
do $$ begin
  if exists (select 1 from public.business_export_jobs j where j.status = 'running'
               or (j.status = 'approved' and (j.progress <> '{}'::jsonb
                   or exists (select 1 from public.business_export_tables t where t.job_id = j.id)))) then
    raise exception 'EXPORT_RUNNING: an export is running or paused with copies; roll back once it has ended (nothing changed)';
  end if;
end $$;
do $$
declare
  v_rows regprocedure := to_regprocedure('public.zella_export_rows(uuid,uuid,text,text,integer)');
  v_only regprocedure := to_regprocedure('public.zella_export_platform_only(text)');
  v_orig text;
  v_orig_md5 text;
begin
  if v_only is not null and md5(pg_get_functiondef(v_only)) <> 'ceb37621a9d32f499a42650c77d5183b' then
    raise exception 'ROLLBACK_DRIFT: zella_export_platform_only(text) has changed since sql/zella_export_no_model.sql';
  end if;
  if v_rows is null then   -- never drop the new function or the archived original without an exporter to restore
    raise exception 'ROLLBACK_DRIFT: zella_export_rows is missing; nothing changed (the archived original is kept)';
  end if;
  if v_rows is not null and md5(pg_get_functiondef(v_rows)) = 'c35c7bc3e6fccea14805b970a03dd3b1' then
    if to_regclass('public.zella_function_archive') is not null then
      select definition, definition_md5 into v_orig, v_orig_md5 from public.zella_function_archive
       where migration = 'zella_export_no_model' and signature = 'public.zella_export_rows(uuid,uuid,text,text,integer)';
    end if;
    if v_orig is null then
      raise exception 'ROLLBACK_ARCHIVE_MISSING: the archived zella_export_rows is missing; nothing changed';
    end if;
    if v_orig_md5 is distinct from '4adac74824a52691f0c50d87b4109dbb' or md5(v_orig) <> '4adac74824a52691f0c50d87b4109dbb' then
      raise exception 'ROLLBACK_DRIFT: the archived zella_export_rows is not production''s version (stored md5 %, text md5 %); nothing changed', v_orig_md5, md5(v_orig);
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
