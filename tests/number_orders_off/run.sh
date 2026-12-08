#!/usr/bin/env bash
# Owner decision A4 (1 Dec 2026; #169 rebuild R1, docs/admin/PR169_REBUILD_PLAN.md), sql/zella_number_order_requests_off.sql:
# a number request made while ordering is off is recorded (the requested row and its audit row), its answer says whether
# ordering is on, and the database itself refuses to place any order while number_orders_enabled is off (ARC-8).
# Checks: before, the database places an order with the switch off (the gap); refuses repeatable read; applies, again;
# a request while off; approving is only a decision; the claim is refused (ORDERS_OFF) with nothing changed; the claim
# works once switched on, for the owner or the partner who approved (D-80); rollback restores both functions exactly;
# drift is refused both ways. Isolated server only (tests/lib/aiphone_fixtures.sh); never production (QA-1). No
# provider is called. Made up data only (SEC-4).
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# Test databases: run-unique names by default, for the database and the template build_live keeps (never the shared
# zlive). The names, the isolation check, the claim held for the whole run, the OIDs and the cleanup are
# tests/lib/name_claim.sh's (#740; this suite's own copy of the claim is gone): a database that already exists is
# refused; a name another run holds is refused; only what this run made is dropped, by its OID; a template passed in
# ZPG_TEMPLATE that already existed is used, never rebuilt or dropped.
ZSFX="$$_$RANDOM"; DB=${DB:-zr169_ordersoff_$ZSFX}
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zr169_ordersoff_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
zella_after_build() { zclaim_record; }   # called by the fixtures right after build_live made the database
zclaim_check   # the claim session still holds the names, right before the fixtures build
. "$REPO/tests/lib/aiphone_fixtures.sh" zella_number_order_approvers
[ -n "$ZCLAIM_DB_OID" ] || { echo "FAIL the database's OID was not recorded; $DB is kept"; exit 1; }
[ "$ZCLAIM_TPL_NEW" = 0 ] || [ -n "$ZCLAIM_TPL_OID" ] || { echo "FAIL the template's OID was not recorded; $ZPG_TEMPLATE is kept (drop it by hand)"; exit 1; }
F="$REPO/sql/zella_number_order_requests_off.sql"; RB="$REPO/sql/rollback/zella_number_order_requests_off_rollback.sql"
md() { q "select md5(pg_get_functiondef('public.$1'::regprocedure))"; }
REQ='zella_number_order_request(uuid,text,text,uuid,text,text,uuid)'; CLM='zella_number_order_claim(uuid,uuid)'
R0=$(md "$REQ"); C0=$(md "$CLM")
key() { cat /proc/sys/kernel/random/uuid; }
req() { srv "select public.zella_number_order_request('${U}3', 'purchase', '$1', '$A', null, 'Second line for the front desk', '$2')::text"; }
switch() { q "update public.platform_settings set value = '$1' where key = 'number_orders_enabled'" > /dev/null; }
[ "$(q "select value::text from public.platform_settings where key = 'number_orders_enabled'")" = false ] && ok "the switch starts off" || bad "switch start"

# the gap: with the switch off, the database itself places an approved order
G=$(req +15125550901 "$(key)" | jq -r .id)
srv "select public.zella_number_order_decide('${U}1', '$G', true, 'Approved for the test')" > /dev/null
[ "$(srv "select public.zella_number_order_claim('${U}1', '$G') ->> 'status'")" = placing ] && ok "before: the database places an order while ordering is off (only the edge refused it)" || bad "before"
srv "select public.zella_number_order_finish('${U}1', '$G', 'failed', null, null, null, 'test only')" > /dev/null

