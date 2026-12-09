#!/bin/bash
# A plan change or an extra line while the early bill's credit waits (owner decisions D-143, D-144, 5 Dec 2026;
# docs/PAYMENTS_ARCHITECTURE.md A7.3, A17 G-23), sql/zella_prepaid_changes.sql. Stripe is never called here: each
# command's answer is recorded as the billing worker would record it, and each Stripe event is a made up object applied
# through the real pipeline. The same flow against the local fake Stripe: fake_flow_test.ts (run at the end).
# Checks: before (a confirm queues the upgrade straight away, so its invoice would sweep the credit); apply, twice,
# rollback exact, twice, apply again; the gate (credit deleted first, the change held unchanged and queued under its
# original key once Stripe deleted it, the credit re-created once for the bill's total after the change's answer;
# repeats change nothing); a refused credit delete (the renewal used it): the change goes at once; the unpaid path
# (void, then v2 only after the void and the delete, BILL_REPLACED with replaced_by, the C1 says what it replaces, the
# invoice list); the paid path (credit swapped for the new total, never two at once, a top-up, the period opens only
# with both paid); the last hour (the confirm refused CHANGE_AFTER_RENEWAL with renews_at, nothing queued or held); a
# confirm and the renewal at the same moment, both orders, decided by the row lock; R2 (a downgrade or an extra line ending: reissue or swap and the
# refund alert); in the last hour no swap and the renewal "over-credited" alert; held changes released one at a time
# (CodeAnt I); CodeAnt round 5: an unknown credit refuses a confirm, held changes after a withdrawal (auto pay on:
# released; cancel, subscription ended: dropped; a confirm that would be held then is refused), void first with a payment landing before the void's answer; CodeAnt round 8: a refused top-up step no longer needed; CodeAnt rounds 11 and 12: the top-up withdrawn with a step on its way, a released change on leaving, a top-up paid before our void; server only; the rollback refuses while
# a bill holds G-23 data. Isolated server only (QA-1); fake businesses, people and cards (SEC-4). Template ZPG_TEMPLATE
# (default zpe_tpl), database ZT_DB (default zpe_changes). ZT_BEFORE=1: the "before" check only (red first, TDD).
set -u
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zpe_tpl}
HERE="$(cd "$(dirname "$0")" && pwd)"
. "$HERE/../locations/lib.sh"
loc_build ${ZT_DB:-zpe_changes}
M=zella_prepaid_changes
loc_people
# defined before the first apply: every exit after loc_build drops the database (CodeAnt on #708)
fin() { [ -n "${ZT_KEEP:-}" ] && { loc_done; return; }
        "${P[@]}" -d postgres -c "select pg_terminate_backend(pid) from pg_stat_activity where datname = '$DB' and pid <> pg_backend_pid()" > /dev/null
        "${P[@]}" -d postgres -c "drop database if exists \"$DB\"" > /dev/null 2>&1; loc_done; }
for f in "${LOC_FILES[@]}" zella_location_number_billing zella_plan_limits_closed zella_email_intents_one_queue zella_billing_email_fixes \
         zella_stripe_embedded_checkout zella_stripe_owner_pay zella_extra_line_money_rules zella_ai_model_gate zella_payment_stop \
         zella_payment_stop_automations zella_payment_stop_notice zella_payment_stop_renewal zella_prepaid_bills; do
  apply $f || { bad "needs $f: $(apply_err $f)"; fin; exit 1; }
done
q "update public.platform_settings set value = 'true' where key = 'payments_live'" > /dev/null
stripe_setup() { # business n collection_method period_end_from_now
  local plan_id; plan_id=$(q "select id from public.business_plans where business_id = '$1' order by version desc limit 1")
  q "select public.zella_stripe_link_add('cus_$2', 'customer', '$1', false); select public.zella_stripe_link_add('sub_$2', 'subscription', '$1', false, 'checkout', null, null);
     select public.zella_stripe_link_add('price_$2', 'price', '$1', false, 'plan_price', '$plan_id', 109900);
     insert into public.subscriptions (business_id, status, billing_interval, provider, external_subscription_id, current_period_start, current_period_end, metadata)
     values ('$1', 'active', 'monthly', 'stripe', 'sub_$2', now() + interval '$4' - interval '30 days', now() + interval '$4',
             jsonb_build_object('stripe_item', 'si_$2', 'stripe_price', 'price_$2', 'collection_method', '$3'));
     select public.zella_billing_open_period('$1', now())" > /dev/null || bad "setup $2"
}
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
# Stripe's refusal to delete an item already on an invoice, as the worker words it (the fake's code; Stripe's real code
# is NOT VERIFIED in test mode, CodeAnt D on #703)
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


# ---- G-23 helpers
# time passing also ends the current billing period at the moved renewal moment (so the next one can open)
move() { q "update public.prepaid_bills set period_start = now() + interval '$2' where business_id = '$1';
           update public.subscriptions set current_period_end = now() + interval '$2', current_period_start = now() + interval '$2' - interval '30 days' where business_id = '$1';
           update public.billing_periods set period_end = now() + interval '$2' where id = (select id from public.billing_periods where business_id = '$1' order by period_start desc limit 1)" > /dev/null; }
O1="${U}01"
newbiz() { # name letter period_end_from_now: auto pay off, the owner is ${U}01
  local b; b=$(mkbiz "Test $1 Salon" 'America/Chicago'); industry "$b" beauty-salon; plan "$b" apex 3 > /dev/null
  member "$b" "$O1" owner > /dev/null; stripe_setup "$b" "$2" send_invoice "$3"; echo "$b"; }
chain() { # business letter amount: the bill's four steps answered and Stripe's invoice.finalized applied
  sent "$1" prepay_invoice "in_${2}1" "{\"status\":\"draft\",\"customer\":\"cus_$2\"}" > /dev/null
  sent "$1" prepay_item "ii_${2}1" "{\"invoice\":\"in_${2}1\"}" > /dev/null; sent "$1" prepay_credit "ii_${2}C" '{"invoice":null}' > /dev/null
  sent "$1" prepay_finalize "in_${2}1" "{\"status\":\"open\",\"total\":$3,\"amount_due\":$3}" > /dev/null
  evt invoice.finalized "$(inv "in_${2}1" open manual "cus_$2" '' "$3" 0 "$(bill "$1" "extract(epoch from period_start)::bigint")" "item:ii_${2}1:$3")" > /dev/null; }
pay1() { evt invoice.paid "$(inv "$3" paid manual "cus_$2" '' "$4" "$4" "$(bill "$1" "extract(epoch from period_start)::bigint")" "item:x:$4")"; }   # business letter invoice amount
upgrade() { # business letter: a previewed upgrade to a $1,299 plan (a new plan version, its Price linked); prints the change id
  local np; np=$(q "insert into public.business_plans select (jsonb_populate_record(null::public.business_plans, to_jsonb(p) || jsonb_build_object('id', gen_random_uuid(),
     'version', p.version + 1, 'idempotency_key', 'g23-' || p.id, 'price_cents', 129900, 'effective_from', ${3:-p.effective_from}))).* from public.business_plans p where p.business_id = '$1' order by version desc limit 1 returning id")
  q "select public.zella_stripe_link_add('price_${2}2', 'price', '$1', false, 'plan_price', '$np', 129900)" > /dev/null
  q "insert into public.billing_plan_changes (business_id, subscription_id, from_plan_id, to_plan_id, direction, status, proration_date, preview_total_minor, preview_expires_at, created_by, reason)
     select '$1', s.id, (select id from public.business_plans where business_id = '$1' and id <> '$np' order by version desc limit 1), '$np', 'up', 'previewed',
            extract(epoch from now())::bigint, 3000, now() + interval '15 minutes', '${U}07', 'Test upgrade' from public.subscriptions s where s.business_id = '$1' returning id"; }
confirm() { as "$O1" "select public.zella_owner_plan_change_confirm('$1', '$2')" aal2; }
paid_change() { # the upgrade's invoice paid: the grant marks it applied and moves the Price (as zella_stripe_grant_plan_change_paid), then the G-23 line
  q "update public.billing_plan_changes set status = 'applied' where id = '$2'; update public.subscriptions set metadata = metadata || '{\"stripe_price\":\"price_${3}2\"}' where business_id = '$1'" > /dev/null
  srv "select public.zella_prepaid_change_paid('$1')"; }
