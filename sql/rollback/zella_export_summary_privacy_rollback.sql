-- Rollback of sql/zella_export_summary_privacy.sql: puts back production's zella_export_rows exactly (md5
-- 4adac74824a52691f0c50d87b4109dbb) from zella_function_archive. This brings back the gap: a sensitive industry's export
-- again includes call_insights.summary and callbacks.summary, so keep the business-export job off after a rollback.
-- Refuses while a sensitive business's export is running or resumable (EXPORT_IN_PROGRESS), so no export mixes the two
-- versions. Changes no export records or files. Safe to run twice. Refuses on drift (ROLLBACK_DRIFT).
-- Run with sql/rollback/run.sh.
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
lock table public.business_export_jobs in share row exclusive mode;
do $$
declare
  sig constant text := 'public.zella_export_rows(uuid,uuid,text,text,integer)';
  prod_md5 constant text := '4adac74824a52691f0c50d87b4109dbb';
  new_md5 constant text := '578292c0dbec2ae13022a3f15cbc452b';
  cur_md5 text := md5(pg_get_functiondef(to_regprocedure(sig)));
  prior_def text;
begin
  select definition into prior_def from public.zella_function_archive
    where migration = 'zella_export_summary_privacy' and signature = sig;
  if not found and cur_md5 = prod_md5 then return; end if;   -- never applied, or already rolled back
  if not found then
    raise exception 'ROLLBACK_DRIFT: % has no archived version from this migration (md5 %)', sig, cur_md5;
  end if;
  if md5(prior_def) is distinct from prod_md5 or cur_md5 is distinct from new_md5 then
    raise exception 'ROLLBACK_DRIFT: % is not the version this migration installed (md5 %)', sig, cur_md5;
  end if;
  if exists (select 1 from public.business_export_jobs j
              where public.zella_sensitive_industry(j.business_id)
                and (j.status = 'running' or (j.status = 'approved' and j.started_at is not null))) then
    raise exception 'EXPORT_IN_PROGRESS: a sensitive business''s export is running or will resume; let it finish or fail, then roll back';
  end if;
  execute prior_def;
  if md5(pg_get_functiondef(to_regprocedure(sig))) is distinct from prod_md5 then
    raise exception 'ROLLBACK_DRIFT: % did not return to production''s version', sig;
  end if;
  delete from public.zella_function_archive where migration = 'zella_export_summary_privacy' and signature = sig;
end $$;
commit;
