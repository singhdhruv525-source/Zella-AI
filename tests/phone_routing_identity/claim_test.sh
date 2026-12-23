#!/usr/bin/env bash
# The template name claim of tests/phone_routing_identity/run.sh (as CodeAnt found on #278 and #740): the template name
# is claimed whether or not it exists. While another run holds the claim on a template that already exists (a run that
# has just made it, and drops it at its end), run.sh refuses at once and builds, drops and makes nothing; it used to
# see the template as already there, skip the claim, and build from it. Isolated server only (QA-1). Made-up names,
# unique to this run; it drops only databases under those names.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
ZSFX="$$_$RANDOM"; DB=zphon_clt_$ZSFX; TPL=zphon_clt_tpl_$ZSFX
. "$REPO/tests/lib/isolated_guard.sh"
for n in "$DB" "$TPL"; do zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$n" || exit 1; done
PQ=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d postgres)
dboid() { "${PQ[@]}" -c "select oid from pg_database where datname = '$1'"; }
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
for n in "$DB" "$TPL"; do [ -z "$(dboid "$n")" ] || { echo "REFUSED: $n already exists"; exit 1; }; done
# every name here is this test's own (unique to this run): whatever is left under them is dropped, a template unmarked first
cleanup() { local n; kill "${HOLD_PID:-}" 2> /dev/null
  for n in "$DB" "$TPL"; do
    [ -n "$(dboid "$n")" ] || continue
    "${PQ[@]}" -c "alter database \"$n\" is_template false" -c "drop database \"$n\" with (force)" > /dev/null || echo "cleanup: could not drop $n" >&2
  done; }
trap cleanup EXIT

"${PQ[@]}" -c "create database \"$TPL\"" > /dev/null || { echo "FAIL could not make $TPL"; exit 1; }
TOID=$(dboid "$TPL")
coproc HOLD { exec "${PQ[@]}"; }
echo "select pg_try_advisory_lock(hashtextextended('zella_test_db:' || '$TPL', 0));" >&"${HOLD[1]}"
got=""; read -r -t 10 got <&"${HOLD[0]}"; [ "$got" = t ] || { echo "FAIL could not take the claim on $TPL: $got"; exit 1; }
out=$(DB=$DB ZPG_TEMPLATE=$TPL timeout 600 bash "$REPO/tests/phone_routing_identity/run.sh" 2>&1); rc=$?
[ $rc != 0 ] && [[ "$out" == *"REFUSED: another run is using the name $TPL"* ]] \
  && ok "an existing template another run has claimed: run.sh refuses" || bad "claimed existing template (rc $rc): $(echo "$out" | head -3)"
[ "$(dboid "$TPL")" = "$TOID" ] && [ -z "$(dboid "$DB")" ] \
  && ok "and builds nothing: the template keeps its OID, no database is made" || bad "the template is $(dboid "$TPL") (was $TOID), $DB is '$(dboid "$DB")'"
echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
