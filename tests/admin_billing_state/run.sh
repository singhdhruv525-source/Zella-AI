#!/usr/bin/env bash
# Plan and billing state from the admin's business page (sql/zella_admin_billing_state.sql; run a business audit §2 #14,
# owner controls review B1).
#   zella_admin_billing_state         plan, status, period, renewal, grace end and what happens next, from stored data
#   zella_admin_plan_change_request   the existing zella_admin_plan_change_start behind its switch: a dry run is recorded
#                                     while payments are off (ARC-8); with a key, a retry gives the first answer
# No Stripe call: payments_live is switched on only inside this isolated copy, where the change only queues an outbox
# row that nothing sends. Isolated server only (tests/lib/build_live.sh); never production (QA-1). Fake data (SEC-4).
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zella_mgbe_billing}
"$REPO/tests/lib/build_live.sh" "$DB" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
q() { "${P[@]}" -c "$1"; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_admin_billing_state.sql"; RB="$REPO/sql/rollback/zella_admin_billing_state_rollback.sql"
U=ca000000-0000-0000-0000-00000000000
. "$REPO/tests/lib/admin_as.sh"
fns() { q "select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('zella_admin_billing_state','zella_admin_plan_change_request')"; }
START_MD5=$(q "select md5(pg_get_functiondef('public.zella_admin_plan_change_start(uuid,uuid,text)'::regprocedure))")

# people: 1 a Zella Voice owner, 2 finance with billing.view only, 3 S's owner (a member), 4 support with businesses.view
q "insert into auth.users (id, email, invited_at) select id::uuid, email, now() from (values ('${U}1','owner@billing.test'), ('${U}2','finance@billing.test'),
   ('${U}3','member@billing.test'), ('${U}4','support@billing.test')) v(id, email)" > /dev/null
q "insert into public.platform_admins (user_id, role) values ('${U}1','zella_owner'), ('${U}2','billing_admin'), ('${U}4','support_admin')" > /dev/null
q "delete from public.platform_role_permissions where role in ('billing_admin','support_admin');
   insert into public.platform_role_permissions (role, permission) values ('billing_admin','billing.view'), ('support_admin','businesses.view')" > /dev/null
biz() { q "insert into public.businesses (name) values ('$1') returning id" | head -1; }
plan() { q "insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, minutes, texts, emails, team_seats, phone_numbers, locations, languages, effective_from, idempotency_key, values_hash)
            values ('$1', $2, 'base', 'monthly', $3, 500, 200, 200, 3, 1, 1, array['en'], now() - interval '${4:-40 days}', 'plan-key-$2-' || substr(md5(random()::text),1,8), md5(random()::text)) returning id" | head -1; }
BS=$(biz 'Stripe Active'); BD=$(biz 'Stripe Past Due'); BM=$(biz 'Manual Past Due'); BN=$(biz 'Nothing Yet')
q "insert into public.business_members (business_id, user_id, role, status) values ('$BS','${U}3','owner','active')" > /dev/null
S1=$(plan $BS 1 29900); S2=$(plan $BS 2 59900 '1 minute'); D1=$(plan $BD 1 29900); M1=$(plan $BM 1 19900); OTHER=$(plan $BD 2 49900)
q "select public.zella_stripe_link_add('cus_T1', 'customer', '$BS', false); select public.zella_stripe_link_add('prod_T1', 'product', '$BS', false);
   select public.zella_stripe_link_add('price_T1', 'price', '$BS', false, 'plan_price', '$S1', 29900);
   insert into public.subscriptions (business_id, status, billing_interval, provider, external_subscription_id, current_period_start, current_period_end, metadata)
   values ('$BS', 'active', 'monthly', 'stripe', 'sub_T1', now() - interval '10 days', now() + interval '20 days', '{\"stripe_item\":\"si_T1\",\"stripe_price\":\"price_T1\"}');
   insert into public.subscriptions (business_id, status, billing_interval, provider, external_subscription_id, current_period_start, current_period_end, past_due_since)
   values ('$BD', 'past_due', 'monthly', 'stripe', 'sub_T2', now() - interval '31 days', now() - interval '1 day', now() - interval '2 days');
   insert into public.subscriptions (business_id, status, billing_interval, provider, current_period_start, current_period_end, past_due_since)
   values ('$BM', 'past_due', 'monthly', 'manual', now() - interval '33 days', now() - interval '3 days', now() - interval '3 days')" > /dev/null

"${P[@]}" -f "$REPO/sql/zella_billing_read_only.sql" > /dev/null 2>&1 || { echo "FAIL needs zella_billing_read_only"; exit 1; }
[ "$(fns)" = 0 ] && ok "before: no billing state read and no edge path to a plan change (the gap)" || bad "before: $(fns)"
[ "$(as 1 "select public.zella_admin_plan_change_start('$BS', '$S2', 'More minutes needed')")" = PAYMENTS_NOT_LIVE ] && [ "$(q "select count(*) from public.audit_logs where action like 'billing.plan_change%'")" = 0 ] && ok "before: with payments off the change is refused and nothing records the attempt" || bad "before start"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fns)" = 2 ] && ok "applies (two functions)" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fns)" = 2 ] && ok "applies again (idempotent)" || bad "second apply"
[ "$(q "select md5(pg_get_functiondef('public.zella_admin_plan_change_start(uuid,uuid,text)'::regprocedure))")" = "$START_MD5" ] && ok "zella_admin_plan_change_start is unchanged" || bad "start changed"

