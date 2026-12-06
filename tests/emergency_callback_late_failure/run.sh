#!/usr/bin/env bash
# sql/zella_emergency_callback_late_failure.sql (owner decision D-108, AI-20) on an isolated copy of production's schema
# plus #235's sql/zella_tool_policy_shared.sql and #278's sql/zella_one_callback_per_transfer.sql (the versions this file
# builds on): the test fails without the file and passes with it (applied twice); #278's and #235's tests still pass;
# the file refuses another isolation level and another version; #278's rollback refuses while this file is applied;
# the rollback (twice) restores the state before the file exactly; the file applies again; the same holds on
# sql/zella_contact_window.sql's version of the writer.
# Isolated test server only (QA-1); fake data only (SEC-4); nothing is sent and no call is made (NN-3).
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${ZTEST_DB:-zt_emergency_late_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB"
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "create database $DB" > /dev/null 2>&1 \
  || { echo "REFUSED: database $DB already exists (or could not be created); this test only uses a database it creates itself" >&2; exit 1; }
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB"
F="$REPO/sql/zella_emergency_callback_late_failure.sql"; RB="$REPO/sql/rollback/zella_emergency_callback_late_failure_rollback.sql"
S="public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)"; T="public.zella_calls_to_callbacks()"
md() { "${P[@]}" -c "select md5(pg_get_functiondef('$T'::regprocedure)) || ' ' || md5(pg_get_functiondef('$S'::regprocedure))"; }
fp() { "${P[@]}" -f "$REPO/sql/live/fingerprint.sql" | md5sum | cut -c1-32; }
rb() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q > /dev/null; }
BASE="d806852d3bbdfa0a6e8e99e80ac7f370 ec3f0e9970104a025bacea3aef99770f"; MINE="0c55bd05c3063df786fc7606814b6faa 390f79e37a3b67eeda87d2761b2a8904"

# the state this file is written for: production plus #235 plus #278
"${P[@]}" -f "$REPO/sql/zella_tool_policy_shared.sql" > /dev/null
"${P[@]}" -f "$REPO/sql/zella_one_callback_per_transfer.sql" > /dev/null
[ "$(md)" = "$BASE" ] || { echo "FAIL the functions before this file are not the expected ones: $(md)"; exit 1; }
if "${P[@]}" -f "$HERE/test.sql" > /dev/null 2>&1; then echo "FAIL the test passed without the migration"; exit 1; fi
echo "PASS the test fails without the migration"
before=$(fp)

if out=$(PGOPTIONS="-c default_transaction_isolation=repeatable\\ read" "${P[@]}" -f "$F" 2>&1); then echo "FAIL applied at repeatable read"; exit 1; fi
grep -q ISOLATION_REQUIRED <<< "$out" && [ "$(fp)" = "$before" ] || { echo "FAIL refused at repeatable read for another reason, or changed something: $out"; exit 1; }
echo "PASS refuses any isolation level other than read committed, and changes nothing"

"${P[@]}" -f "$F" > /dev/null; "${P[@]}" -f "$F" > /dev/null
[ "$(md)" = "$MINE" ] || { echo "FAIL the functions are not this file's versions: $(md)"; exit 1; }
"${P[@]}" -f "$HERE/test.sql" | grep -E '^(PASS|FAIL)|passed'
echo "PASS applied twice; every case passes"
"${P[@]}" -f "$REPO/tests/one_callback_per_transfer/test.sql" | grep -E 'passed'
"${P[@]}" -f "$REPO/tests/tool_policy_shared/test.sql" > /dev/null
echo "PASS #278's and #235's tests pass with this file applied"
if out=$("$REPO/sql/rollback/run.sh" "$REPO/sql/rollback/zella_one_callback_per_transfer_rollback.sql" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1); then
  echo "FAIL #278's rollback ran over this file"; exit 1; fi
grep -q ROLLBACK_DRIFT <<< "$out" && [ "$(md)" = "$MINE" ] || { echo "FAIL #278's rollback refused for another reason or changed something: $out"; exit 1; }
echo "PASS #278's rollback refuses while this file is applied (newest first)"

rb; rb
[ "$(md)" = "$BASE" ] || { echo "FAIL the rollback did not restore the versions before: $(md)"; exit 1; }
[ "$(fp)" = "$before" ] || { echo "FAIL the rollback did not restore the state before the file exactly"; exit 1; }
[ "$("${P[@]}" -c "select count(*) from public.zella_function_archive where migration = 'zella_emergency_callback_late_failure'")" = 0 ] || { echo "FAIL the rollback left archive rows"; exit 1; }
echo "PASS rollback twice restores the state before the file exactly"
"${P[@]}" -f "$F" > /dev/null
[ "$(md)" = "$MINE" ] || { echo "FAIL did not apply again"; exit 1; }
echo "PASS applies again after the rollback"

