#!/bin/bash
# The owner's eight money rules of 3 Dec 2026 for paid extra locations and numbers (sql/zella_extra_line_money_rules.sql,
# R1 to R7; sql/zella_extra_number_capacity.sql, R8). Stripe is never called here: each command's answer is recorded
# as the worker would, each Stripe event is a made up object applied through the real pipeline. The same rules against
# the fake Stripe: fake_flow_test.ts (run at the end). Isolated server only (QA-1); fake businesses, people, cards and
# numbers (SEC-4). Template: ZPG_TEMPLATE (default zxrules_live); database ZT_DB (default zxrules).
# ZT_STATE=now (default): production now plus sql/zella_stripe_schedule_phases.sql while that is pending (audit S1, 22 Dec
#   2026: a schedule keeps every item and never sends phases[iterations]; the fake refuses it, as Stripe does).
#   ZT_NO_S1=1 leaves that file out: R7 must fail.
# ZT_STATE=before: the state sql/zella_extra_number_capacity.sql met, with that file's own apply and rollback cycle.
# ZT_BEFORE=1 (with ZT_STATE=before) runs the same checks without the two files (the failing run before the change, for TDD).
set -u
export ZLIVE_BUSINESSES=1   # a business written as live gets its fallback number first, as a real one (tests/lib/live_businesses.sql)
STATE=${ZT_STATE:-now}; S1=zella_stripe_schedule_phases
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zxrules_live}
# the state sql/zella_extra_number_capacity.sql meets (tests/lib/state_before.sh): production just before it, now that
# it is applied (batch 3, 16 Dec 2026); before that, production now plus the pending files before it
if [ "$STATE" = now ]; then export LOC_BASE=now; else export LOC_BASE=before:zella_extra_number_capacity; fi
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/../locations/lib.sh"
loc_build ${ZT_DB:-zxrules}
BEFORE=${ZT_BEFORE:-0}
R=zella_extra_line_money_rules; C=zella_extra_number_capacity
loc_people
BA=$(mkbiz 'Test Acme Salons' 'America/Los_Angeles'); BB=$(mkbiz 'Test Other Salon' 'America/Denver'); BC=$(mkbiz 'Test Corner Barber' 'America/Chicago')
industry "$BA" beauty-salon; industry "$BB" beauty-salon; industry "$BC" beauty-salon
plan "$BA" apex 3 > /dev/null; plan "$BB" apex 3 > /dev/null; plan "$BC" apex 1 > /dev/null
member "$BA" "${U}01" owner > /dev/null; member "$BA" "${U}02" admin > /dev/null
member "$BB" "${U}06" owner > /dev/null; member "$BC" "${U}04" owner > /dev/null
# owner decision (4 Dec 2026): this file comes after sql/zella_stripe_owner_pay.sql, which needs the email fixes chain
# these files are in production now (sql/MANIFEST); the pending ones before this file come in deploy order
for f in "${LOC_FILES[@]}" zella_location_number_billing zella_email_intents_one_queue zella_billing_email_fixes zella_stripe_embedded_checkout zella_stripe_owner_pay; do
  in_production $f || { bad "needs $f, which is not in production (sql/MANIFEST)"; loc_done; exit 1; }; done

if [ "$STATE" = now ]; then
  for f in $R $C; do in_production $f || { bad "needs $f, which is not in production (sql/MANIFEST)"; loc_done; exit 1; }; done
  if [ "${ZT_NO_S1:-0}" = 1 ]; then echo "BEFORE: $S1 is not applied"
  elif in_production $S1; then ok "production now has $S1"
  else apply $S1 && ok "production now, plus $S1" || { bad "$S1: $(apply_err $S1)"; loc_done; exit 1; }; fi
elif [ "$BEFORE" = 1 ]; then echo "BEFORE: the two files are not applied"; else
  # R1 to R7 (zella_extra_line_money_rules) are in production since (sql/MANIFEST), and later files build on what it
  # made, so its rollback isn't this suite's to run any more (its apply and rollback cycle ran before it was deployed);
  # applying it again must still change nothing (DB-2). R8 (zella_extra_number_capacity) is pending: the whole cycle
  if in_production $R; then
    S_R=$(snapshot); apply $R && [ "$(snapshot)" = "$S_R" ] && ok "R1 to R7 (in production): applying the file again changes nothing" || bad "R1 to R7 reapply: $(apply_err $R)"
  else apply_cycle $R; fi
  apply_cycle $C
fi

