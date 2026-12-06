-- Zella Voice: a Stripe Checkout that never reached Stripe no longer holds the business's plan (owner decision D-121,
-- 5 Dec 2026; BIL-6, NN-6, ARC-4, ARC-5, SEC-7, DB-13, SCL-2).
-- Purpose: billing_checkouts reserves a checkout as "preparing" before billing-api checks the owner's agreement against
-- the server's figures. When billing-api refuses then (CONSENT_MISMATCH) or the request stops, nothing has gone to
-- Stripe, yet the row stays "preparing" and counts as a checkout in flight (one per business,
-- billing_checkouts_one_open_uidx; the plan step's CHECKOUT_IN_PROGRESS hold in sql/zella_plan_step_guard.sql).
--   1. zella_billing_checkout_release(checkout, reason): server only. Under the business row lock (the lock a checkout
--      start takes), then its commands' locks, then the checkout's (the order an outbox result and its after-send step
--      use, so the two never deadlock), a "preparing" checkout with no Stripe session (no stripe_session_id, and no
--      checkout_session or checkout_expire command that was tried: sending, sent, held, an attempt or a first send) and
--      no setup command still in flight (tried and not finished: sending, or waiting to retry) becomes "failed". Every
--      command of it that was never sent is cancelled with its key retired (Stripe never saw it), so the business's next
--      checkout queues its own setup commands under the same keys and is continued by them; sent setup commands stay as
--      they are (they bill no one; the next checkout uses what Stripe made). A billing.checkout_released audit row keeps
--      the reason (consent_mismatch, interrupted or stale). Answers released, kept or not_found.
--   2. zella_billing_checkout_sweep_preparing(limit): server only. Releases (reason stale) "preparing" checkouts
--      untouched for over an hour (no command queued within the hour either; the release checks both again under its
--      locks) that the release would free, oldest first, at most the batch (1 to 200, default 50);
--      older ones that keep their hold never fill the batch. The billing worker runs it
--      each time (web/supabase/functions/_shared/billingWorker.ts), so the database-scheduled worker job does it (ARC-5).
--   Anything that may have reached Stripe keeps the hold (fails closed, SEC-9).
-- Dependencies: billing_checkouts and billing_outbox (sql/zella_stripe_pipeline.sql, sql/zella_stripe_checkout.sql;
-- applied). Independent of the owner-pay chain; takes the billing chain lock.
-- Who can do what after it: nobody new; the two functions are for service_role only (billing-api, the billing worker).
-- Version guard (DB-3): changes no existing function. Each function it makes must be absent or exactly this file's
-- version (md5), otherwise VERSION_MISMATCH and nothing changes. Safe to run twice (DB-2). Runs only at read committed
-- (ISOLATION_REQUIRED) and takes the billing chain lock (zella_billing_chain) before the version check.
-- Verify: tests/checkout_never_sent/run.sh. Rollback: sql/rollback/zella_checkout_never_sent_rollback.sql (drops the two
-- functions; keeps every checkout, command and audit row as it is, DB-4).
-- Needs the owner's approval before it is applied to production (NN-4). Nothing here calls Stripe or charges anyone.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));   -- one apply or rollback of the billing chain at a time

do $$
declare s text;
  owned constant jsonb := '{"public.zella_billing_checkout_release(uuid,text)": "7ce2d98febf965594b23f6abed49c7f4",
                            "public.zella_billing_checkout_sweep_preparing(integer)": "1852fad224dd15e5780caeeada6d2c59"}';
begin
  if to_regclass('public.billing_checkouts') is null or to_regclass('public.billing_outbox') is null then
    raise exception 'VERSION_MISMATCH: billing_checkouts and billing_outbox are needed (sql/zella_stripe_checkout.sql)';
  end if;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'VERSION_MISMATCH: a different % already exists', s;
    end if;
  end loop;
end $$;

