#!/usr/bin/env bash
# The harness of tests/one_callback_per_transfer/run.sh (CodeAnt on #278). $1 (optional) another suite with the same
# harness, for example tests/emergency_callback_late_failure/run.sh. Checks:
#   - the template name is claimed whether or not it exists: while another run holds the claim on a template that
#     already exists (a run that has just made it, and drops it at its end), the suite refuses at once and builds,
#     drops and makes nothing (it used to see the template as already there, skip the claim, and build from it);
#   - a structure fingerprint that can't be read fails the run loudly: psql failing on sql/live/fingerprint.sql, or
#     answering nothing, is reported as a failure and the run exits non-zero (an empty answer used to hash like any
#     other, so two failed fingerprints matched and the rollback checks passed);
#   - an extra database (_w) that tests/lib/build_live.sh has made is dropped at exit even when the run stops before it
#     recorded its OID: the lookup right after the build fails, the run exits there, and nothing of it is left behind
#     (reviews of #292: the extras were recorded only by that lookup, so such a run left _w behind).
# Isolated server only (QA-1). Made-up names, unique to this run; it drops only databases under those names.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; SUITE=${1:-$REPO/tests/one_callback_per_transfer/run.sh}
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
ZSFX="$$_$RANDOM"; DB=zth_$ZSFX; TPL=zth_tpl_$ZSFX; DB2=zth_b_$ZSFX; TPL2=zth_tplb_$ZSFX; DB3=zth_c_$ZSFX; TPL3=zth_tplc_$ZSFX
NAMES=("$DB" "${DB}_w" "${DB}_c" "$TPL" "$DB2" "${DB2}_w" "${DB2}_c" "$TPL2" "$DB3" "${DB3}_w" "${DB3}_c" "$TPL3")
. "$REPO/tests/lib/isolated_guard.sh"
for n in "${NAMES[@]}"; do zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$n" || exit 1; done
PQ=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d postgres)
dboid() { "${PQ[@]}" -c "select oid from pg_database where datname = '$1'"; }
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
for n in "${NAMES[@]}"; do [ -z "$(dboid "$n")" ] || { echo "REFUSED: $n already exists"; exit 1; }; done
WRAP=$(mktemp -d)
# every name here is this test's own (unique to this run): whatever is left under them is dropped, a template unmarked first
cleanup() { local n; kill "${HOLD_PID:-}" 2> /dev/null; rm -rf "$WRAP"
  for n in "${NAMES[@]}"; do
    [ -n "$(dboid "$n")" ] || continue
    "${PQ[@]}" -c "alter database \"$n\" is_template false" -c "drop database \"$n\" with (force)" > /dev/null || echo "cleanup: could not drop $n" >&2
  done; }
trap cleanup EXIT

# 1. the template already exists and another session holds its claim (as the run that made it holds it until it drops it)
"${PQ[@]}" -c "create database \"$TPL\"" > /dev/null || { echo "FAIL could not make $TPL"; exit 1; }
TOID=$(dboid "$TPL")
coproc HOLD { exec "${PQ[@]}"; }
echo "select pg_try_advisory_lock(hashtextextended('zella_test_db:' || '$TPL', 0));" >&"${HOLD[1]}"
got=""; read -r -t 10 got <&"${HOLD[0]}"; [ "$got" = t ] || { echo "FAIL could not take the claim on $TPL: $got"; exit 1; }
out=$(ZTEST_DB=$DB ZPG_TEMPLATE=$TPL timeout 600 bash "$SUITE" 2>&1); rc=$?
[ $rc != 0 ] && [[ "$out" == *"REFUSED: another run is using the name $TPL"* ]] \
  && ok "an existing template another run has claimed: the suite refuses" || bad "claimed existing template (rc $rc): $(echo "$out" | head -3)"
[ "$(dboid "$TPL")" = "$TOID" ] && [ -z "$(dboid "$DB")$(dboid "${DB}_w")" ] \
  && ok "and builds nothing: the template keeps its OID, no database is made" || bad "the template is $(dboid "$TPL") (was $TOID); ${DB}_w '$(dboid "${DB}_w")'"
kill "$HOLD_PID" 2> /dev/null; wait "$HOLD_PID" 2> /dev/null; HOLD_PID=""
"${PQ[@]}" -c "drop database \"$TPL\"" > /dev/null

# 2. the fingerprint can't be read: psql fails on sql/live/fingerprint.sql (a), or answers nothing (b); every other call
#    runs as the real psql
REAL_PSQL=$(command -v psql)
for mode in fails empty; do
  if [ $mode = fails ]; then body='echo "psql: error: connection lost (simulated by harness_test.sh)" >&2; exit 2'; else body='exit 0'; fi
  cat > "$WRAP/psql" <<WRAPEOF
#!/usr/bin/env bash
if [[ "\$*" == *"live/fingerprint.sql"* ]]; then $body; fi
exec "$REAL_PSQL" "\$@"
WRAPEOF
  chmod +x "$WRAP/psql"
  out=$(ZTEST_DB=$DB2 ZPG_TEMPLATE=$TPL2 PATH="$WRAP:$PATH" timeout 900 bash "$SUITE" 2>&1); rc=$?
  [ $rc != 0 ] && [[ "$out" == *"FAIL the structure fingerprint could not be read"* ]] \
    && ok "a fingerprint that $( [ $mode = fails ] && echo "psql fails to read" || echo "comes back empty"): the run fails loudly (rc $rc)" \
    || bad "fingerprint $mode (rc $rc): $(echo "$out" | grep -m3 -E 'FAIL|passed,')"
  [ -z "$(dboid "$DB2")$(dboid "${DB2}_w")$(dboid "$TPL2")" ] || bad "fingerprint $mode: the run left a database behind"
done

# 3. the run stops right after build_live.sh made ${DB3}_w, before it recorded that database's OID: the wrapper fails the
#    fourth lookup of ${DB3}_w (the claim's "does it exist", the one right after the run's own create, build_live.sh's
#    own record of what it made, then the run's own lookup right after the build), the run exits there, and the exit
#    cleanup must still drop ${DB3}_w
COUNT=$WRAP/lookups3; : > "$COUNT"
cat > "$WRAP/psql" <<WRAPEOF
#!/usr/bin/env bash
if [[ "\$*" == *"select oid from pg_database where datname = '${DB3}_w'"* ]]; then
  echo x >> "$COUNT"
  if [ "\$(wc -l < "$COUNT")" = 4 ]; then echo "psql: error: connection lost (simulated by harness_test.sh)" >&2; exit 2; fi
fi
exec "$REAL_PSQL" "\$@"
WRAPEOF
chmod +x "$WRAP/psql"
out=$(ZTEST_DB=$DB3 ZPG_TEMPLATE=$TPL3 PATH="$WRAP:$PATH" timeout 900 bash "$SUITE" 2>&1); rc=$?
[ "$(wc -l < "$COUNT")" -ge 4 ] && [ $rc != 0 ] && [ -z "$(dboid "${DB3}_w")$(dboid "$DB3")$(dboid "$TPL3")" ] \
  && ok "a run that stops before recording ${DB3}_w after its build: it fails and leaves nothing behind" \
  || bad "an unrecorded extra (rc $rc, lookups $(wc -l < "$COUNT")): left '$(dboid "${DB3}_w")' '$(dboid "$DB3")' '$(dboid "$TPL3")': $(echo "$out" | grep -m3 -E 'FAIL|cleanup')"

echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