# ---- state
st() { as "${2:-2}" "select public.zella_admin_billing_state('$1')::text" "${3:-aal2}"; }
S=$(st $BS)
[ "$(echo "$S" | jq -r .subscription.status)" = active ] && [ "$(echo "$S" | jq -r .plan.version)" = 1 ] && [ "$(echo "$S" | jq -r .plan.price_cents)" = 29900 ] && [ "$(echo "$S" | jq -r .latest_saved_version)" = 2 ] \
  && ok "S: active, the plan in effect (version 1, 29,900 cents) and the latest saved version (2)" || bad "S: $S"
# owner decision 4 Dec 2026: a draft version (effective_from infinity, made through Stripe and waiting for Change plan)
# is never the "saved for later" version
q "insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, minutes, texts, emails, team_seats, phone_numbers, locations, languages, effective_from, idempotency_key, values_hash)
   values ('$BS', 3, 'base', 'monthly', 79900, 900, 200, 200, 3, 1, 1, array['en'], 'infinity', 'draft-key-3', md5('draft'))" > /dev/null
[ "$(st $BS | jq -r .latest_saved_version)" = 2 ] && ok "S: a waiting draft (version 3) isn't the latest saved version" || bad "draft counted: $(st $BS | jq -r .latest_saved_version)"
[ "$(echo "$S" | jq -r '.next[0].step')" = renews ] && [ "$(echo "$S" | jq -r '.next[0].at')" = "$(echo "$S" | jq -r .subscription.current_period_end)" ] && ok "S: next, it renews at the period end" || bad "S next"
[ "$(echo "$S" | jq -r .payments_live)" = false ] && [ "$(echo "$S" | jq -r .policy.kind)" = stripe ] && ok "S: payments are off, the Stripe policy applies" || bad "S policy"
! echo "$S" | grep -qE 'si_|price_T|cus_|sub_T|metadata' && ok "no Stripe ids, item or card data in the answer (NN-9)" || bad "leaks: $S"
D=$(st $BD)
[ "$(echo "$D" | jq -r '[.next[].step] | join(",")')" = "read_only,paused_nonpayment,person_decides" ] && ok "D (Stripe, 2 days past due): read only, then paused, then a person decides" || bad "D next: $D"
[ "$(q "select ('$(echo "$D" | jq -r '.next[0].at')'::timestamptz - '$(echo "$D" | jq -r .subscription.past_due_since)'::timestamptz) = interval '3 days'")" = t ] && ok "D: read only 3 days after past due (billing_rules default)" || bad "D read only day"
[ "$(q "select ('$(echo "$D" | jq -r '.next[1].at')'::timestamptz - '$(echo "$D" | jq -r .subscription.past_due_since)'::timestamptz) = interval '5 days'")" = t ] && ok "D: the pause is 5 days after past due (billing_rules default)" || bad "D pause day"
[ "$(echo "$D" | jq -r '.grace_ends_at')" = "$(echo "$D" | jq -r '.next[0].at')" ] && [ "$(echo "$D" | jq -r '.grace_end_source')" = computed ] && ok "D: grace ends when it becomes read only, computed" || bad "D grace"
[ "$(echo "$D" | jq -r '.next[0].automatic')/$(echo "$D" | jq -r '.next[1].automatic')" = true/false ] && ok "D: read only follows from billing data; the pause isn't automatic while payments are off" || bad "D automatic"
[ "$(echo "$D" | jq -r '.read_only.active')" = false ] && ok "D: not read only yet" || bad "D active"
M=$(st $BM)
[ "$(echo "$M" | jq -r '[.next[].step] | join(",")')" = "read_only,person_decides" ] && [ "$(echo "$M" | jq -r .policy.kind)" = manual ] && ok "M (manual, past due): read only, then a person decides (auto suspend off)" || bad "M next: $M"
[ "$(q "select ('$(echo "$M" | jq -r '.next[0].at')'::timestamptz - '$(echo "$M" | jq -r .subscription.past_due_since)'::timestamptz) = interval '7 days'")" = t ] && ok "M: read only at payment_grace_days (7)" || bad "M read only day"
[ "$(q "select ('$(echo "$M" | jq -r '.next[1].at')'::timestamptz - '$(echo "$M" | jq -r .subscription.past_due_since)'::timestamptz) = interval '14 days'")" = t ] && ok "M: suspension day is 14 days after past due (payment_suspend_after_days default)" || bad "M suspend day"
[ "$(echo "$M" | jq -r '.read_only_stage')" = true ] && ok "the read only stage exists (BIL-6)" || bad "read only stage"
q "update public.subscriptions set past_due_since = now() - interval '4 days' where business_id = '$BD'" > /dev/null
D=$(st $BD)
[ "$(echo "$D" | jq -r '.read_only.active')" = true ] && [ "$(echo "$D" | jq -r '[.next[].step] | join(",")')" = "paused_nonpayment,person_decides" ] && ok "D at 4 days: read only now, said as current, not as next" || bad "D active: $D"
# a grace end recorded on the subscription never moves grace_ends_at away from the read only date in the same answer
q "update public.subscriptions set grace_period_end_at = now() + interval '20 days' where business_id = '$BD'" > /dev/null
D=$(st $BD)
[ "$(echo "$D" | jq -r '.grace_ends_at')" = "$(echo "$D" | jq -r '.read_only.since')" ] && [ "$(echo "$D" | jq -r '.grace_end_source')" = computed ] \
  && [ "$(q "select '$(echo "$D" | jq -r .subscription.grace_period_end_at)'::timestamptz > now() + interval '19 days'")" = t ] \
  && ok "D with a recorded grace end: grace_ends_at is still the read only date; the recorded one stays on the subscription" || bad "D recorded grace: $(echo "$D" | jq -c '{grace_ends_at, grace_end_source, read_only}')"