create or replace function public.zella_billing_checkout_release(p_checkout_id uuid, p_reason text) returns text
language plpgsql security definer set search_path = public as $$
declare c public.billing_checkouts; v_biz uuid; v_all integer; v_locked integer;
begin
  if p_checkout_id is null or p_reason is null or p_reason not in ('consent_mismatch', 'interrupted', 'stale') then raise exception 'INVALID_INPUT'; end if;
  select business_id into v_biz from public.billing_checkouts where id = p_checkout_id;
  if v_biz is null then return 'not_found'; end if;
  -- lock order: the business row (a checkout start takes it), then the checkout's commands, then the checkout. An
  -- outbox result locks its command first and its after-send step the checkout next, so both go the same way and never
  -- deadlock (CodeAnt on #604). A worker's claim (FOR UPDATE SKIP LOCKED) either finished first, and is seen below, or
  -- skips the commands until this commits; never a command sent after the check.
  -- the business row as no key update: it still waits for a checkout start (which takes it for update), but never blocks
  -- a command being added for this business (that takes key share for its foreign key), so a continuation holding the
  -- checkout can finish instead of deadlocking with this release (CodeAnt P1 on #604)
  perform 1 from public.businesses where id = v_biz for no key update;
  perform 1 from public.billing_outbox where local_kind = 'checkout' and local_id = p_checkout_id order by id for update;
  select * into c from public.billing_checkouts where id = p_checkout_id for update;
  if c.status <> 'preparing' or c.stripe_session_id is not null then return 'kept'; end if;
  -- a command queued while this waited for the checkout (a continuation holds the checkout while it adds one) is locked
  -- now too; one a worker or a result already holds is in flight, so the hold stays. With the checkout locked no new
  -- command can be added, and the commands are taken without waiting, so this never deadlocks (CodeAnt P1 on #604)
  select count(*) into v_all from public.billing_outbox where local_kind = 'checkout' and local_id = c.id;
  select count(*) into v_locked from (select 1 from public.billing_outbox where local_kind = 'checkout' and local_id = c.id
                                        for update skip locked) x;
  if v_locked <> v_all then return 'kept'; end if;
  -- the sweep picked it as over an hour old before these locks: checked again, and a checkout whose request queued a
  -- command within the hour (the owner resumed it) is still in use and kept (CodeAnt on #604)
  if p_reason = 'stale' and (c.updated_at >= now() - interval '1 hour' or exists (select 1 from public.billing_outbox o
       where o.local_kind = 'checkout' and o.local_id = c.id and o.created_at >= now() - interval '1 hour')) then
    return 'kept';
  end if;
  -- a session command that was tried may have made a session at Stripe, and a setup command tried and not finished
  -- (sending, or waiting to retry) may still be answered and continue this checkout: the hold stays (fails closed)
  if exists (select 1 from public.billing_outbox o where o.local_kind = 'checkout' and o.local_id = c.id
               and ((o.kind in ('checkout_session', 'checkout_expire')
                     and (o.status in ('sending', 'sent', 'held') or o.attempts > 0 or o.first_sent_at is not null))
                 or (o.status in ('sending', 'pending', 'retry_wait') and (o.status = 'sending' or o.attempts > 0 or o.first_sent_at is not null)))) then
    return 'kept';
  end if;
  -- every command of this checkout that was never sent is cancelled. Its key is retired (Stripe never saw it), so the
  -- business's next checkout queues its own setup command under the same key (customer:<business>, ...) and is
  -- continued by it; left pending under this checkout, the next one got this row back and never moved (CodeAnt on #604)
  update public.billing_outbox set status = 'cancelled', idempotency_key = left(idempotency_key, 200) || ':released:' || c.id, updated_at = now()
   where local_kind = 'checkout' and local_id = c.id and status in ('pending', 'retry_wait') and attempts = 0 and first_sent_at is null;
  update public.billing_checkouts set status = 'failed', updated_at = now() where id = c.id;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (c.business_id, null, 'billing.checkout_released', 'billing_checkout', c.id, jsonb_build_object('status', 'preparing'),
          jsonb_build_object('status', 'failed', 'reason', p_reason));
  return 'released';
end $$;

-- only checkouts the release would free are picked, so old ones that keep their hold never fill the batch (CodeAnt on
-- #604); the release checks again under its locks
create or replace function public.zella_billing_checkout_sweep_preparing(p_limit integer default 50) returns integer
language plpgsql security definer set search_path = public as $$
declare r record; n integer := 0;
begin
  for r in select k.id from public.billing_checkouts k
            where k.status = 'preparing' and k.stripe_session_id is null and k.updated_at < now() - interval '1 hour'
              and not exists (select 1 from public.billing_outbox o where o.local_kind = 'checkout' and o.local_id = k.id
                                and o.created_at >= now() - interval '1 hour')
              and not exists (select 1 from public.billing_outbox o where o.local_kind = 'checkout' and o.local_id = k.id
                                and (o.status in ('sending', 'sent', 'held') or o.attempts > 0 or o.first_sent_at is not null)
                                and (o.kind in ('checkout_session', 'checkout_expire') or o.status in ('sending', 'pending', 'retry_wait')))
            order by k.updated_at, k.id limit least(greatest(coalesce(p_limit, 50), 1), 200) loop
    if public.zella_billing_checkout_release(r.id, 'stale') = 'released' then n := n + 1; end if;
  end loop;
  return n;
end $$;

revoke all on function public.zella_billing_checkout_release(uuid, text) from public, anon, authenticated;
revoke all on function public.zella_billing_checkout_sweep_preparing(integer) from public, anon, authenticated;
grant execute on function public.zella_billing_checkout_release(uuid, text) to service_role;
grant execute on function public.zella_billing_checkout_sweep_preparing(integer) to service_role;

do $$
declare s text;
  made constant jsonb := '{"public.zella_billing_checkout_release(uuid,text)": "7ce2d98febf965594b23f6abed49c7f4",
                           "public.zella_billing_checkout_sweep_preparing(integer)": "1852fad224dd15e5780caeeada6d2c59"}';
begin
  for s in select jsonb_object_keys(made) loop
    if md5(pg_get_functiondef(s::regprocedure)) <> made ->> s then raise exception 'PATCH_FAILED: % is not this file''s version (md5 %)', s, md5(pg_get_functiondef(s::regprocedure)); end if;
  end loop;
end $$;
commit;
