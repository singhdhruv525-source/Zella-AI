#!/usr/bin/env bash
# sql/zella_one_callback_per_transfer.sql (owner decision D-95, AI-20) on an isolated copy of production's schema plus
# #235's sql/zella_tool_policy_shared.sql (the version this file builds on): the test fails without the file and passes
# with it (applied twice); the file refuses another isolation level and another version; two sessions writing the two
# callbacks of one call at once, in either order, leave one open callback; the rollback (twice) restores the state
# before the file exactly; the file applies again; the same holds on sql/zella_contact_window.sql's version.
# Isolated test server only (QA-1); fake data only (SEC-4); nothing is sent and no call is made (NN-3).
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${ZTEST_DB:-zt_one_callback_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB"
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
"$REPO/tests/lib/build_live.sh" "$DB"
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
F="$REPO/sql/zella_one_callback_per_transfer.sql"; RB="$REPO/sql/rollback/zella_one_callback_per_transfer_rollback.sql"
S="public.zella_create_callback(uuid,text,text,text,text,timestamp with time zone,uuid,uuid,uuid,text,text)"
md() { "${P[@]}" -c "select md5(pg_get_functiondef('$S'::regprocedure))"; }
fp() { "${P[@]}" -f "$REPO/sql/live/fingerprint.sql" | md5sum | cut -c1-32; }
rb() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q > /dev/null; }

# the state this file is written for: production plus #235
"${P[@]}" -f "$REPO/sql/zella_tool_policy_shared.sql" > /dev/null
[ "$(md)" = "0e45263acc10c0b8fbbee012f15d9f5f" ] || { echo "FAIL #235's zella_create_callback is not the expected one"; exit 1; }
if "${P[@]}" -f "$HERE/test.sql" > /dev/null 2>&1; then echo "FAIL the test passed without the migration"; exit 1; fi
echo "PASS the test fails without the migration"
before=$(fp)

# another isolation level: refused before anything is read or changed
if out=$(PGOPTIONS="-c default_transaction_isolation=repeatable\\ read" "${P[@]}" -f "$F" 2>&1); then echo "FAIL applied at repeatable read"; exit 1; fi
grep -q ISOLATION_REQUIRED <<< "$out" || { echo "FAIL refused at repeatable read for another reason: $out"; exit 1; }
[ "$(fp)" = "$before" ] || { echo "FAIL the refused apply changed something"; exit 1; }
echo "PASS refuses any isolation level other than read committed, and changes nothing"

"${P[@]}" -f "$F" > /dev/null; "${P[@]}" -f "$F" > /dev/null
[ "$(md)" = "ec3f0e9970104a025bacea3aef99770f" ] || { echo "FAIL zella_create_callback is not this file's version: $(md)"; exit 1; }
"${P[@]}" -f "$HERE/test.sql" | grep -E '^(PASS|FAIL)|passed'
echo "PASS applied twice; every case passes"
"${P[@]}" -f "$REPO/tests/tool_policy_shared/test.sql" > /dev/null
echo "PASS #235's tool policy test passes with this file applied"
# rollbacks run newest first: #235's rollback refuses while this file is applied, and changes nothing
if out=$("$REPO/sql/rollback/run.sh" "$REPO/sql/rollback/zella_tool_policy_shared_rollback.sql" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1); then
  echo "FAIL #235's rollback ran over this file"; exit 1; fi
grep -q ROLLBACK_DRIFT <<< "$out" && [ "$(md)" = "ec3f0e9970104a025bacea3aef99770f" ] || { echo "FAIL #235's rollback refused for another reason or changed something: $out"; exit 1; }
echo "PASS #235's rollback refuses while this file is applied (newest first)"

# two sessions at once, in either order: the second waits for the first and lands on its callback (DB-8)
"${P[@]}" -c "insert into public.businesses (id, name) values ('f4000000-0000-0000-0000-0000000000c1', 'Concurrent C');
  insert into public.calls (business_id, direction, status, external_call_id, from_number) values
    ('f4000000-0000-0000-0000-0000000000c1', 'inbound', 'answered', 'zt-cc-1', '+15555550161'),
    ('f4000000-0000-0000-0000-0000000000c1', 'inbound', 'answered', 'zt-cc-2', '+15555550162')" > /dev/null
cb() { # external call id, number, reason, priority, summary
  echo "select public.zella_create_callback('f4000000-0000-0000-0000-0000000000c1', '$2', '$3', '$4', '$5', null, null,
    (select id from public.calls where external_call_id = '$1'), null, 'system', null)"; }