confirm_err() { # the owner's confirm: its error and detail, or OK
  "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub','$O1','role','authenticated','aal','aal2')::text, true) is null; set local role authenticated;
    do \$d\$ declare d text; begin perform public.zella_owner_plan_change_confirm('$1', '$2'); raise notice 'OK';
      exception when others then get stacked diagnostics d = pg_exception_detail; raise notice '% %', sqlerrm, coalesce(d, ''); end \$d\$; commit;" 2>&1 | grep -oE 'NOTICE: +.*' | sed -E 's/NOTICE: +//'; }
ncmdk() { q "select count(*) from public.billing_outbox where idempotency_key = '$1'"; }
nalert() { q "select count(*) from public.platform_alerts where kind = '$2' and business_id = '$1' and severity = 'urgent'"; }
paystatus() { # owner's Pay now status on our invoice for a Stripe invoice: the result, or the error and its detail
  local iid; iid=$(q "select id from public.billing_invoices where stripe_invoice_id = '$1'")
  "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub','$O1','role','authenticated','aal','aal2')::text, true) is null; set local role authenticated;
    do \$d\$ declare v text; d text; begin perform public.zella_owner_invoice_pay_status('$iid');
      raise notice 'OK'; exception when others then get stacked diagnostics d = pg_exception_detail; raise notice '% %', sqlerrm, coalesce(d, ''); end \$d\$; commit;" 2>&1 | grep -oE 'NOTICE: +.*' | sed -E 's/NOTICE: +//'; }

# ---- before: the upgrade is queued at once while the credit waits, so its invoice would sweep the credit (G-23)
BU=$(newbiz Upton U '5 days'); srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null; chain "$BU" U 109900
CU=$(upgrade "$BU" U)
if [ -z "$(q "select to_regprocedure('public.zella_prepaid_change_gate(uuid,text,text,text,text,jsonb,text,uuid)')")" ]; then
  R0=$(q "begin; select set_config('request.jwt.claims', json_build_object('sub','$O1','role','authenticated','aal','aal2')::text, true); set local role authenticated;
     select public.zella_owner_plan_change_confirm('$BU', '$CU'); reset role; select 'n=' || count(*) from public.billing_outbox where business_id = '$BU' and kind = 'upgrade'; rollback;" 2>&1 | grep -o 'n=[0-9]*')
  [ "$R0" = n=1 ] && [ "$(bill "$BU" credit_status)" = placed ] && ok "before: the confirm queues the upgrade at once while the credit is placed (its invoice would sweep the credit)" || bad "before: $R0"
fi
[ "${ZT_BEFORE:-0}" = 1 ] && { fin; exit 1; }

apply_cycle $M

# ---- the gate: unpaid bill, more than 1 hour before the renewal (U)
EU=$(bill "$BU" "extract(epoch from period_start)::bigint")
R=$(confirm "$BU" "$CU")
[ "$(bill "$BU" "status || '|' || replace_stage || '|' || credit_status")" = "replacing|change|deleting" ] && [ "$(ncmd "$BU" upgrade)" = 0 ] \
  && [ "$(cmd "$BU" prepay_credit_delete idempotency_key)" = "prepay_credit_delete:ii_UC" ] \
  && ok "confirm with the credit placed: the credit is deleted first (prepay_credit_delete:<item>) and the upgrade is held" || bad "gate U: $R $(bill "$BU" "status || credit_status") $(ncmd "$BU" upgrade)"
[[ "$R" == *'"changed": true'* ]] && ok "the confirm answers confirmed" || bad "confirm answer $R"
[ "$(confirm "$BU" "$CU" | grep -c '"changed": false')/$(ncmd "$BU" prepay_credit_delete)/$(q "select jsonb_array_length(waiting_changes) from public.prepaid_bills where business_id = '$BU'")" = "1/1/1" ] \
  && ok "the same confirm again: nothing new (AUT-3)" || bad "confirm twice"
sent "$BU" prepay_credit_delete ii_UC '{"deleted":true}' > /dev/null
[ "$(cmd "$BU" upgrade "idempotency_key || '|' || (body ->> 'proration_behavior') || '|' || (body ->> 'proration_date' = (select proration_date::text from public.billing_plan_changes where id = '$CU'))")" = "upgrade:$CU|always_invoice|true" ] \
  && [ "$(bill "$BU" credit_status)" = deleted ] && [ "$(ncmd "$BU" prepay_credit_r)" = 0 ] \
  && ok "Stripe deleted the credit: the upgrade is queued under its original key, unchanged (the proration the owner saw)" || bad "release U $(ncmd "$BU" upgrade)"
sent "$BU" upgrade sub_U '{"latest_invoice":"in_UX"}' > /dev/null
[ "$(cmd "$BU" prepay_credit_r "(body ->> 'amount') || '|' || idempotency_key")" = "-109900|prepay:sub_U:$EU:v1:credit_r1" ] \
  && ok "Stripe answered the upgrade (its invoice exists): the credit is re-created for the bill's total, key ...:v1:credit_r1" || bad "credit_r U $(cmd "$BU" prepay_credit_r idempotency_key)"
q "select public.zella_stripe_after_upgrade(o) from public.billing_outbox o where business_id = '$BU' and kind = 'upgrade'" > /dev/null
srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
[ "$(ncmd "$BU" prepay_credit_r)" = 1 ] && ok "the after-send and the sweep again: never a second credit (BIL-3)" || bad "credit_r twice"
sent "$BU" prepay_credit_r ii_UR1 '{"invoice":null}' > /dev/null
[ "$(bill "$BU" "status || '|' || credit_status || '|' || stripe_credit_item_id || '|' || coalesce(replace_stage, '-')")" = "open|placed|ii_UR1|-" ] \
  && ok "the credit is back: the bill is open again with its credit placed" || bad "U back $(bill "$BU" "status || credit_status")"
# the upgrade paid: the unpaid bill is voided first; its credit is deleted only after Stripe confirmed the void (a payment
# may still land on v1 in between, #689 A7.3), and v2 is issued for the new total only after both
paid_change "$BU" "$CU" U > /dev/null
[ "$(bill "$BU" "status || '|' || replace_stage || '|' || total_minor || '|' || credit_status")" = "replacing|reissue|129900|placed" ] \
  && [ "$(cmd "$BU" prepay_void idempotency_key)" = "prepay_void:in_U1" ] && [ "$(ncmdk "prepay_credit_delete:ii_UR1")" = 0 ] && [ "$(ncmdk "prepay:sub_U:$EU:v2:invoice")" = 0 ] \
  && ok "the upgrade paid, bill unpaid: v1 is voided first, its credit is left in place until Stripe confirms the void; nothing of v2 yet" \
  || bad "reissue U $(bill "$BU" "status || coalesce(replace_stage,'') || credit_status") $(ncmdk "prepay_credit_delete:ii_UR1")"
[ "$(paystatus in_U1)" = "BILL_REPLACED {\"replaced_by\": null}" ] && ok "Pay now on v1 while it is being replaced: BILL_REPLACED (replaced_by null for now)" || bad "pay U1 $(paystatus in_U1)"
sent "$BU" prepay_void in_U1 '{"status":"void"}' > /dev/null
[ "$(cmd "$BU" prepay_credit_delete idempotency_key)/$(bill "$BU" credit_status)/$(ncmdk "prepay:sub_U:$EU:v2:invoice")" = "prepay_credit_delete:ii_UR1/deleting/0" ] \
  && ok "the void confirmed: then the credit delete; still no v2 (never two payable bills, one command at a time)" || bad "U after void $(bill "$BU" credit_status) $(ncmdk "prepay_credit_delete:ii_UR1")"
sent "$BU" prepay_credit_delete ii_UR1 '{"deleted":true}' > /dev/null
[ "$(bill "$BU" "version || '|' || status || '|' || replaces_invoice_id || '|' || amount_minor")" = "2|issuing|in_U1|129900" ] \
  && [ "$(cmd "$BU" prepay_invoice idempotency_key)" = "prepay:sub_U:$EU:v2:invoice" ] \
  && ok "the void and the credit delete confirmed: v2 for \$1,299 is issued on the same row, every key :v2:" || bad "v2 U $(bill "$BU" "version || status")"
sent "$BU" prepay_invoice in_U2 '{"status":"draft","customer":"cus_U"}' > /dev/null; sent "$BU" prepay_item ii_U2 '{"invoice":"in_U2"}' > /dev/null
[ "$(cmd "$BU" prepay_credit "(body ->> 'amount') || '|' || idempotency_key")" = "-129900|prepay:sub_U:$EU:v2:credit" ] && ok "v2's credit for the new total (one credit only)" || bad "v2 credit"
sent "$BU" prepay_credit ii_U2C '{"invoice":null}' > /dev/null; sent "$BU" prepay_finalize in_U2 '{"status":"open","total":129900,"amount_due":129900}' > /dev/null
evt invoice.finalized "$(inv in_U2 open manual cus_U '' 129900 0 "$EU" item:ii_U2:129900)" > /dev/null
[ "$(q "select data ->> 'replaces' from public.billing_email_intents where business_id = '$BU' and code = 'C1' and dedupe_key like '%in_U2%'")" = "$(q "select number from public.billing_invoices where stripe_invoice_id = 'in_U1'")" ] \
  && ok "v2's C1 names the bill it replaces" || bad "C1 replaces"
[ "$(paystatus in_U1)" = "BILL_REPLACED {\"replaced_by\": \"$(q "select id from public.billing_invoices where stripe_invoice_id = 'in_U2'")\"}" ] && [ "$(paystatus in_U2)" = OK ] \
  && ok "Pay now on v1: BILL_REPLACED with replaced_by = v2; v2 is payable (R3)" || bad "R3 $(paystatus in_U1)"
L=$(as "$O1" "select jsonb_agg(jsonb_build_object('n', x ->> 'number', 'p', x -> 'payable', 'pre', x -> 'prepaid', 'r', x ->> 'replaces', 'c', x ->> 'covers_from' is not null) order by x ->> 'number') from jsonb_array_elements(public.zella_owner_invoices('$BU')) x" aal2)
[[ "$L" == *'"p": false'*'"pre": true'* ]] && [[ "$L" == *'"p": true, "r": "'* ]] && ok "the invoice list: both prepaid with covers_from; v1 not payable; v2 payable and names v1" || bad "list $L"

# ---- a refused credit delete (the renewal already used it): the change goes at once (X)
BX=$(newbiz Xylo X '5 days'); srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null; chain "$BX" X 109900; CX=$(upgrade "$BX" X); confirm "$BX" "$CX" > /dev/null
refused "$BX" prepay_credit_delete "$INVOICED" > /dev/null
[ "$(bill "$BX" credit_status)/$(cmd "$BX" upgrade idempotency_key)/$(ncmd "$BX" prepay_credit_r)" = "applied/upgrade:$CX/0" ] \
  && ok "Stripe refused the delete (the renewal used the credit): the credit is recorded as applied and the upgrade queued at once" || bad "X $(bill "$BX" "credit_status || status")"
sent "$BX" upgrade sub_X '{"latest_invoice":"in_XX"}' > /dev/null
[ "$(bill "$BX" "status || credit_status")/$(ncmd "$BX" prepay_credit_r)" = "openapplied/0" ] && ok "then the bill is open again and no credit is re-created (the renewal used it)" || bad "X after $(bill "$BX" "status || credit_status")"

# a credit delete refused for any other reason while a change is held (CodeAnt D on #703): the credit stays deleting with
# an urgent alert, and the change is never released on a guess
BY=$(newbiz Yucca Y '5 days'); srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null; chain "$BY" Y 109900; CY=$(upgrade "$BY" Y); confirm "$BY" "$CY" > /dev/null
refused "$BY" prepay_credit_delete 'api_error: An unknown error occurred' > /dev/null; srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
[ "$(bill "$BY" credit_status)/$(nalert "$BY" prepaid_credit_unresolved)/$(ncmd "$BY" upgrade)/$(nalert "$BY" prepaid_step_held)" = "deleting/1/0/0" ] \
  && ok "credit delete refused for another reason: the credit stays deleting, an urgent alert, the held change is not released" \
  || bad "Y $(bill "$BY" credit_status) $(nalert "$BY" prepaid_credit_unresolved) $(ncmd "$BY" upgrade)"

# ---- the paid path (P): the credit swapped for the new total, a top-up for the difference, both needed for the period
BP=$(newbiz Poplar P '5 days'); srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null; chain "$BP" P 109900; EP=$(bill "$BP" "extract(epoch from period_start)::bigint")
pay1 "$BP" P in_P1 109900 > /dev/null
CP=$(upgrade "$BP" P "now() - interval '1 day'");   # this one is paid and in force at the renewal
 confirm "$BP" "$CP" > /dev/null
sent "$BP" prepay_credit_delete ii_PC '{"deleted":true}' > /dev/null; sent "$BP" upgrade sub_P '{"latest_invoice":"in_PX"}' > /dev/null; sent "$BP" prepay_credit_r ii_PR1 '{"invoice":null}' > /dev/null
[ "$(bill "$BP" "status || credit_status")" = paidplaced ] || bad "P setup $(bill "$BP" "status || credit_status")"
paid_change "$BP" "$CP" P > /dev/null
[ "$(bill "$BP" "replace_stage || '|' || credit_status || '|' || topup_amount_minor || '|' || topup_state")" = "swap|deleting|20000|issuing" ] && [ "$(ncmd "$BP" prepay_credit_r)" = 1 ] \
  && [ "$(ncmd "$BP" prepay_topup_invoice)" = 0 ] && ok "the upgrade paid, bill paid: the old credit is deleted first (never two), a \$200 top-up is due" || bad "P swap $(bill "$BP" "coalesce(replace_stage,'') || credit_status")"
sent "$BP" prepay_credit_delete ii_PR1 '{"deleted":true}' > /dev/null
[ "$(cmd "$BP" prepay_credit_r "(body ->> 'amount') || '|' || idempotency_key")" = "-129900|prepay:sub_P:$EP:v1:credit_r2" ] && ok "then the new credit for \$1,299 (key ...:credit_r2)" || bad "P r2"
sent "$BP" prepay_credit_r ii_PR2 '{"invoice":null}' > /dev/null
[ "$(cmd "$BP" prepay_topup_invoice "idempotency_key || '|' || (body ->> 'collection_method') || '|' || (body ->> 'due_date')")" = "prepay:sub_P:$EP:v1:topup_invoice|send_invoice|$EP" ] \
  && ok "with the new credit placed: the top-up bill, owner-paid, due on the renewal date" || bad "P topup"
sent "$BP" prepay_topup_invoice in_PT '{"status":"draft","customer":"cus_P"}' > /dev/null; sent "$BP" prepay_topup_item ii_PT '{"invoice":"in_PT"}' > /dev/null
sent "$BP" prepay_topup_finalize in_PT '{"status":"open","total":20000,"amount_due":20000}' > /dev/null
[ "$(bill "$BP" "topup_state || '|' || topup_invoice_id")" = "open|in_PT" ] && ok "the top-up is open (item, then finalize, each with its key)" || bad "P topup open"
evt invoice.finalized "$(inv in_PT open manual cus_P '' 20000 0 "$EP" item:ii_PT:20000)" > /dev/null
[ "$(q "select data ->> 'topup' from public.billing_email_intents where business_id = '$BP' and code = 'C1' and dedupe_key like '%in_PT%'")" = true ] && ok "the top-up's C1 says it is the plan change's difference" || bad "P topup C1"
move "$BP" '-10 minutes'; EP=$(bill "$BP" "extract(epoch from period_start)::bigint")
[ "$(stop "$BP" stopped)" = true ] && ok "the renewal moment with the top-up unpaid: stopped (D-137)" || bad "P stop"
[ "$(evt invoice.paid "$(inv in_PR paid subscription_cycle cus_P sub_P 0 0 "$EP" price_P2:129900 item:ii_PR2:-129900)")" = applied ] && [ -z "$(bill "$BP" granted_at)" ] \
  && ok "Stripe's \$0 renewal (new Price, new credit): no period while the top-up is unpaid" || bad "P renewal $(bill "$BP" "coalesce(granted_at::text,'-')")"
[ "$(pay1 "$BP" P in_PT 20000)" = applied ] && [ -n "$(bill "$BP" granted_at)" ] && [ "$(stop "$BP" stopped)" = false ] \
  && ok "the top-up paid: the period opens (both paid)" || bad "P topup paid $(bill "$BP" "topup_state")"

# ---- the last hour: refused, nothing queued or held (H; lead review of b19171a9, replacing the earlier deferral)
BH=$(newbiz Holly H '5 days'); srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null; chain "$BH" H 109900; pay1 "$BH" H in_H1 109900 > /dev/null
move "$BH" '30 minutes'; CH=$(upgrade "$BH" H); R=$(confirm_err "$BH" "$CH")
[ "$R" = "CHANGE_AFTER_RENEWAL {\"renews_at\": \"$(q "select public.zella_business_time_text('$BH', period_start, true) from public.prepaid_bills where business_id = '$BH'")\", \"renews_at_utc\": \"$(q "select to_jsonb(period_start) #>> '{}' from public.prepaid_bills where business_id = '$BH'")\"}" ] \
  && ok "30 minutes before the renewal: the confirm is refused CHANGE_AFTER_RENEWAL with renews_at on the business's clock" || bad "H refuse: $R"
[ "$(ncmd "$BH" upgrade)/$(ncmd "$BH" prepay_credit_delete)/$(bill "$BH" "credit_status || jsonb_array_length(waiting_changes)")/$(q "select status from public.billing_plan_changes where id = '$CH'")" = "0/0/placed0/previewed" ] \
  && ok "nothing is queued or held, the credit stays, and the change stays previewed" || bad "H nothing $(ncmd "$BH" upgrade) $(bill "$BH" credit_status)"
move "$BH" '-5 minutes'; EH=$(bill "$BH" "extract(epoch from period_start)::bigint")
evt invoice.paid "$(inv in_HR paid subscription_cycle cus_H sub_H 0 0 "$EH" price_H:109900 item:ii_HC:-109900)" > /dev/null
[ "$(ncmd "$BH" upgrade)/$(bill "$BH" credit_status)" = "0/applied" ] && [ -n "$(bill "$BH" granted_at)" ] && ok "the renewal opens the period and queues nothing" || bad "H renewal"
q "update public.billing_plan_changes set preview_expires_at = now() + interval '15 minutes' where id = '$CH'" > /dev/null   # a fresh quote after the renewal
[[ "$(confirm "$BH" "$CH")" == *'"changed": true'* ]] && [ "$(cmd "$BH" upgrade idempotency_key)" = "upgrade:$CH" ] \
  && ok "after the renewal (credit used): the confirm queues the upgrade at once" || bad "H after"

# ---- a confirm and the renewal at the same moment, both orders (the subscription row, then the bill row, are locked)
race() { # business letter which_first: holds the first one's transaction open 2 seconds while the second runs
  local b=$1 l=$2 c e o; c=$(upgrade "$b" "$l"); e=$(bill "$b" "extract(epoch from period_start)::bigint")
  o=$(inv "in_${l}R" paid subscription_cycle "cus_$l" "sub_$l" 0 0 "$e" "price_$l:109900" "item:ii_${l}C:-109900")
  local ev; ev=$(date +%s%N); q "select public.zella_stripe_event_store(jsonb_build_object('id', 'evt_race_$ev', 'type', 'invoice.paid', 'livemode', false,
      'created', extract(epoch from now())::bigint, 'data', jsonb_build_object('object', (\$j\$$o\$j\$::jsonb) - 'lines')), false)" > /dev/null
  local id; id=$(q "select id from public.billing_events where external_event_id = 'evt_race_$ev'"); q "update public.billing_events set next_attempt_at = now() where id = '$id'" > /dev/null
  local CONF="select set_config('request.jwt.claims', json_build_object('sub','$O1','role','authenticated','aal','aal2')::text, true); set local role authenticated; select public.zella_owner_plan_change_confirm('$b', '$c');"
  local REN="select public.zella_stripe_apply_event('$id', \$j\$$o\$j\$::jsonb, false);"
  # no fixed delay (CodeAnt nitpick on #708): the second starts only once the first, under its own run-unique
  # application name, sits in its pg_sleep, so it already holds its row locks; then only that first job is waited for
  local app="zpc_race_${l}_$$_$RANDOM" fp i
  if [ "$3" = confirm ]; then PGAPPNAME=$app "${P[@]}" -c "begin; $CONF select pg_sleep(2); commit;" > "$ZLOG/race_$l" 2>&1 & fp=$!
  else PGAPPNAME=$app "${P[@]}" -c "begin; $REN select pg_sleep(2); commit;" > /dev/null 2>&1 & fp=$!; fi
  for i in $(seq 1 300); do [ "$(q "select count(*) from pg_stat_activity where application_name = '$app' and wait_event = 'PgSleep'")" = 1 ] && break; sleep 0.02; done
  if [ "$3" = confirm ]; then "${P[@]}" -c "begin; $REN commit;" > /dev/null 2>&1
  else "${P[@]}" -c "begin; $CONF commit;" > "$ZLOG/race_$l" 2>&1; fi
  wait $fp; echo "$c"; }
BR=$(newbiz Rowan R '5 days'); srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null; chain "$BR" R 109900; pay1 "$BR" R in_R1 109900 > /dev/null; move "$BR" '-1 minutes'
CR=$(race "$BR" R confirm)
[ "$(grep -c CHANGE_AFTER_RENEWAL "$ZLOG/race_R")/$(ncmd "$BR" upgrade)/$(bill "$BR" credit_status)/$(q "select status from public.billing_plan_changes where id = '$CR'")" = "1/0/applied/previewed" ] \
  && ok "the confirm locked first: refused CHANGE_AFTER_RENEWAL (credit placed, last hour); the renewal then applied the credit" || bad "race confirm-first $(cat "$ZLOG/race_R" | grep -m1 ERROR) $(bill "$BR" credit_status)"
BS=$(newbiz Spruce S '5 days'); srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null; chain "$BS" S 109900; pay1 "$BS" S in_S1 109900 > /dev/null; move "$BS" '-1 minutes'
CS=$(race "$BS" S renewal)
[ "$(cmd "$BS" upgrade idempotency_key)/$(bill "$BS" credit_status)/$(grep -c ERROR "$ZLOG/race_S")" = "upgrade:$CS/applied/0" ] \
  && ok "the renewal locked first: the confirm (waiting on the lock) found the credit used and queued the upgrade at once" || bad "race renewal-first $(ncmd "$BS" upgrade) $(bill "$BS" credit_status)"

# ---- R2: an extra line ending, bill paid (L): the credit swapped for the lower total, an urgent refund alert
BL=$(newbiz Linden L '5 days')
q "select public.zella_stripe_link_add('price_xL', 'price', '$BL', false, 'extra_phone_number_price', null, 1500);
   insert into public.billing_extra_lines (business_id, kind, catalog_version, price_cents, status, reason, requested_by, requested_as, stripe_price, subscription_id, location_id, activated_at)
   values ('$BL', 'extra_phone_number', 'v1', 1500, 'active', 'Test extra', '${U}07', 'platform_admin', 'price_xL', (select id from public.subscriptions where business_id = '$BL'),
     (select id from public.locations where business_id = '$BL' order by created_at limit 1), now())" > /dev/null
srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null; chain "$BL" L 111400; pay1 "$BL" L in_L1 111400 > /dev/null
q "update public.billing_extra_lines set status = 'ending' where business_id = '$BL'" > /dev/null
q "select public.zella_billing_outbox_add('$BL', 'extra_end', 'extra_end:test-$BL', 'POST', '/v1/subscriptions/sub_L', '{\"proration_behavior\":\"none\"}', 'extra_line', (select id from public.billing_extra_lines where business_id = '$BL'))" > /dev/null
sent "$BL" extra_end sub_L '{}' > /dev/null
[ "$(bill "$BL" "replace_stage || '|' || total_minor || '|' || credit_status || '|' || topup_state")" = "swap|109900|deleting|none" ] && [ "$(nalert "$BL" prepaid_refund_needed)" = 1 ] \
  && ok "R2: an extra line ending: the credit is swapped for \$1,099 and an urgent alert asks for the \$15 refund" || bad "L $(bill "$BL" "coalesce(replace_stage,'') || credit_status") $(nalert "$BL" prepaid_refund_needed)"
sent "$BL" prepay_credit_delete ii_LC '{"deleted":true}' > /dev/null
[ "$(cmd "$BL" prepay_credit_r "body ->> 'amount'")" = "-109900" ] && ok "then the new credit at the lower total" || bad "L credit_r"

# ---- R2: a downgrade scheduled, bill unpaid (D): void and reissue at the lower total
BD=$(newbiz Dogwood D '5 days'); srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null; chain "$BD" D 109900
DP=$(q "insert into public.business_plans select (jsonb_populate_record(null::public.business_plans, to_jsonb(p) || jsonb_build_object('id', gen_random_uuid(),
     'version', p.version + 1, 'idempotency_key', 'g23d-' || p.id, 'price_cents', 99900))).* from public.business_plans p where p.business_id = '$BD' order by version desc limit 1 returning id")
