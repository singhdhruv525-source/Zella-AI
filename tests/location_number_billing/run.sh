#!/bin/bash
# Paying for a paid extra location and an extra number (sql/zella_location_number_billing.sql, AA24). Stripe is never
# called: each command's answer is recorded by hand as the worker would, and each Stripe event is a made up object
# applied through the real pipeline. Isolated server only (QA-1); fake businesses, people, cards and numbers (SEC-4).
# Template: ZPG_TEMPLATE (default zbill_live, this branch's own); databases zbill_*.
set -u
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zbill_live}
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
. "$REPO/tests/lib/own_state.sh" zella_location_number_billing   # applied (sql/MANIFEST): the state before it, then production now
. "$(dirname "$0")/../locations/lib.sh"
. "$REPO/tests/locations/own_now.sh"
loc_build ${ZT_DB:-zbill_lnb_$$}
M=zella_location_number_billing
loc_people
BA=$(mkbiz 'Test Acme Salons' 'America/Los_Angeles'); BB=$(mkbiz 'Test Other Salon' 'America/Denver')
industry "$BA" beauty-salon; industry "$BB" beauty-salon
plan "$BA" apex 3 > /dev/null; plan "$BB" apex 3 > /dev/null
member "$BA" "${U}01" owner > /dev/null; member "$BA" "${U}02" admin > /dev/null; member "$BA" "${U}03" manager > /dev/null
member "$BB" "${U}06" owner > /dev/null; member "$BB" "${U}11" admin > /dev/null
for f in "${LOC_FILES[@]}"; do apply $f || { bad "needs $f: $(apply_err $f)"; loc_done; exit 1; }; done
cron() { q "select count(*) from cron.job where jobname = 'zella_extra_line_expire_due'"; }

# ---- before: a paid subscription_update invoice with an extra Price can't be granted (nothing knows the Price)
apply_cycle $M
[ "$(cron)" = 1 ] && ok "the 7 day limit runs as a database scheduled job (ARC-5)" || bad "cron"

# ---- a paying Stripe customer (links as Checkout leaves them), the Locations pilot
stripe_setup() { # business n
  local plan_id; plan_id=$(q "select id from public.business_plans where business_id = '$1' order by version desc limit 1")
  q "select public.zella_stripe_link_add('cus_$2', 'customer', '$1', false); select public.zella_stripe_link_add('sub_$2', 'subscription', '$1', false, 'checkout', null, null);
     select public.zella_stripe_link_add('price_$2', 'price', '$1', false, 'plan_price', '$plan_id', 109900);
     select public.zella_stripe_link_add('prod_$2', 'product', '$1', false);
     insert into public.subscriptions (business_id, status, billing_interval, provider, external_subscription_id, current_period_start, current_period_end, metadata)
     values ('$1', 'active', 'monthly', 'stripe', 'sub_$2', now() - interval '10 days', now() + interval '20 days', '{\"stripe_item\":\"si_$2\",\"stripe_price\":\"price_$2\"}');
     select public.zella_billing_open_period('$1', now())" > /dev/null
}
stripe_setup "$BA" A; stripe_setup "$BB" B
pilot_on "$BA"
as "${U}01" "select public.zella_location_add('$BA', 'Uptown')" > /dev/null; as "${U}01" "select public.zella_location_add('$BA', 'Lakeside')" > /dev/null
used() { as "${U}01" "select public.zella_location_allowance('$BA') ->> 'used'"; }
[ "$(used)" = 3 ] && ok "Acme uses its 3 included locations" || bad "used $(used)"
live() { q "update public.platform_settings set value = '$1' where key = 'payments_live'" > /dev/null; }
# records the worker's successful send of the business's next command with a made up Stripe answer
sent() { # business stripe_id [extra response json]
  local id; id=$(q "select id from public.billing_outbox where business_id = '$1' and status = 'pending' order by created_at limit 1")
  [ -n "$id" ] || { echo none; return; }
  id=$(q "select id from public.zella_billing_outbox_claim(1, '$id')"); [ -n "$id" ] || { echo none; return; }
  q "select public.zella_billing_outbox_result('$id', true, '$2', (select jsonb_build_object('id', '$2', 'livemode', false) || coalesce(body, '{}') - 'metadata' || '${3:-{\}}'::jsonb from public.billing_outbox where id = '$id'), null, false, false, (select attempts from public.billing_outbox where id = '$id'))"
}
refused() { # business error json
  local id; id=$(q "select id from public.billing_outbox where business_id = '$1' and status = 'pending' order by created_at limit 1")
  id=$(q "select id from public.zella_billing_outbox_claim(1, '$id')")
  q "select public.zella_billing_outbox_result('$id', false, null, '$2', 'refused', false, false, (select attempts from public.billing_outbox where id = '$id'))"
}
evt() { # event id, type, object json
  local oid otype id
  oid=$(echo "$3" | python3 -c "import json,sys; print(json.load(sys.stdin)['id'])"); otype=$(echo "$3" | python3 -c "import json,sys; print(json.load(sys.stdin)['object'])")
  q "select public.zella_stripe_event_store(jsonb_build_object('id', '$1', 'type', '$2', 'livemode', false, 'created', extract(epoch from now())::bigint, 'data', jsonb_build_object('object', jsonb_build_object('id', '$oid', 'object', '$otype'))), false)" > /dev/null
  id=$(q "select id from public.billing_events where external_event_id = '$1'")
  q "update public.billing_events set next_attempt_at = now() where id = '$id'" > /dev/null
  q "select public.zella_stripe_apply_event('$id', \$j\$$3\$j\$::jsonb, false)"
}
# a Stripe invoice: id, status, reason, total, paid, sub, then lines as price:amount[:quantity[:item]]
# on production now (sql/zella_extra_line_money_rules.sql, R1 and R6) it also carries the attempt key of the line it was
# made for, as Stripe copies it from the update, and the time it was paid
inv() {
  local key=""; zown_now && key=$(q "select coalesce(attempt_key, '') from public.billing_extra_lines where stripe_invoice_id = '$1' limit 1")
  NOW2=$(zown_now && echo 1) KEY=$key python3 - "$@" <<'PY'
import json, os, sys, time
start = int(os.environ.get("PSTART", "1767225600"))
i, st, reason, total, paid, sub, *lines = sys.argv[1:]
data = []
for l in lines:
    p = l.split(":"); d = {"amount": int(p[1]), "quantity": int(p[2]) if len(p) > 2 else 1, "pricing": {"price_details": {"price": p[0]}}, "period": {"start": start, "end": start + 2592000}}
    if len(p) > 3: d["parent"] = {"subscription_item_details": {"subscription_item": p[3]}}
    data.append(d)
sd = {"subscription": "sub_" + sub}
if os.environ.get("KEY"): sd["metadata"] = {"zella_extra_attempt": os.environ["KEY"]}
paidat = {"status_transitions": {"paid_at": int(time.time())}} if os.environ.get("NOW2") and st == "paid" else {}
print(json.dumps({**paidat, "id": i, "object": "invoice", "status": st, "currency": "usd", "amount_paid": int(paid), "amount_due": int(total), "total": int(total),
  "customer": "cus_" + sub, "billing_reason": reason, "livemode": False, "payment_intent": "pi_" + i, "next_payment_attempt": 1767225600,
  "parent": {"subscription_details": sd}, "lines": {"data": data, "has_more": False}}))
PY
}
line() { q "select $2 from public.billing_extra_lines where id = '$1'"; }
# the confirm names the quote the owner saw (its proration time) since the same file, R3
quote() { if zown_now; then echo ", $(line "$1" "coalesce(proration_date, 0)")"; fi; }
intents() { q "select count(*) from public.billing_email_intents where code = '$1'${2:+ and dedupe_key like '%$2%'}"; }
fact() { q "select data ->> '$2' from public.billing_email_intents where code = '$1'${3:+ and dedupe_key like '%$3%'} order by created_at desc limit 1"; }

