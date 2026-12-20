-- Zella Voice: undo sql/zella_payment_stop_notice.sql exactly (#169 rebuild R12e): the job zella_payment_stop_notify,
-- the function zella_payment_stop_notify_due and the index subscriptions_payment_stop_idx are removed. The record
-- payment_stop_notices is dropped only when empty; one with rows is kept (DB-4), and the notifications already made stay
-- in each person's list. The function must be exactly this file's version first, otherwise ROLLBACK_DRIFT and nothing
-- changes. Safe to run twice. Read committed only, under the zella_schema_change lock. Gives up after a 2 second
-- wait for subscriptions, businesses or the switch's row (lock_timeout, AI-12), changing nothing.
-- Refuses while payment_stop_live is on (ROLLBACK_SWITCH_ON) or a request to turn it on waits
-- (ROLLBACK_REQUEST_WAITING), under the switch's own lock (CodeAnt on #676), its row read FOR SHARE and a request's
-- expiry judged by clock_timestamp() (the race found in #682). Verify: tests/payment_stop_notice/run.sh.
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
-- AI-12: the index drop takes ACCESS EXCLUSIVE on subscriptions and dropping the empty record takes it on businesses,
-- both read by every call (zella_payment_stop, R12c), and the switch's row is read FOR SHARE; each gives up after 2
-- seconds rather than queue in front of every later call; nothing is changed then, and the rollback is run again. Set
-- after the advisory locks, so waiting for another schema change is unchanged (as #679's and #682's rollbacks)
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
       -- expired while this rollback waited for them would still look unexpired (CodeAnt on #679)
       where switch_key = 'payment_stop_live' and status = 'requested' and expires_at > clock_timestamp()) then
    raise exception 'ROLLBACK_REQUEST_WAITING: a request to turn payment_stop_live on is waiting; cancel it first';
  end if;
end $$;
do $$
declare v_id bigint;
begin
  if to_regprocedure('public.zella_payment_stop_notify_due(integer)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_payment_stop_notify_due(integer)'))) <> 'b87469d5717dcb1d1265743fb8e05b95' then
    raise exception 'ROLLBACK_DRIFT: public.zella_payment_stop_notify_due(integer) is not the version sql/zella_payment_stop_notice.sql installed';
  end if;
  -- only the job sql/zella_payment_stop_notice.sql schedules (its command): a same-named job that runs something else
  -- was never this file's (the apply leaves it as it is), so it stays (CodeAnt nitpick on #683)
  if to_regnamespace('cron') is not null then
    execute $q$select jobid from cron.job where jobname = 'zella_payment_stop_notify'
                 and command = 'select public.zella_payment_stop_notify_due(50)'$q$ into v_id;
    if v_id is not null then perform cron.unschedule('zella_payment_stop_notify'); end if;
  end if;
end $$;
drop function if exists public.zella_payment_stop_notify_due(integer);
drop index if exists public.subscriptions_payment_stop_idx;
do $$ begin
  -- nested: the statement naming the table is planned only when the table exists, so a second run after the empty
  -- record was dropped changes nothing (the release rehearsal on #894)
  if to_regclass('public.payment_stop_notices') is not null then
    if not exists (select 1 from public.payment_stop_notices) then
      drop table public.payment_stop_notices;
    end if;
  end if;
end $$;
commit;
