#!/usr/bin/env bash
# Owner decision A4 (1 Dec 2026), sql/zella_number_order_requests_off.sql: a number request made while ordering is off is
# recorded (the requested row and its audit row), its answer says ordering is off, and the database itself refuses to
# place any order while number_orders_enabled is off (ARC-8). Checks: before, the database would place an order with the
# switch off (the gap); applies, again; request while off; approve is only a decision; claim refused (ORDERS_OFF) with
# nothing changed; claim works once switched on; rollback restores both functions exactly; drift refused.
# Isolated server only (tests/lib/build_live.sh); never production (QA-1). No provider is called. Fake data (SEC-4).
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zella_mgbe_ordersoff}
"$REPO/tests/lib/build_live.sh" "$DB" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
q() { "${P[@]}" -c "$1"; }
srv() { "${P[@]}" -c "set role service_role" -c "$1" 2>&1 | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep . | head -1; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_number_order_requests_off.sql"; RB="$REPO/sql/rollback/zella_number_order_requests_off_rollback.sql"
md() { q "select md5(pg_get_functiondef('public.$1'::regprocedure))"; }
REQ='zella_number_order_request(uuid,text,text,uuid,text,text,uuid)'; CLM='zella_number_order_claim(uuid,uuid)'
R0=$(md "$REQ"); C0=$(md "$CLM")
OPS=cc000000-0000-0000-0000-000000000001; OWN=cc000000-0000-0000-0000-000000000002; BIZ=cc000000-0000-0000-0000-0000000000b1
q "insert into auth.users (id, email, invited_at) values ('$OPS', 'ops@off.test', now()), ('$OWN', 'owner@off.test', now());
   insert into public.platform_admins (user_id, role) values ('$OPS', 'platform_operations'), ('$OWN', 'zella_owner');
   delete from public.platform_role_permissions where role = 'platform_operations';
   insert into public.platform_role_permissions (role, permission) values ('platform_operations', 'telephony.manage');
   insert into public.businesses (id, name) values ('$BIZ', 'Orders Off Business')" > /dev/null
[ "$(q "select value::text from public.platform_settings where key = 'number_orders_enabled'")" = false ] || bad "the switch starts off"
req() { srv "select public.zella_number_order_request('$OPS', 'purchase', '$1', '$BIZ', null, 'Second line for the front desk', '$2')::text"; }

# the gap: with the switch off, the database itself places an approved order
G=$(req +15550109001 cd000000-0000-0000-0000-000000000001 | jq -r .id)
srv "select public.zella_number_order_decide('$OWN', '$G', true, 'Approved for the test')" > /dev/null
[ "$(srv "select public.zella_number_order_claim('$OWN', '$G') ->> 'status'")" = placing ] && ok "before: the database places an order while ordering is off (only the edge refused it)" || bad "before"
srv "select public.zella_number_order_finish('$OWN', '$G', 'failed', null, null, null, 'test only')" > /dev/null

"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
R1=$(md "$REQ"); C1=$(md "$CLM")
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md "$REQ")$(md "$CLM")" = "$R1$C1" ] && ok "applies again (idempotent)" || bad "second apply"

A=$(req +15550109002 cd000000-0000-0000-0000-000000000002)
AID=$(echo "$A" | jq -r .id)
[ "$(echo "$A" | jq -r '.status + " " + (.ordering_enabled|tostring)')" = "requested false" ] && ok "a request while ordering is off is recorded, and says ordering is off" || bad "request off: $A"
[ "$(q "select count(*) from public.audit_logs where action = 'telephony.number_order_requested' and entity_id = '$AID' and user_id = '$OPS'")" = 1 ] && ok "its audit row is written" || bad "request audit"
[ "$(echo "$(req +15550109002 cd000000-0000-0000-0000-000000000002)" | jq -r '(.repeated|tostring) + " " + (.ordering_enabled|tostring)')" = "true false" ] && ok "a retry with the same key gives the same request, saying the same" || bad "repeat"
[ "$(srv "select public.zella_number_order_decide('$OWN', '$AID', true, 'Approved while off') ->> 'status'")" = approved ] && ok "an owner may approve it (a decision only)" || bad "approve"
[ "$(srv "select public.zella_number_order_claim('$OWN', '$AID')")" = ORDERS_OFF ] && ok "placing it is refused while ordering is off (ARC-8, in the database)" || bad "claim off"
[ "$(q "select status from public.number_orders where id = '$AID'")" = approved ] && [ "$(q "select count(*) from public.audit_logs where action = 'telephony.number_order_placing' and entity_id = '$AID'")" = 0 ] && ok "nothing changed or was recorded as placing" || bad "claim side effects"
q "update public.platform_settings set value = 'true' where key = 'number_orders_enabled'" > /dev/null
[ "$(echo "$(req +15550109003 cd000000-0000-0000-0000-000000000003)" | jq -r .ordering_enabled)" = true ] && ok "with ordering on, the answer says so" || bad "request on"
[ "$(srv "select public.zella_number_order_claim('$OWN', '$AID') ->> 'status'")" = placing ] && ok "once switched on, the approver places it as before" || bad "claim on"
q "update public.platform_settings set value = 'false' where key = 'number_orders_enabled'" > /dev/null

"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(md "$REQ")$(md "$CLM")" = "$R0$C0" ] && ok "rollback restores both functions exactly" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
[ "$(q "select count(*) from public.number_orders")" = 3 ] && ok "rollback keeps every order" || bad "rollback rows"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(md "$REQ")$(md "$CLM")" = "$R0$C0" ] && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md "$REQ")$(md "$CLM")" = "$R1$C1" ] && ok "applies again after the rollback" || bad "re-apply"
q "do \$\$ begin execute replace(pg_get_functiondef('public.$CLM'::regprocedure), 'declare o', 'declare  o'); end \$\$" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "a changed function stops the migration" || bad "migration drift"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && ok "a changed function stops the rollback" || bad "rollback drift"
echo "$fails failed"; [ "$fails" = 0 ]
