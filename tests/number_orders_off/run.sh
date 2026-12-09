#!/usr/bin/env bash
# Owner decision A4 (1 Dec 2026; #169 rebuild R1, docs/admin/PR169_REBUILD_PLAN.md), sql/zella_number_order_requests_off.sql:
# a number request made while ordering is off is recorded (the requested row and its audit row), its answer says whether
# ordering is on, and the database itself refuses to place any order while number_orders_enabled is off (ARC-8).
# Checks: before, the database places an order with the switch off (the gap); refuses repeatable read; applies, again;
# a request while off; approving is only a decision; the claim is refused (ORDERS_OFF) with nothing changed; the claim
# works once switched on, for the owner or the partner who approved (D-80); a claim and a switch off at the same moment
# take turns on the switch's row, both ways round (CodeAnt on #401); rollback restores both functions exactly;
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

# the race (CodeAnt on #401): a claim and a switch off at the same moment. The claim holds the switch's row (FOR SHARE)
# until it commits, and zella_live_switch_off updates that row, so one waits for the other: an off in progress is never
# read as on, and an off never commits between the claim's read and its placing. Two sessions, each held open through
# a fifo; the waiting one is seen in pg_locks (not granted), never guessed with a sleep.
RAPP="zr401race_$ZSFX"
RW=""; RP=""; RF=""
rhold() {   # opens a session running $1 inside a transaction left open; returns once $1 has finished
  RF=$(mktemp -u); mkfifo "$RF" || { RF=""; return 1; }   # the session's own advisory lock marks the end of $1
  # (matched by its key: zella_live_switch_off takes an advisory lock of its own)
  PGAPPNAME=${RAPP}_h "${P[@]}" < "$RF" > /dev/null 2>&1 & RP=$!
  exec {RW}> "$RF"; printf '%s\n' "begin;" "$1" "select pg_advisory_lock(hashtext('$RAPP'));" >&$RW
  local i; for i in $(seq 1 3000); do
    [ "$(q "select pg_stat_clear_snapshot(); select count(*) from pg_locks where locktype = 'advisory' and granted and objsubid = 1 and objid::bigint = (hashtext('$RAPP')::bigint & 4294967295) and pid in (select pid from pg_stat_activity where application_name = '${RAPP}_h')" | tail -1)" = 1 ] && return 0
    kill -0 "$RP" 2> /dev/null || return 1; sleep 0.01
  done; return 1; }
runhold() {   # commits the held transaction and ends the session; written only while it runs, and from a subshell, so a
  # session that has died raises SIGPIPE in that subshell only, never in the suite (as #288's unhold)
  if [ -n "$RW" ]; then ( kill -0 "$RP" 2> /dev/null && printf '%s\n' "commit;" '\q' >&$RW ) 2> /dev/null; exec {RW}>&-; RW=""; fi
  [ -n "$RP" ] && wait "$RP" 2> /dev/null; RP=""; [ -n "$RF" ] && rm -f "$RF"; RF=""; }
waits() {   # true once a session named $1 waits for a lock (not granted); false if it finished first
  local i; for i in $(seq 1 1000); do
    [ "$(q "select pg_stat_clear_snapshot(); select count(*) > 0 from pg_locks l join pg_stat_activity a on a.pid = l.pid where not l.granted and a.application_name = '$1'" | tail -1)" = t ] && return 0
    kill -0 "$2" 2> /dev/null || return 1; sleep 0.01
  done; return 1; }
