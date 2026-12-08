#!/usr/bin/env bash
# The template name claim of tests/billing_email_autopay/run.sh (as CodeAnt found on #278 and #740): the template name
# is claimed whether or not it exists. While another run holds the claim on a template that already exists (a run that
# has just made it, and drops it at its end), run.sh refuses at once and builds, drops and makes nothing; it used to
# see the template as already there, skip the claim, and build from it.
# The drop at the end (CodeAnt nitpick on #687, tests/billing_email_autopay/run.sh:50): run.sh drops a database only
# while its claim is held and only when the name still has the OID this run recorded, and any drop that fails, or a
# name it had to keep, fails the run: a database this run made that can't be dropped is never passed over in silence.
# The claim functions (tests/billing_email_autopay/name_claim_copy.sh, #740's tests/lib/name_claim.sh copied) are
# also checked on their own: a database replaced under the name is kept and fails the run, one with the recorded OID
# is dropped, and a lookup that fails after the drop is a failure, never "dropped".
# Isolated server only (QA-1). Made-up names, unique to this run; it drops only databases under those names.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
ZSFX="$$_$RANDOM"; DB=zpb_clt_$ZSFX; TPL=zpb_clt_tpl_$ZSFX; OUTF=$(mktemp)
. "$REPO/tests/lib/isolated_guard.sh"
DB2=zpb_clt2_$ZSFX; TPL2=zpb_clt2_tpl_$ZSFX; UDB=zpb_cltu_$ZSFX; UTPL=zpb_cltu_tpl_$ZSFX
NAMES=("$DB" "$TPL" "$DB2" "$TPL2" "$UDB" "$UTPL")
for n in "${NAMES[@]}"; do zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$n" || exit 1; done
PQ=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d postgres)
dboid() { "${PQ[@]}" -c "select oid from pg_database where datname = '$1'"; }
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
for n in "${NAMES[@]}"; do [ -z "$(dboid "$n")" ] || { echo "REFUSED: $n already exists"; exit 1; }; done
# every name here is this test's own (unique to this run): whatever is left under them is dropped, a template unmarked first
cleanup() { local n; kill "${HOLD_PID:-}" "${RUN_PID:-}" 2> /dev/null; wait 2> /dev/null
  for n in "${NAMES[@]}"; do
    [ -n "$(dboid "$n")" ] || continue
    "${PQ[@]}" -c "alter database \"$n\" is_template false" -c "drop database \"$n\" with (force)" > /dev/null || echo "cleanup: could not drop $n" >&2
  done; }
trap 'cleanup; rm -f "$OUTF" "$OUTF.rc"' EXIT

"${PQ[@]}" -c "create database \"$TPL\"" > /dev/null || { echo "FAIL could not make $TPL"; exit 1; }
TOID=$(dboid "$TPL")
coproc HOLD { exec "${PQ[@]}"; }
echo "select pg_try_advisory_lock(hashtextextended('zella_test_db:' || '$TPL', 0));" >&"${HOLD[1]}"
got=""; read -r -t 10 got <&"${HOLD[0]}"; [ "$got" = t ] || { echo "FAIL could not take the claim on $TPL: $got"; exit 1; }
out=$(ZT_DB=$DB ZPG_TEMPLATE=$TPL timeout 600 bash "$REPO/tests/billing_email_autopay/run.sh" 2>&1); rc=$?
[ $rc != 0 ] && [[ "$out" == *"REFUSED: another run is using the name $TPL"* ]] \
  && ok "an existing template another run has claimed: run.sh refuses" || bad "claimed existing template (rc $rc): $(echo "$out" | head -3)"
[ "$(dboid "$TPL")" = "$TOID" ] && [ -z "$(dboid "$DB")" ] \
  && ok "and builds nothing: the template keeps its OID, no database is made" || bad "the template is $(dboid "$TPL") (was $TOID), $DB is '$(dboid "$DB")'"
kill "$HOLD_PID" 2> /dev/null; wait "$HOLD_PID" 2> /dev/null

