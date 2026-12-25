#!/usr/bin/env bash
# The name claim of tests/security_fixes/receptionist_problem_privacy.sh (CodeAnt on #291: a template that already
# existed wasn't claimed, and the suite's own advisory lock wasn't build_live.sh's, so another builder could drop or
# rebuild a database mid-run). With a template passed in ZPG_TEMPLATE that already exists:
#   A. a current one (just built by build_live.sh) is used: while the run builds, one live session holds the claims on
#      both names, ZELLA_NAME_CLAIMED names both and ZELLA_NAME_CLAIM_PID is that session; after the build, while the
#      suite runs, another build_live.sh naming the template (not this run's) is refused at once ("claimed by a running
#      test", main's build_live.sh with #740) and changes nothing; the run passes, the template is kept (same OID, same
#      fingerprint), its database dropped;
#   B. one whose name another session has claimed is refused, nothing made, the template untouched;
#   C. a stale one (its build fingerprint isn't today's) is refused, never rebuilt: same OID, same fingerprint.
# The suite's file is applied, so the suite has two parts (tests/lib/own_state.sh); each case here runs the part on
# production now alone (NOW=1), the one that builds from the template, under this test's names (ZRECERR_DB).
# $1 (optional) the suite to run, for example an older copy of it. Isolated server only (QA-1). Made-up names, unique
# to this run; it drops only databases under those names, each checked first not to exist.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; SUITE=${1:-$REPO/tests/security_fixes/receptionist_problem_privacy.sh}
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
ZSFX=${ZSFX:-$$_$RANDOM}; [[ "$ZSFX" =~ ^[a-z0-9_]+$ ]] || { echo "REFUSED: ZSFX $ZSFX"; exit 1; }
DB=zrecerr_c_$ZSFX; TPL=zrecerr_ctpl_$ZSFX
. "$REPO/tests/lib/isolated_guard.sh"
for n in "$DB" "$TPL"; do zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$n" || exit 1; done
PQ=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d postgres)
dboid() { "${PQ[@]}" -c "select oid from pg_database where datname = '$1'"; }
gone() { local o; o=$(dboid "$1") && [ -z "$o" ]; }   # by psql's exit status: a failed lookup never reads as "gone"
fpr() { "${PQ[@]}" -c "select shobj_description(oid, 'pg_database') from pg_database where datname = '$1'"; }
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
for n in "$DB" "$TPL"; do o=$(dboid "$n") && [ -z "$o" ] || { echo "REFUSED: $n already exists, or could not be checked"; exit 1; }; done
WRAP=$(mktemp -d); export ZH_LOCKS="$WRAP/locks" ZH_SEEN="$WRAP/seen"; mkdir -p "$ZH_LOCKS"
TPL_OID=""; HOLD_PID=""
cleanup() { local n o rc=0
  [ -n "$HOLD_PID" ] && kill "$HOLD_PID" 2> /dev/null
  for n in "$DB" "$TPL"; do
    o=$(dboid "$n") || { echo "FAIL cleanup: could not check $n"; rc=1; continue; }
    [ -n "$o" ] || continue
    # the template only by the OID this test built; the database is this run's name, absent at the start
    [ "$n" = "$TPL" ] && [ "$o" != "$TPL_OID" ] && { echo "FAIL cleanup: $TPL is not the template this test built (OID $o); kept"; rc=1; continue; }
    "${PQ[@]}" -c "drop database \"$n\" with (force)" > /dev/null || { echo "FAIL cleanup: could not drop $n"; rc=1; continue; }
    o=$(dboid "$n") && [ -z "$o" ] || { echo "FAIL cleanup: $n is still there, or could not be checked"; rc=1; }
  done
  rm -rf "$WRAP"; return $rc; }
trap 'cleanup || exit 1' EXIT

# the template, built by build_live.sh itself (a target equal to its template builds the template only)
ZPG_LOCK_DIR="$WRAP/build" ZPG_TEMPLATE=$TPL bash "$REPO/tests/lib/build_live.sh" "$TPL" > /dev/null 2>&1 || { echo "FAIL could not build template $TPL"; exit 1; }
TPL_OID=$(dboid "$TPL") && [ -n "$TPL_OID" ] || { echo "FAIL template $TPL was not recorded"; exit 1; }
FP=$(fpr "$TPL") && [[ "$FP" =~ ^[0-9a-f]{12}$ ]] || { echo "FAIL template $TPL has no fingerprint"; exit 1; }

# A. psql as seen by the run: when build_live.sh copies the template, what holds the names is written down
REAL_PSQL=$(command -v psql)
cat > "$WRAP/psql" <<WRAPEOF
#!/usr/bin/env bash
if [[ "\$*" == *'create database "$DB" template'* ]] && [ ! -e "\$ZH_SEEN" ]; then
  held=\$("$REAL_PSQL" -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "select count(*) from (values ('$DB'), ('$TPL')) v(n) join pg_locks l on l.locktype = 'advisory' and l.granted and l.objsubid = 1 and l.pid = \${ZELLA_NAME_CLAIM_PID:-0} and l.classid = ((hashtextextended('zella_test_db:' || v.n, 0) >> 32) & 4294967295)::oid and l.objid = (hashtextextended('zella_test_db:' || v.n, 0) & 4294967295)::oid")
  echo "claimed=\${ZELLA_NAME_CLAIMED:-}|pid=\${ZELLA_NAME_CLAIM_PID:-}|held=\$held" > "\$ZH_SEEN"
