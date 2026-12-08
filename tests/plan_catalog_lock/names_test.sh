#!/usr/bin/env bash
# The database names of tests/plan_catalog_lock/run.sh (CodeAnt on #288): a valid ZT_DB of any allowed length (up to
# the 41 characters zella_require_isolated takes) must give a second database name that fits too, so the run never
# aborts half way at its deploy-order section. A ZT_DB of 41 characters runs the whole suite. Isolated server only
# (QA-1); the suite drops what it made, and this test drops anything left under its names.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
PQ=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d postgres)
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
R=$(printf '%s' "$$:$RANDOM:$(date +%s%N)" | md5sum | cut -c1-12)
LONG="zpcl_names_${R}_xxxxxxxxxxxxxxxxxxxxxxxx"; LONG=${LONG:0:41}   # 41 characters, the most a test name may have
[ ${#LONG} = 41 ] || { echo "FAIL could not make a 41 character name"; exit 1; }
cleanup() { local n; for n in $("${PQ[@]}" -c "select datname from pg_database where datname like 'zpcl_names_${R}%'"); do
    "${PQ[@]}" -c "drop database \"$n\" with (force)" > /dev/null || echo "cleanup: could not drop $n" >&2; done; }
trap cleanup EXIT
out=$(ZT_DB=$LONG timeout 1200 bash "$REPO/tests/plan_catalog_lock/run.sh" 2>&1); rc=$?
[[ "$out" != *"is not a test database name"* ]] && ok "a 41 character ZT_DB gives names that all fit" || bad "a derived name didn't fit: $(echo "$out" | grep -m1 'is not a test database name')"
[ $rc = 0 ] && ok "and the whole suite runs to the end (rc 0)" || bad "the suite stopped (rc $rc): $(echo "$out" | grep -E 'FAIL|REFUSED' | head -3)"
echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
