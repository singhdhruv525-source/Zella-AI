-- Zella Voice: undo sql/zella_payment_stop_calls.sql exactly (#169 rebuild R12c): zella_call_gate and
-- zella_assistant_for_call come back from zella_function_archive (production's sql/zella_call_limits.sql versions); each
-- must be exactly this file's version first, otherwise ROLLBACK_DRIFT and nothing changes (for example after a rebuilt
-- sql/zella_money_dates.sql: roll that back first). The outcome check on assistant_deliveries is put back as
-- sql/zella_call_limits.sql left it (NOT VALID when calls were recorded as forwarded_payment or closed_payment, so call
-- history is kept). No row is changed. Safe to run twice. Read committed only, under the zella_schema_change lock.
-- Verify: tests/payment_stop_calls/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare a record;
  mine constant jsonb := jsonb_build_object('public.zella_call_gate(uuid)', '91549aa5a536820f8bc3cd4e1090551a',
                                            'public.zella_assistant_for_call(text,text,text)', '6727ddc4448bfeedace8287344a7116b');
begin
  if to_regclass('public.zella_function_archive') is null
     or not exists (select 1 from public.zella_function_archive where migration = 'zella_payment_stop_calls') then
    return;
  end if;
  for a in select signature from public.zella_function_archive where migration = 'zella_payment_stop_calls' loop
    if to_regprocedure(a.signature) is null or md5(pg_get_functiondef(to_regprocedure(a.signature))) <> mine ->> a.signature then
      raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_payment_stop_calls.sql installed', a.signature;
    end if;
  end loop;
  for a in select definition from public.zella_function_archive where migration = 'zella_payment_stop_calls' loop
    execute a.definition;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_payment_stop_calls';
  alter table public.assistant_deliveries drop constraint if exists assistant_deliveries_outcome_check;
  if exists (select 1 from public.assistant_deliveries where outcome in ('forwarded_payment', 'closed_payment')) then
    alter table public.assistant_deliveries add constraint assistant_deliveries_outcome_check
      check (outcome in ('served', 'not_ready', 'unknown_number', 'forwarded_usage', 'closed_usage', 'over_call_limit')) not valid;
  else
    alter table public.assistant_deliveries add constraint assistant_deliveries_outcome_check
      check (outcome in ('served', 'not_ready', 'unknown_number', 'forwarded_usage', 'closed_usage', 'over_call_limit'));
  end if;
end $$;
commit;
