#!/usr/bin/env bash
# tests/billing_migration_order/run.sh uses only databases it creates (review of #233): before it drops or disconnects
# anything it refuses a run whose database, or any copy it would make, already exists, or whose database is the
# template. Each case here leaves the existing database exactly as it was. Isolated server only (QA-1); drops only the
# databases this test creates.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
. "$REPO/tests/lib/isolated_guard.sh"
T=zbmonames_$$
for d in "${T}a" "${T}b_op" "${T}c" "${T}d"; do zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$d" || exit 1; done
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
MINE=()
mk() { "${P[@]}" -d postgres -c "create database \"$1\"" > /dev/null && MINE+=("$1") && "${P[@]}" -d "$1" -c "create table keep_me (x int); insert into keep_me values (42)" > /dev/null; }
intact() { [ "$("${P[@]}" -d "$1" -c "select x from keep_me" 2>/dev/null)" = 42 ]; }
exists() { [ -n "$("${P[@]}" -d postgres -c "select 1 from pg_database where datname = '$1'")" ]; }
cleanup() { local d; for d in "${MINE[@]}"; do   # only this test's own databases
  "${P[@]}" -d postgres -c "select pg_terminate_backend(pid) from pg_stat_activity where datname = '$d' and pid <> pg_backend_pid()" > /dev/null
  "${P[@]}" -d postgres -c "drop database if exists \"$d\"" > /dev/null; done; }
trap cleanup EXIT
# a session stays connected to the existing database: a run that dropped or disconnected it would end this session
hold() { "${P[@]}" -d "$1" -c "select pg_sleep(30)" > /dev/null 2>&1 & HOLD=$!; sleep 0.5; }

mk "${T}a"; hold "${T}a"
out=$(ZT_DB="${T}a" ZPG_TEMPLATE=zlive "$REPO/tests/billing_migration_order/run.sh" 2>&1); rc=$?
[ $rc -ne 0 ] && [[ "$out" == *"REFUSED: database ${T}a already exists"* ]] && intact "${T}a" && kill -0 $HOLD 2>/dev/null \
  && ok "a run on an existing database is refused before anything: the database, its data and its connection are untouched" || bad "existing database: rc $rc, $out"
kill $HOLD 2>/dev/null

mk "${T}b_op"; hold "${T}b_op"
out=$(ZT_DB="${T}b" ZPG_TEMPLATE=zlive "$REPO/tests/billing_migration_order/run.sh" 2>&1); rc=$?
[ $rc -ne 0 ] && [[ "$out" == *"REFUSED: database ${T}b_op already exists"* ]] && intact "${T}b_op" && kill -0 $HOLD 2>/dev/null && ! exists "${T}b" \
  && ok "a run whose copy name already exists is refused before anything: that database is untouched and nothing is created" || bad "existing copy: rc $rc, $out"
kill $HOLD 2>/dev/null

mk "${T}c"; hold "${T}c"
out=$(ZT_DB="${T}c" ZPG_TEMPLATE="${T}c" "$REPO/tests/billing_migration_order/run.sh" 2>&1); rc=$?
[ $rc -ne 0 ] && [[ "$out" == *"REFUSED: ${T}c is the template database"* || "$out" == *"must not be the build template (${T}c)"* ]] && intact "${T}c" && kill -0 $HOLD 2>/dev/null \
  && ok "a run on the template's name is refused before anything: the template is untouched" || bad "template: rc $rc, $out"
kill $HOLD 2>/dev/null; wait 2>/dev/null

# another run or another suite's build (tests/lib/build_live.sh) holds the name's lock file although its database does
# not exist yet: refused, nothing created
RL=$(zella_lock_dir "$ZPG_HOST" "$ZPG_PORT") || exit 1; mkdir -p "$RL"   # each server has its own
flock -n "$RL/${T}d.lock" sleep 20 & HOLDER=$!; sleep 0.5   # the lock file tests/lib/build_live.sh takes for that name
out=$(ZT_DB="${T}d" ZPG_TEMPLATE=zlive "$REPO/tests/billing_migration_order/run.sh" 2>&1); rc=$?
[ $rc -ne 0 ] && [[ "$out" == *"REFUSED: database name ${T}d is reserved by another run"* ]] && ! exists "${T}d" \
  && ok "a run whose name another run has reserved is refused before anything, and creates nothing" || bad "reserved name: rc $rc, $out"
kill $HOLDER 2>/dev/null; wait 2>/dev/null

echo "$passes passed, $fails failed"; [ $fails -eq 0 ]
