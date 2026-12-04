-- Follow-up to the applied zella_business_export.sql. Filter the dedicated call summary fields before snapshotting.
-- Before applying: pause the export worker and let invocations stop. Review pre-fix export jobs and stored parts,
-- including jobs whose business was deleted or reclassified. Retire affected unfinished jobs and clear their
-- snapshots; expire affected ready jobs and remove affected objects through Storage to cut off issued links.
-- Request fresh jobs after applying. This migration does not change export records or stored objects.
-- Rollback: sql/rollback/zella_business_export_summary_privacy_rollback.sql.
-- WHY (CodeRabbit security fix, PR #224; PRV-2, PRV-3, COM-5): in a sensitive industry the export already leaves out
-- calls.transcript and calls.summary, but zella_export_rows kept call_insights.summary and callbacks.summary, which
-- describe the same calls.
-- WHAT: in a sensitive industry the summary column of call_insights and callbacks is left out too; rows stay, other
-- industries keep every summary. VERSION GUARD (DB-3): production's md5 4adac74824a52691f0c50d87b4109dbb or this
-- file's 2f538869e762700c1551b244852e0f43; it also refuses while an affected export could still resume or be
-- downloaded (EXPORT_REMEDIATION_REQUIRED). The steps above touch production and need the owner's approval (NN-4).
-- VERIFY: select md5(pg_get_functiondef('public.zella_export_rows(uuid,uuid,text,text,integer)'::regprocedure));
-- TESTS: tests/business_export/run.sh. Rules: PRV-2, PRV-3, DB-1 to DB-4, QA-3.
begin;

lock table public.business_export_jobs in share row exclusive mode;

do $$
declare
  f regprocedure := to_regprocedure('public.zella_export_rows(uuid,uuid,text,text,integer)');
  old_fragment text := $old$      if public.zella_sensitive_industry(j.business_id) then v_drop := v_drop || array['transcript', 'summary']; end if;$old$;
  new_fragment text := $new$    end if;
    if p_table in ('calls', 'call_insights', 'callbacks') and public.zella_sensitive_industry(j.business_id) then
      v_drop := v_drop || case when p_table = 'calls' then array['transcript', 'summary'] else array['summary'] end;$new$;
begin
  if f is null or to_regprocedure('public.zella_sensitive_industry(uuid)') is null then
    raise exception 'VERSION_MISMATCH: needs zella_business_export.sql and the sensitive industry function';
  end if;
  if md5(pg_get_functiondef(f)) = '2f538869e762700c1551b244852e0f43' then return; end if;
  if md5(pg_get_functiondef(f)) <> '4adac74824a52691f0c50d87b4109dbb' then
    raise exception 'VERSION_MISMATCH: unexpected zella_export_rows definition';
  end if;
  -- Resumed jobs can reuse snapshots or parts saved by the old function. Ready jobs can still sign links.
  if exists (
    select 1 from public.business_export_jobs j
    where (j.business_id is null or public.zella_sensitive_industry(j.business_id))
      and (j.status = 'running' or (j.status = 'approved' and j.started_at is not null)
           or (j.status = 'ready' and j.expires_at > now()))
  ) then
    raise exception 'EXPORT_REMEDIATION_REQUIRED: retire affected unfinished and downloadable exports before applying';
  end if;
  execute replace(pg_get_functiondef(f), old_fragment, new_fragment);
  if md5(pg_get_functiondef(f)) <> '2f538869e762700c1551b244852e0f43' then
    raise exception 'PATCH_FAILED: unexpected zella_export_rows definition after summary exclusion';
  end if;
end $$;

commit;
