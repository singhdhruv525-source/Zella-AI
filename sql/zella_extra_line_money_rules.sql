-- Zella Voice: seven money rules for paid extra locations and numbers, decided by the owner on 3 Dec 2026 on the review
-- of sql/zella_location_number_billing.sql (PR #185). That file is not edited (DB-7): the functions below replace its
-- versions (and two Stripe handlers), each archived first. The eighth rule (a paid extra number raises the number
-- limit) is sql/zella_extra_number_capacity.sql.
-- Purpose (owner decisions R1 to R7 of 3 Dec 2026, docs/MEMORY.md):
--   R1. One key per payment attempt. zella_extra_line_begin starts every attempt (the first and every refresh) with a
--       new key "<line id>:<n>" (attempt_key, attempt_no) and no current invoice. The confirm sends it to Stripe as the
--       subscription's metadata zella_extra_attempt, so Stripe's invoice for the update carries it
--       (parent.subscription_details.metadata). Only an invoice with the line's CURRENT key is granted; an invoice is
--       never matched to a line by its Price alone. A paid invoice of an earlier attempt is refunded through the refund
--       flow (the current attempt is left as it is); one with no key is quarantined (BINDING).
--   R2. Cancel stays allowed while the update is on its way to Stripe. An invoice that arrives for a cancelled line (the
--       update's answer, or a failed payment event) is voided at once (extra_void, key extra_void:<line>:<invoice>);
--       a paid one is refunded as before.
--   R3. The confirm names the quote the owner saw: zella_owner_extra_line_confirm(business, line, quote) where quote is
--       the preview's proration time (quote_id in zella_owner_extra_lines). Another quote: QUOTE_CHANGED, nothing sent.
--       The same quote again: no change.
--   R4. Automatic payment off (the subscription's collection_method is not charge_automatically): no quote is asked
--       for. The approved line waits with reason AUTO_DEBIT_OFF; refresh and confirm refuse AUTO_DEBIT_OFF (owner copy
--       "Turn on automatic payment to add an extra."). zella_stripe_on_customer_subscription_updated keeps Stripe's
--       collection_method on the subscription. Unknown (no subscription event since Checkout, which always charges
--       automatically) counts as on.
--   R5. A void Stripe refuses (zella_stripe_failed_extra_void, new): the line goes to cancelled with reason
--       VOID_FAILED and an urgent platform alert tells an admin to void the invoice by hand in Stripe. If it is paid
--       first, the payment is refunded (R2).
--   R6. A late payment: the grant compares Stripe's status_transitions.paid_at with pay_by. Paid on time: granted. Paid
--       late: withdrawn as NOT_PAID with the "Nothing was added" email, then refunded, the same as the hourly sweep. No
--       paid time: quarantined (BINDING).
--   R7. Releasing an extra while a downgrade is scheduled also updates the schedule (extra_schedule, key
--       extra_schedule:<line>:<change>): both phases list the extras still active, with proration_behavior none, so the
--       next phase can't bring the released extra back. Both builders use zella_extra_schedule_phases (ARC-7).
-- Who can do what after it: unchanged, except that the business owner's confirm takes the quote (the two argument
-- confirm is dropped, so no caller can skip the quote check).
-- Dependencies: sql/zella_location_number_billing.sql (built, not applied), sql/zella_stripe_renewals.sql (live).
-- Version guard (DB-3): every replaced function must be the version this file was written against (archived first) or
-- this file's; every new function absent or this file's. Safe to run twice (DB-2).
-- Verify: tests/extra_line_money_rules/run.sh (with the fake Stripe flow, tests/extra_line_money_rules/fake_flow_test.ts).
-- Rollback: sql/rollback/zella_extra_line_money_rules_rollback.sql (exact; refuses once a line has used an attempt key
-- or a VOID_FAILED reason, DB-4). Needs the owner's approval before production (NN-4). Nothing here calls Stripe.
-- Order (4 Dec 2026, following the owner's rule that owner-pay comes first): after sql/zella_stripe_owner_pay.sql.
-- zella_stripe_on_customer_subscription_updated is replaced from owner-pay's version (9042c946…): owner-pay's Auto pay
-- facts (days_until_due) and check stay, and collection_method is kept once, validated as R4 says. On
-- sql/zella_location_number_billing.sql's version (owner-pay not applied yet) it refuses with "apply
-- sql/zella_stripe_owner_pay.sql first". Takes the billing chain lock first (docs/admin/DEPLOY_ORDER.md).
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_billing_chain', 0));   -- the billing chain lock: one apply or rollback of the chain at a time (docs/admin/DEPLOY_ORDER.md)

do $$
declare s text; d text;
  known constant jsonb := '{
    "public.zella_extra_line_begin(uuid)": ["2f04981582edfc0397c520e6ef19fcb4", "3fbf1b0438b2f4b34453d211c676b8b8"],
    "public.zella_owner_extra_lines(uuid)": ["5874e40d83783f223efe3c3e0c5ce619", "cf5d80069bbab6fc7920d5c3963f141e"],
    "public.zella_owner_extra_line_refresh(uuid,uuid)": ["6954a03643c8493d506cf566add47f4e", "1170573cf178d920a5a28c024d48cdd6"],
    "public.zella_stripe_after_extra_update(billing_outbox)": ["8168dc9ccd1c45119e0a342e6418ee3b", "68cc835f35c305ef2bce824e20a83bc3"],
    "public.zella_stripe_after_extra_void(billing_outbox)": ["21e2c7371b530b45f94c617ab5c13396", "f148ea9afca1930880d9af9dee14f6c9"],
    "public.zella_extra_line_refund_late(uuid,jsonb,jsonb,text)": ["dea23097fe31b6d521ec5280b4f5a6f1", "9fe76b8ab6ed22322960858a9b951e94"],
    "public.zella_stripe_grant_extra_line(jsonb,jsonb)": ["294fb958ef93bb5177a4947f3a3af74a", "f21244ecaff60ef4cd4283fac8fd4966"],
    "public.zella_extra_line_invoice_trg()": ["b59ca9cc3b0210275641764de0a9767f", "b00b2095e3726cf67b92321084389364"],
    "public.zella_stripe_on_invoice_payment_action_required(billing_events,jsonb)": ["a20c53a31d29fd9a6c5562e1936f0edf", "79fba1e1a20dfa10a25a6243421722f8"],
    "public.zella_stripe_on_invoice_payment_failed(billing_events,jsonb)": ["ea433b09813c3176bb3b408dba00794f", "34d69f1abca531e6b669a6ef86e656ab"],
    "public.zella_stripe_on_customer_subscription_updated(billing_events,jsonb)": ["9042c946437586ef1d83865854cb3221", "e64306267ea6a37c57961973e2575d95"],
    "public.zella_extra_line_end(uuid,text)": ["d539c9d572e4e5e1d2494cb4650f71cc", "29f33d6cc100414429503af11ba3072d"],
    "public.zella_stripe_after_schedule(billing_outbox)": ["fb36544d84d2ebdba043712a3d506212", "7d2aa47f22bcdcac52cb4f524782d9fd"],
    "public.zella_extra_line_expire_due()": ["1f40db5171934fe4b4ccf2891ffcebdd", "67edec3cd15d5c80a55bc5b03b62bd94"]
  }';
  dropped constant jsonb := '{
    "public.zella_owner_extra_line_confirm(uuid,uuid)": "d4c09131013f6e60d687fec1aaf9629b"
  }';
  owned constant jsonb := '{
    "public.zella_extra_auto_debit_on(uuid)": "a278b9bfd02cf1e80cef37cb0159db4c",
    "public.zella_extra_attempt_key(jsonb)": "a2fe8926c1ddc1084c27323826a3c3ea",
    "public.zella_extra_line_void_stray(billing_extra_lines,text)": "800d72303151c553603841cb58d66720",
    "public.zella_extra_line_invoice_problem(jsonb,text)": "9d1e5cb376370a14ddbf18d9eb7bd94e",
    "public.zella_extra_line_refund_payment(uuid,jsonb,jsonb,text,text)": "d2f3fdb42944e7403e6f986efb865798",
    "public.zella_extra_schedule_phases(billing_plan_changes)": "bc72e3c0db99da7539faef3717897249",
    "public.zella_owner_extra_line_confirm(uuid,uuid,bigint)": "9bd772d2e29d395e956b450bbfdfacd0",
    "public.zella_stripe_failed_extra_void(billing_outbox)": "6ee5653e2567d45b68af05efd3f3d669",
    "public.zella_stripe_failed_extra_schedule(billing_outbox)": "2e06eb4b28250b3eacbe60c34bb079ad"
  }';