# ---- 1. asking: the business owner only (AA3); approving: the owner or the partner only (AA1)
[ "$(as "${U}02" "select public.zella_location_add('$BA', 'Harbor', null, null, null, 'Opening in March')")" = PAID_LOCATION_NEEDS_OWNER ] && ok "a business admin can't ask for a paid location" || bad "admin asks"
R1=$(as "${U}01" "select public.zella_location_add('$BA', 'Harbor', null, null, null, 'Opening in March') ->> 'request_id'")
[ -n "$R1" ] && [ "$(q "select price_cents from public.location_requests where id = '$R1'")" = 3900 ] && ok "the business owner asks; the price comes from the price list (\$39 on Apex)" || bad "request $R1"
[ "$(as "${U}09" "select public.zella_location_request_decide('$R1', true, 'Looks right')" aal2)" = APPROVER_REQUIRED ] && ok "a platform admin who isn't the owner or the partner can't approve" || bad "ops approves"
[ "$(as "${U}01" "select public.zella_location_request_decide('$R1', true, 'Looks right')" aal2)" = APPROVER_REQUIRED ] && ok "the business owner can't approve their own charge" || bad "owner approves"

# ---- 2. payments off: the approval is a dry run (ARC-8): nothing sent, nothing created
live false
D=$(as "${U}10" "select public.zella_location_request_decide('$R1', true, 'Approved by the partner') ->> 'line_status'" aal2)
[ "$D" = dry_run ] && [ "$(q "select count(*) from public.billing_outbox where business_id = '$BA'")" = 0 ] && ok "payments off: recorded as a dry run, no Stripe command" || bad "dry run $D"
[ "$(used)" = 3 ] && [ "$(q "select count(*) from public.locations where business_id = '$BA' and name = 'Harbor'")" = 0 ] \
  && [ "$(q "select count(*) from public.audit_logs where action = 'billing.extra_line_dry_run'")" = 1 ] && ok "and no location is created; the dry run is audited" || bad "dry run created"

# ---- 3. payments on: approved = waiting for payment; nothing created, nothing on the subscription
live true
R2=$(as "${U}01" "select public.zella_location_add('$BA', 'Bayside', null, null, null, 'Second site') ->> 'request_id'")
L1=$(as "${U}07" "select public.zella_location_request_decide('$R2', true, 'Owner approves') ->> 'line_id'" aal2)
[ "$(line "$L1" status)" = preparing ] && [ "$(used)" = 3 ] && [ "$(q "select count(*) from public.locations where business_id = '$BA' and name = 'Bayside'")" = 0 ] \
  && [ "$(q "select count(*) from public.number_orders where business_id = '$BA'")" = 0 ] && ok "approved: waiting for payment; not created, not counted, no number ordered" || bad "approved $(line "$L1" status)"