q "update public.subscriptions set past_due_since = now() - interval '2 days', grace_period_end_at = null where business_id = '$BD'" > /dev/null
N=$(st $BN)
[ "$(echo "$N" | jq -r .subscription)" = null ] && [ "$(echo "$N" | jq -r .plan)" = null ] && [ "$(echo "$N" | jq -r '.next | length')" = 0 ] && ok "N: no plan and no subscription, said as nothing" || bad "N: $N"
[ "$(st $BS 4)" = NOT_ALLOWED ] && ok "businesses.view without billing.view can't read billing" || bad "support read"
[ "$(st $BS 3)" = NOT_ALLOWED ] && ok "the business's owner can't use the admin read" || bad "member read"
[ "$(st $BS 2 aal1)" = MFA_REQUIRED ] && ok "the read needs two step sign in" || bad "read aal1"
[ "$(st ca000000-0000-0000-0000-0000000000ff)" = NOT_FOUND ] && ok "an unknown business is not found" || bad "unknown"
[[ "$(anon "select public.zella_admin_billing_state('$BS')")" == *"permission denied"* ]] && ok "signed out callers can't read it" || bad "anon"

# ---- plan change: req <user> <business> <plan> <key> [reason] [aal]
K1=da000000-0000-0000-0000-000000000001; K2=da000000-0000-0000-0000-000000000002; K3=da000000-0000-0000-0000-000000000003
req() { as "$1" "select public.zella_admin_plan_change_request('$2', '$3', '${5:-More minutes needed}', '$4')::text" "${6:-aal2}"; }
[ "$(req 2 $BS $S2 $K1)" = NOT_ALLOWED ] && ok "billing.view can't change a plan" || bad "view changed"
[ "$(req 3 $BS $S2 $K1)" = NOT_ALLOWED ] && ok "the business's owner can't use it" || bad "member changed"
[ "$(req 1 $BS $S2 $K1 'More minutes needed' aal1)" = MFA_REQUIRED ] && ok "a plan change needs two step sign in" || bad "change aal1"
[ "$(req 1 $BS $S2 $K1 no)" = REASON_REQUIRED ] && ok "a reason is required" || bad "reason"
[ "$(as 1 "select public.zella_admin_plan_change_request('$BS', '$S2', 'More minutes needed', null)")" = KEY_REQUIRED ] && ok "an idempotency key is required" || bad "key"
[ "$(req 1 $BS $OTHER $K1)" = NOT_FOUND ] && ok "another business's plan version is not found (cross-business)" || bad "cross plan"
R=$(req 1 $BS $S2 $K1)
[ "$(echo "$R" | jq -r .status)" = dry_run ] && [ "$(echo "$R" | jq -r .payments_live)" = false ] && [ "$(echo "$R" | jq -r .change_id)" = null ] && ok "payments off: a dry run, no change" || bad "dry run: $R"
[ "$(q "select count(*) from public.billing_plan_changes")/$(q "select count(*) from public.billing_outbox")" = 0/0 ] && ok "the dry run queues nothing for Stripe" || bad "dry run queued"
[ "$(q "select count(*) from public.audit_logs where action = 'billing.plan_change_dry_run' and entity_id = '$K1' and business_id = '$BS' and user_id = '${U}1'
       and new_data ->> 'to_version' = '2' and new_data ->> 'reason' = 'More minutes needed'")" = 1 ] && ok "the dry run is recorded with the version and the reason (ARC-8)" || bad "dry run audit"