q "select public.zella_stripe_link_add('price_D0', 'price', '$BD', false, 'plan_price', '$DP', 99900)" > /dev/null
DD=$(q "insert into public.billing_plan_changes (business_id, subscription_id, from_plan_id, to_plan_id, direction, status, created_by, reason)
        select '$BD', s.id, (select id from public.business_plans where business_id = '$BD' and id <> '$DP' limit 1), '$DP', 'down', 'preparing', '${U}07', 'Test downgrade'
          from public.subscriptions s where s.business_id = '$BD' returning id" 2>&1)
if [[ "$DD" =~ ^[0-9a-f-]{36}$ ]]; then
  q "select public.zella_billing_outbox_add('$BD', 'schedule', 'downgrade:$DD:phases', 'POST', '/v1/subscription_schedules/sub_sched_D', '{}', 'plan_change', '$DD')" > /dev/null
  sent "$BD" schedule sub_sched_D '{}' > /dev/null
  [ "$(bill "$BD" "replace_stage || '|' || total_minor")" = "reissue|99900" ] && [ "$(cmd "$BD" prepay_void idempotency_key)" = "prepay_void:in_D1" ] \
    && ok "R2: a downgrade scheduled with the bill unpaid: v1 is voided for a \$999 v2" || bad "D $(bill "$BD" "coalesce(replace_stage,'') || coalesce(total_minor::text,'')")"
else bad "D setup: $DD"; fi

# ---- R1: in the last hour no swap; the renewal over-credited (O)
BO=$(newbiz Olive O '5 days')
q "select public.zella_stripe_link_add('price_xO', 'price', '$BO', false, 'extra_phone_number_price', null, 1500);
   insert into public.billing_extra_lines (business_id, kind, catalog_version, price_cents, status, reason, requested_by, requested_as, stripe_price, subscription_id, location_id, activated_at)
   values ('$BO', 'extra_phone_number', 'v1', 1500, 'active', 'Test extra', '${U}07', 'platform_admin', 'price_xO', (select id from public.subscriptions where business_id = '$BO'),
     (select id from public.locations where business_id = '$BO' order by created_at limit 1), now())" > /dev/null
srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null; chain "$BO" O 111400; pay1 "$BO" O in_O1 111400 > /dev/null; move "$BO" '30 minutes'
q "update public.billing_extra_lines set status = 'ending' where business_id = '$BO'" > /dev/null
[ "$(srv "select public.zella_prepaid_change_paid('$BO', 'extra_end', null)")/$(bill "$BO" "credit_status || correct_due")/$(ncmd "$BO" prepay_credit_delete)" = "in_hour/placedtrue/0" ] \
  && ok "R1: inside the last hour nothing is swapped (the credit stays, the correction waits for the renewal)" || bad "O in hour $(bill "$BO" "credit_status || correct_due")"
move "$BO" '-5 minutes'; EO=$(bill "$BO" "extract(epoch from period_start)::bigint")
OR=$(inv in_OR paid subscription_cycle cus_O sub_O -1500 0 "$EO" price_O:109900 item:ii_OC:-111400 | sed 's/"amount_due": -1500/"amount_due": 0/')   # Stripe: a negative total is due 0
[ "$(evt invoice.paid "$OR")" = applied ] \
  && [ "$(nalert "$BO" prepaid_renewal_over_credited)/$(nalert "$BO" prepaid_refund_needed)" = "1/1" ] && [ -n "$(bill "$BO" granted_at)" ] \
  && ok "the renewal comes back below 0: urgent \"renewal over-credited\" and the refund alert; the paid period opens" || bad "O over $(nalert "$BO" prepaid_renewal_over_credited)"

# ---- a paid bill with an unpaid top-up (CodeAnt on #708): the upgrade's $200 top-up, then three endings
topup_to() { # business letter stage(draft|item|open): the paid $1,099 bill, an upgrade to $1,299 paid, the top-up up to that stage
  srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null; chain "$1" "$2" 109900; pay1 "$1" "$2" "in_${2}1" 109900 > /dev/null
  local c; c=$(upgrade "$1" "$2" "now() - interval '1 day'"); confirm "$1" "$c" > /dev/null
  sent "$1" prepay_credit_delete "ii_${2}C" '{"deleted":true}' > /dev/null; sent "$1" upgrade "sub_$2" "{\"latest_invoice\":\"in_${2}X\"}" > /dev/null
  sent "$1" prepay_credit_r "ii_${2}R1" '{"invoice":null}' > /dev/null; paid_change "$1" "$c" "$2" > /dev/null
  sent "$1" prepay_credit_delete "ii_${2}R1" '{"deleted":true}' > /dev/null; sent "$1" prepay_credit_r "ii_${2}R2" '{"invoice":null}' > /dev/null
  sent "$1" prepay_topup_invoice "in_${2}T" "{\"status\":\"draft\",\"customer\":\"cus_$2\"}" > /dev/null
  [ "$3" = draft ] && return; sent "$1" prepay_topup_item "ii_${2}T" "{\"invoice\":\"in_${2}T\"}" > /dev/null
  [ "$3" = item ] && return; sent "$1" prepay_topup_finalize "in_${2}T" '{"status":"open","total":20000,"amount_due":20000}' > /dev/null; }
# T: a downgrade back to $1,099 after the top-up is open: the top-up is no longer owed, so it is voided
BT=$(newbiz Teak T '5 days'); topup_to "$BT" T open
[ "$(bill "$BT" "topup_state || '|' || topup_amount_minor")" = "open|20000" ] || bad "T setup $(bill "$BT" "topup_state")"
TP=$(q "insert into public.business_plans select (jsonb_populate_record(null::public.business_plans, to_jsonb(p) || jsonb_build_object('id', gen_random_uuid(),
     'version', p.version + 1, 'idempotency_key', 'g23t-' || p.id, 'price_cents', 109900))).* from public.business_plans p where p.business_id = '$BT' order by version desc limit 1 returning id")
