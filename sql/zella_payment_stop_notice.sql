-- Zella Voice: the failed payment stop, part R12e: the notification (#169 rebuild, docs/admin/PR169_REBUILD_PLAN.md
-- section 5; owner decisions D-63, D-112, D-123, D-125 of 4 and 5 Dec 2026 and #169 Q1: "notifications and alerts that
-- your calls are not being handled, and notification alerts to make the payment"; rules BIL-6, ARC-5, ARC-8, AUT-3,
-- TEN-8, TEN-9, UX-24, SEC-7).
-- Purpose: when a business is stopped for a failed plan payment (zella_payment_stop) and payment_stop_live is on, each
-- of its active owners and admins gets one urgent notification, once per stop, through staff_notifications. That row
-- is the in-app notification and also goes out by the existing urgent channels: email to that person, and a text when
-- that person turned text alerts on (the existing insert trigger and claims; each only while email or texting is live).
-- One row per person, so nobody gets the same alert twice. Staff, managers and viewers get none (they see a short
-- notice in the app instead, TEN-9). The words hold no amounts, numbers or personal data (UX-24); push is not built
-- (D-40). The owner's says Pay now and opens Billing and subscription; the admin's says an owner can pay there (the pay
-- page is the owner's, TEN-9; main session, 5 Dec 2026).
--   payment_stop_notices: one row per business, stop (its start) and mode: dry_run while the switch is off (no
--     notification, ARC-8), sent while on, with how many people were told. The primary key is what makes it once
--     (AUT-3, DB-8): two runs at the same moment can't both send.
--   zella_payment_stop_notify_due(limit): server only. Looks at stopped businesses not yet told for their current
--     stop and mode, oldest stop first, at most limit (1 to 200) a run, asks the one check (zella_payment_stop, ARC-7)
--     and records or sends. Answers how many businesses it handled.
--   The pg_cron job zella_payment_stop_notify, every minute, batch 50 (ARC-5). It is created switched OFF: switching it
--     on is a separate owner approval, before payment_stop_live is switched on (DEPLOY_ORDER). Re-running this file
--     never changes the owner's choice. Without pg_cron no job is made.
--   subscriptions_payment_stop_idx: the stopped subscriptions the job looks at (DB-15).
-- Who can do what after it: only the server runs the function and reads the record; signed in people and signed out
-- callers can't (SEC-7). The record has row security on and no policies (TEN-2).
-- Dependencies: sql/zella_payment_stop.sql (R12a, applied). The banner that goes with it reads zella_payment_stop_state
-- (sql/zella_payment_stop_automations.sql, R12d, pending: this file is ordered after it). Rebuilt on production's state
-- (#683, 20 Dec 2026): zella_payment_stop is production's adab91fd... (guarded below), zella_notify(8 arguments) is
-- production's b8220d3a..., subscriptions, business_members and staff_notifications have every column used here, the
-- table, index, function and job name are free on production, and pg_cron 1.6.4 has cron.alter_job. Applying it is safe
-- on its own (the job is off, nothing is sent while payment_stop_live is off). Switching the job and payment_stop_live on
-- waits for D-131 (a fallback number required by the database, #681, not built yet), so "forwarded to your own phone"
-- is always true. Version guard (DB-3): the function absent or exactly this file's
-- version, else VERSION_MISMATCH and nothing changes. Nothing existing is replaced. Read committed only, under the
-- zella_schema_change lock. Safe to run twice. Gives up after a 2 second wait for subscriptions or businesses
-- (lock_timeout, AI-12), changing nothing.
-- Verify: tests/payment_stop_notice/run.sh; select jobname, schedule, active from cron.job where jobname =
-- 'zella_payment_stop_notify'; (active false). Rollback: sql/rollback/zella_payment_stop_notice_rollback.sql.
-- Needs the owner's approval before it is applied to production (NN-4).
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
begin
  if to_regprocedure('public.zella_payment_stop(uuid)') is null
     or md5(pg_get_functiondef(to_regprocedure('public.zella_payment_stop(uuid)'))) <> 'adab91fd1a350efda09b86933f21437d' then
    raise exception 'VERSION_MISMATCH: apply sql/zella_payment_stop.sql first (zella_payment_stop is missing or another version)';
  end if;
  if to_regprocedure('public.zella_notify(uuid,text,text,text,text,text,uuid,uuid)') is null then
    raise exception 'VERSION_MISMATCH: public.zella_notify is missing';
  end if;
  if to_regprocedure('public.zella_payment_stop_notify_due(integer)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_payment_stop_notify_due(integer)'))) <> 'b87469d5717dcb1d1265743fb8e05b95' then
    raise exception 'VERSION_MISMATCH: public.zella_payment_stop_notify_due(integer) exists and is not this file''s version';
  end if;
end $$;

-- AI-12: every call reads subscriptions (zella_payment_stop, R12c) and businesses; the index build (SHARE on
-- subscriptions) and the record's foreign key (SHARE ROW EXCLUSIVE on businesses) give up after 2 seconds rather than
-- queue behind a payment update and hold up the writes behind them; nothing is changed then, and the file is run again
set local lock_timeout = '2s';
create table if not exists public.payment_stop_notices (
  business_id uuid not null references public.businesses (id) on delete cascade,
  stop_since timestamptz not null,
  mode text not null check (mode in ('dry_run', 'sent')),
  recipients integer not null default 0 check (recipients >= 0),
  created_at timestamptz not null default now(),
  primary key (business_id, stop_since, mode)
);
comment on table public.payment_stop_notices is
  'Zella Voice failed payment stop: one row per business, stop and mode; dry_run while payment_stop_live is off (sql/zella_payment_stop_notice.sql)';
alter table public.payment_stop_notices enable row level security;
revoke all on table public.payment_stop_notices from public, anon, authenticated, service_role;
grant select on table public.payment_stop_notices to service_role;

create index if not exists subscriptions_payment_stop_idx on public.subscriptions (business_id)
  where status in ('past_due', 'paused_nonpayment', 'grace_period');

create or replace function public.zella_payment_stop_notify_due(p_limit integer default 50) returns integer
language plpgsql security definer set search_path = public as $$
declare
  r record; v jsonb; v_mode text; v_since timestamptz; v_done boolean; m record; v_told integer; n integer := 0;
  -- the switch, read once for choosing candidates; each business is then decided by the one check
  v_live boolean := coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'payment_stop_live'), false);
