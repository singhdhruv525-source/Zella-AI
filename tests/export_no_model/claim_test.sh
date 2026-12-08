#!/usr/bin/env bash
# The test database names of tests/export_no_model/run.sh (CodeAnt nitpick on #283). Checks:
#   - the template name is claimed whether or not it exists: while another run holds the claim on a template that
#     already exists (a run that has just made it and will drop it at its end), run.sh refuses at once, and builds,
#     drops and makes nothing (it used to see the template as already there, skip the claim, and build from it);
#   - a build that makes the database and the template and then fails leaves neither behind: run.sh records both by OID
#     (they are its own: it claimed both names) and drops them on exit (it used to exit before recording them, so its
#     cleanup kept both).
# Isolated server only (QA-1). Made-up names, unique to this run; it drops only databases under those names.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
ZSFX=${ZSFX:-$$_$RANDOM}; [[ "$ZSFX" =~ ^[a-z0-9_]+$ ]] || { echo "REFUSED: ZSFX $ZSFX"; exit 1; }; DB=zenm_cl_$ZSFX; TPL=zenm_cl_tpl_$ZSFX; DB2=zenm_cl_b_$ZSFX; TPL2=zenm_cl_tplb_$ZSFX
. "$REPO/tests/lib/isolated_guard.sh"
for n in "$DB" "$TPL" "$DB2" "$TPL2"; do zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$n" || exit 1; done
PQ=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d postgres)
dboid() { "${PQ[@]}" -c "select oid from pg_database where datname = '$1'"; }
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
for n in "$DB" "$TPL" "$DB2" "$TPL2"; do [ -z "$(dboid "$n")" ] || { echo "REFUSED: $n already exists"; exit 1; }; done
WRAP=$(mktemp -d)
# every name here is this test's own (unique to this run): whatever is left under them is dropped, a template unmarked first
cleanup() { local n; kill "${HOLD_PID:-}" 2> /dev/null; rm -rf "$WRAP"
  for n in "$DB" "$TPL" "$DB2" "$TPL2"; do
    [ -n "$(dboid "$n")" ] || continue
    "${PQ[@]}" -c "alter database \"$n\" is_template false" -c "drop database \"$n\" with (force)" > /dev/null || echo "cleanup: could not drop $n" >&2
  done; }
trap cleanup EXIT

# 1. the template already exists and another run holds its claim (as a run that made it holds it until it drops it)
"${PQ[@]}" -c "create database \"$TPL\"" > /dev/null || { echo "FAIL could not make $TPL"; exit 1; }
TOID=$(dboid "$TPL")
coproc HOLD { exec "${PQ[@]}"; }
echo "select pg_try_advisory_lock(hashtextextended('zella_test_db:' || '$TPL', 0));" >&"${HOLD[1]}"
got=""; read -r -t 10 got <&"${HOLD[0]}"; [ "$got" = t ] || { echo "FAIL could not take the claim on $TPL: $got"; exit 1; }
out=$(DB=$DB ZPG_TEMPLATE=$TPL timeout 300 bash "$REPO/tests/export_no_model/run.sh" 2>&1); rc=$?
[ $rc != 0 ] && [[ "$out" == *"REFUSED: another run is using the name $TPL"* ]] \
  && ok "an existing template another run has claimed: run.sh refuses" || bad "claimed existing template (rc $rc): $(echo "$out" | head -3)"
[ "$(dboid "$TPL")" = "$TOID" ] && [ -z "$(dboid "$DB")" ] \
  && ok "and builds nothing: the template keeps its OID, no database is made" || bad "the template is $(dboid "$TPL") (was $TOID), $DB is '$(dboid "$DB")'"
kill "$HOLD_PID" 2> /dev/null; wait "$HOLD_PID" 2> /dev/null; HOLD_PID=""

# 2. a build that makes the database and the template, then fails: the last step of tests/lib/build_live.sh (the copy of
#    the template into the database) runs, and its psql then reports a failure, as a dropped connection would
REAL_PSQL=$(command -v psql)
cat > "$WRAP/psql" <<WRAPEOF
#!/usr/bin/env bash
"$REAL_PSQL" "\$@"; rc=\$?
if [[ "\$*" == *"create database \\"$DB2\\" template $TPL2"* ]]; then echo "psql: error: connection lost (simulated by tests/export_no_model/claim_test.sh)" >&2; exit 2; fi
exit \$rc
WRAPEOF
chmod +x "$WRAP/psql"
out=$(DB=$DB2 ZPG_TEMPLATE=$TPL2 PATH="$WRAP:$PATH" timeout 600 bash "$REPO/tests/export_no_model/run.sh" 2>&1); rc=$?
[ $rc != 0 ] && [[ "$out" == *"FAIL build"* ]] && ok "a build that fails after making both: the run fails" || bad "failed build (rc $rc): $(echo "$out" | tail -3)"
[[ "$out" != *"no recorded OID"* ]] && [ -z "$(dboid "$DB2")" ] && [ -z "$(dboid "$TPL2")" ] \
  && ok "and leaves neither the database nor the template it made" \
  || bad "left behind: $DB2 '$(dboid "$DB2")', $TPL2 '$(dboid "$TPL2")': $(echo "$out" | grep -m2 cleanup)"

# 3. a database the run made but could not drop fails the run (as on #291): the drop of the run's database reports a
#    failure and runs nothing; the run must exit non-zero, say "FAIL cleanup" and never "ALL PASSED"
DB3=zenm_cl_c_$ZSFX; TPL3=zenm_cl_tplc_$ZSFX; NAMES3=("$DB3" "$TPL3")
for n in "${NAMES3[@]}"; do zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$n" || exit 1; [ -z "$(dboid "$n")" ] || { echo "REFUSED: $n already exists"; exit 1; }; done
cleanup3() { local n; for n in "${NAMES3[@]}"; do [ -n "$(dboid "$n")" ] || continue
  "${PQ[@]}" -c "alter database \"$n\" is_template false" -c "drop database \"$n\" with (force)" > /dev/null || echo "cleanup: could not drop $n" >&2; done; }
trap 'cleanup; cleanup3' EXIT
cat > "$WRAP/psql" <<WRAPEOF
#!/usr/bin/env bash
if [[ "\$*" == *'drop database "$DB3" with'* ]]; then echo "psql: error: connection lost (simulated by tests/export_no_model/claim_test.sh)" >&2; exit 2; fi
exec "$REAL_PSQL" "\$@"
WRAPEOF
chmod +x "$WRAP/psql"
out=$(DB=$DB3 ZPG_TEMPLATE=$TPL3 PATH="$WRAP:$PATH" timeout 900 bash "$REPO/tests/export_no_model/run.sh" 2>&1); rc=$?
[ $rc != 0 ] && [[ "$out" == *"FAIL cleanup: could not drop $DB3"* ]] && [[ "$out" != *"ALL PASSED"* ]] \
  && ok "a database the run made but could not drop: the run fails (rc $rc)" || bad "a failed drop (rc $rc): $(echo "$out" | grep -E 'cleanup|passed,|ALL PASSED' | head -3)"
[ -z "$(dboid "$TPL3")" ] && ok "and the template it made is still dropped" || bad "the template $TPL3 was left behind"

echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