[ "$(as "${U}01" "select public.zella_owner_extra_lines('$BA') -> 'items' -> 0 ->> 'stage'" aal2)" = waiting_for_payment ] && ok "the owner sees it as waiting for payment" || bad "stage"
[ "$(q "select idempotency_key from public.billing_outbox where local_id = '$L1'")" = "price:extra_location:$BA:3900" ] && ok "its Stripe Price is created first, by key" || bad "price key"
sent "$BA" price_XLA '{"unit_amount":3900}' > /dev/null
[ "$(q "select (body #>> '{subscription_details,items,0,price}') || ',' || (body #>> '{subscription_details,items,0,quantity}') || ',' || (body #>> '{subscription_details,proration_behavior}') || ',' || (body #>> '{subscription_details,proration_date}') from public.billing_outbox where kind = 'extra_preview' and local_id = '$L1'")" = "price_XLA,1,always_invoice,$(line "$L1" proration_date)" ] \
  && ok "then Stripe's preview: one Extra location, always_invoice, the stored proration time" || bad "preview body"
sent "$BA" upcoming_A '{"total":2600}' > /dev/null
[ "$(line "$L1" status)/$(line "$L1" preview_total_minor)" = "previewed/2600" ] && ok "the preview's exact amount is stored" || bad "previewed"

# ---- 4. the business owner sees it and confirms (TEN-9); nobody else can
own() { as "$1" "select public.zella_owner_extra_lines('$2') -> 'items' -> 0 ->> '$3'" aal2; }
[ "$(own "${U}01" "$BA" amount_today_minor)/$(own "${U}01" "$BA" can_confirm)/$(own "${U}01" "$BA" monthly_price_minor)" = "2600/true/3900" ] && ok "the owner sees \$26.00 today, then \$39.00 a month" || bad "owner sees"
[ "$(as "${U}02" "select public.zella_owner_extra_lines('$BA')" aal2)" = NOT_ALLOWED ] && ok "a business admin can't see the charge screen" || bad "admin reads"
[ "$(as "${U}06" "select public.zella_owner_extra_lines('$BA')" aal2)" = NOT_ALLOWED ] && ok "another business's owner can't see it (TEN-7)" || bad "cross read"
[ "$(as "${U}02" "select public.zella_owner_extra_line_confirm('$BA', '$L1'$(quote "$L1"))" aal2)" = NOT_ALLOWED ] && ok "a business admin can't confirm (only the business owner)" || bad "admin confirms"
[ "$(as "${U}06" "select public.zella_owner_extra_line_confirm('$BB', '$L1'$(quote "$L1"))" aal2)" = NOT_FOUND ] && ok "another business's owner can't confirm it through their own business" || bad "cross confirm"
[ "$(as "${U}03" "select public.zella_owner_extra_line_confirm('$BA', '$L1'$(quote "$L1"))" aal2)" = NOT_ALLOWED ] && ok "a manager can't confirm" || bad "manager"
[ "$(as "${U}01" "select public.zella_owner_extra_line_confirm('$BA', '$L1'$(quote "$L1"))" aal1)" = MFA_REQUIRED ] && ok "the owner needs a code verified session" || bad "aal1"
# the deadlines are read on the wall clock after the line's lock: a confirm that waited past pay_by is refused (review of #188)
PB=$(line "$L1" pay_by)
q "update public.billing_extra_lines set pay_by = clock_timestamp() + interval '1 second' where id = '$L1'" > /dev/null
( PGAPPNAME=zlk2 "${P[@]}" -c "begin" -c "select 1 from public.billing_extra_lines where id = '$L1' for update" -c "select pg_sleep(2)" -c "commit" > /dev/null 2>&1 ) &
UP=no; for i in $(seq 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zlk2' and query like 'select pg_sleep%'")" = 1 ] && { UP=yes; break; }; sleep 0.1; done
RC=$(as "${U}01" "select public.zella_owner_extra_line_confirm('$BA', '$L1'$(quote "$L1")) ->> 'changed'" aal2); wait
[ "$UP" = yes ] && [ "$RC" = PREVIEW_EXPIRED ] && [ "$(line "$L1" status)" = previewed ] && ok "a confirm that waited on the line past pay_by is refused (PREVIEW_EXPIRED), nothing changed" || bad "wall clock: $UP $RC"
q "update public.billing_extra_lines set pay_by = '$PB' where id = '$L1'" > /dev/null
[ "$(as "${U}01" "select public.zella_owner_extra_line_confirm('$BA', '$L1'$(quote "$L1")) ->> 'changed'" aal2)/$(as "${U}01" "select public.zella_owner_extra_line_confirm('$BA', '$L1'$(quote "$L1")) ->> 'changed'" aal2)" = "true/false" ] \
  && ok "the owner confirms; confirming again changes nothing" || bad "confirm"
[ "$(q "select concat_ws(',', body ->> 'payment_behavior', body ->> 'proration_behavior', body ->> 'proration_date', idempotency_key) from public.billing_outbox where kind = 'extra_update' and local_id = '$L1'")" \
  = "pending_if_incomplete,always_invoice,$(line "$L1" proration_date),extra:$L1:$(line "$L1" proration_date)" ] && ok "the update uses pending_if_incomplete, always_invoice and the SAME proration time" || bad "update body"
sent "$BA" sub_A '{"latest_invoice":"in_LA1"}' > /dev/null
[ "$(line "$L1" stripe_invoice_id)" = in_LA1 ] && ok "Stripe's invoice for it is recorded" || bad "invoice id"

# ---- 5. invoice.paid: only at the preview's total, only this line's Price of this business
[ "$(evt evt_a1 invoice.paid "$(inv in_LA1 paid subscription_update 2000 2000 A price_XLA:2000:1:si_XLA)")" = quarantined ] && [ "$(line "$L1" status)" = confirmed ] \
  && ok "paid at another total than the preview: quarantined, nothing added" || bad "total mismatch"
[ "$(evt evt_a2 invoice.paid "$(inv in_LA1 paid subscription_update 2600 2600 A price_XLA:1300 price_B:1300)")" = quarantined ] && [ "$(line "$L1" status)" = confirmed ] \
  && ok "a line with another business's Price: quarantined" || bad "foreign line"
[ "$(evt evt_a3 invoice.paid "$(inv in_LA1 paid subscription_update 2600 2600 A price_XLA:2600:1:si_XLA)")" = applied ] && [ "$(line "$L1" status)/$(line "$L1" stripe_item)" = "active/si_XLA" ] \
  && ok "paid at the preview's total with its own Price: the line is active" || bad "paid: $(q "select error from public.billing_events where external_event_id = 'evt_a3'")"
LB=$(line "$L1" location_id)
[ -n "$LB" ] && [ "$(q "select status || ',' || is_extra || ',' || name from public.locations where id = '$LB'")" = "setting_up,true,Bayside" ] \
  && [ "$(q "select location_id from public.location_requests where id = '$R2'")" = "$LB" ] && ok "only now is Bayside created (setting up, extra)" || bad "created"
[ "$(intents E11)/$(fact E11 newTotal)/$(fact E11 monthly)" = "1/\$1,138.00/\$39.00" ] && ok "Added to your plan: queued once, with the new monthly total" || bad "E11 $(intents E11) $(fact E11 newTotal)"
[ "$(intents C3 in_LA1)" = 1 ] && ok "the prorated invoice's own receipt email (C3) is queued once" || bad "C3 $(intents C3 in_LA1)"
[ "$(evt evt_a3 invoice.paid "$(inv in_LA1 paid subscription_update 2600 2600 A price_XLA:2600:1:si_XLA)")" = duplicate ] \
  && ok "the same Stripe event again: a duplicate, nothing applied" || bad "replay"
[ "$(evt evt_a4 invoice.paid "$(inv in_LA1 paid subscription_update 2600 2600 A price_XLA:2600:1:si_XLA)")" = applied ] \
  && [ "$(q "select count(*) from public.billing_extra_lines where status = 'active'")/$(q "select count(*) from public.locations where name = 'Bayside'")/$(q "select count(*) from public.payments where external_payment_id = 'pi_in_LA1'")/$(intents E11)/$(intents C3 in_LA1)" = "1/1/1/1/1" ] \
  && [ "$(q "select count(*) from public.ledger_operation_keys where operation_key = 'invoice:in_LA1'")" = 1 ] && ok "a second event for the same invoice: no second line, payment, ledger entry or email (BIL-3)" || bad "second event"

[ "$(evt evt_pc1 invoice.paid "$(inv in_PC1 paid subscription_update 5000 5000 A price_A:5000)")" = quarantined ] \
  && grep -q '' <<< "$(q "select error from public.billing_events where external_event_id = 'evt_pc1'")" && [ "$(q "select reason from public.billing_quarantine q join public.billing_events e on e.id = q.event_id where e.external_event_id = 'evt_pc1'")" = "a plan change invoice with no confirmed change" ] \
  && ok "a plan's own update invoice still goes to the plan change grant, unchanged" || bad "router: $(q "select reason from public.billing_quarantine q join public.billing_events e on e.id = q.event_id where e.external_event_id = 'evt_pc1'")"

# ---- 6. monthly bills carry the line; never more units than sold (BIL-4)
[ "$(evt evt_r1 invoice.paid "$(inv in_RA1 paid subscription_cycle 113800 113800 A price_A:109900 price_XLA:3900:1)")" = applied ] && [ "$(intents C3 in_RA1)" = 1 ] \
  && ok "a monthly bill with the plan and the Extra location line is ours; its receipt email is queued" || bad "renewal: $(q "select error from public.billing_events where external_event_id = 'evt_r1'")"
[ "$(evt evt_r2 invoice.paid "$(inv in_RA2 paid subscription_cycle 117700 117700 A price_A:109900 price_XLA:7800:2)")" = quarantined ] && ok "a bill for 2 Extra locations when 1 was sold: quarantined" || bad "overbill"
[ "$(evt evt_r2b invoice.paid "$(inv in_RA2b paid subscription_cycle 117700 117700 A price_A:109900 price_XLA:3900:1 price_XLA:3900:1)")" = quarantined ] \
  && ok "the same: 2 lines of 1 Extra location each, when 1 was sold, quarantined (units added up across the bill)" || bad "split overbill"

# ---- 7. paused still bills (AA18); closing ends it at the period end, no refund (LO5)
q "update public.locations set status = 'active', went_live_at = now() where id = '$LB'" > /dev/null
as "${U}01" "select public.zella_location_pause('$LB', null, 'Repairs')" > /dev/null
[ "$(q "select status from public.locations where id = '$LB'")/$(line "$L1" status)/$(q "select count(*) from public.billing_outbox where kind = 'extra_end'")" = "paused/active/0" ] \
  && [ "$(evt evt_r3 invoice.paid "$(inv in_RA3 paid subscription_cycle 113800 113800 A price_A:109900 price_XLA:3900:1)")" = applied ] && ok "a paused location still bills: the line stays and the next bill binds (AA18)" || bad "pause"
as "${U}01" "select public.zella_location_close('$LB', 'Bayside', 'Lease ended')" > /dev/null
[ "$(line "$L1" status)" = ending ] && [ "$(line "$L1" "ends_at = (select current_period_end from public.subscriptions where business_id = '$BA')")" = t ] \
  && ok "closing ends the line at the period end" || bad "close $(line "$L1" status)"
[ "$(q "select (body #>> '{items,0,id}') || ',' || (body #>> '{items,0,deleted}') || ',' || (body ->> 'proration_behavior') from public.billing_outbox where kind = 'extra_end'")" = "si_XLA,true,none" ] \
  && [ "$(q "select count(*) from public.billing_outbox where kind = 'refund'")" = 0 ] && ok "Stripe's item drops without proration: no mid-period refund, not on the next bill" || bad "end body"
sent "$BA" sub_A > /dev/null
END=$(q "select to_char(current_period_end at time zone 'America/Los_Angeles', 'Mon FMDD, YYYY') from public.subscriptions where business_id = '$BA'")
[ "$(intents E12)/$(fact E12 endDate)" = "1/$END" ] && ok "Ends on $END: queued once, the date on Acme's own clock" || bad "E12 $(fact E12 endDate)"

# ---- 8. an extra number: asked by the business owner, approved, paid; the Custom price
MAIN=$(q "select id from public.locations where business_id = '$BA' and is_main")
[ "$(as "${U}02" "select public.zella_extra_number_request('$BA', '$MAIN', 'Second line')")" = NOT_ALLOWED ] && ok "a business admin can't ask for an extra number" || bad "admin number"
[ "$(as "${U}06" "select public.zella_extra_number_request('$BA', '$MAIN', 'Second line')")" = NOT_ALLOWED ] && ok "another business's owner can't ask for one here" || bad "cross number"
[ "$(as "${U}01" "select public.zella_extra_number_request('$BA', (select id from public.locations where business_id = '$BB' and is_main), 'Second line')")" = LOCATION_NOT_IN_BUSINESS ] \
  && ok "nor for another business's location" || bad "cross location"
N1=$(as "${U}01" "select public.zella_extra_number_request('$BA', '$MAIN', 'Second line for the front desk') ->> 'line_id'")
[ "$(line "$N1" "status || ',' || price_cents")" = "requested,1500" ] && ok "the business owner asks for an extra number: \$15 from the price list" || bad "number $N1"
[ "$(as "${U}01" "select public.zella_extra_line_decide('$N1', true, 'ok')" aal2)" = APPROVER_REQUIRED ] && ok "the business owner can't approve it" || bad "owner decide"
N0=$(as "${U}07" "select public.zella_extra_number_request('$BA', '$MAIN', 'Asked by the owner of Zella Voice') ->> 'line_id'" aal2)
[ "$(as "${U}07" "select public.zella_extra_line_decide('$N0', true, 'Approve my own')" aal2)" = OWN_REQUEST ] && ok "nobody approves their own request" || bad "own"
as "${U}10" "select public.zella_extra_line_decide('$N0', false, 'Not needed')" aal2 > /dev/null
[ "$(as "${U}10" "select public.zella_extra_line_decide('$N1', true, 'Partner approves') ->> 'status'" aal2)" = preparing ] && ok "the partner approves: waiting for payment" || bad "partner"
sent "$BA" price_XNA '{"unit_amount":1500}' > /dev/null; sent "$BA" upcoming_N '{"total":1000}' > /dev/null
as "${U}01" "select public.zella_owner_extra_line_confirm('$BA', '$N1'$(quote "$N1"))" aal2 > /dev/null
sent "$BA" sub_A '{"latest_invoice":"in_NA1"}' > /dev/null

# ---- 9. a failed card changes nothing and says why; retry pays the same invoice; the bank check says so
[ "$(evt evt_f1 invoice.payment_failed "$(inv in_NA1 open subscription_update 1000 0 A price_XNA:1000)")" = applied ] \
  && [ "$(line "$N1" "status || ',' || failure_code")" = "payment_failed,PAYMENT_FAILED" ] && [ "$(q "select count(*) from public.billing_extra_lines where kind = 'extra_phone_number' and status = 'active'")" = 0 ] \
  && ok "a failed card: nothing added, reason PAYMENT_FAILED" || bad "failed card $(line "$N1" "status || ',' || failure_code")"
[ "$(intents D1 in_NA1)" = 1 ] && ok "the existing Payment failed email (D1) is queued once" || bad "D1"
[ "$(q "select status from public.subscriptions where business_id = '$BA'")" = active ] && ok "a failed charge for an extra never makes the account past due" || bad "past due"
[ "$(as "${U}01" "select public.zella_owner_extra_line_retry('$BA', '$N1') ->> 'changed'" aal2)/$(as "${U}01" "select public.zella_owner_extra_line_retry('$BA', '$N1') ->> 'changed'" aal2)" = "true/false" ] \
  && [ "$(q "select string_agg(idempotency_key || ' ' || path, ',') from public.billing_outbox where kind = 'extra_pay'")" = "extra_pay:$N1:1 /v1/invoices/in_NA1/pay" ] \
  && ok "retry pays the same invoice, one command (asking twice sends nothing new)" || bad "retry"
refused "$BA" '{"status":402,"error":{"type":"card_error","decline_code":"insufficient_funds"}}' > /dev/null
[ "$(line "$N1" "status || ',' || failure_code")" = "payment_failed,PAYMENT_FAILED" ] && ok "a refused retry: still nothing added, still says why" || bad "retry refused"
[ "$(evt evt_f2 invoice.payment_action_required "$(inv in_NA1 open subscription_update 1000 0 A price_XNA:1000)")" = applied ] \
  && [ "$(line "$N1" failure_code)" = PAYMENT_NEEDS_ACTION ] && ok "the bank's check not finished: reason PAYMENT_NEEDS_ACTION" || bad "needs action"
[ "$(as "${U}06" "select public.zella_owner_extra_line_cancel('$BB', '$N1')" aal2)" = NOT_FOUND ] && ok "another business's owner can't cancel it" || bad "cross cancel"
[ "$(as "${U}01" "select public.zella_owner_extra_line_cancel('$BA', '$N1') ->> 'status'" aal2)" = cancelling ] \
  && [ "$(q "select path from public.billing_outbox where kind = 'extra_void' and local_id = '$N1'")" = /v1/invoices/in_NA1/void ] && ok "the owner cancels: Stripe's open invoice is voided" || bad "cancel"
sent "$BA" in_NA1 '{"status":"void"}' > /dev/null
[ "$(line "$N1" "status || ',' || failure_code")" = "cancelled,CANCELLED_BY_OWNER" ] && ok "once voided, cancelled; nothing was added" || bad "voided"

# ---- 10. Stripe drops an unpaid pending update; never paid in 7 days; a late payment is refunded
N2=$(as "${U}01" "select public.zella_extra_number_request('$BA', '$MAIN', 'Another line') ->> 'line_id'")
as "${U}07" "select public.zella_extra_line_decide('$N2', true, 'Owner approves')" aal2 > /dev/null
sent "$BA" upcoming_N2 '{"total":1000}' > /dev/null
as "${U}01" "select public.zella_owner_extra_line_confirm('$BA', '$N2'$(quote "$N2"))" aal2 > /dev/null
sent "$BA" sub_A '{"latest_invoice":"in_NA2"}' > /dev/null
q "update public.billing_outbox set updated_at = now() - interval '1 minute' where kind = 'extra_update' and local_id = '$N2'" > /dev/null
[ "$(evt evt_p1 customer.subscription.pending_update_expired '{"id":"sub_A","object":"subscription","status":"active","livemode":false}')" = applied ] \
  && [ "$(line "$N2" "status || ',' || failure_code")" = "payment_failed,PAYMENT_NOT_COMPLETED" ] && ok "Stripe dropped the unpaid update: PAYMENT_NOT_COMPLETED, nothing added" || bad "expired update $(line "$N2" "status || ',' || failure_code")"
# 03:00 UTC yesterday: still the day before on Acme's clock (Los Angeles), so a UTC date would show
q "update public.billing_extra_lines set pay_by = date_trunc('day', now() at time zone 'UTC') at time zone 'UTC' - interval '21 hours' where id = '$N2'" > /dev/null
PAYBY=$(q "select to_char(pay_by at time zone 'America/Los_Angeles', 'Mon FMDD, YYYY') from public.billing_extra_lines where id = '$N2'")
q "select public.zella_extra_line_expire_due()" > /dev/null; q "select public.zella_extra_line_expire_due()" > /dev/null
[ "$(line "$N2" "status || ',' || failure_code")" = "cancelling,NOT_PAID" ] && [ "$(q "select count(*) from public.billing_outbox where idempotency_key = 'extra_void:$N2'")" = 1 ] \
  && ok "never paid in 7 days: cancelled as NOT_PAID, Stripe's incomplete invoice voided" || bad "not paid $(line "$N2" "status || ',' || failure_code")"
[ "$(intents E13 "$N2")" = 1 ] && [ "$(fact E13 date "$N2")" = "$PAYBY" ] && ok "Nothing was added: emailed once, with the date on the business's clock ($PAYBY)" || bad "E13 $(intents E13 "$N2") $(fact E13 date "$N2") expected $PAYBY"
[ "$(evt evt_l1 invoice.paid "$(inv in_NA2 paid subscription_update 1000 1000 A price_XNA:1000:1:si_XNA)")" = applied ] \
  && [ "$(line "$N2" "status || ',' || failure_code")" = "cancelled,LATE_PAYMENT_REFUNDED" ] && ok "a payment that arrives late is never added" || bad "late $(q "select error from public.billing_events where external_event_id = 'evt_l1'")"
[ "$(q "select (body ->> 'amount') || ',' || (body ->> 'payment_intent') from public.billing_outbox where kind = 'refund'")" = "1000,pi_in_NA2" ] \
  && [ "$(q "select kind || ',' || status from public.billing_refunds")" = "error,sending" ] && ok "it is refunded automatically through the refund flow" || bad "refund"
[ "$(q "select body #>> '{items,0,id}' from public.billing_outbox where kind = 'extra_revert'")" = si_XNA ] \
  && [ "$(q "select count(*) from public.platform_alerts where kind = 'billing_extra_late_payment'")" = 1 ] && ok "Stripe's item is put back and a person is alerted" || bad "revert or alert"

# ---- 10b. a card refused on the update itself (no invoice): a fresh amount, not a dead end
# the worker's answer to this business's next command of one kind (other commands may be waiting)
sentk() { # business kind stripe_id [extra response json]
  local id; id=$(q "select id from public.billing_outbox where business_id = '$1' and kind = '$2' and status = 'pending' order by created_at limit 1")
  [ -n "$id" ] || { echo none; return; }
  id=$(q "select id from public.zella_billing_outbox_claim(1, '$id')"); [ -n "$id" ] || { echo none; return; }
  q "select public.zella_billing_outbox_result('$id', true, '$3', (select jsonb_build_object('id', '$3', 'livemode', false) || coalesce(body, '{}') - 'metadata' || '${4:-{\}}'::jsonb from public.billing_outbox where id = '$id'), null, false, false, (select attempts from public.billing_outbox where id = '$id'))"
}
refusedk() { # business kind error json
  local id; id=$(q "select id from public.billing_outbox where business_id = '$1' and kind = '$2' and status = 'pending' order by created_at limit 1")
  id=$(q "select id from public.zella_billing_outbox_claim(1, '$id')")
  q "select public.zella_billing_outbox_result('$id', false, null, '$3', 'refused', false, false, (select attempts from public.billing_outbox where id = '$id'))"
}
N3=$(as "${U}01" "select public.zella_extra_number_request('$BA', '$MAIN', 'A third line') ->> 'line_id'")
as "${U}07" "select public.zella_extra_line_decide('$N3', true, 'Owner approves')" aal2 > /dev/null
sentk "$BA" extra_preview upcoming_N3 '{"total":1000}' > /dev/null
as "${U}01" "select public.zella_owner_extra_line_confirm('$BA', '$N3'$(quote "$N3"))" aal2 > /dev/null
refusedk "$BA" extra_update '{"status":402,"error":{"type":"card_error","decline_code":"card_declined"}}' > /dev/null
own3() { as "${U}01" "select x ->> '$1' from jsonb_array_elements(public.zella_owner_extra_lines('$BA') -> 'items') x where x ->> 'line_id' = '$N3'" aal2; }
[ "$(line "$N3" "status || ',' || failure_code || ',' || coalesce(stripe_invoice_id, '-')")" = "payment_failed,PAYMENT_FAILED,-" ] && [ "$(own3 can_retry)/$(own3 can_refresh)" = "false/true" ] \
  && [ "$(as "${U}01" "select public.zella_owner_extra_line_refresh('$BA', '$N3') ->> 'status'" aal2)" = preparing ] \
  && ok "a card refused on the update with no invoice: the owner can ask for a fresh amount" || bad "no invoice refusal: $(line "$N3" "status || ',' || failure_code") $(own3 can_refresh)"
as "${U}01" "select public.zella_owner_extra_line_cancel('$BA', '$N3')" aal2 > /dev/null

# ---- 10c. the owner's list always shows the lines that still bill, however long the history (isolated fixture rows)
SUB=$(q "select id from public.subscriptions where business_id = '$BA'")
xline() { q "insert into public.billing_extra_lines (business_id, kind, location_id, subscription_id, catalog_version, price_cents, status, reason, requested_by, requested_as,
             stripe_price, stripe_item, activated_at) values ('$BA', 'extra_phone_number', '$MAIN', '$SUB', 'v-test', 1500, '$1', 'Test fixture line', '${U}01', 'business_owner',
             'price_XNA', 'si_XNA', now()) returning id" | head -1; }
XA=$(xline active); XB=$(xline active)
if zown_now; then for i in 1 2 3; do sentk "$BA" extra_revert sub_A > /dev/null; done; fi   # today one change of a Price is at Stripe at a time
q "insert into public.billing_extra_lines (business_id, kind, location_id, catalog_version, price_cents, status, reason, requested_by, requested_as, created_at)
   select '$BA', 'extra_phone_number', '$MAIN', 'v-test', 1500, 'cancelled', 'Old history', '${U}01', 'business_owner', now() + interval '1 hour' from generate_series(1, 51)" > /dev/null
[ "$(as "${U}01" "select (public.zella_owner_extra_lines('$BA') -> 'items') @> '[{\"line_id\":\"$XA\"},{\"line_id\":\"$XB\"}]'" aal2)" = t ] \
  && ok "51 newer cancelled lines never hide a line that still bills" || bad "active line hidden by history"

# ---- 10d. two releases of the same Price at the same time: Stripe's quantity ends at what is really active
"${P[@]}" -c "begin; select public.zella_extra_line_end('$XA', 'First release'); select pg_sleep(2); commit;" > /dev/null 2>&1 &
sleep 0.7
"${P[@]}" -c "select public.zella_extra_line_end('$XB', 'Second release')" > /dev/null 2>&1
wait
if zown_now; then   # since R7 the second waits for the first to be sent (EXTRA_CHARGE_PENDING), so they can't arrive in the wrong order
  ends() { q "select string_agg(coalesce(body #>> '{items,0,quantity}', 'deleted:' || (body #>> '{items,0,deleted}')), ',' order by created_at) from public.billing_outbox where kind = 'extra_end' and local_id in ('$XA', '$XB')"; }
  [ "$(ends)/$(line "$XB" status)" = "1/active" ] && ok "two releases at once: the second is refused while the first is on its way to Stripe" || bad "concurrent release: $(ends)/$(line "$XB" status)"
  sentk "$BA" extra_end sub_A > /dev/null; q "select public.zella_extra_line_end('$XB', 'Second release')" > /dev/null
fi
[ "$(q "select string_agg(coalesce(body #>> '{items,0,quantity}', 'deleted:' || (body #>> '{items,0,deleted}')), ',' order by created_at) from public.billing_outbox where kind = 'extra_end' and local_id in ('$XA', '$XB')")" = "1,deleted:true" ] \
  && ok "two releases at once: the second counts the first, the item is removed (never a unit left billing)" \
  || bad "concurrent release: $(q "select string_agg(coalesce(body #>> '{items,0,quantity}', 'deleted'), ',' order by created_at) from public.billing_outbox where kind = 'extra_end' and local_id in ('$XA', '$XB')")"
q "update public.billing_outbox set status = 'cancelled' where kind = 'extra_end' and local_id in ('$XA', '$XB') and status = 'pending';
   update public.billing_extra_lines set status = 'ended', closed_at = now() where id in ('$XA', '$XB')" > /dev/null

# ---- 11. the Custom price ($20 a location), and a later monthly bill that fails follows the account's grace policy
plan "$BA" custom 3 > /dev/null
# Locations is piloted on Apex only (LO14); this test lets the pilot business be on Custom for these lines, then puts the
# pilot rule back exactly (isolated database only)
PILOT_DEF=$(q "select pg_get_functiondef('public.zella_location_pilot_problem(uuid,boolean)'::regprocedure)")
q "do \$x\$ begin execute replace(pg_get_functiondef('public.zella_location_pilot_problem(uuid,boolean)'::regprocedure), \$\$v_tier is distinct from 'apex'\$\$, \$\$v_tier not in ('apex', 'custom')\$\$); end \$x\$" > /dev/null
R3=$(as "${U}01" "select public.zella_location_add('$BA', 'Northgate', null, null, null, 'Custom contract site') ->> 'request_id'")
[ "$(q "select price_cents from public.location_requests where id = '$R3'")" = 2000 ] && ok "on Custom an extra location is \$20 (from the price list)" || bad "custom $(q "select price_cents from public.location_requests where id = '$R3'")"
L3=$(as "${U}07" "select public.zella_location_request_decide('$R3', true, 'Custom approved') ->> 'line_id'" aal2)
[ "$(q "select idempotency_key || ',' || (body ->> 'unit_amount') from public.billing_outbox where local_id = '$L3' and kind = 'extra_price'")" = "price:extra_location:$BA:2000,2000" ] \
  && ok "its own Stripe Price at \$20" || bad "custom price"
"${P[@]}" -c "$PILOT_DEF" > /dev/null
[ "$(q "select (public.zella_extra_number_price('$BA') ->> 'price_cents')")" = 1500 ] && ok "an extra number on Custom stays \$15 (the price list's exception)" || bad "custom number"
[ "$(evt evt_r9 invoice.payment_failed "$(PSTART=$(( $(date +%s) + 1728000 )) inv in_RA9 open subscription_cycle 113800 0 A price_A:109900 price_XLA:3900:1)")" = applied ] \
  && [ "$(q "select status from public.subscriptions where business_id = '$BA'")" = past_due ] && [ "$(q "select count(*) from public.billing_extra_lines where business_id = '$BA' and status in ('active', 'ending')")" = 1 ] \
  && ok "a failed monthly bill: the whole account goes past due as before (BIL-6); no separate cut off" || bad "grace"

# ---- 12. who may run what; nothing for the public
[ -n "$(as "${U}01" "select public.zella_extra_line_begin('$L3')" | grep -i 'permission denied')" ] && ok "signed in users can't run the server steps" || bad "grants"
[ "$(q "select count(*) from pg_class where relname = 'billing_extra_lines' and relrowsecurity")" = 1 ] && [ -n "$(as "${U}01" "select count(*) from public.billing_extra_lines" | grep -i 'permission denied')" ] \
  && ok "row security on, no client can read the table" || bad "rls"
if ! zown_now; then   # (a rollback is never run on production now)
# an archived original that is not the version this file replaced: refused before anything changes, the archive kept
SIG=$(q "select signature from public.zella_function_archive where migration = '$M' order by signature limit 1")
q "update public.zella_function_archive set definition = definition || ' ' where migration = '$M' and signature = '$SIG'" > /dev/null
[ "$(rollback_try $M)" = ROLLBACK_DRIFT ] && [ "$(q "select count(*) from public.zella_function_archive where migration = '$M' and signature = '$SIG'")" = 1 ] \
  && ok "the rollback checks each archived original before changing anything (ROLLBACK_DRIFT, archive kept)" || bad "archive check: $(rollback_err $M)"
q "update public.zella_function_archive set definition = left(definition, length(definition) - 1) where migration = '$M' and signature = '$SIG'" > /dev/null
[ "$(rollback_try $M)" = ROLLBACK_HAS_DATA ] && ok "the rollback refuses while lines exist (DB-4)" || bad "rollback data: $(rollback_err $M)"
fi
loc_done
