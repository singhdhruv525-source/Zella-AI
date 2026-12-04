NAME = 'zella_money_dates'
HEADER = r"""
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
"""
NEEDS = [('public.zella_when_words(timestamptz,text,boolean)', 'sql/zella_ai_dates.sql'),
         ('public.zella_business_month(uuid,timestamptz)', 'sql/zella_usage_month.sql')]
ADDED_SIGS = ['public.zella_auto_reload_spent(uuid,timestamp with time zone)']
ADDED = r"""
-- ---- what auto reload spent in the business's own month (F7): one count for the cap check and the call gate
create or replace function public.zella_auto_reload_spent(p_business uuid, p_at timestamptz default now()) returns bigint
language sql stable security definer set search_path = public as $$
  -- a purchase counts when its business date is in this month: zella_business_month's start is the later of a
  -- repeated midnight, so the first one (04:00Z on 1 Nov 2037 in Havana) would be lost; the bound a day earlier only
  -- lets the index narrow the rows
  select coalesce(sum(p.price_cents), 0)::bigint
    from (select (public.zella_business_month(p_business, p_at)).month_start s, public.zella_subject_time_zone(p_business, null) tz) m
    join public.pack_purchases p on p.business_id = p_business and p.source = 'auto_reload' and p.status in ('pending', 'granted')
     and p.purchased_at >= m.s - interval '1 day' and (p.purchased_at at time zone m.tz)::date >= (m.s at time zone m.tz)::date;
$$;
"""
TZ = "public.zella_subject_time_zone(new.business_id, null)"
REPLACED = [
    ('public.zella_billing_email_subscription_trg()', [
        ("jsonb_build_object('trialEnd', to_char(new.trial_end_at at time zone 'UTC', 'FMDD Mon YYYY'))",
         f"jsonb_build_object('trialEnd', public.zella_when_words(new.trial_end_at, {TZ}))"),
    ]),
    ('public.zella_billing_email_sweep()', [
        ("jsonb_build_object('renewDate', to_char(s.current_period_end at time zone 'UTC', 'FMDD Mon YYYY')",
         "jsonb_build_object('renewDate', public.zella_when_words(s.current_period_end, public.zella_subject_time_zone(s.business_id, null))"),
        ("jsonb_build_object('trialEnd', to_char(s.trial_end_at at time zone 'UTC', 'FMDD Mon YYYY')",
         "jsonb_build_object('trialEnd', public.zella_when_words(s.trial_end_at, public.zella_subject_time_zone(s.business_id, null))"),
    ]),
    ('public.zella_billing_email_invoice_trg()', [
        ("to_char(new.period_start at time zone 'UTC', 'FMDD Mon') || ' to ' || to_char(new.period_end at time zone 'UTC', 'FMDD Mon YYYY')",
         # a period across New Year names both years ("Dec 31, 2026 to Jan 31, 2027"), on the business's clock
         f"case when to_char(new.period_start at time zone {TZ}, 'YYYY') = to_char(new.period_end at time zone {TZ}, 'YYYY')\n"
         f"                    then to_char(new.period_start at time zone {TZ}, 'Mon FMDD') else public.zella_when_words(new.period_start, {TZ}, false) end\n"
         f"                    || ' to ' || public.zella_when_words(new.period_end, {TZ}, false)"),
        ("'date', to_char(coalesce(new.paid_at, now()) at time zone 'UTC', 'FMDD Mon YYYY')",
         f"'date', public.zella_when_words(coalesce(new.paid_at, now()), {TZ}, false)"),
    ]),
    ('public.zella_billing_email_pack_trg()', [
        # the day the pack was paid on the business's clock (settled, else bought), not the moment the trigger runs
        ("'date', to_char(now() at time zone 'UTC', 'FMDD Mon YYYY')", f"'date', public.zella_when_words(coalesce(new.settled_at, new.purchased_at, now()), {TZ}, false)"),
    ]),
    ('public.zella_stripe_on_customer_subscription_trial_will_end(billing_events,jsonb)', [
        ("to_char(to_timestamp((o ->> 'trial_end')::double precision) at time zone 'UTC', 'FMMonth FMDD') || '. Your saved card is charged then, unless you cancel before.'",
         # a card charge is promised only when the subscription charges automatically; paid by invoice (auto-debit off,
         # collection_method send_invoice) the owner gets an invoice to pay instead (BIZ-5)
         "public.zella_when_words(to_timestamp((o ->> 'trial_end')::double precision), public.zella_subject_time_zone(l.business_id, null))\n"
         "      || case when o ->> 'collection_method' = 'send_invoice' then '. After that we''ll send you an invoice to pay by the link in the email or in the app, unless you cancel before.'\n"
         "              else '. We''ll try to charge your saved card after that, unless you cancel before.' end"),
    ]),
    ('public.zella_stripe_on_payment_intent_succeeded(billing_events,jsonb)', [
        # the pack was paid when Stripe says the payment succeeded (the verified event's own time), not when the worker
        # applied the event: a receipt for 23:58 on Dec 31 never reads Jan 1 (F3 dates by settled_at)
        ("  update public.pack_purchases set status = 'granted', settled_at = now() where id = p.id;",
         "  update public.pack_purchases set status = 'granted', settled_at = least(coalesce(e.event_created_at, now()), now()) where id = p.id;"),
        ("to_char(per.period_end at time zone 'UTC', 'FMMonth FMDD')",
         "public.zella_when_words(per.period_end, public.zella_subject_time_zone(p.business_id, null))"),
    ]),
    ('public.zella_billing_maybe_reload(uuid,text)', [
        ("""  select coalesce(sum(price_cents), 0) into v_spent from public.pack_purchases
   where business_id = p_business_id and source = 'auto_reload' and status in ('pending', 'granted') and purchased_at >= date_trunc('month', now());""",
         "  v_spent := public.zella_auto_reload_spent(p_business_id);   -- the business's own month (F7)"),
        ("'reload_cap:' || to_char(now(), 'YYYY-MM') || ':' || p_resource",
         "'reload_cap:' || to_char(public.zella_business_local_now(p_business_id), 'YYYY-MM') || ':' || p_resource"),
    ]),
    ('public.zella_call_gate(uuid)', [
        ("""        select coalesce(sum(p.price_cents), 0) into v_spent from public.pack_purchases p
         where p.business_id = p_business_id and p.source = 'auto_reload' and p.status in ('pending', 'granted') and p.purchased_at >= date_trunc('month', now());""",
         "        v_spent := public.zella_auto_reload_spent(p_business_id);   -- the business's own month (F7)"),
    ]),
    ('public.zella_apply_scheduled_cancellations()', [
        ("'Your account will be cancelled on ' || to_char(r.cancel_at, 'Mon DD')",
         "'Your account will be cancelled on ' || public.zella_when_words(r.cancel_at, public.zella_subject_time_zone(r.id, null))"),
    ]),
    ('public.zella_admin_business_deletion_confirm(uuid,text)', [
        ("to_char(r.purge_after, 'FMMonth FMDD, YYYY')",
         "public.zella_when_words(r.purge_after, public.zella_subject_time_zone(p_business_id, null))"),
    ]),
    ('public.zella_business_lifecycle_trigger()', [
        ("to_char(coalesce(new.retention_until, now() + interval '90 days'), 'Mon DD, YYYY')",
         "public.zella_when_words(coalesce(new.retention_until, now() + interval '90 days'), public.zella_subject_time_zone(new.id, null), false)"),
    ]),
]
AFTER = r"""
revoke all on function public.zella_auto_reload_spent(uuid, timestamptz) from public, anon, authenticated;
"""
ROLLBACK_HEADER = r"""
-- Undoes sql/zella_money_dates.sql: puts back the eleven functions exactly as they were and drops
-- zella_auto_reload_spent. Refuses (ROLLBACK_DRIFT) when a function has changed since. Emails and notices already
-- written keep their words; no row is changed (DB-4). Safe to run twice.
"""
ROLLBACK = r"""
drop function if exists public.zella_auto_reload_spent(uuid, timestamptz);
"""