begin
  if to_regclass('public.billing_extra_lines') is null or to_regprocedure('public.zella_extra_line_withdraw(uuid,text)') is null
     or to_regprocedure('public.zella_stripe_payment_problem(billing_events,jsonb,text)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_location_number_billing.sql first';
  end if;
  -- the order (4 Dec 2026): owner-pay first; this file builds on its customer.subscription.updated
  if md5(pg_get_functiondef('public.zella_stripe_on_customer_subscription_updated(billing_events,jsonb)'::regprocedure)) = '2fb9b5068310359f6e63b2188a26b961' then
    raise exception 'VERSION_MISMATCH: apply sql/zella_stripe_owner_pay.sql first (this file builds on its zella_stripe_on_customer_subscription_updated)';
  end if;
  for s in select jsonb_object_keys(known) loop
    d := pg_get_functiondef(s::regprocedure);
    if md5(d) = known -> s ->> 0 then
      insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_extra_line_money_rules', s, d, md5(d))
      on conflict (migration, signature) do nothing;
    elsif md5(d) <> known -> s ->> 1 then raise exception 'VERSION_MISMATCH: % is not a version this file was written for', s;
    end if;
  end loop;
  for s in select jsonb_object_keys(dropped) loop
    if to_regprocedure(s) is not null then
      d := pg_get_functiondef(s::regprocedure);
      if md5(d) <> dropped ->> s then raise exception 'VERSION_MISMATCH: % is not a version this file was written for', s; end if;
      insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_extra_line_money_rules', s, d, md5(d))
      on conflict (migration, signature) do nothing;
    end if;
  end loop;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'VERSION_MISMATCH: % is not the version this file makes', s;
    end if;
  end loop;
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 1. The attempt key (R1) and the VOID_FAILED reason (R5): expand only (DB-6)
-- ---------------------------------------------------------------------------------------------------------------
alter table public.billing_extra_lines add column if not exists attempt_no integer not null default 0;
alter table public.billing_extra_lines add column if not exists attempt_key text;
create unique index if not exists billing_extra_lines_attempt_key on public.billing_extra_lines (attempt_key) where attempt_key is not null;
alter table public.billing_extra_lines drop constraint if exists billing_extra_lines_failure_code_check;
alter table public.billing_extra_lines add constraint billing_extra_lines_failure_code_check
  check (failure_code in ('PAYMENT_FAILED', 'PAYMENT_NEEDS_ACTION', 'PAYMENT_NOT_COMPLETED', 'STRIPE_REFUSED', 'NOT_PAID',
                          'CANCELLED_BY_OWNER', 'LATE_PAYMENT_REFUNDED', 'LOCATION_NOT_CREATED', 'VOID_FAILED'));

-- ---------------------------------------------------------------------------------------------------------------
-- 2. Helpers (server only)
-- ---------------------------------------------------------------------------------------------------------------
-- R4: automatic payment is on unless Stripe told us otherwise (Checkout always starts charge_automatically).
create or replace function public.zella_extra_auto_debit_on(p_business uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select coalesce(s.metadata ->> 'collection_method', 'charge_automatically') = 'charge_automatically'
                     from public.subscriptions s where s.business_id = p_business and s.provider = 'stripe'), false);
$$;

