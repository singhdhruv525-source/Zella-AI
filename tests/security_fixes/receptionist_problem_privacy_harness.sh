#!/usr/bin/env bash
# The harness of tests/security_fixes/receptionist_problem_privacy.sh (CodeAnt nitpick on #291): a test database the
# run made but could not drop fails the run. The drop of the run's database is made to fail (psql reports an error for
# that one statement and runs nothing); every other call runs as the real psql. The run must exit non-zero and say
# "FAIL cleanup"; it used to warn and pass. $1 (optional) the suite to run, for example an older copy of it.
# Isolated server only (QA-1). Made-up names, unique to this run; it drops only databases under those names, a template
# unmarked first.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; SUITE=${1:-$REPO/tests/security_fixes/receptionist_problem_privacy.sh}
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
ZSFX=${ZSFX:-$$_$RANDOM}; [[ "$ZSFX" =~ ^[a-z0-9_]+$ ]] || { echo "REFUSED: ZSFX $ZSFX"; exit 1; }; DB=zrecerr_h_$ZSFX; TPL=zrecerr_htpl_$ZSFX
. "$REPO/tests/lib/isolated_guard.sh"
for n in "$DB" "$TPL"; do zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$n" || exit 1; done
PQ=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d postgres)
dboid() { "${PQ[@]}" -c "select oid from pg_database where datname = '$1'"; }
# by psql's exit status: a lookup that failed answers nothing, which never reads as "gone" or "there"
gone() { local o; o=$(dboid "$1") && [ -z "$o" ]; }
there() { local o; o=$(dboid "$1") && [ -n "$o" ]; }
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
for n in "$DB" "$TPL"; do gone "$n" || { echo "REFUSED: $n already exists, or could not be checked"; exit 1; }; done
WRAP=$(mktemp -d)
# the names are this run's own (absent at the start); anything left, or that can't be checked, fails the harness
cleanup() { local n o rc=0; rm -rf "$WRAP"
  for n in "$DB" "$TPL"; do
    o=$(dboid "$n") || { echo "FAIL cleanup: could not check $n"; rc=1; continue; }
    [ -n "$o" ] || continue
    "${PQ[@]}" -c "alter database \"$n\" is_template false" -c "drop database \"$n\" with (force)" > /dev/null \
      || { echo "FAIL cleanup: could not drop $n"; rc=1; continue; }
    gone "$n" || { echo "FAIL cleanup: $n is still there, or could not be checked"; rc=1; }
  done; return $rc; }
trap 'cleanup || exit 1' EXIT
REAL_PSQL=$(command -v psql)
cat > "$WRAP/psql" <<WRAPEOF
#!/usr/bin/env bash
if [[ "\$*" == *'drop database "$DB" with'* ]]; then echo "psql: error: connection lost (simulated by receptionist_problem_privacy_harness.sh)" >&2; exit 2; fi
exec "$REAL_PSQL" "\$@"
WRAPEOF
chmod +x "$WRAP/psql"
out=$(ZTEST_DB=$DB ZPG_TEMPLATE=$TPL PATH="$WRAP:$PATH" timeout 1200 bash "$SUITE" 2>&1); rc=$?
[[ "$out" == *"passed, 0 failed"* ]] || [[ "$out" == *"FAIL cleanup"* ]] || bad "the suite did not reach its end: $(echo "$out" | grep -m3 -E '^FAIL|REFUSED')"
[ $rc != 0 ] && [[ "$out" == *"FAIL cleanup: $DB could not be dropped"* ]] \
  && ok "a database the run made but could not drop: the run fails (rc $rc)" || bad "a failed drop (rc $rc): $(echo "$out" | grep -E 'cleanup|passed,|ALL PASSED' | head -3)"
[[ "$out" != *"ALL PASSED"* ]] && ok "and never says ALL PASSED" || bad "it said ALL PASSED with $DB left behind"
there "$DB" && gone "$TPL" && ok "only the database whose drop failed is left (this harness drops it); the template was dropped" \
  || bad "left: $DB '$(dboid "$DB")', $TPL '$(dboid "$TPL")'"

# the drop works, but the check after it fails (the lookup errors and answers nothing): the run must fail, never read the
# empty answer as "dropped" (CodeAnt nitpick on #291)
"${PQ[@]}" -c "drop database if exists \"$DB\" with (force)" > /dev/null
export ZH_DROPPED="$WRAP/dropped"; rm -f "$ZH_DROPPED"
cat > "$WRAP/psql" <<WRAPEOF
#!/usr/bin/env bash
if [ -e "\$ZH_DROPPED" ] && [[ "\$*" == *"select oid from pg_database where datname = '$DB'"* ]]; then
  echo "psql: error: connection lost (simulated by receptionist_problem_privacy_harness.sh)" >&2; exit 2; fi
"$REAL_PSQL" "\$@"; rc=\$?
[[ "\$*" == *'drop database "$DB" with'* ]] && [ \$rc = 0 ] && touch "\$ZH_DROPPED"
exit \$rc
WRAPEOF
chmod +x "$WRAP/psql"
out=$(ZTEST_DB=$DB ZPG_TEMPLATE=$TPL PATH="$WRAP:$PATH" timeout 1200 bash "$SUITE" 2>&1); rc=$?
[ $rc != 0 ] && [[ "$out" == *"FAIL cleanup: $DB could not be checked after the drop"* ]] && [[ "$out" != *"ALL PASSED"* ]] && [ -e "$ZH_DROPPED" ] \
  && ok "a drop whose check afterwards fails: the run fails (rc $rc), never reads the empty answer as dropped" \
  || bad "a failed check after the drop (rc $rc): $(echo "$out" | grep -E 'cleanup|passed,|ALL PASSED' | head -3)"
gone "$DB" && gone "$TPL" && ok "and the drop itself did happen: nothing is left" || bad "left after the second case: '$(dboid "$DB")' '$(dboid "$TPL")'"

echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
