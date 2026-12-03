#!/usr/bin/env bash
# Cancel an approved order that was never claimed (owner decision, 3 Dec 2026; PR #169 review),
# sql/zella_number_order_cancel_approved.sql. If ordering is switched off after an approval, the claim stops before any
# provider is called and the order stays approved: zella_number_order_cancel only handles requested orders. Now any
# Zella Voice owner can cancel an approved, unclaimed order with a reason of 10 to 300 characters, audited as
# telephony.number_order_approved_cancelled. It is refused once the order was claimed (placing) or sent (completed,
# failed, needs_check), and the claim after a cancel is refused, so nothing reaches a provider.
# Checks: before (no way out but ordering on and the approver); applies, twice; who may (any Zella Voice owner, not
# the approver only; not operations with telephony.manage, not a business's owner, not a signed in or signed out
# session); the reason; only approved orders; claimed or sent refused; the claim after a cancel refused; the number is
# free for a new order; audit; rollback twice keeps every row; drift refused.
# Isolated server only (tests/lib/build_live.sh); never production (QA-1). No provider is called. Fake data (SEC-4).
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-${ZT_DB:-zella_cancel_approved}}
"$REPO/tests/lib/build_live.sh" "$DB" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
q() { "${P[@]}" -c "$1"; }
srv() { "${P[@]}" -c "set role service_role" -c "$1" 2>&1 | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep . | head -1; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_number_order_cancel_approved.sql"; RB="$REPO/sql/rollback/zella_number_order_cancel_approved_rollback.sql"
U=ca000000-0000-0000-0000-00000000000
. "$REPO/tests/lib/admin_as.sh"
FN='zella_number_order_cancel_approved(uuid,uuid,text)'
fn() { q "select count(*) from pg_proc where oid = to_regprocedure('public.$FN')"; }
# people: 1 operations (telephony.manage), 2 the approving owner, 3 a second Zella Voice owner, 4 business A's owner
OPS=${U}1; OWN=${U}2; OWN2=${U}3; MEM=${U}4; BA=ca000000-0000-0000-0000-0000000000b1
q "insert into auth.users (id, email, invited_at) values ('$OPS', 'ops@ca.test', now()), ('$OWN', 'owner@ca.test', now()), ('$OWN2', 'owner2@ca.test', now()), ('$MEM', 'member@ca.test', now());
   insert into public.platform_admins (user_id, role) values ('$OPS', 'platform_operations'), ('$OWN', 'zella_owner'), ('$OWN2', 'zella_owner');
   delete from public.platform_role_permissions where role = 'platform_operations';
   insert into public.platform_role_permissions (role, permission) values ('platform_operations', 'telephony.manage'), ('platform_operations', 'businesses.view');
   insert into public.businesses (id, name) values ('$BA', 'Cancel Alpha');
   insert into public.business_members (business_id, user_id, role, status) values ('$BA', '$MEM', 'owner', 'active');
   update public.platform_settings set value = 'true' where key = 'number_orders_enabled'" > /dev/null
approved() { # e164 -> id of an order the owner approved
  local id; id=$(srv "select public.zella_number_order_request('$OPS', 'purchase', '$1', '$BA', null, 'Second line for the front desk', '$(printf 'cb000000-0000-0000-0000-%012d' "${1//[^0-9]/}")') ->> 'id'")
  srv "select public.zella_number_order_decide('$OWN', '$id', true, 'Approved for the test')" > /dev/null; echo "$id"; }
st() { q "select status from public.number_orders where id = '$1'"; }
cancel() { srv "select public.zella_number_order_cancel_approved('$1', '$2', '${3:-Ordering was switched off after approval}') ->> 'status'"; }
REASON='Ordering was switched off after approval'

A=$(approved +15550108001)
# the gap: the existing cancel handles requested orders only
[ "$(srv "select public.zella_number_order_cancel('$OWN2', '$A', 'Cancel it')")" = NOT_PENDING ] && [ "$(fn)" = 0 ] \
  && ok "before: an approved order can't be canceled (only a claim moves it)" || bad "before"

"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fn)" = 1 ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
M1=$(q "select md5(pg_get_functiondef('public.$FN'::regprocedure))")
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(q "select md5(pg_get_functiondef('public.$FN'::regprocedure))")" = "$M1" ] && ok "applies again (idempotent)" || bad "second apply"

# who may (wrong roles and other callers)
[ "$(cancel "$OPS" "$A")" = OWNER_REQUIRED ] && ok "operations with telephony.manage can't (a Zella Voice owner only)" || bad "ops cancelled"
[ "$(cancel "$MEM" "$A")" = OWNER_REQUIRED ] && ok "a business's own owner can't (no platform role)" || bad "member cancelled"
[[ "$(as 2 "select public.zella_number_order_cancel_approved('$OWN', '$A', '$REASON')")" == permission* ]] && ok "a signed in session can't run it, even an owner's (server only)" || bad "session ran it"
[[ "$(anon "select public.zella_number_order_cancel_approved('$OWN', '$A', '$REASON')")" == *"permission denied"* ]] && ok "signed out callers can't run it" || bad "anon ran it"
[ "$(cancel "$OWN2" "$A" "too short")" = REASON_LENGTH ] && ok "a reason under 10 characters is refused" || bad "short reason"
[ "$(cancel "$OWN2" "$A" "$(printf 'x%.0s' $(seq 301))")" = REASON_LENGTH ] && ok "a reason over 300 characters is refused" || bad "long reason"
[ "$(cancel "$OWN2" ca000000-0000-0000-0000-0000000000ff)" = NOT_FOUND ] && ok "an unknown order is NOT_FOUND" || bad "unknown"
[ "$(st "$A")" = approved ] && [ "$(q "select count(*) from public.audit_logs where action = 'telephony.number_order_approved_cancelled'")" = 0 ] \
  && ok "nothing refused changed or was recorded" || bad "refusal side effects"

# a second owner (not the approver) cancels it
[ "$(cancel "$OWN2" "$A")" = cancelled ] && [ "$(st "$A")" = cancelled ] && ok "any Zella Voice owner cancels an approved, unclaimed order" || bad "cancel"
[ "$(q "select count(*) from public.audit_logs where action = 'telephony.number_order_approved_cancelled' and entity_id = '$A' and user_id = '$OWN2' and business_id = '$BA'
       and old_data ->> 'status' = 'approved' and old_data ->> 'decided_by' = '$OWN' and new_data ->> 'status' = 'cancelled' and new_data ->> 'reason' = '$REASON'")" = 1 ] \
  && ok "it is audited once, with the approval it undid and the reason" || bad "audit"
[ "$(srv "select public.zella_number_order_claim('$OWN', '$A')")" = NOT_APPROVED ] && ok "the approver's claim afterwards is refused: nothing reaches a provider" || bad "claim after cancel"
[ "$(cancel "$OWN2" "$A")" = NOT_APPROVED ] && ok "canceling again is refused" || bad "twice"
NEWID=$(srv "select public.zella_number_order_request('$OPS', 'purchase', '+15550108001', '$BA', null, 'Asked again', 'cb000000-0000-0000-0000-000000000099') ->> 'id'")
[[ "$NEWID" =~ ^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$ ]] && [ "$(st "$NEWID")" = requested ] \
  && [ "$(q "select count(*) from public.number_orders where e164 = '+15550108001' and status in ('requested', 'approved', 'placing', 'needs_check')")" = 1 ] \
  && ok "the number is free for a new request (a new requested order, the only open one)" || bad "still open: $NEWID"

# claimed or sent: refused
B=$(approved +15550108002); srv "select public.zella_number_order_claim('$OWN', '$B')" > /dev/null
[ "$(cancel "$OWN2" "$B")" = ORDER_CLAIMED ] && [ "$(st "$B")" = placing ] && ok "a claimed order (being placed) is refused" || bad "placing: $(st "$B")"
n=3
for out in completed failed needs_check; do
  n=$((n + 1)); C=$(approved "+155501081$(printf '%02d' $n)"); srv "select public.zella_number_order_claim('$OWN', '$C')" > /dev/null
  srv "select public.zella_number_order_finish('$OWN', '$C', '$out', null, null, null, null)" > /dev/null
  [ "$(cancel "$OWN2" "$C")" = ORDER_CLAIMED ] && [ "$(st "$C")" = "$out" ] && ok "a sent order ($out) is refused" || bad "$out: $(st "$C")"
done
R=$(srv "select public.zella_number_order_request('$OPS', 'purchase', '+15550108009', '$BA', null, 'Waiting', 'cb000000-0000-0000-0000-000000000098') ->> 'id'")
[ "$(cancel "$OWN2" "$R")" = NOT_APPROVED ] && ok "a requested order uses the ordinary cancel (NOT_APPROVED here)" || bad "requested"

# rollback, twice
ROWS=$(q "select count(*) || '/' || count(*) filter (where status = 'cancelled') from public.number_orders")
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fn)" = 0 ] && ok "rollback removes the function" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fn)" = 0 ] && ok "rollback runs twice" || bad "second rollback"
[ "$(q "select count(*) || '/' || count(*) filter (where status = 'cancelled') from public.number_orders")" = "$ROWS" ] \
  && [ "$(q "select count(*) from public.audit_logs where action = 'telephony.number_order_approved_cancelled'")" = 1 ] && ok "rollback keeps every order and audit row" || bad "rollback rows"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(q "select md5(pg_get_functiondef('public.$FN'::regprocedure))")" = "$M1" ] && ok "applies again after the rollback" || bad "re-apply"
q "do \$\$ begin execute replace(pg_get_functiondef('public.$FN'::regprocedure), 'begin', 'begin  '); end \$\$" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "a changed function stops the migration" || bad "migration drift"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && ok "a changed function stops the rollback" || bad "rollback drift"
echo "$fails failed"; [ "$fails" = 0 ]