q "select public.zella_stripe_link_add('price_T0', 'price', '$BT', false, 'plan_price', '$TP', 109900)" > /dev/null
TD=$(q "insert into public.billing_plan_changes (business_id, subscription_id, from_plan_id, to_plan_id, direction, status, created_by, reason)
        select '$BT', s.id, (select id from public.business_plans where business_id = '$BT' and id <> '$TP' order by version desc limit 1), '$TP', 'down', 'preparing', '${U}07', 'Test downgrade'
          from public.subscriptions s where s.business_id = '$BT' returning id")
q "select public.zella_billing_outbox_add('$BT', 'schedule', 'downgrade:$TD:phases', 'POST', '/v1/subscription_schedules/sub_sched_T', '{}', 'plan_change', '$TD')" > /dev/null
sent "$BT" schedule sub_sched_T '{}' > /dev/null
sent "$BT" prepay_credit_delete ii_TR2 '{"deleted":true}' > /dev/null; sent "$BT" prepay_credit_r ii_TR3 '{"invoice":null}' > /dev/null
[ "$(bill "$BT" "status || '|' || total_minor || '|' || credit_status")" = "paid|109900|placed" ] \
  && [ "$(cmd "$BT" prepay_void "method || ' ' || path || ' ' || idempotency_key")" = "POST /v1/invoices/in_TT/void prepay_void:in_TT" ] \
  && ok "a downgrade after the top-up opened: the period now costs what was paid, so the top-up is voided, never left payable" \
  || bad "T $(bill "$BT" "status || '|' || coalesce(total_minor::text,'-') || '|' || credit_status || '|' || topup_state") $(ncmd "$BT" prepay_void)"
# DB-13: one audit record per real change. Two more ticks while the void is still pending queue nothing new and write
# no second billing.prepaid_topup_withdrawn row (lead, round 8)
q "select public.zella_prepaid_changes_tick(id) from public.prepaid_bills where business_id = '$BT'" > /dev/null
q "select public.zella_prepaid_changes_tick(id) from public.prepaid_bills where business_id = '$BT'" > /dev/null
[ "$(q "select count(*) from public.audit_logs where business_id = '$BT' and action = 'billing.prepaid_topup_withdrawn'")/$(ncmd "$BT" prepay_void)" = "1/1" ] \
  && ok "two more ticks while the top-up's void is pending: still one void command and exactly one audit row (DB-13)" \
  || bad "T audit $(q "select count(*) from public.audit_logs where business_id = '$BT' and action = 'billing.prepaid_topup_withdrawn'") $(ncmd "$BT" prepay_void)"
sent "$BT" prepay_void in_TT '{"status":"void"}' > /dev/null
[ "$(q "select topup_state || '|' || invoice_state || '|' || public.zella_prepaid_fully_paid(p) from public.prepaid_bills p where business_id = '$BT'")" = "void|open|true" ] \
  && ok "then the top-up is void, the paid bill untouched, and the bill counts as fully paid" || bad "T after $(q "select topup_state || '|' || invoice_state from public.prepaid_bills where business_id = '$BT'")"
# W: the business cancels while the top-up is a draft with its item: only the top-up's draft is deleted, then its item
BW=$(newbiz Willow W '5 days'); topup_to "$BW" W item
q "update public.subscriptions set metadata = metadata || '{\"cancel_at_period_end\":true}' where business_id = '$BW'" > /dev/null
[ "$(cmd "$BW" prepay_draft_delete "method || ' ' || path")" = "DELETE /v1/invoices/in_WT" ] || bad "W draft delete $(ncmd "$BW" prepay_draft_delete)"
sent "$BW" prepay_draft_delete in_WT '{"deleted":true}' > /dev/null
[ "$(bill "$BW" "topup_state || '|' || invoice_state || '|' || stripe_invoice_id")" = "void|open|in_W1" ] \
  && [ "$(cmd "$BW" prepay_item_delete "method || ' ' || path || ' ' || idempotency_key")" = "DELETE /v1/invoiceitems/ii_WT prepay_item_delete:ii_WT" ] \
  && ok "the top-up's draft deleted: the top-up is void, the paid bill's own invoice untouched, and the top-up's item deleted too" \
  || bad "W $(bill "$BW" "topup_state || '|' || invoice_state") $(ncmd "$BW" prepay_item_delete)"
# K: Stripe refuses the top-up's finalize for good (owner, 5 Dec 2026: the difference is always paid, the service stays on
# for our failure; billing it again is G-38): the top-up withdrawn and recorded as owed, an urgent alert with the amount
BK=$(newbiz Kauri K '5 days'); topup_to "$BK" K item
refused "$BK" prepay_topup_finalize > /dev/null
[ "$(bill "$BK" "topup_state || '|' || topup_amount_minor || '|' || credit_status")" = "owed|20000|placed" ] && [ "$(nalert "$BK" prepaid_topup_owed)" = 1 ] \
  && [[ "$(q "select title || ' ' || coalesce(detail, '') from public.platform_alerts where kind = 'prepaid_topup_owed' and business_id = '$BK'")" == *'$200.00'* ]] \
  && [ "$(cmd "$BK" prepay_draft_delete "method || ' ' || path")" = "DELETE /v1/invoices/in_KT" ] \
  && ok "the top-up's finalize refused: withdrawn, recorded as owed (\$200), an urgent alert with the amount; the credit stays" \
  || bad "K $(bill "$BK" "topup_state || '|' || credit_status") $(nalert "$BK" prepaid_topup_owed) $(ncmd "$BK" prepay_draft_delete)"
sent "$BK" prepay_draft_delete in_KT '{"deleted":true}' > /dev/null
[ "$(bill "$BK" "topup_state || '|' || invoice_state")/$(cmd "$BK" prepay_item_delete path)" = "owed|open//v1/invoiceitems/ii_KT" ] \
  && ok "its draft deleted, then its item; still owed" || bad "K after $(bill "$BK" "topup_state || '|' || invoice_state")"
move "$BK" '-10 minutes'; EK=$(bill "$BK" "extract(epoch from period_start)::bigint")
[ "$(stop "$BK" stopped)" = false ] && ok "our failure never stops the service: not stopped at the renewal moment (BIL-4)" || bad "K stop"
[ "$(evt invoice.paid "$(inv in_KR paid subscription_cycle cus_K sub_K 0 0 "$EK" price_K2:129900 item:ii_KR2:-129900)")" = applied ] \
  && [ "$(nalert "$BK" prepaid_topup_owed_renewal)" = 1 ] \
  && ok "the \$0 renewal with an owed top-up raises the urgent alert \"owed top-up at renewal: G-38 not built\"" || bad "K renewal $(nalert "$BK" prepaid_topup_owed_renewal)"

# Q: an owed top-up, then a downgrade back to what the bill paid (CodeAnt on #708): the owed state is cleared, the
# history of the refusal is kept
BQ=$(newbiz Quince Q '5 days'); topup_to "$BQ" Q item
refused "$BQ" prepay_topup_finalize > /dev/null; sent "$BQ" prepay_draft_delete in_QT '{"deleted":true}' > /dev/null; sent "$BQ" prepay_item_delete ii_QT '{"deleted":true}' > /dev/null
[ "$(bill "$BQ" topup_state)" = owed ] || bad "Q setup $(bill "$BQ" topup_state)"
QP=$(q "insert into public.business_plans select (jsonb_populate_record(null::public.business_plans, to_jsonb(p) || jsonb_build_object('id', gen_random_uuid(),
     'version', p.version + 1, 'idempotency_key', 'g23q-' || p.id, 'price_cents', 109900))).* from public.business_plans p where p.business_id = '$BQ' order by version desc limit 1 returning id")
