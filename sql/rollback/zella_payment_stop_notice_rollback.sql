-- Zella Voice: undo sql/zella_payment_stop_notice.sql exactly (#169 rebuild R12e): the job zella_payment_stop_notify,
-- the function zella_payment_stop_notify_due and the index subscriptions_payment_stop_idx are removed. The record
-- payment_stop_notices is dropped only when empty; one with rows is kept (DB-4), and the notifications already made stay
-- in each person's list. The function must be exactly this file's version first, otherwise ROLLBACK_DRIFT and nothing
-- changes. Safe to run twice. Read committed only, under the zella_schema_change lock.
-- Verify: tests/payment_stop_notice/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare v_id bigint;
begin
  if to_regprocedure('public.zella_payment_stop_notify_due(integer)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_payment_stop_notify_due(integer)'))) <> '490bb6027bb8e7d385dedefa538c4051' then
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
