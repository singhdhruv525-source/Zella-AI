-- Zella Voice: billing email fixes (email review of 2 Dec 2026, section 3) and the missing billing emails it found.
-- sql/zella_stripe_emails.sql and sql/zella_stripe_usage_emails.sql are applied and not edited (DB-7): the functions
-- below replace theirs here, each archived first.
-- Purpose:
--   1. The card (NN-9: brand and last 4 digits only, from what Stripe sent with the subscription; kept by
--      zella_stripe_on_customer_subscription_updated in sql/zella_location_number_billing.sql). Every billing email gets
--      hasCard, and card (the last 4 digits) with cardBrand only when one is known; the catalogue has a no card wording. Before
--      this, A2, A3, B1, C1, C3, D1 and F3 were always held (no card fact). hasFallback likewise: D5 has a wording for
--      a business with no fallback number ("callers hear a short message") instead of being held.
--   2. Dates on the business's own clock (AA21), American style ("Feb 1, 2027", AA27; zella_business_time_text): invoice
--      period and date, trial end, renewal date, pack date, retry date. No zone known: the date is left out and the
--      strict renderer holds the email for a person (never UTC).
--   3. True words (NN-11): D1 gives the bank's reason (Stripe's decline code in plain words, else "Your bank didn't
--      say why.") and the retry date only when Stripe set one; an unfinished bank check sends D2 instead; F2 follows the
--      owner's choice at 100% (pay as you go, stop, or auto reload); F3 names the pack's own unit (minutes, texts or
--      emails) and says when Zella Voice added it. The A1 wording is a catalogue change only (no attachment claim).
--      zella_stripe_payment_problem (replaced) passes the invoice's reason to the email trigger for this transaction.
--   4. New: D8 and D9 (the business is suspended for an overdue payment, and active again), E14 (Zella Voice saved a
--      new version of a paying business's plan: price and allowances before and after, and from when), E15 (a discount
--      on the plan fee), P16 (a number order for the business was declined or cancelled; P11 promises a follow up).
-- Not built here (reported): the read only stage after 3 days unpaid does not exist in the code (BIL-6 goes past due
-- then paused), so no email can truthfully say it; coupons do not exist.
-- Dependencies: sql/zella_stripe_emails.sql, sql/zella_stripe_usage_emails.sql, sql/zella_stripe_renewals.sql (live);
-- sql/zella_location_number_billing.sql and sql/zella_email_intents_one_queue.sql (built, not applied).
-- Version guard (DB-3): each replaced function must be the version this file was written against (archived first) or
-- this file's; new functions absent or this file's. Safe to run twice (DB-2).
-- Verify: tests/billing_email_fixes/run.sh, _shared/billingEmails_test.ts, web/tests/businessEmails.test.mjs.
-- Rollback: sql/rollback/zella_billing_email_fixes_rollback.sql (exact). Needs the owner's approval (NN-4).
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));   -- the billing chain lock: one apply or rollback of the chain at a time (docs/admin/DEPLOY_ORDER.md)
-- businesses carries the voice and call path: wait at most 2 seconds for a lock on it, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';

