-- Zella Voice: a business export never carries the AI model name (owner decision D-96, 5 Dec 2026: the AI model name
-- is shown only to Zella Voice platform admins; it never reaches the business CRM, the business app, callers,
-- customers or exports. Rules AI-19, PRV-1, TEN-8, ARC-7). This file closes the export path only. The business app's
-- path (agent_config_versions.sync_error, and zella_assistant_delivery_status for members) is closed separately by
-- sql/zella_receptionist_problem_privacy.sql (D-107, pull request #291); until that is applied, members can still read it.
-- WHY: zella_export_rows (sql/zella_business_export.sql, applied) copies whole rows of every table with business_id,
-- less secret-looking columns and some call content. Three exported columns carry the model value from platform
-- settings:
--   * call_insights.model: the call summary model (call_intel_model), written on every claim;
--   * assistant_deliveries.problems and agent_config_versions.sync_error: platform diagnostics zella_assistant_for_call
--     writes when the receptionist can't be served; they quote the voice_llm_provider, voice_llm_model and
--     voice_stt_model values ("voice_llm_model <value> is not in ..."). They are platform settings the Zella Voice team
--     fixes; the business is told separately in plain words (staff notification assistant_not_ready).
-- WHAT: one new function, zella_export_platform_only(table), is the one place (ARC-7) that names the columns an export
-- withholds because they are platform only: the three above by name, and, for any table added later, every column
-- with model (or models) as a whole snake_case word anywhere in its name, fail closed (CodeAnt Major on #283: a later
-- call_intel_model would have slipped through a list of exact names), ai_provider and *_ai_provider, and any name with
-- llm as a word (llm, llm_*, *_llm, *_llm_*). That includes a business's own column such as car_model (a car's model
-- belongs in a record field, crm_records.data, which is exported); no exported table has one today (BACKEND_SCHEMA). zella_export_rows adds that list to the columns it already drops, in one line.
-- The stored rows don't change; only the export leaves these columns out. Every other table, column and row of an
-- export is exactly as before. Provider names and provider IDs a business needs (billing, calendar, reviews, numbers,
-- payments, the receptionist voice it picked) are kept.
-- WHO CAN DO WHAT AFTER: unchanged. Only the server runs an export; the new function is callable by no API role
-- (revoked from public, anon, authenticated); zella_export_rows calls it as its owner.
-- VERSION GUARD (DB-3): md5(pg_get_functiondef) of zella_export_rows must be production's
-- (4adac74824a52691f0c50d87b4109dbb, sql/zella_business_export.sql) or this file's (c35c7bc3e6fccea14805b970a03dd3b1);
-- zella_export_platform_only must be absent or this file's (ceb37621a9d32f499a42650c77d5183b). Anything else:
-- VERSION_MISMATCH and nothing changes. Production's zella_export_rows is archived in zella_function_archive first.
-- Read committed and the zella_schema_change lock before the check (docs/admin/DEPLOY_ORDER.md). While an export is running
-- or is paused with copies it refuses (EXPORT_RUNNING: that export copied some tables under the old rule); a claim waits
-- for it. While a ready export made by the old exporter can still be downloaded it refuses (EXPORT_READY). A re-run
-- checks that the archive holds production's exporter, whole. Safe to run twice.
-- No table, row or grant of an existing object changes.
-- VERIFY: tests/export_no_model/run.sh; select md5(pg_get_functiondef('public.zella_export_rows(uuid,uuid,text,text,integer)'::regprocedure));
-- ROLLBACK: sql/rollback/zella_export_no_model_rollback.sql (restores the archived exporter exactly, drops the new
-- function). Roll this file back before sql/rollback/zella_business_export_rollback.sql, which refuses a changed
-- exporter (ROLLBACK_DRIFT). Needs the owner's approval before it is applied to production (NN-4).
begin;
-- one schema change at a time: read committed, then the project's schema change lock, before the version check, so the
-- check reads what any earlier change committed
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
  d text;
begin
  if v_rows is null or to_regclass('public.zella_function_archive') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_business_export.sql first (zella_export_rows or zella_function_archive is missing)';
  end if;
  if v_only is not null and md5(pg_get_functiondef(v_only)) <> 'ceb37621a9d32f499a42650c77d5183b' then
    raise exception 'VERSION_MISMATCH: zella_export_platform_only(text) is not a version this file was written for';
  end if;
  d := pg_get_functiondef(v_rows);
  if md5(d) not in ('4adac74824a52691f0c50d87b4109dbb', 'c35c7bc3e6fccea14805b970a03dd3b1') then
    raise exception 'VERSION_MISMATCH: zella_export_rows is not a version this file was written for (md5 %)', md5(d);
  end if;
  if md5(d) = '4adac74824a52691f0c50d87b4109dbb' then
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_export_no_model', 'public.zella_export_rows(uuid,uuid,text,text,integer)', d, md5(d))
    on conflict (migration, signature) do nothing;
  end if;
  -- the archive must hold the paired original, whole (its stored md5 and the md5 of its text both production's
  -- 4adac748), whether this run wrote it or a run before did (a re-run): otherwise the rollback could not put it back
  if not exists (select 1 from public.zella_function_archive
                  where migration = 'zella_export_no_model' and signature = 'public.zella_export_rows(uuid,uuid,text,text,integer)'
                    and definition_md5 = '4adac74824a52691f0c50d87b4109dbb' and md5(definition) = '4adac74824a52691f0c50d87b4109dbb') then
    raise exception 'VERSION_MISMATCH: the archived zella_export_rows is missing or is not production''s version; nothing changed';
  end if;
