#!/usr/bin/env bash
# The test database names of tests/checkins_one_per_visit/run.sh (CodeAnt nitpick on #285, run.sh:75). Checks:
#   - a template passed in ZPG_TEMPLATE that already exists but is stale (its build fingerprint, the comment
#     tests/lib/build_live.sh writes, is not the current inputs'): build_live would drop and rebuild it, so run.sh refuses
#     it before any build and leaves it exactly as it was (it used to let build_live rebuild it);
#   - the template name is claimed whether or not it exists: while another run holds the claim on a template that
#     already exists (a run that has just made it, and drops it at its end), run.sh refuses at once and builds, drops and
#     makes nothing (it used to see the template as already there, skip the claim, and build from it).
# Isolated server only (QA-1). Made-up names, unique to this run; it drops only databases under those names.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
ZSFX=${ZSFX:-$$_$RANDOM}; [[ "$ZSFX" =~ ^[a-z0-9_]+$ ]] || { echo "REFUSED: ZSFX $ZSFX"; exit 1; }
DB=zcpv_cl_$ZSFX; TPL=zcpv_cl_tpl_$ZSFX; DB2=zcpv_cl_b_$ZSFX; TPL2=zcpv_cl_tplb_$ZSFX; NAMES=("$DB" "$TPL" "$DB2" "$TPL2")
. "$REPO/tests/lib/isolated_guard.sh"
for n in "${NAMES[@]}"; do zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$n" || exit 1; done
PQ=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d postgres)
dboid() { "${PQ[@]}" -c "select oid from pg_database where datname = '$1'"; }
fpr() { "${PQ[@]}" -c "select shobj_description(oid, 'pg_database') from pg_database where datname = '$1'"; }
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
for n in "${NAMES[@]}"; do [ -z "$(dboid "$n")" ] || { echo "REFUSED: $n already exists"; exit 1; }; done
# every name here is this test's own (unique to this run): whatever is left under them is dropped
cleanup() { local n rc=0; kill "${HOLD_PID:-}" 2> /dev/null
  for n in "${NAMES[@]}"; do
    [ -n "$(dboid "$n")" ] || continue
    "${PQ[@]}" -c "comment on database \"$n\" is null" -c "alter database \"$n\" is_template false" -c "drop database \"$n\" with (force)" > /dev/null || { echo "FAIL cleanup: could not drop $n" >&2; rc=1; }
  done; return $rc; }
trap 'cleanup || exit 1' EXIT

# 1. a stale passed-in template: refused before any build, and left exactly as it was
"${PQ[@]}" -c "create database \"$TPL\"" -c "comment on database \"$TPL\" is '000000000000'" > /dev/null || { echo "FAIL could not make $TPL"; exit 1; }
TOID=$(dboid "$TPL")
out=$(ZPG_DB=$DB ZPG_TEMPLATE=$TPL timeout 900 bash "$REPO/tests/checkins_one_per_visit/run.sh" 2>&1); rc=$?
[ $rc != 0 ] && [[ "$out" == *"REFUSED: the template $TPL is stale"* ]] && ok "a stale passed-in template: run.sh refuses" || bad "stale template (rc $rc): $(echo "$out" | head -2)"
[ "$(dboid "$TPL")" = "$TOID" ] && [ "$(fpr "$TPL")" = 000000000000 ] && [ -z "$(dboid "$DB")" ] \
  && ok "and leaves it exactly as it was (same OID, same fingerprint), making nothing" || bad "the template is '$(dboid "$TPL")' (was $TOID), fingerprint '$(fpr "$TPL")', $DB is '$(dboid "$DB")'"

# 2. an existing template another run holds the claim on
"${PQ[@]}" -c "create database \"$TPL2\"" > /dev/null || { echo "FAIL could not make $TPL2"; exit 1; }
T2=$(dboid "$TPL2")
coproc HOLD { exec "${PQ[@]}"; }
echo "select pg_try_advisory_lock(hashtextextended('zella_test_db:' || '$TPL2', 0));" >&"${HOLD[1]}"
got=""; read -r -t 10 got <&"${HOLD[0]}"; [ "$got" = t ] || { echo "FAIL could not take the claim on $TPL2: $got"; exit 1; }
out=$(ZPG_DB=$DB2 ZPG_TEMPLATE=$TPL2 timeout 900 bash "$REPO/tests/checkins_one_per_visit/run.sh" 2>&1); rc=$?
[ $rc != 0 ] && [[ "$out" == *"REFUSED: another run is using the name $TPL2"* ]] \
  && ok "an existing template another run has claimed: run.sh refuses" || bad "claimed existing template (rc $rc): $(echo "$out" | head -2)"
[ "$(dboid "$TPL2")" = "$T2" ] && [ -z "$(dboid "$DB2")" ] \
  && ok "and builds nothing: the template keeps its OID, no database is made" || bad "the template is '$(dboid "$TPL2")' (was $T2), $DB2 is '$(dboid "$DB2")'"
kill "$HOLD_PID" 2> /dev/null; wait "$HOLD_PID" 2> /dev/null; HOLD_PID=""
echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