begin
  for r in select s.business_id from public.subscriptions s
            where s.status in ('past_due', 'paused_nonpayment', 'grace_period')   -- grace_period: still unpaid (R12a)
              and not exists (select 1 from public.payment_stop_notices x
                               where x.business_id = s.business_id and x.stop_since = coalesce(s.past_due_since, s.status_changed_at)
                                 and x.mode = case when v_live then 'sent' else 'dry_run' end)
            order by coalesce(s.past_due_since, s.status_changed_at), s.business_id
            limit greatest(1, least(coalesce(p_limit, 50), 200)) loop
    v := public.zella_payment_stop(r.business_id);
    continue when not coalesce((v ->> 'stopped')::boolean, false) or v ->> 'since' is null;
    v_mode := case when (v ->> 'enforced')::boolean then 'sent' else 'dry_run' end;
    v_since := (v ->> 'since')::timestamptz;
    insert into public.payment_stop_notices (business_id, stop_since, mode) values (r.business_id, v_since, v_mode)
      on conflict do nothing returning true into v_done;
    continue when v_done is null;   -- already recorded (another run): never told twice (AUT-3)
    n := n + 1;
    if v_mode = 'sent' then
      v_told := 0;
      for m in select bm.user_id, bm.role from public.business_members bm
                where bm.business_id = r.business_id and bm.status = 'active' and bm.role in ('owner', 'admin') loop
        -- one row per person: in the app, and the existing urgent email and text alerts (no amounts or personal data)
        perform public.zella_notify(r.business_id, 'payment_stopped',
          'Your plan payment failed. Calls are being forwarded to your own phone.',
          'Your AI receptionist has stopped answering and automations are paused until the payment is made. '
            || case when m.role = 'owner' then 'Pay now on the Billing page to turn everything back on.'
                    else 'An owner can pay on the Billing page to turn everything back on.' end,
          'urgent', case when m.role = 'owner' then 'settings/billing/invoices' end, null, m.user_id);
        v_told := v_told + 1;
      end loop;
      update public.payment_stop_notices set recipients = v_told
       where business_id = r.business_id and stop_since = v_since and mode = 'sent';
    end if;
  end loop;
  return n;
end $$;
revoke all on function public.zella_payment_stop_notify_due(integer) from public, anon, authenticated;
grant execute on function public.zella_payment_stop_notify_due(integer) to service_role;

-- the job, created switched off; an existing job (the owner's choice) is never changed. (cron.job is named only inside
-- the inner block, which runs only when pg_cron is there.)
do $$
declare v_id bigint;
begin
  if to_regnamespace('cron') is not null then
    execute $q$select jobid from cron.job where jobname = 'zella_payment_stop_notify'$q$ into v_id;
    if v_id is null then
      v_id := cron.schedule('zella_payment_stop_notify', '* * * * *', 'select public.zella_payment_stop_notify_due(50)');
      if to_regprocedure('cron.alter_job(bigint,text,text,text,text,boolean)') is not null then
        perform cron.alter_job(job_id := v_id, active := false);
      else
        execute 'update cron.job set active = false where jobid = $1' using v_id;
      end if;
    end if;
  end if;
end $$;
commit;
