-- Zella Voice: a sensitive industry's business export leaves out every call summary (CodeRabbit security fix, PR #224).
-- WHY (PRV-2, PRV-3): sql/zella_business_export.sql promises that an export never contains "call transcripts and
-- summaries in industries whose calls carry health, legal, financial, insurance or children's information". It leaves
-- out calls.transcript and calls.summary, but zella_export_rows kept call_insights.summary and callbacks.summary, which
-- summarise the same calls.
-- WHAT CHANGES: one line added to zella_export_rows: in a sensitive industry (zella_sensitive_industry, the same rule as
-- before) the summary column of call_insights and callbacks is left out too. Every row is still exported; other
-- industries keep every summary. No table, grant or stored export changes.
-- DEPENDS ON: sql/zella_business_export.sql (applied). VERSION GUARD (DB-3): production's md5
-- 4adac74824a52691f0c50d87b4109dbb becomes 578292c0dbec2ae13022a3f15cbc452b (see VERIFY); anything else stops with
-- VERSION_MISMATCH. The old definition is archived in zella_function_archive.
-- EXPORTS IN PROGRESS: a running or resumable export of a sensitive business may already hold copies of these tables
-- taken by the old function, and a resumed run reuses them, so the file refuses (EXPORT_IN_PROGRESS) while one exists.
-- Export files already made are not changed: see docs/admin/DEPLOY_ORDER.md for the read only check before applying.
-- LOCK: read committed only (ISOLATION_REQUIRED), the schema change lock hashtextextended('zella_schema_change', 0),
-- then business_export_jobs in share row exclusive mode so no export starts or resumes during the check.
-- WHO CAN DO WHAT AFTER: unchanged; server only (the business-export worker).
-- VERIFY: select md5(pg_get_functiondef('public.zella_export_rows(uuid,uuid,text,text,integer)'::regprocedure));
-- TESTS: tests/export_summary_privacy/run.sh (isolated Postgres only).
-- ROLLBACK: sql/rollback/zella_export_summary_privacy_rollback.sql (exact; refuses drift).
-- Rules: PRV-2, PRV-3, DB-1 to DB-4, QA-3.
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
lock table public.business_export_jobs in share row exclusive mode;
do $patch$
declare
  sig constant text := 'public.zella_export_rows(uuid,uuid,text,text,integer)';
  prod_md5 constant text := '4adac74824a52691f0c50d87b4109dbb';
  new_md5 constant text := '578292c0dbec2ae13022a3f15cbc452b';
  anchor constant text := $old$      if public.zella_sensitive_industry(j.business_id) then v_drop := v_drop || array['transcript', 'summary']; end if;
    end if;
$old$;
  added constant text := $new$    -- call_insights and callbacks summarise the same calls (PR #224, PRV-3)
    if p_table in ('call_insights', 'callbacks') and public.zella_sensitive_industry(j.business_id) then v_drop := v_drop || array['summary']; end if;
$new$;
  cur_def text;
  cur_md5 text;
  archived_md5 text;
  new_def text;
begin
  if to_regprocedure(sig) is null or to_regprocedure('public.zella_sensitive_industry(uuid)') is null
     or to_regclass('public.zella_function_archive') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  cur_def := pg_get_functiondef(to_regprocedure(sig)); cur_md5 := md5(cur_def);
  select md5(definition) into archived_md5 from public.zella_function_archive
    where migration = 'zella_export_summary_privacy' and signature = sig;
  if archived_md5 = prod_md5 and cur_md5 = new_md5 then return; end if;   -- already applied
  if archived_md5 is not null then
    raise exception 'VERSION_MISMATCH: % was replaced after this file archived it (md5 %); ask the owner', sig, cur_md5;
  end if;
  if cur_md5 is distinct from prod_md5 then
    raise exception 'VERSION_MISMATCH: % is not the version this file was written for (md5 %)', sig, cur_md5;
  end if;
  if exists (select 1 from public.business_export_jobs j
              where public.zella_sensitive_industry(j.business_id)
                and (j.status = 'running' or (j.status = 'approved' and j.started_at is not null))) then
    raise exception 'EXPORT_IN_PROGRESS: a sensitive business''s export is running or will resume with copies the old version took; let it finish or fail, then apply';
  end if;
  new_def := replace(cur_def, anchor, anchor || added);
  if md5(new_def) is distinct from new_md5 then
    raise exception 'VERSION_MISMATCH: % did not produce the expected version (md5 %)', sig, md5(new_def);
  end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_export_summary_privacy', sig, cur_def, cur_md5);
  execute new_def;
end $patch$;
commit;