do $$
declare s text; d text;
  known constant jsonb := '{
    "public.zella_billing_email_common(uuid)": ["b6f8560d7cf2999a3379d966dceb7a02", "6ce5944587f224dfceefb5b3e9406e7c"],
    "public.zella_billing_email_invoice_trg()": ["cc75a8987f19e2ae96c066395b79af45", "99a227f5a5d3ccdb061917bc2e52e4d9"],
    "public.zella_billing_email_subscription_trg()": ["6129b20726a9fa4e7a24940582a5943b", "8130723234b64a042764106d636eb830"],
    "public.zella_billing_email_pack_trg()": ["160bccec10e7dd48cdd6997409cb7f38", "18ab24fcfc544512f4446e9fdf1cb0a4"],
    "public.zella_billing_email_sweep()": ["262f5799f88c3da0aa51004a712431ae", "d980316c154ef2eddb9351ce2d02b222"],
    "public.zella_billing_usage_email_trg()": ["d7655706d1a394d07f654b5f3c1f7333", "e7b79085e5a2c83f7079b4b31757cc0e"],
    "public.zella_stripe_payment_problem(billing_events,jsonb,text)": ["6efab25581c8aef537953a460a763f4d", "27fa5c9cc7756be6c83a823ddb5a1865"]
  }';
  owned constant jsonb := '{
    "public.zella_billing_card(uuid)": "1ebed3586c6d3a65bdb8f558210bee02",
    "public.zella_billing_email_business_trg()": "f26af68a5a5ae3a7ed49414dada2910c",
    "public.zella_billing_email_discount_trg()": "4f162e34b35a2bd7641ab6a9f120af09",
    "public.zella_billing_email_plan_trg()": "6c92eba6ae004e758ea86144a35c99a2",
    "public.zella_decline_words(text)": "4f60c3f418b20c338771b07d71a14ba5",
    "public.zella_location_email_order_declined_trg()": "aeb339ec903961fd0584c06998f52abe"
  }';
