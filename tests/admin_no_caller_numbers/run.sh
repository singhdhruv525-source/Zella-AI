#!/usr/bin/env bash
# sql/zella_admin_no_caller_numbers.sql (D-292) on an ISOLATED copy of production (tests/lib/build_live.sh), after
# sql/zella_call_answered.sql and sql/zella_call_answered_readers.sql. Never point this at production.
#   the test fails before the migration; the migration refuses without the answered-calls readers (VERSION_MISMATCH);
#   it applies twice; the test passes; the rollback runs twice and puts back exactly what was there (the whole public
#   schema's fingerprint); it applies again to the same result; drift is refused (ROLLBACK_DRIFT, VERSION_MISMATCH).
#   [DB=<name>] [ZPG_TEMPLATE=<name>] tests/admin_no_caller_numbers/run.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
. "$REPO/tests/lib/own_state.sh" zella_admin_no_caller_numbers zella_call_answered   # applied (sql/MANIFEST): the state before it, then production now
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${DB:-znocallnum_$$}
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zlive_nocallnum}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
LOCKS=$(zella_lock_dir "$ZPG_HOST" "$ZPG_PORT") || exit 1; mkdir -p "$LOCKS" || exit 1
exec {run_lock}> "$LOCKS/$DB.run.lock" && flock "$run_lock" || { echo "FAIL could not lock $DB for this run"; exit 1; }
[ "$DB" = "$ZPG_TEMPLATE" ] && { echo "FAIL DB must not be the build template ($DB)"; exit 1; }
export PGOPTIONS='-c client_min_messages=warning'
P="psql -h $ZPG_HOST -p $ZPG_PORT -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB"
A="$REPO/sql/zella_call_answered.sql"; B="$REPO/sql/zella_call_answered_readers.sql"
M="$REPO/sql/zella_admin_no_caller_numbers.sql"; RM="$REPO/sql/rollback/zella_admin_no_caller_numbers_rollback.sql"
rb() { "$REPO/sql/rollback/run.sh" "$1" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1; }
# zella_call_answered, zella_call_answered_readers and this file are applied on production (sql/MANIFEST, 20 Dec 2026),
# and later files changed the same functions, so a build of production now refuses them (VERSION_MISMATCH). The file's
# own checks (it refuses before the readers, the test fails before it, apply, rollback, drift) run on production as it
# was just before the answered-calls files (build_live --until). (On production now a later file, zella_admin_email_mask,
# also masks email addresses (owner, 20 Dec 2026), so this file's own test is run on the state it was written for.)
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB with (force)" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} || { echo "FAIL build"; exit 1; }
. "$REPO/tests/lib/now_helpers.sh"; zella_launch_industries
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
fp() { local o; o=$($P -f "$REPO/tests/call_answered/fingerprint.sql") || { echo FINGERPRINT_FAILED; return; }; [ ${#o} = 32 ] && echo "$o" || echo FINGERPRINT_EMPTY; }
md() { $P -c "select md5(pg_get_functiondef('$1'::regprocedure))"; }
DETAIL='public.zella_admin_call_detail(uuid,boolean)'

if ! zown_now; then
out=$($P -f "$M" 2>&1); grep -q "apply sql/zella_call_answered_readers.sql first" <<< "$out" && ok "refuses before the answered-calls readers (VERSION_MISMATCH)" || bad "applied without the readers: $(echo "$out" | grep -m1 ERROR)"
for f in "$A" "$B"; do out=$($P -f "$f" 2>&1) || bad "apply $(basename "$f"): $(echo "$out" | grep -m1 ERROR)"; done
before=$(fp); case "$before" in FINGERPRINT_*) echo "FAIL the fingerprint query failed"; exit 1;; esac
[ "$(md "$DETAIL")" = 4ee3e4597410cb109fa3c3b1ec712d85 ] && ok "the copy has the readers' call detail (4ee3e459...)" || bad "the call detail is $(md "$DETAIL")"
if $P -f "$HERE/test.sql" > /dev/null 2>&1; then bad "the test passes before the migration"; else ok "before the migration the test fails"; fi

for i in 1 2; do out=$($P -f "$M" 2>&1) || bad "apply $i: $(echo "$out" | grep -m1 ERROR)"; done
[ $fails = 0 ] && ok "applies twice"
applied=$(fp)
[ "$applied" != "$before" ] && ok "the fingerprint sees the changes" || bad "the fingerprint did not change"
fi
out=$(PGOPTIONS="$PGOPTIONS -c zt.now=$(zown_now && echo 1 || echo 0)" $P -f "$HERE/test.sql" 2>&1); code=$?
echo "$out" | grep -oE 'PASS .*'
[ $code -ne 0 ] && bad "test: $(echo "$out" | grep -m3 -E 'ERROR|CONTEXT' | tr '\n' ' ')"
if ! zown_now; then
[ "$(fp)" = "$applied" ] && ok "the test left nothing behind (it rolls back)" || bad "the test changed the schema"

for i in 1 2; do out=$(rb "$RM") || bad "rollback $i: $(echo "$out" | grep -m1 -E 'ERROR|refused')"; done
[ "$(fp)" = "$before" ] && ok "the rollback runs twice and restores everything exactly (whole public schema fingerprint)" || bad "the rollback left a difference"
out=$($P -f "$M" 2>&1) || bad "re-apply: $(echo "$out" | grep -m1 ERROR)"
[ "$(fp)" = "$applied" ] && ok "applied again after the rollback: the same result as the first apply" || bad "the re-apply differs from the first apply"

# drift: a function changed after the apply blocks the rollback; a changed function before the apply blocks the apply
$P -c "do \$x\$ begin execute replace(pg_get_functiondef('$DETAIL'::regprocedure), 'NOT_FOUND', 'NOT_FOUND_') ; end \$x\$" > /dev/null
state=$(fp); out=$(rb "$RM")
grep -q ROLLBACK_DRIFT <<< "$out" && [ "$(fp)" = "$state" ] && ok "a function changed since the apply: the rollback refuses (ROLLBACK_DRIFT), nothing changed" || bad "drifted rollback: $(echo "$out" | grep -m1 -E 'ERROR|refused')"
$P -c "do \$x\$ begin execute replace(pg_get_functiondef('$DETAIL'::regprocedure), 'NOT_FOUND_', 'NOT_FOUND') ; end \$x\$" > /dev/null
out=$(rb "$RM") || bad "rollback after undoing the drift: $(echo "$out" | grep -m1 -E 'ERROR|refused')"
$P -c "do \$x\$ begin execute replace(pg_get_functiondef('$DETAIL'::regprocedure), 'NOT_FOUND', 'NOT_FOUND_') ; end \$x\$" > /dev/null
state=$(fp); out=$($P -f "$M" 2>&1)
grep -q VERSION_MISMATCH <<< "$out" && [ "$(fp)" = "$state" ] && ok "a function that isn't a known version: the apply refuses (VERSION_MISMATCH), nothing changed" || bad "applied over an unknown version: $(echo "$out" | grep -m1 ERROR)"
fi

[ $fails = 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
