#!/usr/bin/env bash
# sql/zella_stripe_cancel_with_schedule.sql on an ISOLATED copy of production's schema plus the files before it (never
# production). Test data only; Stripe is never called: its answers are recorded as the worker records them, in the shape
# the sandbox gave on 22 Dec 2026. A subscription with a schedule attached refuses every cancelling change, so:
#   1. cancelling releases the schedule first and is sent only once Stripe confirms the release
#   2. a paid renewal's schedule is not released before its period starts: a person is asked, once
#      and a cancelling never ends a plan before the end of a period that is paid for: held with an alert until Stripe's
#      period is the paid one, or for a person when it never will be
#   3. an unknown answer is held with one alert, and nothing is sent after it
#   4. changing one's mind while the release is queued, on its way or answered ends in the last choice; the owner is told
#      the switch is gone only once Stripe confirmed it
#   5. a plan that is cancelling can't be switched (Stripe would quietly take the cancelling off)
#   BEFORE=1 runs the same checks without the file (they must fail).
HERE="$(cd "$(dirname "$0")" && pwd)"; export OPC_TEMPLATE=${OPC_TEMPLATE:-zssp_live}; . "$HERE/../owner_plan_change/lib.sh"
SDB=${SCS_DB:-zssp_cancel}; M=zella_stripe_cancel_with_schedule; S1=zella_stripe_schedule_phases
in_manifest() { grep -qxF -- "$1" <<< "$(sed -e 's/#.*//' -e 's/[[:space:]]//g' "$ZF_REPO/sql/MANIFEST")"; }   # never a pipe into grep -q: under pipefail an applied file could read as not applied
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
dropped() { q "select count(*) from public.audit_logs where action = 'billing.plan_downgrade_cancelled' and entity_id = '$1'"; }
# the worker took the command, Stripe hasn't answered yet; then its answer
taking() { local id; id=$(next_id "$1" "$2"); q "select id from public.zella_billing_outbox_claim(1, '$id')" > /dev/null; echo "$id"; }
answered() { q "select public.zella_billing_outbox_result('$1', true, '$2', '{\"id\":\"$2\",\"livemode\":false,\"status\":\"released\"}', null, false, false, 1)" > /dev/null; }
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
eq "$(notes "$b1" plan_switch_dropped)|$(dropped "$c1")" "0|0" "the owner is told nothing yet: Stripe may still refuse the release"
sent "$b1" schedule_release sub_sched_D1 '{"status":"released"}' > /dev/null
eq "$(ch "$c1" status)|$(sends "$b1")" "cancelled|cancel=true" "Stripe confirms the release: the switch is cancelled and now the cancelling is sent"
capdone "$b1" D1 true > /dev/null
eq "$(q "select metadata ->> 'cancel_at_period_end' from public.subscriptions where business_id = '$b1'")|$(sends "$b1")|$(count "$b1" cancel)|$(alerts "$b1")" "true|-|1|0:0:-" "Stripe has it: one cancelling command in all, no alert"
eq "$(note "$b1" plan_switch_dropped)" "Your switch to Core won't happen | You cancelled your plan, so the switch to Core was cancelled too. You stay on Nova until your plan ends." "the owner is told the switch is gone"
eq "$(notes "$b1" plan_switch_dropped)|$(dropped "$c1")" "1|1" "once, with one audit entry"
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
eq "$(sends "$b6")|$(ch "$c6" status)|$(notes "$b6" plan_switch_dropped)" "-|scheduled|0" "cancelled, then kept before the release was sent: nothing is sent, the switch stays scheduled, nobody is told it is gone"
cancel "$b6"; eq "$(sends "$b6")" "schedule_release=release" "cancelling again releases the schedule, as the first time"
o6=$(taking "$b6" schedule_release); keep "$b6"
eq "$(sends "$b6")|$(ch "$c6" status)|$(notes "$b6" plan_switch_dropped)" "-|scheduled|0" "kept while Stripe is releasing it: nothing more is sent until it answers"
answered "$o6" sub_sched_D6
eq "$(sends "$b6")|$(ch "$c6" status)" "-|cancelled" "it was released: nothing was ever cancelled at Stripe, so there is nothing to undo there"
eq "$(note "$b6" plan_switch_dropped)" "Your switch to Core won't happen | When you cancelled your plan, your switch to Core was cancelled too. You stay on Nova. If you still want Core, choose it again." "the owner who kept the plan is told the switch is gone and how to get it back"
cancel "$b6"; eq "$(sends "$b6")|$(notes "$b6" plan_switch_dropped)" "cancel=true|1" "cancelling again later goes straight through"
read -r bb cb <<< "$(down "Switch Cancelled First" DB)"
q "select public.zella_plan_change_release('$cb', 'The owner cancelled the switch', '$(owner_of "$bb")')" > /dev/null; cancel "$bb"; keep "$bb"
eq "$(sends "$bb")" "schedule_release=release" "the owner cancelled the switch itself: keeping the plan never takes that back"
sent "$bb" schedule_release sub_sched_DB '{"status":"released"}' > /dev/null
eq "$(ch "$cb" status)|$(notes "$bb" plan_switch_dropped)|$(dropped "$cb")" "cancelled|0|1" "and isn't told the plan's cancelling did it"
read -r b7 c7 <<< "$(down "Keep Only" D7)"
q "update public.subscriptions set desired_cancel_at_period_end = false where business_id = '$b7'; select public.zella_stripe_cancel_sync('$b7')" > /dev/null
eq "$(sends "$b7")|$(ch "$c7" status)" "-|scheduled" "keeping a plan that isn't cancelling never touches its scheduled switch"

