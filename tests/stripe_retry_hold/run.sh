#!/usr/bin/env bash
# sql/zella_stripe_retry_hold.sql and the worker's retry rule (audit S2) on an ISOLATED copy of production's schema plus
# the files before it (never production; never Stripe: the fake Stripe answers). Test data only. What it proves:
#   1. through the worker's own send step: a 500 Stripe saved (Idempotent-Replayed), or one it says not to retry
#      (Stripe-Should-Retry: false), is held for a person with one alert, never sent again; 429, a key in use and no answer
#      wait and go again with the same key
#   2. an unknown outcome never runs the "refused" step where money may have moved (capture, refund, upgrade, extras,
#      the sign-up subscription); a definite refusal still does
#   3. a held command never gets a new key by itself; the owner's next choice does
#   BEFORE=1 runs the same checks without the file (they must fail).
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
. "$REPO/tests/lib/own_state.sh" zella_stripe_retry_hold   # applied (sql/MANIFEST): just before the file, then production now
export OPC_TEMPLATE=${OPC_TEMPLATE:-zssp_live}; . "$HERE/../owner_plan_change/lib.sh"
SDB=${SRH_DB:-zssp_retry}; M=zella_stripe_retry_hold
opc_build "$SDB"
if [ "${BEFORE:-0}" = 1 ]; then echo "BEFORE: $M is not applied"
elif zown_now; then echo "production now: $M is applied, nothing to apply"
else zf_cycle $M ${M}_rollback 'public.zella_stripe_cancel_check(billing_events,jsonb)'
  out=$("${P[@]}" -d "$DB" -c "begin isolation level repeatable read" -f "$ZF_REPO/sql/$M.sql" 2>&1); [[ "$out" == *ISOLATION_REQUIRED* ]] && ok "refuses to run outside read committed" || bad "isolation"
fi
q "update public.platform_settings set value = 'true' where key = 'payments_live'" > /dev/null
. "$HERE/../stripe_schedule_phases/fixtures.sh"
sync() { q "update public.businesses set cancel_at = $2 where id = '$1'" > /dev/null; }
event() { zf_apply "$1" customer.subscription.updated "{\"id\":\"sub_$2\",\"object\":\"subscription\",\"status\":\"active\",\"cancel_at_period_end\":$3,\"livemode\":false,\"items\":{\"data\":[]}}" > /dev/null; }
outs() { q "select coalesce(string_agg(split_part(idempotency_key, ':', 3) || ':' || split_part(idempotency_key, ':', 4) || '=' || status, ',' order by created_at), '-') from public.billing_outbox where business_id = '$1' and kind = 'cancel'"; }
# <business> <kind> <status> <type>: an answer that isn't a clear refusal, not to be sent again (the worker says so)
nosend() { local id; id=$(next_id "$1" "$2"); [ -n "$id" ] || { echo none; return; }; q "select id from public.zella_billing_outbox_claim(1, '$id')" > /dev/null
  q "select public.zella_billing_outbox_result('$id', false, null, '{\"status\":$3,\"type\":\"$4\",\"code\":null,\"should_retry\":false,\"replayed\":true}', '$4: test', false, false, 1)"; }
title() { q "select coalesce(string_agg(title, ' ; '), '-') from public.platform_alerts where business_id = '$1' and status <> 'resolved' and severity = 'urgent'"; }

# ---- 1. an unknown outcome never runs the refused step where money may have moved --------------------------------
read -r u1 vu1 <<< "$(opc_biz "Unknown Upgrade" H1)"; cu=$(begin_change "$u1" apex); sent "$u1" change_price price_UH1 "{\"unit_amount\":$APEX}" > /dev/null; sent "$u1" preview upcoming_H1 '{"total":36774}' > /dev/null
as_user "$(owner_of "$u1")" aal2 "select public.zella_owner_plan_change_confirm('$u1', '$cu')" > /dev/null
eq "$(nosend "$u1" upgrade 500 api_error)|$(ch "$cu" status)|$(alerts "$u1")" "held|confirmed|1:1:urgent" "an upgrade with no clear answer: held with one alert, not called failed (the card may have been charged)"
eq "$(title "$u1")" "A Stripe command had no clear answer: check it in Stripe before anything is sent again" "the alert says so, not that it was refused"
read -r u2 vu2 <<< "$(opc_biz "Refused Upgrade" H2)"; c2=$(begin_change "$u2" apex); sent "$u2" change_price price_UH2 "{\"unit_amount\":$APEX}" > /dev/null; sent "$u2" preview upcoming_H2 '{"total":36774}' > /dev/null
as_user "$(owner_of "$u2")" aal2 "select public.zella_owner_plan_change_confirm('$u2', '$c2')" > /dev/null
eq "$(refused "$u2" upgrade)|$(ch "$c2" status)|$(title "$u2")" "held|failed|A Stripe command was refused" "a definite refusal still fails the upgrade, as before"
row() { # <kind> <local kind> <local id> <business>: a command as its own flow queues it
  q "insert into public.billing_outbox (business_id, kind, idempotency_key, method, path, body, local_kind, local_id) values ('$4', '$1', 'srh:$1:$3', 'POST', '/v1/refunds', '{}', '$2', '$3')" > /dev/null; }