[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(md "$CLM")" = "$C0" ] \
  && ok "refuses to run at repeatable read, changing nothing" || bad "isolation"
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
R1=$(md "$REQ"); C1=$(md "$CLM")
[ "$R1" = 7eeb98fcab1d72c99222738cb3273031 ] && ok "the request is the version sql/zella_business_addons.sql accepts" || bad "request md5 $R1"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md "$REQ")$(md "$CLM")" = "$R1$C1" ] && ok "applies again (idempotent)" || bad "second apply"
[ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_number_order_requests_off'")" = 2 ] && ok "both earlier versions are archived once" || bad "archive"

K=$(key); AN=$(req +15125550902 "$K"); AID=$(echo "$AN" | jq -r .id)
[ "$(echo "$AN" | jq -r '.status + " " + (.ordering_enabled|tostring)')" = "requested false" ] && ok "a request while ordering is off is recorded, and says ordering is off" || bad "request off: $AN"
[ "$(q "select count(*) from public.audit_logs where action = 'telephony.number_order_requested' and entity_id = '$AID' and user_id = '${U}3'")" = 1 ] && ok "its audit row is written" || bad "request audit"
[ "$(req +15125550902 "$K" | jq -r '(.repeated|tostring) + " " + (.ordering_enabled|tostring)')" = "true false" ] && ok "a retry with the same key gives the same request, saying the same" || bad "repeat"
[ "$(srv "select public.zella_number_order_request('${U}5', 'purchase', '+15125550909', '$A', null, 'Read only admin asks', '$(key)')")" = NOT_ALLOWED ] && ok "an admin without telephony.manage still can't ask" || bad "wrong role"
[ "$(srv "select public.zella_number_order_decide('${U}2', '$AID', true, 'Approved while off') ->> 'status'")" = approved ] && ok "the partner may approve it (a decision only)" || bad "approve"
[ "$(srv "select public.zella_number_order_claim('${U}2', '$AID')")" = ORDERS_OFF ] && ok "placing it is refused while ordering is off (ARC-8, in the database)" || bad "claim off"
[ "$(q "select status from public.number_orders where id = '$AID'")" = approved ] && [ "$(q "select count(*) from public.audit_logs where action = 'telephony.number_order_placing' and entity_id = '$AID'")" = 0 ] && ok "nothing changed or was recorded as placing" || bad "claim side effects"
q "delete from public.platform_settings where key = 'number_orders_enabled'" > /dev/null
[ "$(srv "select public.zella_number_order_claim('${U}2', '$AID')")" = ORDERS_OFF ] && ok "a missing switch counts as off (SEC-9)" || bad "claim missing"
q "insert into public.platform_settings (key, value) values ('number_orders_enabled', 'false')" > /dev/null
[ "$(srv "select public.zella_number_order_claim('${U}5', '$AID')")" = OWNER_REQUIRED ] && ok "a non-owner is still refused first" || bad "claim role"
switch true
[ "$(req +15125550903 "$(key)" | jq -r .ordering_enabled)" = true ] && ok "with ordering on, the answer says so" || bad "request on"
[ "$(srv "select public.zella_number_order_claim('${U}1', '$AID')")" = NOT_APPROVED ] && ok "once on, only the approver places it (the owner can't take over the partner's)" || bad "claim other"
[ "$(srv "select public.zella_number_order_claim('${U}2', '$AID') ->> 'status'")" = placing ] && ok "once switched on, the partner who approved places it as before" || bad "claim on"
srv "select public.zella_number_order_finish('${U}2', '$AID', 'failed', null, null, null, 'test only')" > /dev/null
switch false

"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(md "$REQ")$(md "$CLM")" = "$R0$C0" ] && ok "rollback restores both functions exactly" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
[ "$(q "select count(*) from public.number_orders")" = 3 ] && [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_number_order_requests_off'")" = 0 ] && ok "rollback keeps every order and clears its archive rows" || bad "rollback rows"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(md "$REQ")$(md "$CLM")" = "$R0$C0" ] && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md "$REQ")$(md "$CLM")" = "$R1$C1" ] && ok "applies again after the rollback" || bad "re-apply"
# the archived original runs only when it is exactly the paired one (rollback hardening): the forward re-run and the
# rollback both check it, and neither trusts a missing or changed archive row
ARC="public.zella_function_archive where migration = 'zella_number_order_requests_off' and signature = 'public.$CLM'"
q "create table public.zt_arc as select * from $ARC" > /dev/null
q "delete from $ARC" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "a re-run refuses when the archived original is missing" || bad "re-run, archive missing"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_ARCHIVE_MISSING* ]] && [ "$(md "$REQ")$(md "$CLM")" = "$R1$C1" ] \
  && ok "the rollback refuses a missing archive row (ROLLBACK_ARCHIVE_MISSING), changing nothing" || bad "rollback, archive missing"
q "insert into public.zella_function_archive select * from public.zt_arc" > /dev/null
q "update public.zella_function_archive set definition = definition || ' ' where migration = 'zella_number_order_requests_off' and signature = 'public.$CLM'" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "a re-run refuses an archived text whose md5 isn't the stored one" || bad "re-run, archive text"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(md "$REQ")$(md "$CLM")" = "$R1$C1" ] \
  && ok "the rollback never runs a changed archived text (ROLLBACK_DRIFT), changing nothing" || bad "rollback, archive text"
q "update public.zella_function_archive set definition = (select definition from public.zt_arc), definition_md5 = 'a1a434572c60e6295af080c577150020' where migration = 'zella_number_order_requests_off' and signature = 'public.$CLM'" > /dev/null
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(md "$REQ")$(md "$CLM")" = "$R1$C1" ] \
  && ok "the rollback refuses a wrong stored md5 (ROLLBACK_DRIFT), changing nothing" || bad "rollback, stored md5"
q "delete from $ARC; insert into public.zella_function_archive select * from public.zt_arc" > /dev/null
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(md "$REQ")$(md "$CLM")" = "$R0$C0" ] && ok "with the archive put back, the rollback restores both" || bad "rollback after restore"
q "insert into public.zella_function_archive select * from public.zt_arc" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && [ "$(md "$REQ")$(md "$CLM")" = "$R0$C0" ] \
  && ok "an archive row left with the earlier version in place is refused, never overwritten" || bad "stale archive row"
q "delete from $ARC; drop table public.zt_arc" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md "$REQ")$(md "$CLM")" = "$R1$C1" ] && ok "applies once the stale row is gone" || bad "re-apply after stale row"
q "do \$\$ begin execute replace(pg_get_functiondef('public.$CLM'::regprocedure), 'declare o', 'declare  o'); end \$\$" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "a changed function stops the migration" || bad "migration drift"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(md "$REQ")" = "$R1" ] && ok "a changed function stops the rollback, changing nothing" || bad "rollback drift"
finish