# ---- 4. an answer we can't trust, or a refusal --------------------------------------------------------------------
read -r b8 c8 <<< "$(down "Cancel Unknown" D8)"; cancel "$b8"
eq "$(unknown "$b8" schedule_release)|$(ch "$c8" status)|$(sends "$b8")|$(alerts "$b8")" "held|scheduled|-|1:1:urgent" "no answer to the release: held with one alert, the cancelling isn't sent on a guess"
zf_apply evt_u8 customer.subscription.updated '{"id":"sub_D8","object":"subscription","status":"active","cancel_at_period_end":false,"livemode":false,"items":{"data":[]}}' > /dev/null
eq "$(sends "$b8")|$(alerts "$b8")" "-|1:1:urgent" "Stripe's next event changes nothing and raises no second alert"
eq "$(notes "$b8" plan_switch_dropped)|$(dropped "$c8")" "0|0" "the owner isn't told the switch is gone: nobody knows that yet"
read -r b9 c9 <<< "$(down "Cancel Refused" D9)"; cancel "$b9"
eq "$(refused "$b9" schedule_release 404 invalid_request_error resource_missing)|$(sends "$b9")|$(alerts "$b9")" "held|-|1:1:urgent" "Stripe refuses the release: held with one alert for a person"
eq "$(ch "$c9" status)|$(notes "$b9" plan_switch_dropped)|$(dropped "$c9")" "scheduled|0|0" "the switch is still scheduled, so the owner isn't told it is gone"
read -r ba ca <<< "$(down "Cancel Already Released" DA)"; cancel "$ba"
oa=$(next_id "$ba" schedule_release); q "select id from public.zella_billing_outbox_claim(1, '$oa')" > /dev/null
q "select public.zella_billing_outbox_result('$oa', false, null, '{\"status\":400,\"type\":\"invalid_request_error\"}', 'invalid_request_error: You cannot release a subscription schedule that is currently in the \`released\` status. It must be in \`not_started, active\` status to be released.', false, false, 1)" > /dev/null
eq "$(ch "$ca" status)|$(sends "$ba")|$(alerts "$ba")" "cancelled|cancel=true|0:0:-" "Stripe says it is released already (a person did it): that is the release, no alert, the cancelling is sent"
eq "$(notes "$ba" plan_switch_dropped)|$(dropped "$ca")" "1|1" "and the owner is told once"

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
# the paid period has started, but its plan change never reached Stripe
started() { q "update public.renewal_checkouts set period_start = now() - interval '1 minute' where id = '$1'" > /dev/null; }
open_paid() { q "select count(*) || ':' || coalesce(sum(occurrences), 0) from public.platform_alerts where business_id = '$1' and kind = 'cancel_after_paid_renewal' and status <> 'resolved'"; }
read -r r5 k5 <<< "$(rw "Renew Never Scheduled" E5)"; started "$k5"; cancel "$r5"
eq "$(sends "$r5")|$(open_paid "$r5")" "-|1:1" "the paid period started and no schedule was ever made: nothing is sent, and a person is asked"
eq "$(q "select detail like '%has started%never reached Stripe%' from public.platform_alerts where business_id = '$r5' and kind = 'cancel_after_paid_renewal'")" t "the alert says so"
keep "$r5"; eq "$(sends "$r5")|$(open_paid "$r5")" "-|0:0" "keeping the plan closes it"
cancel "$r5"; eq "$(open_paid "$r5")" "1:1" "cancelling again asks again"
refused "$r5" renewal_schedule > /dev/null
eq "$(rc "$k5" change_status)|$(sends "$r5")|$(open_paid "$r5")" "failed|cancel=true|0:0" "Stripe refuses to make the schedule: nothing is attached, the cancelling is sent and the alert closed"
read -r r6 k6 <<< "$(rw "Renew Phases Late" E6)"
sent "$r6" renewal_schedule sub_sched_E6 "$(sched "$(item price_AE6 1),$(item price_E6 1),$(item price_XE6 2)")" > /dev/null; started "$k6"; cancel "$r6"
eq "$(sends "$r6")|$(open_paid "$r6")" "-|1:1" "its schedule is made but the paid plan isn't in it yet: not released, a person is asked"
refused "$r6" renewal_phases > /dev/null; eq "$(sends "$r6")" "renewal_release=release" "that step refused: its schedule is released"
sent "$r6" renewal_release sub_sched_E6 > /dev/null; eq "$(sends "$r6")|$(open_paid "$r6")" "cancel=true|0:0" "then the cancelling is sent and the alert closed"
read -r r7 k7 <<< "$(rw "Renew Refused Early" E7)"; cancel "$r7"; refused "$r7" renewal_schedule > /dev/null
eq "$(rc "$k7" change_status)|$(sends "$r7")|$(open_paid "$r7" | cut -d: -f1)" "failed|-|1" "refused before the paid period starts: the person's question stays open, nothing is sent by itself"
# a renewal whose switch failed: its release is on its way
read -r r4 k4 <<< "$(rw "Renew Cancel Failed" E4)"
sent "$r4" renewal_schedule sub_sched_E4 "$(sched "$(item price_AE4 1),$(item price_E4 1),$(item price_XE4 2)")" > /dev/null; refused "$r4" renewal_phases > /dev/null; cancel "$r4"
eq "$(sends "$r4")" "renewal_release=release" "a renewal whose switch failed: its schedule's release is waited for"
sent "$r4" renewal_release sub_sched_E4 > /dev/null
eq "$(sends "$r4")|$(open_paid "$r4" | cut -d: -f1)" "-|1" "released before the paid period starts: Stripe would end the plan too early, so the cancelling is held and a person is told"
rolled() { zf_apply "$1" customer.subscription.updated "{\"id\":\"sub_$2\",\"object\":\"subscription\",\"status\":\"active\",\"cancel_at_period_end\":${3:-false},\"livemode\":false,\"items\":{\"data\":[]}}" > /dev/null; }   # Stripe's event
rolled evt_r4a E4; eq "$(sends "$r4")" "-" "Stripe's events before that day don't send it either"
started "$k4"; rolled evt_r4b E4
eq "$(sends "$r4")|$(open_paid "$r4")" "cancel=true|0:0" "the paid period starts: now it ends the plan with the period paid for, so it is sent and the alert closed"

