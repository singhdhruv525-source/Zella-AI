#!/usr/bin/env bash
# The test database name claim of tests/resend_lock_order/run.sh and tests/lib/build_live.sh (CodeAnt on #740).
# Checks: a lookup that fails is never read as "no such database": run.sh (and tests/offer_code_attempts/run.sh, which
# holds the same claim) refuses and an existing database of that name
# keeps its OID (the Major: build_live used to drop and rebuild it); the same for a name that doesn't exist (nothing is
# made); a host that isn't the isolated test server is refused before any connection; a bare build_live.sh refuses a target or a template another session has claimed, and makes nothing; with the
# name in ZELLA_NAME_CLAIMED (the claiming run's own build) the check is skipped. Isolated server only (QA-1); it drops
# only the database it made, by its OID.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
ZSFX="$$_$RANDOM"; DB=zr8_claimt_$ZSFX; GONE=zr8_claimt_none_$ZSFX; TPL=zr8_claimt_tpl_$ZSFX
. "$REPO/tests/lib/isolated_guard.sh"
for n in "$DB" "$GONE" "$TPL"; do zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$n" || exit 1; done
PQ=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d postgres)
dboid() { "${PQ[@]}" -c "select oid from pg_database where datname = '$1'"; }
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
# a psql that fails the first database lookup ("select oid from pg_database ...") of a run, as a dropped connection
# would, and runs every other call (the lock session, build_live, the rest) as the real psql
REAL_PSQL=$(command -v psql); WRAP=$(mktemp -d); export ZTEST_FAILED_ONCE="$WRAP/failed"
cat > "$WRAP/psql" <<WRAPEOF
#!/usr/bin/env bash
if [[ "\$*" == *"select oid from pg_database where datname"* ]] && [ ! -e "\$ZTEST_FAILED_ONCE" ]; then
  touch "\$ZTEST_FAILED_ONCE"; echo "psql: error: connection to server failed (simulated by claim_test.sh)" >&2; exit 2
fi
exec "$REAL_PSQL" "\$@"
WRAPEOF
chmod +x "$WRAP/psql"
failing() { rm -f "$ZTEST_FAILED_ONCE"; PATH="$WRAP:$PATH" "$@"; }
[ -z "$(dboid "$DB")$(dboid "$GONE")$(dboid "$TPL")" ] || { echo "REFUSED: a test name already exists"; exit 1; }
"${PQ[@]}" -c "create database $DB" > /dev/null || { echo "FAIL could not make $DB"; exit 1; }
OID=$(dboid "$DB")
trap 'rm -rf "$WRAP"; [ -n "$OID" ] && [ "$(dboid "$DB")" = "$OID" ] && "${PQ[@]}" -c "drop database $DB with (force)" > /dev/null' EXIT

out=$(DB=$DB ZPG_TEMPLATE=$TPL failing bash "$REPO/tests/resend_lock_order/run.sh" 2>&1); rc=$?
[ $rc != 0 ] && [[ "$out" == *"REFUSED: could not check whether database $DB exists"* ]] && ok "a failed lookup refuses the run" || bad "failed lookup (rc $rc): $(echo "$out" | head -3)"
[ "$(dboid "$DB")" = "$OID" ] && ok "the existing database $DB keeps its OID: nothing dropped or rebuilt" || bad "$DB was replaced or dropped ($(dboid "$DB"), was $OID)"
[ -e "$ZTEST_FAILED_ONCE" ] && ok "the simulated failure did happen" || bad "the lookup was never failed"
[ -z "$(dboid "$TPL")" ] && ok "no template was made" || bad "a template was made"
out=$(DB=$GONE ZPG_TEMPLATE=$TPL failing bash "$REPO/tests/resend_lock_order/run.sh" 2>&1); rc=$?
[ $rc != 0 ] && [[ "$out" == *"REFUSED: could not check"* ]] && [ -z "$(dboid "$GONE")$(dboid "$TPL")" ] \
  && ok "a failed lookup on a new name refuses too, and makes nothing" || bad "new name (rc $rc): $(echo "$out" | head -3)"

# the same for tests/offer_code_attempts/run.sh (#261, on main), which holds the same claim
out=$(DB=$DB ZPG_TEMPLATE=$TPL failing bash "$REPO/tests/offer_code_attempts/run.sh" 2>&1); rc=$?
[ $rc != 0 ] && [[ "$out" == *"REFUSED: could not check whether database $DB exists"* ]] && [ -e "$ZTEST_FAILED_ONCE" ] \
  && [ "$(dboid "$DB")" = "$OID" ] && [ -z "$(dboid "$TPL")" ] \
  && ok "offer code attempts: a failed lookup refuses the run, and $DB keeps its OID" || bad "offer code attempts failed lookup (rc $rc): $(echo "$out" | head -3)"