# a changed function: the file refuses and changes nothing; the rollback refuses a changed function too
"${P[@]}" -c "do \$\$ begin execute replace(pg_get_functiondef('$T'::regprocedure), 'begin', 'begin perform 1;'); end \$\$" > /dev/null
if out=$(rb 2>&1); then echo "FAIL the rollback ran over a changed function"; exit 1; fi
grep -q ROLLBACK_DRIFT <<< "$out" || { echo "FAIL the rollback refused for another reason: $out"; exit 1; }
"${P[@]}" -c "do \$\$ begin execute replace(pg_get_functiondef('$T'::regprocedure), 'begin perform 1;', 'begin'); end \$\$" > /dev/null
rb
"${P[@]}" -c "do \$\$ begin execute replace(pg_get_functiondef('$T'::regprocedure), 'begin', 'begin perform 1;'); end \$\$" > /dev/null
drifted=$(md)
if out=$("${P[@]}" -f "$F" 2>&1); then echo "FAIL applied over a changed function"; exit 1; fi
grep -q VERSION_MISMATCH <<< "$out" && [ "$(md)" = "$drifted" ] || { echo "FAIL refused for another reason or changed something: $out"; exit 1; }
"${P[@]}" -c "do \$\$ begin execute replace(pg_get_functiondef('$T'::regprocedure), 'begin perform 1;', 'begin'); end \$\$" > /dev/null
[ "$(md)" = "$BASE" ] || { echo "FAIL could not restore the trigger function"; exit 1; }
echo "PASS refuses a changed function, and so does the rollback"

# sql/zella_contact_window.sql's writer, then #235 and #278 on it: patched the same way, rolled back exactly
"$REPO/sql/rollback/run.sh" "$REPO/sql/rollback/zella_one_callback_per_transfer_rollback.sql" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q > /dev/null
"$REPO/sql/rollback/run.sh" "$REPO/sql/rollback/zella_tool_policy_shared_rollback.sql" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q > /dev/null
awk '/^-- ---- replaced: public.zella_create_callback/,/^end \$function\$;/' "$REPO/sql/zella_contact_window.sql" | "${P[@]}" -f - > /dev/null
"${P[@]}" -f "$REPO/sql/zella_tool_policy_shared.sql" > /dev/null; "${P[@]}" -f "$REPO/sql/zella_one_callback_per_transfer.sql" > /dev/null
[ "$(md)" = "d806852d3bbdfa0a6e8e99e80ac7f370 2b572c080084f3d1a6e3b9a9bd7e8084" ] || { echo "FAIL #278 on contact_window's version is not the expected one: $(md)"; exit 1; }
"${P[@]}" -f "$F" > /dev/null; "${P[@]}" -f "$F" > /dev/null
[ "$(md)" = "0c55bd05c3063df786fc7606814b6faa 123b04a2f90762fc4b2af5ba5f0806b4" ] || { echo "FAIL contact_window's version was not patched as expected: $(md)"; exit 1; }
rb; rb
[ "$(md)" = "d806852d3bbdfa0a6e8e99e80ac7f370 2b572c080084f3d1a6e3b9a9bd7e8084" ] || { echo "FAIL the rollback did not give contact_window's version back: $(md)"; exit 1; }
echo "PASS patches sql/zella_contact_window.sql's version (after #235 and #278) too (the cases need the rest of that file, which is not applied here), and rolls back to it exactly"

# finally, on this file applied again (production plus #235 and #278 on contact window's writer):
"${P[@]}" -f "$F" > /dev/null; MINE="0c55bd05c3063df786fc7606814b6faa 123b04a2f90762fc4b2af5ba5f0806b4"
# zella_voice_assistant.sql (applied, safe to run again) re-patches zella_calls_to_callbacks only when its marker is
# missing: this file keeps the marker, so running it again changes nothing and never brings back the failed-transfer
# cancellation (CodeAnt threads on #292)
[ "$("${P[@]}" -c "select pg_get_functiondef('$T'::regprocedure) like '%zella_transfer_connected_closes_callback%'")" = t ] \
  || { echo "FAIL the voice assistant marker is gone"; exit 1; }
"${P[@]}" -f "$REPO/sql/zella_voice_assistant.sql" > /dev/null 2>&1 || { echo "FAIL zella_voice_assistant.sql did not run again"; exit 1; }
[ "$(md)" = "$MINE" ] || { echo "FAIL running zella_voice_assistant.sql again changed the functions: $(md)"; exit 1; }
echo "PASS the voice assistant marker stays; running zella_voice_assistant.sql again changes nothing"