# ---- a drop that fails at the end fails the run (and the database is kept, never passed over): run.sh is run in full;
# once its database exists it is marked a template, which DROP DATABASE refuses
( ZT_DB=$DB2 ZPG_TEMPLATE=$TPL2 timeout 900 bash "$REPO/tests/billing_email_autopay/run.sh" > "$OUTF" 2>&1; echo $? > "$OUTF.rc" ) &
RUN_PID=$!
for _ in $(seq 1 3000); do [ -n "$(dboid "$DB2")" ] && break; kill -0 "$RUN_PID" 2> /dev/null || break; sleep 0.1; done
"${PQ[@]}" -c "alter database \"$DB2\" is_template true" > /dev/null 2>&1; MARKED=$?
wait "$RUN_PID"; rc=$(cat "$OUTF.rc" 2> /dev/null)
[ "$MARKED" = 0 ] && [ "$rc" != 0 ] && grep -q "PASS applies again after the rollback" "$OUTF" && grep -q "cleanup: $DB2 could not be dropped" "$OUTF" && [ -n "$(dboid "$DB2")" ] \
  && ok "a database this run made that can't be dropped at the end fails the run (rc $rc), and it is kept and named" \
  || bad "failed drop: marked $MARKED, rc '$rc', kept '$(dboid "$DB2")': $(grep -E 'cleanup|passed' "$OUTF" | head -3)"
[ -z "$(dboid "$TPL2")" ] && ok "and the template it made is still dropped" || bad "template $TPL2 left: $(dboid "$TPL2")"

# ---- the claim functions on their own: replaced, matching, and a lookup that fails after the drop
CL="$REPO/tests/billing_email_autopay/name_claim_copy.sh"
if [ -f "$CL" ]; then
  unit() {   # $1 case: replaced | match | lookup_fails; prints the exit code and the output
    bash -c '. "$1"; zclaim_init "$2" "$3"; "${@:5}" -c "create database \"$2\"" > /dev/null; zclaim_record
      case "$4" in
        replaced) "${@:5}" -c "drop database \"$2\"" -c "create database \"$2\"" > /dev/null ;;
        # the lookup of this database fails (prints nothing, exit 1) once it is gone: as a lookup that fails right after the drop
        lookup_fails) zclaim_oid() { local o; o=$(zclaim_psql -c "select oid from pg_database where datname = '"'"'$1'"'"'") || return 1
                        [ -n "$o" ] || [ "$1" != "$ZCLAIM_DB" ] || return 1; printf "%s" "$o"; } ;;
      esac
      ZCLAIM_STATUS=0; exit 0' unit "$CL" "$UDB" "$UTPL" "$1" "${PQ[@]}" 2>&1; echo "rc=$?"; }
  out=$(unit replaced)
  [[ "$out" == *"rc=1"* ]] && [[ "$out" == *"$UDB is not the database this run made"* ]] && [ -n "$(dboid "$UDB")" ] \
    && ok "claim: a database replaced under the name (another OID) is kept, and the run fails" || bad "replaced: $out"
  "${PQ[@]}" -c "drop database if exists \"$UDB\"" > /dev/null
  out=$(unit match)
  [[ "$out" == *"rc=0"* ]] && [ -z "$(dboid "$UDB")" ] && ok "claim: the database with the recorded OID is dropped, and the run keeps its result" || bad "match: $out"
  out=$(unit lookup_fails)
  [[ "$out" == *"rc=1"* ]] && [[ "$out" == *"$UDB could not be dropped"* ]] \
    && ok "claim: a lookup that fails after the drop is a failure, never read as dropped" || bad "lookup fails: $out"
  [ -z "$(dboid "$UTPL")" ] && ok "claim: the template name, never made, is left alone" || bad "unit template: $(dboid "$UTPL")"
else
  bad "tests/billing_email_autopay/name_claim_copy.sh does not exist yet (the claim and drop of #740, copied)"
fi
echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
