#!/bin/bash
# The plan bill 7 days before the renewal date with automatic payment off (owner decision D-138, 5 Dec 2026;
# docs/PAYMENTS_ARCHITECTURE.md A7.2, A17 G-03), sql/zella_prepaid_bills.sql. Stripe is never called here: each command's
# answer is recorded as the billing worker would record it, and each Stripe event is a made up object applied through
# the real pipeline. The same flow against the local fake Stripe: fake_flow_test.ts (run at the end).
# Checks: before (no early bill exists); apply, twice, rollback exact, twice, apply again; the sweep issues one bill per
# business and period for the WHOLE recurring renewal (plan + active extra lines), never for auto pay on, cancelling,
# more than 7 days ahead, an unknown price (alert); the chain invoice -> item -> credit -> finalize, one key each, each
# step once even when an after-send runs twice; C1 says auto pay is off; reminders 3 days and 1 day before (C5), once;
# unpaid at the renewal: stopped, Stripe's $0 renewal opens nothing and sends no email; paid late: the period opens at
# once; paid early: no stop in the one-hour gap, the $0 renewal opens the period; a renewal that differs from the bill
# and a manual invoice that isn't ours are held; auto pay turned on, cancel at period end and a withdrawal mid-chain;
# a finalize refused or lost (the bill failed, an urgent alert, credit and draft removed, the normal renewal invoice is
# the bill; the renewal used the credit first; paid before the void: the credit kept or re-created, or a late alert); server only; the rollback refuses while a bill exists
# CodeAnt chat findings: the cleanup one command at a time, credit first (F); the credit delete's refusal classes (D); held
# replies of the credit, item, credit delete and re-created credit (B, C); the customer in the subscription's mode (G); a
# disputed subscription's renewal (A, proof that it was already handled); a new helper changed by hand (E, H).
# CodeAnt round 5: a bill withdrawn while its invoice, item or finalize is on its way, then refused or its reply lost.
# CodeAnt round 8: a refused credit on a withdrawn bill; an extra line price the binder refuses; the renewal with usage
# opens on invoice.finalized, a $0 renewal and replays grant once (CodeAnt P1 on #689); with the early bill unpaid,
# a $0 renewal on invoice.finalized opens no period (CodeAnt round 13 on #689).
# and on drift. Isolated server only (QA-1); fake businesses, people and cards (SEC-4). Template ZPG_TEMPLATE (default
# zpc_tpl), database ZT_DB (default zpc_prepaid). ZT_BEFORE=1: the "before" check only (red first, TDD).
set -u
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zpc_tpl}
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/../locations/lib.sh"
loc_build ${ZT_DB:-zpc_prepaid}
M=zella_prepaid_bills
loc_people
# defined before the first apply: every exit after loc_build drops the database (CodeAnt on #708)
fin() { [ -n "${ZT_KEEP:-}" ] && { loc_done; return; }   # ZT_KEEP=1 keeps the database to look at a failure
        "${P[@]}" -d postgres -c "select pg_terminate_backend(pid) from pg_stat_activity where datname = '$DB' and pid <> pg_backend_pid()" > /dev/null
        "${P[@]}" -d postgres -c "drop database if exists \"$DB\"" > /dev/null 2>&1; loc_done; }
for f in "${LOC_FILES[@]}" zella_location_number_billing zella_plan_limits_closed zella_email_intents_one_queue zella_billing_email_fixes \
         zella_stripe_embedded_checkout zella_stripe_owner_pay zella_extra_line_money_rules zella_ai_model_gate zella_payment_stop \
         zella_payment_stop_automations zella_payment_stop_notice zella_payment_stop_renewal; do
  apply $f || { bad "needs $f: $(apply_err $f)"; fin; exit 1; }
done

BA=$(mkbiz 'Test Maple Salon' 'America/Chicago'); BB=$(mkbiz 'Test Birch Salon' 'America/Chicago'); BC=$(mkbiz 'Test Cedar Salon' 'America/Chicago')
BD=$(mkbiz 'Test Dogwood Salon' 'America/Chicago'); BE=$(mkbiz 'Test Elm Salon' 'America/Chicago'); BF=$(mkbiz 'Test Fir Salon' 'America/Chicago')
for b in $BA $BB $BC $BD $BE $BF; do industry "$b" beauty-salon; plan "$b" apex 3 > /dev/null; done
member "$BA" "${U}01" owner > /dev/null; member "$BB" "${U}06" owner > /dev/null
q "update public.platform_settings set value = 'true' where key = 'payments_live'" > /dev/null
# a paying Stripe customer as Checkout leaves it, auto pay as given, renewal in $3 from now
stripe_setup() { # business n collection_method period_end_from_now
  local plan_id; plan_id=$(q "select id from public.business_plans where business_id = '$1' order by version desc limit 1")
  q "select public.zella_stripe_link_add('cus_$2', 'customer', '$1', false); select public.zella_stripe_link_add('sub_$2', 'subscription', '$1', false, 'checkout', null, null);
     select public.zella_stripe_link_add('price_$2', 'price', '$1', false, 'plan_price', '$plan_id', 109900);
     insert into public.subscriptions (business_id, status, billing_interval, provider, external_subscription_id, current_period_start, current_period_end, metadata)
     values ('$1', 'active', 'monthly', 'stripe', 'sub_$2', now() + interval '$4' - interval '30 days', now() + interval '$4',
             jsonb_build_object('stripe_item', 'si_$2', 'stripe_price', 'price_$2', 'collection_method', '$3'));
     select public.zella_billing_open_period('$1', now())" > /dev/null || bad "setup $2"
}
stripe_setup "$BA" A send_invoice '5 days'
stripe_setup "$BB" B send_invoice '6 days'
stripe_setup "$BC" C send_invoice '4 days'
stripe_setup "$BD" D charge_automatically '5 days'
stripe_setup "$BE" E send_invoice '10 days'
stripe_setup "$BF" F send_invoice '5 days'
# A has one active extra number ($15/month) on the subscription
q "select public.zella_stripe_link_add('price_xA', 'price', '$BA', false, 'extra_phone_number_price', null, 1500);
   insert into public.billing_extra_lines (business_id, kind, catalog_version, price_cents, status, reason, requested_by, requested_as, stripe_price, subscription_id,
     location_id, activated_at)
   values ('$BA', 'extra_phone_number', 'v1', 1500, 'active', 'Test extra', '${U}07', 'platform_admin', 'price_xA', (select id from public.subscriptions where business_id = '$BA'),
     (select id from public.locations where business_id = '$BA' order by created_at limit 1), now())" > /dev/null || bad "extra line setup"
# F's plan Price is not linked: no bill may be guessed
q "delete from public.billing_stripe_links where stripe_id = 'price_F'" > /dev/null

# ---- before: the defect (D-138 not built)
[ -z "$(q "select to_regclass('public.prepaid_bills')")" ] && ok "before: no early bill exists, so an auto-pay-off business would be stopped at every renewal" || bad "before"
[ "${ZT_BEFORE:-0}" = 1 ] && { fin; exit 1; }

apply_cycle $M
# ZT_WITH=zella_prepaid_changes: the same checks with G-23 applied on top (it replaces several of these functions)
if [ -n "${ZT_WITH:-}" ]; then apply "$ZT_WITH" && ok "with $ZT_WITH applied on top" || { bad "$ZT_WITH: $(apply_err "$ZT_WITH")"; fin; exit 1; }; fi

