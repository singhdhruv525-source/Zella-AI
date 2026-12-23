#!/usr/bin/env bash
# What tests/lib/build_live.sh keeps (its template, and the past states of ZPG_STATE_CACHE) is named after everything it was
# built from. Change any one input and both keys must change, or a test would run on a database built the old way
# (CodeAnt on #953). Reads and hashes files only, in a copy: no database (the server's version is
# given, SERVER).
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; T=$(mktemp -d); trap 'rm -rf "$T"' EXIT
mkdir -p "$T/tests"; cp -r "$REPO/sql" "$T/sql" && cp -r "$REPO/tests/lib" "$T/tests/lib" || { echo "FAIL copy"; exit 1; }
pass=0; fail=0
ok() { pass=$((pass + 1)); echo "PASS $*"; }; bad() { fail=$((fail + 1)); echo "FAIL $*"; }
keys() { # the template's fingerprint and the key of the state after the first 3 files, as build_live.sh works them out
  bash -c 'REPO=$1; . "$REPO/tests/lib/name_claim.sh" > /dev/null; zclaim_server() { [ "$SERVER" != none ] && echo "server $SERVER"; }
    mapfile -t FILES < <(sed -e "s/#.*//" -e "s/[[:space:]]//g" "$REPO/sql/MANIFEST" | grep -v "^$")
    eval "$(grep "^state_key() " "$REPO/tests/lib/build_live.sh")"; a=$(zclaim_inputs) || a=unreadable; echo "$a $(state_key 3)"' _ "$T" 2> /dev/null; }
export SERVER=160015
read -r t0 s0 <<< "$(keys)"
[[ "$t0 $s0" =~ ^[0-9a-f]{12}\ [0-9a-f]{12}$ ]] && ok "both keys are made" || bad "keys: $t0 $s0"
[ "$(keys)" = "$t0 $s0" ] && ok "and are the same for the same files" || bad "not stable"
first=$(sed -e 's/#.*//' -e 's/[[:space:]]//g' "$REPO/sql/MANIFEST" | grep -v '^$' | head -1)
for f in sql/baseline/restore.sh sql/baseline/01_tables.sql tests/lib/collation.sh tests/lib/build_live.sh sql/live/production_text.sql sql/live/production_settings.sql "sql/$first.sql"; do
  cp "$T/$f" "$T/kept"; echo "# changed" >> "$T/$f"; read -r t s <<< "$(keys)"
  [ "$t" != "$t0" ] && ok "a changed $f: a new template" || bad "a changed $f reuses the old template"
  [ "$s" != "$s0" ] && ok "a changed $f: a new past state" || bad "a changed $f reuses an old past state"
  cp "$T/kept" "$T/$f"
done
read -r t s <<< "$(SERVER=170006 keys)"; [ "$t" != "$t0" ] && [ "$s" != "$s0" ] && ok "another server version: a new template and a new past state" || bad "17 reuses what 16 built"
read -r t s <<< "$(SERVER=none keys)"; [ "$t" = unreadable ] && ok "a server that doesn't answer gives no fingerprint" || bad "no server, yet a fingerprint: $t"
rm "$T/sql/baseline/restore.sh"; read -r t s <<< "$(keys)"; [ "$t" = unreadable ] && ok "a missing input is refused" || bad "a missing input still gives a fingerprint: $t"
echo "$pass passed, $fail failed"; [ "$fail" = 0 ]
