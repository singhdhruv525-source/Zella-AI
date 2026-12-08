#!/usr/bin/env bash
# Owner decision A4 (1 Dec 2026; #169 rebuild R1, docs/admin/PR169_REBUILD_PLAN.md), sql/zella_number_order_requests_off.sql:
# a number request made while ordering is off is recorded (the requested row and its audit row), its answer says whether
# ordering is on, and the database itself refuses to place any order while number_orders_enabled is off (ARC-8).
# Checks: before, the database places an order with the switch off (the gap); refuses repeatable read; applies, again;
# a request while off; approving is only a decision; the claim is refused (ORDERS_OFF) with nothing changed; the claim
# works once switched on, for the owner or the partner who approved (D-80); rollback restores both functions exactly;
# drift is refused both ways. Isolated server only (tests/lib/aiphone_fixtures.sh); never production (QA-1). No
# provider is called. Made up data only (SEC-4).
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# Test databases (the name claim of tests/resend_lock_order/run.sh, #740): run-unique names by default, for the database
# and the template build_live keeps (never the shared zlive); a database that already exists is refused, never rebuilt;
# on exit this run drops only what it made, each checked by the OID recorded right after the build: the database, and
# the template only when this run made it (a template passed in ZPG_TEMPLATE that already existed is used, never dropped).
ZSFX="$$_$RANDOM"; DB=${DB:-zr169_ordersoff_$ZSFX}
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zr169_ordersoff_tpl_$ZSFX}
. "$REPO/tests/lib/isolated_guard.sh"
for n in "$DB" "$ZPG_TEMPLATE"; do zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$n" || exit 1; done
[ "$DB" != "$ZPG_TEMPLATE" ] || { echo "REFUSED: the database and the template must differ"; exit 1; }
PQ=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d postgres)
# $1 a database name: prints its OID, or nothing when there is no such database; fails when the lookup itself failed
dboid() { "${PQ[@]}" -c "select oid from pg_database where datname = '$1'"; }
lookup() {   # $1 a name, $2 the variable to set: its OID or ''; a failed lookup refuses the run, nothing dropped or made
  local o; o=$(dboid "$1") || { echo "REFUSED: could not check whether database $1 exists ($ZPG_HOST port $ZPG_PORT); nothing was dropped or made"; exit 1; }
  printf -v "$2" '%s' "$o"; }
# The names are claimed before they are checked, and held for the whole run: a session advisory lock per name, in one
# psql session kept open beside this run. A second run with the same name refuses at once, so two runs can never both
# pass the "doesn't exist" check below and then drop each other's database. Only an explicit "f" from the server means
# another run holds a name; no answer is reported as that, with psql's own message.
ZLKERR=$(mktemp)
coproc ZLK { exec "${PQ[@]}" 2> "$ZLKERR"; }
ZLK_PID=$ZLK_PID
trap 'kill "$ZLK_PID" 2> /dev/null; rm -f "$ZLKERR"' EXIT   # until the full cleanup below
zlock() {   # $1 a database name: 0 when this run now holds it; 1 when another run does; 2 when the server did not answer
  local got=""
  { echo "select pg_try_advisory_lock(hashtextextended('zella_test_db:' || '$1', 0));" >&"${ZLK[1]}"; } 2> /dev/null
  read -r -t 10 got <&"${ZLK[0]}" 2> /dev/null
  case "$got" in t) return 0;; f) return 1;; esac
  echo "REFUSED: could not open the lock session to the test server ($ZPG_HOST port $ZPG_PORT)$(kill -0 "$ZLK_PID" 2> /dev/null || echo '; it has stopped'): $(head -3 "$ZLKERR")"
  return 2; }
claimed() { case $1 in 0) return 0;; 1) echo "REFUSED: another run is using the name $2 (set $3 to a new name)";; esac; exit 1; }
zlock "$DB"; claimed $? "$DB" DB
lookup "$DB" have; [ -z "$have" ] || { echo "REFUSED: database $DB already exists; this run uses only a database it makes (set DB to a new name)"; exit 1; }
TPL_NEW=0
lookup "$ZPG_TEMPLATE" have
if [ -z "$have" ]; then
  zlock "$ZPG_TEMPLATE"; claimed $? "$ZPG_TEMPLATE" ZPG_TEMPLATE
  lookup "$ZPG_TEMPLATE" have; [ -z "$have" ] && TPL_NEW=1
fi
# the names this run holds: build_live refuses a name another run has claimed (#740), never these
export ZELLA_NAME_CLAIMED="$DB$([ "$TPL_NEW" = 1 ] && echo " $ZPG_TEMPLATE")"
OWN_OID=""; TPL_OID=""
zdrop() {   # $1 a database this run made, $2 its OID as made ('' = not recorded: nothing is dropped)
  local o; o=$(dboid "$1") || { echo "cleanup: $1 could not be checked; it is kept" >&2; return 0; }
  [ -n "$o" ] || return 0
  [ -n "$2" ] || { echo "cleanup: $1 has no recorded OID from this run; it is kept" >&2; return 0; }
  if [ "$o" = "$2" ]; then
    "${PQ[@]}" -c "comment on database \"$1\" is null" > /dev/null 2>&1   # unmark a template before it is dropped
    "${PQ[@]}" -c "drop database \"$1\" with (force)" > /dev/null || echo "cleanup: could not drop $1" >&2
  else echo "cleanup: $1 is not the database this run made (OID $o, made $2); it is kept" >&2; fi
}
cleanup() { zdrop "$DB" "$OWN_OID"; [ "$TPL_NEW" = 1 ] && zdrop "$ZPG_TEMPLATE" "$TPL_OID"
  kill "$ZLK_PID" 2> /dev/null; rm -f "$ZLKERR"; return 0; }
trap cleanup EXIT
# called right after build_live made the database (and the template, when this run made it); a failed lookup records
# nothing, so nothing is dropped, and the checks below then fail the run
zella_after_build() { OWN_OID=$(dboid "$DB") || OWN_OID=""
  if [ "$TPL_NEW" = 1 ]; then TPL_OID=$(dboid "$ZPG_TEMPLATE") || TPL_OID=""; fi; return 0; }
. "$REPO/tests/lib/aiphone_fixtures.sh" zella_number_order_approvers
[ -n "$OWN_OID" ] || { echo "FAIL the database's OID was not recorded; $DB is kept"; exit 1; }
[ "$TPL_NEW" = 0 ] || [ -n "$TPL_OID" ] || { echo "FAIL the template's OID was not recorded; $ZPG_TEMPLATE is kept (drop it by hand)"; exit 1; }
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