# ---- helpers
bill() { q "select $2 from public.prepaid_bills where business_id = '$1'"; }
cmd() { q "select $3 from public.billing_outbox where business_id = '$1' and kind = '$2' order by created_at desc limit 1"; }
ncmd() { q "select count(*) from public.billing_outbox where business_id = '$1' and kind = '$2'"; }
# the worker's answer to this business's waiting command of one kind: id, then extra response json (merged over the body)
sent() { # business kind stripe_id extra_json
  local id; id=$(q "select id from public.billing_outbox where business_id = '$1' and kind = '$2' and status = 'pending' order by created_at limit 1")
  [ -n "$id" ] || { echo none; return; }
  id=$(q "select id from public.zella_billing_outbox_claim(1, '$id')"); [ -n "$id" ] || { echo none; return; }
  q "select public.zella_billing_outbox_result('$id', true, '$3', (select coalesce(body, '{}') - 'metadata' || jsonb_build_object('id', '$3', 'livemode', false) || '${4:-{\}}'::jsonb from public.billing_outbox where id = '$id'),
     null, false, false, (select attempts from public.billing_outbox where id = '$id'))" 2>&1 | tail -1
}
refused() { # business kind [error, as the worker words it]
  local id; id=$(q "select id from public.billing_outbox where business_id = '$1' and kind = '$2' and status = 'pending' order by created_at limit 1")
  id=$(q "select id from public.zella_billing_outbox_claim(1, '$id')")
  q "select public.zella_billing_outbox_result('$id', false, null, '{}', '${3:-invalid_request_error}', false, false, (select attempts from public.billing_outbox where id = '$id'))"
}
# the worker's wording of Stripe's refusal to delete an item already on an invoice (the fake's code; Stripe's real code is
# NOT VERIFIED in test mode, CodeAnt D)
INVOICED='invalid_request_error invoice_not_editable: This invoice item is already on an invoice that is not a draft'
evt() { # type, object json: stored and applied through the pipeline
  local id evn; evn=$(date +%s%N)$RANDOM   # unique per call (a $(...) subshell can't keep a counter)
  q "select public.zella_stripe_event_store(jsonb_build_object('id', 'evt_prepay_$evn', 'type', '$1', 'livemode', false, 'created', extract(epoch from now())::bigint,
     'data', jsonb_build_object('object', (\$j\$$2\$j\$::jsonb) - 'lines')), false)" > /dev/null
  id=$(q "select id from public.billing_events where external_event_id = 'evt_prepay_$evn'")
  q "update public.billing_events set next_attempt_at = now() where id = '$id'" > /dev/null
  q "select public.zella_stripe_apply_event('$id', \$j\$$2\$j\$::jsonb, false)"
}
# a Stripe invoice: id status reason customer sub total paid period_start(epoch) then lines price:amount or item:<id>:amount
inv() {
  python3 - "$@" <<'PY'
import json, sys
i, st, reason, cus, sub, total, paid, start, *lines = sys.argv[1:]
start = int(start); data = []
for l in lines:
    p = l.split(":")
    if p[0] == "item": d = {"amount": int(p[2]), "parent": {"invoice_item_details": {"invoice_item": p[1]}}, "metadata": {}}
    else: d = {"amount": int(p[1]), "quantity": 1, "pricing": {"price_details": {"price": p[0]}}}
    d["period"] = {"start": start, "end": start + 2592000}; data.append(d)
o = {"id": i, "object": "invoice", "status": st, "billing_reason": reason, "customer": cus, "currency": "usd", "livemode": False, "total": int(total),
     "amount_due": int(total), "amount_paid": int(paid), "number": "ZV-" + i[-4:], "period_start": start, "period_end": start,
     "lines": {"data": data, "has_more": False}, "invoice_pdf": "https://invoice.example.com/" + i + ".pdf"}
if sub: o["parent"] = {"subscription_details": {"subscription": sub}}
print(json.dumps(o))
PY
}
epoch() { q "select extract(epoch from $1)::bigint"; }
stop() { q "select coalesce(public.zella_payment_stop('$1') ->> '$2', '')"; }
# moves a business's renewal moment (subscription and bill) to now plus the interval, as time passing would
move() { q "update public.prepaid_bills set period_start = now() + interval '$2' where business_id = '$1';
           update public.subscriptions set current_period_end = now() + interval '$2', current_period_start = now() + interval '$2' - interval '30 days' where business_id = '$1'" > /dev/null; }

# ---- the sweep issues (D-138), for the whole recurring renewal
R=$(srv "select public.zella_prepaid_bill_sweep(50)")
[ "$(bill "$BA" "amount_minor || '|' || jsonb_array_length(lines) || '|' || status")" = "111400|2|issuing" ] \
  && ok "auto pay off, renewal in 5 days: one bill for the whole recurring renewal (plan \$1,099 + extra number \$15)" || bad "issue A: $R / $(bill "$BA" "amount_minor || '|' || lines::text")"
[ "$(bill "$BA" "period_start = (select current_period_end from public.subscriptions where business_id = '$BA')")" = t ] && ok "the bill's period starts at the renewal moment" || bad "period"
EA=$(bill "$BA" "extract(epoch from period_start)::bigint")
[ "$(cmd "$BA" prepay_invoice idempotency_key)" = "prepay:sub_A:$EA:v1:invoice" ] && ok "first command: the invoice, key prepay:<subscription>:<period>:v1:invoice (§8.1)" || bad "key $(cmd "$BA" prepay_invoice idempotency_key)"
[ "$(cmd "$BA" prepay_invoice "body ->> 'collection_method' || '|' || (body ->> 'due_date') || '|' || (body ->> 'pending_invoice_items_behavior') || '|' || (body ->> 'auto_advance')")" = "send_invoice|$EA|exclude|false" ] \
  && ok "the invoice is owner-paid, due on the renewal date, excludes every other pending item, and is not finalized by Stripe on its own" || bad "invoice body"
[ "$(bill "$BB" amount_minor)/$(bill "$BC" amount_minor)" = "109900/109900" ] && ok "plan only when there are no extras" || bad "B C"
[ "$(q "select count(*) from public.prepaid_bills where business_id in ('$BD', '$BE', '$BF')")" = 0 ] && ok "auto pay on, more than 7 days ahead, an unknown price: no bill" || bad "others"
[ "$(q "select count(*) from public.platform_alerts where kind = 'prepaid_bill_blocked' and business_id = '$BF'")" = 1 ] && ok "an unknown price raises an alert, never a guessed bill (SEC-9)" || bad "alert F"
srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
[ "$(q "select count(*) from public.prepaid_bills")/$(ncmd "$BA" prepay_invoice)" = "3/1" ] && ok "the sweep again: no second bill or command (AUT-3)" || bad "twice"
[ "$(q "select count(*) from public.platform_alerts where kind = 'prepaid_bill_blocked' and business_id = '$BF'")" = 1 ] && ok "the alert is not repeated" || bad "alert twice"

# ---- the chain: invoice -> item -> credit -> finalize
[ "$(sent "$BA" prepay_invoice in_A1 '{"status":"draft","customer":"cus_A"}')" = sent ] && [ "$(bill "$BA" "stripe_invoice_id || invoice_state")" = in_A1draft ] \
  && ok "the draft is recorded and linked to the bill" || bad "invoice"
[ "$(cmd "$BA" prepay_item "body ->> 'invoice' || '|' || (body ->> 'amount') || '|' || idempotency_key")" = "in_A1|111400|prepay:sub_A:$EA:v1:item" ] \
  && ok "then the item, attached to that draft, for the whole amount" || bad "item"
[ "$(sent "$BA" prepay_item ii_A1 '{"invoice":"in_A1"}')" = sent ] && [ "$(cmd "$BA" prepay_credit "body ->> 'subscription' || '|' || (body ->> 'amount') || '|' || idempotency_key")" = "sub_A|-111400|prepay:sub_A:$EA:v1:credit" ] \
  && ok "then the credit: minus the same amount, pending on our subscription, before the bill can be paid" || bad "credit cmd"
[ "$(ncmd "$BA" prepay_finalize)" = 0 ] && ok "nothing is finalized before the credit exists" || bad "early finalize"
[ "$(sent "$BA" prepay_credit ii_AC '{"invoice":null}')" = sent ] && [ "$(bill "$BA" credit_status)" = placed ] \
  && [ "$(q "select expected_amount_minor || local_kind from public.billing_stripe_links where stripe_id = 'ii_AC'")" = "-111400prepaid_credit" ] \
  && ok "the credit is placed and linked at minus the amount (signed: the renewal's binding check)" || bad "credit placed"
# the after-send step again (a repeat): never a second credit or finalize
q "select public.zella_stripe_after_prepay_credit(o) from public.billing_outbox o where business_id = '$BA' and kind = 'prepay_credit'" > /dev/null
q "select public.zella_stripe_after_prepay_item(o) from public.billing_outbox o where business_id = '$BA' and kind = 'prepay_item'" > /dev/null
[ "$(ncmd "$BA" prepay_credit)/$(ncmd "$BA" prepay_finalize)" = "1/1" ] && ok "an after-send that runs twice never makes a second credit or finalize (BIL-3)" || bad "twice credit"
[ "$(sent "$BA" prepay_finalize in_A1 '{"status":"open","total":111400,"amount_due":111400}')" = sent ] && [ "$(bill "$BA" "status || invoice_state")" = openopen ] \
  && ok "finalized: the bill is open" || bad "finalize"
# Stripe's invoice.finalized event (fetched): our manual invoice, recorded, C1 with owner-paid words
OA=$(inv in_A1 open manual cus_A '' 111400 0 "$EA" item:ii_A1:111400)
[ "$(evt invoice.finalized "$OA")" = applied ] && [ "$(q "select kind || status from public.billing_invoices where stripe_invoice_id = 'in_A1'")" = manualopen ] && ok "invoice.finalized: recorded as our manual bill" || bad "finalized evt"
[ "$(q "select (data ->> 'autoPayOn') || '|' || (data ->> 'prepaid') || '|' || coalesce(data ->> 'dueDate', '') from public.billing_email_intents where business_id = '$BA' and code = 'C1'")" = "false|true|$(q "select public.zella_business_time_text('$BA', period_start, false) from public.prepaid_bills where business_id = '$BA'")" ] \
  && ok "C1: automatic payment off, with the due date on the business's clock" || bad "C1 $(q "select data from public.billing_email_intents where business_id = '$BA' and code = 'C1'")"
# a failed step holds the bill (C): the outbox raises the alert
sent "$BC" prepay_invoice in_C1 '{"status":"draft","customer":"cus_C"}' > /dev/null; refused "$BC" prepay_item > /dev/null
[ "$(bill "$BC" status)" = held ] && ok "a refused step holds the bill for a person (the outbox alerts)" || bad "held $(bill "$BC" status)"

# ---- reminders (renewal in 2 days: the 3-day notice; then 20 hours: the C5 email)
move "$BA" '2 days'
srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
[ "$(q "select count(*) from public.staff_notifications where business_id = '$BA' and kind = 'prepaid_bill_due'")" -ge 1 ] && [ -n "$(bill "$BA" reminded_3d_at)" ] \
  && [ "$(q "select count(*) from public.billing_email_intents where business_id = '$BA' and code = 'C5'")" = 0 ] && ok "3 days before: an in-app reminder, no email yet" || bad "3d"
move "$BA" '20 hours'
srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null; srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
[ "$(q "select count(*) || (max(data ->> 'autoPayOn')) from public.billing_email_intents where business_id = '$BA' and code = 'C5'")" = 1false ] && ok "1 day before: the C5 email, once" || bad "C5"

# ---- unpaid at the renewal moment (D-137): stopped; Stripe's $0 renewal opens nothing and sends nothing
move "$BA" '-10 minutes'
[ "$(stop "$BA" stopped)/$(stop "$BA" reason)" = true/renewal_unpaid ] && ok "unpaid at the renewal moment: stopped (D-137)" || bad "A stop"
RA=$(inv in_AR paid subscription_cycle cus_A sub_A 0 0 "$(bill "$BA" "extract(epoch from period_start)::bigint")" price_A:109900 price_xA:1500 item:ii_AC:-111400)
[ "$(evt invoice.paid "$RA")" = applied ] && [ "$(bill "$BA" "credit_status || '|' || (renewal_period_end is not null) || '|' || (granted_at is null)")" = "applied|true|true" ] \
  && [ "$(stop "$BA" stopped)" = true ] && ok "Stripe's \$0 renewal with our credit: recorded on the bill, no period opened, still stopped" || bad "R unpaid: $(stop "$BA" stopped) $(bill "$BA" credit_status)"
[ "$(q "select count(*) from public.billing_email_intents where business_id = '$BA' and code in ('C1', 'C3') and dedupe_key like '%in_AR%'")" = 0 ] && ok "no invoice or paid email for the \$0 renewal" || bad "R email"
# paid late: the period opens at once
P0=$(bill "$BA" period_start)
[ "$(evt invoice.paid "$(inv in_A1 paid manual cus_A '' 111400 111400 "$EA" item:ii_A1:111400)")" = applied ] \
  && [ "$(bill "$BA" "status || (paid_at is not null) || (granted_at is not null)")" = paidtruetrue ] \
  && [ "$(q "select current_period_start = '$P0'::timestamptz from public.subscriptions where business_id = '$BA'")" = t ] && [ "$(stop "$BA" stopped)" = false ] \
  && ok "paid after the renewal: the period opens at once and the stop ends (the manual grant)" || bad "late pay $(bill "$BA" status) $(stop "$BA" stopped)"
[ "$(q "select count(*) from public.payments where business_id = '$BA' and amount_minor = 111400 and status = 'succeeded'")" = 1 ] && ok "the payment is recorded once" || bad "payment"
evt invoice.paid "$(inv in_A1 paid manual cus_A '' 111400 111400 "$EA" item:ii_A1:111400)" > /dev/null
[ "$(q "select count(*) from public.payments where business_id = '$BA' and amount_minor = 111400")" = 1 ] && ok "a second event for the same payment changes nothing" || bad "replay"

# ---- paid early (B): no stop in the one-hour gap; the $0 renewal opens the period
for s in invoice item credit finalize; do sent "$BB" prepay_$s $([ $s = credit ] && echo ii_BC || ([ $s = item ] && echo ii_B1 || echo in_B1)) \
  "$(case $s in invoice) echo '{"status":"draft","customer":"cus_B"}';; item) echo '{"invoice":"in_B1"}';; credit) echo '{"invoice":null}';; finalize) echo '{"status":"open","total":109900,"amount_due":109900}';; esac)" > /dev/null; done
EB=$(bill "$BB" "extract(epoch from period_start)::bigint")
evt invoice.finalized "$(inv in_B1 open manual cus_B '' 109900 0 "$EB" item:ii_B1:109900)" > /dev/null
[ "$(evt invoice.paid "$(inv in_B1 paid manual cus_B '' 109900 109900 "$EB" item:ii_B1:109900)")" = applied ] && [ "$(bill "$BB" "status || (granted_at is null)")" = paidtrue ] \
  && [ "$(q "select count(*) from public.staff_notifications where business_id = '$BB' and kind = 'prepaid_bill_paid'")" -ge 1 ] && ok "paid early: recorded, the owner is told, nothing opens before the renewal" || bad "B paid"
move "$BB" '-10 minutes'
[ "$(stop "$BB" stopped)" = false ] && ok "the one-hour gap: renewal moment passed, Stripe's \$0 renewal not here yet, bill paid: not stopped" || bad "gap"
q "update public.prepaid_bills set status = 'open', paid_at = null where business_id = '$BB'" > /dev/null
[ "$(stop "$BB" stopped)" = true ] && ok "the same gap with the bill unpaid: stopped (the check reads the payment)" || bad "gap unpaid"
q "update public.prepaid_bills set status = 'paid', paid_at = now() where business_id = '$BB'" > /dev/null
EB=$(bill "$BB" "extract(epoch from period_start)::bigint")
[ "$(evt invoice.paid "$(inv in_BR paid subscription_cycle cus_B sub_B 0 0 "$EB" price_B:109900 item:ii_BC:-109900)")" = applied ] \
  && [ "$(q "select current_period_start = to_timestamp($EB) from public.subscriptions where business_id = '$BB'")" = t ] && [ -n "$(bill "$BB" granted_at)" ] \
  && ok "Stripe's \$0 renewal with the bill paid: the new period opens" || bad "B renewal"
# a renewal that is not the prepaid amount, and a manual invoice that isn't ours: held for a person
move "$BC" '-10 minutes'
q "update public.prepaid_bills set credit_status = 'placed', stripe_credit_item_id = 'ii_CC' where business_id = '$BC'; select public.zella_stripe_link_add('ii_CC', 'invoice_item', '$BC', false, 'prepaid_credit', (select id from public.prepaid_bills where business_id = '$BC'), -109900)" > /dev/null
EC=$(bill "$BC" "extract(epoch from period_start)::bigint")
q "select public.zella_stripe_link_add('price_C2', 'price', '$BC', false, 'plan_price', (select id from public.business_plans where business_id = '$BC' limit 1), 129900)" > /dev/null
[ "$(evt invoice.paid "$(inv in_CR paid subscription_cycle cus_C sub_C 20000 20000 "$EC" price_C2:129900 item:ii_CC:-109900)")" = quarantined ] && ok "a renewal whose recurring lines differ from the bill is held for a person" || bad "C differ"
q "select public.zella_stripe_link_add('in_Cx', 'invoice', '$BC', false, 'other', null, 5000)" > /dev/null
[ "$(evt invoice.paid "$(inv in_Cx paid manual cus_C '' 5000 5000 "$EC")")" = quarantined ] && ok "any other manual invoice is still held (BINDING), as before" || bad "manual other"

# ---- withdrawals: auto pay turned on, cancel at period end, mid-chain
q "delete from public.prepaid_bills where business_id = '$BC'" > /dev/null 2>&1
q "update public.subscriptions set current_period_end = now() + interval '4 days', current_period_start = now() - interval '26 days', metadata = metadata || '{\"collection_method\":\"send_invoice\"}' where business_id = '$BD';
   update public.subscriptions set current_period_end = now() + interval '5 days' where business_id = '$BE'" > /dev/null
srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
for s in invoice item credit finalize; do sent "$BD" prepay_$s $([ $s = credit ] && echo ii_DC || ([ $s = item ] && echo ii_D1 || echo in_D1)) \
  "$(case $s in invoice) echo '{"status":"draft","customer":"cus_D"}';; item) echo '{"invoice":"in_D1"}';; credit) echo '{"invoice":null}';; finalize) echo '{"status":"open","total":109900,"amount_due":109900}';; esac)" > /dev/null; done
[ "$(bill "$BD" "status || credit_status")" = openplaced ] || bad "D setup $(bill "$BD" "status || credit_status")"
q "update public.subscriptions set metadata = metadata || '{\"collection_method\":\"charge_automatically\"}' where business_id = '$BD'" > /dev/null
[ "$(bill "$BD" "status || '|' || void_reason || '|' || credit_status")" = "voiding|autopay_on|deleting" ] && [ "$(ncmd "$BD" prepay_void)" = 0 ] \
  && [ "$(cmd "$BD" prepay_credit_delete "method || ' ' || path || ' ' || idempotency_key")" = "DELETE /v1/invoiceitems/ii_DC prepay_credit_delete:ii_DC" ] \
  && ok "auto pay turned on, bill unpaid: the credit delete first, the invoice untouched until Stripe answers it (A7.2; CodeAnt F)" || bad "D withdraw $(bill "$BD" "status || '|' || coalesce(void_reason,'') || '|' || credit_status") void $(ncmd "$BD" prepay_void)"
sent "$BD" prepay_credit_delete ii_DC '{"deleted":true}' > /dev/null
[ "$(cmd "$BD" prepay_void idempotency_key)" = "prepay_void:in_D1" ] && ok "the credit deleted: then the void (one command at a time, ARC-4)" || bad "D void queued $(ncmd "$BD" prepay_void)"
sent "$BD" prepay_void in_D1 '{"status":"void"}' > /dev/null
[ "$(bill "$BD" "status || invoice_state || credit_status")" = voidvoiddeleted ] && ok "then void, with no credit left" || bad "D void"
# E: withdrawn mid-chain (only the draft exists): the draft is deleted, the waiting item is never sent
sent "$BE" prepay_invoice in_E1 '{"status":"draft","customer":"cus_E"}' > /dev/null
q "update public.subscriptions set metadata = metadata || '{\"cancel_at_period_end\":true}' where business_id = '$BE'" > /dev/null
[ "$(cmd "$BE" prepay_item status)/$(cmd "$BE" prepay_draft_delete "method || ' ' || path")" = "cancelled/DELETE /v1/invoices/in_E1" ] \
  && ok "cancel at period end mid-chain: the waiting item is cancelled and the draft deleted" || bad "E $(cmd "$BE" prepay_item status)"
sent "$BE" prepay_draft_delete in_E1 '{"deleted":true}' > /dev/null
[ "$(bill "$BE" status)" = void ] && ok "then void" || bad "E void"
# B (paid, renewed): auto pay on changes nothing; A (paid, period opened) cancelling: nothing to withdraw (credit applied)
q "update public.subscriptions set metadata = metadata || '{\"collection_method\":\"charge_automatically\"}' where business_id = '$BB'" > /dev/null
[ "$(bill "$BB" status)" = paid ] && ok "a paid bill keeps its place when auto pay is turned on" || bad "B kept"

# ---- a paid bill, business cancelling before the renewal: credit deleted, refund alert (a Zella Voice owner refunds it, G-08)
q "update public.subscriptions set metadata = metadata || '{\"collection_method\":\"send_invoice\",\"cancel_at_period_end\":false}', current_period_end = now() + interval '3 days',
     current_period_start = now() - interval '27 days', status = 'active' where business_id = '$BD'" > /dev/null
q "delete from public.prepaid_bills where business_id = '$BD'" > /dev/null
srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
ED=$(bill "$BD" "extract(epoch from period_start)::bigint")
for s in invoice item credit finalize; do sent "$BD" prepay_$s $([ $s = credit ] && echo ii_D2C || ([ $s = item ] && echo ii_D2 || echo in_D2)) \
  "$(case $s in invoice) echo '{"status":"draft","customer":"cus_D"}';; item) echo '{"invoice":"in_D2"}';; credit) echo '{"invoice":null}';; finalize) echo '{"status":"open","total":109900,"amount_due":109900}';; esac)" > /dev/null; done
evt invoice.finalized "$(inv in_D2 open manual cus_D '' 109900 0 "$ED" item:ii_D2:109900)" > /dev/null
evt invoice.paid "$(inv in_D2 paid manual cus_D '' 109900 109900 "$ED" item:ii_D2:109900)" > /dev/null
q "update public.subscriptions set metadata = metadata || '{\"cancel_at_period_end\":true}' where business_id = '$BD'" > /dev/null
[ "$(bill "$BD" "status || credit_status")" = paiddeleting ] && [ "$(q "select count(*) from public.platform_alerts where kind = 'prepaid_refund_needed' and business_id = '$BD'")" = 1 ] \
  && ok "paid, then cancel at period end: the credit is deleted and an urgent alert asks for the refund" || bad "D refund $(bill "$BD" "status || credit_status")"

# ---- finalize refused or lost (the lead's condition on credit before finalize): the credit is deleted, the draft
# withdrawn, the bill failed with an urgent alert, and Stripe's normal owner-paid renewal invoice becomes the bill
BG=$(mkbiz 'Test Ginkgo Salon' 'America/Chicago'); BH=$(mkbiz 'Test Hazel Salon' 'America/Chicago'); BI=$(mkbiz 'Test Ivy Salon' 'America/Chicago')
for b in $BG $BH $BI; do industry "$b" beauty-salon; plan "$b" apex 3 > /dev/null; done
stripe_setup "$BG" G send_invoice '5 days'; stripe_setup "$BH" H send_invoice '5 days'; stripe_setup "$BI" I send_invoice '5 days'
srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
chain3() { # business letter: invoice, item and credit answered; finalize waiting
  sent "$1" prepay_invoice "in_${2}1" "{\"status\":\"draft\",\"customer\":\"cus_$2\"}" > /dev/null
  sent "$1" prepay_item "ii_${2}1" "{\"invoice\":\"in_${2}1\"}" > /dev/null; sent "$1" prepay_credit "ii_${2}C" '{"invoice":null}' > /dev/null
}
# a finalize whose reply was lost past Stripe's idempotency window: the claim holds it (no failure step runs there)
lost() { local id; id=$(q "select id from public.billing_outbox where business_id = '$1' and kind = '$2' and status = 'pending'")
  q "select id from public.zella_billing_outbox_claim(1, '$id')" > /dev/null
  q "update public.billing_outbox set first_sent_at = now() - interval '24 hours', lease_until = now() - interval '1 minute' where id = '$id'" > /dev/null
  q "select count(*) from public.zella_billing_outbox_claim(1, '$id')" > /dev/null; q "select status from public.billing_outbox where id = '$id'"; }
nalert() { q "select count(*) from public.platform_alerts where kind = '$2' and business_id = '$1' and severity = 'urgent'"; }
chain3 "$BG" G; chain3 "$BH" H; chain3 "$BI" I
[ "$(bill "$BG" "status || credit_status || invoice_state")/$(ncmd "$BG" prepay_finalize)" = "issuingplaceddraft/1" ] || bad "G setup $(bill "$BG" "status || credit_status || invoice_state")"
# G: Stripe refuses the finalize
refused "$BG" prepay_finalize > /dev/null
[ "$(bill "$BG" "status || '|' || credit_status")" = "failed|deleting" ] && [ "$(nalert "$BG" prepaid_bill_failed)" = 1 ] \
  && ok "finalize refused: the bill is failed and an urgent alert is raised" || bad "G failed $(bill "$BG" "status || '|' || credit_status") $(nalert "$BG" prepaid_bill_failed)"
[ "$(cmd "$BG" prepay_credit_delete "method || ' ' || path || ' ' || idempotency_key")" = "DELETE /v1/invoiceitems/ii_GC prepay_credit_delete:ii_GC" ] && [ "$(ncmd "$BG" prepay_draft_delete)" = 0 ] \
  && ok "the credit delete is queued first (key prepay_credit_delete:<item>); the draft is not touched while the credit may still be pending (CodeAnt F)" || bad "G cleanup $(cmd "$BG" prepay_credit_delete idempotency_key) draft $(ncmd "$BG" prepay_draft_delete)"
sent "$BG" prepay_credit_delete ii_GC '{"deleted":true}' > /dev/null
[ "$(cmd "$BG" prepay_draft_delete "method || ' ' || path || ' ' || idempotency_key")" = "DELETE /v1/invoices/in_G1 prepay_draft_delete:in_G1" ] && [ "$(ncmd "$BG" prepay_item_delete)" = 0 ] \
  && ok "the credit deleted: then the draft delete, and the item waits for it" || bad "G draft after credit $(ncmd "$BG" prepay_draft_delete)"
sent "$BG" prepay_draft_delete in_G1 '{"deleted":true}' > /dev/null
# Stripe may put a deleted draft's item back to pending, where a later invoice would charge it (CodeAnt on #703): it is deleted too
[ "$(cmd "$BG" prepay_item_delete "method || ' ' || path || ' ' || idempotency_key")" = "DELETE /v1/invoiceitems/ii_G1 prepay_item_delete:ii_G1" ] \
  && ok "the draft deleted: its item is deleted too (key prepay_item_delete:<item>), so no later invoice charges it" || bad "G item delete $(ncmd "$BG" prepay_item_delete)"
sent "$BG" prepay_item_delete ii_G1 '{"deleted":true}' > /dev/null
[ -n "$(bill "$BG" item_deleted_at)" ] && ok "Stripe's delete of the item is recorded" || bad "G item deleted"
[ "$(bill "$BG" "status || credit_status || invoice_state")" = faileddeleteddeleted ] && ok "then nothing of the bill is left at Stripe; it stays failed" || bad "G after $(bill "$BG" "status || credit_status || invoice_state")"
srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
[ "$(q "select count(*) from public.prepaid_bills where business_id = '$BG'")/$(ncmd "$BG" prepay_invoice)/$(nalert "$BG" prepaid_bill_failed)" = "1/1/1" ] \
  && ok "the sweep again: no second bill, command or alert for that period" || bad "G sweep again"
q "update public.subscriptions set metadata = metadata || '{\"cancel_at_period_end\":true}' where business_id = '$BG'" > /dev/null
[ "$(bill "$BG" status)/$(ncmd "$BG" prepay_void)" = "failed/0" ] && ok "a failed bill is never withdrawn again" || bad "G withdraw $(bill "$BG" status)"
q "update public.subscriptions set metadata = metadata || '{\"cancel_at_period_end\":false}' where business_id = '$BG'" > /dev/null
# the normal owner-paid renewal invoice is the bill: its C1, the stop until it is paid, then the period
move "$BG" '-10 minutes'; EG=$(bill "$BG" "extract(epoch from period_start)::bigint")
[ "$(evt invoice.finalized "$(inv in_GR open subscription_cycle cus_G sub_G 109900 0 "$EG" price_G:109900)")" = applied ] \
  && [ "$(q "select count(*) || coalesce(max(data ->> 'prepaid'), '') from public.billing_email_intents where business_id = '$BG' and code = 'C1' and dedupe_key like '%in_GR%'")" = 1 ] \
  && ok "Stripe's full-price renewal invoice gets the usual owner-paid C1" || bad "G C1 $(q "select count(*) from public.billing_email_intents where business_id = '$BG' and code = 'C1'")"
[ "$(stop "$BG" stopped)" = true ] && ok "unpaid at the renewal moment: stopped, as with no early bill (D-137)" || bad "G stop"
[ "$(evt invoice.paid "$(inv in_GR paid subscription_cycle cus_G sub_G 109900 109900 "$EG" price_G:109900)")" = applied ] && [ "$(stop "$BG" stopped)" = false ] \
  && [ "$(q "select current_period_start = to_timestamp($EG) from public.subscriptions where business_id = '$BG'")" = t ] \
  && ok "the renewal invoice paid: the new period opens" || bad "G renewal paid $(stop "$BG" stopped)"
# H: the finalize reply is lost; Stripe did finalize it
[ "$(lost "$BH" prepay_finalize)" = held ] && [ "$(bill "$BH" status)" = issuing ] || bad "H lost setup"
srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
[ "$(bill "$BH" "status || '|' || credit_status")" = "failed|deleting" ] && [ "$(nalert "$BH" prepaid_bill_failed)" = 1 ] \
  && [ "$(cmd "$BH" prepay_credit_delete idempotency_key)/$(ncmd "$BH" prepay_draft_delete)" = "prepay_credit_delete:ii_HC/0" ] \
  && ok "finalize lost (held by the outbox): the sweep fails the bill and deletes the credit first" || bad "H failed $(bill "$BH" "status || '|' || credit_status")"
EH=$(bill "$BH" "extract(epoch from period_start)::bigint")
evt invoice.finalized "$(inv in_H1 open manual cus_H '' 109900 0 "$EH" item:ii_H1:109900)" > /dev/null
[ "$(q "select count(*) from public.billing_email_intents where business_id = '$BH' and code = 'C1'")" = 0 ] && ok "no invoice email for a failed bill that Stripe finalized after all" || bad "H C1"
# the renewal used the credit before Stripe deleted it
move "$BH" '-10 minutes'; EH=$(bill "$BH" "extract(epoch from period_start)::bigint")
evt invoice.paid "$(inv in_HR paid subscription_cycle cus_H sub_H 0 0 "$EH" price_H:109900 item:ii_HC:-109900)" > /dev/null
[ "$(nalert "$BH" prepaid_credit_no_bill)" = 1 ] && [ "$(q "select title from public.platform_alerts where kind = 'prepaid_credit_no_bill' and business_id = '$BH'")" = "A renewal was covered by a credit with no bill" ] \
  && ok "the renewal used the credit of a failed bill: an urgent alert, renewal covered by a credit with no bill" || bad "H credit no bill $(nalert "$BH" prepaid_credit_no_bill)"
refused "$BH" prepay_credit_delete "$INVOICED" > /dev/null
[ "$(bill "$BH" credit_status)/$(nalert "$BH" prepaid_credit_no_bill)" = "applied/1" ] && ok "the credit delete then refused as already invoiced: recorded as used, the same alert (not a second)" || bad "H applied $(bill "$BH" credit_status)"
[ "$(cmd "$BH" prepay_draft_delete idempotency_key)" = "prepay_draft_delete:in_H1" ] && ok "the credit settled (used): then the draft delete" || bad "H draft after applied $(ncmd "$BH" prepay_draft_delete)"
refused "$BH" prepay_draft_delete > /dev/null
[ "$(cmd "$BH" prepay_void "method || ' ' || path || ' ' || idempotency_key")" = "POST /v1/invoices/in_H1/void prepay_void:in_H1" ] \
  && ok "the draft was finalized after all (delete refused): the bill is voided instead" || bad "H void $(ncmd "$BH" prepay_void)"
sent "$BH" prepay_void in_H1 '{"status":"void"}' > /dev/null
[ "$(bill "$BH" "status || invoice_state")" = failedvoid ] && ok "the bill is voided and stays failed" || bad "H void done $(bill "$BH" "status || invoice_state")"
# A failed bill that Stripe finalized after all, paid by the owner before our void: the payment is kept, the void is
# not sent, and the credit must be there for the renewal (lead review of a83b2e34: never a double charge).
# I: the credit delete not sent yet: it is cancelled, so the credit stays; the row is paid; the $0 renewal opens the period
BJ=$(mkbiz 'Test Juniper Salon' 'America/Chicago'); BK=$(mkbiz 'Test Kauri Salon' 'America/Chicago')
for b in $BJ $BK; do industry "$b" beauty-salon; plan "$b" apex 3 > /dev/null; done
stripe_setup "$BJ" J send_invoice '5 days'; stripe_setup "$BK" K send_invoice '5 days'
srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
chain3 "$BJ" J; chain3 "$BK" K
lost "$BI" prepay_finalize > /dev/null; srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
EI=$(bill "$BI" "extract(epoch from period_start)::bigint")
evt invoice.finalized "$(inv in_I1 open manual cus_I '' 109900 0 "$EI" item:ii_I1:109900)" > /dev/null
[ "$(evt invoice.paid "$(inv in_I1 paid manual cus_I '' 109900 109900 "$EI" item:ii_I1:109900)")" = applied ] \
  && [ "$(bill "$BI" "status || '|' || (paid_at is not null) || '|' || credit_status || '|' || stripe_credit_item_id")" = "paid|true|placed|ii_IC" ] \
  && [ "$(ncmd "$BI" prepay_void)/$(ncmd "$BI" prepay_draft_delete)/$(cmd "$BI" prepay_credit_delete status)" = 0/0/cancelled ] && [ "$(ncmd "$BI" prepay_credit_r)" = 0 ] \
  && ok "paid while the credit delete waits (no draft delete or void was queued before it): the payment is kept, the delete cancelled, the credit stays, the bill is paid" \
  || bad "I paid $(bill "$BI" "status || '|' || credit_status") $(ncmd "$BI" prepay_void) $(cmd "$BI" prepay_credit_delete status)"
move "$BI" '-10 minutes'; EI=$(bill "$BI" "extract(epoch from period_start)::bigint")
[ "$(evt invoice.paid "$(inv in_IR paid subscription_cycle cus_I sub_I 0 0 "$EI" price_I:109900 item:ii_IC:-109900)")" = applied ] && [ -n "$(bill "$BI" granted_at)" ] \
  && [ "$(stop "$BI" stopped)" = false ] && ok "then Stripe's \$0 renewal opens the period: charged once" || bad "I renewal $(bill "$BI" "credit_status || coalesce(granted_at::text, '-')")"
# J: the credit was already deleted when the owner paid: re-created (key credit_r1), once, and the renewal uses it
lost "$BJ" prepay_finalize > /dev/null; srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
sent "$BJ" prepay_credit_delete ii_JC '{"deleted":true}' > /dev/null; refused "$BJ" prepay_draft_delete > /dev/null
EJ=$(bill "$BJ" "extract(epoch from period_start)::bigint")
evt invoice.paid "$(inv in_J1 paid manual cus_J '' 109900 109900 "$EJ" item:ii_J1:109900)" > /dev/null
[ "$(bill "$BJ" "status || credit_status")" = paiddeleted ] \
  && [ "$(cmd "$BJ" prepay_credit_r "method || ' ' || path || ' ' || (body ->> 'amount') || ' ' || (body ->> 'subscription') || ' ' || idempotency_key")" = "POST /v1/invoiceitems -109900 sub_J prepay:sub_J:$EJ:v1:credit_r1" ] \
  && ok "paid before the void, credit already deleted: the bill is paid and the credit is re-created for the paid amount (key ...:v1:credit_r1)" \
  || bad "J recreate $(bill "$BJ" "status || credit_status") $(cmd "$BJ" prepay_credit_r idempotency_key)"
sent "$BJ" prepay_credit_r ii_JR '{"invoice":null}' > /dev/null
q "select public.zella_stripe_after_prepay_credit_r(o) from public.billing_outbox o where business_id = '$BJ' and kind = 'prepay_credit_r'" > /dev/null
q "select public.zella_prepaid_bill_advance(id) from public.prepaid_bills where business_id = '$BJ'" > /dev/null
[ "$(bill "$BJ" "credit_status || stripe_credit_item_id")/$(ncmd "$BJ" prepay_credit_r)" = "placedii_JR/1" ] \
  && [ "$(q "select expected_amount_minor || local_kind from public.billing_stripe_links where stripe_id = 'ii_JR'")" = "-109900prepaid_credit" ] \
  && ok "the new credit is placed and linked; an after-send or advance again makes no second one (BIL-3)" || bad "J placed $(bill "$BJ" "credit_status || coalesce(stripe_credit_item_id, '-')")"
move "$BJ" '-10 minutes'; EJ=$(bill "$BJ" "extract(epoch from period_start)::bigint")
[ "$(evt invoice.paid "$(inv in_JR paid subscription_cycle cus_J sub_J 0 0 "$EJ" price_J:109900 item:ii_JR:-109900)")" = applied ] && [ -n "$(bill "$BJ" granted_at)" ] \
  && ok "Stripe's \$0 renewal with the re-created credit opens the period: charged once" || bad "J renewal"
# K: paid only after the renewal moment, credit already deleted: too late for a credit; urgent alert, no credit_r
lost "$BK" prepay_finalize > /dev/null; srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
sent "$BK" prepay_credit_delete ii_KC '{"deleted":true}' > /dev/null; refused "$BK" prepay_draft_delete > /dev/null
move "$BK" '-10 minutes'; EK=$(bill "$BK" "extract(epoch from period_start)::bigint")
evt invoice.paid "$(inv in_K1 paid manual cus_K '' 109900 109900 "$EK" item:ii_K1:109900)" > /dev/null
[ "$(bill "$BK" status)/$(ncmd "$BK" prepay_credit_r)/$(nalert "$BK" prepaid_paid_full_renewal)" = "paid/0/1" ] \
  && [ "$(q "select title from public.platform_alerts where kind = 'prepaid_paid_full_renewal' and business_id = '$BK'")" = "Paid early bill, full renewal invoice: refund or void the renewal invoice" ] \
  && ok "paid after the renewal moment with the credit gone: no late credit, an urgent alert to refund or void the renewal invoice" \
  || bad "K late $(bill "$BK" status) $(ncmd "$BK" prepay_credit_r) $(nalert "$BK" prepaid_paid_full_renewal)"

# ---- withdrawn with the item on the draft (CodeAnt on #703): the draft deleted, then its item; void only when both are gone
BL=$(mkbiz 'Test Linden Salon' 'America/Chicago'); BM=$(mkbiz 'Test Magnolia Salon' 'America/Chicago'); BN=$(mkbiz 'Test Neem Salon' 'America/Chicago')
BO=$(mkbiz 'Test Olive Salon' 'America/Chicago'); BP=$(mkbiz 'Test Poplar Salon' 'America/Chicago'); BQ=$(mkbiz 'Test Quince Salon' 'America/Chicago')
for b in $BL $BM $BN $BO $BP $BQ; do industry "$b" beauty-salon; plan "$b" apex 3 > /dev/null; done
for x in L M N O P Q; do eval "stripe_setup \"\$B$x\" $x send_invoice '5 days'"; done
srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
for x in L M N; do eval "b=\$B$x"
  sent "$b" prepay_invoice "in_${x}1" "{\"status\":\"draft\",\"customer\":\"cus_$x\"}" > /dev/null; sent "$b" prepay_item "ii_${x}1" "{\"invoice\":\"in_${x}1\"}" > /dev/null
  q "update public.subscriptions set metadata = metadata || '{\"cancel_at_period_end\":true}' where business_id = '$b'" > /dev/null
  sent "$b" prepay_draft_delete "in_${x}1" '{"deleted":true}' > /dev/null
done
[ "$(bill "$BL" "status || invoice_state")/$(cmd "$BL" prepay_credit status)/$(cmd "$BL" prepay_item_delete "method || ' ' || path")" = "voidingdeleted/cancelled/DELETE /v1/invoiceitems/ii_L1" ] \
  && ok "withdrawn with the item on the draft: the draft deleted, the bill waits while its item is deleted" || bad "L $(bill "$BL" "status || invoice_state") $(ncmd "$BL" prepay_item_delete)"
sent "$BL" prepay_item_delete ii_L1 '{"deleted":true}' > /dev/null
[ "$(bill "$BL" status)" = void ] && ok "then void" || bad "L void $(bill "$BL" status)"
refused "$BM" prepay_item_delete 'invalid_request_error resource_missing: No such invoiceitem' > /dev/null
[ "$(bill "$BM" "status || (item_deleted_at is not null)")/$(nalert "$BM" prepaid_item_pending)" = "voidtrue/0" ] \
  && ok "Stripe says the item is gone (deleted with its draft): recorded as gone, then void" || bad "M $(bill "$BM" "status || (item_deleted_at is not null)")"
refused "$BN" prepay_item_delete > /dev/null
[ "$(bill "$BN" "status || (item_deleted_at is null)")/$(nalert "$BN" prepaid_item_pending)" = "voidingtrue/1" ] \
  && ok "any other refusal: an urgent alert, a person deletes the item; the bill is not called void" || bad "N $(bill "$BN" "status || (item_deleted_at is null)") $(nalert "$BN" prepaid_item_pending)"
# O: auto pay turned on with the bill unpaid, and the renewal used the credit before Stripe deleted it (CodeAnt on #703)
full4() { for s in invoice item credit finalize; do sent "$1" prepay_$s $([ $s = credit ] && echo ii_${2}C || ([ $s = item ] && echo ii_${2}1 || echo in_${2}1)) \
  "$(case $s in invoice) echo "{\"status\":\"draft\",\"customer\":\"cus_$2\"}";; item) echo "{\"invoice\":\"in_${2}1\"}";; credit) echo '{"invoice":null}';; finalize) echo '{"status":"open","total":109900,"amount_due":109900}';; esac)" > /dev/null; done; }
