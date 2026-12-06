-- Zella Voice: undo sql/zella_payment_stop_calls.sql exactly (#169 rebuild R12c): zella_call_gate and
-- zella_assistant_for_call come back from zella_function_archive (production's sql/zella_call_limits.sql versions); each
-- must be exactly this file's version first, otherwise ROLLBACK_DRIFT and nothing changes (also when the archived copies are missing while this file's versions are installed, and when one archived copy is missing while the other is there) (for example after a rebuilt
-- sql/zella_money_dates.sql: roll that back first). The outcome check on assistant_deliveries is put back as
-- sql/zella_call_limits.sql left it (NOT VALID when calls were recorded as forwarded_payment or closed_payment, so call
-- history is kept). No row is changed. Safe to run twice. Read committed only, under the zella_schema_change lock.
-- Refuses while payment_stop_live is on (ROLLBACK_SWITCH_ON) or a request to turn it on waits
-- (ROLLBACK_REQUEST_WAITING), under the switch's own lock (CodeAnt on #676). Verify: tests/payment_stop_calls/run.sh.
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
  mine constant jsonb := jsonb_build_object('public.zella_call_gate(uuid)', '91549aa5a536820f8bc3cd4e1090551a',
                                            'public.zella_assistant_for_call(text,text,text)', 'dbc9b0f423d1c82c358b1a3b69c2d2f0');
begin
  -- this file's version still installed with its archived copy missing: refuse, never return quietly with R12c's
  -- functions in place (the pattern CodeAnt found on #682); already rolled back (production's versions) passes
  for a in select key as sig, value #>> '{}' as md from jsonb_each(mine) loop
    if to_regprocedure(a.sig) is not null and md5(pg_get_functiondef(to_regprocedure(a.sig))) = a.md
       and (to_regclass('public.zella_function_archive') is null
            or not exists (select 1 from public.zella_function_archive where migration = 'zella_payment_stop_calls' and signature = a.sig)) then
      raise exception 'ROLLBACK_DRIFT: the archived % is missing; nothing was changed', a.sig;
    end if;
  end loop;
  if to_regclass('public.zella_function_archive') is null
     or not exists (select 1 from public.zella_function_archive where migration = 'zella_payment_stop_calls') then
    return;
  end if;
  -- a rollback that has started needs both archived copies: one missing (even with its function drifted) refuses
  -- before anything is restored or deleted, never leaving a mixed installation (CodeAnt on #679)
  for a in select key as sig from jsonb_each(mine) loop
    if not exists (select 1 from public.zella_function_archive where migration = 'zella_payment_stop_calls' and signature = a.sig) then
      raise exception 'ROLLBACK_DRIFT: the archived % is missing; nothing was changed', a.sig;
    end if;
  end loop;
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
