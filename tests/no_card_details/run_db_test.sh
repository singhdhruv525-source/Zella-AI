#!/usr/bin/env bash
# tests/no_card_details/run.sh never drops a database it didn't make (HANDOFF rule 8; QA-1): with DB naming a database
# that already exists, or with DB_x (the name it derives for its drift checks) already there, the suite stops and that
# database is still there: the same one (its OID) with its rows. Isolated server only; this script makes only its own
# marker databases (run-unique names) and drops only those, while they still have the OID it recorded.
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
SUITE="$REPO/tests/no_card_details/run.sh"; PRE=zncdbt_$$_$RANDOM
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$PRE" || exit 1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
pass=0; fail=0; ok() { echo "PASS $*"; pass=$((pass + 1)); }; bad() { echo "FAIL $*"; fail=$((fail + 1)); }
declare -A MADE=()
dboid() { "${P[@]}" -d postgres -c "select oid from pg_database where datname = '$1'"; }
dropmine() { local o rec=${MADE[$1]:-}; [[ "$rec" =~ ^[0-9]+$ ]] || return 0; o=$(dboid "$1") || return 1
  [ "$o" = "$rec" ] && { "${P[@]}" -d postgres -c "drop database \"$1\" with (force)" > /dev/null || return 1; }; unset "MADE[$1]"; }
cleanup() { local rc=$? d; for d in "${!MADE[@]}"; do dropmine "$d" || { echo "FAIL cleanup: $d"; rc=1; }; done; exit $rc; }
trap cleanup EXIT
mk() { [ -z "$(dboid "$1")" ] || return 1; "${P[@]}" -d postgres -c "create database \"$1\"" > /dev/null && MADE[$1]=$(dboid "$1") \
  && "${P[@]}" -d "$1" -c "create table keep_me (v text); insert into keep_me values ('mine')" > /dev/null; }
same() { [ -n "${MADE[$1]:-}" ] && [ "$(dboid "$1")" = "${MADE[$1]}" ] && [ "$("${P[@]}" -d "$1" -c "select v from keep_me" 2>&1)" = mine ]; }

mk "$PRE" || { bad "the marker database $PRE could not be made"; exit 1; }
out=$(DB=$PRE bash "$SUITE" 2>&1); rc=$?
[ $rc -ne 0 ] && [[ "$out" == *"$PRE already exists"* ]] && ! grep -q '^PASS' <<< "$out" && same "$PRE" \
  && ok "DB naming an existing database: refused up front, nothing run, the database kept (same OID, its rows)" \
  || bad "existing DB: rc $rc, kept: $(same "$PRE" && echo yes || echo no), $(grep -m2 -E 'REFUSED|FAIL' <<< "$out")"
N=${PRE}d; mk "${N}_x" || { bad "the marker database ${N}_x could not be made"; exit 1; }
out=$(DB=$N bash "$SUITE" 2>&1); rc=$?
# refused up front: before the template is chosen or any database is made (no "template:" line, no check run), so
# its own DB never exists; the suite prints "made: <name>" as it makes each database, and none is printed
[ $rc -ne 0 ] && [[ "$out" == *"${N}_x already exists"* ]] && same "${N}_x" && [ -z "$(dboid "$N")" ] \
  && ! grep -qE '^(PASS|template:|made:)' <<< "$out" \
  && ok "DB_x already there: refused up front, no database made and nothing run, that database kept (same OID, its rows)" \
  || bad "existing ${N}_x: rc $rc, kept: $(same "${N}_x" && echo yes || echo no), own DB left: $(dboid "$N"), made or run: $(grep -m3 -E '^(PASS|template:|made:)' <<< "$out" | tr '\n' ' ')"
echo "$pass passed, $fail failed"; [ "$fail" = 0 ]
