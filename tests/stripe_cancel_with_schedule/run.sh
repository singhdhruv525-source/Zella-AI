#!/usr/bin/env bash
# sql/zella_stripe_cancel_with_schedule.sql on an ISOLATED copy of production's schema plus the files before it (never
# production). Test data only; Stripe is never called: its answers are recorded as the worker records them, in the shape
# the sandbox gave on 22 Dec 2026. A subscription with a schedule attached refuses every cancelling change, so:
#   1. cancelling releases the schedule first and is sent only once Stripe confirms the release
#   2. a paid renewal's schedule is not released before its period starts: a person is asked, once
#   3. an unknown answer is held with one alert, and nothing is sent after it
#   4. changing one's mind while the release is on its way ends in the last choice
#   5. a plan that is cancelling can't be switched (Stripe would quietly take the cancelling off)
#   BEFORE=1 runs the same checks without the file (they must fail).
HERE="$(cd "$(dirname "$0")" && pwd)"; export OPC_TEMPLATE=${OPC_TEMPLATE:-zssp_live}; . "$HERE/../owner_plan_change/lib.sh"
SDB=${SCS_DB:-zssp_cancel}; M=zella_stripe_cancel_with_schedule; S1=zella_stripe_schedule_phases
in_manifest() { sed -e 's/#.*//' -e 's/[[:space:]]//g' "$ZF_REPO/sql/MANIFEST" | grep -qxF -- "$1"; }
if in_manifest $S1; then opc_build "$SDB"; else opc_build "$SDB" $S1; fi
if [ "${BEFORE:-0}" = 1 ]; then echo "BEFORE: $M is not applied"
else zf_cycle $M ${M}_rollback 'public.zella_stripe_cancel_sync(uuid,integer)'
  out=$("${P[@]}" -d "$DB" -c "begin isolation level repeatable read" -f "$ZF_REPO/sql/$M.sql" 2>&1); [[ "$out" == *ISOLATION_REQUIRED* ]] && ok "refuses to run outside read committed" || bad "isolation"
fi
q "update public.platform_settings set value = 'true' where key = 'payments_live'" > /dev/null
. "$HERE/../stripe_schedule_phases/fixtures.sh"
cancel() { q "update public.businesses set cancel_at = (select current_period_end from public.subscriptions where business_id = '$1') where id = '$1'" > /dev/null; }
keep() { q "update public.businesses set cancel_at = null where id = '$1'" > /dev/null; }
sends() { q "select coalesce(string_agg(kind || '=' || coalesce(body ->> 'cancel_at_period_end', substring(path from '[^/]+\$')), ',' order by created_at, kind), '-') from public.billing_outbox where business_id = '$1' and status = 'pending' and kind in ('cancel', 'schedule_release', 'schedule_done', 'renewal_release')"; }
capdone() { sent "$1" cancel "sub_$2" "{\"cancel_at_period_end\":$3}"; }
down() { # <name> <n>: a business with a downgrade scheduled; prints "<business> <change>"
  local b v c; read -r b v <<< "$(opc_biz "$1" "$2")"; c=$(begin_change "$b" core); to_schedule "$b" "$CORE" "C$2"
  sent "$b" schedule "sub_sched_$2" "$(sched "$(item "price_$2" 1)")" > /dev/null; sent "$b" schedule "sub_sched_$2" > /dev/null; echo "$b $c"; }

# ---- 1. no schedule: as before -----------------------------------------------------------------------------------
read -r b0 v0 <<< "$(opc_biz "Cancel Plain" C0)"; cancel "$b0"
eq "$(sends "$b0")" "cancel=true" "nothing attached: the cancelling goes straight to Stripe, as before"
capdone "$b0" C0 true > /dev/null; keep "$b0"; eq "$(sends "$b0")" "cancel=false" "and keeping the plan too"
eq "$(begin_change_e "$b0" core)" PLAN_CANCELLING "until Stripe has it, a switch still waits"
capdone "$b0" C0 false > /dev/null

# ---- 2. a downgrade is scheduled ---------------------------------------------------------------------------------
read -r b1 c1 <<< "$(down "Cancel Down" D1)"; cancel "$b1"
eq "$(sends "$b1")" "schedule_release=release" "a downgrade is scheduled: its schedule is released first, nothing Stripe would refuse is sent"
sent "$b1" schedule_release sub_sched_D1 '{"status":"released"}' > /dev/null
eq "$(ch "$c1" status)|$(sends "$b1")" "cancelled|cancel=true" "Stripe confirms the release: the switch is cancelled and now the cancelling is sent"
capdone "$b1" D1 true > /dev/null
eq "$(q "select metadata ->> 'cancel_at_period_end' from public.subscriptions where business_id = '$b1'")|$(sends "$b1")|$(count "$b1" cancel)|$(alerts "$b1")" "true|-|1|0:0:-" "Stripe has it: one cancelling command in all, no alert"
eq "$(note "$b1" plan_switch_dropped)" "Your switch to Core won't happen | You cancelled your plan, so the switch to Core was cancelled too. You stay on Nova until your plan ends." "the owner is told the switch is gone"
eq "$(q "select tier from public.zella_billing_plan_at('$b1', now() + interval '3 days')")" nova "and our records keep today's plan"

