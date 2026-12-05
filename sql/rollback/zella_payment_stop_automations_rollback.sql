-- Zella Voice: undo sql/zella_payment_stop_automations.sql exactly (#169 rebuild R12d): zella_message_only comes back
-- from zella_function_archive (sql/zella_live_switches.sql's version) and zella_payment_stop_state is dropped. Each
-- must be exactly this file's version first, otherwise ROLLBACK_DRIFT and nothing changes. No row is changed. Safe to
-- run twice. Read committed only, under the zella_schema_change lock. Verify: tests/payment_stop_automations/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare a record;
begin
  if to_regprocedure('public.zella_payment_stop_state(uuid)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_payment_stop_state(uuid)'))) <> 'eda0102fbb76c48652a04c45eae1f231' then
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
