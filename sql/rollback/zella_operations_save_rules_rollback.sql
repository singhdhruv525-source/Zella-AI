-- Undoes sql/zella_operations_save_rules.sql exactly: the Hours and services save comes back from zella_function_archive
-- (services, the description and booking are checked by the edge function only again), and the service rule function
-- is dropped. It refuses (ROLLBACK_DRIFT, nothing undone) when the save or the rule function is missing or changed after
-- that file, and (ROLLBACK_ARCHIVE_MISSING, ROLLBACK_ARCHIVE_CHANGED) when the archived save is gone or changed. No data
-- is touched (what was saved under the rule stays as it is). Safe to run twice.
begin;
set local client_min_messages = warning;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';
do $$
declare a record; v_now text; v_rule text;
begin
  v_now := md5(pg_get_functiondef(to_regprocedure('public.zella_setup_save_operations(uuid, uuid, jsonb, jsonb)')));
  v_rule := md5(pg_get_functiondef(to_regprocedure('public.zella_service_problem(jsonb)')));
  -- the rule function is exactly this file's, or absent only while the save is still the version before it
  if v_now is null or v_now not in ('e45c1bba3ccbbe1776b94e8d72c39a92', '8190a660a6b95b4ec9f16a13afd08384')
     or (v_now = '8190a660a6b95b4ec9f16a13afd08384' and v_rule is null)
     or coalesce(v_rule, '16d81728f51e71f70616b180fc72aee6') <> '16d81728f51e71f70616b180fc72aee6' then
    raise exception 'ROLLBACK_DRIFT: the hours and services save or its rule changed after zella_operations_save_rules; nothing was undone';
  end if;
  if v_now = '8190a660a6b95b4ec9f16a13afd08384' then
    select * into a from public.zella_function_archive where migration = 'zella_operations_save_rules' and signature = 'public.zella_setup_save_operations(uuid, uuid, jsonb, jsonb)';
    if not found then raise exception 'ROLLBACK_ARCHIVE_MISSING: the archived zella_setup_save_operations is gone; nothing was undone'; end if;
    if md5(a.definition) <> a.definition_md5 or a.definition_md5 <> 'e45c1bba3ccbbe1776b94e8d72c39a92' then
      raise exception 'ROLLBACK_ARCHIVE_CHANGED: the archived zella_setup_save_operations changed; nothing was undone';
    end if;
    execute a.definition;
  end if;
  drop function if exists public.zella_service_problem(jsonb);
  delete from public.zella_function_archive where migration = 'zella_operations_save_rules';
end $$;
commit;