# a host that isn't the isolated test server is refused before any connection (CodeAnt on #740): every psql call is
# logged, and none is made, so no claim session and no lookup reach that server
PLOG="$WRAP/calls"; cat > "$WRAP/psqllog" <<WRAPEOF
#!/usr/bin/env bash
echo "\$*" >> "$PLOG"; exec "$REAL_PSQL" "\$@"
WRAPEOF
chmod +x "$WRAP/psqllog"; mkdir -p "$WRAP/log"; ln -sf "$WRAP/psqllog" "$WRAP/log/psql"
for t in resend_lock_order offer_code_attempts; do
  rm -f "$PLOG"; out=$(ZPG_HOST=db.example.invalid ZPG_PORT=5432 DB=$GONE ZPG_TEMPLATE=$TPL PATH="$WRAP/log:$PATH" bash "$REPO/tests/$t/run.sh" 2>&1); rc=$?
  [ $rc != 0 ] && [[ "$out" == *"REFUSED: db.example.invalid is not a local socket directory"* ]] && [ ! -s "$PLOG" ] && [ -z "$(dboid "$GONE")$(dboid "$TPL")" ] \
    && ok "$t: a network host is refused before any connection (no psql call at all), and nothing is made" \
    || bad "$t network host (rc $rc): $(echo "$out" | head -2) psql calls: $(wc -l < "$PLOG" 2> /dev/null || echo 0)"
done

# a template that already exists while another run holds its claim (the run that has just made it, and drops it at its
# end): both suites claim the template name whether or not it exists, so they refuse at once and make nothing, and the
# template keeps its OID (CodeAnt on #740, as on #278; they used to see it there, skip the claim and build from it)
TPLX=zr8_claimt_tplx_$ZSFX; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$TPLX" || exit 1
"${PQ[@]}" -c "create database $TPLX" > /dev/null || bad "could not make $TPLX"; XOID=$(dboid "$TPLX")
coproc HOLDX { exec "${PQ[@]}"; }
echo "select pg_try_advisory_lock(hashtextextended('zella_test_db:' || '$TPLX', 0));" >&"${HOLDX[1]}"
gotx=""; read -r -t 10 gotx <&"${HOLDX[0]}"; [ "$gotx" = t ] || bad "could not take the claim on $TPLX: $gotx"
for t in resend_lock_order offer_code_attempts; do
  out=$(DB=$GONE ZPG_TEMPLATE=$TPLX bash "$REPO/tests/$t/run.sh" 2>&1); rc=$?
  [ $rc != 0 ] && [[ "$out" == *"REFUSED: another run is using the name $TPLX"* ]] && [ "$(dboid "$TPLX")" = "$XOID" ] && [ -z "$(dboid "$GONE")" ] \
    && ok "$t: an existing template another run has claimed: refused at once, nothing made, the template keeps its OID" \
    || bad "$t claimed existing template (rc $rc): $(echo "$out" | head -2); template $(dboid "$TPLX") (was $XOID); $GONE '$(dboid "$GONE")'"
done
kill "$HOLDX_PID" 2> /dev/null; wait "$HOLDX_PID" 2> /dev/null
[ "$(dboid "$TPLX")" = "$XOID" ] && "${PQ[@]}" -c "drop database $TPLX with (force)" > /dev/null

# a bare build_live.sh on a claimed name: the claim held in a session of this test, as run.sh holds it
coproc HOLD { exec "${PQ[@]}"; }
echo "select pg_try_advisory_lock(hashtextextended('zella_test_db:' || '$GONE', 0)), pg_try_advisory_lock(hashtextextended('zella_test_db:' || '$TPL', 0));" >&"${HOLD[1]}"
read -r -t 10 got <&"${HOLD[0]}"; [ "$got" = "t|t" ] || bad "could not take the claims: $got"
out=$(ZPG_TEMPLATE=$TPL bash "$REPO/tests/lib/build_live.sh" "$GONE" 2>&1); rc=$?
[ $rc != 0 ] && [[ "$out" == *"$GONE is claimed by a running test"* ]] && [ -z "$(dboid "$GONE")" ] \
  && ok "a bare build_live refuses a claimed target and makes nothing" || bad "claimed target (rc $rc): $out"
out=$(ZPG_TEMPLATE=$TPL bash "$REPO/tests/lib/build_live.sh" "$DB" 2>&1); rc=$?
[ $rc != 0 ] && [[ "$out" == *"$TPL is claimed by a running test"* ]] && [ "$(dboid "$DB")" = "$OID" ] && [ -z "$(dboid "$TPL")" ] \
  && ok "a bare build_live refuses a claimed template, and leaves its target as it was" || bad "claimed template (rc $rc): $out"
# the claiming run's own build names what it holds: the check is skipped for exactly those names (a third name, not
# claimed, is checked as usual: here the run is stopped by the claimed template before anything is dropped)
out=$(ZELLA_NAME_CLAIMED="$GONE" ZPG_TEMPLATE=$TPL bash "$REPO/tests/lib/build_live.sh" "$GONE" 2>&1); rc=$?
[ $rc != 0 ] && [[ "$out" == *"$TPL is claimed"* && "$out" != *"$GONE is claimed"* ]] && [ -z "$(dboid "$GONE")" ] \
  && ok "ZELLA_NAME_CLAIMED skips only the names given" || bad "own names (rc $rc): $out"
kill "$HOLD_PID" 2> /dev/null; wait "$HOLD_PID" 2> /dev/null

echo "$passes passed, $fails failed"; [ $fails = 0 ]