full4 "$BO" O; full4 "$BP" P
q "update public.subscriptions set metadata = metadata || '{\"collection_method\":\"charge_automatically\"}' where business_id in ('$BO', '$BP')" > /dev/null
[ "$(bill "$BO" "status || credit_status")" = voidingdeleting ] || bad "O setup $(bill "$BO" "status || credit_status")"
move "$BO" '-10 minutes'; EO=$(bill "$BO" "extract(epoch from period_start)::bigint")
evt invoice.paid "$(inv in_OR paid subscription_cycle cus_O sub_O 0 0 "$EO" price_O:109900 item:ii_OC:-109900)" > /dev/null
[ "$(nalert "$BO" prepaid_credit_no_bill)" = 1 ] && [ -z "$(q "select current_period_start = to_timestamp($EO) or null from public.subscriptions where business_id = '$BO'")" ] \
  && ok "a bill being withdrawn: the renewal used its credit, nothing is billed: the urgent alert, no period opened" || bad "O no bill $(nalert "$BO" prepaid_credit_no_bill)"
[ "$(ncmd "$BO" prepay_void)" = 0 ] && ok "the invoice is not voided while its credit delete is unanswered (CodeAnt F)" || bad "O void early"
refused "$BO" prepay_credit_delete "$INVOICED" > /dev/null
[ "$(bill "$BO" credit_status)/$(nalert "$BO" prepaid_credit_no_bill)" = "applied/1" ] && [ "$(cmd "$BO" prepay_void idempotency_key)" = "prepay_void:in_O1" ] \
  && ok "the credit delete then refused as already invoiced: recorded as used, the same alert (not a second), then the void" || bad "O applied $(bill "$BO" credit_status) $(ncmd "$BO" prepay_void)"