# ---- a paying Stripe customer (links as Checkout leaves them)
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
q "update public.platform_settings set value = 'true' where key = 'payments_live'" > /dev/null
# the worker's answer to this business's next command of one kind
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
claimk() { # business kind: the worker claims the command (it is on its way to Stripe), no answer yet; prints its id
  local id; id=$(q "select id from public.billing_outbox where business_id = '$1' and kind = '$2' and status = 'pending' order by created_at limit 1")
  q "select id from public.zella_billing_outbox_claim(1, '$id')"
}
answer() { # outbox id, stripe id, extra response json: the answer to a command claimed earlier
  q "select public.zella_billing_outbox_result('$1', true, '$2', (select jsonb_build_object('id', '$2', 'livemode', false) || coalesce(body, '{}') - 'metadata' || '${3:-{\}}'::jsonb from public.billing_outbox where id = '$1'), null, false, false, (select attempts from public.billing_outbox where id = '$1'))"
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
# KEY=<attempt key> puts it on the invoice (parent.subscription_details.metadata); PAID=<unix seconds> is Stripe's paid
# time (default now for a paid invoice, NOPAID=1 leaves it out)
inv() {
  python3 - "$@" <<'PY'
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
o = {"id": i, "object": "invoice", "status": st, "currency": "usd", "amount_paid": int(paid), "amount_due": int(total), "total": int(total),
  "customer": "cus_" + sub, "billing_reason": reason, "livemode": False, "payment_intent": "pi_" + i, "next_payment_attempt": 1767225600,
  "parent": {"subscription_details": sd}, "lines": {"data": data, "has_more": False}}
if st == "paid" and not os.environ.get("NOPAID"): o["status_transitions"] = {"paid_at": int(os.environ.get("PAID", int(time.time())))}
print(json.dumps(o))
PY
}
line() { q "select $2 from public.billing_extra_lines where id = '$1'"; }
intents() { q "select count(*) from public.billing_email_intents where code = '$1'${2:+ and dedupe_key like '%$2%'}"; }
err() { q "select coalesce((select q.reason from public.billing_quarantine q where q.event_id = e.id), e.error, e.status) from public.billing_events e where e.external_event_id = '$1'"; }
MAIN=$(q "select id from public.locations where business_id = '$BA' and is_main")
newnum() { # reason: the business owner asks, the owner of Zella Voice approves; prints the line id
  local n; n=$(as "${U}01" "select public.zella_extra_number_request('$BA', '$MAIN', '$1') ->> 'line_id'")
  as "${U}07" "select public.zella_extra_line_decide('$n', true, 'Owner approves')" aal2 > /dev/null
  echo "$n"
}
own() { as "${U}01" "select x ->> '$2' from jsonb_array_elements(public.zella_owner_extra_lines('$BA') -> 'items') x where x ->> 'line_id' = '$1'" aal2; }
confirm() { # line, quote: the business owner confirms (before the change: the two argument confirm)
  if [ "$BEFORE" = 1 ]; then as "${U}01" "select public.zella_owner_extra_line_confirm('$BA', '$1') ->> 'changed'" aal2
  else as "${U}01" "select public.zella_owner_extra_line_confirm('$BA', '$1', $2) ->> 'changed'" aal2; fi
}
updates() { q "select count(*) from public.billing_outbox where kind = 'extra_update' and local_id = '$1'"; }
subevt() { # event id, collection method: Stripe says automatic payment is on or off
  evt "$1" customer.subscription.updated "{\"id\":\"sub_A\",\"object\":\"subscription\",\"status\":\"active\",\"cancel_at_period_end\":false,\"collection_method\":\"$2\",\"livemode\":false,\"items\":{\"data\":[{\"id\":\"si_A\",\"price\":{\"id\":\"price_A\"}}]}}"
}

# ================================================================================================================
# R4. Automatic payment off: refused before the quote (AUTO_DEBIT_OFF)
# ================================================================================================================
[ "$(subevt evt_cm1 send_invoice)" = applied ] && [ "$(q "select metadata ->> 'collection_method' from public.subscriptions where business_id = '$BA'")" = send_invoice ] \
  && ok "R4 Stripe's collection_method is kept on the subscription" || bad "R4 collection method not kept: $(q "select metadata from public.subscriptions where business_id = '$BA'")"
NA=$(newnum 'Second line for the front desk')
[ "$(line "$NA" status)/$(q "select count(*) from public.billing_outbox where local_id = '$NA'")" = "approved/0" ] \
  && ok "R4 automatic payment off: the approved line waits, no Price, no quote asked of Stripe" || bad "R4 quote asked: $(line "$NA" status)"
[ "$(own "$NA" reason_code)/$(own "$NA" can_refresh)" = "AUTO_DEBIT_OFF/false" ] && ok "R4 the owner sees reason AUTO_DEBIT_OFF and can't ask for an amount" || bad "R4 owner sees $(own "$NA" reason_code) $(own "$NA" can_refresh)"
[ "$(as "${U}01" "select public.zella_owner_extra_line_refresh('$BA', '$NA')" aal2)" = AUTO_DEBIT_OFF ] && ok "R4 asking for an amount refuses AUTO_DEBIT_OFF" || bad "R4 refresh $(as "${U}01" "select public.zella_owner_extra_line_refresh('$BA', '$NA')" aal2)"
subevt evt_cm2 charge_automatically > /dev/null
[ "$(as "${U}01" "select public.zella_owner_extra_line_refresh('$BA', '$NA') ->> 'status'" aal2)" = preparing ] && ok "R4 automatic payment back on: the amount is asked for" || bad "R4 refresh on"
sentk "$BA" extra_price price_XNA '{"unit_amount":1500}' > /dev/null; sentk "$BA" extra_preview upcoming_a1 '{"total":1000}' > /dev/null
Q1=$(own "$NA" quote_id)
subevt evt_cm3 send_invoice > /dev/null
[ "$(confirm "$NA" "${Q1:-0}")" = AUTO_DEBIT_OFF ] && [ "$(updates "$NA")" = 0 ] && ok "R4 switched off after the quote: confirm refuses AUTO_DEBIT_OFF, nothing sent" || bad "R4 confirm while off"
subevt evt_cm4 charge_automatically > /dev/null

# ================================================================================================================
# R3. The confirm names the quote the owner saw (QUOTE_CHANGED)
# ================================================================================================================
[ -n "$Q1" ] && [ "$Q1" = "$(line "$NA" proration_date)" ] && ok "R3 the owner's list gives the quote (its proration time)" || bad "R3 quote id '$Q1'"
[ "$(confirm "$NA" "$((${Q1:-0} + 1))")" = QUOTE_CHANGED ] && [ "$(updates "$NA")" = 0 ] && ok "R3 another quote: QUOTE_CHANGED, nothing sent" || bad "R3 wrong quote accepted"
# tab B: the quote expired, a fresh one is asked for; tab A still shows the first one
q "update public.billing_extra_lines set preview_expires_at = now() - interval '1 second' where id = '$NA'" > /dev/null; sleep 1.1
as "${U}01" "select public.zella_owner_extra_line_refresh('$BA', '$NA')" aal2 > /dev/null
sentk "$BA" extra_preview upcoming_a2 '{"total":1100}' > /dev/null
Q2=$(own "$NA" quote_id)
if [ "$BEFORE" != 1 ]; then
  # review of #188: past pay_by the owner is offered no action (each would refuse); the deadline is read on the wall clock
  PB=$(line "$NA" pay_by)
  q "update public.billing_extra_lines set pay_by = now() - interval '1 second' where id = '$NA'" > /dev/null
  [ "$(own "$NA" can_confirm)/$(own "$NA" can_refresh)/$(own "$NA" can_retry)" = "false/false/false" ] && ok "past pay_by the owner is offered no confirm, new amount or retry" \
    || bad "pay_by flags $(own "$NA" can_confirm)/$(own "$NA" can_refresh)/$(own "$NA" can_retry)"
  q "update public.billing_extra_lines set pay_by = clock_timestamp() + interval '1 second' where id = '$NA'" > /dev/null
  ( PGAPPNAME=zlk1 "${P[@]}" -c "begin" -c "select 1 from public.billing_extra_lines where id = '$NA' for update" -c "select pg_sleep(2)" -c "commit" > /dev/null 2>&1 ) &
  UP=no; for i in $(seq 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zlk1' and query like 'select pg_sleep%'")" = 1 ] && { UP=yes; break; }; sleep 0.1; done
  RC=$(confirm "$NA" "${Q2:-0}"); wait
  [ "$UP" = yes ] && [ "$RC" = PREVIEW_EXPIRED ] && [ "$(updates "$NA")" = 0 ] && ok "a confirm that waited on the line past pay_by is refused (PREVIEW_EXPIRED), nothing sent" || bad "wall clock: $UP $RC"
  q "update public.billing_extra_lines set pay_by = '$PB' where id = '$NA'" > /dev/null
fi
[ "$(confirm "$NA" "${Q1:-0}")" = QUOTE_CHANGED ] && [ "$(updates "$NA")" = 0 ] && ok "R3 tab A confirms the old quote after tab B refreshed: QUOTE_CHANGED, nothing sent" || bad "R3 stale quote confirmed"
[ "$(confirm "$NA" "${Q2:-0}")/$(confirm "$NA" "${Q2:-0}")" = "true/false" ] && [ "$(updates "$NA")" = 1 ] && ok "R3 the quote seen confirms once; again changes nothing" || bad "R3 confirm Q2"
[ "$(confirm "$NA" "${Q1:-0}")" = QUOTE_CHANGED ] && ok "R3 the old quote after the confirm: still QUOTE_CHANGED" || bad "R3 old quote after confirm"
[ -n "$(as "${U}01" "select public.zella_owner_extra_line_confirm('$BA', '$NA')" aal2 | grep 'does not exist')" ] && ok "R3 the confirm without a quote no longer exists" || bad "R3 two argument confirm still there"

# ================================================================================================================
# R1. One key per attempt; only the current key is granted; never by Price alone
# ================================================================================================================
[ "$(line "$NA" "attempt_no || ',' || attempt_key")" = "2,$NA:2" ] && ok "R1 each attempt has its own key (the refresh started attempt 2)" || bad "R1 key $(line "$NA" "attempt_no || ',' || attempt_key")"
[ "$(q "select body #>> '{metadata,zella_extra_attempt}' from public.billing_outbox where kind = 'extra_update' and local_id = '$NA'")" = "$NA:2" ] \
  && ok "R1 the update carries the key to Stripe (subscription metadata zella_extra_attempt)" || bad "R1 key not sent"
sentk "$BA" extra_update sub_A '{"latest_invoice":"in_X2"}' > /dev/null
q "update public.billing_outbox set updated_at = now() - interval '1 minute' where kind = 'extra_update' and local_id = '$NA'" > /dev/null
evt evt_pe1 customer.subscription.pending_update_expired '{"id":"sub_A","object":"subscription","status":"active","livemode":false}' > /dev/null
[ "$(line "$NA" "status || ',' || failure_code || ',' || stripe_invoice_id")" = "payment_failed,PAYMENT_NOT_COMPLETED,in_X2" ] && ok "R1 Stripe dropped attempt 2's update: a fresh amount may follow" || bad "R1 expired $(line "$NA" "status || ',' || failure_code")"
sleep 1.1
as "${U}01" "select public.zella_owner_extra_line_refresh('$BA', '$NA')" aal2 > /dev/null
[ "$(line "$NA" "attempt_key || ',' || coalesce(stripe_invoice_id, '-')")" = "$NA:3,-" ] && ok "R1 the refresh starts attempt 3 with a new key and no invoice bound" || bad "R1 refresh keeps $(line "$NA" "attempt_key || ',' || coalesce(stripe_invoice_id, '-')")"
sentk "$BA" extra_preview upcoming_a3 '{"total":1000}' > /dev/null
confirm "$NA" "$(own "$NA" quote_id)" > /dev/null
sentk "$BA" extra_update sub_A '{"latest_invoice":"in_X3"}' > /dev/null
[ "$(line "$NA" stripe_invoice_id)" = in_X3 ] && ok "R1 the refreshed attempt's invoice is bound (not the first one)" || bad "R1 bound $(line "$NA" stripe_invoice_id)"
[ "$(KEY="$NA:2" evt evt_x2 invoice.paid "$(KEY="$NA:2" inv in_X2 paid subscription_update 1000 1000 A price_XNA:1000:1:si_XNA)")" = applied ] \
  && [ "$(line "$NA" status)" = confirmed ] && [ "$(q "select count(*) from public.billing_outbox where kind = 'refund' and body ->> 'payment_intent' = 'pi_in_X2'")" = 1 ] \
  && ok "R1 attempt 2's invoice paid late: never granted, refunded; attempt 3 still waits" || bad "R1 old attempt: $(line "$NA" status) $(err evt_x2)"
[ "$(q "select count(*) from public.billing_outbox where kind = 'extra_revert'")" = 0 ] && [ "$(q "select count(*) from public.platform_alerts where kind = 'billing_extra_late_payment' and detail like '%earlier payment attempt%by hand%'")" = 1 ] \
  && ok "R1 its item is not touched while attempt 3 may be at Stripe; a person is told to check it" || bad "R1 stale revert"
[ "$(evt evt_x3a invoice.paid "$(inv in_X3 paid subscription_update 1000 1000 A price_XNA:1000:1:si_XNA)")" = quarantined ] && [ "$(line "$NA" status)" = confirmed ] \
  && ok "R1 an invoice without an attempt key: quarantined, never matched by its Price" || bad "R1 no key: $(line "$NA" status) $(err evt_x3a)"
[ "$(evt evt_x3 invoice.paid "$(KEY="$NA:3" inv in_X3 paid subscription_update 1000 1000 A price_XNA:1000:1:si_XNA)")" = applied ] && [ "$(line "$NA" status)" = active ] \
  && ok "R1 the current attempt's invoice: granted" || bad "R1 current: $(line "$NA" status) $(err evt_x3)"
[ "$(evt evt_x3b invoice.paid "$(KEY="$NA:3" inv in_X3 paid subscription_update 1000 1000 A price_XNA:1000:1:si_XNA)")" = applied ] \
  && [ "$(q "select count(*) from public.billing_extra_lines where status = 'active'")/$(q "select count(*) from public.billing_outbox where kind = 'refund'")" = "1/1" ] \
  && ok "R1 a second event for it adds and refunds nothing (BIL-3)" || bad "R1 second event"

# ================================================================================================================
# R2 (and the "two unbound lines of one Price" thread). Cancel while the update is on its way; the invoice that
# arrives for the cancelled line is voided at once; its payment is refunded and never granted to another line
# ================================================================================================================
NB=$(newnum 'A third line')
sentk "$BA" extra_preview upcoming_b1 '{"total":1000}' > /dev/null
confirm "$NB" "$(own "$NB" quote_id)" > /dev/null
OB=$(claimk "$BA" extra_update)
[ "$(as "${U}01" "select public.zella_owner_extra_line_cancel('$BA', '$NB') ->> 'status'" aal2)" = cancelled ] && ok "R2 cancel stays allowed while the update is on its way" || bad "R2 cancel"
NC=$(newnum 'A fourth line')
sentk "$BA" extra_preview upcoming_c1 '{"total":1000}' > /dev/null
confirm "$NC" "$(own "$NC" quote_id)" > /dev/null
[ "$(line "$NC" status)/$(line "$NB" stripe_price)" = "confirmed/$(line "$NC" stripe_price)" ] && ok "R2 another line of the same Price is now waiting for its own invoice" || bad "R2 setup $(line "$NC" status)"
answer "$OB" sub_A '{"latest_invoice":"in_B1"}' > /dev/null
[ "$(q "select string_agg(idempotency_key || ' ' || path, ',') from public.billing_outbox where kind = 'extra_void' and local_id = '$NB'")" = "extra_void:$NB:in_B1 /v1/invoices/in_B1/void" ] \
  && [ "$(line "$NB" "status || ',' || stripe_invoice_id")" = "cancelled,in_B1" ] && [ "$(line "$NC" "coalesce(stripe_invoice_id, '-')")" = "-" ] \
  && ok "R2 the cancelled line's invoice arrives: voided at once; never bound to the other line" || bad "R2 late invoice: $(q "select count(*) from public.billing_outbox where kind = 'extra_void' and local_id = '$NB'") $(line "$NB" "status || ',' || coalesce(stripe_invoice_id, '-')")"
KEY="$NB:1" evt evt_bf invoice.payment_failed "$(KEY="$NB:1" inv in_B1 open subscription_update 1000 0 A price_XNA:1000)" > /dev/null
[ "$(q "select count(*) from public.billing_outbox where kind = 'extra_void' and local_id = '$NB'")/$(line "$NC" status)" = "1/confirmed" ] \
  && ok "R2 its failed payment event: the same void (once), the other line untouched" || bad "R2 failed event: $(line "$NC" "status || ',' || coalesce(failure_code, '-')")"
[ "$(evt evt_bp invoice.paid "$(KEY="$NB:1" inv in_B1 paid subscription_update 1000 1000 A price_XNA:1000:1:si_XNA)")" = applied ] \
  && [ "$(line "$NC" status)/$(line "$NB" failure_code)" = "confirmed/LATE_PAYMENT_REFUNDED" ] && [ "$(q "select count(*) from public.billing_outbox where kind = 'refund' and body ->> 'payment_intent' = 'pi_in_B1'")" = 1 ] \
  && ok "R1 R2 paid before the void reached Stripe: refunded, and never granted to the other line of that Price" || bad "R2 paid: NC $(line "$NC" status) NB $(line "$NB" failure_code) $(err evt_bp)"
sentk "$BA" extra_void in_B1 '{"status":"void"}' > /dev/null
sentk "$BA" extra_update sub_A '{"latest_invoice":"in_C1"}' > /dev/null
[ "$(evt evt_cp invoice.paid "$(KEY="$NC:1" inv in_C1 paid subscription_update 1000 1000 A price_XNA:1000:1:si_XNA)")" = applied ] && [ "$(line "$NC" status)" = active ] \
  && ok "R1 the other line's own invoice: granted" || bad "R1 NC: $(line "$NC" status) $(err evt_cp)"

# ================================================================================================================
# R5. A void Stripe refuses: cancelled with VOID_FAILED and an admin alert to void it by hand
# ================================================================================================================
ND=$(newnum 'A fifth line')
sentk "$BA" extra_preview upcoming_d1 '{"total":1000}' > /dev/null
confirm "$ND" "$(own "$ND" quote_id)" > /dev/null
sentk "$BA" extra_update sub_A '{"latest_invoice":"in_D1"}' > /dev/null
evt evt_df invoice.payment_failed "$(KEY="$ND:1" inv in_D1 open subscription_update 1000 0 A price_XNA:1000)" > /dev/null
[ "$(line "$ND" "status || ',' || failure_code")" = "payment_failed,PAYMENT_FAILED" ] && ok "R1 a failed payment finds its line by its key" || bad "R1 failed $(line "$ND" "status || ',' || coalesce(failure_code, '-')")"
as "${U}01" "select public.zella_owner_extra_line_cancel('$BA', '$ND')" aal2 > /dev/null
refusedk "$BA" extra_void '{"error":{"type":"invalid_request_error","code":"invoice_not_open"}}' > /dev/null
[ "$(line "$ND" "status || ',' || failure_code")" = "cancelled,VOID_FAILED" ] && ok "R5 Stripe refused the void: the line is cancelled with reason VOID_FAILED (no longer stuck cancelling)" || bad "R5 $(line "$ND" "status || ',' || coalesce(failure_code, '-')")"
[ "$(q "select count(*) from public.platform_alerts where kind = 'billing_extra_void_failed' and detail like '%in_D1%by hand in Stripe%'")" = 1 ] && ok "R5 an urgent alert tells an admin to void in_D1 by hand in Stripe" || bad "R5 alert"
NE=$(newnum 'A sixth line')
[ "$(line "$NE" status)" = preparing ] && ok "R5 the business can start another extra afterwards" || bad "R5 blocked $(line "$NE" status)"

# ================================================================================================================
# R6. Stripe's paid time against pay_by: on time granted, late refunded as the sweep does
# ================================================================================================================
sentk "$BA" extra_preview upcoming_e1 '{"total":1000}' > /dev/null
confirm "$NE" "$(own "$NE" quote_id)" > /dev/null
sentk "$BA" extra_update sub_A '{"latest_invoice":"in_E1"}' > /dev/null
q "update public.billing_extra_lines set pay_by = now() - interval '1 hour' where id = '$NE'" > /dev/null   # the hourly sweep has not run yet
[ "$(evt evt_ep invoice.paid "$(KEY="$NE:1" PAID=$(date +%s) inv in_E1 paid subscription_update 1000 1000 A price_XNA:1000:1:si_XNA)")" = applied ] \
  && [ "$(line "$NE" "status || ',' || failure_code")" = "cancelled,LATE_PAYMENT_REFUNDED" ] && [ "$(q "select count(*) from public.billing_outbox where kind = 'refund' and body ->> 'payment_intent' = 'pi_in_E1'")" = 1 ] \
  && ok "R6 paid after pay_by (before the sweep ran): not granted, refunded" || bad "R6 late: $(line "$NE" "status || ',' || coalesce(failure_code, '-')") $(err evt_ep)"
[ "$(intents E13 "$NE")" = 1 ] && ok "R6 and the owners get Nothing was added, as from the sweep" || bad "R6 E13 $(intents E13 "$NE")"
NF=$(newnum 'A seventh line')
sentk "$BA" extra_preview upcoming_f1 '{"total":1000}' > /dev/null
confirm "$NF" "$(own "$NF" quote_id)" > /dev/null
sentk "$BA" extra_update sub_A '{"latest_invoice":"in_F1"}' > /dev/null
q "update public.billing_extra_lines set pay_by = now() - interval '1 hour' where id = '$NF'" > /dev/null
[ "$(evt evt_fn invoice.paid "$(KEY="$NF:1" NOPAID=1 inv in_F1 paid subscription_update 1000 1000 A price_XNA:1000:1:si_XNA)")" = quarantined ] && [ "$(line "$NF" status)" = confirmed ] \
  && ok "R6 no paid time from Stripe: quarantined, nothing granted or refunded" || bad "R6 no paid time: $(line "$NF" status) $(err evt_fn)"
[ "$(evt evt_fp invoice.paid "$(KEY="$NF:1" PAID=$(( $(date +%s) - 7200 )) inv in_F1 paid subscription_update 1000 1000 A price_XNA:1000:1:si_XNA)")" = applied ] && [ "$(line "$NF" status)" = active ] \
  && ok "R6 paid before pay_by but heard of after it: granted" || bad "R6 on time: $(line "$NF" status) $(err evt_fp)"

# ================================================================================================================
# R7. Releasing an extra while a downgrade is scheduled also takes it out of the schedule's next phase
# ================================================================================================================
plan "$BA" apex 3 > /dev/null
q "select public.zella_stripe_link_add('price_A2', 'price', '$BA', false, 'plan_price', (select id from public.business_plans where business_id = '$BA' order by version desc limit 1), 59900)" > /dev/null
CH=$(q "insert into public.billing_plan_changes (business_id, subscription_id, from_plan_id, to_plan_id, direction, status, stripe_schedule_id, reason)
        select '$BA', s.id, (select id from public.business_plans where business_id = '$BA' order by version limit 1), (select id from public.business_plans where business_id = '$BA' order by version desc limit 1),
               'down', 'scheduled', 'sub_sched_A', 'Fewer calls now' from public.subscriptions s where s.business_id = '$BA' returning id" | head -1)
if [ "$STATE" = now ]; then
  # a sign-up add-on Stripe bills too, and the current phase exactly as Stripe gave it when the schedule was made
  q "with c as (insert into public.billing_checkouts (business_id, business_plan_id, mode, status, first_amount_minor, setup_fee_minor, idempotency_key)
                select '$BA', id, 'pay', 'paid', 1000, 0, 'zt-checkout-a' from public.business_plans where business_id = '$BA' order by version limit 1 returning id),
          a as (insert into public.billing_checkout_plan_addons (checkout_id, business_id, addon_code, catalog_version, quantity, unit_minor, billing_interval) select id, '$BA', 'extra_user', 'v-test', 1, 2000, 'monthly' from c returning id)
     select public.zella_stripe_link_add('price_ADA', 'price', '$BA', false, 'plan_addon_price', id, 2000) from a" > /dev/null
  PHA="{\"items\":[{\"price\":\"price_ADA\",\"quantity\":1},{\"price\":\"price_A\",\"quantity\":1},{\"price\":\"price_XNA\",\"quantity\":3}],\"start_date\":1797945489,\"end_date\":1800623889}"
  [ "$(q "select count(*) from information_schema.columns where table_name = 'billing_plan_changes' and column_name = 'stripe_phase'")" = 1 ] \
    && q "update public.billing_plan_changes set stripe_phase = '$PHA' where id = '$CH'" > /dev/null
fi
[ "$(q "select count(*) from public.billing_extra_lines where business_id = '$BA' and stripe_price = 'price_XNA' and status = 'active'")" = 3 ] && ok "R7 three extra numbers on the plan, a downgrade scheduled" || bad "R7 setup"
# the reverts of the R2 cancels go to Stripe first (the worker sends them within a minute): a Price's ends wait for them
for i in 1 2 3 4; do [ "$(sentk "$BA" extra_revert sub_A)" = none ] && break; done
[ "$(as "${U}01" "select public.zella_extra_number_release('$NC', 'Not needed') ->> 'status'" aal2)" = ending ] && ok "R7 the owner releases one" || bad "R7 release"
SB=$(q "select body from public.billing_outbox where kind = 'extra_schedule' and local_id = '$NC'")
[ "$(q "select path || ' ' || idempotency_key from public.billing_outbox where kind = 'extra_schedule' and local_id = '$NC'")" = "/v1/subscription_schedules/sub_sched_A extra_schedule:$NC:$CH" ] \
  && ok "R7 the schedule is updated too" || bad "R7 no schedule update: $SB"
if [ "$STATE" = now ]; then
  [ "$(jq -c '[.proration_behavior, .end_behavior, [.phases[].items | map([.price, .quantity])], [.phases[].proration_behavior], .phases[0].start_date]' <<< "$SB" 2> /dev/null)" \
      = '["none","release",[[["price_ADA",1],["price_A",1],["price_XNA",2]],[["price_ADA",1],["price_A2",1],["price_XNA",2]]],["none","none"],1797945489]' ] \
    && ok "R7 both phases list the 2 extras still active and keep the sign-up add-on, with Stripe's dates, nothing prorated" || bad "R7 phases $SB"
  [ "$(jq -c '[.phases[1].duration, (tostring | contains("iterations"))]' <<< "$SB" 2> /dev/null)" = '[{"interval":"month","interval_count":1},false]' ] \
    && ok "R7 one month by duration: phases[iterations], which Stripe refuses, is not sent" || bad "R7 iterations: $SB"
else
[ "$(echo "$SB" | jq -c '[.proration_behavior, .end_behavior, .phases[0].items, .phases[1].items]' 2> /dev/null)" \
    = '["none","release",[{"price":"price_A","quantity":1},{"price":"price_XNA","quantity":2}],[{"price":"price_A2","quantity":1},{"price":"price_XNA","quantity":2}]]' ] \
  && [ "$(echo "$SB" | jq '.phases[0].start_date')" = "$(q "select extract(epoch from current_period_start)::bigint from public.subscriptions where business_id = '$BA'")" ] \
  && ok "R7 both phases list the 2 extras still active (the next phase can't bring it back), nothing prorated" || bad "R7 phases $SB"
fi
[ "$(q "select body #>> '{items,0,quantity}' from public.billing_outbox where kind = 'extra_end' and local_id = '$NC'")" = 2 ] && ok "R7 and the subscription's quantity drops to 2 as before" || bad "R7 end"
if [ "$STATE" = now ]; then
  refusedk "$BA" extra_schedule '{"status":404,"type":"invalid_request_error","code":"resource_missing"}' > /dev/null   # the worker's own shape
  [ "$(q "select count(*) from public.platform_alerts where severity = 'urgent' and detail like '%sub_sched_A%' and meta ->> 'change_id' = '$CH'")/$(q "select path from public.billing_outbox where idempotency_key = 'release:$CH'")/$(q "select count(*) from public.platform_alerts where kind = 'billing_outbox_held' and business_id = '$BA' and detail like 'extra_schedule%'")" \
      = "1//v1/subscription_schedules/sub_sched_A/release/0" ] && ok "R7 Stripe refused the schedule update: its release is asked for (its next phase would bill the extra again), one urgent alert" || bad "R7 refused"
  # ARC-7: the downgrade's own phases come from the same builder
  q "select public.zella_stripe_after_schedule(row(gen_random_uuid(), '$BA', 'schedule', 'k-test-sched', 'POST', '/v1/subscription_schedules', '{}'::jsonb, 'plan_change', '$CH', 'sent', 1, now(), null, now(), 'sub_sched_A', ('{\"livemode\":false,\"phases\":[' || '$PHA' || ']}')::jsonb, null, now(), now())::public.billing_outbox)" > /dev/null 2>&1
  [ "$(q "select body -> 'phases' = public.zella_extra_schedule_phases(c) from public.billing_outbox o, public.billing_plan_changes c where o.idempotency_key = 'downgrade:$CH:phases' and c.id = '$CH'")" = t ] \
    && ok "R7 a new downgrade's phases come from the same builder (ARC-7)" || bad "R7 builder"
else
refusedk "$BA" extra_schedule '{"error":{"type":"invalid_request_error","code":"resource_missing"}}' > /dev/null
[ "$(q "select count(*) from public.platform_alerts where kind = 'billing_extra_schedule_failed' and detail like '%sub_sched_A%'")" = 1 ] && ok "R7 Stripe refused the schedule update: an admin is told to remove it by hand" || bad "R7 alert"
# ARC-7: the downgrade's own phases come from the same builder
q "select public.zella_stripe_after_schedule(row(gen_random_uuid(), '$BA', 'schedule', 'k-test-sched', 'POST', '/v1/subscription_schedules', '{}'::jsonb, 'plan_change', '$CH', 'sent', 1, now(), null, now(), 'sub_sched_A', '{\"livemode\":false}'::jsonb, null, now(), now())::public.billing_outbox)" > /dev/null 2>&1
[ "$(q "select body -> 'phases' = public.zella_extra_schedule_phases(c) from public.billing_outbox o, public.billing_plan_changes c where o.idempotency_key = 'downgrade:$CH:phases' and c.id = '$CH'")" = t ] \
  && ok "R7 a new downgrade's phases come from the same builder (ARC-7)" || bad "R7 builder"
fi

# ================================================================================================================
# R8. A paid extra number raises the number limit (the plan limit check, one place)
# ================================================================================================================
num() { "${P[@]}" -c "insert into public.business_phone_numbers (business_id, e164, status) values ('$1', '$2', 'active') returning 'ok'" 2>&1 | sed -E 's/^(psql:[^E]*)?ERROR: +([A-Z][A-Z_]+).*/\2/' | head -1; }
MC=$(q "select id from public.locations where business_id = '$BC' and is_main")
num "$BC" +15555550191 > /dev/null
[ "$(num "$BC" +15555550192)" = PHONE_NUMBER_LIMIT_REACHED ] && ok "R8 at the plan's 1 number, a second is refused" || bad "R8 plan limit"
XC=$(q "insert into public.billing_extra_lines (business_id, kind, location_id, catalog_version, price_cents, status, reason, requested_by, requested_as, stripe_price, stripe_item, activated_at)
        values ('$BC', 'extra_phone_number', '$MC', 'v-test', 1500, 'active', 'Test fixture line', '${U}04', 'business_owner', 'price_XNC', 'si_XNC', now()) returning id" | head -1)
[ "$(num "$BC" +15555550192)" = ok ] && ok "R8 with one paid extra number, the second number is assigned" || bad "R8 extra not counted"
[ "$(num "$BC" +15555550193)" = PHONE_NUMBER_LIMIT_REACHED ] && ok "R8 a third is still refused (one extra, one more)" || bad "R8 third"
lim() { as "${U}04" "select public.zella_plan_limit_state('$BC') #>> '{phone_numbers,limit}'"; }
[ "$(lim)" = 2 ] && ok "R8 the limit shown is the enforced one (1 + 1)" || bad "R8 state $(lim)"
q "update public.billing_extra_lines set status = 'ending', ends_at = now() + interval '1 day' where id = '$XC'" > /dev/null
[ "$(lim)" = 2 ] && ok "R8 a released number still counts until its paid period ends" || bad "R8 ending $(lim)"
q "update public.billing_extra_lines set status = 'ended', ends_at = now() - interval '1 minute' where id = '$XC'" > /dev/null
[ "$(lim)" = 1 ] && ok "R8 once ended, it no longer counts" || bad "R8 ended $(lim)"
[ "$(as "${U}06" "select public.zella_plan_limit_state('$BC')")" = NOT_ALLOWED ] && ok "R8 another business's owner can't read it (TEN-7)" || bad "R8 cross read"

# ================================================================================================================
# R1, R2 and R7 against the fake Stripe (the worker's own send step; never Stripe)
# ================================================================================================================
if [ -z "${ZT_NO_FAKE:-}" ]; then
  FOUT=$(cd "$HERE" && NO_COLOR=1 ZX_DB=$DB ZX_STATE=$STATE deno test --no-lock --allow-net=127.0.0.1 --allow-env --allow-run=psql --allow-read fake_flow_test.ts 2>&1)
  echo "$FOUT" | grep -E '\.\.\. (ok|FAILED)' | sed 's/^/  fake: /'
  grep -qE '^ok \| [0-9]+ passed \| 0 failed' <<< "$FOUT" && ok "the fake Stripe flow: $(echo "$FOUT" | grep -oE '[0-9]+ passed \| [0-9]+ failed' | tail -1)" \
    || bad "the fake Stripe flow: $(echo "$FOUT" | grep -E 'error|AssertionError|FAILED' | head -5)"
fi

# ================================================================================================================
# Review of #188: one quantity change per Price on its way to Stripe; a void left held is settled by the sweep
# ================================================================================================================
if [ "$BEFORE" != 1 ]; then
  for i in 1 2 3 4 5; do [ "$(sentk "$BA" extra_end sub_A)" = none ] && break; done   # every end sent so far
  read -r N2 N3 <<< "$(q "select string_agg(id::text, ' ' order by created_at) from public.billing_extra_lines where business_id = '$BA' and stripe_price = 'price_XNA' and status = 'active'")"
  [ -n "$N2" ] && [ -n "$N3" ] || bad "fixture: two active lines of price_XNA"
  [ "$(as "${U}01" "select public.zella_extra_number_release('$N2', 'Not needed') ->> 'status'" aal2)" = ending ] || bad "fixture: first release"
  [ "$(as "${U}01" "select public.zella_extra_number_release('$N3', 'Not needed either') ->> 'status'" aal2)" = EXTRA_CHARGE_PENDING ] && [ "$(line "$N3" status)" = active ] \
    && ok "a second end of the same Price while the first is still on its way to Stripe is refused (EXTRA_CHARGE_PENDING), nothing changed" || bad "serialize: $(line "$N3" status)"
  sentk "$BA" extra_end sub_A > /dev/null
  [ "$(as "${U}01" "select public.zella_extra_number_release('$N3', 'Not needed either') ->> 'status'" aal2)" = ending ] \
    && [ "$(q "select (body #>> '{items,0,quantity}')::text || '|' || coalesce(body #>> '{items,0,deleted}', '-') from public.billing_outbox where kind = 'extra_end' and local_id = '$N2'")/$(q "select coalesce(body #>> '{items,0,deleted}', '-') from public.billing_outbox where kind = 'extra_end' and local_id = '$N3'")" = "1|-/true" ] \
    && ok "once it is sent, the next end goes through: quantities 1, then the item removed" || bad "serialize after: $(q "select string_agg(body::text, ' ; ') from public.billing_outbox where kind = 'extra_end' and local_id in ('$N2', '$N3')")"
  # a void whose reply was lost past Stripe's idempotency window is held by the claim: the hourly sweep settles it like a
  # refused void (cancelled VOID_FAILED, an admin told to void it by hand), so the line never stays cancelling
  XH=$(q "insert into public.billing_extra_lines (business_id, kind, location_id, catalog_version, price_cents, status, reason, requested_by, requested_as, stripe_price, stripe_invoice_id, failure_code)
          select '$BB', 'extra_phone_number', l.id, 'v-test', 1500, 'cancelling', 'Test fixture line', '${U}06', 'business_owner', 'price_XNH', 'in_H1', 'CANCELLED_BY_OWNER'
            from public.locations l where l.business_id = '$BB' and l.is_main returning id" | head -1)
  [ -n "$XH" ] || bad "fixture: held void line"
  q "insert into public.billing_outbox (business_id, kind, idempotency_key, method, path, local_kind, local_id, status, attempts, error)
     values ('$BB', 'extra_void', 'extra_void:$XH:in_H1', 'POST', '/v1/invoices/in_H1/void', 'extra_line', '$XH', 'held', 1, 'reply lost after Stripe''s idempotency window')" > /dev/null
  # 200 older held voids of earlier invoices come first: the sweep picks only voids of each line's current invoice
  q "insert into public.billing_outbox (business_id, kind, idempotency_key, method, path, local_kind, local_id, status, attempts, error, created_at)
     select '$BB', 'extra_void', 'extra_void:$XH:in_old' || g, 'POST', '/v1/invoices/in_old' || g || '/void', 'extra_line', '$XH', 'held', 1, 'old', now() - interval '1 day' + g * interval '1 second'
       from generate_series(1, 200) g" > /dev/null
  q "select public.zella_extra_line_expire_due()" > /dev/null
  [ "$(line "$XH" "status || ',' || failure_code")" = "cancelled,VOID_FAILED" ] && [ "$(q "select count(*) from public.platform_alerts where kind = 'billing_extra_void_failed' and detail like '%in_H1%by hand in Stripe%'")" = 1 ] \
    && ok "a void left held (reply lost) is settled by the hourly sweep: cancelled VOID_FAILED, an admin told to void it by hand" || bad "held void: $(line "$XH" "status || ',' || coalesce(failure_code, '-')")"
fi

# ================================================================================================================
# Who may run what; the rollback refuses once lines carry keys (DB-4)
# ================================================================================================================
[ -n "$(as "${U}01" "select public.zella_extra_line_void_stray(x, 'in_Z') from public.billing_extra_lines x limit 1" | grep -i 'permission denied')" ] \
  && [ -n "$(as "${U}01" "select public.zella_extra_numbers_paid('$BA')" | grep -i 'permission denied')" ] && ok "signed in users can't run the server steps" || bad "grants"
[ "$(as "${U}02" "select public.zella_owner_extra_line_confirm('$BA', '$NF', 1)" aal2)" = NOT_ALLOWED ] && ok "a business admin can't confirm (only the business owner)" || bad "admin confirm"
[ "$(as "${U}06" "select public.zella_owner_extra_line_confirm('$BB', '$NF', 1)" aal2)" = NOT_FOUND ] && ok "another business's owner can't confirm it (TEN-7)" || bad "cross confirm"
# (later files build on both in production now, so their own rollbacks are this suite's to run only in ZT_STATE=before)
if [ "$BEFORE" != 1 ] && [ "$STATE" = before ]; then
  [ "$(rollback_try $R)" = ROLLBACK_HAS_DATA ] && ok "the rollback refuses while lines carry attempt keys (DB-4)" || bad "rollback data: $(rollback_err $R)"
  # a function someone changed by hand: both files and both rollbacks refuse, and change nothing (DB-3)
  PG0=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1); CP=${DB}_drift
  "${PG0[@]}" -d postgres -c "set client_min_messages = warning" -c "drop database if exists $CP" -c "create database $CP template $DB" > /dev/null
  "${PG0[@]}" -d "$CP" -c "do \$x\$ begin execute replace(pg_get_functiondef('public.zella_extra_line_begin(uuid)'::regprocedure), 'AS \$function\$', 'AS \$function\$ ');
     execute replace(pg_get_functiondef('public.zella_entitlement_allows(uuid,text,numeric)'::regprocedure), 'AS \$function\$', 'AS \$function\$ '); end \$x\$" > /dev/null
  out() { "${PG0[@]}" -d "$CP" -f "$1" 2>&1 | grep -m1 -oE 'VERSION_MISMATCH|ROLLBACK_DRIFT'; }
  [ "$(out "$REPO/sql/$R.sql")/$(out "$REPO/sql/rollback/${R}_rollback.sql")" = "VERSION_MISMATCH/ROLLBACK_DRIFT" ] && ok "R1-R7 file and rollback refuse a function changed by hand" || bad "drift R"
  [ "$(out "$REPO/sql/$C.sql")/$(out "$REPO/sql/rollback/${C}_rollback.sql")" = "VERSION_MISMATCH/ROLLBACK_DRIFT" ] && ok "R8 file and rollback refuse a function changed by hand" || bad "drift C"
  "${PG0[@]}" -d postgres -c "drop database $CP" > /dev/null
fi
loc_done
