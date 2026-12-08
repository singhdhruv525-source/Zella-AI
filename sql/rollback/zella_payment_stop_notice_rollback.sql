-- Zella Voice: undo sql/zella_payment_stop_notice.sql exactly (#169 rebuild R12e): the job zella_payment_stop_notify,
-- the function zella_payment_stop_notify_due and the index subscriptions_payment_stop_idx are removed. The record
-- payment_stop_notices is dropped only when empty; one with rows is kept (DB-4), and the notifications already made stay
-- in each person's list. The function must be exactly this file's version first, otherwise ROLLBACK_DRIFT and nothing
-- changes. Safe to run twice. Read committed only, under the zella_schema_change lock. Gives up after a 2 second
-- wait for subscriptions or businesses (lock_timeout, AI-12), changing nothing.
-- Refuses while payment_stop_live is on (ROLLBACK_SWITCH_ON) or a request to turn it on waits
-- (ROLLBACK_REQUEST_WAITING), under the switch's own lock (CodeAnt on #676). Verify: tests/payment_stop_notice/run.sh.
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
-- AI-12: the index drop takes ACCESS EXCLUSIVE on subscriptions and dropping the empty record takes it on businesses,
-- both read by every call (zella_payment_stop, R12c); each gives up after 2 seconds rather than queue in front of every
-- later call; nothing is changed then, and the rollback is run again
set local lock_timeout = '2s';
do $$
declare v_id bigint;
begin
  if to_regprocedure('public.zella_payment_stop_notify_due(integer)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_payment_stop_notify_due(integer)'))) <> 'b87469d5717dcb1d1265743fb8e05b95' then
    raise exception 'ROLLBACK_DRIFT: public.zella_payment_stop_notify_due(integer) is not the version sql/zella_payment_stop_notice.sql installed';
  end if;
  if to_regnamespace('cron') is not null then
    execute $q$select jobid from cron.job where jobname = 'zella_payment_stop_notify'$q$ into v_id;
    if v_id is not null then perform cron.unschedule('zella_payment_stop_notify'); end if;
  end if;
end $$;
drop function if exists public.zella_payment_stop_notify_due(integer);
drop index if exists public.subscriptions_payment_stop_idx;
do $$ begin
  if to_regclass('public.payment_stop_notices') is not null and not exists (select 1 from public.payment_stop_notices) then
    drop table public.payment_stop_notices;
  end if;
end $$;
commit;
