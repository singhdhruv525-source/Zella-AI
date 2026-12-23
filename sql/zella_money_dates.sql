-- Zella Voice: billing and account dates on the business's own clock (date and time zone review of 2 Dec 2026,
-- findings F3, F7, F8 and F10; owner decisions AA20, AA21, AA27; BIZ-5, BIL-5, SUP-5, DB-10, ARC-7). Before this file:
--   F3  trial-end, renewal, invoice and pack dates in billing emails and notices were UTC dates ("1 Jan 2027" for a
--       trial that ends at 19:00 on 31 Dec in Los Angeles), in a British order;
--   F7  the auto-reload monthly spend cap restarted on the UTC month: $300 more could be charged on the evening of
--       31 Dec in Los Angeles, $600 in the salon's December;
--   F10 the cancellation, deletion and retention dates told to the owner were UTC dates, so an owner planning to
--       export on 1 January found the data purged at 18:00 on 31 December.
-- F8 (AI caps on the business's month) is already done by sql/zella_business_clock.sql; tests/datetime/run.sh checks it.
--
--   zella_auto_reload_spent(business, at)   what auto reload bought (pending or granted) since the business's month
--                                       started (zella_business_month; at defaults to now), the one count both
--                                       callers use (ARC-7). The month starts at its first instant: a month-start
--                                       midnight that happens twice (Havana, 1 Nov 2037) counts from the first one
-- Replaced (each must be exactly production's version, or this file's; else VERSION_MISMATCH and nothing changes,
-- DB-3), dates in words with zella_when_words on the business's zone (zella_subject_time_zone), American style:
--   zella_billing_email_subscription_trg, zella_billing_email_sweep   trialEnd, renewDate: "Dec 31, 2026 at 7:00 PM,
--                                       Los Angeles time" (a payment is attempted after it)
--   zella_billing_email_invoice_trg     period "Dec 1 to Dec 31, 2026" (across New Year both years: "Dec 31, 2026 to
--                                       Jan 31, 2027"), date "Dec 31, 2026"
--   zella_billing_email_pack_trg        date "Dec 31, 2026" (the day it was paid: settled_at, else purchased_at)
--   (each on production's current text, which already had the business's date without the time; deploy queue repair)
--   zella_stripe_on_customer_subscription_trial_will_end, zella_stripe_on_payment_intent_succeeded   the notices
--   zella_billing_maybe_reload, zella_call_gate   the cap counts the business's month; the cap alert key too
--   zella_apply_scheduled_cancellations "will be cancelled on <date> at <time>, <zone> time"
--   zella_admin_business_deletion_confirm "everything will be deleted on <date> at <time>, <zone> time"
--   zella_business_lifecycle_trigger    "Your records are kept until <date>" (the business's date)
-- Who: no grant changes; zella_auto_reload_spent is server only (SEC-7). Needs sql/zella_ai_dates.sql and
-- sql/zella_usage_month.sql. Safe to run twice. Verify: select public.zella_auto_reload_spent(<business>).
-- Needs the owner's approval before it is applied to production (NN-4); payments are switched off (payments_live).
-- The email preview's sample dates (web/supabase/functions/_shared/businessEmails.js) use the same style.
-- Rollback: sql/rollback/zella_money_dates_rollback.sql (no row changes). Tests: tests/datetime/run.sh.
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text; v text; n_after int := 0; n_before int := 0; n_added int := 0;
  replaced constant jsonb := '{
    "public.zella_billing_email_subscription_trg()": [
        "8130723234b64a042764106d636eb830",
        "b3a6976ffb40c3187d3c763c5866f473"
    ],
    "public.zella_billing_email_sweep()": [
        "d980316c154ef2eddb9351ce2d02b222",
        "ae7732b3fd3c36b4b4fe564462359bc6"
    ],
    "public.zella_billing_email_invoice_trg()": [
        "9ed45258cca4a2d0e85fb4b82d0d6d64",
        "213ff906c0fa2e1e9055d3bc4dabb653"
    ],
    "public.zella_billing_email_pack_trg()": [
        "18ab24fcfc544512f4446e9fdf1cb0a4",
        "787f1a176d68535f47a95e3c68d68251"
    ],
    "public.zella_stripe_on_customer_subscription_trial_will_end(billing_events,jsonb)": [
        "4117094051bffaf3c64c131a44216db6",
        "549145c816a0ad7718c8b25c159d98aa"
    ],
    "public.zella_stripe_on_payment_intent_succeeded(billing_events,jsonb)": [
        "ae20513290c73158f4bf1f822edcc29f",
        "f48448d764a011c9724e5cfc388415bc"
    ],
    "public.zella_billing_maybe_reload(uuid,text)": [
        "b6b17e578427352f918fb5c324c70448",
        "1b77c1b99bd84f093c281504688b7977"
    ],
    "public.zella_call_gate(uuid)": [
        "91549aa5a536820f8bc3cd4e1090551a",
        "b390f431c73a5d1a4610218cf97e1a13"
    ],
    "public.zella_apply_scheduled_cancellations()": [
        "1c5a21d4fbfc984c835990c67a64961b",
        "998daa2f05d215ab7b83537acc6bd517"
    ],
    "public.zella_admin_business_deletion_confirm(uuid,text)": [
        "b9a57d8ab2ade1f0c4e96565441ee050",
        "c84af00355851931b67267715dcbf4e2"
    ],
    "public.zella_business_lifecycle_trigger()": [
        "4de90db6bf860d84e15d45516a4256a6",
        "5a129578475b36b8ac893073f4cf6123"
    ]
}';
  added constant jsonb := '{
    "public.zella_auto_reload_spent(uuid,timestamp with time zone)": "d27ef6c154dde5a5e2a48eaa333bdb83"
}';
begin
  if to_regprocedure('public.zella_when_words(timestamptz,text,boolean)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_ai_dates.sql first';
  end if;
  if to_regprocedure('public.zella_business_month(uuid,timestamptz)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_usage_month.sql first';
  end if;
  for s in select jsonb_object_keys(replaced) loop
    if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
    v := md5(pg_get_functiondef(to_regprocedure(s)));
    if v = replaced -> s ->> 0 then n_before := n_before + 1;
    elsif v = replaced -> s ->> 1 then n_after := n_after + 1;
    else raise exception 'VERSION_MISMATCH: % is not the version this file was written against', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(added) loop
    if to_regprocedure(s) is not null then
      if md5(pg_get_functiondef(to_regprocedure(s))) <> added ->> s then raise exception 'VERSION_MISMATCH: a different % already exists', s; end if;
      n_added := n_added + 1;
    end if;
  end loop;
  -- only a whole state: not applied (every function the earlier one, no helper of this file there), or applied
  -- (every function this file's, every helper there). A helper that exists before this file is never adopted, so
  -- its rollback can't drop something it didn't make
  if n_after > 0 and n_before > 0 then
    raise exception 'VERSION_MISMATCH: some functions are this file''s and some are the earlier versions';
  end if;
  if 11 > 0 and n_before = 11 and n_added > 0 then
    raise exception 'VERSION_MISMATCH: a helper of this file already exists while its functions are the earlier versions';
  end if;
  if 11 > 0 and n_after = 11 and n_added < 1 then
    raise exception 'VERSION_MISMATCH: this file is applied but a helper of it is missing';
  end if;
end $$;

-- ---- what auto reload spent in the business's own month (F7): one count for the cap check and the call gate
create or replace function public.zella_auto_reload_spent(p_business uuid, p_at timestamptz default now()) returns bigint
language sql stable security definer set search_path = public as $$
  -- a purchase counts when its business date is in this month: zella_business_month's start is the later of a
  -- repeated midnight, so the first one (04:00Z on 1 Nov 2037 in Havana) would be lost; the bound a day earlier only
  -- lets the index narrow the rows. Only what was bought by p_at counts: asked for an earlier moment, a later purchase
  -- in the same month is not spent yet
  select coalesce(sum(p.price_cents), 0)::bigint
    from (select (public.zella_business_month(p_business, p_at)).month_start s, public.zella_subject_time_zone(p_business, null) tz) m
    join public.pack_purchases p on p.business_id = p_business and p.source = 'auto_reload' and p.status in ('pending', 'granted')
     and p.purchased_at >= m.s - interval '1 day' and (p.purchased_at at time zone m.tz)::date >= (m.s at time zone m.tz)::date
     and p.purchased_at <= p_at;
$$;





-- ---- replaced: public.zella_billing_email_subscription_trg()
-- (production's version, its dates now in words with the time and zone: deploy queue repair, 15 Dec 2026)
CREATE OR REPLACE FUNCTION public.zella_billing_email_subscription_trg()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if new.provider is distinct from 'stripe' or new.status is not distinct from old.status then return null; end if;
  if new.status = 'paused_nonpayment' then
    perform public.zella_billing_email(new.business_id, 'D5', new.id::text, to_char(coalesce(new.past_due_since, now()), 'YYYYMMDD'), '{}');
  elsif new.status = 'active' and old.status in ('past_due', 'paused_nonpayment', 'grace_period') then
    perform public.zella_billing_email(new.business_id, 'D6', new.id::text, to_char(coalesce(new.current_period_start, now()), 'YYYYMMDD'), '{}');
  elsif new.status = 'trial' and old.status = 'pending_payment' then
    perform public.zella_billing_email(new.business_id, 'A2', new.id::text, '1', jsonb_strip_nulls(jsonb_build_object('trialEnd', public.zella_when_words(new.trial_end_at, public.zella_subject_time_zone(new.business_id, null))   /* zella_money_dates: with the time and zone (a payment is attempted after it) */)));
  end if;
  return null;
end $function$;

-- ---- replaced: public.zella_billing_email_sweep()
-- (production's version, its dates now in words with the time and zone: deploy queue repair, 15 Dec 2026)
CREATE OR REPLACE FUNCTION public.zella_billing_email_sweep()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
             jsonb_strip_nulls(jsonb_build_object('renewDate', public.zella_when_words(s.current_period_end, public.zella_subject_time_zone(s.business_id, null)) /* zella_money_dates */, 'amount', public.zella_usd_text(s.price_cents)))) is not null then n := n + 1; end if;
      end if;
    end loop;
  end loop;
  for s in select x.*, p.price_cents from public.subscriptions x left join lateral (select * from public.business_plans b where b.business_id = x.business_id order by b.version desc limit 1) p on true
            where x.provider = 'stripe' and x.status = 'trial' and x.trial_end_at between now() and now() + interval '3 days' loop
    if public.zella_billing_email(s.business_id, 'A3', s.id::text, 'd3', jsonb_strip_nulls(jsonb_build_object('trialEnd', public.zella_when_words(s.trial_end_at, public.zella_subject_time_zone(s.business_id, null)) /* zella_money_dates */,
         'amount', public.zella_usd_text(s.price_cents)))) is not null then n := n + 1; end if;
  end loop;
  return n;
end $function$;

-- ---- replaced: public.zella_billing_email_invoice_trg()
-- (production's version, its dates now in words with the time and zone: deploy queue repair, 15 Dec 2026)
CREATE OR REPLACE FUNCTION public.zella_billing_email_invoice_trg()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare d jsonb; v_p jsonb := nullif(current_setting('zella.invoice_problem', true), '')::jsonb; v_tz text;
begin
  if v_p ->> 'invoice' is distinct from new.stripe_invoice_id then v_p := null; end if;
  -- an unchanged status sends nothing, except the bank asking for a check on an invoice already failed (D2, once per invoice)
  if tg_op = 'UPDATE' and new.status is not distinct from old.status
     and not (new.status = 'payment_failed' and coalesce(v_p ->> 'kind', '') = 'action') then return null; end if;
  select z.name into v_tz from public.businesses b join pg_timezone_names z on z.name = b.timezone where b.id = new.business_id;
  d := jsonb_strip_nulls(jsonb_build_object('invoiceId', new.id, 'invoice', new.number, 'total', public.zella_usd_text(new.total_minor), 'amount', public.zella_usd_text(coalesce(nullif(new.amount_paid_minor, 0), new.total_minor)),
         'period', case when new.period_start is not null then case when to_char(new.period_start at time zone public.zella_subject_time_zone(new.business_id, null), 'YYYY') = to_char(new.period_end at time zone public.zella_subject_time_zone(new.business_id, null), 'YYYY')
                    then to_char(new.period_start at time zone public.zella_subject_time_zone(new.business_id, null), 'Mon FMDD') else public.zella_when_words(new.period_start, public.zella_subject_time_zone(new.business_id, null), false) end
                    || ' to ' || public.zella_when_words(new.period_end, public.zella_subject_time_zone(new.business_id, null), false) end,   /* zella_money_dates: both years across New Year */
         'date', public.zella_when_words(coalesce(new.paid_at, now()), public.zella_subject_time_zone(new.business_id, null), false),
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
end $function$;

-- ---- replaced: public.zella_billing_email_pack_trg()
-- (production's version, its dates now in words with the time and zone: deploy queue repair, 15 Dec 2026)
CREATE OR REPLACE FUNCTION public.zella_billing_email_pack_trg()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if new.status = 'granted' and old.status = 'pending' then
    perform public.zella_billing_email(new.business_id, 'F3', new.id::text, '1', jsonb_strip_nulls(jsonb_build_object('packQuantity', to_char(new.quantity, 'FM999,999,990'),
      'packUnit', new.resource, 'packPrice', public.zella_usd_text(new.price_cents), 'addedBy', case when new.source = 'admin_grant' then 'Zella Voice' else 'you' end,
      'date', public.zella_when_words(coalesce(new.settled_at, new.purchased_at, now()), public.zella_subject_time_zone(new.business_id, null), false)   /* zella_money_dates: the day it was paid */)));
  end if;
  return null;
end $function$;

-- ---- replaced: public.zella_stripe_on_customer_subscription_trial_will_end(billing_events,jsonb)
CREATE OR REPLACE FUNCTION public.zella_stripe_on_customer_subscription_trial_will_end(e billing_events, o jsonb)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare l public.billing_stripe_links := public.zella_stripe_link(o ->> 'id', 'subscription');
begin
  if l.stripe_id is null then raise exception 'WAITING: subscription % is not linked yet', o ->> 'id'; end if;
  if o ->> 'status' is distinct from 'trialing' or o ->> 'trial_end' is null then return 'ignored'; end if;
  perform public.zella_notify_owners(l.business_id, 'trial_ending', 'Your trial ends soon',
    'Your trial ends on ' || public.zella_when_words(to_timestamp((o ->> 'trial_end')::double precision), public.zella_subject_time_zone(l.business_id, null))
      || case when o ->> 'collection_method' = 'send_invoice' then '. After that we''ll send you an invoice to pay by the link in the email or in the app, unless you cancel before.'
              else '. We''ll try to charge your saved card after that, unless you cancel before.' end, 'info', 'settings');
  update public.billing_events set business_id = l.business_id where id = e.id;
  return 'applied';
end $function$;

-- ---- replaced: public.zella_stripe_on_payment_intent_succeeded(billing_events,jsonb)
CREATE OR REPLACE FUNCTION public.zella_stripe_on_payment_intent_succeeded(e billing_events, o jsonb)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare l public.billing_stripe_links := public.zella_stripe_link(o ->> 'id', 'payment_intent'); p public.pack_purchases; per public.billing_periods; v_amount bigint := (o ->> 'amount')::bigint;
begin
  if l.stripe_id is null then
    -- our own pack command whose answer isn't recorded yet (sent, reply pending): wait for its link, never drop the event
    if coalesce(o #>> '{metadata,purchase_id}', '') ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
       and exists (select 1 from public.billing_outbox b where b.kind = 'payment_intent' and b.local_kind = 'pack'
                    and b.local_id = (o #>> '{metadata,purchase_id}')::uuid and b.status in ('pending', 'sending', 'retry_wait', 'held')) then
      raise exception 'WAITING: pack payment % is not linked yet', o ->> 'id';
    end if;
    -- one of our packs' payments with no link: never dropped (money may have been taken); a person checks it
    if coalesce(o #>> '{metadata,purchase_id}', '') <> '' then raise exception 'BINDING: pack payment % has no link to its purchase', o ->> 'id'; end if;
    return 'ignored';   -- a plan invoice's payment: invoice.paid handles it
  end if;
  if l.local_kind is distinct from 'pack' then return 'ignored'; end if;
  select * into p from public.pack_purchases where id = l.local_id for update;
  if p.id is null or p.business_id <> l.business_id then raise exception 'BINDING: no purchase for this payment'; end if;
  if o ->> 'status' <> 'succeeded' then raise exception 'BINDING: payment is not succeeded'; end if;
  if lower(o ->> 'currency') <> 'usd' or v_amount <> p.price_cents or v_amount <> l.expected_amount_minor then raise exception 'BINDING: paid % but the pack costs %', v_amount, p.price_cents; end if;
  if o ->> 'customer' is distinct from public.zella_stripe_customer(p.business_id) then raise exception 'BINDING: customer is not this business''s'; end if;
  if p.status = 'granted' then return 'applied'; end if;   -- already granted
  if p.status <> 'pending' then raise exception 'BINDING: purchase is %', p.status; end if;
  select * into per from public.billing_periods where id = p.period_id;
  update public.pack_purchases set status = 'granted', settled_at = least(coalesce(e.event_created_at, now()), now()) where id = p.id;
  insert into public.allowance_buckets (business_id, period_id, resource, kind, pack_purchase_id, granted, expires_at)
  values (p.business_id, p.period_id, p.resource, 'pack', p.id, p.quantity, (p.purchased_at + interval '90 days') /* P9 */);
  insert into public.payments (business_id, subscription_id, amount, amount_minor, currency, status, provider, external_payment_id, paid_at, metadata)
  values (p.business_id, (select id from public.subscriptions where business_id = p.business_id), public.zella_minor_to_amount(v_amount, 'usd'), v_amount, 'usd', 'succeeded', 'stripe', o ->> 'id', now(),
          jsonb_build_object('kind', 'pack', 'purchase_id', p.id, 'bound', true))
  on conflict (provider, external_payment_id) where external_payment_id is not null do nothing;
  perform public.zella_ledger_post(p.business_id, 'payment:' || (o ->> 'id'), jsonb_build_array(jsonb_build_object('account', 'cash', 'amount', v_amount), jsonb_build_object('account', 'revenue', 'amount', -v_amount)));
  perform public.zella_notify_owners(p.business_id, 'pack_added', 'Pack added', p.quantity || ' ' || p.resource || ' added, available until ' || public.zella_when_words((p.purchased_at + interval '90 days') /* P9 */, public.zella_subject_time_zone(p.business_id, null)) || '.', 'info', 'settings');
  update public.billing_events set business_id = p.business_id where id = e.id;
  return 'applied';
end $function$;

-- ---- replaced: public.zella_billing_maybe_reload(uuid,text)
CREATE OR REPLACE FUNCTION public.zella_billing_maybe_reload(p_business_id uuid, p_resource text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare a public.auto_reload_settings; c public.billing_pack_catalog; v_left numeric; v_spent bigint; per public.billing_periods; v public.pack_purchases;
begin
  if not public.zella_payments_live() then return null; end if;
  select * into a from public.auto_reload_settings where business_id = p_business_id and resource = p_resource and enabled for update;
  if a.business_id is null then return null; end if;
  -- the monthly cap is shared by every resource and period: one business-wide check at a time. Never waited for (a
  -- usage entry holding another period's lock could deadlock): if another check is running, this one skips, and the
  -- next usage entry checks again. A reload is never bought twice and the cap never passed.
  if not pg_try_advisory_xact_lock(hashtextextended('zella_auto_reload:' || p_business_id, 0)) then return null; end if;
  if exists (select 1 from public.pack_purchases where business_id = p_business_id and resource = p_resource and source = 'auto_reload' and status = 'pending') then return null; end if;
  if (select status from public.subscriptions where business_id = p_business_id) is distinct from 'active' then return null; end if;
  v_left := coalesce((public.zella_billing_balance(p_business_id, p_resource, now()) ->> 'remaining')::numeric, 0);
  if v_left > a.threshold then return null; end if;
  select * into c from public.billing_pack_catalog where code = a.pack_code and active and resource = p_resource;
  if c.code is null then return null; end if;
  v_spent := public.zella_auto_reload_spent(p_business_id);   -- the business's own month (F7)
  if v_spent + c.price_cents > a.monthly_cap_cents then
    perform public.zella_platform_alert('auto_reload_cap', 'Auto reload stopped at the monthly spend limit', p_resource, 'info', p_business_id, 'reload_cap:' || to_char(public.zella_business_local_now(p_business_id), 'YYYY-MM') || ':' || p_resource);
    perform public.zella_notify_owners(p_business_id, 'auto_reload_cap', 'Auto reload reached your monthly limit', 'No more packs are bought automatically this month. You can raise the limit in Settings, Billing.', 'warning', 'settings');
    return null;
  end if;
  per := public.zella_billing_open_period(p_business_id, now());
  if per.id is null then return null; end if;
  insert into public.pack_purchases (business_id, pack_code, resource, quantity, price_cents, status, source, reason, period_id, idempotency_key)
  values (p_business_id, c.code, c.resource, c.quantity, c.price_cents, 'pending', 'auto_reload', 'Auto reload at the owner''s threshold', per.id, 'reload-' || gen_random_uuid())
  on conflict do nothing returning * into v;
  if v.id is null then return null; end if;
  perform public.zella_billing_pack_command(v);
  return v.id;
end $function$;

-- ---- replaced: public.zella_call_gate(uuid)
CREATE OR REPLACE FUNCTION public.zella_call_gate(p_business_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare e jsonb; v_payg boolean; v_reload boolean; v_can_reload boolean := false; v_mode text; v_raw text; v_number text; v_stop boolean; v_reason text; v_status text;
        a public.auto_reload_settings; c public.billing_pack_catalog; v_spent bigint;
        v_on boolean := public.zella_usage_enforced('calls');
        /* zella_payment_stop_calls: the one payment check (D-123); it decides only while payment_stop_live is on (D-125) */
        v_pay jsonb := public.zella_payment_stop(p_business_id);
        v_paystop boolean := coalesce((v_pay ->> 'enforced')::boolean, false);
begin
  e := public.zella_call_entitlement_check(p_business_id);
  v_status := coalesce(e ->> 'status', 'error');
  if v_status = 'active' then v_stop := false; v_reason := coalesce(e ->> 'reason', 'within_allowance');
  elsif v_status = 'inactive' then v_stop := true; v_reason := coalesce(e ->> 'reason', 'subscription_inactive');
  elsif v_status = 'exhausted' then
    /* zella_call_limits: auto reload first (owner, 18 Nov 2026); reloads run only once payments can charge */
    select coalesce(u.overage_mode, 'stop') into v_mode from public.business_usage_preferences u where u.business_id = p_business_id;
    select * into a from public.auto_reload_settings x where x.business_id = p_business_id and x.resource = 'minutes' and x.enabled;
    v_reload := a.business_id is not null or v_mode = 'auto_top_up';
    -- a reload can still happen: the same conditions lane F's zella_billing_maybe_reload checks before buying a pack
    if a.business_id is not null and public.zella_payments_live()
       and (select s.status from public.subscriptions s where s.business_id = p_business_id) = 'active' then
      -- a reload in flight counts for 30 minutes at most: a purchase stuck pending (a lost provider reply) never keeps
      -- calls open without payment
      -- (no new reload is bought while one is pending, so an older pending one means no reload is coming)
      if exists (select 1 from public.pack_purchases p where p.business_id = p_business_id and p.resource = 'minutes' and p.source = 'auto_reload' and p.status = 'pending') then
        v_can_reload := exists (select 1 from public.pack_purchases p where p.business_id = p_business_id and p.resource = 'minutes' and p.source = 'auto_reload'
                                  and p.status = 'pending' and p.purchased_at > now() - interval '30 minutes');
      else
        select * into c from public.billing_pack_catalog k where k.code = a.pack_code and k.active and k.resource = 'minutes';
        v_spent := public.zella_auto_reload_spent(p_business_id);   -- the business's own month (F7)
        v_can_reload := c.code is not null and v_spent + c.price_cents <= a.monthly_cap_cents;
      end if;
    end if;
    -- pay as you go is its own choice (auto top up is a reload), priced by the plan in force now, not a later version
    v_payg := v_mode = 'pay_as_you_go' and coalesce((public.zella_billing_plan_at(p_business_id, now())).overage_cents_per_minute, 0) > 0;
    if v_can_reload then v_stop := false; v_reason := 'auto_reload';
    elsif v_payg then v_stop := false; v_reason := 'pay_as_you_go';
    else v_stop := true; v_reason := case when v_reload then 'auto_reload_unavailable' else 'allowance_used' end;
    end if;
  else
    -- not set up, unreadable or anything else: the same as used up (owner, 18 Nov 2026); never "unlimited"
    v_stop := true; v_reason := 'allowance_unknown';
  end if;
  if v_stop or coalesce((v_pay ->> 'stopped')::boolean, false) then   /* zella_payment_stop_calls: also for a payment stop */
    select cfg.escalation_rules ->> 'fallback_number' into v_raw
      from public.ai_agents ag join public.ai_agent_configs cfg on cfg.agent_id = ag.id
     where ag.business_id = p_business_id and ag.is_default limit 1;
    -- E.164 only (what voice-rules will dial)
    v_number := public.zella_strict_e164(v_raw);
    -- never a line that rings back into Zella Voice (a Zella Voice number, or the business line that forwards to it):
    -- the call would come straight back here and loop
    if v_number is not null and (public.zella_business_for_number(v_number, null, null) is not null
        or exists (select 1 from public.businesses b where b.id = p_business_id
                    and public.zella_strict_e164(b.setup_data #>> '{integrations,phone,forward_from}') = v_number)) then
      v_number := null;
    end if;
  end if;
  return jsonb_build_object(
    /* zella_payment_stop_calls: a payment stop forwards to the business's own number (D-76), whatever
       usage_enforcement.calls says; with no number the call ends politely as before (D-126) */
    'action', case when v_paystop then case when v_number is not null then 'forward' else 'closed' end
                   when not v_on or not v_stop then 'answer' when v_number is not null then 'forward' else 'closed' end,
    'enforced', v_on, 'would_forward', coalesce(v_stop, false) and v_number is not null,
    'would_close', coalesce(v_stop, false) and v_number is null, 'usage_status', v_status, 'usage_reason', v_reason,
    'reason', case when (v_stop or v_paystop) and v_number is null then 'no_number_to_forward_to'
                   when v_paystop then 'payment_stopped' else v_reason end, 'number', v_number,
    'payment_stopped', coalesce((v_pay ->> 'stopped')::boolean, false), 'payment_enforced', v_paystop,
    'payment_would', case when coalesce((v_pay ->> 'stopped')::boolean, false)
                          then case when v_number is not null then 'forward' else 'closed' end end);
end $function$;

-- ---- replaced: public.zella_apply_scheduled_cancellations()
CREATE OR REPLACE FUNCTION public.zella_apply_scheduled_cancellations()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r record; n integer;
begin
  -- the full cancellation: receptionist and automations off, subscription cancelled, business inactive, audited
  n := public.zella_process_cancellations();
  -- one run at a time sends the reminders: a run that overlaps (the hourly and the daily job together) leaves them to
  -- the one already sending, which then commits its reminders before the lock is free, so a later run sees them
  if not pg_try_advisory_xact_lock(hashtext('zella_cancellation_reminders')) then return n; end if;
  for r in select id, cancel_at from public.businesses
            where cancelled_at is null and cancel_at is not null and cancel_at > now() and cancel_at <= now() + interval '3 days'
              and not exists (select 1 from public.staff_notifications s where s.business_id = businesses.id and s.kind = 'cancellation_coming' and s.created_at > now() - interval '3 days') loop
    perform public.zella_notify_owners(r.id, 'cancellation_coming', 'Your account will be cancelled on ' || public.zella_when_words(r.cancel_at, public.zella_subject_time_zone(r.id, null)),
      'Changed your mind? Open Settings and keep your plan before then.', 'warning', 'settings');
  end loop;
  return n;
end $function$;

-- ---- replaced: public.zella_admin_business_deletion_confirm(uuid,text)
CREATE OR REPLACE FUNCTION public.zella_admin_business_deletion_confirm(p_business_id uuid, p_reason text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r public.business_deletion_requests; v_reason text := left(btrim(coalesce(p_reason, '')), 300);
begin
  -- security.manage, as for lane G's purges: the confirming admin is the run's approver and executor, who finishes
  -- the file removal (zella_business_purge_files_done needs it)
  perform public.zella_admin_require('security.manage');
  if length(v_reason) < 3 then raise exception 'REASON_REQUIRED'; end if;
  update public.business_deletion_requests set status = 'confirmed', confirmed_by = auth.uid(), confirmed_at = now(), purge_after = now() + interval '30 days'
   where business_id = p_business_id and status = 'requested' returning * into r;
  if r.id is null then raise exception 'NOT_FOUND'; end if;
  -- frozen at once: a suspended business isn't answered and its automations pause (the lifecycle rules). A business
  -- already suspended for another reason stays exactly as it is, and cancelling won't lift that suspension
  update public.businesses set suspended_at = now(), suspension_reason = public.zella_business_deletion_freeze_note(), updated_at = now()
   where id = p_business_id and suspended_at is null;
  if found then update public.business_deletion_requests set froze_business = true where id = r.id; end if;
  perform public.zella_admin_audit('business.deletion_confirmed', 'business_deletion_request', r.id, p_business_id, null,
    jsonb_build_object('purge_after', r.purge_after, 'reason', v_reason));
  begin
    perform public.zella_notify_owners(p_business_id, 'account_deletion_confirmed', 'Your account will be deleted',
      'Zella Voice confirmed your request. Your account is frozen and everything will be deleted on ' || public.zella_when_words(r.purge_after, public.zella_subject_time_zone(p_business_id, null))
      || '. You can cancel until then in Settings.', 'warning', 'settings');
  exception when others then null;
  end;
  return jsonb_build_object('id', r.id, 'status', r.status, 'purge_after', r.purge_after);
end $function$;

-- ---- replaced: public.zella_business_lifecycle_trigger()
CREATE OR REPLACE FUNCTION public.zella_business_lifecycle_trigger()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if new.suspended_at is not null and old.suspended_at is null then
    perform public.zella_notify_owners(new.id, 'account_suspended', 'Your account is paused',
      coalesce('Reason: ' || left(new.suspension_reason, 200) || '. ', '') || 'Calls, texts and follow ups are stopped. Your records are safe. Contact support to switch it back on.', 'urgent', 'home');
  elsif new.suspended_at is null and old.suspended_at is not null then
    perform public.zella_notify_owners(new.id, 'account_reactivated', 'Your account is back on', 'Automations are running again. Check Settings if anything looks off.', 'info', 'home');
  end if;
  if new.cancelled_at is not null and old.cancelled_at is null then
    update public.automations set status = 'paused', paused_by_suspension = true where business_id = new.id and status = 'active';
    update public.callbacks set status = 'needs_review', outcome = 'business_cancelled', auto_call = false, updated_at = now()
     where business_id = new.id and status in ('scheduled', 'retry_scheduled', 'due');
    update public.followup_tasks set status = 'cancelled', outcome = 'business_cancelled', completed_at = now(), updated_at = now() where business_id = new.id and status = 'pending';
    update public.appointment_reminders set status = 'cancelled', error = 'business_cancelled' where business_id = new.id and status = 'pending';
    perform public.zella_notify_owners(new.id, 'account_cancelled', 'Your account is cancelled',
      'Everything is stopped. Your records are kept until ' || public.zella_when_words(coalesce(new.retention_until, now() + interval '90 days'), public.zella_subject_time_zone(new.id, null), false) || ' so you can ask for an export or come back.', 'warning', 'home');
    perform public.zella_platform_alert('business_cancelled', 'Business cancelled', new.cancellation_reason, 'info', new.id, to_char(new.cancelled_at, 'YYYY-MM-DD'));
  end if;
  return new;
end $function$;

revoke all on function public.zella_auto_reload_spent(uuid, timestamptz) from public, anon, authenticated;

commit;
