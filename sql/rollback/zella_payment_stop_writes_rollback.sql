-- Zella Voice: undo sql/zella_payment_stop_writes.sql exactly (#169 rebuild R12b): drops the trigger
-- zella_payment_stop_guard from every table that has it, the function zella_payment_stop_guard and the list
-- payment_stop_tables. No business row is changed; payment_stop_events (R12a) is kept. A function that isn't this
-- file's version stops it (ROLLBACK_DRIFT) and nothing changes. Safe to run twice. Read committed only, under the
-- zella_schema_change lock. Roll it back before sql/rollback/zella_payment_stop_rollback.sql (R12a), which refuses while
-- the guard still asks its check. Verify: tests/payment_stop_writes/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare r record;
begin
  if to_regprocedure('public.zella_payment_stop_guard()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_payment_stop_guard()'))) <> 'a0644a5ad98e4de7c0f2a9dc41c32aa1' then
    raise exception 'ROLLBACK_DRIFT: public.zella_payment_stop_guard() is not the version sql/zella_payment_stop_writes.sql installed';
  end if;
  -- every table that has the trigger, listed or not (never one left calling a dropped function)
  for r in select t.tgrelid::regclass as rel from pg_trigger t where t.tgname = 'zella_payment_stop_guard' and not t.tgisinternal loop
    execute format('drop trigger zella_payment_stop_guard on %s', r.rel);
  end loop;
end $$;
drop function if exists public.zella_payment_stop_guard();
drop table if exists public.payment_stop_tables;
commit;
