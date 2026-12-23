#!/usr/bin/env bash
# tests/texting_sender/range_guard_after_stop_line.sh never drops a database it didn't make (QA-1; as CodeAnt found on
# #732 and #735): with ZTEST_DB naming a database that already exists, or with one of the names it derives from it (_i,
# _e, _o) already there, the suite refuses up front, before it builds, changes or drops anything, and that database is
# still there: the same one (its OID) with its rows. Isolated server only; this script makes only its own marker
# databases (run-unique names), and drops only those (by OID).
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
SUITE="$REPO/tests/texting_sender/range_guard_after_stop_line.sh"; SUFFIXES="_i _e _o"; PRE=zrgdbt_$$
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$PRE" || exit 1
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
pass=0; fail=0; ok() { echo "PASS $*"; pass=$((pass + 1)); }; bad() { echo "FAIL $*"; fail=$((fail + 1)); }
declare -A MADE=()
dboid() { "${P[@]}" -d postgres -c "select oid from pg_database where datname = '$1'"; }
dropmade() { local o rec=${MADE[$1]:-}; [[ "$rec" =~ ^[0-9]+$ ]] || { unset "MADE[$1]"; return 0; }
  o=$(dboid "$1") || { echo "FAIL cleanup: $1 could not be checked; drop it by this exact name"; return 1; }
  [ "$o" = "$rec" ] || { unset "MADE[$1]"; return 0; }
  "${P[@]}" -d postgres -c "drop database if exists \"$1\" with (force)" > /dev/null 2>&1 && [ -z "$(dboid "$1")" ] \
    || { echo "FAIL cleanup: $1 could not be dropped; drop it by this exact name"; return 1; }
  unset "MADE[$1]"; }   # the record goes only once the database is gone, so a failed drop is tried again
trap 'rc=$?; for d in "${!MADE[@]}"; do dropmade "$d" || rc=1; done; exit $rc' EXIT
# never the shared template: if the suite did build (the failure this checks for), it builds into this run's own one,
# recorded (by OID) and dropped at the end like the markers
export ZPG_TEMPLATE=${PRE}_tpl
[ -z "$(dboid "$ZPG_TEMPLATE")" ] || { echo "REFUSED: $ZPG_TEMPLATE already exists" >&2; exit 1; }
mk() { "${P[@]}" -d postgres -c "create database \"$1\"" > /dev/null && MADE[$1]=$(dboid "$1") \
  && "${P[@]}" -d "$1" -c "create table keep_me (v text); insert into keep_me values ('mine')" > /dev/null; }
same() { [ -n "${MADE[$1]:-}" ] && [ "$(dboid "$1")" = "${MADE[$1]}" ] && [ "$("${P[@]}" -d "$1" -c "select v from keep_me" 2>&1)" = mine ]; }
run() { out=$(ZTEST_DB=$1 bash "$SUITE" 2>&1); rc=$?; t=$(dboid "$ZPG_TEMPLATE"); [ -z "$t" ] || MADE[$ZPG_TEMPLATE]=$t; }

mk "$PRE" || { bad "the marker database $PRE could not be made"; exit 1; }
run "$PRE"
[ $rc -ne 0 ] && [[ "$out" == *"$PRE already exists"* ]] && ! grep -q '^PASS' <<< "$out" && same "$PRE" \
  && ok "ZTEST_DB naming an existing database: refused up front, nothing run, the database kept (same OID, its rows)" \
  || bad "existing ZTEST_DB: rc $rc, kept: $(same "$PRE" && echo yes || echo no), $(grep -m2 -E 'REFUSED|PASS|FAIL' <<< "$out")"
for x in $SUFFIXES; do
  N=${PRE}d; mk "$N$x" || { bad "the marker database $N$x could not be made"; continue; }
  run "$N"
  [ $rc -ne 0 ] && [[ "$out" == *"$N$x already exists"* ]] && ! grep -q '^PASS' <<< "$out" && [ -z "$(dboid "$N")" ] && same "$N$x" \
    && ok "a derived name ($x) already there: refused up front, nothing built or run, that database kept (same OID, its rows)" \
    || bad "existing $N$x: rc $rc, kept: $(same "$N$x" && echo yes || echo no), $(grep -m2 -E 'REFUSED|PASS|FAIL' <<< "$out")"
  dropmade "$N$x"
done
echo "$pass passed, $fail failed"; [ "$fail" = 0 ]
