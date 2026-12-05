-- Exact rollback of sql/zella_calls_at_same_time.sql (D-105): zella_assistant_for_call comes back from
-- zella_function_archive exactly as production had it (sql/zella_call_limits.sql's version), and
-- zella_concurrent_call_limit and zella_admin_set_concurrent_calls are dropped. Each must be exactly the migration's
-- version first, otherwise ROLLBACK_DRIFT and nothing changes. A Custom business's limit set by an owner stays in
-- businesses.voice_max_concurrent_calls, where the earlier rule reads it too (no value is lost, DB-4); the audit rows
-- stay. Safe to run twice. Run it with sql/rollback/run.sh.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare f record;
begin
  if to_regprocedure('public.zella_concurrent_call_limit(uuid)') is null and to_regprocedure('public.zella_admin_set_concurrent_calls(uuid,integer,text)') is null
     and not exists (select 1 from public.zella_function_archive where migration = 'zella_calls_at_same_time') then
    raise notice 'zella_calls_at_same_time: already rolled back, nothing to do';
    return;
  end if;
  if md5(pg_get_functiondef(to_regprocedure('public.zella_concurrent_call_limit(uuid)'))) is distinct from '51018a3fbfd66026dd8d16ba0bd304d0'
     or md5(pg_get_functiondef(to_regprocedure('public.zella_admin_set_concurrent_calls(uuid,integer,text)'))) is distinct from '0aaa2581ccc48bc74d7db8d97907a9bb' then
    raise exception 'ROLLBACK_DRIFT: zella_concurrent_call_limit or zella_admin_set_concurrent_calls has changed since zella_calls_at_same_time';
  end if;
  for f in select signature, definition from public.zella_function_archive where migration = 'zella_calls_at_same_time' loop
    if md5(pg_get_functiondef(f.signature::regprocedure)) <> 'c53f11fc73208b85bde7d9bc35ae0b87' then
      raise exception 'ROLLBACK_DRIFT: % has changed since zella_calls_at_same_time', f.signature;
    end if;
    execute f.definition;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_calls_at_same_time';
  drop function if exists public.zella_admin_set_concurrent_calls(uuid, integer, text);
  drop function if exists public.zella_concurrent_call_limit(uuid);
end $$;
commit;