# Q: a held bill whose credit the renewal used (no step sets held with a credit placed today; set here to prove the alert)
chain3 "$BQ" Q; q "update public.prepaid_bills set status = 'held' where business_id = '$BQ'" > /dev/null
move "$BQ" '-10 minutes'; EQ=$(bill "$BQ" "extract(epoch from period_start)::bigint")
evt invoice.paid "$(inv in_QR paid subscription_cycle cus_Q sub_Q 0 0 "$EQ" price_Q:109900 item:ii_QC:-109900)" > /dev/null
[ "$(nalert "$BQ" prepaid_credit_no_bill)" = 1 ] && ok "a held bill: the renewal used its credit: the same urgent alert" || bad "Q held $(nalert "$BQ" prepaid_credit_no_bill)"
# P: auto pay turned on, then the owner pays the bill before the credit delete is sent (CodeAnt on #703): the credit stays
EP=$(bill "$BP" "extract(epoch from period_start)::bigint")
evt invoice.finalized "$(inv in_P1 open manual cus_P '' 109900 0 "$EP" item:ii_P1:109900)" > /dev/null
[ "$(evt invoice.paid "$(inv in_P1 paid manual cus_P '' 109900 109900 "$EP" item:ii_P1:109900)")" = applied ] \
  && [ "$(bill "$BP" "status || '|' || credit_status || '|' || coalesce(void_reason, '-')")" = "paid|placed|-" ] \
  && [ "$(cmd "$BP" prepay_credit_delete status)/$(ncmd "$BP" prepay_void)/$(nalert "$BP" prepaid_paid_while_withdrawn)" = "cancelled/0/0" ] \
  && ok "paid while the credit delete waits (auto pay turned on): the delete is cancelled (no void was queued before it), the credit stays, the bill is paid" \
  || bad "P $(bill "$BP" "status || '|' || credit_status || '|' || coalesce(void_reason, '-')") $(cmd "$BP" prepay_credit_delete status) $(nalert "$BP" prepaid_paid_while_withdrawn)"