-- R1: the attempt key a Stripe invoice carries ("<line id>:<n>"), or null when it carries none or a malformed one.
create or replace function public.zella_extra_attempt_key(o jsonb) returns text
language sql immutable security definer set search_path = public as $$
  select k from (select coalesce(o #>> '{parent,subscription_details,metadata,zella_extra_attempt}', o #>> '{subscription_details,metadata,zella_extra_attempt}') k) t
   where k ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}:[0-9]{1,9}$';
$$;

-- R2: an invoice that will never be granted (its line is cancelled, or it belongs to an earlier attempt) is voided at
-- once. A paid, void or finished one is left: a payment is refunded when its event arrives.
create or replace function public.zella_extra_line_void_stray(x public.billing_extra_lines, p_invoice text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if x.id is null or p_invoice is null or p_invoice !~ '^in_[A-Za-z0-9_]{1,250}$' then return; end if;
  if x.status = 'cancelling' and x.stripe_invoice_id = p_invoice then return; end if;   -- its own void is already on its way
  if exists (select 1 from public.billing_invoices i where i.stripe_invoice_id = p_invoice and i.status in ('paid', 'void', 'uncollectible', 'deleted')) then return; end if;
  perform public.zella_billing_outbox_add(x.business_id, 'extra_void', 'extra_void:' || x.id || ':' || p_invoice, 'POST', '/v1/invoices/' || p_invoice || '/void',
    '{}'::jsonb, 'extra_line', x.id);
  perform public.zella_extra_line_audit(x, 'billing.extra_line_stray_invoice_void', null, jsonb_build_object('invoice', p_invoice, 'attempt_key', x.attempt_key));
end $$;

-- R1, R2: a failed or unfinished payment of an extra line invoice, found by its attempt key (never by Price alone). The
-- current attempt says why; a cancelled line's or an earlier attempt's open invoice is voided at once.
create or replace function public.zella_extra_line_invoice_problem(o jsonb, p_code text) returns void
language plpgsql security definer set search_path = public as $$
declare v_key text := public.zella_extra_attempt_key(o); v_biz uuid; x public.billing_extra_lines;
begin
  if v_key is null then return; end if;
  select business_id into v_biz from public.billing_invoices where stripe_invoice_id = o ->> 'id';
  select * into x from public.billing_extra_lines where id = split_part(v_key, ':', 1)::uuid and business_id = v_biz for update;
  if x.id is null then return; end if;
  if x.attempt_key = v_key and x.status in ('confirmed', 'payment_failed') and (x.stripe_invoice_id is null or x.stripe_invoice_id = o ->> 'id') then
    update public.billing_extra_lines set status = 'payment_failed', failure_code = p_code, stripe_invoice_id = o ->> 'id', updated_at = now() where id = x.id;
  elsif x.status in ('cancelled', 'cancelling') or x.attempt_key is distinct from v_key then
    perform public.zella_extra_line_void_stray(x, o ->> 'id');
  end if;
end $$;

-- A payment for something that will not be added: refunded through the refund flow (once per payment), a person
-- alerted, and with a revert key the item put back to the lines really active (a withdrawn line). Without one (an
-- earlier attempt, while the current one may be at Stripe) the item is left for the person to check. The line itself is
-- left as it is (the caller decides).
create or replace function public.zella_extra_line_refund_payment(p_line uuid, o jsonb, b jsonb, p_code text, p_revert_key text) returns uuid
language plpgsql security definer set search_path = public as $$
declare x public.billing_extra_lines; s public.subscriptions; p public.payments; v_ref uuid; v_q integer; v_item text; v_amount bigint := coalesce((o ->> 'amount_paid')::bigint, 0);
begin
  select * into x from public.billing_extra_lines where id = p_line for update;
  select * into s from public.subscriptions where business_id = x.business_id;
  select * into p from public.payments where provider = 'stripe' and business_id = x.business_id and external_payment_id = coalesce(b ->> 'payment_intent', o ->> 'id');
  if v_amount > 0 and p.id is not null and p.external_payment_id like 'pi_%'
     and not exists (select 1 from public.billing_refunds f where f.payment_id = p.id and f.kind = 'error') then
    insert into public.billing_refunds (business_id, payment_id, kind, amount_minor, status, reason, decided_at)
    values (x.business_id, p.id, 'error', v_amount, 'sending', 'Paid after the extra line was withdrawn: refunded automatically (' || p_code || ')', now())
    returning id into v_ref;
    perform public.zella_billing_outbox_add(x.business_id, 'refund', 'refund:' || v_ref, 'POST', '/v1/refunds',
      jsonb_build_object('payment_intent', p.external_payment_id, 'amount', v_amount, 'metadata', jsonb_build_object('refund_id', v_ref, 'business_id', x.business_id)), 'refund', v_ref);
  end if;
  -- Stripe applied the pending update when it was paid: the item goes back to the lines that are really active
  v_item := (select l #>> '{parent,subscription_item_details,subscription_item}' from jsonb_array_elements(o #> '{lines,data}') l
              where l #>> '{parent,subscription_item_details,subscription_item}' is not null limit 1);
  select count(*) into v_q from public.billing_extra_lines where business_id = x.business_id and stripe_price = x.stripe_price and status = 'active';
  if v_item is not null and p_revert_key is not null then
    perform public.zella_billing_outbox_add(x.business_id, 'extra_revert', p_revert_key, 'POST', '/v1/subscriptions/' || s.external_subscription_id,
      jsonb_build_object('items', jsonb_build_array(case when v_q > 0 then jsonb_build_object('id', v_item, 'quantity', v_q) else jsonb_build_object('id', v_item, 'deleted', true) end),
        'proration_behavior', 'none'), 'extra_line', x.id);
  end if;
  perform public.zella_platform_alert('billing_extra_late_payment', 'A payment arrived for an extra that was not added',
    case when p_revert_key is null then 'It was for an earlier payment attempt. It is refunded automatically. Check the refund, and the subscription item''s quantity at Stripe by hand.'
         else 'It is refunded automatically and the subscription item is put back. Check the refund and the item at Stripe.' end, 'urgent', x.business_id,
    'extra_late:' || x.id || ':' || (o ->> 'id'), jsonb_build_object('line_id', x.id, 'invoice', o ->> 'id', 'amount_minor', v_amount, 'refund_id', v_ref, 'reason_code', p_code));
  perform public.zella_extra_line_audit(x, 'billing.extra_line_late_payment_refunded', null, jsonb_build_object('amount_minor', v_amount, 'refund_id', v_ref, 'invoice', o ->> 'id', 'reason_code', p_code));
  return v_ref;
end $$;

-- R7: a downgrade schedule's two phases, each with the business's active extra items (a phase lists every item).
create or replace function public.zella_extra_schedule_phases(c public.billing_plan_changes) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_array(
    jsonb_build_object('items', jsonb_build_array(jsonb_build_object('price', o.stripe_id, 'quantity', 1)) || e.items, 'start_date', extract(epoch from s.current_period_start)::bigint, 'end_date', extract(epoch from s.current_period_end)::bigint),
    jsonb_build_object('items', jsonb_build_array(jsonb_build_object('price', n.stripe_id, 'quantity', 1)) || e.items, 'iterations', 1))
    from public.subscriptions s
    cross join lateral (select stripe_id from public.billing_stripe_links where local_id = c.from_plan_id and local_kind = 'plan_price') o
    cross join lateral (select stripe_id from public.billing_stripe_links where local_id = c.to_plan_id and local_kind = 'plan_price') n
    cross join lateral (select coalesce(jsonb_agg(jsonb_build_object('price', p, 'quantity', q) order by p), '[]'::jsonb) items
                          from (select stripe_price p, count(*) q from public.billing_extra_lines where business_id = c.business_id and status = 'active' group by stripe_price) t) e
   where s.id = c.subscription_id;
$$;

-- ---------------------------------------------------------------------------------------------------------------
-- 3. The attempt: begin (R1, R4), the owner's list, confirm (R3) and refresh
-- ---------------------------------------------------------------------------------------------------------------
-- Starts (or restarts) the Stripe side of an approved line, as before, with a new attempt key and no current invoice
-- (R1). Automatic payment off: no quote; an approved line waits, any other refuses AUTO_DEBIT_OFF (R4).
create or replace function public.zella_extra_line_begin(p_line uuid) returns public.billing_extra_lines
language plpgsql security definer set search_path = public as $$
declare x public.billing_extra_lines; s public.subscriptions; v_old text;
begin
  select * into x from public.billing_extra_lines where id = p_line for update;
  if x.id is null or x.status not in ('approved', 'previewed', 'payment_failed') then return x; end if;
  v_old := x.status;
  if not public.zella_payments_live() then
    if x.status <> 'approved' then raise exception 'PAYMENTS_NOT_LIVE'; end if;
    update public.billing_extra_lines set status = 'dry_run', updated_at = now() where id = x.id returning * into x;
    perform public.zella_extra_line_audit(x, 'billing.extra_line_dry_run', v_old, jsonb_build_object('note', 'payments are off: nothing sent to Stripe'));
    return x;
  end if;
  select * into s from public.subscriptions where business_id = x.business_id and provider = 'stripe' for update;
  if s.id is null or s.status <> 'active' or s.metadata ->> 'stripe_item' is null then raise exception 'NO_ACTIVE_SUBSCRIPTION'; end if;
  if s.billing_interval <> 'monthly' then raise exception 'YEARLY_NOT_BUILT'; end if;
  if exists (select 1 from public.billing_plan_changes c where c.subscription_id = s.id and c.status in ('preparing', 'previewed', 'confirmed', 'scheduled')
               and not (c.status = 'previewed' and c.preview_expires_at <= now())) then
    raise exception 'PLAN_CHANGE_OPEN';
  end if;
  -- R4: never a quote while automatic payment is off (Stripe's pending update needs charge_automatically)
  if not public.zella_extra_auto_debit_on(x.business_id) then
    if x.status = 'approved' then return x; end if;
    raise exception 'AUTO_DEBIT_OFF';
  end if;
  if exists (select 1 from public.billing_extra_lines o where o.business_id = x.business_id and o.id <> x.id
               and o.status in ('preparing', 'previewed', 'confirmed', 'payment_failed', 'cancelling')) then
    if x.status = 'approved' then return x; end if;
    raise exception 'LINE_CHANGE_OPEN';
  end if;
  -- R1: a new attempt, its own key, no invoice bound yet (an earlier attempt's invoice is never granted to this one)
  update public.billing_extra_lines set status = 'preparing', subscription_id = s.id, failure_code = null, proration_date = null, preview_total_minor = null,
         preview_expires_at = null, stripe_items = null, quantity_after = null, stripe_invoice_id = null,
         attempt_no = attempt_no + 1, attempt_key = id || ':' || (attempt_no + 1), updated_at = now()
   where id = x.id returning * into x;
  perform public.zella_extra_line_next(x.id);
  select * into x from public.billing_extra_lines where id = x.id;
  return x;
end $$;

create or replace function public.zella_owner_extra_lines(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_tz text; v_plan bigint; v_auto boolean;
begin
  perform public.zella_onboarding_authorize(p_business_id, false, false);
  select b.timezone into v_tz from public.businesses b where b.id = p_business_id;
  select k.expected_amount_minor into v_plan from public.subscriptions s join public.billing_stripe_links k on k.stripe_id = s.metadata ->> 'stripe_price' and k.kind = 'price'
   where s.business_id = p_business_id and s.provider = 'stripe' and k.business_id = p_business_id;
  v_auto := public.zella_extra_auto_debit_on(p_business_id);
  return jsonb_build_object('business_id', p_business_id, 'currency', 'USD', 'time_zone', v_tz, 'payments_live', public.zella_payments_live(),
    'auto_debit_on', v_auto,
    'plan_monthly_minor', v_plan, 'extras_monthly_minor', coalesce((select sum(price_cents) from public.billing_extra_lines where business_id = p_business_id and status = 'active'), 0),
    'items', coalesce((select jsonb_agg(jsonb_build_object(
        'line_id', x.id, 'kind', x.kind, 'what', public.zella_extra_line_label(x), 'location_id', x.location_id,
        'stage', case when x.status in ('approved', 'preparing', 'previewed', 'confirmed', 'payment_failed') then 'waiting_for_payment'
                      when x.status = 'requested' then 'waiting_for_approval' when x.status = 'cancelling' then 'cancelling'
                      when x.status = 'ending' and x.ends_at <= now() then 'ended' else x.status end,
        'status', case when x.status = 'previewed' and x.preview_expires_at <= now() then 'preview_expired' else x.status end,
        -- R4: an approved line waits for automatic payment to be turned on
        'reason_code', coalesce(x.failure_code, case when x.status = 'approved' and not v_auto then 'AUTO_DEBIT_OFF' end),
        'monthly_price_minor', x.price_cents,
        'amount_today_minor', case when x.status in ('previewed', 'confirmed', 'payment_failed') then x.preview_total_minor end,
        -- R3: the quote the owner sees, passed back to confirm
        'quote_id', case when x.status in ('previewed', 'confirmed', 'payment_failed') then x.proration_date end,
        'confirm_by', case when x.status = 'previewed' then x.preview_expires_at end, 'pay_by', x.pay_by, 'ends_at', x.ends_at,
        'pay_url', case when x.status = 'payment_failed' and x.failure_code = 'PAYMENT_NEEDS_ACTION' then
                          (select i.hosted_invoice_url from public.billing_invoices i where i.stripe_invoice_id = x.stripe_invoice_id and i.business_id = p_business_id) end,
        -- none is offered past pay_by: each would refuse there (PREVIEW_EXPIRED, REQUEST_EXPIRED)
        'can_confirm', x.status = 'previewed' and x.preview_expires_at > now() and x.pay_by > now() and v_auto,
        'can_refresh', v_auto and x.pay_by > now() and (x.status = 'approved' or (x.status = 'previewed' and x.preview_expires_at <= now())
                       or (x.status = 'payment_failed' and (x.failure_code in ('PAYMENT_NOT_COMPLETED', 'STRIPE_REFUSED')
                                                            or (x.failure_code = 'PAYMENT_FAILED' and x.stripe_invoice_id is null)))),
        'can_retry', x.status = 'payment_failed' and x.failure_code in ('PAYMENT_FAILED', 'PAYMENT_NEEDS_ACTION') and x.stripe_invoice_id is not null and x.pay_by > now(),
        'can_cancel', x.status in ('approved', 'preparing', 'previewed', 'confirmed', 'payment_failed'),
        'created_at', x.created_at) order by x.created_at desc)
      from (select * from public.billing_extra_lines where business_id = p_business_id
               and status in ('requested', 'approved', 'preparing', 'previewed', 'confirmed', 'payment_failed', 'cancelling', 'active', 'ending')
            union all
            (select * from public.billing_extra_lines where business_id = p_business_id and status in ('dry_run', 'cancelled', 'ended')
              order by created_at desc limit 50)) x), '[]'::jsonb));
end $$;

-- R3: the business owner confirms the quote they saw (its proration time, quote_id). Another quote: QUOTE_CHANGED.
drop function if exists public.zella_owner_extra_line_confirm(uuid, uuid);
create or replace function public.zella_owner_extra_line_confirm(p_business_id uuid, p_line_id uuid, p_quote bigint) returns jsonb
language plpgsql security definer set search_path = public as $$
declare x public.billing_extra_lines; s public.subscriptions; v_q integer;
begin
  perform public.zella_onboarding_authorize(p_business_id, true, true);
  if not public.zella_payments_live() then raise exception 'PAYMENTS_NOT_LIVE'; end if;
  if p_quote is null then raise exception 'INVALID_INPUT'; end if;
  select * into x from public.billing_extra_lines where id = p_line_id and business_id = p_business_id for update;
  if x.id is null then raise exception 'NOT_FOUND'; end if;
  if x.status = 'confirmed' and x.proration_date = p_quote then return jsonb_build_object('line_id', x.id, 'status', x.status, 'changed', false); end if;
  if x.status in ('preparing', 'previewed', 'confirmed', 'payment_failed') and x.proration_date is distinct from p_quote then raise exception 'QUOTE_CHANGED'; end if;
  if x.status <> 'previewed' then raise exception 'INVALID_INPUT'; end if;
  -- read on the wall clock, after the line's lock: a confirm that waited past a deadline is refused
  if x.preview_expires_at <= clock_timestamp() or x.pay_by <= clock_timestamp() then raise exception 'PREVIEW_EXPIRED'; end if;
  if not public.zella_extra_auto_debit_on(x.business_id) then raise exception 'AUTO_DEBIT_OFF'; end if;   -- R4
  if exists (select 1 from public.billing_plan_changes c where c.subscription_id = x.subscription_id and c.status in ('preparing', 'previewed', 'confirmed', 'scheduled')
               and not (c.status = 'previewed' and c.preview_expires_at <= now())) then raise exception 'PLAN_CHANGE_OPEN'; end if;
  -- the subscription must still be what the preview priced
  select count(*) into v_q from public.billing_extra_lines where business_id = x.business_id and stripe_price = x.stripe_price and status = 'active';
  if v_q + 1 <> x.quantity_after then raise exception 'PREVIEW_EXPIRED'; end if;
  select * into s from public.subscriptions where id = x.subscription_id;
  update public.billing_extra_lines set status = 'confirmed', confirmed_by = auth.uid(), confirmed_at = now(), updated_at = now() where id = x.id returning * into x;
  -- R1: the attempt key rides on the subscription's metadata, so Stripe's invoice for this update carries it
  perform public.zella_billing_outbox_add(x.business_id, 'extra_update', 'extra:' || x.id || ':' || x.proration_date, 'POST', '/v1/subscriptions/' || s.external_subscription_id,
    jsonb_build_object('items', x.stripe_items, 'proration_behavior', 'always_invoice', 'proration_date', x.proration_date, 'payment_behavior', 'pending_if_incomplete',
      'metadata', jsonb_build_object('zella_extra_attempt', x.attempt_key)),
    'extra_line', x.id);
  perform public.zella_extra_line_audit(x, 'billing.extra_line_confirmed', 'previewed', jsonb_build_object('amount_today_minor', x.preview_total_minor, 'attempt_key', x.attempt_key));
  return jsonb_build_object('line_id', x.id, 'status', 'confirmed', 'changed', true);
end $$;

-- A fresh amount, as before; with automatic payment off it refuses AUTO_DEBIT_OFF (R4).
create or replace function public.zella_owner_extra_line_refresh(p_business_id uuid, p_line_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare x public.billing_extra_lines;
begin
  perform public.zella_onboarding_authorize(p_business_id, true, true);
  if not public.zella_payments_live() then raise exception 'PAYMENTS_NOT_LIVE'; end if;
  select * into x from public.billing_extra_lines where id = p_line_id and business_id = p_business_id for update;
  if x.id is null then raise exception 'NOT_FOUND'; end if;
  if x.pay_by <= now() then raise exception 'REQUEST_EXPIRED'; end if;
  if not (x.status = 'approved' or (x.status = 'previewed' and x.preview_expires_at <= now())
          or (x.status = 'payment_failed' and (x.failure_code in ('PAYMENT_NOT_COMPLETED', 'STRIPE_REFUSED')
                                               or (x.failure_code = 'PAYMENT_FAILED' and x.stripe_invoice_id is null)))) then
    raise exception 'INVALID_INPUT';
  end if;
  x := public.zella_extra_line_begin(x.id);
  if x.status = 'approved' then
    if not public.zella_extra_auto_debit_on(x.business_id) then raise exception 'AUTO_DEBIT_OFF'; end if;
    raise exception 'LINE_CHANGE_OPEN';
  end if;
  perform public.zella_extra_line_audit(x, 'billing.extra_line_refreshed', null, jsonb_build_object('attempt_key', x.attempt_key));
  return jsonb_build_object('line_id', x.id, 'status', x.status);
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 4. Stripe's answers (R1, R2, R5)
-- ---------------------------------------------------------------------------------------------------------------
-- The update was accepted: its invoice is bound to the line only for the line's current attempt (R1). An invoice for
-- a cancelled line, or for an earlier attempt, is voided at once (R2).
create or replace function public.zella_stripe_after_extra_update(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
declare x public.billing_extra_lines; v_inv text := coalesce(r.response #>> '{latest_invoice,id}', r.response ->> 'latest_invoice');
  v_key text := r.body #>> '{metadata,zella_extra_attempt}';
begin
  if v_inv is null or v_inv !~ '^in_' then return; end if;
  select * into x from public.billing_extra_lines where id = r.local_id for update;
  if x.id is null then return; end if;
  if v_key is not null and x.attempt_key = v_key and x.status in ('confirmed', 'payment_failed') then
    update public.billing_extra_lines set stripe_invoice_id = v_inv, updated_at = now() where id = x.id and stripe_invoice_id is null;
    return;
  end if;
  if x.status = 'cancelled' and x.attempt_key = v_key then
    update public.billing_extra_lines set stripe_invoice_id = v_inv, updated_at = now() where id = x.id and stripe_invoice_id is null returning * into x;
  end if;
  perform public.zella_extra_line_void_stray(x, v_inv);
end $$;

-- A void Stripe accepted: the line it was for is cancelled (only for the line's own invoice; a stray invoice's void
-- changes nothing else).
create or replace function public.zella_stripe_after_extra_void(r public.billing_outbox) returns void
language sql security definer set search_path = public as $$
  update public.billing_extra_lines set status = 'cancelled', closed_at = coalesce(closed_at, now()), updated_at = now()
   where id = r.local_id and status = 'cancelling' and r.path = '/v1/invoices/' || stripe_invoice_id || '/void';
$$;

-- R5: a void Stripe refused: the line goes to cancelled with reason VOID_FAILED, and an admin is told to void the
-- invoice by hand in Stripe. A payment that still arrives for it is refunded (R2).
create or replace function public.zella_stripe_failed_extra_void(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
declare x public.billing_extra_lines; v_inv text := substring(r.path from '^/v1/invoices/([^/]+)/void$'); v_old text;
begin
  select * into x from public.billing_extra_lines where id = r.local_id for update;
  if x.id is null then return; end if;
  v_old := x.failure_code;
  if x.status = 'cancelling' and x.stripe_invoice_id = v_inv then
    update public.billing_extra_lines set status = 'cancelled', failure_code = 'VOID_FAILED', closed_at = coalesce(closed_at, now()), updated_at = now()
     where id = x.id returning * into x;
    perform public.zella_extra_line_audit(x, 'billing.extra_line_void_failed', 'cancelling', jsonb_build_object('invoice', v_inv, 'withdrawn_for', v_old));
  end if;
  perform public.zella_platform_alert('billing_extra_void_failed', 'An extra line invoice could not be voided at Stripe',
    'Void invoice ' || v_inv || ' by hand in Stripe so it can''t be paid. If it is paid first, the payment is refunded automatically.', 'urgent', x.business_id,
    'extra_void_failed:' || r.id, jsonb_build_object('line_id', x.id, 'invoice', v_inv, 'error', left(r.error, 150)));
end $$;

-- the hourly sweep (sql/zella_location_number_billing.sql), as before, and it settles a void left held (R5, review of #188)
create or replace function public.zella_extra_line_expire_due() returns integer
language plpgsql security definer set search_path = public as $$
declare v uuid; x public.billing_extra_lines; n integer := 0; v_ended integer; r public.billing_outbox;
begin
  for v in select id from public.billing_extra_lines where status in ('approved', 'preparing', 'previewed', 'confirmed', 'payment_failed') and pay_by <= now()
             order by pay_by limit 200 for update skip locked loop
    x := public.zella_extra_line_withdraw(v, 'NOT_PAID');
    perform public.zella_billing_email(x.business_id, 'E13', x.id::text, '1', jsonb_strip_nulls(jsonb_build_object('what', public.zella_extra_line_label(x),
      'date', public.zella_business_time_text(x.business_id, x.pay_by, false))));
    n := n + 1;
  end loop;
  update public.billing_extra_lines set status = 'ended', closed_at = now(), updated_at = now() where status = 'ending' and ends_at <= now();
  get diagnostics v_ended = row_count;
  -- a void left held without its failure step (the reply was lost past Stripe's idempotency window, so the claim held
  -- it): settled like a refused void (R5), so the line never stays cancelling with no way out
  for r in select b.* from public.billing_outbox b join public.billing_extra_lines l on l.id = b.local_id and l.business_id = b.business_id
            where b.kind = 'extra_void' and b.local_kind = 'extra_line' and b.status = 'held' and l.status = 'cancelling'
              and b.path = '/v1/invoices/' || l.stripe_invoice_id || '/void'   -- the void of the line's current invoice only
            order by b.created_at limit 200 loop
    perform public.zella_stripe_failed_extra_void(r);
    n := n + 1;
  end loop;
  return n + v_ended;
end $$;

-- R7: Stripe refused the schedule update after a release: a person removes the extra from the next phase by hand.
create or replace function public.zella_stripe_failed_extra_schedule(r public.billing_outbox) returns void
language sql security definer set search_path = public as $$
  select public.zella_platform_alert('billing_extra_schedule_failed', 'A released extra is still in a scheduled downgrade',
    'Remove it from the next phase of subscription schedule ' || substring(r.path from '^/v1/subscription_schedules/([^/]+)$') || ' by hand in Stripe, so it isn''t billed again.',
    'urgent', r.business_id, 'extra_schedule_failed:' || r.id, jsonb_build_object('line_id', r.local_id));
$$;

-- A failed payment no longer finds its line by Price: only the invoice already bound to the line (R1). Lines found
-- by their attempt key are handled in zella_extra_line_invoice_problem.
create or replace function public.zella_extra_line_invoice_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.status = 'payment_failed' and new.billing_reason = 'subscription_update' then
    update public.billing_extra_lines x set status = 'payment_failed', failure_code = 'PAYMENT_FAILED', updated_at = now()
     where x.business_id = new.business_id and x.status = 'confirmed' and x.stripe_invoice_id = new.stripe_invoice_id;
  end if;
  return null;
end $$;

-- invoice.payment_failed: the same handling as before, then the extra line it belongs to (by attempt key).
create or replace function public.zella_stripe_on_invoice_payment_failed(e public.billing_events, o jsonb) returns text
language plpgsql security definer set search_path = public as $$
declare v text;
begin
  v := public.zella_stripe_payment_problem(e, o, 'failed');
  if v = 'applied' then perform public.zella_extra_line_invoice_problem(o, 'PAYMENT_FAILED'); end if;
  return v;
end $$;

-- invoice.payment_action_required: the same, and the line says the bank is waiting for the owner.
create or replace function public.zella_stripe_on_invoice_payment_action_required(e public.billing_events, o jsonb) returns text
language plpgsql security definer set search_path = public as $$
declare v text;
begin
  v := public.zella_stripe_payment_problem(e, o, 'action');
  if v = 'applied' then perform public.zella_extra_line_invoice_problem(o, 'PAYMENT_NEEDS_ACTION'); end if;
  return v;
end $$;

-- A withdrawn line's payment: refunded, the item put back, the line cancelled with the reason (as before).
create or replace function public.zella_extra_line_refund_late(p_line uuid, o jsonb, b jsonb, p_code text) returns void
language plpgsql security definer set search_path = public as $$
declare x public.billing_extra_lines;
begin
  perform public.zella_extra_line_refund_payment(p_line, o, b, p_code, 'extra_revert:' || p_line);
  update public.billing_extra_lines set status = 'cancelled', failure_code = p_code, stripe_invoice_id = o ->> 'id', closed_at = coalesce(closed_at, now()), updated_at = now()
   where id = p_line returning * into x;
end $$;

-- invoice.paid for an extra line: found by the invoice's attempt key, never by Price alone (R1); granted only for the
-- line's current attempt, paid at the previewed total, on or before pay_by by Stripe's own paid time (R6).
create or replace function public.zella_stripe_grant_extra_line(o jsonb, b jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare v_biz uuid := (b ->> 'business_id')::uuid; x public.billing_extra_lines; r public.location_requests; l jsonb; v_price text; v_prices text[] := '{}'; v_item text; v_loc uuid;
  al jsonb; v_key text := public.zella_extra_attempt_key(o); v_paid timestamptz;
begin
  for l in select * from jsonb_array_elements(o #> '{lines,data}') loop
    v_price := coalesce(l #>> '{pricing,price_details,price}', l #>> '{price,id}');
    if not exists (select 1 from public.billing_stripe_links k where k.stripe_id = v_price and k.kind = 'price' and k.business_id = v_biz
                     and k.local_kind in ('extra_location_price', 'extra_phone_number_price')) then
      raise exception 'BINDING: a line that is not an extra line price of this business';
    end if;
    v_prices := v_prices || v_price;
    v_item := coalesce(v_item, l #>> '{parent,subscription_item_details,subscription_item}');
  end loop;
  -- a second event for this invoice: already added or refunded, nothing again (BIL-3)
  if exists (select 1 from public.billing_extra_lines where business_id = v_biz and stripe_invoice_id = o ->> 'id' and status in ('active', 'ending', 'ended', 'cancelled')
               and (status <> 'cancelled' or failure_code in ('LATE_PAYMENT_REFUNDED', 'LOCATION_NOT_CREATED'))) then
    return;
  end if;
  if v_key is null then raise exception 'BINDING: an extra line invoice without its attempt key'; end if;
  select * into x from public.billing_extra_lines where id = split_part(v_key, ':', 1)::uuid and business_id = v_biz for update;
  if x.id is null then raise exception 'BINDING: an extra line invoice with no line waiting for it'; end if;
  if x.status in ('cancelling', 'cancelled') then
    -- paid after the line was withdrawn (never paid in 7 days, cancelled, or a void Stripe refused): refunded, never added
    perform public.zella_extra_line_refund_late(x.id, o, b, 'LATE_PAYMENT_REFUNDED');
    return;
  end if;
  if x.attempt_key is distinct from v_key or x.status not in ('confirmed', 'payment_failed') then
    -- an earlier attempt's invoice: never granted; refunded once, the current attempt left as it is
    perform public.zella_extra_line_refund_payment(x.id, o, b, 'EARLIER_ATTEMPT', null);
    return;
  end if;
  -- R6: Stripe's paid time decides, never when we heard of it
  v_paid := to_timestamp(nullif(o #>> '{status_transitions,paid_at}', '')::double precision);
  if v_paid is null then raise exception 'BINDING: a paid extra line invoice without Stripe''s paid time'; end if;
  if x.pay_by is not null and v_paid > x.pay_by then
    -- paid late: what the hourly sweep does at pay_by (NOT_PAID, "Nothing was added"), then the refund
    x := public.zella_extra_line_withdraw(x.id, 'NOT_PAID');
    perform public.zella_billing_email(x.business_id, 'E13', x.id::text, '1', jsonb_strip_nulls(jsonb_build_object('what', public.zella_extra_line_label(x),
      'date', public.zella_business_time_text(x.business_id, x.pay_by, false))));
    perform public.zella_extra_line_refund_late(x.id, o, b, 'LATE_PAYMENT_REFUNDED');
    return;
  end if;
  if (o ->> 'total')::bigint is distinct from x.preview_total_minor then raise exception 'BINDING: invoice total % but the preview said %', o ->> 'total', x.preview_total_minor; end if;
  if exists (select 1 from unnest(v_prices) p where p <> x.stripe_price) then raise exception 'BINDING: a line that is not this extra line''s price'; end if;
  v_loc := x.location_id;
  if x.kind = 'extra_location' then
    select * into r from public.location_requests where id = x.request_id for update;
    perform 1 from public.businesses where id = v_biz for update;
    al := public.zella_location_limits(v_biz, (public.zella_billing_plan_current(v_biz)).tier, (public.zella_billing_plan_current(v_biz)).locations);
    begin
      if al ->> 'most' is not null and (select count(*) from public.locations where business_id = v_biz and status <> 'closed') >= (al ->> 'most')::int then
        raise exception 'LOCATION_LIMIT_REACHED';
      end if;
      v_loc := public.zella_location_create(v_biz, r.name, r.time_zone, r.address, r.copy_from, r.requested_by, true);
    exception when raise_exception or unique_violation then
      perform public.zella_extra_line_refund_late(x.id, o, b, 'LOCATION_NOT_CREATED');
      return;
    end;
    update public.location_requests set location_id = v_loc where id = r.id;
    perform public.zella_actor_audit(null, 'location.extra_added', 'location', v_loc, v_biz, null,
      jsonb_build_object('status', 'setting_up', 'request_id', r.id, 'line_id', x.id, 'by', 'paid_invoice'));
  end if;
  update public.billing_extra_lines set status = 'active', location_id = v_loc, stripe_invoice_id = o ->> 'id', stripe_item = coalesce(v_item, stripe_item),
         failure_code = null, activated_at = now(), updated_at = now()
   where id = x.id returning * into x;
  perform public.zella_extra_line_audit(x, 'billing.extra_line_added', 'confirmed', jsonb_build_object('paid_minor', (o ->> 'amount_paid')::bigint, 'invoice', o ->> 'id',
    'attempt_key', v_key, 'paid_at', v_paid));
  perform public.zella_notify_owners(v_biz, 'extra_added', 'Added to your plan', public.zella_extra_line_label(x) || ' is on your plan now and on every monthly bill.', 'info', 'settings');
  perform public.zella_billing_email(v_biz, 'E11', x.id::text, '1', jsonb_strip_nulls(jsonb_build_object('what', public.zella_extra_line_label(x),
    'monthly', public.zella_usd_text(x.price_cents), 'newTotal', public.zella_usd_text(public.zella_extra_monthly_total(v_biz)),
    'date', public.zella_business_time_text(v_biz, x.activated_at, false))));
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 5. Ending (R7) and the subscription record (R4)
-- ---------------------------------------------------------------------------------------------------------------
-- As before; and when a downgrade is scheduled, its schedule is updated too, so the next phase lists only the extras
-- still active (R7).
create or replace function public.zella_extra_line_end(p_line uuid, p_reason text) returns public.billing_extra_lines
language plpgsql security definer set search_path = public as $$
declare x public.billing_extra_lines; s public.subscriptions; v_q integer; c public.billing_plan_changes;
begin
  select * into x from public.billing_extra_lines where id = p_line for update;
  if x.id is null or x.status <> 'active' then return x; end if;
  -- a change of this Price is waiting at Stripe: its quantity would undo this one; end it once that is settled
  if exists (select 1 from public.billing_extra_lines o where o.business_id = x.business_id and o.stripe_price = x.stripe_price and o.status in ('confirmed', 'payment_failed', 'cancelling')) then
    raise exception 'EXTRA_CHARGE_PENDING';
  end if;
  -- one release at a time per business (the same order as the paid grant: the line, then the business), so this count
  -- sees an end another release just committed and two releases never both send the same quantity
  perform 1 from public.businesses where id = x.business_id for update;
  -- each end sends this Price's whole quantity: while an earlier end or revert of the Price is still on its way to
  -- Stripe, a second one could arrive first and be undone. One at a time per Price (an add in flight is refused above;
  -- a held command waits for a person and is not sent again, so it does not block)
  if exists (select 1 from public.billing_outbox b join public.billing_extra_lines o on o.id = b.local_id and o.business_id = b.business_id
              where b.business_id = x.business_id and b.local_kind = 'extra_line' and b.kind in ('extra_revert', 'extra_end')
                and b.status in ('pending', 'sending', 'retry_wait') and o.stripe_price = x.stripe_price) then
    raise exception 'EXTRA_CHARGE_PENDING';
  end if;
  select * into s from public.subscriptions where id = x.subscription_id;
  update public.billing_extra_lines set status = 'ending', ended_by = auth.uid(), end_reason = left(btrim(p_reason), 300), updated_at = now(),
         ends_at = coalesce(s.current_period_end, (public.zella_billing_period_bounds(x.business_id, now()) ->> 'to')::timestamptz)
   where id = x.id returning * into x;
  select count(*) into v_q from public.billing_extra_lines where business_id = x.business_id and stripe_price = x.stripe_price and status = 'active';
  if x.stripe_item is not null then
    -- paid to the period end already: the quantity drops now without proration (no refund, not on later bills)
    perform public.zella_billing_outbox_add(x.business_id, 'extra_end', 'extra_end:' || x.id, 'POST', '/v1/subscriptions/' || s.external_subscription_id,
      jsonb_build_object('items', jsonb_build_array(case when v_q > 0 then jsonb_build_object('id', x.stripe_item, 'quantity', v_q) else jsonb_build_object('id', x.stripe_item, 'deleted', true) end),
        'proration_behavior', 'none'), 'extra_line', x.id);
  else
    perform public.zella_platform_alert('billing_extra_end_manual', 'An extra line ended but its Stripe item is not known',
      'Lower the item at Stripe by hand so the next bill does not include it.', 'urgent', x.business_id, 'extra_end:' || x.id, jsonb_build_object('line_id', x.id));
  end if;
  -- R7: a scheduled downgrade lists every item in both phases: send the phases again without this extra (the current
  -- phase as the subscription now is, nothing prorated), so the next phase can't bring it back
  select * into c from public.billing_plan_changes where subscription_id = s.id and status in ('preparing', 'scheduled') and stripe_schedule_id is not null
   order by created_at desc limit 1;
  if c.id is not null then
    perform public.zella_billing_outbox_add(x.business_id, 'extra_schedule', 'extra_schedule:' || x.id || ':' || c.id, 'POST', '/v1/subscription_schedules/' || c.stripe_schedule_id,
      jsonb_build_object('end_behavior', 'release', 'proration_behavior', 'none', 'phases', public.zella_extra_schedule_phases(c)), 'extra_line', x.id);
  end if;
  perform public.zella_extra_line_audit(x, 'billing.extra_line_ending', 'active', jsonb_build_object('ends_at', x.ends_at, 'reason', x.end_reason, 'schedule_updated', c.id is not null));
  perform public.zella_billing_email(x.business_id, 'E12', x.id::text, '1', jsonb_strip_nulls(jsonb_build_object('what', public.zella_extra_line_label(x),
    'endDate', public.zella_business_time_text(x.business_id, x.ends_at, false))));
  return x;
end $$;

-- zella_stripe_after_schedule: as before; the phases come from zella_extra_schedule_phases (ARC-7), the same body.
create or replace function public.zella_stripe_after_schedule(r public.billing_outbox) returns void
language plpgsql security definer set search_path = public as $$
declare c public.billing_plan_changes;
begin
  select * into c from public.billing_plan_changes where id = r.local_id for update;
  if r.path = '/v1/subscription_schedules' then
    perform public.zella_stripe_link_add(r.stripe_id, 'schedule', r.business_id, (r.response ->> 'livemode')::boolean, 'plan_change', c.id, null);
    update public.billing_plan_changes set stripe_schedule_id = r.stripe_id, updated_at = now() where id = c.id returning * into c;
    perform public.zella_billing_outbox_add(c.business_id, 'schedule', 'downgrade:' || c.id || ':phases', 'POST', '/v1/subscription_schedules/' || r.stripe_id,
      jsonb_build_object('end_behavior', 'release', 'phases', public.zella_extra_schedule_phases(c)), 'plan_change', c.id);
  else
    update public.billing_plan_changes set status = 'scheduled', updated_at = now() where id = c.id and status = 'preparing';
    perform public.zella_notify_owners(c.business_id, 'plan_downgrade', 'Your plan changes at your next renewal', 'Your current plan stays until the end of this period.', 'info', 'settings');
  end if;
end $$;

-- zella_stripe_on_customer_subscription_updated: as owner-pay makes it, and Stripe's collection_method is kept (R4): once,
-- only charge_automatically or send_invoice (owner-pay recorded it unchecked); days_until_due and the Auto pay check stay.
create or replace function public.zella_stripe_on_customer_subscription_updated(e public.billing_events, o jsonb) returns text
language plpgsql security definer set search_path = public as $$
declare l public.billing_stripe_links := public.zella_stripe_link(o ->> 'id', 'subscription'); s public.subscriptions; v_to text; v_plan jsonb; i jsonb;
begin
  if l.stripe_id is null then raise exception 'WAITING: subscription % is not linked yet', o ->> 'id'; end if;
  select * into s from public.subscriptions where business_id = l.business_id for update;
  if s.id is null then raise exception 'WAITING: no local subscription'; end if;
  if s.external_subscription_id is distinct from o ->> 'id' then return 'ignored'; end if;   -- an earlier, replaced Stripe subscription
  if s.billing_event_at is not null and e.event_created_at < s.billing_event_at then return 'older'; end if;
  select it into v_plan from jsonb_array_elements(coalesce(o #> '{items,data}', '[]'::jsonb)) it
   where exists (select 1 from public.billing_stripe_links k where k.stripe_id = coalesce(it #>> '{price,id}', it ->> 'price') and k.kind = 'price'
                   and k.business_id = l.business_id and k.local_kind = 'plan_price') limit 1;
  if v_plan is null and jsonb_array_length(coalesce(o #> '{items,data}', '[]'::jsonb)) = 1 then v_plan := o #> '{items,data,0}'; end if;
  -- the saved card's brand and last 4 digits only, when Stripe sent the payment method (never more, NN-9)
  update public.subscriptions set metadata = (case when jsonb_typeof(o -> 'default_payment_method') = 'object' then metadata - 'card_brand' - 'card_last4' else metadata end)
           || jsonb_strip_nulls(jsonb_build_object('card_brand', left(o #>> '{default_payment_method,card,brand}', 20),
                                                   'card_last4', substring(o #>> '{default_payment_method,card,last4}' from '^[0-9]{4}$')))
   where id = s.id;
  update public.subscriptions set metadata = metadata || jsonb_strip_nulls(jsonb_build_object('stripe_status', o ->> 'status',
           'cancel_at_period_end', (o ->> 'cancel_at_period_end')::boolean, 'stripe_trial_end', o ->> 'trial_end',
           'default_payment_method', coalesce(o #>> '{default_payment_method,id}', o ->> 'default_payment_method'),
           'days_until_due', (o ->> 'days_until_due')::int, 'stripe_item', v_plan ->> 'id', 'stripe_price', coalesce(v_plan #>> '{price,id}', v_plan ->> 'price'),
           -- R4: automatic payment on or off, as Stripe has it
           'collection_method', case when o ->> 'collection_method' in ('charge_automatically', 'send_invoice') then o ->> 'collection_method' end)),
         billing_event_at = greatest(coalesce(billing_event_at, e.event_created_at), e.event_created_at), updated_at = now()
   where id = s.id;
  for i in select * from jsonb_array_elements(coalesce(o #> '{items,data}', '[]'::jsonb)) loop
    update public.billing_extra_lines set stripe_item = i ->> 'id', updated_at = now()
     where business_id = l.business_id and stripe_price = coalesce(i #>> '{price,id}', i ->> 'price') and stripe_item is null and status in ('active', 'ending');
  end loop;
  v_to := case o ->> 'status' when 'past_due' then 'past_due' when 'unpaid' then 'past_due' else null end;   -- active comes only from a paid invoice
  if v_to is not null and s.status <> v_to and public.zella_subscription_transition_ok(s.status, v_to) then
    update public.subscriptions set status = v_to, past_due_since = coalesce(past_due_since, now()) where id = s.id;
  end if;
  perform public.zella_stripe_cancel_check(e, o);   -- the owner's latest cancel choice against Stripe's
  perform public.zella_stripe_autopay_check(e, o);   -- the owner's latest Auto pay choice against Stripe's
  -- a scheduled downgrade has taken effect once Stripe bills its lower Price: it is finished, and no longer blocks a change
  update public.billing_plan_changes c set status = 'applied', updated_at = now()
   where c.subscription_id = s.id and c.status = 'scheduled'
     and exists (select 1 from public.billing_stripe_links k where k.local_id = c.to_plan_id and k.local_kind = 'plan_price'
                  and k.stripe_id = coalesce(v_plan #>> '{price,id}', v_plan ->> 'price'));
  update public.billing_events set business_id = l.business_id, subscription_id = s.id where id = e.id;
  return 'applied';
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 6. Who may run what (SEC-6, SEC-7)
-- ---------------------------------------------------------------------------------------------------------------
do $$ declare f text; begin
  foreach f in array array['zella_extra_auto_debit_on(uuid)', 'zella_extra_attempt_key(jsonb)', 'zella_extra_line_void_stray(billing_extra_lines,text)',
    'zella_extra_line_invoice_problem(jsonb,text)', 'zella_extra_line_refund_payment(uuid,jsonb,jsonb,text,text)', 'zella_extra_schedule_phases(billing_plan_changes)',
    'zella_stripe_failed_extra_void(billing_outbox)', 'zella_stripe_failed_extra_schedule(billing_outbox)', 'zella_extra_line_begin(uuid)',
    'zella_stripe_after_extra_update(billing_outbox)', 'zella_stripe_after_extra_void(billing_outbox)', 'zella_extra_line_refund_late(uuid,jsonb,jsonb,text)',
    'zella_stripe_grant_extra_line(jsonb,jsonb)', 'zella_extra_line_invoice_trg()', 'zella_stripe_on_invoice_payment_action_required(billing_events,jsonb)',
    'zella_stripe_on_invoice_payment_failed(billing_events,jsonb)', 'zella_stripe_on_customer_subscription_updated(billing_events,jsonb)',
    'zella_extra_line_end(uuid,text)', 'zella_stripe_after_schedule(billing_outbox)'] loop
    execute format('revoke execute on function public.%s from public, anon, authenticated', f);
    execute format('grant execute on function public.%s to service_role', f);
  end loop;
  foreach f in array array['zella_owner_extra_lines(uuid)', 'zella_owner_extra_line_confirm(uuid,uuid,bigint)', 'zella_owner_extra_line_refresh(uuid,uuid)'] loop
    execute format('revoke execute on function public.%s from public, anon', f);
    execute format('grant execute on function public.%s to authenticated, service_role', f);
  end loop;
end $$;

-- the replaced functions must now be exactly this file's (a typo in a guard list above would otherwise go unnoticed)
do $$
declare s text; known constant jsonb := '{
    "public.zella_extra_line_begin(uuid)": "3fbf1b0438b2f4b34453d211c676b8b8",
    "public.zella_owner_extra_lines(uuid)": "cf5d80069bbab6fc7920d5c3963f141e",
    "public.zella_owner_extra_line_refresh(uuid,uuid)": "1170573cf178d920a5a28c024d48cdd6",
    "public.zella_stripe_after_extra_update(billing_outbox)": "68cc835f35c305ef2bce824e20a83bc3",
    "public.zella_stripe_after_extra_void(billing_outbox)": "f148ea9afca1930880d9af9dee14f6c9",
    "public.zella_extra_line_refund_late(uuid,jsonb,jsonb,text)": "9fe76b8ab6ed22322960858a9b951e94",
    "public.zella_stripe_grant_extra_line(jsonb,jsonb)": "f21244ecaff60ef4cd4283fac8fd4966",
    "public.zella_extra_line_invoice_trg()": "b00b2095e3726cf67b92321084389364",
    "public.zella_stripe_on_invoice_payment_action_required(billing_events,jsonb)": "79fba1e1a20dfa10a25a6243421722f8",
    "public.zella_stripe_on_invoice_payment_failed(billing_events,jsonb)": "34d69f1abca531e6b669a6ef86e656ab",
    "public.zella_stripe_on_customer_subscription_updated(billing_events,jsonb)": "e64306267ea6a37c57961973e2575d95",
    "public.zella_extra_line_end(uuid,text)": "29f33d6cc100414429503af11ba3072d",
    "public.zella_stripe_after_schedule(billing_outbox)": "7d2aa47f22bcdcac52cb4f524782d9fd",
    "public.zella_extra_line_expire_due()": "67edec3cd15d5c80a55bc5b03b62bd94",
    "public.zella_extra_auto_debit_on(uuid)": "a278b9bfd02cf1e80cef37cb0159db4c",
    "public.zella_extra_attempt_key(jsonb)": "a2fe8926c1ddc1084c27323826a3c3ea",
    "public.zella_extra_line_void_stray(billing_extra_lines,text)": "800d72303151c553603841cb58d66720",
    "public.zella_extra_line_invoice_problem(jsonb,text)": "9d1e5cb376370a14ddbf18d9eb7bd94e",
    "public.zella_extra_line_refund_payment(uuid,jsonb,jsonb,text,text)": "d2f3fdb42944e7403e6f986efb865798",
    "public.zella_extra_schedule_phases(billing_plan_changes)": "bc72e3c0db99da7539faef3717897249",
    "public.zella_owner_extra_line_confirm(uuid,uuid,bigint)": "9bd772d2e29d395e956b450bbfdfacd0",
    "public.zella_stripe_failed_extra_void(billing_outbox)": "6ee5653e2567d45b68af05efd3f3d669",
    "public.zella_stripe_failed_extra_schedule(billing_outbox)": "2e06eb4b28250b3eacbe60c34bb079ad"
  }';
begin
  for s in select jsonb_object_keys(known) loop
    if md5(pg_get_functiondef(s::regprocedure)) <> known ->> s then raise exception 'VERSION_MISMATCH: % after the change is not this file''s version', s; end if;
  end loop;
end $$;

commit;