begin
  if to_regprocedure('public.zella_business_time_text(uuid,timestamp with time zone,boolean)') is null
     or not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'billing_email_intents' and column_name = 'people') then
    raise exception 'VERSION_MISMATCH: apply sql/zella_location_number_billing.sql and sql/zella_email_intents_one_queue.sql first';
  end if;
  for s in select jsonb_object_keys(known) loop
    d := pg_get_functiondef(s::regprocedure);
    if md5(d) = known -> s ->> 0 then
      insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_billing_email_fixes', s, d, md5(d))
      on conflict (migration, signature) do nothing;
    elsif md5(d) <> known -> s ->> 1 then raise exception 'VERSION_MISMATCH: % is not a version this file was written for', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'VERSION_MISMATCH: % is not the version this file makes', s;
    end if;
  end loop;
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 1. The facts every billing email may use: the business, the plan, the card (brand and last 4) and the fallback
--    number, each with a flag saying whether it is known
-- ---------------------------------------------------------------------------------------------------------------
-- The saved card in one place (NN-9: brand and last 4 digits only, as Stripe sent them), for the emails, the business
-- owner's confirm card and the admin view; words "Visa ending 4242", or "No card on file".
create or replace function public.zella_billing_card(p_business_id uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select case when s.metadata ->> 'card_last4' ~ '^[0-9]{4}$' then
      jsonb_build_object('has_card', true, 'last4', s.metadata ->> 'card_last4',
        'brand', case lower(s.metadata ->> 'card_brand') when 'amex' then 'American Express' when 'mastercard' then 'Mastercard'
                   when 'visa' then 'Visa' when 'discover' then 'Discover' else 'Card' end)
      || jsonb_build_object('words', case lower(s.metadata ->> 'card_brand') when 'amex' then 'American Express' when 'mastercard' then 'Mastercard'
                   when 'visa' then 'Visa' when 'discover' then 'Discover' else 'Card' end || ' ending ' || (s.metadata ->> 'card_last4'))
    else jsonb_build_object('has_card', false, 'words', 'No card on file') end
    from (select 1) one left join public.subscriptions s on s.business_id = p_business_id and s.provider = 'stripe';
$$;

create or replace function public.zella_billing_email_common(p_business_id uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_strip_nulls(jsonb_build_object('business', b.name, 'plan', initcap(p.tier),
    'card', c ->> 'last4', 'cardBrand', c ->> 'brand', 'fallbackPhone', f.n))
    || jsonb_build_object('hasCard', (c ->> 'has_card')::boolean, 'hasFallback', f.n is not null)
    from public.businesses b left join lateral (select * from public.business_plans x where x.business_id = b.id order by x.version desc limit 1) p on true
    cross join lateral (select public.zella_billing_card(b.id) c) k
    left join lateral (select nullif(cfg.escalation_rules ->> 'fallback_number', '') as n from public.ai_agents ag join public.ai_agent_configs cfg on cfg.agent_id = ag.id
                        where ag.business_id = b.id and ag.is_default limit 1) f on true
   where b.id = p_business_id;
$$;

-- Stripe's decline code in plain words; anything else: the bank didn't say why (NN-11: never a guess)
create or replace function public.zella_decline_words(p_code text) returns text
language sql immutable set search_path = '' as $$
  select case p_code
    when 'insufficient_funds' then 'Your bank said there was not enough money available.'
    when 'expired_card' then 'The card has expired.'
    when 'incorrect_cvc' then 'The card''s security code did not match.'
    when 'invalid_cvc' then 'The card''s security code did not match.'
    when 'card_velocity_exceeded' then 'The card reached its spending limit.'
    when 'withdrawal_count_limit_exceeded' then 'The card reached its spending limit.'
    when 'authentication_required' then 'Your bank asked you to confirm the payment.'
    when 'processing_error' then 'Your bank had a problem processing the payment.'
    else 'Your bank didn''t say why.' end;
$$;

-- zella_stripe_payment_problem, replaced (archived first): the same handling, after leaving the invoice's reason
-- (decline code, kind, Stripe's next try) for the email trigger in this transaction only.
create or replace function public.zella_stripe_payment_problem(e public.billing_events, o jsonb, p_kind text) returns text
language plpgsql security definer set search_path = public as $$
declare b jsonb := public.zella_stripe_bind_invoice(o, false); v_biz uuid := (b ->> 'business_id')::uuid; inv public.billing_invoices; s public.subscriptions;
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
  perform public.zella_notify_owners(v_biz, 'payment_failed',
    case p_kind when 'action' then 'Your bank needs you to confirm a payment' else 'Your payment did not go through' end,
    case p_kind when 'action' then 'Open the payment link in Settings, Billing to confirm it with your bank. Your service stays on meanwhile.'
                else 'We will try your card again over the next few days. Please update your card in Settings, Billing so your receptionist is not paused.' end,
    'urgent', 'settings');
  return 'applied';
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 2. The triggers, with dates on the business's own clock
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_billing_email_invoice_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare d jsonb; v_p jsonb := nullif(current_setting('zella.invoice_problem', true), '')::jsonb; v_tz text;
begin
  if v_p ->> 'invoice' is distinct from new.stripe_invoice_id then v_p := null; end if;
  -- an unchanged status sends nothing, except the bank asking for a check on an invoice already failed (D2, once per invoice)
  if tg_op = 'UPDATE' and new.status is not distinct from old.status
     and not (new.status = 'payment_failed' and coalesce(v_p ->> 'kind', '') = 'action') then return null; end if;
  select z.name into v_tz from public.businesses b join pg_timezone_names z on z.name = b.timezone where b.id = new.business_id;
  d := jsonb_strip_nulls(jsonb_build_object('invoice', new.number, 'total', public.zella_usd_text(new.total_minor), 'amount', public.zella_usd_text(coalesce(nullif(new.amount_paid_minor, 0), new.total_minor)),
         'period', case when new.period_start is not null and v_tz is not null then to_char(new.period_start at time zone v_tz, 'Mon FMDD') || ' to ' || to_char(new.period_end at time zone v_tz, 'Mon FMDD, YYYY') end,
         'date', public.zella_business_time_text(new.business_id, coalesce(new.paid_at, now()), false),
         'lines', (select jsonb_agg(jsonb_build_array(coalesce(l ->> 'description', 'Plan'), public.zella_usd_text((l ->> 'amount')::bigint))) from jsonb_array_elements(new.lines) l),
         'pdfUrl', case when new.invoice_pdf ~ '^https://' then new.invoice_pdf end));   -- Stripe's own PDF of this invoice (C1)
  if new.status = 'open' and (tg_op = 'INSERT' or old.status = 'draft') then
    perform public.zella_billing_email(new.business_id, 'C1', new.stripe_invoice_id, '1', d);
  elsif new.status = 'paid' then
    perform public.zella_billing_email(new.business_id, case when new.kind = 'first' then 'A1' else 'C3' end, new.stripe_invoice_id, '1', d);
  elsif new.status = 'payment_failed' and v_p ->> 'kind' = 'action' then
    perform public.zella_billing_email(new.business_id, 'D2', new.stripe_invoice_id, '1', d);
  elsif new.status = 'payment_failed' then
    perform public.zella_billing_email(new.business_id, 'D1', new.stripe_invoice_id, '1', d || jsonb_build_object('reason', public.zella_decline_words(v_p ->> 'decline'),
      'retryDate', coalesce(public.zella_business_time_text(new.business_id, to_timestamp(nullif(v_p ->> 'retry', '')::double precision), false), '')));
  elsif new.status = 'void' and tg_op = 'UPDATE' and old.status in ('open', 'payment_failed') then
    perform public.zella_billing_email(new.business_id, 'C4', new.stripe_invoice_id, '1', d);
  end if;
  return null;
end $$;

create or replace function public.zella_billing_email_subscription_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.provider is distinct from 'stripe' or new.status is not distinct from old.status then return null; end if;
  if new.status = 'paused_nonpayment' then
    perform public.zella_billing_email(new.business_id, 'D5', new.id::text, to_char(coalesce(new.past_due_since, now()), 'YYYYMMDD'), '{}');
  elsif new.status = 'active' and old.status in ('past_due', 'paused_nonpayment', 'grace_period') then
    perform public.zella_billing_email(new.business_id, 'D6', new.id::text, to_char(coalesce(new.current_period_start, now()), 'YYYYMMDD'), '{}');
  elsif new.status = 'trial' and old.status = 'pending_payment' then
    perform public.zella_billing_email(new.business_id, 'A2', new.id::text, '1', jsonb_strip_nulls(jsonb_build_object('trialEnd', public.zella_business_time_text(new.business_id, new.trial_end_at, false))));
  end if;
  return null;
end $$;

create or replace function public.zella_billing_email_pack_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'granted' and old.status = 'pending' then
    perform public.zella_billing_email(new.business_id, 'F3', new.id::text, '1', jsonb_strip_nulls(jsonb_build_object('packQuantity', to_char(new.quantity, 'FM999,999,990'),
      'packUnit', new.resource, 'packPrice', public.zella_usd_text(new.price_cents), 'addedBy', case when new.source = 'admin_grant' then 'Zella Voice' else 'you' end,
      'date', public.zella_business_time_text(new.business_id, now(), false))));
  end if;
  return null;
end $$;

-- Notices that need no Stripe event: renewal coming (3 days, and 7 days for yearly plans), trial ending (3 days).
create or replace function public.zella_billing_email_sweep() returns integer
language plpgsql security definer set search_path = public as $$
declare s record; n int := 0; v_days int;
begin
  if not public.zella_payments_live() then return 0; end if;
  for s in select x.*, p.price_cents, p.billing_interval as plan_interval from public.subscriptions x
             left join lateral (select * from public.business_plans b where b.business_id = x.business_id order by b.version desc limit 1) p on true
            where x.provider = 'stripe' and x.status = 'active' and coalesce((x.metadata ->> 'cancel_at_period_end')::boolean, false) = false
              and x.current_period_end between now() and now() + interval '7 days 1 hour' loop
    foreach v_days in array case when s.plan_interval = 'yearly' then array[7, 3] else array[3] end loop
      if s.current_period_end <= now() + make_interval(days => v_days) then
        if public.zella_billing_email(s.business_id, 'B1', s.id::text || ':' || to_char(s.current_period_end, 'YYYYMMDD'), 'd' || v_days,
             jsonb_strip_nulls(jsonb_build_object('renewDate', public.zella_business_time_text(s.business_id, s.current_period_end, false), 'amount', public.zella_usd_text(s.price_cents)))) is not null then n := n + 1; end if;
      end if;
    end loop;
  end loop;
  for s in select x.*, p.price_cents from public.subscriptions x left join lateral (select * from public.business_plans b where b.business_id = x.business_id order by b.version desc limit 1) p on true
            where x.provider = 'stripe' and x.status = 'trial' and x.trial_end_at between now() and now() + interval '3 days' loop
    if public.zella_billing_email(s.business_id, 'A3', s.id::text, 'd3', jsonb_strip_nulls(jsonb_build_object('trialEnd', public.zella_business_time_text(s.business_id, s.trial_end_at, false),
         'amount', public.zella_usd_text(s.price_cents)))) is not null then n := n + 1; end if;
  end loop;
  return n;
end $$;

-- F2 follows the owner's own choice at 100% (business_usage_preferences.overage_mode), never pay as you go words for
-- a business that chose to stop or to reload
create or replace function public.zella_billing_usage_email_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_pct int := nullif(split_part(new.threshold_key, ':pct:', 2), '')::int; p public.business_plans; u public.business_usage_preferences; v_end timestamptz;
begin
  if new.resource <> 'minutes' or v_pct is null or not public.zella_payments_live() then return null; end if;
  begin   -- never fails the usage entry that recorded the threshold
    -- the plan the usage's period is billed on (its bound version), never a newer version saved since; no period found:
    -- no rate, so the F2 notice is held for a person rather than quoting a guess
    select bp.* into p from public.billing_periods per join public.business_plans bp on bp.id = per.business_plan_id
     where per.business_id = new.business_id and per.period_start <= now() and now() < per.period_end order by per.period_start desc limit 1;
    select * into u from public.business_usage_preferences where business_id = new.business_id;
    select current_period_end into v_end from public.subscriptions where business_id = new.business_id;
    if v_pct >= 100 then
      perform public.zella_billing_email(new.business_id, 'F2', new.business_id::text || ':' || new.period_key, '100', jsonb_strip_nulls(jsonb_build_object(
        'overageMode', coalesce(u.overage_mode, 'stop'), 'fallbackChoice', coalesce(u.fallback, 'take_message'),
        'rate', public.zella_usd_text(p.overage_cents_per_minute), 'limit', public.zella_usd_text(u.spend_limit_cents))));
    elsif v_pct >= 80 then
      perform public.zella_billing_email(new.business_id, 'F1', new.business_id::text || ':' || new.period_key, v_pct::text, jsonb_strip_nulls(jsonb_build_object(
        'minutesUsed', floor(new.usage_minutes)::int, 'minutesIncluded', floor(new.limit_minutes)::int,
        'daysLeft', case when v_end is not null then greatest(0, ceil(extract(epoch from v_end - now()) / 86400))::int end)));
    end if;
  exception when others then
    perform public.zella_platform_alert('billing_email_failed', 'A usage email could not be decided', left(sqlerrm, 200), 'info', new.business_id, 'usage_email');
  end;
  return null;
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 3. New: suspended and active again for payment (D8, D9), plan changed by Zella Voice (E14), discount (E15),
--    number order declined (P16)
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_billing_email_business_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.suspended_at is not null and old.suspended_at is null and new.suspension_reason = 'Payment overdue' then
    perform public.zella_billing_email(new.id, 'D8', new.id::text, extract(epoch from new.suspended_at)::bigint::text,
      jsonb_strip_nulls(jsonb_build_object('date', public.zella_business_time_text(new.id, new.suspended_at, false))));
  elsif new.suspended_at is null and old.suspended_at is not null and old.suspension_reason = 'Payment overdue' then
    perform public.zella_billing_email(new.id, 'D9', new.id::text, extract(epoch from old.suspended_at)::bigint::text,
      jsonb_strip_nulls(jsonb_build_object('date', public.zella_business_time_text(new.id, now(), false))));
  end if;
  return null;
end $$;
drop trigger if exists zella_billing_email_business on public.businesses;
create trigger zella_billing_email_business after update of suspended_at on public.businesses for each row execute function public.zella_billing_email_business_trg();

-- a new plan version for a business that already pays through Stripe (every version is saved by Zella Voice)
create or replace function public.zella_billing_email_plan_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare o public.business_plans;
begin
  if not exists (select 1 from public.subscriptions s where s.business_id = new.business_id and s.provider = 'stripe' and s.status in ('trial', 'active', 'renewal_due', 'past_due', 'grace_period')) then
    return null;
  end if;
  select * into o from public.business_plans where business_id = new.business_id and version < new.version order by version desc limit 1;
  if o.id is null then return null; end if;
  perform public.zella_billing_email(new.business_id, 'E14', new.id::text, '1', jsonb_strip_nulls(jsonb_build_object(
    'oldValue', public.zella_usd_text(o.price_cents) || ' a ' || case o.billing_interval when 'yearly' then 'year' else 'month' end,
    'newValue', public.zella_usd_text(new.price_cents) || ' a ' || case new.billing_interval when 'yearly' then 'year' else 'month' end,
    'allowanceBefore', o.minutes || ' minutes, ' || o.texts || ' texts, ' || o.emails || ' emails',
    'allowanceAfter', new.minutes || ' minutes, ' || new.texts || ' texts, ' || new.emails || ' emails',
    'priceDate', public.zella_business_time_text(new.business_id, greatest(new.effective_from, now()), false))));
  return null;
end $$;
drop trigger if exists zella_billing_email_plan on public.business_plans;
create trigger zella_billing_email_plan after insert on public.business_plans for each row execute function public.zella_billing_email_plan_trg();

create or replace function public.zella_billing_email_discount_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  perform public.zella_billing_email(new.business_id, 'E15', new.id::text, '1', jsonb_strip_nulls(jsonb_build_object(
    'percent', trim(to_char(new.percent_bp / 100.0, 'FM990.99'), '.') || '%', 'date', public.zella_business_time_text(new.business_id, new.entered_at, false))));
  return null;
end $$;
drop trigger if exists zella_billing_email_discount on public.business_plan_discounts;
create trigger zella_billing_email_discount after insert on public.business_plan_discounts for each row execute function public.zella_billing_email_discount_trg();

-- a number order for a business that was declined or cancelled (P11 promised a follow up): the owners hear the outcome
create or replace function public.zella_location_email_order_declined_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.kind = 'purchase' and new.business_id is not null and new.status in ('rejected', 'cancelled') and old.status in ('requested', 'approved') then
    perform public.zella_location_email(new.business_id, 'P16', new.id::text, jsonb_build_object('phone', public.zella_location_phone_text(new.e164),
      'location', coalesce((select l.name from public.location_number_choices c join public.locations l on l.id = c.location_id where c.number_order_id = new.id limit 1),
                           (select l.name from public.locations l where l.business_id = new.business_id and l.is_main), (select b.name from public.businesses b where b.id = new.business_id))),
      public.zella_location_email_people(new.business_id, null));
  end if;
  return null;
end $$;
drop trigger if exists zella_location_email_declined on public.number_orders;
create trigger zella_location_email_declined after update of status on public.number_orders for each row execute function public.zella_location_email_order_declined_trg();

do $$ declare f text; begin
  -- the replaced functions keep their grants (create or replace); the new ones are server only
  foreach f in array array['zella_billing_email_business_trg()', 'zella_billing_email_plan_trg()', 'zella_billing_email_discount_trg()', 'zella_billing_card(uuid)'] loop
    execute format('revoke execute on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
  revoke all on function public.zella_location_email_order_declined_trg() from public, anon, authenticated;
  revoke all on function public.zella_decline_words(text) from public, anon, authenticated;
end $$;

commit;