move "$BP" '-10 minutes'; EP=$(bill "$BP" "extract(epoch from period_start)::bigint")
[ "$(evt invoice.paid "$(inv in_PR paid subscription_cycle cus_P sub_P 0 0 "$EP" price_P:109900 item:ii_PC:-109900)")" = applied ] && [ -n "$(bill "$BP" granted_at)" ] \
  && ok "then Stripe's renewal is \$0 with that credit and opens the period: charged once" || bad "P renewal $(bill "$BP" "credit_status || coalesce(granted_at::text, '-')")"

# ---- CodeAnt chat findings on #703 (5 Dec 2026): refusal classes of a credit delete (D), held commands after a lost
# reply (B, C), the customer in the subscription's Stripe mode (G), and a disputed subscription's renewal (A)
BR=$(mkbiz 'Test Rowan Salon' 'America/Chicago'); BS=$(mkbiz 'Test Sumac Salon' 'America/Chicago'); BT=$(mkbiz 'Test Tupelo Salon' 'America/Chicago')
BU=$(mkbiz 'Test Ulmus Salon' 'America/Chicago'); BV=$(mkbiz 'Test Viburnum Salon' 'America/Chicago'); BW=$(mkbiz 'Test Walnut Salon' 'America/Chicago')
BX=$(mkbiz 'Test Xylosma Salon' 'America/Chicago'); BY=$(mkbiz 'Test Yew Salon' 'America/Chicago'); BZ=$(mkbiz 'Test Zelkova Salon' 'America/Chicago')
BAA=$(mkbiz 'Test Acacia Salon' 'America/Chicago')
for b in $BR $BS $BT $BU $BV $BW $BX $BY $BZ $BAA; do industry "$b" beauty-salon; plan "$b" apex 3 > /dev/null; done
# G: Y has a live-mode customer link made first (the oldest link) and its test-mode one; Z has only a live-mode customer
q "select public.zella_stripe_link_add('cus_Ylive', 'customer', '$BY', true)" > /dev/null
for x in R S T U V W X Y Z AA; do eval "stripe_setup \"\$B$x\" $x send_invoice '5 days'"; done
q "delete from public.billing_stripe_links where stripe_id = 'cus_Z'; select public.zella_stripe_link_add('cus_Zlive', 'customer', '$BZ', true)" > /dev/null
srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
[ "$(bill "$BY" stripe_customer_id)" = cus_Y ] && ok "the early bill uses the customer in the subscription's Stripe mode, not the oldest link (CodeAnt G)" || bad "Y customer $(bill "$BY" stripe_customer_id)"
[ "$(q "select count(*) from public.prepaid_bills where business_id = '$BZ'")/$(q "select count(*) from public.platform_alerts where kind = 'prepaid_bill_blocked' and business_id = '$BZ' and detail = 'customer_unknown'")" = "0/1" ] \
  && ok "no customer in the subscription's mode: no bill, the prepaid_bill_blocked alert says customer_unknown (SEC-9)" || bad "Z customer $(q "select count(*) from public.prepaid_bills where business_id = '$BZ'")"
# an item Stripe refused (never created): a later withdrawal deletes the draft as usual
BAB=$(mkbiz 'Test Abelia Salon' 'America/Chicago'); industry "$BAB" beauty-salon; plan "$BAB" apex 3 > /dev/null; stripe_setup "$BAB" AB send_invoice '5 days'
srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
sent "$BAB" prepay_invoice in_AB1 '{"status":"draft","customer":"cus_AB"}' > /dev/null; refused "$BAB" prepay_item > /dev/null
q "update public.subscriptions set metadata = metadata || '{\"cancel_at_period_end\":true}' where business_id = '$BAB'" > /dev/null
[ "$(cmd "$BAB" prepay_draft_delete idempotency_key)/$(nalert "$BAB" prepaid_item_unknown)" = "prepay_draft_delete:in_AB1/0" ] \
  && ok "an item Stripe refused was never created: the withdrawal deletes the draft, no item alert" || bad "AB $(ncmd "$BAB" prepay_draft_delete) $(bill "$BAB" status)"