# the switch is still being set up
read -r b2 v2 <<< "$(opc_biz "Cancel Preparing" D2)"; c2=$(begin_change "$b2" core); cancel "$b2"
eq "$(ch "$c2" status)|$(sends "$b2")" "cancelled|cancel=true" "the switch hadn't reached Stripe yet: dropped, and the cancelling is sent at once"
read -r b3 v3 <<< "$(opc_biz "Cancel In Flight" D3)"; c3=$(begin_change "$b3" core); to_schedule "$b3" "$CORE" CD3
o3=$(next_id "$b3" schedule); q "select id from public.zella_billing_outbox_claim(1, '$o3')" > /dev/null; cancel "$b3"
eq "$(sends "$b3")" "-" "Stripe is making the schedule right now: nothing is sent until that is settled"
q "select public.zella_billing_outbox_result('$o3', true, 'sub_sched_D3', '{\"id\":\"sub_sched_D3\",\"livemode\":false}'::jsonb || '$(sched "$(item price_D3 1)")'::jsonb, null, false, false, 1)" > /dev/null
eq "$(ch "$c3" status)|$(sends "$b3")" "cancelled|schedule_release=release" "it was made: released"
sent "$b3" schedule_release sub_sched_D3 '{"status":"released"}' > /dev/null; eq "$(sends "$b3")" "cancel=true" "then the cancelling is sent"
read -r b4 v4 <<< "$(opc_biz "Cancel Create Refused" D4)"; c4=$(begin_change "$b4" core); to_schedule "$b4" "$CORE" CD4
o4=$(next_id "$b4" schedule); q "select id from public.zella_billing_outbox_claim(1, '$o4')" > /dev/null; cancel "$b4"
q "select public.zella_billing_outbox_result('$o4', false, null, '{\"status\":400,\"type\":\"invalid_request_error\",\"code\":\"x\"}', 'refused', false, false, 1)" > /dev/null
eq "$(sends "$b4")" "cancel=true" "Stripe refused to make it: nothing is attached, the cancelling is sent"

# the smaller plan has already started; its schedule is still attached
read -r b5 c5 <<< "$(down "Cancel Started" D5)"
q "set session_replication_role = replica; update public.business_plans set effective_from = now() - interval '1 minute' where business_id = '$b5' and version = 2; set session_replication_role = origin" > /dev/null
cancel "$b5"; eq "$(sends "$b5")" "schedule_done=release" "the smaller plan already started: its finished schedule is released, the plan isn't put back"
sent "$b5" schedule_done sub_sched_D5 > /dev/null; eq "$(sends "$b5")|$(q "select tier from public.zella_billing_plan_current('$b5')")" "cancel=true|core" "then the cancelling is sent, and the business is still on the smaller plan"

# ---- 3. changing one's mind ---------------------------------------------------------------------------------------
read -r b6 c6 <<< "$(down "Cancel Then Keep" D6)"; cancel "$b6"; keep "$b6"
eq "$(sends "$b6")" "schedule_release=release" "cancelled, then kept before Stripe answered: only the release is on its way"
sent "$b6" schedule_release sub_sched_D6 '{"status":"released"}' > /dev/null
eq "$(sends "$b6")" "-" "nothing was ever cancelled at Stripe, so there is nothing to undo"
cancel "$b6"; eq "$(sends "$b6")" "cancel=true" "cancelling again later goes straight through"
read -r b7 c7 <<< "$(down "Keep Only" D7)"
q "update public.subscriptions set desired_cancel_at_period_end = false where business_id = '$b7'; select public.zella_stripe_cancel_sync('$b7')" > /dev/null
eq "$(sends "$b7")|$(ch "$c7" status)" "-|scheduled" "keeping a plan that isn't cancelling never touches its scheduled switch"

# ---- 4. an answer we can't trust, or a refusal --------------------------------------------------------------------
read -r b8 c8 <<< "$(down "Cancel Unknown" D8)"; cancel "$b8"
eq "$(unknown "$b8" schedule_release)|$(ch "$c8" status)|$(sends "$b8")|$(alerts "$b8")" "held|scheduled|-|1:1:urgent" "no answer to the release: held with one alert, the cancelling isn't sent on a guess"
zf_apply evt_u8 customer.subscription.updated '{"id":"sub_D8","object":"subscription","status":"active","cancel_at_period_end":false,"livemode":false,"items":{"data":[]}}' > /dev/null
eq "$(sends "$b8")|$(alerts "$b8")" "-|1:1:urgent" "Stripe's next event changes nothing and raises no second alert"
read -r b9 c9 <<< "$(down "Cancel Refused" D9)"; cancel "$b9"
eq "$(refused "$b9" schedule_release 404 invalid_request_error resource_missing)|$(sends "$b9")|$(alerts "$b9")" "held|-|1:1:urgent" "Stripe refuses the release: held with one alert for a person"
read -r ba ca <<< "$(down "Cancel Already Released" DA)"; cancel "$ba"
oa=$(next_id "$ba" schedule_release); q "select id from public.zella_billing_outbox_claim(1, '$oa')" > /dev/null
q "select public.zella_billing_outbox_result('$oa', false, null, '{\"status\":400,\"type\":\"invalid_request_error\"}', 'invalid_request_error: You cannot release a subscription schedule that is currently in the \`released\` status. It must be in \`not_started, active\` status to be released.', false, false, 1)" > /dev/null
eq "$(ch "$ca" status)|$(sends "$ba")|$(alerts "$ba")" "cancelled|cancel=true|0:0:-" "Stripe says it is released already (a person did it): that is the release, no alert, the cancelling is sent"

