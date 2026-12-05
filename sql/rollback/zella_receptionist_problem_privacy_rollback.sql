-- Undo sql/zella_receptionist_problem_privacy.sql exactly: put back zella_assistant_delivery_status as archived (md5
-- ce9f2dd63654effb69ef7eb8f1a31621) and the table wide SELECT on agent_config_versions for authenticated. Changes no rows.
-- This gives members the technical reason again (D-107 undone). Safe to run twice: with nothing archived and the old
-- state in place it does nothing. Refuses (ROLLBACK_DRIFT) when the function is no longer this file's version.
-- Run through sql/rollback/run.sh, at read committed.
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare
  sig constant text := 'public.zella_assistant_delivery_status(uuid)';
  old_md5 constant text := 'ce9f2dd63654effb69ef7eb8f1a31621';
  new_md5 constant text := '2964a23d5e746469b376dcd29cf3f73f';
  readable constant text := 'id, business_id, agent_id, version, config, status, validation_errors, sync_status, created_by, published_by, published_at, created_at';
  current_md5 text := md5(pg_get_functiondef(to_regprocedure(sig)));
  prior_def text;
begin
  select definition into prior_def from public.zella_function_archive
   where migration = 'zella_receptionist_problem_privacy' and signature = sig;
  if not found then
    if current_md5 = old_md5 and has_column_privilege('authenticated', 'public.agent_config_versions', 'sync_error', 'select') then
      return;   -- not applied, or already rolled back
    end if;
    raise exception 'ROLLBACK_DRIFT: nothing archived by zella_receptionist_problem_privacy, but % (md5 %) or the table grants are not the earlier version', sig, current_md5;
  end if;
  if md5(prior_def) <> old_md5 or current_md5 <> new_md5 then
    raise exception 'ROLLBACK_DRIFT: % is not the version installed by zella_receptionist_problem_privacy (md5 %)', sig, current_md5;
  end if;

  execute prior_def;
  revoke select on public.agent_config_versions from authenticated;   -- clears this file's column grants too
  grant select on public.agent_config_versions to authenticated;
  delete from public.zella_function_archive where migration = 'zella_receptionist_problem_privacy' and signature = sig;
end $$;
commit;