# a credit Stripe refused (not lost): the bill is held by its failure step; no credit exists
sent "$BAA" prepay_invoice in_AA1 '{"status":"draft","customer":"cus_AA"}' > /dev/null; sent "$BAA" prepay_item ii_AA1 '{"invoice":"in_AA1"}' > /dev/null
refused "$BAA" prepay_credit > /dev/null
# D: the refusal classes of a credit delete
chain3 "$BS" S; chain3 "$BT" T
refused "$BS" prepay_finalize > /dev/null; refused "$BT" prepay_finalize > /dev/null
refused "$BS" prepay_credit_delete 'invalid_request_error resource_missing: No such invoiceitem' > /dev/null
[ "$(bill "$BS" credit_status)/$(cmd "$BS" prepay_draft_delete idempotency_key)" = "deleted/prepay_draft_delete:in_S1" ] \
  && ok "credit delete refused as not found (resource_missing): recorded as deleted, then the draft delete (CodeAnt D)" || bad "S $(bill "$BS" credit_status) $(ncmd "$BS" prepay_draft_delete)"
refused "$BT" prepay_credit_delete 'api_error: An unknown error occurred' > /dev/null
[ "$(bill "$BT" credit_status)/$(nalert "$BT" prepaid_credit_unresolved)/$(ncmd "$BT" prepay_draft_delete)" = "deleting/1/0" ] \
  && ok "credit delete refused for any other reason: the credit stays deleting, an urgent alert, and no draft delete is queued (CodeAnt D, F)" \
  || bad "T $(bill "$BT" credit_status) $(nalert "$BT" prepaid_credit_unresolved) $(ncmd "$BT" prepay_draft_delete)"
# A: a disputed subscription's renewal carrying our credit is checked before the dispute branch
q "update public.subscriptions set status = 'suspended_dispute' where business_id = '$BT'" > /dev/null
move "$BT" '-10 minutes'; ET=$(bill "$BT" "extract(epoch from period_start)::bigint")
evt invoice.paid "$(inv in_TR paid subscription_cycle cus_T sub_T 0 0 "$ET" price_T:109900 item:ii_TC:-109900)" > /dev/null
[ "$(bill "$BT" "credit_status || '|' || coalesce(renewal_invoice_id, '-')")/$(nalert "$BT" prepaid_credit_no_bill)" = "applied|in_TR/1" ] \
  && ok "a disputed subscription's \$0 renewal with the credit of a failed bill: the credit is recorded as used and the urgent alert is raised (CodeAnt A)" \
  || bad "A failed $(bill "$BT" "credit_status || '|' || coalesce(renewal_invoice_id, '-')") $(nalert "$BT" prepaid_credit_no_bill)"
full4 "$BR" R
q "update public.subscriptions set status = 'suspended_dispute' where business_id = '$BR'" > /dev/null
move "$BR" '-10 minutes'; ER=$(bill "$BR" "extract(epoch from period_start)::bigint")
[ "$(evt invoice.paid "$(inv in_RR paid subscription_cycle cus_R sub_R 0 0 "$ER" price_R:109900 item:ii_RC:-109900)")" = applied ] \
  && [ "$(bill "$BR" "credit_status || '|' || coalesce(renewal_invoice_id, '-') || '|' || (granted_at is null)")" = "applied|in_RR|true" ] \
  && [ "$(q "select (current_period_start = to_timestamp($ER)) || '|' || coalesce(metadata ->> 'saved_status', '-') from public.subscriptions where business_id = '$BR'")" = "false|-" ] \
  && ok "a disputed subscription's \$0 renewal with the bill unpaid: the credit and the renewal are recorded on the bill, nothing moves on (CodeAnt A)" \
  || bad "A unpaid $(bill "$BR" "credit_status || '|' || coalesce(renewal_invoice_id, '-')") $(q "select current_period_start = to_timestamp($ER) from public.subscriptions where business_id = '$BR'")"
# C: the credit's reply lost past Stripe's idempotency window
sent "$BU" prepay_invoice in_U1 '{"status":"draft","customer":"cus_U"}' > /dev/null; sent "$BU" prepay_item ii_U1 '{"invoice":"in_U1"}' > /dev/null
[ "$(lost "$BU" prepay_credit)" = held ] || bad "U lost setup"
srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null; srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
[ "$(bill "$BU" "status || '|' || credit_status")/$(nalert "$BU" prepaid_bill_failed)/$(nalert "$BU" prepaid_credit_unknown)/$(ncmd "$BU" prepay_draft_delete)/$(ncmd "$BU" prepay_finalize)" = "failed|unknown/1/1/0/0" ] \
  && [ "$(q "select occurrences from public.platform_alerts where kind = 'prepaid_credit_unknown' and business_id = '$BU'")" = 1 ] \
  && ok "a credit whose reply was lost: the bill fails, the credit is unknown with one urgent alert, nothing is finalized and the draft is left alone (CodeAnt C)" \
  || bad "U $(bill "$BU" "status || '|' || credit_status") $(nalert "$BU" prepaid_bill_failed) $(nalert "$BU" prepaid_credit_unknown) $(ncmd "$BU" prepay_draft_delete)"
move "$BU" '-10 minutes'; EU=$(bill "$BU" "extract(epoch from period_start)::bigint")
[ "$(evt invoice.paid "$(inv in_UR paid subscription_cycle cus_U sub_U 0 0 "$EU" price_U:109900 item:ii_UX:-109900)")" = quarantined ] \
  && ok "a renewal carrying that unrecorded credit is held for a person, never granted on a guess" || bad "U renewal"
# B: an issuing step's reply lost (the item): the bill fails like a lost finalize
sent "$BX" prepay_invoice in_X1 '{"status":"draft","customer":"cus_X"}' > /dev/null
[ "$(lost "$BX" prepay_item)" = held ] || bad "X lost setup"
srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
[ "$(bill "$BX" status)/$(nalert "$BX" prepaid_bill_failed)/$(q "select detail from public.platform_alerts where kind = 'prepaid_bill_failed' and business_id = '$BX'")" = "failed/1/item_lost" ] \
  && ok "an issuing step whose reply was lost (the item): the bill fails with an urgent alert (CodeAnt B)" || bad "X $(bill "$BX" status) $(nalert "$BX" prepaid_bill_failed)"
# the item may exist at Stripe on the draft (CodeAnt on #703, round 16:15): deleting the draft would return it to pending,
# where the renewal would charge it, so the cleanup holds for a person, with the item key and the draft id
srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
EX=$(bill "$BX" "extract(epoch from period_start)::bigint")
[ "$(ncmd "$BX" prepay_draft_delete)/$(nalert "$BX" prepaid_item_unknown)/$(q "select occurrences from public.platform_alerts where kind = 'prepaid_item_unknown' and business_id = '$BX'")" = "0/1/1" ] \
  && [[ "$(q "select detail from public.platform_alerts where kind = 'prepaid_item_unknown' and business_id = '$BX'")" == *"prepay:sub_X:$EX:v1:item"*"in_X1"* ]] \
  && ok "a lost item reply: the draft is not deleted; one urgent alert names the item key and the draft id (delete the draft and its item)" \
  || bad "X item $(ncmd "$BX" prepay_draft_delete) $(nalert "$BX" prepaid_item_unknown) $(q "select detail from public.platform_alerts where kind = 'prepaid_item_unknown' and business_id = '$BX'")"
# B: a lost credit delete, then the owner pays the failed bill: never assume the credit stays
chain3 "$BV" V; lost "$BV" prepay_finalize > /dev/null; srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
[ "$(lost "$BV" prepay_credit_delete)" = held ] || bad "V lost setup"
srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null; srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
[ "$(bill "$BV" "status || '|' || credit_status")/$(nalert "$BV" prepaid_step_held)/$(q "select detail || '|' || occurrences from public.platform_alerts where kind = 'prepaid_step_held' and business_id = '$BV'")/$(ncmd "$BV" prepay_draft_delete)" = "failed|deleting/1/prepay_credit_delete|1/0" ] \
  && ok "a cleanup step whose reply was lost (the credit delete): the bill stays, one urgent alert names the step, the draft is not touched (CodeAnt B)" \
  || bad "V held $(bill "$BV" "status || '|' || credit_status") $(nalert "$BV" prepaid_step_held) $(ncmd "$BV" prepay_draft_delete)"
[ "$(nalert "$BS" prepaid_step_held)/$(nalert "$BT" prepaid_step_held)/$(nalert "$BN" prepaid_step_held)/$(nalert "$BAA" prepaid_credit_unknown)/$(bill "$BAA" "status || credit_status")" = "0/0/0/0/heldnone" ] \
  && ok "a step Stripe refused (its failure step already ran) is never taken for a lost reply by the sweep" \
  || bad "refused as lost: S $(nalert "$BS" prepaid_step_held) T $(nalert "$BT" prepaid_step_held) N $(nalert "$BN" prepaid_step_held) AA $(bill "$BAA" "status || credit_status")"
EV=$(bill "$BV" "extract(epoch from period_start)::bigint")
evt invoice.paid "$(inv in_V1 paid manual cus_V '' 109900 109900 "$EV" item:ii_V1:109900)" > /dev/null
[ "$(bill "$BV" "status || '|' || credit_status")/$(nalert "$BV" prepaid_paid_full_renewal)/$(ncmd "$BV" prepay_credit_r)" = "paid|deleting/1/0" ] \
  && ok "paid while that credit delete is held: an urgent alert to refund or void the renewal, never an assumed credit (CodeAnt B)" \
  || bad "V paid $(bill "$BV" "status || '|' || credit_status") $(nalert "$BV" prepaid_paid_full_renewal)"
# B: the re-created credit's reply lost
chain3 "$BW" W; lost "$BW" prepay_finalize > /dev/null; srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
sent "$BW" prepay_credit_delete ii_WC '{"deleted":true}' > /dev/null
EW=$(bill "$BW" "extract(epoch from period_start)::bigint")
evt invoice.paid "$(inv in_W1 paid manual cus_W '' 109900 109900 "$EW" item:ii_W1:109900)" > /dev/null
[ "$(lost "$BW" prepay_credit_r)" = held ] || bad "W lost setup $(bill "$BW" "status || credit_status")"
srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
[ "$(bill "$BW" "status || '|' || credit_status")/$(nalert "$BW" prepaid_credit_unknown)" = "paid|unknown/1" ] \
  && ok "a re-created credit whose reply was lost: the credit is unknown with an urgent alert (CodeAnt B)" || bad "W $(bill "$BW" "status || '|' || credit_status") $(nalert "$BW" prepaid_credit_unknown)"

# ---- CodeAnt round 5 on #703: a bill withdrawn while an issuing step is on its way to Stripe. The step then refused (it
# was never created at Stripe) lets the cleanup go on; its reply lost raises an urgent alert and the cleanup goes on.
BAC=$(mkbiz 'Test Alder Salon' 'America/Chicago'); BAD=$(mkbiz 'Test Aspen Salon' 'America/Chicago')
BAE=$(mkbiz 'Test Azalea Salon' 'America/Chicago'); BAF=$(mkbiz 'Test Arbutus Salon' 'America/Chicago')
for b in $BAC $BAD $BAE $BAF; do industry "$b" beauty-salon; plan "$b" apex 3 > /dev/null; done
for x in AC AD AE AF; do eval "stripe_setup \"\$B$x\" $x send_invoice '5 days'"; done
srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
claim() { local id; id=$(q "select id from public.billing_outbox where business_id = '$1' and kind = '$2' and status = 'pending' order by created_at limit 1")
  q "select id from public.zella_billing_outbox_claim(1, '$id')"; }