pay=$(q "insert into public.payments (business_id, amount, amount_minor, currency, status, provider, external_payment_id) values ('$u1', 10, 1000, 'usd', 'succeeded', 'stripe', 'pi_srh') returning id" | head -1)
rf=$(q "insert into public.billing_refunds (business_id, payment_id, kind, amount_minor, status, reason) values ('$u1', '$pay', 'error', 1000, 'sending', 'Test fixture refund') returning id" 2>&1 | head -1)
row refund refund "$rf" "$u1"
eq "$(nosend "$u1" refund 500 api_error)|$(q "select status from public.billing_refunds where id = '$rf'")" "held|sending" "a refund with no clear answer: held and still on its way, so nobody sends it a second time"
extras "$u2" H2; xl=$(q "select id from public.billing_extra_lines where business_id = '$u2' limit 1"); q "update public.billing_extra_lines set status = 'confirmed' where id = '$xl'" > /dev/null
row extra_update extra_line "$xl" "$u2"
eq "$(nosend "$u2" extra_update 0 network_error)|$(q "select status from public.billing_extra_lines where id = '$xl'")" "held|confirmed" "an extra's charge with no clear answer: held, not called refused"
read -r s1 vs1 <<< "$(opc_biz "Unknown Capture" H6)"
ap=$(q "insert into public.signup_applications (user_id, business_id, status, hold_payment_intent, hold_amount_minor) values ('$(owner_of "$s1")', '$s1', 'held', 'pi_srhhold', 29900) returning id" 2>&1 | head -1)
row signup_capture signup_application "$ap" "$s1"
eq "$(nosend "$s1" signup_capture 500 api_error)|$(q "select status || ':' || (hold_released_at is null) from public.signup_applications where id = '$ap'")|$(q "select count(*) from public.notifications where business_id = '$s1'")" "held|held:true|0" \
  "a sign-up's first charge with no clear answer: held, never called a lapsed hold, and the customer is told nothing false"

# ---- 2. a held command never gets a new key by itself -------------------------------------------------------------
read -r k1 vk1 <<< "$(opc_biz "Held Cancel" H3)"; sync "$k1" "now() + interval '1 day'"
nosend "$k1" cancel 500 api_error > /dev/null; event evt_h3a H3 false; event evt_h3b H3 false
eq "$(outs "$k1")|$(alerts "$k1")" "1:1=held|1:1:urgent" "Stripe's events disagree with the choice, but its command is held: nothing is sent again under a new key, no second alert"
sync "$k1" null; eq "$(outs "$k1")" "1:1=held,2:1=pending" "the owner's own next choice is a new command"
read -r k2 vk2 <<< "$(opc_biz "Agreeing Cancel" H4)"; sync "$k2" "now() + interval '1 day'"; sent "$k2" cancel sub_H4 '{"cancel_at_period_end":true}' > /dev/null; event evt_h4 H4 false
eq "$(outs "$k2")" "1:1=sent,1:2=pending" "an answered command that Stripe later disagrees with is still sent again, as before"

# ---- 3. the worker's own send step against the fake Stripe ---------------------------------------------------------
read -r w1 vw1 <<< "$(opc_biz "Retry Worker" H5)"
FOUT=$(cd "$HERE" && NO_COLOR=1 ZS_DB=$DB ZS_BIZ=$w1 deno test --no-lock --no-check --allow-net=127.0.0.1 --allow-env --allow-run=psql --allow-read worker_test.ts 2>&1)
grep -qE '^ok \| [0-9]+ passed \| 0 failed' <<< "$FOUT" && ok "the worker with the fake Stripe: $(grep -oE '[0-9]+ passed \| [0-9]+ failed' <<< "$FOUT" | tail -1)" \
  || bad "the worker with the fake Stripe: $(grep -E 'error|AssertionError|FAILED|^ *[-+] ' <<< "$FOUT" | head -14)"
echo "$fails failed"; [ "$fails" = 0 ]