q "select public.zella_stripe_link_add('price_Q0', 'price', '$BQ', false, 'plan_price', '$QP', 109900)" > /dev/null
QD=$(q "insert into public.billing_plan_changes (business_id, subscription_id, from_plan_id, to_plan_id, direction, status, created_by, reason)
        select '$BQ', s.id, (select id from public.business_plans where business_id = '$BQ' and id <> '$QP' order by version desc limit 1), '$QP', 'down', 'preparing', '${U}07', 'Test downgrade'
          from public.subscriptions s where s.business_id = '$BQ' returning id")
q "select public.zella_billing_outbox_add('$BQ', 'schedule', 'downgrade:$QD:phases', 'POST', '/v1/subscription_schedules/sub_sched_Q', '{}', 'plan_change', '$QD')" > /dev/null
sent "$BQ" schedule sub_sched_Q '{}' > /dev/null
sent "$BQ" prepay_credit_delete ii_QR2 '{"deleted":true}' > /dev/null; sent "$BQ" prepay_credit_r ii_QR3 '{"invoice":null}' > /dev/null
[ "$(bill "$BQ" "status || '|' || total_minor || '|' || credit_status || '|' || topup_state || '|' || topup_amount_minor")" = "paid|109900|placed|void|20000" ] \
  && [ "$(q "select count(*) from public.audit_logs where business_id = '$BQ' and action = 'billing.prepaid_topup_owed_cleared'")/$(q "select count(*) from public.audit_logs where business_id = '$BQ' and action = 'billing.prepaid_topup_owed'")" = "1/1" ] \
  && [ "$(q "select count(*) || '|' || bool_and(status = 'resolved') from public.platform_alerts where kind = 'prepaid_topup_owed' and business_id = '$BQ'")" = "1|true" ] \
  && ok "a later change brings the total back to what was paid: the owed top-up is cleared (credit at the new total, nothing billed), the refusal's audit row and alert kept, the alert resolved" \
  || bad "Q $(bill "$BQ" "status || '|' || coalesce(total_minor::text,'-') || '|' || credit_status || '|' || topup_state") $(q "select string_agg(action, ',') from public.audit_logs where business_id = '$BQ' and action like 'billing.prepaid_topup%'") $(q "select string_agg(status, ',') from public.platform_alerts where kind = 'prepaid_topup_owed' and business_id = '$BQ'")"
move "$BQ" '-10 minutes'; EQ=$(bill "$BQ" "extract(epoch from period_start)::bigint")
evt invoice.paid "$(inv in_QR paid subscription_cycle cus_Q sub_Q 0 0 "$EQ" price_Q0:109900 item:ii_QR3:-109900)" > /dev/null
[ "$(nalert "$BQ" prepaid_topup_owed_renewal)" = 0 ] && [ -n "$(bill "$BQ" granted_at)" ] && ok "then the renewal raises no owed alert and opens the period" || bad "Q renewal $(nalert "$BQ" prepaid_topup_owed_renewal) $(bill "$BQ" "coalesce(granted_at::text,'-')")"

# ---- held changes are released one at a time (CodeAnt I on #708): an upgrade, then an extra line, never both in flight
xgate() { srv "select public.zella_prepaid_change_gate('$1', 'extra_update', 'extra:test-$2:1', 'POST', '/v1/subscriptions/sub_$2', '{\"proration_behavior\":\"always_invoice\"}', null, null)"; }
xanswered() { # the extra line's answer, as its after-send hands it to the bill (its own line checks are not part of this test)
  q "update public.billing_outbox set status = 'sent', updated_at = now() where business_id = '$1' and kind = 'extra_update' and status in ('pending', 'sending')" > /dev/null
  q "select public.zella_prepaid_after_change(o) from public.billing_outbox o where business_id = '$1' and kind = 'extra_update'" > /dev/null; }
BI=$(newbiz Ilex I '5 days'); BJ=$(newbiz Juniper J '5 days'); srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
chain "$BI" I 109900; chain "$BJ" J 109900
CI=$(upgrade "$BI" I); confirm "$BI" "$CI" > /dev/null; xgate "$BI" I > /dev/null
CJ=$(upgrade "$BJ" J); confirm "$BJ" "$CJ" > /dev/null; xgate "$BJ" J > /dev/null
[ "$(bill "$BI" "credit_status || jsonb_array_length(waiting_changes)")" = deleting2 ] || bad "I setup $(bill "$BI" "credit_status || jsonb_array_length(waiting_changes)")"
sent "$BI" prepay_credit_delete ii_IC '{"deleted":true}' > /dev/null
[ "$(ncmd "$BI" upgrade)/$(ncmd "$BI" extra_update)" = "1/0" ] && ok "the credit deleted: only the oldest held change (the upgrade) is released; the extra line waits (CodeAnt I)" \
  || bad "I first release: upgrade $(ncmd "$BI" upgrade) extra $(ncmd "$BI" extra_update)"
srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
[ "$(ncmd "$BI" extra_update)" = 0 ] && ok "while the upgrade's command is in flight, the sweep releases nothing more" || bad "I sweep released $(ncmd "$BI" extra_update)"
sent "$BI" upgrade sub_I '{"latest_invoice":"in_IX"}' > /dev/null
[ "$(ncmd "$BI" extra_update)/$(ncmd "$BI" prepay_credit_r)" = "1/0" ] && ok "Stripe answered the upgrade: then the extra line is released; the credit waits for it" \
  || bad "I second release: extra $(ncmd "$BI" extra_update) credit_r $(ncmd "$BI" prepay_credit_r)"
xanswered "$BI"
[ "$(ncmd "$BI" prepay_credit_r)" = 1 ] && ok "both changes answered: the credit comes back once" || bad "I credit_r $(ncmd "$BI" prepay_credit_r)"
sent "$BJ" prepay_credit_delete ii_JC '{"deleted":true}' > /dev/null
[ "$(ncmd "$BJ" upgrade)/$(ncmd "$BJ" extra_update)" = "1/0" ] || bad "J first release $(ncmd "$BJ" upgrade) $(ncmd "$BJ" extra_update)"
refused "$BJ" upgrade > /dev/null; srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
[ "$(ncmd "$BJ" extra_update)" = 1 ] && ok "a refused first change still frees the next one (the sweep releases it)" || bad "J after refusal $(ncmd "$BJ" extra_update)"

# ---- CodeAnt round 5 on #708 (lead's picks, 5 Dec 2026)
claim() { local id; id=$(q "select id from public.billing_outbox where business_id = '$1' and kind = '$2' and status = 'pending' order by created_at limit 1")
  q "select id from public.zella_billing_outbox_claim(1, '$id')"; }
refuse_sending() { # business kind [error]: Stripe refuses the command that is on its way
  local id; id=$(q "select id from public.billing_outbox where business_id = '$1' and kind = '$2' and status = 'sending' order by created_at limit 1")
  q "select public.zella_billing_outbox_result('$id', false, null, '{}', '${3:-invalid_request_error}', false, false, (select attempts from public.billing_outbox where id = '$id'))"; }
lost() { # business kind: the command's reply lost past Stripe's idempotency window (the claim holds it)
  local id; id=$(q "select id from public.billing_outbox where business_id = '$1' and kind = '$2' and status = 'pending'")
  q "select id from public.zella_billing_outbox_claim(1, '$id')" > /dev/null
  q "update public.billing_outbox set first_sent_at = now() - interval '24 hours', lease_until = now() - interval '1 minute' where id = '$id'" > /dev/null
  q "select count(*) from public.zella_billing_outbox_claim(1, '$id')" > /dev/null; q "select status from public.billing_outbox where id = '$id'"; }
nheld() { q "select count(*) from public.prepaid_bills p, jsonb_array_elements(p.waiting_changes) e where p.business_id = '$1' and not (e ->> 'sent')::boolean"; }
# P1: an early bill's credit whose reply was lost (unknown) may still be pending at Stripe, where a change's invoice would
# sweep it: the confirm is refused CHANGE_BLOCKED_BILLING {"reason": "credit_unknown"}, nothing is queued or held, and
# the change stays previewed. No alert is written at the gate (the refusal rolls the confirm back); the bill's own urgent
# prepaid_credit_unknown alert says plan changes are refused until it is settled.
BCB=$(newbiz Catalpa CB '5 days'); srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
sent "$BCB" prepay_invoice in_CB1 '{"status":"draft","customer":"cus_CB"}' > /dev/null; sent "$BCB" prepay_item ii_CB1 '{"invoice":"in_CB1"}' > /dev/null
[ "$(lost "$BCB" prepay_credit)" = held ] || bad "CB lost setup"
srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
[ "$(bill "$BCB" "status || '|' || credit_status")" = "failed|unknown" ] || bad "CB setup $(bill "$BCB" "status || '|' || credit_status")"
[[ "$(q "select detail from public.platform_alerts where kind = 'prepaid_credit_unknown' and business_id = '$BCB' and severity = 'urgent'")" == *"plan changes are refused until this is settled"* ]] \
  && ok "the unknown credit's urgent alert says plan changes are refused until it is settled" || bad "CB alert $(q "select detail from public.platform_alerts where kind = 'prepaid_credit_unknown' and business_id = '$BCB'")"
CCB=$(upgrade "$BCB" CB)
[ "$(confirm_err "$BCB" "$CCB")" = 'CHANGE_BLOCKED_BILLING {"reason": "credit_unknown"}' ] \
  && [ "$(ncmd "$BCB" upgrade)/$(nheld "$BCB")/$(q "select status from public.billing_plan_changes where id = '$CCB'")" = "0/0/previewed" ] \
  && ok "a confirm while the early bill's credit is unknown: refused CHANGE_BLOCKED_BILLING credit_unknown; nothing queued or held, the change stays previewed (CodeAnt round 5)" \
  || bad "CB refuse $(confirm_err "$BCB" "$CCB") $(ncmd "$BCB" upgrade) $(nheld "$BCB") $(q "select status from public.billing_plan_changes where id = '$CCB'")"
# after the renewal Stripe has swept every pending item into the renewal invoice: a change can't carry the credit any more
q "update public.subscriptions set current_period_end = (select period_start from public.prepaid_bills where business_id = '$BCB') + interval '30 days' where business_id = '$BCB'" > /dev/null
[ "$(confirm_err "$BCB" "$CCB")/$(ncmd "$BCB" upgrade)" = "OK/1" ] && ok "once the renewal that would carry that credit has passed, a confirm is no longer blocked" \
  || bad "CB after renewal $(confirm_err "$BCB" "$CCB") $(ncmd "$BCB" upgrade)"
# P2: held changes after the bill is withdrawn. Auto pay turned on: released once, by the normal path, after the credit
# delete is answered. The business cancelling or its subscription ending: each unsent held change is dropped (its row
# 'cancelled', an audit row billing.prepaid_change_dropped, an urgent alert) and never released.
BAO=$(newbiz Aronia AO '5 days'); BCN=$(newbiz Cornus CN '5 days'); BSE=$(newbiz Sorbus SE '5 days'); srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
chain "$BAO" AO 109900; chain "$BCN" CN 109900; chain "$BSE" SE 109900; pay1 "$BSE" SE in_SE1 109900 > /dev/null
CAO=$(upgrade "$BAO" AO); confirm "$BAO" "$CAO" > /dev/null; CCN=$(upgrade "$BCN" CN); confirm "$BCN" "$CCN" > /dev/null; CSE=$(upgrade "$BSE" SE); confirm "$BSE" "$CSE" > /dev/null
[ "$(nheld "$BAO")$(nheld "$BCN")$(nheld "$BSE")/$(bill "$BSE" "status || credit_status")" = "111/replacingdeleting" ] || bad "P2 setup $(nheld "$BAO")$(nheld "$BCN")$(nheld "$BSE") $(bill "$BSE" "status || credit_status")"
q "update public.subscriptions set metadata = metadata || '{\"collection_method\":\"charge_automatically\"}' where business_id = '$BAO'" > /dev/null
sent "$BAO" prepay_credit_delete ii_AOC '{"deleted":true}' > /dev/null
sent "$BAO" upgrade sub_AO '{"latest_invoice":"in_AOX"}' > /dev/null; srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
[ "$(bill "$BAO" status)/$(ncmd "$BAO" upgrade)/$(nheld "$BAO")/$(q "select count(*) from public.audit_logs where business_id = '$BAO' and action = 'billing.prepaid_change_dropped'")" = "voiding/1/0/0" ] \
  && ok "auto pay turned on while a change is held: the change is released once, after the credit delete is answered (CodeAnt round 5)" \
  || bad "AO $(bill "$BAO" status) $(ncmd "$BAO" upgrade) $(nheld "$BAO")"
q "update public.subscriptions set metadata = metadata || '{\"cancel_at_period_end\":true}' where business_id = '$BCN'" > /dev/null
sent "$BCN" prepay_credit_delete ii_CNC '{"deleted":true}' > /dev/null; srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
[ "$(ncmd "$BCN" upgrade)/$(nheld "$BCN")/$(q "select status from public.billing_plan_changes where id = '$CCN'")" = "0/0/cancelled" ] \
  && [ "$(q "select count(*) || '|' || string_agg(new_data ->> 'reason', ',') || '|' || string_agg(new_data ->> 'key', ',') from public.audit_logs where business_id = '$BCN' and action = 'billing.prepaid_change_dropped'")" = "1|cancel|upgrade:$CCN" ] \
  && [ "$(nalert "$BCN" prepaid_change_dropped)" = 1 ] \
  && ok "the business cancels while a change is held: the change is dropped, never sent; its row cancelled, an audit row with the reason, an urgent alert (CodeAnt round 5)" \
  || bad "CN $(ncmd "$BCN" upgrade) $(nheld "$BCN") $(q "select status from public.billing_plan_changes where id = '$CCN'") $(q "select count(*) from public.audit_logs where business_id = '$BCN' and action = 'billing.prepaid_change_dropped'") $(nalert "$BCN" prepaid_change_dropped)"
[ "$(q "select public.zella_prepaid_recurring('$BCN') ? 'total'")" = t ] && ok "a dropped change is no longer counted as open by zella_prepaid_recurring" \
  || bad "CN recurring $(q "select public.zella_prepaid_recurring('$BCN')")"
q "update public.subscriptions set status = 'cancelled' where business_id = '$BSE'" > /dev/null
sent "$BSE" prepay_credit_delete ii_SEC '{"deleted":true}' > /dev/null; srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
[ "$(ncmd "$BSE" upgrade)/$(nheld "$BSE")/$(q "select status from public.billing_plan_changes where id = '$CSE'")/$(q "select string_agg(new_data ->> 'reason', ',') from public.audit_logs where business_id = '$BSE' and action = 'billing.prepaid_change_dropped'")/$(nalert "$BSE" prepaid_change_dropped)" = "0/0/cancelled/subscription_ended/1" ] \
  && ok "a paid bill's subscription ends while a change is held: the change is dropped the same way (CodeAnt round 5)" \
  || bad "SE $(ncmd "$BSE" upgrade) $(nheld "$BSE") $(q "select status from public.billing_plan_changes where id = '$CSE'") $(nalert "$BSE" prepaid_change_dropped)"
# a confirm while the business is cancelling and an early bill is still live (lead's pick (b), NN-11): refused
# CHANGE_BLOCKED_BILLING {"reason": "cancelling"} instead of "confirmed" and then dropped; nothing queued or held. A
# business with no live bill keeps today's behavior (the change goes straight to Stripe).
BCC=$(newbiz Cercis CC '5 days'); BNB=$(newbiz Nyssa NB '20 days'); srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null; chain "$BCC" CC 109900
q "update public.subscriptions set metadata = metadata || '{\"cancel_at_period_end\":true}' where business_id in ('$BCC', '$BNB')" > /dev/null
[ "$(bill "$BCC" "status || credit_status")/$(q "select count(*) from public.prepaid_bills where business_id = '$BNB'")" = "voidingdeleting/0" ] || bad "CC setup $(bill "$BCC" "status || credit_status")"
CCC=$(upgrade "$BCC" CC); CNB=$(upgrade "$BNB" NB)
[ "$(confirm_err "$BCC" "$CCC")" = 'CHANGE_BLOCKED_BILLING {"reason": "cancelling"}' ] \
  && [ "$(ncmd "$BCC" upgrade)/$(nheld "$BCC")/$(q "select status from public.billing_plan_changes where id = '$CCC'")/$(q "select count(*) from public.audit_logs where business_id = '$BCC' and action = 'billing.prepaid_change_dropped'")" = "0/0/previewed/0" ] \
  && ok "a confirm while the business is cancelling and its early bill is live: refused CHANGE_BLOCKED_BILLING cancelling, never told confirmed; nothing queued or held (NN-11)" \
  || bad "CC $(confirm_err "$BCC" "$CCC") $(ncmd "$BCC" upgrade) $(nheld "$BCC") $(q "select status from public.billing_plan_changes where id = '$CCC'")"
[ "$(confirm_err "$BNB" "$CNB")/$(ncmd "$BNB" upgrade)" = "OK/1" ] && ok "a cancelling business with no live early bill: the confirm queues the change as before" \
  || bad "NB $(confirm_err "$BNB" "$CNB") $(ncmd "$BNB" upgrade)"
# void first (#689 A7.3, CodeAnt P1 on #689): the owner pays v1 between our void request and Stripe's answer. Stripe
# refuses the void; the credit was never deleted, so the paid bill keeps a credit, swapped for the new total one step at
# a time, and the renewal is $0.
BVF=$(newbiz Viburnum VF '5 days'); srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null; chain "$BVF" VF 109900
EVF=$(bill "$BVF" "extract(epoch from period_start)::bigint")
CVF=$(upgrade "$BVF" VF); confirm "$BVF" "$CVF" > /dev/null
sent "$BVF" prepay_credit_delete ii_VFC '{"deleted":true}' > /dev/null; sent "$BVF" upgrade sub_VF '{"latest_invoice":"in_VFX"}' > /dev/null
sent "$BVF" prepay_credit_r ii_VFR1 '{"invoice":null}' > /dev/null
paid_change "$BVF" "$CVF" VF > /dev/null
claim "$BVF" prepay_void > /dev/null
pay1 "$BVF" VF in_VF1 109900 > /dev/null
[ "$(bill "$BVF" "status || '|' || credit_status || '|' || coalesce(paid_at is not null, false)")/$(ncmdk "prepay_credit_delete:ii_VFR1")" = "replacing|placed|true/0" ] \
  && ok "v1 paid while our void is on its way: the payment is recorded and the credit is not touched while the void is unanswered" \
  || bad "VF paid $(bill "$BVF" "status || '|' || credit_status") $(ncmdk "prepay_credit_delete:ii_VFR1")"
refuse_sending "$BVF" prepay_void 'invalid_request_error: You can only void open invoices' > /dev/null
srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null   # the sweep moves a replacing bill on (no failure step for a void)
[ "$(bill "$BVF" "credit_status || '|' || invoice_state || '|' || topup_state || '|' || coalesce(topup_amount_minor, 0)")/$(cmd "$BVF" prepay_credit_delete idempotency_key)" = "deleting|open|issuing|20000/prepay_credit_delete:ii_VFR1" ] \
  && ok "Stripe refuses the void (v1 was paid): the bill is paid, then its credit is swapped for the new total (delete first) and a \$200 top-up follows" \
  || bad "VF refused $(bill "$BVF" "credit_status || '|' || invoice_state || '|' || topup_state") $(ncmdk "prepay_credit_delete:ii_VFR1")"
sent "$BVF" prepay_credit_delete ii_VFR1 '{"deleted":true}' > /dev/null; sent "$BVF" prepay_credit_r ii_VFR2 '{"invoice":null}' > /dev/null
[ "$(bill "$BVF" "status || '|' || credit_status || '|' || stripe_credit_item_id")/$(cmd "$BVF" prepay_credit_r "body ->> 'amount'")" = "paid|placed|ii_VFR2/-129900" ] \
  && ok "then the credit is placed again for \$1,299" || bad "VF swap $(bill "$BVF" "status || '|' || credit_status")"
move "$BVF" '-10 minutes'; EVF=$(bill "$BVF" "extract(epoch from period_start)::bigint")
evt invoice.paid "$(inv in_VFR paid subscription_cycle cus_VF sub_VF 0 0 "$EVF" price_VF2:129900 item:ii_VFR2:-129900)" > /dev/null
[ "$(bill "$BVF" "credit_status || '|' || coalesce(renewal_invoice_id, '-')")" = "applied|in_VFR" ] && ok "the renewal is \$0 with that credit (the paid bill was never charged twice)" \
  || bad "VF renewal $(bill "$BVF" "credit_status || '|' || coalesce(renewal_invoice_id, '-')")"

# ---- CodeAnt round 8 on #708 (TU): the top-up's finalize is on its way when a downgrade brings the total back to what
# the bill paid; Stripe then refuses the finalize. Nothing is owed any more: the top-up is withdrawn as not needed (void,
# audit row), never recorded as owed with its alert, and the bill moves on (the swap's credit comes back).
BTU=$(newbiz Tupelo TU '5 days'); topup_to "$BTU" TU item
claim "$BTU" prepay_topup_finalize > /dev/null
TUP=$(q "insert into public.business_plans select (jsonb_populate_record(null::public.business_plans, to_jsonb(p) || jsonb_build_object('id', gen_random_uuid(),
     'version', p.version + 1, 'idempotency_key', 'g23tu-' || p.id, 'price_cents', 109900))).* from public.business_plans p where p.business_id = '$BTU' order by version desc limit 1 returning id")