refuse_sending() { # business kind: Stripe refuses the command that is on its way
  local id; id=$(q "select id from public.billing_outbox where business_id = '$1' and kind = '$2' and status = 'sending' order by created_at limit 1")
  q "select public.zella_billing_outbox_result('$id', false, null, '{}', 'invalid_request_error', false, false, (select attempts from public.billing_outbox where id = '$id'))"; }
lose_sending() { # business kind: the reply of the command on its way is lost past Stripe's idempotency window
  local id; id=$(q "select id from public.billing_outbox where business_id = '$1' and kind = '$2' and status = 'sending' order by created_at limit 1")
  q "update public.billing_outbox set first_sent_at = now() - interval '24 hours', lease_until = now() - interval '1 minute' where id = '$id'" > /dev/null
  q "select count(*) from public.zella_billing_outbox_claim(1, '$id')" > /dev/null; q "select status from public.billing_outbox where id = '$id'"; }
cancel_sub() { q "update public.subscriptions set metadata = metadata || '{\"cancel_at_period_end\":true}' where business_id = '$1'" > /dev/null; }
# AC: the invoice on its way, the business cancels, Stripe refuses the invoice: nothing exists at Stripe, the bill is void
claim "$BAC" prepay_invoice > /dev/null; cancel_sub "$BAC"
[ "$(bill "$BAC" status)" = voiding ] || bad "AC setup $(bill "$BAC" status)"
refuse_sending "$BAC" prepay_invoice > /dev/null
[ "$(bill "$BAC" "status || '|' || invoice_state")/$(q "select count(*) from public.billing_outbox where business_id = '$BAC' and status in ('pending', 'retry_wait', 'sending')")" = "void|none/0" ] \
  && ok "withdrawn while the invoice was on its way, then Stripe refused it: nothing was created, the bill is void (CodeAnt round 5)" \
  || bad "AC $(bill "$BAC" "status || '|' || invoice_state")"
# AD: the item on its way, the business cancels, Stripe refuses the item: it never existed, the draft is deleted, then void
sent "$BAD" prepay_invoice in_AD1 '{"status":"draft","customer":"cus_AD"}' > /dev/null; claim "$BAD" prepay_item > /dev/null; cancel_sub "$BAD"
[ "$(bill "$BAD" status)/$(ncmd "$BAD" prepay_draft_delete)" = "voiding/0" ] || bad "AD setup $(bill "$BAD" status) $(ncmd "$BAD" prepay_draft_delete)"
refuse_sending "$BAD" prepay_item > /dev/null
[ "$(cmd "$BAD" prepay_draft_delete "idempotency_key || '|' || status")/$(nalert "$BAD" prepaid_item_unknown)" = "prepay_draft_delete:in_AD1|pending/0" ] \
  && ok "withdrawn while the item was on its way, then Stripe refused it: the item never existed, the draft delete is queued (CodeAnt round 5)" \
  || bad "AD $(ncmd "$BAD" prepay_draft_delete) $(bill "$BAD" status)"
sent "$BAD" prepay_draft_delete in_AD1 '{"deleted":true}' > /dev/null
[ "$(bill "$BAD" status)" = void ] && ok "then void" || bad "AD void $(bill "$BAD" "status || invoice_state")"
# AE: the invoice on its way, the business cancels, the reply is lost: an empty draft may exist; one urgent alert, then void
claim "$BAE" prepay_invoice > /dev/null; cancel_sub "$BAE"
[ "$(lose_sending "$BAE" prepay_invoice)" = held ] || bad "AE lost setup"
srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null; srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
[ "$(bill "$BAE" status)/$(q "select detail || '|' || occurrences from public.platform_alerts where kind = 'prepaid_step_held' and business_id = '$BAE' and severity = 'urgent'")/$(nalert "$BAE" prepaid_bill_failed)" = "void/prepay_invoice|1/0" ] \
  && ok "withdrawn while the invoice was on its way, its reply lost: one urgent alert names the step (a person checks for an empty draft), the bill is void (CodeAnt round 5)" \
  || bad "AE $(bill "$BAE" status) $(q "select detail || '|' || occurrences from public.platform_alerts where kind = 'prepaid_step_held' and business_id = '$BAE'")"
# AF: the finalize on its way, the business cancels; its reply is lost; the credit deleted, the draft delete is refused
# because Stripe did finalize it: the invoice is voided, as for a failed bill
chain3 "$BAF" AF; claim "$BAF" prepay_finalize > /dev/null; cancel_sub "$BAF"
[ "$(lose_sending "$BAF" prepay_finalize)" = held ] || bad "AF lost setup"
sent "$BAF" prepay_credit_delete ii_AFC '{"deleted":true}' > /dev/null
refused "$BAF" prepay_draft_delete > /dev/null
[ "$(cmd "$BAF" prepay_void idempotency_key)" = "prepay_void:in_AF1" ] \
  && ok "withdrawn while the finalize was on its way, its reply lost: the draft delete refused (finalized after all), the invoice is voided (CodeAnt round 5)" \
  || bad "AF $(bill "$BAF" "status || invoice_state || credit_status") $(ncmd "$BAF" prepay_void)"
sent "$BAF" prepay_void in_AF1 '{"status":"void"}' > /dev/null
[ "$(bill "$BAF" status)" = void ] && ok "then void" || bad "AF void $(bill "$BAF" "status || invoice_state")"

# ---- CodeAnt round 8 on #703. AG: the credit on its way, the business cancels, Stripe refuses the credit: it was never
# created, so the cleanup goes on (the draft delete), never stalls on a refused (held) credit command. AH: an extra line
# whose price link is not one the renewal binder accepts (local_kind) is never prepaid: no bill, the blocked alert.
BAG=$(mkbiz 'Test Amelanchier Salon' 'America/Chicago'); BAH=$(mkbiz 'Test Ailanthus Salon' 'America/Chicago')
for b in $BAG $BAH; do industry "$b" beauty-salon; plan "$b" apex 3 > /dev/null; done
stripe_setup "$BAG" AG send_invoice '5 days'; stripe_setup "$BAH" AH send_invoice '5 days'
q "select public.zella_stripe_link_add('price_xAH', 'price', '$BAH', false, 'plan_price', null, 1500);
   insert into public.billing_extra_lines (business_id, kind, catalog_version, price_cents, status, reason, requested_by, requested_as, stripe_price, subscription_id,
     location_id, activated_at)
   values ('$BAH', 'extra_phone_number', 'v1', 1500, 'active', 'Test extra', '${U}07', 'platform_admin', 'price_xAH', (select id from public.subscriptions where business_id = '$BAH'),
     (select id from public.locations where business_id = '$BAH' order by created_at limit 1), now())" > /dev/null || bad "AH extra line setup"
srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
sent "$BAG" prepay_invoice in_AG1 '{"status":"draft","customer":"cus_AG"}' > /dev/null; sent "$BAG" prepay_item ii_AG1 '{"invoice":"in_AG1"}' > /dev/null
claim "$BAG" prepay_credit > /dev/null; cancel_sub "$BAG"
refuse_sending "$BAG" prepay_credit > /dev/null
[ "$(bill "$BAG" "status || '|' || credit_status")/$(cmd "$BAG" prepay_draft_delete idempotency_key)" = "voiding|none/prepay_draft_delete:in_AG1" ] \
  && ok "withdrawn while the credit was on its way, then Stripe refused it: never created, so the draft delete is queued (CodeAnt round 8)" \
  || bad "AG $(bill "$BAG" "status || '|' || credit_status") $(ncmd "$BAG" prepay_draft_delete)"
sent "$BAG" prepay_draft_delete in_AG1 '{"deleted":true}' > /dev/null; sent "$BAG" prepay_item_delete ii_AG1 '{"deleted":true}' > /dev/null
[ "$(bill "$BAG" status)" = void ] && ok "then its item, then void" || bad "AG void $(bill "$BAG" "status || invoice_state")"
[ "$(q "select count(*) from public.prepaid_bills where business_id = '$BAH'")/$(q "select count(*) from public.platform_alerts where kind = 'prepaid_bill_blocked' and business_id = '$BAH'")" = "0/1" ] \
  && ok "an extra line priced by a link the renewal binder would refuse (not an extra line price): no early bill, the blocked alert (CodeAnt round 8, SEC-9)" \
  || bad "AH $(q "select count(*) from public.prepaid_bills where business_id = '$BAH'") $(q "select count(*) from public.platform_alerts where kind = 'prepaid_bill_blocked' and business_id = '$BAH'")"

# ---- CodeAnt P1 on #689 (A7.2 at 49735190): with the early bill paid, the renewal can still carry pay-as-you-go usage,
# so it is more than $0 and stays open (no invoice.paid until the usage is paid). The period opens from invoice.finalized
# of the subscription_cycle invoice carrying our credit, never waiting on the rest of the invoice. AI: usage on the
# renewal; AJ: a $0 renewal; replays of either event never grant twice.
BAI=$(mkbiz 'Test Ironwood Salon' 'America/Chicago'); BAJ=$(mkbiz 'Test Jacaranda Salon' 'America/Chicago')
for b in $BAI $BAJ; do industry "$b" beauty-salon; plan "$b" apex 3 > /dev/null; done
stripe_setup "$BAI" AI send_invoice '5 days'; stripe_setup "$BAJ" AJ send_invoice '5 days'
srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
nper() { q "select count(*) from public.billing_periods where business_id = '$1'"; }
for x in AI AJ; do
  eval "B=\$B$x"; full4 "$B" "$x"; E=$(bill "$B" "extract(epoch from period_start)::bigint")
  evt invoice.finalized "$(inv in_${x}1 open manual cus_$x '' 109900 0 "$E" item:ii_${x}1:109900)" > /dev/null
  evt invoice.paid "$(inv in_${x}1 paid manual cus_$x '' 109900 109900 "$E" item:ii_${x}1:109900)" > /dev/null
  [ "$(bill "$B" status)" = paid ] || bad "$x paid setup $(bill "$B" status)"
  move "$B" '-10 minutes'
done
q "select public.zella_stripe_link_add('ii_AIU', 'invoice_item', '$BAI', false, 'payg_usage', null, 2500)" > /dev/null
EAI=$(bill "$BAI" "extract(epoch from period_start)::bigint"); NAI=$(nper "$BAI")
RAI=$(inv in_AIR open subscription_cycle cus_AI sub_AI 2500 0 "$EAI" price_AI:109900 item:ii_AIC:-109900 item:ii_AIU:2500)
evt invoice.finalized "$RAI" > /dev/null
[ "$(q "select (current_period_start = to_timestamp($EAI)) from public.subscriptions where business_id = '$BAI'")/$(bill "$BAI" "credit_status || '|' || (granted_at is not null)")/$(q "select status from public.billing_invoices where stripe_invoice_id = 'in_AIR'")/$(nper "$BAI")" = "t/applied|true/open/$((NAI + 1))" ] \
  && ok "paid early bill, usage on the renewal: the period opens on invoice.finalized; the renewal invoice stays open for the usage (CodeAnt P1 on #689)" \
  || bad "AI finalized $(q "select current_period_start = to_timestamp($EAI) from public.subscriptions where business_id = '$BAI'") $(bill "$BAI" "credit_status || '|' || (granted_at is not null)") $(q "select status from public.billing_invoices where stripe_invoice_id = 'in_AIR'") $(nper "$BAI")/$NAI"