# ---- 5. a paid renewal goes to a person ---------------------------------------------------------------------------
rw() { local b k; b=$(rbiz "$1" "$2"); k=$(rstart "$b" core monthly "key-scs-$2-1" $((CORE + OTHER))); rpay "$b" "$2" "$k" $((CORE + OTHER)) > /dev/null
  sent "$b" renewal_credit "cb_$2" > /dev/null; sent "$b" renewal_price "price_RF$2" > /dev/null; echo "$b $k"; }
read -r r1 k1 <<< "$(rw "Renew Cancel" E1)"
sent "$r1" renewal_schedule sub_sched_E1 "$(sched "$(item price_AE1 1),$(item price_E1 1),$(item price_XE1 2)")" > /dev/null; sent "$r1" renewal_phases sub_sched_E1 > /dev/null
cancel "$r1"
eq "$(sends "$r1")|$(rc "$k1" "status || ':' || change_status")|$(alerts "$r1")" "-|paid:done|1:1:urgent" "a paid renewal waits: its schedule is never released, one alert asks a person"
eq "$(q "select title from public.platform_alerts where business_id = '$r1' and severity = 'urgent'")" "A plan was cancelled after its renewal was paid" "the alert says what happened"
keep "$r1"; eq "$(sends "$r1")" "-" "keeping it after all sends nothing Stripe would refuse"
eq "$(q "select count(*) from public.platform_alerts where business_id = '$r1' and severity = 'urgent' and status <> 'resolved'")" 0 "and closes the alert"
read -r r2 k2 <<< "$(rw "Renew Cancel Early" E2)"; cancel "$r2"
eq "$(sends "$r2")|$(alerts "$r2")" "-|1:1:urgent" "paid and its schedule not made yet: a person too"
# the renewal's new period has started and its schedule is still attached
read -r r3 k3 <<< "$(rw "Renew Cancel After" E3)"
sent "$r3" renewal_schedule sub_sched_E3 "$(sched "$(item price_AE3 1),$(item price_E3 1),$(item price_XE3 2)")" > /dev/null; sent "$r3" renewal_phases sub_sched_E3 > /dev/null
q "update public.renewal_checkouts set period_start = now() - interval '1 minute' where id = '$k3'" > /dev/null; cancel "$r3"
eq "$(sends "$r3")" "schedule_done=release" "the paid period has started: the finished schedule is released"
sent "$r3" schedule_done sub_sched_E3 > /dev/null; eq "$(sends "$r3")|$(alerts "$r3")" "cancel=true|0:0:-" "then the cancelling is sent, no alert"
# a renewal whose switch failed: its release is on its way
read -r r4 k4 <<< "$(rw "Renew Cancel Failed" E4)"
sent "$r4" renewal_schedule sub_sched_E4 "$(sched "$(item price_AE4 1),$(item price_E4 1),$(item price_XE4 2)")" > /dev/null; refused "$r4" renewal_phases > /dev/null; cancel "$r4"
eq "$(sends "$r4")" "renewal_release=release" "a renewal whose switch failed: its schedule's release is waited for"
sent "$r4" renewal_release sub_sched_E4 > /dev/null; eq "$(sends "$r4")" "cancel=true" "then the cancelling is sent"

# ---- 6. a cancelling plan can't be switched -----------------------------------------------------------------------
eq "$(begin_change_e "$b0" core)" "" "a plan that is kept can be switched"
read -r s1 vs1 <<< "$(opc_biz "Switch While Cancelling" G1)"; cancel "$s1"; capdone "$s1" G1 true > /dev/null
eq "$(begin_change_e "$s1" core)" PLAN_CANCELLING "a switch while the plan is cancelling is refused (its schedule would quietly take the cancelling off at Stripe)"
eq "$(begin_change_e "$s1" apex)" PLAN_CANCELLING "a bigger plan too"
t1=$(zf_business "Trial Cancel"); tp=$(zf_plan "$t1" 19900 0 monthly true); zf_active "$t1" "$tp" 19900 T1
q "update public.subscriptions set status = 'trial' where business_id = '$t1'" > /dev/null; cancel "$t1"
eq "$(q "select method || ' ' || path from public.billing_outbox where business_id = '$t1' and kind = 'cancel'")" "DELETE /v1/subscriptions/sub_T1" "a trial is still cancelled at once"

echo "$fails failed"; [ "$fails" = 0 ]
