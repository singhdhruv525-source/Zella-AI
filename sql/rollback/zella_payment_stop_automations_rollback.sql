-- Zella Voice: undo sql/zella_payment_stop_automations.sql exactly (#169 rebuild R12d): zella_message_only comes back
-- from zella_function_archive (sql/zella_live_switches.sql's version) and zella_payment_stop_state is dropped. Each
-- must be exactly this file's version first, otherwise ROLLBACK_DRIFT and nothing changes. No row is changed. Safe to
-- run twice. Refuses while payment_stop_live is on (ROLLBACK_SWITCH_ON) or a request to turn it on waits
-- (ROLLBACK_REQUEST_WAITING), under the switch's own lock (CodeAnt on #676). Read committed only, under the
-- zella_schema_change lock. Verify: tests/payment_stop_automations/run.sh.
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
declare a record;
begin
  if to_regprocedure('public.zella_payment_stop_state(uuid)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_payment_stop_state(uuid)'))) <> 'e0faec91f2fb0774b6754e28382a0b1f' then
    raise exception 'ROLLBACK_DRIFT: public.zella_payment_stop_state(uuid) is not the version sql/zella_payment_stop_automations.sql installed';
  end if;
  if to_regclass('public.zella_function_archive') is not null then
    for a in select definition from public.zella_function_archive where migration = 'zella_payment_stop_automations' loop
      if md5(pg_get_functiondef('public.zella_message_only(uuid)'::regprocedure)) <> '77e1311e44c7ddda984c0480a48880f7' then
        raise exception 'ROLLBACK_DRIFT: public.zella_message_only(uuid) is not the version sql/zella_payment_stop_automations.sql installed';
      end if;
      execute a.definition;   -- create or replace: language, volatility and grants come back as they were
    end loop;
    delete from public.zella_function_archive where migration = 'zella_payment_stop_automations';
  end if;
end $$;
drop function if exists public.zella_payment_stop_state(uuid);
commit;