evt invoice.finalized "$RAI" > /dev/null
evt invoice.paid "$(inv in_AIR paid subscription_cycle cus_AI sub_AI 2500 2500 "$EAI" price_AI:109900 item:ii_AIC:-109900 item:ii_AIU:2500)" > /dev/null
[ "$(nper "$BAI")/$(q "select (current_period_start = to_timestamp($EAI)) from public.subscriptions where business_id = '$BAI'")" = "$((NAI + 1))/t" ] \
  && ok "the finalized event replayed, then the usage paid: no second grant" || bad "AI replay $(nper "$BAI")/$NAI"
EAJ=$(bill "$BAJ" "extract(epoch from period_start)::bigint"); NAJ=$(nper "$BAJ")
RAJ=$(inv in_AJR paid subscription_cycle cus_AJ sub_AJ 0 0 "$EAJ" price_AJ:109900 item:ii_AJC:-109900)
evt invoice.finalized "$RAJ" > /dev/null; evt invoice.paid "$RAJ" > /dev/null; evt invoice.paid "$RAJ" > /dev/null
[ "$(nper "$BAJ")/$(q "select (current_period_start = to_timestamp($EAJ)) from public.subscriptions where business_id = '$BAJ'")/$(bill "$BAJ" "granted_at is not null")" = "$((NAJ + 1))/t/t" ] \
  && ok "a \$0 renewal: finalized, then paid, then paid replayed: one grant" || bad "AJ $(nper "$BAJ")/$NAJ $(bill "$BAJ" "granted_at is not null")"
# AK (CodeAnt round 13 on #689, §16.5 and A7.2): the early bill UNPAID, the $0 renewal carrying our credit arrives as
# invoice.finalized: zella_prepaid_cycle_finalized runs the grant, which records the credit and the renewal on the bill
# but opens no period (the stop holds until the bill is paid); the later invoice.paid of the same renewal opens none either
BAK=$(mkbiz 'Test Kousa Salon' 'America/Chicago'); industry "$BAK" beauty-salon; plan "$BAK" apex 3 > /dev/null
stripe_setup "$BAK" AK send_invoice '5 days'; srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null; full4 "$BAK" AK
[ "$(bill "$BAK" "status || '|' || (paid_at is null)")" = "open|true" ] || bad "AK setup $(bill "$BAK" "status || '|' || (paid_at is null)")"
move "$BAK" '-10 minutes'; EAK=$(bill "$BAK" "extract(epoch from period_start)::bigint"); NAK=$(nper "$BAK")
RAK=$(inv in_AKR paid subscription_cycle cus_AK sub_AK 0 0 "$EAK" price_AK:109900 item:ii_AKC:-109900)
evt invoice.finalized "$RAK" > /dev/null
[ "$(q "select (current_period_start = to_timestamp($EAK)) from public.subscriptions where business_id = '$BAK'")/$(bill "$BAK" "credit_status || '|' || coalesce(renewal_invoice_id, '-') || '|' || (granted_at is null)")/$(nper "$BAK")/$(stop "$BAK" stopped)" = "f/applied|in_AKR|true/$NAK/true" ] \
  && ok "the early bill unpaid, the \$0 renewal with our credit on invoice.finalized: the renewal is kept on the bill, no period opens, the stop holds (CodeAnt round 13 on #689)" \
  || bad "AK finalized $(q "select current_period_start = to_timestamp($EAK) from public.subscriptions where business_id = '$BAK'") $(bill "$BAK" "credit_status || '|' || coalesce(renewal_invoice_id, '-') || '|' || (granted_at is null)") $(nper "$BAK")/$NAK $(stop "$BAK" stopped)"
evt invoice.paid "$RAK" > /dev/null
[ "$(q "select (current_period_start = to_timestamp($EAK)) from public.subscriptions where business_id = '$BAK'")/$(nper "$BAK")" = "f/$NAK" ] \
  && ok "then the same renewal's invoice.paid: still no period while the early bill is unpaid" || bad "AK paid $(nper "$BAK")/$NAK"
# AM (CodeAnt on #703, 6 Dec): the unpaid renewal held on the bill, then the subscription disputed, then the early bill
# paid: the payment is recorded and the period kept as the subscription's saved state (as the renewal grant's dispute
# path does), service never reactivated; never a BINDING that rolls back the payment and quarantines the event
BAM=$(mkbiz 'Test Maackia Salon' 'America/Chicago'); industry "$BAM" beauty-salon; plan "$BAM" apex 3 > /dev/null
stripe_setup "$BAM" AM send_invoice '5 days'; srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null; full4 "$BAM" AM
move "$BAM" '-10 minutes'; EAM=$(bill "$BAM" "extract(epoch from period_start)::bigint"); NAM=$(nper "$BAM")
evt invoice.finalized "$(inv in_AMR paid subscription_cycle cus_AM sub_AM 0 0 "$EAM" price_AM:109900 item:ii_AMC:-109900)" > /dev/null
[ "$(bill "$BAM" "coalesce(renewal_invoice_id, '-') || '|' || (granted_at is null)")" = "in_AMR|true" ] || bad "AM setup $(bill "$BAM" "coalesce(renewal_invoice_id, '-')")"
q "update public.subscriptions set status = 'suspended_dispute' where business_id = '$BAM'" > /dev/null
evt invoice.finalized "$(inv in_AM1 open manual cus_AM '' 109900 0 "$EAM" item:ii_AM1:109900)" > /dev/null
R=$(evt invoice.paid "$(inv in_AM1 paid manual cus_AM '' 109900 109900 "$EAM" item:ii_AM1:109900)")
[ "$R/$(bill "$BAM" "status || '|' || (paid_at is not null) || '|' || (granted_at is not null)")" = "applied/paid|true|true" ] \
  && [ "$(q "select status || '|' || coalesce(metadata ->> 'saved_status', '-') || '|' || (current_period_start = (select period_start from public.prepaid_bills where business_id = '$BAM')) from public.subscriptions where business_id = '$BAM'")/$(nper "$BAM")" = "suspended_dispute|active|true/$NAM" ] \
  && ok "the early bill paid while its held renewal's subscription is disputed: the payment is recorded, the period kept as the saved state, service not reactivated (CodeAnt on #703)" \
  || bad "AM $R $(bill "$BAM" "status || '|' || (granted_at is not null)") $(q "select status || '|' || coalesce(metadata ->> 'saved_status', '-') from public.subscriptions where business_id = '$BAM'") $(nper "$BAM")/$NAM"

# ---- server only, and the rollback guards
[[ "$(as "${U}01" "select public.zella_prepaid_bill_sweep(1)")" == *"permission denied"* ]] && ok "a signed in person can't run the sweep (SEC-7)" || bad "auth sweep"
[[ "$(as "${U}01" "select count(*) from public.prepaid_bills")" == *"permission denied"* ]] && ok "a signed in person can't read the bills" || bad "auth read"
# TEN-7 (lead review of #703): no client grants on the table, row security on, no policy, and every function server only
[ "$(q "select bool_or(has_table_privilege(r, 'public.prepaid_bills', p)) from unnest(array['anon', 'authenticated']) r, unnest(array['select', 'insert', 'update', 'delete']) p")" = f ] \
  && [ "$(q "select relrowsecurity from pg_class where oid = 'public.prepaid_bills'::regclass")/$(q "select count(*) from pg_policies where tablename = 'prepaid_bills'")" = "t/0" ] \
  && ok "prepaid_bills: no grant to anon or authenticated, row security on, no policy (TEN-2, SEC-8)" || bad "table grants"
[[ "$(as "${U}06" "select count(*) from public.prepaid_bills where business_id = '$BA'")" == *"permission denied"* ]] \
  && [[ "$(as "${U}06" "update public.prepaid_bills set status = 'paid' where business_id = '$BA'")" == *"permission denied"* ]] \
  && [[ "$(as "${U}01" "insert into public.prepaid_bills (business_id, subscription_id, stripe_subscription_id, stripe_customer_id, period_start, amount_minor, lines) select '$BB', subscription_id, 'sub_x', 'cus_x', now(), 1, '[]' from public.prepaid_bills limit 1")" == *"permission denied"* ]] \
  && ok "another business's owner can't read or change a bill, and an owner can't write one for any business (TEN-7)" || bad "cross tenant"
NF=0; while read -r f; do
  [ "$(q "select has_function_privilege('authenticated', '$f', 'execute') or has_function_privilege('anon', '$f', 'execute')")" = f ] || { bad "callable by a person: $f"; NF=1; }
done < <(q "select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and (p.proname like 'zella_prepaid_%' or p.proname like 'zella_stripe_after_prepay_%'
             or p.proname like 'zella_stripe_failed_prepay_%' or p.proname = 'zella_stripe_grant_manual')")
[ "$NF" = 0 ] && ok "every early bill function is revoked from anon and authenticated (SEC-7)"
[ "$(rollback_try $M)" = ROLLBACK_BLOCKED ] && ok "the rollback refuses while bills exist (DB-4)" || bad "rollback blocked: $(rollback_err $M)"
PG0=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1); CP=${DB}_drift
"${PG0[@]}" -d postgres -c "set client_min_messages = warning" -c "drop database if exists $CP" -c "create database $CP template $DB" > /dev/null
"${PG0[@]}" -d "$CP" -c "delete from public.prepaid_bills" -c "delete from public.billing_stripe_links where expected_amount_minor < 0" -c "do \$x\$ begin execute replace(pg_get_functiondef('public.zella_payment_stop(uuid)'::regprocedure), 'AS \$function\$', 'AS \$function\$ '); end \$x\$" > /dev/null
out() { "${PG0[@]}" -d "$CP" -f "$1" 2>&1 | grep -m1 -oE 'VERSION_MISMATCH|ROLLBACK_DRIFT'; }
[ "$(out "$REPO/sql/$M.sql")/$(out "$REPO/sql/rollback/${M}_rollback.sql")" = "VERSION_MISMATCH/ROLLBACK_DRIFT" ] && ok "the file and its rollback refuse a function changed by hand (DB-3)" || bad "drift"
"${PG0[@]}" -d postgres -c "drop database $CP" > /dev/null
"${PG0[@]}" -d postgres -c "set client_min_messages = warning" -c "drop database if exists $CP" -c "create database $CP template $DB" > /dev/null
"${PG0[@]}" -d "$CP" -c "delete from public.prepaid_bills" -c "delete from public.billing_stripe_links where expected_amount_minor < 0" -c "do \$x\$ begin execute replace(pg_get_functiondef('public.zella_prepaid_recurring(uuid)'::regprocedure), 'AS \$function\$', 'AS \$function\$ '); end \$x\$" > /dev/null
[ "$(out "$REPO/sql/$M.sql")/$(out "$REPO/sql/rollback/${M}_rollback.sql")" = "VERSION_MISMATCH/ROLLBACK_DRIFT" ] \
  && [ -n "$("${PG0[@]}" -d "$CP" -c "select to_regclass('public.prepaid_bills')")" ] && ok "a new helper changed by hand: the file and its rollback both refuse, nothing is dropped (CodeAnt E, H)" || bad "helper drift"
"${PG0[@]}" -d postgres -c "drop database $CP" > /dev/null

# ---- the same flow against the local fake Stripe (never Stripe)
if command -v deno > /dev/null; then
  FOUT=$(cd "$HERE" && NO_COLOR=1 ZP_DB=$DB deno test --no-lock --allow-net=127.0.0.1 --allow-env --allow-run=psql --allow-read fake_flow_test.ts 2>&1)
  if echo "$FOUT" | grep -qE '^ok \| [0-9]+ passed \| 0 failed'; then ok "fake Stripe flow: $(echo "$FOUT" | grep -oE '[0-9]+ passed \| 0 failed')"; else bad "fake Stripe flow: $(echo "$FOUT" | grep -E 'FAILED|error|=>' | head -5)"; fi
else bad "deno is not installed: the fake Stripe flow did not run"; fi
fin