[ "$(echo "$(req 1 $BS $S2 $K1)" | jq -r .repeated)" = true ] && [ "$(q "select count(*) from public.audit_logs where action = 'billing.plan_change_dry_run'")" = 1 ] && ok "the same key gives the first answer, recorded once" || bad "dry run repeat"
[ "$(req 1 $BS $S1 $K1)" = KEY_REUSED ] && ok "the same key for another version is refused" || bad "key reused"
# switched on, in this isolated copy only
q "update public.platform_settings set value = 'true' where key = 'payments_live'" > /dev/null
L=$(req 1 $BS $S2 $K2)
CID=$(echo "$L" | jq -r .change_id)
[ "$(echo "$L" | jq -r .status)" = started ] && [ "$(echo "$L" | jq -r .direction)" = up ] && [[ "$CID" =~ ^[0-9a-f-]{36}$ ]] && ok "payments on: zella_admin_plan_change_start runs (an upgrade)" || bad "live: $L"
[ "$(q "select idempotency_key || ' ' || status from public.billing_outbox where local_id = '$CID'")" = "price:$S2 pending" ] && ok "it only queues the new Price for the worker (nothing sent here)" || bad "outbox"
[ "$(q "select count(*) from public.audit_logs where action = 'billing.plan_change_started' and entity_id = '$CID'")" = 1 ] && [ "$(q "select count(*) from public.audit_logs where action = 'billing.plan_change_requested' and entity_id = '$K2' and new_data ->> 'change_id' = '$CID'")" = 1 ] \
  && ok "audited by the start, and the request is kept with its key" || bad "live audit"
[ "$(echo "$(req 1 $BS $S2 $K2)" | jq -r '.change_id + " " + (.repeated|tostring)')" = "$CID true" ] && [ "$(q "select count(*) from public.billing_plan_changes")" = 1 ] && ok "a retry with the key gives the same change, no second one" || bad "live repeat"
[ "$(req 1 $BD $D1 $K3)" = NO_ACTIVE_SUBSCRIPTION ] && ok "the start's own refusals come through (past due business)" || bad "start refusal"
q "update public.platform_settings set value = 'false' where key = 'payments_live'" > /dev/null
[ "$(echo "$(st $BS)" | jq -r '.plan_change.status + " " + .plan_change.direction + " " + (.plan_change.to_version|tostring)')" = "preparing up 2" ] && ok "the state shows the open change" || bad "state change: $(st $BS)"

# rollback
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fns)" = 0 ] && ok "rollback drops the two functions" || bad "rollback: $(fns) $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
[ "$(q "select count(*) from public.billing_plan_changes")/$(q "select count(*) from public.audit_logs where action like 'billing.plan_change_%'")" = 1/3 ] && ok "rollback keeps the change and every audit row" || bad "rollback lost rows"
[ "$(q "select md5(pg_get_functiondef('public.zella_admin_plan_change_start(uuid,uuid,text)'::regprocedure))")" = "$START_MD5" ] && ok "zella_admin_plan_change_start is still unchanged" || bad "start changed after rollback"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fns)" = 0 ] && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fns)" = 2 ] && ok "applies again after the rollback" || bad "re-apply"
q "create or replace function public.zella_admin_billing_state(p_business_id uuid) returns jsonb language sql as \$\$ select '{}'::jsonb \$\$" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "a changed function stops the migration" || bad "migration drift"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(fns)" = 2 ] && ok "a changed function stops the rollback, nothing dropped" || bad "rollback drift"

echo "$fails failed"; [ "$fails" = 0 ]
