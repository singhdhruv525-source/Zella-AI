#!/usr/bin/env bash
# dropmade (the MADE/dropmade pattern of tests/security/run.sh, as these suites copy it) keeps a database's record until
# that database is really gone (CodeAnt on #736, the same pattern here): a drop that fails returns non-zero, says so, and keeps the record, so
# the next call or the exit trap tries again; a later successful drop then clears it. No database is touched: a stub
# stands in for psql. Usage: this script (checks each suite listed below).
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
pass=0; fail=0; ok() { echo "PASS $*"; pass=$((pass + 1)); }; bad() { echo "FAIL $*"; fail=$((fail + 1)); }
T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
check() {   # suite file, relative to the repository
  rm -f "$T"/*; local f="$REPO/$1" out
  out=$( (
    # the stub: the database (OID 4242) exists until a drop succeeds; the first drop fails
    fake() { case "$*" in *"select oid"*) [ -e "$T/gone" ] || echo 4242;; *"drop database"*) [ -e "$T/failed" ] || { touch "$T/failed"; return 1; }; touch "$T/gone";; esac; }
    P=(fake); PD=(fake); PSQLD=(fake); DB=zx
    declare -A MADE=()
    eval "$(sed -n '/^dboid()/,/^trap /p' "$f" | sed '$d')"
    MADE[zx]=4242
    dropmade zx > "$T/msg1" 2>&1; r1=$?; k1=${MADE[zx]:-}
    dropmade zx > /dev/null 2>&1; r2=$?; k2=${MADE[zx]:-}
    echo "$r1/$k1/$(grep -c FAIL "$T/msg1")/$r2/${k2:-none}/$([ -e "$T/gone" ] && echo gone)"
  ) )
  [ "$out" = "1/4242/1/0/none/gone" ] && ok "$1: a failed drop says so and keeps the record; the next call drops it and clears the record" \
    || bad "$1: [$out] (want 1/4242/1/0/none/gone: first call fails and keeps the record, second drops it)"
}
# texting_sender/run.sh keeps one record (MADE, the OID of its one database)
check_one() {
  rm -f "$T"/*; local f="$REPO/$1" out
  out=$( (
    fake() { case "$*" in *"select oid"*) [ -e "$T/gone" ] || echo 4242;; *"drop database"*) [ -e "$T/failed" ] || { touch "$T/failed"; return 1; }; touch "$T/gone";; esac; }
    PD=(fake); DB=zx
    eval "$(sed -n '/^dboid()/,/^trap /p' "$f" | sed '$d')"
    MADE=4242
    dropmade > "$T/msg1" 2>&1; r1=$?; k1=$MADE
    dropmade > /dev/null 2>&1; r2=$?; k2=$MADE
    echo "$r1/$k1/$(grep -c FAIL "$T/msg1")/$r2/${k2:-none}/$([ -e "$T/gone" ] && echo gone)"
  ) )
  [ "$out" = "1/4242/1/0/none/gone" ] && ok "$1: a failed drop says so and keeps the record; the next call drops it and clears the record" \
    || bad "$1: [$out] (want 1/4242/1/0/none/gone)"
}
check_one tests/texting_sender/run.sh
check tests/texting_sender/range_guard_after_stop_line.sh
check tests/texting_sender/range_guard_after_stop_line_db_test.sh
check tests/texting_sender/run_db_test.sh
echo "$pass passed, $fail failed"; [ "$fail" = 0 ]
