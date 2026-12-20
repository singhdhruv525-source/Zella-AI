-- Rollback of sql/zella_plan_limits_upgrade_now.sql (DB-4, NN-10): restores production's zella_plan_limits exactly and
-- drops the index the file added. Holds no data of its own, so nothing is refused for data. Exact: refuses
-- (ROLLBACK_DRIFT) if zella_plan_limits is not the version the file made, and (ROLLBACK_ARCHIVE_MISMATCH) unless the
-- archived text hashes to its own md5 and is production's version. Safe to run twice. Roll it back before
-- sql/zella_plan_change_on_effect.sql's rollback (it reads that file's table).
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare a public.zella_function_archive; d text := pg_get_functiondef('public.zella_plan_limits(uuid)'::regprocedure);
begin
  if md5(d) = 'e4eeff5513172db1ace23dfec64ecfc8' then return; end if;   -- already production's: nothing to do
  if md5(d) <> '3949098db2b0d6d130baa1e554685d39' then raise exception 'ROLLBACK_DRIFT: zella_plan_limits is not the version zella_plan_limits_upgrade_now.sql made'; end if;
  select * into a from public.zella_function_archive where migration = 'zella_plan_limits_upgrade_now' and signature = 'public.zella_plan_limits(uuid)';
  if a.signature is null or md5(a.definition) <> a.definition_md5 or a.definition_md5 <> 'e4eeff5513172db1ace23dfec64ecfc8' then
    raise exception 'ROLLBACK_ARCHIVE_MISMATCH: the archived zella_plan_limits is not production''s version';
  end if;
  execute a.definition;
  delete from public.zella_function_archive where migration = 'zella_plan_limits_upgrade_now';
end $$;
drop index if exists public.billing_plan_changes_to_plan_idx;
commit;
