-- Zella Voice: undo sql/zella_payment_stop_writes.sql exactly (#169 rebuild R12b): drops the trigger
-- zella_payment_stop_guard from every table that has it, the function zella_payment_stop_guard and the list
-- payment_stop_tables. No business row is changed; payment_stop_events (R12a) is kept. A function that isn't this
-- file's version stops it (ROLLBACK_DRIFT) and nothing changes. Refuses while payment_stop_live is on
-- (ROLLBACK_SWITCH_ON) or a request to turn it on waits (ROLLBACK_REQUEST_WAITING): an owner turns it off first. Safe to
-- run twice. Read committed only, under the zella_schema_change lock and then the switch's own lock. Roll it back before sql/rollback/zella_payment_stop_rollback.sql (R12a), which refuses while
-- the guard still asks its check. Verify: tests/payment_stop_writes/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- the payment stop switch's own lock, as zella_live_switch_lock('payment_stop_live', null) takes it, held to the commit:
-- a part of the stop is never rolled back while the stop is switched on, or while a request to turn it on waits, so the
-- switch can't report enforcement this part no longer gives (CodeAnt on #676)
select pg_advisory_xact_lock(hashtextextended('zella_live_switch:payment_stop_live:', 0));
do $$ begin
  if to_regclass('public.platform_settings') is not null
     and exists (select 1 from public.platform_settings where key = 'payment_stop_live' and value = 'true'::jsonb) then
    raise exception 'ROLLBACK_SWITCH_ON: payment_stop_live is on; an owner turns it off first';
  end if;
  if to_regclass('public.live_switch_requests') is not null and exists (select 1 from public.live_switch_requests
       where switch_key = 'payment_stop_live' and status = 'requested' and expires_at > now()) then
    raise exception 'ROLLBACK_REQUEST_WAITING: a request to turn payment_stop_live on is waiting; cancel it first';
  end if;
end $$;
do $$
declare r record;
begin
  if to_regprocedure('public.zella_payment_stop_guard()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_payment_stop_guard()'))) <> '74c1b6b0d2a9551254a6517972014ffa' then
    raise exception 'ROLLBACK_DRIFT: public.zella_payment_stop_guard() is not the version sql/zella_payment_stop_writes.sql installed';
  end if;
  if to_regprocedure('public.zella_owner_set_fallback_number(uuid,text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_owner_set_fallback_number(uuid,text)'))) <> '146dab13d15c1817fb0d263c7e7e7366' then
    raise exception 'ROLLBACK_DRIFT: public.zella_owner_set_fallback_number(uuid,text) is not the version sql/zella_payment_stop_writes.sql installed';
  end if;
  -- every table that has the trigger, listed or not (never one left calling a dropped function)
  for r in select t.tgrelid::regclass as rel from pg_trigger t where t.tgname = 'zella_payment_stop_guard' and not t.tgisinternal loop
    execute format('drop trigger zella_payment_stop_guard on %s', r.rel);
  end loop;
end $$;
drop function if exists public.zella_payment_stop_guard();
drop function if exists public.zella_owner_set_fallback_number(uuid, text);
drop table if exists public.payment_stop_tables;
commit;
