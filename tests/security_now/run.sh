#!/usr/bin/env bash
# The security regression tests (tests/security/*_test.sql) on production now: tests/security/run.sh by itself restores the
# baseline and the first migrations, so on its own it says nothing about what production has today. This builds production
# now (every file of sql/MANIFEST, tests/lib/build_live.sh) once and gives it to that suite, which runs each test on a copy
# of its own (ZSEC_FROM). Isolated databases only, never production (QA-1).
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=zsecnow_$$
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" > /dev/null || { echo "FAIL could not build production now"; exit 1; }
out=$(ZSEC_FROM=$DB ZSEC_PREFIX=zscn$$_ "$REPO/tests/security/run.sh" 2>&1); rc=$?
echo "$out"
# every test ran: a suite that stopped part way, or checked nothing, is not a pass
n=$(ls "$REPO"/tests/security/*_test.sql | wc -l)
grep -qx "SECURITY SUITE COMPLETE: ran=$n of=$n" <<< "$out" && [ "$(grep -c '^PASS' <<< "$out")" -ge "$n" ] || { echo "FAIL not every security test ran on production now"; rc=1; }
exit $rc
