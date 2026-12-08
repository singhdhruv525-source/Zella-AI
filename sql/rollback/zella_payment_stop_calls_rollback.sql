-- Zella Voice: undo sql/zella_payment_stop_calls.sql exactly (#169 rebuild R12c): zella_call_gate and
-- zella_assistant_for_call come back from zella_function_archive (production's sql/zella_call_limits.sql versions); each
-- must be exactly this file's version first, otherwise ROLLBACK_DRIFT and nothing changes (for example after a rebuilt
-- sql/zella_money_dates.sql: roll that back first). The outcome check on assistant_deliveries is put back as
-- sql/zella_call_limits.sql left it (NOT VALID when calls were recorded as forwarded_payment or closed_payment, so call
-- history is kept). No row is changed. Safe to run twice.
-- An archived text runs only when it is the paired original, whole: its stored md5 and the md5 of its definition both
-- production's (90a0a69e for zella_call_gate, 03ee44c3 for zella_assistant_for_call), otherwise ROLLBACK_DRIFT. This
-- file's version installed with its archived original gone: ROLLBACK_ARCHIVE_MISSING; one archived copy missing while
-- the other is there: refused as well. Only those two archived rows are run, chosen by signature; any other archived
-- row under this migration is refused (ROLLBACK_DRIFT), never run. Every check runs before anything is restored or deleted. Read committed only, under the zella_schema_change lock.
-- Refuses while payment_stop_live is on (ROLLBACK_SWITCH_ON) or a request to turn it on waits
-- (ROLLBACK_REQUEST_WAITING), under the switch's own lock (CodeAnt on #676). Gives up after a 2 second wait for
-- assistant_deliveries (lock_timeout, AI-12), changing nothing. Verify: tests/payment_stop_calls/run.sh.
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
       -- clock_timestamp(), not now(): now() is this transaction's start, before the locks above, so a request that
       -- expired while this rollback waited for them would still look unexpired (CodeAnt on #679)
       where switch_key = 'payment_stop_live' and status = 'requested' and expires_at > clock_timestamp()) then
    raise exception 'ROLLBACK_REQUEST_WAITING: a request to turn payment_stop_live on is waiting; cancel it first';
  end if;
end $$;
-- AI-12: the check below is changed under ACCESS EXCLUSIVE on assistant_deliveries, which every call writes: a wait
-- longer than 2 seconds stops the rollback with "lock timeout", nothing changed (run it again when calls are quiet). Set
-- after the advisory locks, so waiting for another schema change is unchanged.
set local lock_timeout = '2s';
do $$
declare a record; v_cur text; v_def text; v_md5 text; v_found boolean; v_any boolean;
  mine constant jsonb := jsonb_build_object('public.zella_call_gate(uuid)', '91549aa5a536820f8bc3cd4e1090551a',
                                            'public.zella_assistant_for_call(text,text,text)', 'ebf1f0cc50ded706b12581b05fb966cd');
  -- production's versions (sql/zella_call_limits.sql), the only archived texts this rollback runs
  orig constant jsonb := jsonb_build_object('public.zella_call_gate(uuid)', '90a0a69e06ec14294b9eb83a4dd1da34',
                                            'public.zella_assistant_for_call(text,text,text)', '03ee44c36607ca56782820a30bffee82');
begin
  v_any := to_regclass('public.zella_function_archive') is not null
           and exists (select 1 from public.zella_function_archive where migration = 'zella_payment_stop_calls');
  -- every check before anything is restored or deleted, so a refusal never leaves a mixed installation (CodeAnt on #679)
  for a in select key as sig from jsonb_each(mine) loop
    v_cur := case when to_regprocedure(a.sig) is null then null else md5(pg_get_functiondef(to_regprocedure(a.sig))) end;
    v_found := false;
    if v_any then
      select true, f.definition, f.definition_md5 into v_found, v_def, v_md5 from public.zella_function_archive f
       where f.migration = 'zella_payment_stop_calls' and f.signature = a.sig;
      v_found := coalesce(v_found, false);
    end if;
    if not v_found then
      -- nothing archived at all and production's version installed: already rolled back
      if not v_any and v_cur is not distinct from orig ->> a.sig then continue; end if;
      -- this file's version installed and its archived original gone (the pattern CodeAnt found on #682)
      if v_cur is not distinct from mine ->> a.sig then
        raise exception 'ROLLBACK_ARCHIVE_MISSING: the archived % is missing; nothing was changed', a.sig;
      end if;
      raise exception 'ROLLBACK_DRIFT: the archived % is missing and it is not the version sql/zella_payment_stop_calls.sql installed; nothing was changed', a.sig;
    end if;
    if v_cur is distinct from mine ->> a.sig then
      raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_payment_stop_calls.sql installed', a.sig;
    end if;
    -- only the paired original, whole, is run: its stored md5 and the md5 of its definition both production's
    if v_md5 is distinct from orig ->> a.sig or md5(v_def) is distinct from orig ->> a.sig then
      raise exception 'ROLLBACK_DRIFT: the archived % is not production''s version, whole; nothing was changed', a.sig;
    end if;
  end loop;
  -- only the two archived rows checked above are ever run: any other row archived under this migration is refused
  -- before anything is restored or deleted, never executed (CodeAnt on #679: a stray row could run any SQL)
  if v_any and exists (select 1 from public.zella_function_archive f
                        where f.migration = 'zella_payment_stop_calls' and not mine ? f.signature) then
    raise exception 'ROLLBACK_DRIFT: zella_function_archive holds a row for zella_payment_stop_calls that is not one of its two functions; nothing was changed';
  end if;
  if not v_any then return; end if;
  for a in select key as sig from jsonb_each(mine) loop
    -- by signature, and only the text whose stored md5 and own md5 are both production's (checked above, again here)
    select f.definition into v_def from public.zella_function_archive f
     where f.migration = 'zella_payment_stop_calls' and f.signature = a.sig
       and f.definition_md5 = orig ->> a.sig and md5(f.definition) = orig ->> a.sig;
    if v_def is null then
      raise exception 'ROLLBACK_DRIFT: the archived % is not production''s version, whole; nothing was changed', a.sig;
    end if;
    execute v_def;
    if md5(pg_get_functiondef(to_regprocedure(a.sig))) <> orig ->> a.sig then
      raise exception 'ROLLBACK_DRIFT: the restored % is not production''s version', a.sig;
    end if;
  end loop;
  delete from public.zella_function_archive where migration = 'zella_payment_stop_calls';
  -- added NOT VALID (no scan), then validated only when no call was recorded with an outcome this file added (else it
  -- stays NOT VALID, so call history is kept); in this one transaction the scan runs under the lock the drop took
  alter table public.assistant_deliveries drop constraint if exists assistant_deliveries_outcome_check;
  alter table public.assistant_deliveries add constraint assistant_deliveries_outcome_check
    check (outcome in ('served', 'not_ready', 'unknown_number', 'forwarded_usage', 'closed_usage', 'over_call_limit')) not valid;
  if not exists (select 1 from public.assistant_deliveries where outcome in ('forwarded_payment', 'closed_payment')) then
    alter table public.assistant_deliveries validate constraint assistant_deliveries_outcome_check;
  end if;
end $$;
commit;