race() { # external call id, number, first reason, first priority, second reason, second priority
  { echo "begin;"; cb "$1" "$2" "$3" "$4" "First writer"; echo "; select pg_sleep(2); commit;"; } | "${P[@]}" -f - > /dev/null &
  local first=$!; sleep 0.5
  local t0; t0=$(date +%s%N); cb "$1" "$2" "$5" "$6" "Second writer" | "${P[@]}" -f - > /dev/null; local waited=$(( ($(date +%s%N) - t0) / 1000000 ))
  wait "$first"
  local got; got=$("${P[@]}" -c "select count(*) || ':' || min(priority) || ':' || bool_and(coalesce(note, '') like '%Writer%' or coalesce(note, '') like '%writer%')
    from public.callbacks b join public.calls c on c.id = b.call_id where c.external_call_id = '$1' and b.status not in ('completed', 'cancelled', 'needs_review')")
  [ "$got" = "1:urgent:true" ] || { echo "FAIL two sessions at once ($3 first): $got"; exit 1; }
  [ "$waited" -ge 1000 ] || { echo "FAIL the second session did not wait for the first ($waited ms)"; exit 1; }
  echo "PASS two sessions at once, $3 first: one open urgent callback (the second waited $waited ms)"
}
race zt-cc-1 +15555550161 transfer_failed urgent needs_human high
race zt-cc-2 +15555550162 needs_human high transfer_failed urgent
"${P[@]}" -c "delete from public.staff_notifications where business_id = 'f4000000-0000-0000-0000-0000000000c1';
  delete from public.callbacks where business_id = 'f4000000-0000-0000-0000-0000000000c1';
  delete from public.calls where business_id = 'f4000000-0000-0000-0000-0000000000c1';
  delete from public.businesses where id = 'f4000000-0000-0000-0000-0000000000c1'" > /dev/null

rb; rb
[ "$(md)" = "0e45263acc10c0b8fbbee012f15d9f5f" ] || { echo "FAIL the rollback did not restore #235's version: $(md)"; exit 1; }
[ "$(fp)" = "$before" ] || { echo "FAIL the rollback did not restore the state before the file exactly"; exit 1; }
[ "$("${P[@]}" -c "select count(*) from public.zella_function_archive where migration = 'zella_one_callback_per_transfer'")" = 0 ] || { echo "FAIL the rollback left archive rows"; exit 1; }
echo "PASS rollback twice restores the state before the file exactly"
"${P[@]}" -f "$F" > /dev/null
[ "$(md)" = "ec3f0e9970104a025bacea3aef99770f" ] || { echo "FAIL did not apply again"; exit 1; }
echo "PASS applies again after the rollback"

# another version of the function (here production's, without #235): refused, nothing changes; the rollback refuses too
rb
"${P[@]}" -c "do \$\$ begin execute (select definition from public.zella_function_archive where migration = 'zella_tool_policy_shared' and signature = '$S'); end \$\$" > /dev/null
[ "$(md)" = "f9221c13455723bc762b3f20587c5f17" ] || { echo "FAIL could not set up production's version"; exit 1; }
if out=$("${P[@]}" -f "$F" 2>&1); then echo "FAIL applied over a version it was not written for"; exit 1; fi
grep -q VERSION_MISMATCH <<< "$out" && [ "$(md)" = "f9221c13455723bc762b3f20587c5f17" ] || { echo "FAIL refused for another reason or changed something: $out"; exit 1; }
if out=$(rb 2>&1); then echo "FAIL the rollback ran over a version it was not written for"; exit 1; fi
grep -q ROLLBACK_DRIFT <<< "$out" || { echo "FAIL the rollback refused for another reason: $out"; exit 1; }
echo "PASS refuses a version it was not written for (production's, without #235), and so does the rollback"

# sql/zella_contact_window.sql's version (built, not applied), then #235 on it: patched the same way, rolled back exactly
awk '/^-- ---- replaced: public.zella_create_callback/,/^end \$function\$;/' "$REPO/sql/zella_contact_window.sql" | "${P[@]}" -f - > /dev/null
"${P[@]}" -f "$REPO/sql/zella_tool_policy_shared.sql" > /dev/null
[ "$(md)" = "dc595ffe39f620c988125a160e835403" ] || { echo "FAIL #235 on contact_window's version is not the expected one: $(md)"; exit 1; }
"${P[@]}" -f "$F" > /dev/null; "${P[@]}" -f "$F" > /dev/null
[ "$(md)" = "2b572c080084f3d1a6e3b9a9bd7e8084" ] || { echo "FAIL contact_window's version was not patched as expected: $(md)"; exit 1; }
rb; rb
[ "$(md)" = "dc595ffe39f620c988125a160e835403" ] || { echo "FAIL the rollback did not give contact_window's version back: $(md)"; exit 1; }
echo "PASS patches sql/zella_contact_window.sql's version (after #235) too, and rolls back to it exactly"