# ---- 5b. a cancelling never ends a plan before the period paid for does --------------------------------------------
endsat() { q "select b.cancel_at = r.period_end from public.businesses b join public.renewal_checkouts r on r.business_id = b.id where r.id = '$1'"; }
wait_pay() { local b; b=$(rbiz "$1" "$2"); echo "$b $(rstart "$b" nova monthly "key-scs-$2-1" $((NOVA + OTHER)))"; }   # the same plan again, not paid yet
paynow() { rpay "$1" "$2" "$3" $((NOVA + OTHER)) > /dev/null; }
read -r p1 j1 <<< "$(wait_pay "Paid Ahead" P1)"; paynow "$p1" P1 "$j1"; cancel "$p1"
eq "$(sends "$p1")|$(open_paid "$p1")|$(endsat "$j1")" "-|1:1|t" "the next period is paid, no plan switch: the cancelling is held, not sent for the period running now"
keep "$p1"; eq "$(sends "$p1")|$(open_paid "$p1")" "cancel=false|0:0" "kept meanwhile: the alert is closed and Stripe is told to go on"
capdone "$p1" P1 false > /dev/null; cancel "$p1"; rolled evt_p1a P1; started "$j1"; rolled evt_p1b P1
eq "$(sends "$p1")|$(open_paid "$p1")" "cancel=true|0:0" "cancelled again: sent when the paid period starts"
# cancelled first, then the checkout still open is paid
read -r p2 j2 <<< "$(wait_pay "Cancelled Then Paid" P2)"; cancel "$p2"; capdone "$p2" P2 true > /dev/null; paynow "$p2" P2 "$j2"
eq "$(sends "$p2")|$(endsat "$j2")|$(open_paid "$p2")" "cancel=false|t|1:1" "Stripe had the cancelling when the next period was paid: it is taken back there, and our own end moves to the end of what is paid"
capdone "$p2" P2 false > /dev/null; eq "$(sends "$p2")" "-" "then it waits"
started "$j2"; rolled evt_p2 P2; eq "$(sends "$p2")|$(open_paid "$p2")" "cancel=true|0:0" "and is sent again when the paid period starts"
read -r p3 j3 <<< "$(wait_pay "Cancel Queued Then Paid" P3)"; cancel "$p3"; paynow "$p3" P3 "$j3"
eq "$(sends "$p3")|$(open_paid "$p3")" "-|1:1" "paid while the cancelling was still queued: it isn't sent"
read -r p4 j4 <<< "$(wait_pay "Cancel Sending Then Paid" P4)"; cancel "$p4"; o4=$(taking "$p4" cancel); paynow "$p4" P4 "$j4"; eq "$(sends "$p4")" "-" "paid while it was being sent: its answer is waited for"
q "select public.zella_billing_outbox_result('$o4', true, 'sub_P4', '{\"id\":\"sub_P4\",\"livemode\":false,\"cancel_at_period_end\":true}', null, false, false, 1)" > /dev/null
eq "$(sends "$p4")" "cancel=false" "Stripe took it: taken back"
read -r p5 j5 <<< "$(wait_pay "Cancelled At Stripe" P5)"; paynow "$p5" P5 "$j5"; cancel "$p5"; rolled evt_p5 P5 true
eq "$(sends "$p5")" "cancel=false" "Stripe shows it would end before the paid period (a lost answer, or by hand): taken back"
read -r pa ja <<< "$(wait_pay "Cancel Unclear Then Paid" PA)"; cancel "$pa"; unknown "$pa" cancel > /dev/null; paynow "$pa" PA "$ja"; eq "$(sends "$pa")" "-" "no clear answer to the cancelling, then paid: nothing on a guess"
rolled evt_pa1 PA true; eq "$(sends "$pa")" "cancel=false" "Stripe's event shows it was done: taken back"
refused "$pa" cancel > /dev/null; rolled evt_pa2 PA true; rolled evt_pa3 PA true
eq "$(sends "$pa")|$(count "$pa" cancel "body ->> 'cancel_at_period_end' = 'false'")" "-|1" "Stripe refuses that: a person has its alert, it is never sent again and again"
# the "Continue my plan" link in the email sent when it was cancelled: signed for that cancellation's date
link() { q "select public.zella_continue_plan_link('$1', '$2', $3, null) ->> 'status'"; }
asked() { q "update public.businesses set cancel_at = (select current_period_end from public.subscriptions where business_id = '$1'), cancel_requested_at = clock_timestamp(), cancellation_reason = 'test' where id = '$1'" > /dev/null; q "select cancel_at from public.businesses where id = '$1'"; }
read -r pl jl <<< "$(wait_pay "Link After Paying" PL)"; d1=$(asked "$pl"); keep "$pl"; q "update public.businesses set cancel_requested_at = null where id = '$pl'" > /dev/null
q "update public.subscriptions set current_period_end = current_period_end - interval '1 hour' where business_id = '$pl'" > /dev/null   # the second cancelling has a date of its own
d2=$(asked "$pl"); paynow "$pl" PL "$jl"; now2=$(q "select cancel_at from public.businesses where id = '$pl'")
eq "$(q "select '$now2'::timestamptz > '$d2'::timestamptz")|$(link "$pl" "$d2" false)" "t|scheduled" "paid after cancelling: the link already sent still opens the same cancellation"
eq "$(q "select (public.zella_continue_plan_link('$pl', '$d2', false, null) ->> 'cancelAt')::timestamptz = '$now2'::timestamptz")" t "and shows the new end"
eq "$(link "$pl" "$d1" true)|$(link "$pl" "$(q "select '$d2'::timestamptz + interval '1 minute'")" true)|$(endsat "$jl")" "outdated|outdated|t" "a link of an earlier cancellation, or of a date that never was, still changes nothing"
eq "$(link "$pl" "$d2" true)|$(q "select cancel_at is null from public.businesses where id = '$pl'")|$(q "select count(*) from public.audit_logs where business_id = '$pl' and action = 'business.continued_by_owner'")" "continued|t|1" "it keeps the plan, recorded once"
eq "$(link "$pl" "$d2" true)" already_continued "used: a second time does nothing"
d3=$(asked "$pl"); eq "$(link "$pl" "$d2" false)|$(link "$pl" "$d2" true)|$(link "$pl" "$d3" false)" "outdated|outdated|scheduled" "cancelled again later: the old link doesn't work for it, its own does"
q "update public.businesses set cancel_requested_at = null where id = '$pl'" > /dev/null; eq "$(link "$pl" "$d2" true)" outdated "nor when nothing says which cancellation it is"
read -r pm jm <<< "$(wait_pay "Link Expired" PM)"; d4=$(asked "$pm"); paynow "$pm" PM "$jm"
q "update public.businesses set cancel_at = now() - interval '1 minute' where id = '$pm'" > /dev/null
eq "$(link "$pm" "$d4" true)|$(q "select cancel_at is not null from public.businesses where id = '$pm'")" "ended|t" "after the end has passed the link changes nothing"
# paid after Stripe's own renewal day: Stripe's period ends before the paid one, and no date here is safe
read -r p6 j6 <<< "$(wait_pay "Paid Late" P6)"; paynow "$p6" P6 "$j6"; q "update public.renewal_checkouts set period_start = paid_at where id = '$j6'" > /dev/null; cancel "$p6"; rolled evt_p6a P6
eq "$(sends "$p6")|$(open_paid "$p6" | cut -d: -f1)" "-|1" "paid late: Stripe's period ends before the paid one, so a person decides"
eq "$(q "select severity || ':' || (detail like '%by hand%') from public.platform_alerts where business_id = '$p6' and kind = 'cancel_after_paid_renewal'")" "urgent:true" "urgent, and it says what to do"
rolled evt_p6b P6 true; eq "$(sends "$p6")|$(open_paid "$p6")" "-|0:0" "the person ends it in Stripe: nothing is sent over it, the alert is closed"
# the switch to a yearly plan failed: Stripe still bills by the month
read -r p7 k7y <<< "$(rw "Yearly Failed" P7)"; q "update public.renewal_checkouts set billing_interval = 'yearly', period_end = period_start + interval '1 year' where id = '$k7y'" > /dev/null
refused "$p7" renewal_schedule > /dev/null; cancel "$p7"; started "$k7y"; rolled evt_p7 P7
eq "$(rc "$k7y" change_status)|$(sends "$p7")|$(open_paid "$p7" | cut -d: -f1)" "failed|-|1" "a year is paid but Stripe still bills by the month: not sent even when it starts, a person decides"
# no clear answer to the switch
read -r p8 k8 <<< "$(rw "Switch Unclear" P8)"; unknown "$p8" renewal_schedule > /dev/null; cancel "$p8"; started "$k8"; rolled evt_p8 P8
eq "$(rc "$k8" change_status)|$(sends "$p8")|$(open_paid "$p8" | cut -d: -f1)" "pending|-|1" "no clear answer to the switch: held before and after the paid period starts"
keep "$p8"; eq "$(open_paid "$p8")" "0:0" "keeping the plan closes it"
# an upgrade paid now, its switch still on its way: Stripe is still on the old period
read -r p9 k9 <<< "$(rw "Upgrade Pending" P9)"; q "update public.renewal_checkouts set change_when = 'now', period_start = paid_at where id = '$k9'" > /dev/null; cancel "$p9"
eq "$(sends "$p9")|$(open_paid "$p9" | cut -d: -f1)" "-|1" "a new period paid from today, the switch not done: held"
q "update public.renewal_checkouts set change_status = 'done' where id = '$k9'" > /dev/null; rolled evt_p9 P9
eq "$(sends "$p9")|$(open_paid "$p9")" "cancel=true|0:0" "the switch is done, Stripe's period is the paid one: sent"

# ---- 6. a cancelling plan can't be switched -----------------------------------------------------------------------
eq "$(begin_change_e "$b0" core)" "" "a plan that is kept can be switched"
read -r s1 vs1 <<< "$(opc_biz "Switch While Cancelling" G1)"; cancel "$s1"; capdone "$s1" G1 true > /dev/null
eq "$(begin_change_e "$s1" core)" PLAN_CANCELLING "a switch while the plan is cancelling is refused (its schedule would quietly take the cancelling off at Stripe)"
eq "$(begin_change_e "$s1" apex)" PLAN_CANCELLING "a bigger plan too"
t1=$(zf_business "Trial Cancel"); tp=$(zf_plan "$t1" 19900 0 monthly true); zf_active "$t1" "$tp" 19900 T1
q "update public.subscriptions set status = 'trial' where business_id = '$t1'" > /dev/null; cancel "$t1"
eq "$(q "select method || ' ' || path from public.billing_outbox where business_id = '$t1' and kind = 'cancel'")" "DELETE /v1/subscriptions/sub_T1" "a trial is still cancelled at once"

echo "$fails failed"; [ "$fails" = 0 ]