q "select public.zella_stripe_link_add('price_TU0', 'price', '$BTU', false, 'plan_price', '$TUP', 109900)" > /dev/null
TUD=$(q "insert into public.billing_plan_changes (business_id, subscription_id, from_plan_id, to_plan_id, direction, status, created_by, reason)
        select '$BTU', s.id, (select id from public.business_plans where business_id = '$BTU' and id <> '$TUP' order by version desc limit 1), '$TUP', 'down', 'preparing', '${U}07', 'Test downgrade'
          from public.subscriptions s where s.business_id = '$BTU' returning id")
q "select public.zella_billing_outbox_add('$BTU', 'schedule', 'downgrade:$TUD:phases', 'POST', '/v1/subscription_schedules/sub_sched_TU', '{}', 'plan_change', '$TUD')" > /dev/null
sent "$BTU" schedule sub_sched_TU '{}' > /dev/null
sent "$BTU" prepay_credit_delete ii_TUR2 '{"deleted":true}' > /dev/null
[ "$(bill "$BTU" "total_minor || '|' || topup_state || '|' || credit_status")/$(ncmdk "prepay:sub_TU:$(bill "$BTU" "extract(epoch from period_start)::bigint"):v1:credit_r3")" = "109900|draft|deleted/0" ] || bad "TU setup $(bill "$BTU" "status || '|' || total_minor || '|' || topup_state || '|' || credit_status")"
refuse_sending "$BTU" prepay_topup_finalize > /dev/null
[ "$(bill "$BTU" topup_state)/$(nalert "$BTU" prepaid_topup_owed)/$(q "select count(*) || '|' || string_agg(new_data ->> 'reason', ',') from public.audit_logs where business_id = '$BTU' and action = 'billing.prepaid_topup_withdrawn'")/$(q "select count(*) from public.audit_logs where business_id = '$BTU' and action = 'billing.prepaid_topup_owed'")" = "draft/0/1|not_needed/0" ] \
  && [ "$(cmd "$BTU" prepay_draft_delete "method || ' ' || path")" = "DELETE /v1/invoices/in_TUT" ] \
  && ok "a top-up refused after a downgrade made it unneeded: withdrawn as not needed (audit row, its draft delete queued), never recorded as owed (CodeAnt round 8)" \
  || bad "TU $(bill "$BTU" topup_state) $(nalert "$BTU" prepaid_topup_owed) $(q "select string_agg(action, ',') from public.audit_logs where business_id = '$BTU' and action like 'billing.prepaid_topup%'") $(ncmd "$BTU" prepay_draft_delete)"
sent "$BTU" prepay_draft_delete in_TUT '{"deleted":true}' > /dev/null; sent "$BTU" prepay_item_delete ii_TUT '{"deleted":true}' > /dev/null
srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
[ "$(bill "$BTU" topup_state)/$(cmd "$BTU" prepay_credit_r "body ->> 'amount'")/$(nalert "$BTU" prepaid_topup_owed)" = "void/-109900/0" ] \
  && ok "its draft and then its item deleted: the top-up is void and the bill moves on, one command at a time (the swap's credit comes back for the new total)" \
  || bad "TU moves on $(cmd "$BTU" prepay_credit_r "body ->> 'amount'") $(bill "$BTU" "status || '|' || credit_status || '|' || coalesce(replace_stage, '-')")"

# ---- CodeAnt round 12 on #708: a paid bill withdrawn while its top-up's finalize is on its way. TW: the withdrawal
# waits for the finalize's answer (one command at a time), then voids the now open top-up; never a draft delete on a
# stale state. TX: the finalize's reply was lost, the draft delete is refused (Stripe finalized it): the top-up is
# voided, never left open and payable after the cancel.
BTW=$(newbiz Tamarind TW '5 days'); topup_to "$BTW" TW item; BTX=$(newbiz Toyon TX '5 days'); topup_to "$BTX" TX item
claim "$BTW" prepay_topup_finalize > /dev/null
q "update public.subscriptions set metadata = metadata || '{\"cancel_at_period_end\":true}' where business_id = '$BTW'" > /dev/null
[ "$(ncmd "$BTW" prepay_draft_delete)/$(ncmd "$BTW" prepay_void)/$(bill "$BTW" "status || '|' || coalesce(void_reason, '-')")" = "0/0/paid|cancel" ] \
  && ok "a paid bill withdrawn while its top-up's finalize is on its way: nothing is queued for the top-up until Stripe answers (CodeAnt round 12)" \
  || bad "TW wait $(ncmd "$BTW" prepay_draft_delete) $(ncmd "$BTW" prepay_void) $(bill "$BTW" "status || '|' || coalesce(void_reason, '-')")"
FTW=$(q "select id from public.billing_outbox where business_id = '$BTW' and kind = 'prepay_topup_finalize' and status = 'sending'")
q "select public.zella_billing_outbox_result('$FTW', true, 'in_TWT', '{\"id\":\"in_TWT\",\"status\":\"open\",\"total\":20000,\"amount_due\":20000,\"livemode\":false}', null, false, false,
   (select attempts from public.billing_outbox where id = '$FTW'))" > /dev/null
