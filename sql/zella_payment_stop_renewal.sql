-- Zella Voice: the payment stop on the renewal date with automatic payment off (owner decisions D-137, D-136 and D-142
-- of 5 Dec 2026; docs/PAYMENTS_ARCHITECTURE.md A8, A17 G-01 and G-04; rules ARC-7, NN-6, NN-11, BIL-6, UX-1).
-- Purpose: with automatic payment off, Stripe issues the renewal invoice and keeps the subscription active until its
-- due date, so service kept running for days on an unpaid bill. The owner decided service stops ON the renewal date
-- while the new plan bill is unpaid, and is back on the moment it's paid (D-137, D-136). This file adds that to the one
-- check, so every part of the stop (calls, automations, writes, the banner and the notice) follows it:
--   1. zella_payment_stop(business) (R12a's version, archived first): also stopped, reason renewal_unpaid, since the
--      renewal moment, when the subscription is Stripe's, active or renewal_due, with automatic payment off
--      (metadata collection_method send_invoice, as Stripe reported it), not cancelling at period end, and now() is at
--      or past current_period_end. In our Stripe path only a PAID plan bill moves current_period_end (the Checkout grant
--      and the renewal grant, sql/zella_stripe_checkout.sql and sql/zella_stripe_renewals.sql), so the renewal moment
--      passing means the new plan bill is unpaid, whenever Stripe's invoice events arrive. Paying moves the period and
--      ends the stop at once. Automatic payment on is unchanged: it stops only when the charge fails (past_due, D-142).
--      When Stripe later marks that unpaid renewal bill past due (past_due or paused_nonpayment), it is the same stop:
--      reason renewal_unpaid, since the renewal moment, so no second notice says a payment failed (NN-11). A bill past
--      due inside the period (the renewal moment not reached) stays past_due, and so does one cancelling at period end
--      (CodeAnt on #691). A still-unpaid grace_period subscription (the old daily zella_apply_payment_policy job's step
--      after 7 days past due) is the past_due stop, as in R12a (CodeAnt on #671), and the notice job finds it.
--      Automatic payment turned back ON after the renewal moment never lifts it (D-153): Stripe doesn't charge the
--      renewal bill it already issued, so the stop holds until that bill is paid. This is read from the owner's audited
--      change (billing.autopay_changed, on, at or after current_period_end; zella_owner_autopay_set is the only path
--      that turns it on). Turned on before the renewal moment it is the charge window (D-142). Charging the open bill
--      at once when auto pay is turned back on (D-153, G-28) is its own pull request.
--      A trial, a dispute (suspended_dispute), a non-Stripe subscription or a mode Stripe hasn't reported (Checkout
--      charges automatically) is not stopped by this rule. The 7-day early bill (D-138, G-03) is not built yet: when it
--      is, its file extends this check so a business whose early bill for the next period is paid is not stopped in
--      the gap before Stripe's $0 renewal invoice is paid.
--   2. payment_stop_events.reason accepts renewal_unpaid.
--   3. zella_payment_stop_notify_due (R12e's version, archived first): also looks at Stripe subscriptions with
--      automatic payment off whose renewal moment passed (the one check still decides), keyed on that moment, and
--      (and, D-153, those with auto pay turned back on after it: subscriptions_payment_stop_autopay_idx) and
--      the words say the plan bill is unpaid and service stopped on the renewal date, never that a payment failed
--      (NN-11). It reads each start the way the one check gives it and skips rows the check rejects (cancelling at
--      period end), so they can't fill its batch. subscriptions_payment_stop_renewal_idx is the index it reads (DB-15).
--   4. zella_payment_stop_state (R12d's version, archived first) also answers renewal_unpaid as the reason while
--      paused (past_due and paused_nonpayment as R12d), to the business's owners and admins only (D-152).
-- Who can do what after it: unchanged. zella_payment_stop and the job are server only (SEC-7); zella_payment_stop_state
-- stays for the business's active members and Zella Voice admins (TEN-3).
-- Dependencies: sql/zella_payment_stop.sql (R12a), sql/zella_payment_stop_automations.sql (R12d) and
-- sql/zella_payment_stop_notice.sql (R12e), built, not applied; and sql/zella_stripe_owner_pay.sql (the billing chain),
-- whose customer.subscription.updated handler is the only writer of the subscription's collection_method, which this
-- file reads. With an older handler auto pay off would never be recorded, so it would never stop: the file refuses
-- (VERSION_MISMATCH) unless the handler is exactly owner-pay's or extra_line_money_rules' version, both of which write
-- it (CodeAnt on #691). Version guard (DB-3): each function is exactly the
-- version those files make (archived first) or this file's, otherwise VERSION_MISMATCH and nothing changes; an
-- archived copy already there must be the live original, and this file's version needs its archived original, whole
-- (CodeAnt on #691), otherwise VERSION_MISMATCH. Read
-- committed only, under the zella_schema_change lock and then the zella_billing_chain lock. Safe to run twice. Gives up
-- after a 2 second wait for payment_stop_events or subscriptions (lock_timeout, AI-12), changing nothing.
-- Verify: tests/payment_stop_renewal/run.sh. Rollback: sql/rollback/zella_payment_stop_renewal_rollback.sql (exact; it
-- goes before R12e's, R12d's and R12a's rollbacks, which refuse while this file is applied).
-- Needs the owner's approval before it is applied to production (NN-4); payment_stop_live stays off (D-125).
begin;
do $$ begin   -- read committed only: a statement after the locks below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));
do $$
declare s text; d text; a_txt text; a_md5 text; v_have boolean;
  known constant jsonb := '{
    "public.zella_payment_stop(uuid)": ["adab91fd1a350efda09b86933f21437d", "699b943a413a4783e8f48f276e889137"],
    "public.zella_payment_stop_notify_due(integer)": ["b87469d5717dcb1d1265743fb8e05b95", "58caf63d258fa7e1e82cfab78257e709"],
    "public.zella_payment_stop_state(uuid)": ["c4312b3fd449bd6b1407155d0d26083d", "d43eab2108ce50d0392b5a57dc09478d"]
  }';
begin
  if to_regclass('public.payment_stop_events') is null or to_regclass('public.zella_function_archive') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_payment_stop.sql, sql/zella_payment_stop_automations.sql and sql/zella_payment_stop_notice.sql first';
  end if;
  -- the one writer of collection_method (CodeAnt on #691): Stripe's customer.subscription.updated handler, exactly as
  -- sql/zella_stripe_owner_pay.sql (9042c946...) or sql/zella_extra_line_money_rules.sql (e6430626...) makes it, both
  -- of which write it to the subscription's metadata. Any other version fails closed, even one that mentions it
  -- (CodeAnt round 2 on #691); a later file that changes the handler adds its md5 here.
  if to_regprocedure('public.zella_stripe_on_customer_subscription_updated(billing_events,jsonb)') is null
     or md5(pg_get_functiondef('public.zella_stripe_on_customer_subscription_updated(billing_events,jsonb)'::regprocedure))
        not in ('9042c946437586ef1d83865854cb3221', 'e64306267ea6a37c57961973e2575d95') then
    raise exception 'VERSION_MISMATCH: apply sql/zella_stripe_owner_pay.sql first (its customer.subscription.updated handler records collection_method, which this file reads)';
  end if;
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is null then
      raise exception 'VERSION_MISMATCH: % is missing (apply the payment stop files R12a, R12d and R12e first)', s;
    end if;
    d := pg_get_functiondef(s::regprocedure);
    -- the archived original the rollback restores (CodeAnt on #691, as R12d and the sends file): a row already there
    -- must be the live original, and on a re-run this file's version needs its original, whole (stored md5 and the md5
    -- of its text both the version it was made from); otherwise VERSION_MISMATCH, never ON CONFLICT DO NOTHING over it
    select md5(a.definition), a.definition_md5 into a_txt, a_md5 from public.zella_function_archive a
     where a.migration = 'zella_payment_stop_renewal' and a.signature = s;
    v_have := found;
    if md5(d) = known -> s ->> 0 then
      if v_have and (a_txt is distinct from md5(d) or a_md5 is distinct from md5(d)) then
        raise exception 'VERSION_MISMATCH: an archive row of % is already there and is not its live version (stored md5 %, text md5 %). Ask the owner before clearing it (migration zella_payment_stop_renewal)', s, a_md5, a_txt;
      end if;
      if not v_have then
        insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_payment_stop_renewal', s, d, md5(d));
      end if;
    elsif md5(d) = known -> s ->> 1 then
      if not v_have or a_txt is distinct from known -> s ->> 0 or a_md5 is distinct from known -> s ->> 0 then
        raise exception 'VERSION_MISMATCH: % is this file''s version, but its archived original is missing or not the version it was made from (stored md5 %, text md5 %), so the rollback could not put it back. Ask the owner before changing the archive row (migration zella_payment_stop_renewal)', s, a_md5, a_txt;
      end if;
    else
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for', s;
    end if;
  end loop;
end $$;

-- AI-12 (CodeAnt on #691): every DDL below waits 2 seconds at most for its table, then the file stops with "lock timeout"
-- and its whole transaction rolls back, nothing changed; it gives up harmlessly when calls are busy, so run it again when
-- they are quiet. The ALTER takes ACCESS EXCLUSIVE on payment_stop_events, which calls to a stopped business write; each
-- CREATE INDEX takes SHARE on subscriptions, which blocks its writes (Stripe's webhooks) while it waits or builds, and
-- queued it would hold up every later write. CREATE INDEX CONCURRENTLY can't run inside a transaction, and this file is
-- one (QA-5), so the timeout is what bounds the wait. Set after the advisory locks, so waiting for another schema change
-- is unchanged.
set local lock_timeout = '2s';

-- 2. the record takes the new reason (wider check; kept by the rollback while a record uses it)
alter table public.payment_stop_events drop constraint if exists payment_stop_events_reason_check;
alter table public.payment_stop_events add constraint payment_stop_events_reason_check
  check (reason in ('past_due', 'paused_nonpayment', 'renewal_unpaid'));

-- 1. the one check (D-123, D-137, D-142)
create or replace function public.zella_payment_stop(p_business uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare s public.subscriptions; v_reason text; v_since timestamptz; v_renewal boolean;
begin
  select * into s from public.subscriptions x where x.business_id = p_business;
  /* zella_payment_stop_renewal (D-137): automatic payment off and the renewal moment passed with the new plan bill
     unpaid; only a paid plan bill moves current_period_end. G-03 (the 7-day early bill, D-138) extends this so a paid
     early bill for the period starting at current_period_end is not stopped. */
  v_renewal := coalesce(s.provider = 'stripe'
        -- cancelling at period end is never a renewal stop, also once Stripe marks it past due (CodeAnt on #691)
        and not coalesce((s.metadata ->> 'cancel_at_period_end')::boolean, false)
        and (s.metadata ->> 'collection_method' = 'send_invoice'
             -- D-153: the owner turning automatic payment back on after the renewal moment never lifts the stop by
             -- itself. Stripe doesn't charge the renewal bill already issued, so it stays stopped until that bill is paid
             -- (which moves the period). Turned on before the renewal moment it is the charge window (D-142).
             or (s.metadata ->> 'collection_method' = 'charge_automatically'
                 and exists (select 1 from public.audit_logs a where a.entity_type = 'subscription' and a.entity_id = s.id
                               and a.business_id = p_business and a.action = 'billing.autopay_changed'
                               and coalesce((a.new_data ->> 'autopay')::boolean, false) and a.created_at >= s.current_period_end)))
        and s.current_period_end is not null and now() >= s.current_period_end, false);
  -- grace_period: the old daily policy job's step after 7 days past due, still unpaid: the past_due stop (CodeAnt on #671)
  if s.status in ('past_due', 'paused_nonpayment', 'grace_period') then
    v_reason := case when s.status = 'grace_period' then 'past_due' else s.status end; v_since := coalesce(s.past_due_since, s.status_changed_at);
    -- Stripe marking that unpaid renewal bill past due later is the same stop, so it keeps its reason and start (never
    -- a second, "payment failed" notice, NN-11)
    if v_renewal then v_reason := 'renewal_unpaid'; v_since := s.current_period_end; end if;
  elsif v_renewal and s.status in ('active', 'renewal_due') and not coalesce((s.metadata ->> 'cancel_at_period_end')::boolean, false) then
    v_reason := 'renewal_unpaid'; v_since := s.current_period_end;
  end if;
  return jsonb_build_object(
    'stopped', v_reason is not null,
    -- the switch: on only when set to true; missing or anything else is off (a dry run, D-125)
    'enforced', v_reason is not null and coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'payment_stop_live'), false),
    'reason', v_reason,
    'since', v_since);
end $$;

-- 3. the notice job (each index under the 2 second lock_timeout set above: it gives up rather than queue behind writes)
create index if not exists subscriptions_payment_stop_renewal_idx on public.subscriptions (current_period_end)
  where provider = 'stripe' and status in ('active', 'renewal_due') and (metadata ->> 'collection_method') = 'send_invoice';
-- D-153: the job's third branch reads only auto pay on subscriptions past their period end (Stripe's charge window or
-- turned back on while paused), a short range of this index (DB-15)
create index if not exists subscriptions_payment_stop_autopay_idx on public.subscriptions (current_period_end)
  where provider = 'stripe' and status in ('active', 'renewal_due') and (metadata ->> 'collection_method') = 'charge_automatically';

create or replace function public.zella_payment_stop_notify_due(p_limit integer default 50) returns integer
language plpgsql security definer set search_path = public as $$
declare
  r record; v jsonb; v_mode text; v_since timestamptz; v_done boolean; m record; v_told integer; n integer := 0; v_renewal boolean;
  -- the switch, read once for choosing candidates; each business is then decided by the one check
  v_live boolean := coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'payment_stop_live'), false);
begin
  for r in select c.business_id from (
             -- the start as the one check gives it (an unpaid renewal with auto pay off keeps the renewal moment)
             select s.business_id, case when s.provider = 'stripe' and s.current_period_end is not null and now() >= s.current_period_end
                                             and not coalesce((s.metadata ->> 'cancel_at_period_end')::boolean, false)
                                             and (s.metadata ->> 'collection_method' = 'send_invoice'
                                                  or (s.metadata ->> 'collection_method' = 'charge_automatically'
                                                      and exists (select 1 from public.audit_logs a where a.entity_type = 'subscription' and a.entity_id = s.id
                                                                    and a.business_id = s.business_id and a.action = 'billing.autopay_changed'
                                                                    and coalesce((a.new_data ->> 'autopay')::boolean, false) and a.created_at >= s.current_period_end)))
                                        then s.current_period_end else coalesce(s.past_due_since, s.status_changed_at) end as since
               from public.subscriptions s
              where s.status in ('past_due', 'paused_nonpayment', 'grace_period')   -- grace_period: still unpaid
             union all   -- zella_payment_stop_renewal: automatic payment off, the renewal moment passed (D-137)
             select s.business_id, s.current_period_end from public.subscriptions s
              where s.provider = 'stripe' and s.status in ('active', 'renewal_due') and (s.metadata ->> 'collection_method') = 'send_invoice'
                and not coalesce((s.metadata ->> 'cancel_at_period_end')::boolean, false)   -- the check rejects these
                and s.current_period_end <= now()
             union all   -- D-153: automatic payment turned back on after the renewal moment, the renewal still unpaid
             select s.business_id, s.current_period_end from public.subscriptions s
              where s.provider = 'stripe' and s.status in ('active', 'renewal_due') and (s.metadata ->> 'collection_method') = 'charge_automatically'
                and not coalesce((s.metadata ->> 'cancel_at_period_end')::boolean, false)
                and s.current_period_end <= now()
                and exists (select 1 from public.audit_logs a where a.entity_type = 'subscription' and a.entity_id = s.id
                              and a.business_id = s.business_id and a.action = 'billing.autopay_changed'
                              and coalesce((a.new_data ->> 'autopay')::boolean, false) and a.created_at >= s.current_period_end)) c
            where not exists (select 1 from public.payment_stop_notices x
                               where x.business_id = c.business_id and x.stop_since = c.since
                                 and x.mode = case when v_live then 'sent' else 'dry_run' end)
            order by c.since, c.business_id
            limit greatest(1, least(coalesce(p_limit, 50), 200)) loop
    v := public.zella_payment_stop(r.business_id);
    continue when not coalesce((v ->> 'stopped')::boolean, false) or v ->> 'since' is null;
    v_mode := case when (v ->> 'enforced')::boolean then 'sent' else 'dry_run' end;
    v_since := (v ->> 'since')::timestamptz;
    v_renewal := v ->> 'reason' = 'renewal_unpaid';
    insert into public.payment_stop_notices (business_id, stop_since, mode) values (r.business_id, v_since, v_mode)
      on conflict do nothing returning true into v_done;
    continue when v_done is null;   -- already recorded (another run): never told twice (AUT-3)
    n := n + 1;
    if v_mode = 'sent' then
      v_told := 0;
      for m in select bm.user_id, bm.role from public.business_members bm
                where bm.business_id = r.business_id and bm.status = 'active' and bm.role in ('owner', 'admin') loop
        -- one row per person: in the app, and the existing urgent email and text alerts (no amounts or personal data);
        -- an unpaid renewal bill never says a payment failed (NN-11)
        perform public.zella_notify(r.business_id, 'payment_stopped',
          case when v_renewal then 'Your plan bill is unpaid. Calls are being forwarded to your own phone.'
               else 'Your plan payment failed. Calls are being forwarded to your own phone.' end,
          case when v_renewal then 'Your AI receptionist stopped answering on your renewal date and automations are paused until the bill is paid. '
               else 'Your AI receptionist has stopped answering and automations are paused until the payment is made. ' end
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

-- 4. the state members read, with the reason
create or replace function public.zella_payment_stop_state(p_business uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v jsonb;
begin
  if auth.uid() is null or not (public.zella_is_member(p_business)
       or exists (select 1 from public.platform_admins pa where pa.user_id = auth.uid() and pa.is_active)) then
    raise exception 'NOT_ALLOWED';
  end if;
  v := public.zella_payment_stop(p_business);
  return jsonb_build_object('paused', coalesce((v ->> 'enforced')::boolean, false),
                            'since', case when (v ->> 'enforced')::boolean then v -> 'since' end,
                            -- zella_payment_stop_renewal: renewal_unpaid, past_due or paused_nonpayment, while paused; billing
                            -- information, so only the business's owners and admins and Zella Voice admins get it (D-152)
                            'reason', case when (v ->> 'enforced')::boolean
                                            and (exists (select 1 from public.business_members m where m.business_id = p_business
                                                           and m.user_id = auth.uid() and m.status = 'active' and m.role in ('owner', 'admin'))
                                                 or exists (select 1 from public.platform_admins pa where pa.user_id = auth.uid() and pa.is_active))
                                       then v -> 'reason' end);
end $$;
commit;
