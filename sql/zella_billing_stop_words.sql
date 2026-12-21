-- Zella Voice: billing steps and words follow "everything stops at once" (owner decisions D-63, D-123, D-136 and D-142
-- of 4 and 5 Dec 2026; docs/PAYMENTS_ARCHITECTURE.md A17 G-05 and G-07; rules NN-11, BIL-6, ARC-7, UX-1).
-- Purpose:
--   1. zella_billing_nonpayment_sweep (sql/zella_stripe_renewals.sql's version, archived first): the 5-day pause
--      (past_due -> paused_nonpayment after billing_rules.pause_after_days) is retired. Service stops at the first
--      failed plan payment through the one check (zella_payment_stop, #671 to #691), so a past due subscription simply
--      stays past due until it is paid. The 30-day alert for a person stays (past due, or an older paused one);
--      nothing is cancelled or deleted. The answer keeps its shape ({paused: 0, alerted}). pause_after_days is no
--      longer read here (the setting itself is not changed).
--   2. zella_billing_email_subscription_trg (sql/zella_billing_email_fixes.sql's version, archived first): D5 ("Your
--      service is paused", 5 days after) is retired, as there is no such moment any more; D1 says service stopped. D6
--      and A2 unchanged. A D5 already queued (pending, or claimed, however recently) is held with error RETIRED:D5, so the
--      worker never sends it, and a D5 copy already in the platform outbox (queued or sending) is held with its earlier
--      status kept in last_error (CodeAnt on #699). Any earlier error is kept inside the marker after a "|"
--      ("RETIRED:D5|<error>", "RETIRED:D5 was sending|<error>") so the rollback restores it exactly (DB-4). A copy
--      held from "sending" may already have reached the provider before this file ran (ARC-4): held means we never
--      send it again, not that it was not sent (NN-11). zella_admin_platform_email_release (sql/zella_platform_email_actions.sql,
--      applied; archived first, one exact text change) refuses a held D5 with RETIRED_EMAIL, so a messaging admin can't
--      put it back in the queue (CodeAnt on #699).
--   3. zella_stripe_payment_problem (email fixes' version, archived first): the owner's in-app notice no longer says "so
--      your receptionist is not paused" or "Your service stays on meanwhile". It says service is stopped until the bill
--      is paid (or the payment confirmed) only while the one check really enforces the stop (payment_stop_live on;
--      never claimed while it is a dry run or not installed); "We will try your card again" only with automatic payment
--      on (Stripe retries, D-136; read from the invoice's own collection method, else from the subscription row only when it
--      is the invoice's own subscription, never a replacement's: CodeAnt on #699) and a retry Stripe has scheduled (next_payment_attempt); otherwise "Pay the bill in Settings, Billing". D1 and D2, queued by the same change,
--      get the fact stopped (true or false) so the email says the same (_shared/businessEmails.js), autoPayOn from the
--      same subscription row (no retry date with auto pay off, D-136), and callsForwarded: true only when the call gate
--      (zella_call_gate, when installed) answers 'forward' for the business (D-76, D-126, G-37). "Stopped" means the
--      one check reports an actual stop (stopped) that is enforced (enforced), never the switch alone; D2 says it too.
--      When the gate forwards, D1 and D2 also get fallbackPhone: the number the gate forwards to, so the email can say
--      where calls go (CodeAnt on #699).
--      The stop words (and stopped: true in D1 and D2) come only with the subscription's own plan bill for its current or
--      next period: paying another invoice (an extra line's proration, an older period's) doesn't end the stop, so it
--      never says it does (CodeAnt thread on #699).
-- The notice for automatic payment off at the renewal date (renewal_unpaid, D-137) is the payment stop notice of #691
-- (one notice per stop); no D1 is added for it.
-- Who can do what after it: unchanged; server only (create or replace keeps the grants).
-- Dependencies: sql/zella_billing_email_fixes.sql (billing chain step 1); sql/zella_stripe_renewals.sql and
-- sql/zella_platform_email_actions.sql (live).
-- Version guard (DB-3): each function is the version above (archived first) or this file's, otherwise VERSION_MISMATCH
-- and nothing changes. Read committed only, under the billing chain lock. Safe to run twice.
-- Verify: tests/billing_stop_words/run.sh, _shared/billingEmails_test.ts.
-- Rollback: sql/rollback/zella_billing_stop_words_rollback.sql (exact: the 5-day step, D5 and the old notice return;
-- the D5s this file held, error RETIRED:D5, go back to pending with their earlier error; a claimed one comes back as
-- pending, which the worker claims the same way; the outbox copies go back to queued or sending with their earlier
-- last_error).
-- Rebuilt on production's state (20 Dec 2026, #699 v2): every file named above is applied (sql/MANIFEST). Production's
-- zella_billing_email_subscription_trg is zella_money_dates' version (b3a6976f..., the A2 trial end with its time and
-- zone), not the email fixes' one #699 was written against, so this file keeps production's A2 line exactly and only
-- retires D5; the other three functions are the versions #699 guarded (read only, 20 Dec 2026).
-- Turn the zella_billing_worker and zella_platform_emails jobs off before applying, and on again after (DEPLOY steps).
-- Needs the owner's approval before it is applied to production (NN-4).
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));   -- the billing chain lock (docs/admin/DEPLOY_ORDER.md)
-- CodeAnt P1 on #699 (6 Dec 12:16): a D5 the platform email sender claimed moments ago may be on its way to the provider,
-- outside the database, and holding its row below can't call that send back. So nothing changes while any D5 copy was
-- claimed in the last 10 minutes (the sender's run is far shorter): turn the zella_platform_emails job off first, then
-- apply once its last sends have finished (DEPLOY_ORDER). An older claim is held as before (it never reached the
-- provider, or it did and held only means it is never sent again, NN-11).
-- Backend review on #699 (P2): the check and the hold below must see the same outbox. platform_emails is locked first
-- (SHARE ROW EXCLUSIVE): it waits for a claim the sender has not committed yet, so the check then sees that claim, and
-- no new claim can start until this file commits (the claim's update waits; it then finds the D5s held). Only the
-- sender, the queue function and admin actions write platform_emails; the call path only reads it, which this lock
-- doesn't block. It waits 2 seconds at most (AI-12): then the file stops with "lock timeout", nothing changed.
set local lock_timeout = '2s';
lock table public.platform_emails in share row exclusive mode;
do $$ begin
  if exists (select 1 from public.platform_emails where code = 'D5' and status = 'sending' and claimed_at > now() - interval '10 minutes') then
    raise exception 'D5_IN_FLIGHT: a D5 email was claimed by the email sender in the last 10 minutes and may be on its way; turn the zella_platform_emails job off, wait for its sends to finish, then apply';
  end if;
end $$;
do $$
declare s text; d text;
  known constant jsonb := '{
    "public.zella_billing_nonpayment_sweep()": ["3c0ff3871fd640b0a5751034a1cc7473", "07c64fb3e43fe988346276e5890cc8e8"],
    "public.zella_billing_email_subscription_trg()": ["b3a6976ffb40c3187d3c763c5866f473", "65a458101f2d204a46a392e738a314cb"],
    "public.zella_stripe_payment_problem(billing_events,jsonb,text)": ["27fa5c9cc7756be6c83a823ddb5a1865", "ed60db8b41acccbc93bc7f29e5590b89"],
    "public.zella_admin_platform_email_release(uuid,text)": ["c0fe74e7fde7d1f56e97991dc7022b74", "14adb301abe8139b655aecccd26ef63f"]
  }';
begin
  for s in select jsonb_object_keys(known) loop
    if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing (apply sql/zella_billing_email_fixes.sql and sql/zella_platform_email_actions.sql first)', s; end if;
    d := pg_get_functiondef(s::regprocedure);
    if md5(d) = known -> s ->> 0 then
      insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_billing_stop_words', s, d, md5(d))
      on conflict (migration, signature) do nothing;
    elsif md5(d) <> known -> s ->> 1 then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for (apply sql/zella_billing_email_fixes.sql first)', s;
    end if;
  end loop;
end $$;

create or replace function public.zella_billing_nonpayment_sweep() returns jsonb
language plpgsql security definer set search_path = public as $$
declare s record; n_alert int := 0;
begin
  if not public.zella_payments_live() then return jsonb_build_object('paused', 0, 'alerted', 0, 'off', true); end if;
  /* zella_billing_stop_words (D-63, D-123, G-07): the 5-day pause (pause_after_days) is retired; service stops at the
     first failed payment through the one check (zella_payment_stop). 30 days unpaid still raises an alert for a
     person; nothing is cancelled or deleted here. */
  for s in select * from public.subscriptions where provider = 'stripe' and status in ('past_due', 'paused_nonpayment')
              and past_due_since < now() - interval '30 days' loop
    perform public.zella_platform_alert('billing_unpaid_30_days', 'Unpaid for 30 days: a person decides what happens next', null, 'urgent', s.business_id, 'billing_unpaid_30:' || s.id);
    n_alert := n_alert + 1;
  end loop;
  return jsonb_build_object('paused', 0, 'alerted', n_alert);
end $$;

create or replace function public.zella_billing_email_subscription_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.provider is distinct from 'stripe' or new.status is not distinct from old.status then return null; end if;
  /* zella_billing_stop_words: D5 ("paused 5 days after") is retired (D-63: service stops at the first failed payment,
     D1 says so) */
  if new.status = 'active' and old.status in ('past_due', 'paused_nonpayment', 'grace_period') then
    perform public.zella_billing_email(new.business_id, 'D6', new.id::text, to_char(coalesce(new.current_period_start, now()), 'YYYYMMDD'), '{}');
  elsif new.status = 'trial' and old.status = 'pending_payment' then
    perform public.zella_billing_email(new.business_id, 'A2', new.id::text, '1', jsonb_strip_nulls(jsonb_build_object('trialEnd', public.zella_when_words(new.trial_end_at, public.zella_subject_time_zone(new.business_id, null))   /* zella_money_dates: with the time and zone (a payment is attempted after it) */)));
  end if;
  return null;
end $$;

create or replace function public.zella_stripe_payment_problem(e public.billing_events, o jsonb, p_kind text) returns text
language plpgsql security definer set search_path = public as $$
declare b jsonb := public.zella_stripe_bind_invoice(o, false); v_on boolean; v_stopped boolean := false; v_own boolean := false; v_fwd boolean := false; v_gate jsonb; v_stop jsonb; v_num text; v_biz uuid := (b ->> 'business_id')::uuid; inv public.billing_invoices; s public.subscriptions;
  v_line_start timestamptz := (select max(to_timestamp((x #>> '{period,start}')::double precision)) from jsonb_array_elements(coalesce(o #> '{lines,data}', '[]'::jsonb)) x);
begin
  perform set_config('zella.invoice_problem', jsonb_build_object('invoice', o ->> 'id', 'kind', p_kind, 'retry', o ->> 'next_payment_attempt',
    'decline', coalesce(o #>> '{zella_last_payment_error,decline_code}', o #>> '{zella_last_payment_error,code}'))::text, true);
  if o ->> 'status' = 'paid' then return 'older'; end if;   -- fetched now: it was paid meanwhile
  inv := public.zella_stripe_invoice_upsert(v_biz, o, null);
  if inv.status = 'paid' then return 'older'; end if;
  update public.billing_invoices set status = case when status in ('draft', 'open') then 'payment_failed' else status end, updated_at = now() where id = inv.id;
  update public.billing_events set business_id = v_biz where id = e.id;
  select * into s from public.subscriptions where business_id = v_biz for update;
  -- only a failure of THIS subscription's current or next period changes service; an older invoice's failure is recorded
  -- only (a newer period is already paid)
  if b ->> 'link_kind' = 'subscription' and s.id is not null and s.status in ('active', 'trial', 'renewal_due') and o ->> 'billing_reason' in ('subscription_cycle', 'subscription_create')
     and s.external_subscription_id is not distinct from b ->> 'subscription'
     and (s.current_period_start is null or v_line_start is null or v_line_start > s.current_period_start) then
    update public.subscriptions set status = 'past_due', past_due_since = coalesce(past_due_since, now()), updated_at = now() where id = s.id;
  end if;
  /* zella_billing_stop_words (D-63, D-136, D-142; NN-11): the words say service is stopped only while the one check
     really enforces it, and that the card is tried again only with automatic payment on (Stripe retries then) */
  select * into s from public.subscriptions where business_id = v_biz;
  -- the invoice's own collection method when it names one; else this business's Stripe subscription row, only when it
  -- is the invoice's own subscription (Checkout's default is charge_automatically): an old invoice arriving after the
  -- business replaced its subscription never reads the replacement's setting (CodeAnt Major on #699). Otherwise it
  -- stays unknown (null): no retry is promised and D1/D2 carry no autoPayOn (CodeAnt on #699)
  v_on := case when coalesce(o ->> 'collection_method', '') <> '' then o ->> 'collection_method' <> 'send_invoice'
               when s.id is not null and s.provider = 'stripe' and coalesce(b ->> 'subscription', '') <> ''
                    and s.external_subscription_id is not distinct from b ->> 'subscription'
               then coalesce(s.metadata ->> 'collection_method', 'charge_automatically') <> 'send_invoice' end;
  -- the stop is the subscription's (zella_payment_stop), and paying ends it only when this invoice is the plan bill of
  -- the subscription's current or next period, the same test as the past_due step above without its status (CodeAnt
  -- thread on #699): another invoice (an extra line's proration, an older period's bill, another subscription's) says
  -- nothing about the stop, so it never promises that paying it turns service back on, and its D1/D2 carry stopped false
  v_own := coalesce(b ->> 'link_kind' = 'subscription' and s.id is not null and o ->> 'billing_reason' in ('subscription_cycle', 'subscription_create')
     and s.external_subscription_id is not distinct from b ->> 'subscription'
     and (s.current_period_start is null or v_line_start is null or v_line_start > s.current_period_start), false);
  if v_own and to_regprocedure('public.zella_payment_stop(uuid)') is not null then
    -- an actual stop that is enforced: both facts of the one check, never the switch alone (CodeAnt on #699), from one
    -- answer read once, so two reads can never combine into a stop no single answer reported (CodeAnt round 11)
    execute 'select public.zella_payment_stop($1)' into v_stop using v_biz;
    v_stopped := coalesce((v_stop ->> 'stopped')::boolean, false) and coalesce((v_stop ->> 'enforced')::boolean, false);
  end if;
  -- calls go to the business's own number only when the call gate forwards them (D-76, D-126, G-37): its own action,
  -- 'forward', which needs the number and call enforcement on; a number alone is not a forward (CodeAnt on #699)
  if v_stopped and to_regprocedure('public.zella_call_gate(uuid)') is not null then
    execute 'select public.zella_call_gate($1)' into v_gate using v_biz;
    v_fwd := coalesce(v_gate ->> 'action' = 'forward', false);
    -- the number the gate really forwards to, so D1/D2 can say where calls go (CodeAnt on #699, round 6); shown as the
    -- location emails show a phone number when that formatter is applied, else as the gate gives it
    if v_fwd and coalesce(v_gate ->> 'number', '') <> '' then
      v_num := v_gate ->> 'number';
      if to_regprocedure('public.zella_location_phone_text(text)') is not null then
        execute 'select public.zella_location_phone_text($1)' into v_num using v_num;
      end if;
    end if;
  end if;
  -- D1 and D2, queued by this invoice's change above in this transaction, carry the same fact
  -- (autoPayOn from the same row, so D1 never promises a retry with auto pay off, D-136)
  update public.billing_email_intents set data = (data - 'autoPayOn') || jsonb_strip_nulls(jsonb_build_object('stopped', coalesce(v_stopped, false),
                                                                             'callsForwarded', coalesce(v_fwd, false), 'autoPayOn', v_on,
                                                                             'fallbackPhone', v_num))
   where business_id = v_biz and code in ('D1', 'D2') and dedupe_key in ('email:D1:' || (o ->> 'id') || ':1', 'email:D2:' || (o ->> 'id') || ':1')
     and created_at = now();
  perform public.zella_notify_owners(v_biz, 'payment_failed',
    case p_kind when 'action' then 'Your bank needs you to confirm a payment' else 'Your payment did not go through' end,
    case when v_stopped then case p_kind when 'action' then 'Service is stopped until the payment is confirmed. ' else 'Service is stopped until the bill is paid. ' end else '' end
      || case when p_kind = 'action' then 'Open the payment link in Settings, Billing to confirm it with your bank.'
              -- a retry only when Stripe has one scheduled (its last retry leaves next_payment_attempt empty; CodeAnt on #699)
              when v_on is true and coalesce(o ->> 'next_payment_attempt', '') <> '' then 'We will try your card again over the next few days. You can pay now or update your card in Settings, Billing.'
              else 'Pay the bill in Settings, Billing.' end
      || case when v_stopped then ' Paying turns everything back on at once.' else '' end,
    'urgent', 'settings');
  return 'applied';
end $$;

-- A D5 queued before this file (pending, or claimed, however recently: a claim left by the worker's last run would be
-- reclaimed once it ages and sent; CodeAnt round 13 on #699) is held as retired, so the worker never sends the old
-- "service is paused" words (CodeAnt on #699). Marked RETIRED:D5 so the rollback puts back exactly these rows.
-- Any earlier error stays inside the marker, after a "|", so the rollback restores it exactly (DB-4).
update public.billing_email_intents set status = 'held', error = 'RETIRED:D5' || coalesce('|' || error, ''), claimed_at = null
 where code = 'D5' and status in ('pending', 'claimed');   -- applied while the billing worker job is off (DEPLOY_ORDER)
-- A D5 copy already handed to the platform outbox (queued, or sending) is held too, its earlier status and error kept
-- in the marker so the rollback restores them exactly; sent ones are history and stay (CodeAnt on #699). A "sending"
-- copy may already have reached the provider (ARC-4): held only means it is never sent again (NN-11).
update public.platform_emails set status = 'held', last_error = 'RETIRED:D5 was ' || status || coalesce('|' || last_error, '')
 where code = 'D5' and status in ('queued', 'sending');

-- A held D5 is never released back to the queue: zella_admin_platform_email_release (sql/zella_platform_email_actions.sql,
-- applied; archived above) refuses it with RETIRED_EMAIL, so a messaging admin can't send the old "service is paused"
-- words (CodeAnt on #699). Discarding it stays allowed. One exact text change; the result is checked.
do $x$
declare d text;
  o0 constant text := $q$  if e.status <> 'held' then raise exception 'NOT_HELD'; end if;
  -- back to the queue as new$q$;
  n0 constant text := $q$  if e.status <> 'held' then raise exception 'NOT_HELD'; end if;
  -- zella_billing_stop_words (D-63, G-07): D5 is retired; a held D5 is never sent again (CodeAnt on #699)
  if e.code = 'D5' then raise exception 'RETIRED_EMAIL'; end if;
  -- back to the queue as new$q$;
begin
  d := pg_get_functiondef('public.zella_admin_platform_email_release(uuid,text)'::regprocedure);
  if md5(d) = '14adb301abe8139b655aecccd26ef63f' then return; end if;
  if (length(d) - length(replace(d, o0, ''))) / length(o0) <> 1 then
    raise exception 'VERSION_MISMATCH: public.zella_admin_platform_email_release(uuid,text) has no single anchor';
  end if;
  execute replace(d, o0, n0);
  if md5(pg_get_functiondef('public.zella_admin_platform_email_release(uuid,text)'::regprocedure)) <> '14adb301abe8139b655aecccd26ef63f' then
    raise exception 'VERSION_MISMATCH: public.zella_admin_platform_email_release(uuid,text) did not come out as this file''s version';
  end if;
end $x$;
-- after: each function is exactly this file's version (rebuild on production's state, 20 Dec 2026)
do $$
declare s text;
  mine constant jsonb := '{
    "public.zella_billing_nonpayment_sweep()": "07c64fb3e43fe988346276e5890cc8e8",
    "public.zella_billing_email_subscription_trg()": "65a458101f2d204a46a392e738a314cb",
    "public.zella_stripe_payment_problem(billing_events,jsonb,text)": "ed60db8b41acccbc93bc7f29e5590b89",
    "public.zella_admin_platform_email_release(uuid,text)": "14adb301abe8139b655aecccd26ef63f"
  }';
begin
  for s in select jsonb_object_keys(mine) loop
    if md5(pg_get_functiondef(s::regprocedure)) <> mine ->> s then
      raise exception 'VERSION_MISMATCH: % did not come out as this file''s version', s;
    end if;
  end loop;
end $$;
commit;