zclaim_on_exit() { runhold; }   # a held session left by a failed step ends at exit (the library owns the trap)
approved() { local id; id=$(req "$1" "$(key)" | jq -r .id); srv "select public.zella_number_order_decide('${U}1', '$id', true, 'Approved for the race')" > /dev/null; echo "$id"; }
OUT=$(mktemp)
# 1. the off starts first: its row is set false and not yet committed; a claim then must wait, and is refused
switch true; R1ID=$(approved +15125550904)
rhold "select public.zella_live_switch_off('${U}1', 'number_orders_enabled', null, 'OFF', 'Race test, switching off');" || bad "race 1: the switch off session did not start"
PGAPPNAME=${RAPP}_c srv "select public.zella_number_order_claim('${U}1', '$R1ID') ->> 'status'" > "$OUT" & CP=$!
waits "${RAPP}_c" "$CP" && ok "race 1: a claim waits for a switch off in progress (it never reads it as still on)" || bad "race 1: the claim did not wait (it returned $(cat "$OUT"))"
runhold; wait "$CP"
[ "$(cat "$OUT")" = ORDERS_OFF ] && [ "$(q "select status from public.number_orders where id = '$R1ID'")" = approved ] \
  && ok "race 1: once the off commits, the claim is refused (ORDERS_OFF) and the order stays approved" || bad "race 1: claim gave $(cat "$OUT"), order $(q "select status from public.number_orders where id = '$R1ID'")"
# 2. the claim starts first and is not yet committed: the off waits for it, then commits; the order was placed before it
switch true; R2ID=$(approved +15125550905)
rhold "set role service_role; select public.zella_number_order_claim('${U}1', '$R2ID');" || bad "race 2: the claim session did not start"
PGAPPNAME=${RAPP}_o q "select public.zella_live_switch_off('${U}1', 'number_orders_enabled', null, 'OFF', 'Race test, switching off') ->> 'changed'" > "$OUT" 2>&1 & OP=$!
waits "${RAPP}_o" "$OP" && ok "race 2: a switch off waits for a claim in progress, so it can't commit between the claim's read and its placing" || bad "race 2: the switch off did not wait (it returned $(cat "$OUT"))"
runhold; wait "$OP"
[ "$(cat "$OUT")" = true ] && [ "$(q "select status from public.number_orders where id = '$R2ID'")" = placing ] \
  && [ "$(q "select value::text from public.platform_settings where key = 'number_orders_enabled'")" = false ] \
  && ok "race 2: the claim committed first (placing, before the off), then the off committed" || bad "race 2: off gave $(cat "$OUT"), order $(q "select status from public.number_orders where id = '$R2ID'")"
srv "select public.zella_number_order_finish('${U}1', '$R2ID', 'failed', null, null, null, 'test only')" > /dev/null
rm -f "$OUT"
switch false

"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(md "$REQ")$(md "$CLM")" = "$R0$C0" ] && ok "rollback restores both functions exactly" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
[ "$(q "select count(*) from public.number_orders")" = 5 ] && [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_number_order_requests_off'")" = 0 ] && ok "rollback keeps every order and clears its archive rows" || bad "rollback rows"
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
# CodeAnt nitpick on #401 (rollback:27-30): with both functions already the earlier versions, a leftover archive row is
# removed only when it is exactly the paired original; a changed one stops the rollback (ROLLBACK_DRIFT), kept as it is
q "update public.zella_function_archive set definition = definition || ' ' where migration = 'zella_number_order_requests_off' and signature = 'public.$CLM'" > /dev/null
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(q "select count(*) from $ARC")" = 1 ] && [ "$(md "$REQ")$(md "$CLM")" = "$R0$C0" ] \
  && ok "with the earlier versions in place, a changed leftover archive row stops the rollback (kept, nothing changed)" || bad "leftover archive row drift: $(q "select count(*) from $ARC")"
q "delete from $ARC; insert into public.zella_function_archive select * from public.zt_arc" > /dev/null
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(q "select count(*) from $ARC")" = 0 ] && ok "an exact leftover archive row is removed" || bad "leftover exact row"
q "insert into public.zella_function_archive select * from public.zt_arc" > /dev/null
q "delete from $ARC; drop table public.zt_arc" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md "$REQ")$(md "$CLM")" = "$R1$C1" ] && ok "applies once the stale row is gone" || bad "re-apply after stale row"
q "do \$\$ begin execute replace(pg_get_functiondef('public.$CLM'::regprocedure), 'declare o', 'declare  o'); end \$\$" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "a changed function stops the migration" || bad "migration drift"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(md "$REQ")" = "$R1" ] && ok "a changed function stops the rollback, changing nothing" || bad "rollback drift"
finish
