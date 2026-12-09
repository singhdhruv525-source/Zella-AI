-- Zella Voice: undo sql/zella_payment_stop_renewal.sql exactly (D-137, G-01): zella_payment_stop, the notice job
-- zella_payment_stop_notify_due and zella_payment_stop_state go back to the R12a, R12e and R12d versions (from the
-- archive), and the indexes subscriptions_payment_stop_renewal_idx and subscriptions_payment_stop_autopay_idx are dropped. payment_stop_events keeps every record
-- (DB-4); its reason check goes back to past_due and paused_nonpayment only when no record uses renewal_unpaid, otherwise
-- the wider check stays with those records. Notices and notifications already made stay. Each function must be there and be this
-- file's version (or already the earlier one), otherwise ROLLBACK_DRIFT and nothing changes. Safe to run twice. Read
-- committed only, under the zella_schema_change lock and then the zella_billing_chain lock.
-- An archived text runs only when it is the paired original, whole (its stored md5 and the md5 of its definition both
-- the version it was made from), otherwise ROLLBACK_DRIFT; this file's version installed with its archived original gone
-- is ROLLBACK_ARCHIVE_MISSING, also when the archive table itself is missing (with nothing of this file's installed and
-- no archive table it is already rolled back, and succeeds). Every check runs before anything is restored or deleted.
-- Refuses while payment_stop_live is on (ROLLBACK_SWITCH_ON) or a request to turn it on waits
-- (ROLLBACK_REQUEST_WAITING), under the switch's own lock (CodeAnt on #676), its row read FOR SHARE. Gives up after a
-- 2 second wait for payment_stop_events, subscriptions or the switch's row (lock_timeout, AI-12), changing nothing. Verify: tests/payment_stop_renewal/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));
-- the payment stop switch's own lock, as zella_live_switch_lock('payment_stop_live', null) takes it, held to the commit:
-- a part of the stop is never rolled back while the stop is switched on, or while a request to turn it on waits, so the
-- switch can't report enforcement this part no longer gives (CodeAnt on #676)
select pg_advisory_xact_lock(hashtextextended('zella_live_switch:payment_stop_live:', 0));
-- AI-12 (CodeAnt on #691): the reason check below takes ACCESS EXCLUSIVE on payment_stop_events (calls to a stopped
-- business write it) and each DROP INDEX takes ACCESS EXCLUSIVE on subscriptions (zella_call_gate reads it on every
-- call), and the switch's row is read FOR SHARE, so each waits 2 seconds at most: then the rollback stops with "lock
-- timeout", nothing changed, and is run again when calls are quiet. DROP INDEX CONCURRENTLY can't run inside a
-- transaction. Set after the advisory locks and before the switch check (the race found in #682).
set local lock_timeout = '2s';
do $$ begin
  -- the switch's row is read FOR SHARE and held to the commit (CodeAnt nitpick on #679, the same race found in #682): a
  -- direct UPDATE that would turn it on after this check waits for the rollback to finish, rather than switch the stop
  -- on while this part is removed. Locked whatever its value: the row that is off now is the one an UPDATE would turn on
  if to_regclass('public.platform_settings') is not null then
    perform 1 from public.platform_settings where key = 'payment_stop_live' for share;
  end if;
  if to_regclass('public.platform_settings') is not null
     and exists (select 1 from public.platform_settings where key = 'payment_stop_live' and value = 'true'::jsonb) then
    raise exception 'ROLLBACK_SWITCH_ON: payment_stop_live is on; an owner turns it off first';
  end if;
  if to_regclass('public.live_switch_requests') is not null and exists (select 1 from public.live_switch_requests
       -- clock_timestamp(), not now(): now() is this transaction's start, before the locks above, so a request that
       -- expired while this rollback waited for them would still look unexpired (as #679's R12c rollback, c970b775)
       where switch_key = 'payment_stop_live' and status = 'requested' and expires_at > clock_timestamp()) then
    raise exception 'ROLLBACK_REQUEST_WAITING: a request to turn payment_stop_live on is waiting; cancel it first';
  end if;
end $$;
do $$
declare s text; d text; a record;   -- a record, not the archive's row type, so a missing archive table is reported below
  v_arch boolean := to_regclass('public.zella_function_archive') is not null;
  known constant jsonb := '{
    "public.zella_payment_stop(uuid)": ["adab91fd1a350efda09b86933f21437d", "699b943a413a4783e8f48f276e889137"],
    "public.zella_payment_stop_notify_due(integer)": ["b87469d5717dcb1d1265743fb8e05b95", "58caf63d258fa7e1e82cfab78257e709"],
    "public.zella_payment_stop_state(uuid)": ["c4312b3fd449bd6b1407155d0d26083d", "d43eab2108ce50d0392b5a57dc09478d"]
  }';
begin
  for s in select jsonb_object_keys(known) loop
    -- a missing function is drift too: refuse before restoring the others or deleting the archive that holds the copy
    -- needed to recover it (CodeAnt on #691)
    if to_regprocedure(s) is null then
      raise exception 'ROLLBACK_DRIFT: % is missing; nothing was changed', s;
    end if;
    d := md5(pg_get_functiondef(s::regprocedure));
    if d <> known -> s ->> 0 and d <> known -> s ->> 1 then
      raise exception 'ROLLBACK_DRIFT: % is not the version sql/zella_payment_stop_renewal.sql made', s;
    end if;
  end loop;
  -- this file's version installed: its archived copy must be there (else ROLLBACK_ARCHIVE_MISSING, the pattern CodeAnt
  -- found on #682, also when the archive table itself is gone) and be the paired original, whole: its stored md5 and the
  -- md5 of its definition both the earlier version (else ROLLBACK_DRIFT). Every check before anything is restored or
  -- deleted.
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) = known -> s ->> 1 then
      if not v_arch then
        raise exception 'ROLLBACK_ARCHIVE_MISSING: zella_function_archive is missing, so the archived % is too; nothing was changed', s;
      end if;
      a := null;
      select * into a from public.zella_function_archive where migration = 'zella_payment_stop_renewal' and signature = s;
      if a.signature is null then
        raise exception 'ROLLBACK_ARCHIVE_MISSING: the archived % is missing; nothing was changed', s;
      end if;
      if a.definition_md5 is distinct from known -> s ->> 0 or md5(a.definition) is distinct from known -> s ->> 0 then
        raise exception 'ROLLBACK_DRIFT: the archived % is not the earlier version, whole; nothing was changed', s;
      end if;
    end if;
  end loop;
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) = known -> s ->> 1 then
      execute (select definition from public.zella_function_archive where migration = 'zella_payment_stop_renewal' and signature = s);
      if md5(pg_get_functiondef(s::regprocedure)) <> known -> s ->> 0 then
        raise exception 'ROLLBACK_DRIFT: the archived % is not the earlier version', s;
      end if;
    end if;
  end loop;
  -- no archive table: every function is already the earlier version (checked above), so there is nothing to restore
  -- or delete; the reason check and the indexes below are still put back
  if v_arch then
    delete from public.zella_function_archive where migration = 'zella_payment_stop_renewal';
  end if;
  if to_regclass('public.payment_stop_events') is not null
     and not exists (select 1 from public.payment_stop_events where reason = 'renewal_unpaid') then
    alter table public.payment_stop_events drop constraint if exists payment_stop_events_reason_check;
    alter table public.payment_stop_events add constraint payment_stop_events_reason_check check (reason in ('past_due', 'paused_nonpayment'));
  end if;
end $$;
drop index if exists public.subscriptions_payment_stop_renewal_idx;
drop index if exists public.subscriptions_payment_stop_autopay_idx;
commit;