end $$;

-- an export already running, or paused (out of time: back to approved with its progress), keeps the tables it copied
-- under the old rule, and its next claim reads those copies, so none may hold copies while the rule changes: the table
-- lock makes a claim wait for this file, and such an export stops it (EXPORT_RUNNING; DEPLOY_ORDER step 1). An
-- approved export that copied nothing yet doesn't (CodeAnt, PR #283). A ready export made by the old exporter can still
-- be downloaded until its 7 days end (export_download checks only ready and expires_at), so while the exporter is still
-- production's, a ready export not yet expired stops it too (EXPORT_READY): the file is applied once every such export
-- has expired, and nothing made under the old rule can be downloaded after it (CodeAnt, PR #283). The links a download
-- signs last as long as its export had left when the download read it, so one signed in the last moments can outlast
-- the export by as long as that call took: the file waits 10 minutes past the last expiry (CodeAnt on #283). Once this file's exporter is in place, a ready export was made under the new
-- rule, so a re-run doesn't wait for it.
lock table public.business_export_jobs in share row exclusive mode;
do $$ begin
  if exists (select 1 from public.business_export_jobs j where j.status = 'running'
               or (j.status = 'approved' and (j.progress <> '{}'::jsonb
                   or exists (select 1 from public.business_export_tables t where t.job_id = j.id)))) then
    raise exception 'EXPORT_RUNNING: an export is running or paused with copies taken under the old rule; apply this file once it has ended (nothing changed)';
  end if;
  if md5(pg_get_functiondef('public.zella_export_rows(uuid,uuid,text,text,integer)'::regprocedure)) = '4adac74824a52691f0c50d87b4109dbb'
     -- the clock now, after the locks above: now() is the time the transaction began, and an export that expired while
     -- this file waited for the schema change or jobs lock can no longer be downloaded (CodeAnt nitpick on #283)
     -- and 10 minutes past it: a download reads expires_at, then signs its links for the time left then, so a link can
     -- outlast expires_at by as long as that call took (an edge function call runs at most 400 seconds; CodeAnt on #283)
     and exists (select 1 from public.business_export_jobs j where j.status = 'ready' and j.expires_at > clock_timestamp() - interval '10 minutes') then
    raise exception 'EXPORT_READY: an export made under the old rule can still be downloaded; apply this file 10 minutes after it has expired (nothing changed)';
  end if;
end $$;

-- The columns of one table that an export never carries because they are platform only (D-96). The one place for them.
CREATE OR REPLACE FUNCTION public.zella_export_platform_only(p_table text)
 RETURNS text[]
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
  select coalesce(array_agg(c.column_name::text order by c.column_name), '{}')
    from information_schema.columns c
   where c.table_schema = 'public' and c.table_name = p_table
     and ((c.table_name, c.column_name) in (('call_insights', 'model'), ('assistant_deliveries', 'problems'), ('agent_config_versions', 'sync_error'))
          -- fail closed (CodeAnt Major on #283): model as a whole snake_case word, in any column of any exported table
          or c.column_name ~* '(^|_)models?(_|$)'
          or c.column_name ~* '^(ai_provider|.+_ai_provider)$'
          or c.column_name ~* '(^|_)llm(_|$)')
$function$;
revoke all on function public.zella_export_platform_only(text) from public, anon, authenticated;

do $$
declare
  v_rows constant regprocedure := 'public.zella_export_rows(uuid,uuid,text,text,integer)'::regprocedure;
  v_from constant text := E'       and column_name ~* ''(token|secret|password|api_?key|credential|key_hash)'';\n';
  v_to constant text := E'       and column_name ~* ''(token|secret|password|api_?key|credential|key_hash)'';\n'
                     || E'    v_drop := v_drop || public.zella_export_platform_only(p_table);   -- zella_export_no_model: platform only columns (D-96)\n';
  d text := pg_get_functiondef(v_rows);
begin
  if md5(pg_get_functiondef('public.zella_export_platform_only(text)'::regprocedure)) <> 'ceb37621a9d32f499a42650c77d5183b' then
    raise exception 'VERSION_MISMATCH: zella_export_platform_only(text) in place is not this file''s version';
  end if;
  if md5(d) = 'c35c7bc3e6fccea14805b970a03dd3b1' then return; end if;   -- already applied
  if (length(d) - length(replace(d, v_from, ''))) / length(v_from) <> 1
     or md5(replace(d, v_from, v_to)) <> 'c35c7bc3e6fccea14805b970a03dd3b1' then
    raise exception 'VERSION_MISMATCH: the change point in zella_export_rows is not exactly once, or the result is not the tested one';
  end if;
  execute replace(d, v_from, v_to);
  if md5(pg_get_functiondef(v_rows)) <> 'c35c7bc3e6fccea14805b970a03dd3b1' then
    raise exception 'VERSION_MISMATCH: zella_export_rows in place is not the expected one after the change';
  end if;
end $$;

commit;
