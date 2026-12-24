#!/usr/bin/env bash
# Tenant isolation proof cases (docs/archive/TENANT_ISOLATION_AUDIT.md) on an ISOLATED copy of production's structure
# (tests/lib/build_live.sh), never production. Prints PASS or KNOWN FAIL per finding; exits 1 while any finding is
# open. KNOWN FAILURES: not part of green CI until every finding is fixed.
#   tests/tenant_isolation/run.sh            ZTI_DB (default zti_proof_<pid>, one per run) is built, used and dropped by
#                                            exact name, also when the run stops early; runs given the same ZTI_DB take
#                                            turns (a lock held for the whole run). tests/tenant_isolation/run_lock_test.sh
#                                            proves it.
#   ZTI_FILES="sql/a.sql sql/b.sql"          built files applied first, in this order, to show what they close (default
#                                            none: production as it is)
set -uo pipefail
export ZLIVE_BUSINESSES=1   # a business written as live gets its fallback number first, as a real one (tests/lib/live_businesses.sql)
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${ZTI_DB:-zti_proof_$$}   # one database per run, so two runs never share or drop each other's
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
# one run at a time per database, held from before the build until after the drop: a second run given the same ZTI_DB
# waits, so it never rebuilds the database under the first, and the first's cleanup never drops the second's (CodeAnt
# on #709). Its own lock file next to build_live's ($DB.run.lock), which build_live then takes as usual.
LOCKS=$(zella_lock_dir "$ZPG_HOST" "$ZPG_PORT") || exit 1; mkdir -p "$LOCKS" || exit 1
exec {run_lock}> "$LOCKS/$DB.run.lock" && flock "$run_lock" || { echo "FAIL could not lock $DB for this run"; exit 1; }
# never a shared template: build_live builds a template in place and this script drops its database at the end
[ "$DB" = "${ZPG_TEMPLATE:-zlive}" ] && { echo "FAIL ZTI_DB must not be the build template ($DB)"; exit 1; }
[[ "$(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "select shobj_description(oid, 'pg_database') from pg_database where datname = '$DB'")" =~ ^[0-9a-f]{12}$ ]] \
  && { echo "FAIL ZTI_DB $DB is a template of other tests; choose another name"; exit 1; }
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists \"$DB\"" > /dev/null 2>&1' EXIT
export ZLIVE_PENDING="${ZLIVE_PENDING-zella_tenant_late_links}"   # the links found without their business's key, 23 Dec 2026; empty: production as it is
"$REPO/tests/lib/build_live.sh" "$DB" > /dev/null || { echo "FAIL build"; exit 1; }
for f in ${ZTI_FILES:-}; do
  psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB" -f "$(cd "$REPO" && realpath "$f")" > /dev/null || { echo "FAIL apply $f"; exit 1; }
done
out=$(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB" -f "$HERE/proof_test.sql" 2>&1); code=$?
psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists \"$DB\"" > /dev/null
echo "$out" | grep -E '^(PASS|KNOWN FAIL)|ERROR'
[ $code -ne 0 ] && { echo "FAIL the proof file stopped"; exit 1; }
# every case must report: the exact inventory of findings (F-07 and F-18 have two checks), so a case that stops reporting fails
want="F-01 F-02 F-03 F-04 F-05 F-06 F-07 F-07 F-08 F-09 F-10 F-11 F-15 F-16 F-18 F-18 F-19 F-20 F-23"
got=$(echo "$out" | sed -nE 's/^(PASS|KNOWN FAIL) (F-[0-9]+):.*/\2/p' | sort | tr '\n' ' ' | sed 's/ $//')
[ "$got" = "$want" ] || { echo "FAIL the proof cases that reported ($got) are not the expected set ($want)"; exit 1; }
open=$(echo "$out" | grep -c '^KNOWN FAIL'); echo "$(echo "$out" | grep -c '^PASS') passed, $open known failures"
[ "$open" = 0 ]