fi
# after the build, when the suite first reads the status function's fingerprint (production now: nothing is applied):
# another builder, outside this run's claim, asks build_live.sh for the template; it must be refused at once, while the
# run still holds the name
if [[ "\$*" == *"md5(pg_get_functiondef('public.zella_assistant_delivery_status(uuid)'"* ]] && [ ! -e "\$ZH_SEEN.locks" ]; then
  touch "\$ZH_SEEN.locks"
  o=\$(env -u ZELLA_NAME_CLAIMED -u ZELLA_NAME_CLAIM_PID -u ZELLA_NAME_CLAIM_APP -u ZELLA_NAME_CLAIM_OIDS -u ZELLA_NAME_KEEP_TEMPLATE \
       ZPG_TEMPLATE=$TPL timeout 60 bash "$REPO/tests/lib/build_live.sh" $TPL 2>&1); orc=\$?
  echo "other=\$orc|\$(echo "\$o" | head -1)" > "\$ZH_SEEN.locks"
fi
exec "$REAL_PSQL" "\$@"
WRAPEOF
chmod +x "$WRAP/psql"
run() { NOW=1 ZRECERR_DB=$DB ZPG_TEMPLATE=$TPL ZPG_LOCK_DIR=$ZH_LOCKS PATH="$WRAP:$PATH" timeout 1200 bash "$SUITE" 2>&1; }
out=$(run); rc=$?
seen=$(cat "$ZH_SEEN" 2> /dev/null); seenlocks=$(cat "$ZH_SEEN.locks" 2> /dev/null)
[ $rc = 0 ] && [[ "$out" == *"ALL PASSED"* ]] && ok "A. a current template passed in: the run passes" || bad "A. the run with a current template (rc $rc): $(echo "$out" | grep -m3 -E '^FAIL|REFUSED')"
[[ "$seen" == "claimed=$DB $TPL|pid="* ]] && ok "A. ZELLA_NAME_CLAIMED names the database and the template" || bad "A. what build_live.sh was told: '${seen:-nothing seen}'"
[[ "$seen" =~ \|pid=[0-9]+\|held=2$ ]] && ok "A. ZELLA_NAME_CLAIM_PID is a live session that holds both claims" || bad "A. the claim session: '${seen:-nothing seen}'"
[[ "$seenlocks" =~ ^other=[1-9][0-9]*\|.*"$TPL is claimed by a running test" ]] \
  && ok "A. while the suite runs, another build of the template is refused at once (claimed by a running test)" || bad "A. another build of the template during the run: '${seenlocks:-nothing seen}'"
[ "$(dboid "$TPL")" = "$TPL_OID" ] && [ "$(fpr "$TPL")" = "$FP" ] && ok "A. the template is kept as it was (same OID and fingerprint)" || bad "A. the template changed: OID '$(dboid "$TPL")' (was $TPL_OID), fingerprint '$(fpr "$TPL")'"
gone "$DB" && ok "A. the run's database is dropped" || bad "A. $DB is left"

# B. another session holds the template's claim
rm -f "$ZH_SEEN" "$ZH_SEEN.locks"
coproc HOLD { exec "$REAL_PSQL" -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres; }; HOLD_PID=$HOLD_PID
echo "select pg_try_advisory_lock(hashtextextended('zella_test_db:' || '$TPL', 0));" >&"${HOLD[1]}"; read -r -t 10 got <&"${HOLD[0]}"
[ "$got" = t ] || bad "B. could not take the template's claim for the test"
out=$(run); rc=$?
[ $rc != 0 ] && [[ "$out" == *"REFUSED: another run is using the name $TPL"* ]] && [[ "$out" != *"ALL PASSED"* ]] \
  && ok "B. a template another session has claimed: refused (rc $rc)" || bad "B. a claimed template (rc $rc): $(echo "$out" | grep -m3 -E '^FAIL|REFUSED|passed,')"
gone "$DB" && [ ! -e "$ZH_SEEN" ] && ok "B. nothing was built" || bad "B. it built: $DB '$(dboid "$DB")'"
[ "$(dboid "$TPL")" = "$TPL_OID" ] && [ "$(fpr "$TPL")" = "$FP" ] && ok "B. the template is untouched" || bad "B. the template changed: OID '$(dboid "$TPL")'"
kill "$HOLD_PID" 2> /dev/null; wait "$HOLD_PID" 2> /dev/null; HOLD_PID=""

# C. a stale template: build_live.sh would drop and rebuild it, so the run refuses
"${PQ[@]}" -c "comment on database \"$TPL\" is '000000000000'" > /dev/null || bad "C. could not mark the template stale"
out=$(run); rc=$?
[ $rc != 0 ] && [[ "$out" == *"REFUSED: the template $TPL is stale"* ]] && [[ "$out" != *"ALL PASSED"* ]] \
  && ok "C. a stale template passed in: refused (rc $rc)" || bad "C. a stale template (rc $rc): $(echo "$out" | grep -m3 -E '^FAIL|REFUSED|passed,')"
[ "$(dboid "$TPL")" = "$TPL_OID" ] && [ "$(fpr "$TPL")" = 000000000000 ] && ok "C. and it was never rebuilt (same OID, same stale mark)" || bad "C. the template was rebuilt: OID '$(dboid "$TPL")' (was $TPL_OID), fingerprint '$(fpr "$TPL")'"
gone "$DB" && ok "C. nothing was built" || bad "C. it built $DB"
# a suite that rebuilt it anyway (an older copy) made a new database under this test's run-unique template name: it is
# recorded as this test's, so the cleanup still drops it
o=$(dboid "$TPL") && [ -n "$o" ] && TPL_OID=$o

echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