[ "$(cmd "$BTW" prepay_void idempotency_key)/$(ncmd "$BTW" prepay_draft_delete)" = "prepay_void:in_TWT/0" ] \
  && ok "then Stripe finalized it: the open top-up is voided (not a draft delete), never left payable after the cancel" \
  || bad "TW void $(ncmd "$BTW" prepay_void) $(ncmd "$BTW" prepay_draft_delete) $(bill "$BTW" topup_state)"
sent "$BTW" prepay_void in_TWT '{"status":"void"}' > /dev/null
[ "$(bill "$BTW" topup_state)" = void ] && ok "then the top-up is void" || bad "TW after $(bill "$BTW" topup_state)"
[ "$(lost "$BTX" prepay_topup_finalize)" = held ] || bad "TX lost setup"
q "update public.subscriptions set metadata = metadata || '{\"cancel_at_period_end\":true}' where business_id = '$BTX'" > /dev/null
refused "$BTX" prepay_draft_delete 'invalid_request_error: You can only delete draft invoices' > /dev/null
[ "$(cmd "$BTX" prepay_void idempotency_key)" = "prepay_void:in_TXT" ] \
  && ok "a top-up draft delete refused after a lost finalize (Stripe finalized it), bill withdrawn: the top-up is voided (CodeAnt round 12)" \
  || bad "TX $(ncmd "$BTX" prepay_void) $(bill "$BTX" "topup_state || '|' || coalesce(void_reason, '-')")"

# ---- CodeAnt answer of 18:09 on #708 (lead-approved). P1: a change already released to the outbox but not sent to
# Stripe when the business cancels. Never reached Stripe (pending, or retry_wait after a definite 429 refusal): its
# command is cancelled, its row 'cancelled', with the dropped change's audit row and alert. An unknown last result
# (retry_wait after a 5xx or timeout) is never cancelled blind: its idempotent resend reconciles with Stripe, and one
# urgent alert asks a person to check it.
retry_sending() { # business kind error: the attempt on its way ends retryable (429, 5xx or timeout)
  local id; id=$(q "select id from public.billing_outbox where business_id = '$1' and kind = '$2' and status = 'pending' order by created_at limit 1")
  id=$(q "select id from public.zella_billing_outbox_claim(1, '$id')")
  q "select public.zella_billing_outbox_result('$id', false, null, '{}', '$3', true, false, (select attempts from public.billing_outbox where id = '$id'))" > /dev/null; }
BCP=$(newbiz Celtis CP '5 days'); BCQ=$(newbiz Cotinus CQ '5 days'); BCR=$(newbiz Crataegus CR '5 days'); srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
for x in CP CQ CR; do eval "B=\$B$x"; chain "$B" "$x" 109900; C=$(upgrade "$B" "$x"); eval "C$x=$C"; confirm "$B" "$C" > /dev/null
  sent "$B" prepay_credit_delete "ii_${x}C" '{"deleted":true}' > /dev/null; done
retry_sending "$BCQ" upgrade 'api_error: An unknown error occurred'; retry_sending "$BCR" upgrade 'invalid_request_error rate_limit: Too many requests'
[ "$(cmd "$BCP" upgrade status)/$(cmd "$BCQ" upgrade status)/$(cmd "$BCR" upgrade status)" = "pending/retry_wait/retry_wait" ] || bad "CP/CQ/CR setup $(cmd "$BCP" upgrade status) $(cmd "$BCQ" upgrade status) $(cmd "$BCR" upgrade status)"
q "update public.subscriptions set metadata = metadata || '{\"cancel_at_period_end\":true}' where business_id in ('$BCP', '$BCQ', '$BCR')" > /dev/null
srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null; srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
dropped() { q "select count(*) || '|' || coalesce(string_agg(new_data ->> 'reason', ','), '-') from public.audit_logs where business_id = '$1' and action = 'billing.prepaid_change_dropped'"; }
[ "$(cmd "$BCP" upgrade status)/$(q "select status from public.billing_plan_changes where id = '$CCP'")/$(dropped "$BCP")/$(nalert "$BCP" prepaid_change_dropped)" = "cancelled/cancelled/1|cancel/1" ] \
  && ok "a released change still pending (never sent) when the business cancels: its command cancelled, its row cancelled, one audit row and alert (CodeAnt P1)" \
  || bad "CP $(cmd "$BCP" upgrade status) $(q "select status from public.billing_plan_changes where id = '$CCP'") $(dropped "$BCP") $(nalert "$BCP" prepaid_change_dropped)"
[ "$(cmd "$BCR" upgrade status)/$(q "select status from public.billing_plan_changes where id = '$CCR'")/$(dropped "$BCR")" = "cancelled/cancelled/1|cancel" ] \
  && ok "a released change waiting after a definite refusal (429): cancelled the same way" || bad "CR $(cmd "$BCR" upgrade status) $(dropped "$BCR")"
[ "$(cmd "$BCQ" upgrade status)/$(q "select status from public.billing_plan_changes where id = '$CCQ'")/$(dropped "$BCQ")/$(nalert "$BCQ" prepaid_change_uncertain)/$(q "select occurrences from public.platform_alerts where kind = 'prepaid_change_uncertain' and business_id = '$BCQ'")" = "retry_wait/confirmed/0|-/1/1" ] \
  && ok "a released change whose last result is unknown (5xx): never cancelled blind; its resend reconciles with Stripe, one urgent alert for a person (ARC-4)" \
  || bad "CQ $(cmd "$BCQ" upgrade status) $(q "select status from public.billing_plan_changes where id = '$CCQ'") $(dropped "$BCQ") $(nalert "$BCQ" prepaid_change_uncertain)"
# P2: the top-up paid before Stripe answers our void (a downgrade made it unneeded): recorded as paid, and the existing
# urgent refund alert names the paid amount no longer needed (no automatic refund, D-190, G-08)
BPP=$(newbiz Pistacia PP '5 days'); topup_to "$BPP" PP open
PPP=$(q "insert into public.business_plans select (jsonb_populate_record(null::public.business_plans, to_jsonb(p) || jsonb_build_object('id', gen_random_uuid(),
     'version', p.version + 1, 'idempotency_key', 'g23pp-' || p.id, 'price_cents', 109900))).* from public.business_plans p where p.business_id = '$BPP' order by version desc limit 1 returning id")
