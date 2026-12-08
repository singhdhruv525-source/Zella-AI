#!/usr/bin/env bash
# dropmade (the MADE/dropmade pattern of tests/security/run.sh, as these suites copy it) keeps a database's record until
# that database is really gone (CodeAnt on #736 and #731): a drop that fails returns non-zero, says so, and keeps the record, so
# the next call or the exit trap tries again; a later successful drop then clears it. No database is touched: a stub
# stands in for psql. Usage: this script (checks each suite listed below).
# clone (tests/contact_window/after_stop_line.sh) never takes a name that already exists and records a copy only once it
# exists (CodeAnt on #731, thread 4831683525): a pre-existing name stops the suite before any create, recorded nowhere,
# so cleanup can never drop it; a copy that cannot be made returns non-zero, recorded nowhere (the caller reports the
# check as not run); a copy that is made is recorded by its OID.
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
check tests/contact_window/after_stop_line.sh
clone_case() {   # $1 exists|fails|made: the state of the copy's name; prints rc/recorded/creates/reached
  rm -f "$T"/*; local f="$REPO/tests/contact_window/after_stop_line.sh"
  [ "$1" = exists ] && touch "$T/exists"; [ "$1" = fails ] && touch "$T/fail"
  ( fake() { case "$*" in
      *"select oid"*) case "$*" in *"'zx_u'"*) [ -e "$T/exists" ] && echo 5151;; *) echo 4242;; esac;;
      *"create database"*) echo x >> "$T/creates"; [ -e "$T/fail" ] && return 1; touch "$T/exists";; esac; }
    zella_require_isolated() { return 0; }
    P=(fake); DB=zx; ZPG_HOST=stub; ZPG_PORT=0
    declare -A MADE=([zx]=4242)
    eval "$(sed -n '/^dboid()/,/^trap /p' "$f" | sed '$d')"
    # written to a file: an exit inside clone runs this trap under clone's own output redirection
    trap 'echo "$rc/${MADE[zx_u]:-none}/$(cat "$T/creates" 2>/dev/null | wc -l)/${reached:-no}" > "$T/out"' EXIT
    rc=x; clone zx zx_u > /dev/null 2>&1; rc=$?; reached=yes
  ); cat "$T/out" 2>/dev/null; }
case_ok() { local out; out=$(clone_case "$1"); [ "$out" = "$2" ] && ok "clone, $3" || bad "clone, $3: [$out] want [$2]"; }
case_ok exists "x/none/0/no" "a name that already exists: the suite stops before any create, and the name is recorded nowhere (never dropped)"
case_ok fails "1/none/1/yes" "a copy that cannot be made: non-zero (the check is reported as not run), recorded nowhere"
case_ok made "0/5151/1/yes" "a copy that is made: recorded by its OID, so cleanup drops only it"
echo "$pass passed, $fail failed"; [ "$fail" = 0 ]