q "select public.zella_stripe_link_add('price_PP0', 'price', '$BPP', false, 'plan_price', '$PPP', 109900)" > /dev/null
PPD=$(q "insert into public.billing_plan_changes (business_id, subscription_id, from_plan_id, to_plan_id, direction, status, created_by, reason)
        select '$BPP', s.id, (select id from public.business_plans where business_id = '$BPP' and id <> '$PPP' order by version desc limit 1), '$PPP', 'down', 'preparing', '${U}07', 'Test downgrade'
          from public.subscriptions s where s.business_id = '$BPP' returning id")
q "select public.zella_billing_outbox_add('$BPP', 'schedule', 'downgrade:$PPD:phases', 'POST', '/v1/subscription_schedules/sub_sched_PP', '{}', 'plan_change', '$PPD')" > /dev/null
sent "$BPP" schedule sub_sched_PP '{}' > /dev/null
sent "$BPP" prepay_credit_delete ii_PPR2 '{"deleted":true}' > /dev/null; sent "$BPP" prepay_credit_r ii_PPR3 '{"invoice":null}' > /dev/null
[ "$(cmd "$BPP" prepay_void "idempotency_key || '|' || status")/$(nalert "$BPP" prepaid_refund_needed)" = "prepay_void:in_PPT|pending/0" ] || bad "PP setup $(ncmd "$BPP" prepay_void) $(nalert "$BPP" prepaid_refund_needed)"
pay1 "$BPP" PP in_PPT 20000 > /dev/null
[ "$(bill "$BPP" "topup_state || '|' || (topup_paid_at is not null)")/$(nalert "$BPP" prepaid_refund_needed)" = "paid|true/1" ] \
  && [[ "$(q "select detail from public.platform_alerts where kind = 'prepaid_refund_needed' and business_id = '$BPP'")" == *'$200.00'* ]] \
  && ok "a top-up paid before our void answered, no longer needed: recorded as paid, and the urgent refund alert names the \$200.00 paid (CodeAnt P2)" \
  || bad "PP $(bill "$BPP" "topup_state || '|' || (topup_paid_at is not null)") $(nalert "$BPP" prepaid_refund_needed) $(q "select detail from public.platform_alerts where kind = 'prepaid_refund_needed' and business_id = '$BPP'")"

# ---- #689 A7.3 (CodeAnt P1 on #689): the re-created credit stays at the unchanged total until the change is verified
# paid. FA: the change's payment fails; EX: the pending_if_incomplete update expires unpaid. Either way the credit
# stays at the old total, nothing is corrected (no void, no reissue, no swap), and the bill is open again.
BFA=$(newbiz Frangula FA '5 days'); BEX=$(newbiz Exochorda EX '5 days'); srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
for x in FA EX; do eval "B=\$B$x"; chain "$B" "$x" 109900; C=$(upgrade "$B" "$x"); eval "C$x=$C"; confirm "$B" "$C" > /dev/null
  sent "$B" prepay_credit_delete "ii_${x}C" '{"deleted":true}' > /dev/null; sent "$B" upgrade "sub_$x" "{\"latest_invoice\":\"in_${x}X\"}" > /dev/null
  sent "$B" prepay_credit_r "ii_${x}R1" '{"invoice":null}' > /dev/null
  [ "$(bill "$B" "status || '|' || credit_status || '|' || stripe_credit_item_id")" = "open|placed|ii_${x}R1" ] || bad "$x setup $(bill "$B" "status || credit_status")"; done
kept() { # business: the bill's state, its credit's signed amount, and how many correction commands exist
  echo "$(bill "$1" "status || '|' || credit_status || '|' || correct_due || '|' || coalesce(total_minor, amount_minor)")|$(q "select expected_amount_minor from public.billing_stripe_links where stripe_id = (select stripe_credit_item_id from public.prepaid_bills where business_id = '$1')")|$(q "select count(*) from public.billing_outbox where business_id = '$1' and kind in ('prepay_void', 'prepay_credit_delete', 'prepay_topup_invoice') and status <> 'cancelled' and created_at > (select max(created_at) from public.billing_outbox where business_id = '$1' and kind = 'prepay_credit_r')")"; }
NOW=$(epoch "now()")
evt invoice.payment_failed "$(inv in_FAX open subscription_update cus_FA sub_FA 3000 0 "$NOW" price_FA2:129900 price_FA:-126900)" > /dev/null
[ "$(kept "$BFA")/$(q "select status from public.billing_plan_changes where id = '$CFA'")" = "open|placed|false|109900|-109900|0/confirmed" ] \
  && ok "the change's payment fails: the re-created credit stays at the unchanged \$1,099 total, nothing is corrected (#689 A7.3)" \
  || bad "FA $(kept "$BFA") $(q "select status from public.billing_plan_changes where id = '$CFA'")"
q "update public.billing_outbox set updated_at = now() - interval '1 minute' where business_id = '$BEX' and kind = 'upgrade'" > /dev/null   # sent before the notice
evt customer.subscription.pending_update_expired '{"id":"sub_EX","object":"subscription","status":"active","pending_update":null}' > /dev/null
[ "$(kept "$BEX")/$(q "select status from public.billing_plan_changes where id = '$CEX'")" = "open|placed|false|109900|-109900|0/failed" ] \
  && ok "the pending update expires unpaid: the change failed, the credit stays at the unchanged \$1,099 total, no correction runs (#689 A7.3)" \
  || bad "EX $(kept "$BEX") $(q "select status from public.billing_plan_changes where id = '$CEX'")"

# ---- CodeAnt on #708, 6 Dec [P1]: a released change whose reply was lost past Stripe's idempotency window may have taken
# effect at Stripe; it stays unresolved: the next held change is not released and the credit is not re-created, and one
# urgent alert asks a person to reconcile it. (A definite refusal still frees the queue: test J.)
BLU=$(newbiz Lucuma LU '5 days'); srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null; chain "$BLU" LU 109900
CLU=$(upgrade "$BLU" LU); confirm "$BLU" "$CLU" > /dev/null; xgate "$BLU" LU > /dev/null
sent "$BLU" prepay_credit_delete ii_LUC '{"deleted":true}' > /dev/null
[ "$(ncmd "$BLU" upgrade)/$(ncmd "$BLU" extra_update)" = "1/0" ] || bad "LU setup $(ncmd "$BLU" upgrade) $(ncmd "$BLU" extra_update)"
[ "$(lost "$BLU" upgrade)" = held ] || bad "LU lost setup"
srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null; srv "select public.zella_prepaid_bill_sweep(50)" > /dev/null
[ "$(ncmd "$BLU" extra_update)/$(ncmd "$BLU" prepay_credit_r)/$(nalert "$BLU" prepaid_change_unknown)/$(q "select occurrences from public.platform_alerts where kind = 'prepaid_change_unknown' and business_id = '$BLU'")" = "0/0/1/1" ] \
  && ok "a released change whose reply was lost: the next change is not released and the credit not re-created; one urgent alert for a person (CodeAnt on #708)" \
  || bad "LU $(ncmd "$BLU" extra_update) $(ncmd "$BLU" prepay_credit_r) $(nalert "$BLU" prepaid_change_unknown)"
# ---- CodeAnt on #708, 5 Dec 18:39 [P1]: a top-up item waiting to be resent (its last attempt a 5xx or timeout) may exist at
# Stripe: neither the withdrawal (TY) nor a later change that makes the top-up unneeded (TZ) cancels it and deletes the
# draft; the resend reconciles it with its key, and its answer then removes the draft and, the item now known, the item
BTY=$(newbiz Tsuga TY '5 days'); topup_to "$BTY" TY draft; BTZ=$(newbiz Torreya TZ '5 days'); topup_to "$BTZ" TZ draft
retry_sending "$BTY" prepay_topup_item 'api_error: An unknown error occurred'; retry_sending "$BTZ" prepay_topup_item 'api_error: An unknown error occurred'
q "update public.subscriptions set metadata = metadata || '{\"cancel_at_period_end\":true}' where business_id = '$BTY'" > /dev/null
[ "$(cmd "$BTY" prepay_topup_item status)/$(ncmd "$BTY" prepay_draft_delete)" = "retry_wait/0" ] \
  && ok "a withdrawal while the top-up item waits to be resent: the item is not cancelled and the draft not deleted (CodeAnt on #708)" \
  || bad "TY wait $(cmd "$BTY" prepay_topup_item status) $(ncmd "$BTY" prepay_draft_delete)"
q "update public.billing_outbox set next_attempt_at = now() where business_id = '$BTY' and kind = 'prepay_topup_item'" > /dev/null
IT=$(q "select id from public.zella_billing_outbox_claim(1, (select id from public.billing_outbox where business_id = '$BTY' and kind = 'prepay_topup_item'))")
q "select public.zella_billing_outbox_result('$IT', true, 'ii_TYT', '{\"id\":\"ii_TYT\",\"amount\":20000,\"invoice\":\"in_TYT\",\"livemode\":false}', null, false, false, (select attempts from public.billing_outbox where id = '$IT'))" > /dev/null
[ "$(bill "$BTY" topup_item_id)/$(cmd "$BTY" prepay_draft_delete "method || ' ' || path")" = "ii_TYT/DELETE /v1/invoices/in_TYT" ] \
  && ok "then the resend's answer records the item and the draft is deleted (its item after it)" || bad "TY after $(bill "$BTY" "coalesce(topup_item_id, '-')") $(ncmd "$BTY" prepay_draft_delete)"
TZP=$(q "insert into public.business_plans select (jsonb_populate_record(null::public.business_plans, to_jsonb(p) || jsonb_build_object('id', gen_random_uuid(),
     'version', p.version + 1, 'idempotency_key', 'g23tz-' || p.id, 'price_cents', 109900))).* from public.business_plans p where p.business_id = '$BTZ' order by version desc limit 1 returning id")
q "select public.zella_stripe_link_add('price_TZ0', 'price', '$BTZ', false, 'plan_price', '$TZP', 109900)" > /dev/null
TZD=$(q "insert into public.billing_plan_changes (business_id, subscription_id, from_plan_id, to_plan_id, direction, status, created_by, reason)
        select '$BTZ', s.id, (select id from public.business_plans where business_id = '$BTZ' and id <> '$TZP' order by version desc limit 1), '$TZP', 'down', 'preparing', '${U}07', 'Test downgrade'
          from public.subscriptions s where s.business_id = '$BTZ' returning id")
q "select public.zella_billing_outbox_add('$BTZ', 'schedule', 'downgrade:$TZD:phases', 'POST', '/v1/subscription_schedules/sub_sched_TZ', '{}', 'plan_change', '$TZD')" > /dev/null
sent "$BTZ" schedule sub_sched_TZ '{}' > /dev/null
sent "$BTZ" prepay_credit_delete ii_TZR2 '{"deleted":true}' > /dev/null; sent "$BTZ" prepay_credit_r ii_TZR3 '{"invoice":null}' > /dev/null
[ "$(cmd "$BTZ" prepay_topup_item status)/$(ncmd "$BTZ" prepay_draft_delete)" = "retry_wait/0" ] \
  && ok "a later change makes the top-up unneeded while its item waits to be resent: the item is not cancelled and the draft not deleted (CodeAnt on #708)" \
  || bad "TZ wait $(cmd "$BTZ" prepay_topup_item status) $(ncmd "$BTZ" prepay_draft_delete) $(bill "$BTZ" "topup_state || '|' || coalesce(total_minor::text, '-')")"

# ---- server only, and the rollback guard
while read -r f; do
  [ "$(q "select has_function_privilege('authenticated', '$f', 'execute') or has_function_privilege('anon', '$f', 'execute')")" = f ] || bad "callable by a person: $f"
done < <(q "select p.oid::regprocedure from pg_proc p where p.pronamespace = 'public'::regnamespace and (p.proname like 'zella_prepaid_%' or p.proname like 'zella_stripe_after_prepay_topup%' or p.proname in ('zella_stripe_after_upgrade', 'zella_stripe_after_extra_end'))")
ok "every G-23 function is server only (SEC-7)"
[[ "$(as "$O1" "select public.zella_prepaid_change_gate('$BU', 'upgrade', 'k', 'POST', '/v1/x', '{}', null, null)" aal2)" == *"permission denied"* ]] && ok "a signed in owner can't call the gate" || bad "gate auth"
O2=$(as "${U}06" "select public.zella_owner_plan_change_confirm('$BU', '$CU')" aal2)
[ "$O2" = NOT_ALLOWED ] && ok "another business's owner can't confirm this business's change (TEN-3)" || bad "cross tenant confirm: $O2"
[ "$(rollback_try $M)" = ROLLBACK_BLOCKED ] && ok "the rollback refuses while a bill holds G-23 data (DB-4)" || bad "rollback blocked: $(rollback_err $M)"
# a function this file created, changed by hand (as CodeAnt E and H on #703): the file and its rollback both refuse, nothing is dropped
PG0=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1); CP=${DB}_drift
"${PG0[@]}" -d postgres -c "set client_min_messages = warning" -c "drop database if exists $CP" -c "create database $CP template $DB" > /dev/null
"${PG0[@]}" -d "$CP" -c "delete from public.prepaid_bills" -c "do \$x\$ begin execute replace(pg_get_functiondef('public.zella_prepaid_changes_tick(uuid)'::regprocedure), 'AS \$function\$', 'AS \$function\$ '); end \$x\$" > /dev/null
out() { "${PG0[@]}" -d "$CP" -f "$1" 2>&1 | grep -m1 -oE 'VERSION_MISMATCH|ROLLBACK_DRIFT'; }
[ "$(out "$REPO/sql/$M.sql")/$(out "$REPO/sql/rollback/${M}_rollback.sql")" = "VERSION_MISMATCH/ROLLBACK_DRIFT" ] \
  && [ -n "$("${PG0[@]}" -d "$CP" -c "select to_regprocedure('public.zella_prepaid_change_gate(uuid,text,text,text,text,jsonb,text,uuid)')")" ] \
  && ok "a new G-23 function changed by hand: the file and its rollback both refuse, nothing is dropped (DB-3)" || bad "G-23 drift"
"${PG0[@]}" -d postgres -c "drop database $CP" > /dev/null

# ---- the same against the local fake Stripe (never Stripe)
if command -v deno > /dev/null; then
  FOUT=$(cd "$HERE" && NO_COLOR=1 ZP_DB=$DB deno test --no-lock --allow-net=127.0.0.1 --allow-env --allow-run=psql --allow-read fake_flow_test.ts 2>&1)
  [ -n "${ZT_FAKE_LOG:-}" ] && echo "$FOUT" > "$ZT_FAKE_LOG"
  if echo "$FOUT" | grep -qE '^ok \| [0-9]+ passed \| 0 failed'; then ok "fake Stripe flow: $(echo "$FOUT" | grep -oE '[0-9]+ passed \| 0 failed')"; else bad "fake Stripe flow: $(echo "$FOUT" | grep -E 'FAILED|error|=>' | head -5)"; fi
else bad "deno is not installed: the fake Stripe flow did not run"; fi
fin
