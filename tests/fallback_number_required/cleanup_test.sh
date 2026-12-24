#!/usr/bin/env bash
# The cleanup of tests/fallback_number_required/run.sh, which is tests/lib/name_claim.sh's (#740, on main; CodeAnt on
# #681). Checks, through the suite itself:
#   - the OID check and the drop are one step: when the run's database is dropped and made again under the same name
#     just before the run's cleanup renames it for the drop (another session, simulated here), the database now under
#     the name is kept, never dropped, and the run fails, naming it;
#   - a database the run made but could not drop fails the run;
#   - when the run's claim session has ended before the drop and another run has claimed the name since, the database
#     is kept (never dropped from under that run) and the run fails.
# When an inner run doesn't behave as expected, its last lines are printed (a REFUSED or a failed build shows).
# $1 (optional) the suite to run, for example an older copy of it. Isolated server only (QA-1). Made-up names, unique
# to this run. What the runs leave behind is dropped with the library's own zclaim_drop (the same one-step drop), each by
# the OID this test saw; a drop that fails, or anything left under this test's names, fails the test.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; SUITE=${1:-$REPO/tests/fallback_number_required/run.sh}
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
export BEFORE=1   # the suite as one run (its first part, tests/lib/own_state.sh), so one database and one template per case
ZSFX=${ZSFX:-$$_$RANDOM}; [[ "$ZSFX" =~ ^[a-z0-9_]+$ ]] || { echo "REFUSED: ZSFX $ZSFX"; exit 1; }
DB=zr12_cl_$ZSFX; TPL=zr12_cl_tpl_$ZSFX; DB2=zr12_cl_b_$ZSFX; TPL2=zr12_cl_tplb_$ZSFX; DB3=zr12_cl_c_$ZSFX; TPL3=zr12_cl_tplc_$ZSFX
. "$REPO/tests/lib/isolated_guard.sh"
for n in "$DB" "$TPL" "$DB2" "$TPL2" "$DB3" "$TPL3"; do zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$n" || exit 1; done
PQ=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d postgres)
dboid() { "${PQ[@]}" -c "select oid from pg_database where datname = '$1'"; }
# the library's drop, for this test's own leftovers (sourcing it makes nothing; this test claims no name, so a drop goes
# ahead only while no other session holds the name's claim, and only for the recorded OID)
. "$REPO/tests/lib/name_claim.sh"
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
for n in "$DB" "$TPL" "$DB2" "$TPL2" "$DB3" "$TPL3"; do [ -z "$(dboid "$n")" ] || { echo "REFUSED: $n already exists"; exit 1; }; done
WRAP=$(mktemp -d); HOLDER_APP="zr12_cl_hold_$ZSFX"
# what the runs leave behind, as "name oid", each recorded when this test saw it made or kept
LEFT=()
# the inner run's last lines, when it didn't do what the check expected
tail_of() { echo; echo "  --- last lines of the run (rc $2) ---"; echo "$1" | tail -n 25 | sed 's/^/  | /'; }
stop_holder() { "${PQ[@]}" -c "select pg_terminate_backend(pid) from pg_stat_activity where application_name = '$HOLDER_APP'" > /dev/null 2>&1; }
# every name here is this test's own (unique to this run). The claim this test took for case 3 is let go first; each
# database a run left behind is dropped with zclaim_drop by the OID this test recorded; a failed drop, or anything still
# under this test's names, fails the test
cleanup() { local rc=$? e left
  stop_holder; rm -rf "$WRAP"
  ZCLAIM_FAILS=$(mktemp)
  for e in "${LEFT[@]}"; do zclaim_drop "${e% *}" "${e#* }" 0; done
  [ -s "$ZCLAIM_FAILS" ] && rc=1; rm -f "$ZCLAIM_FAILS"
  left=$("${PQ[@]}" -c "select string_agg(datname, ' ') from pg_database where datname like 'zr12\_cl\_%' and strpos(datname, '$ZSFX') > 0") || left="(the check failed)"
  [ -z "$left" ] || { echo "FAIL cleanup: left behind, drop by hand: $left"; rc=1; }
  exit $rc; }
trap cleanup EXIT
REAL_PSQL=$(command -v psql)

# 1. just before the run's cleanup drops (or renames) its database by name, another session drops it and makes a new
#    one under that name: the new one must be kept
cat > "$WRAP/psql" <<WRAPEOF
#!/usr/bin/env bash
if [ ! -e "$WRAP/swapped" ] && { [[ "\$*" == *'drop database "$DB" with'* ]] || [[ "\$*" == *"rename to %I', '$DB'"* ]]; }; then
  touch "$WRAP/swapped"
  "$REAL_PSQL" -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c 'drop database "$DB" with (force)' -c 'create database "$DB"' > /dev/null
  "$REAL_PSQL" -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "select oid from pg_database where datname = '$DB'" > "$WRAP/other_oid"
fi
exec "$REAL_PSQL" "\$@"
WRAPEOF
chmod +x "$WRAP/psql"
out=$(ZSFX=${ZSFX}_a DB=$DB ZPG_TEMPLATE=$TPL PATH="$WRAP:$PATH" timeout 1500 bash "$SUITE" 2>&1); rc=$?
other=$(cat "$WRAP/other_oid" 2> /dev/null)
[ -n "$other" ] && LEFT+=("$DB $other")
[ -e "$WRAP/swapped" ] && [ -n "$other" ] || bad "the swap never ran$(tail_of "$out" $rc)"
[ -n "$other" ] && [ "$(dboid "$DB")" = "$other" ] && ok "a database made again under the run's name before its drop is kept (OID $other)" \
  || bad "the database made again under $DB was dropped (it had OID $other; now '$(dboid "$DB")')$(tail_of "$out" $rc)"
[ $rc != 0 ] && [[ "$out" == *"FAIL cleanup: $DB is not the database this run made"* ]] && ok "and the run fails (rc $rc), naming it" \
  || bad "a replaced database must fail the run$(tail_of "$out" $rc)"
[ -z "$(dboid "$TPL")" ] && ok "and the template the run made is still dropped" || bad "the template $TPL was left behind"

# 2. the drop of the run's database fails (psql reports an error for it and runs nothing): the run fails
cat > "$WRAP/psql" <<WRAPEOF
#!/usr/bin/env bash
if [[ "\$*" == *'drop database "${DB2}_zd'* ]]; then
  echo "psql: error: connection lost (simulated by tests/fallback_number_required/cleanup_test.sh)" >&2; exit 2
fi
exec "$REAL_PSQL" "\$@"
WRAPEOF
chmod +x "$WRAP/psql"
out=$(ZSFX=${ZSFX}_b DB=$DB2 ZPG_TEMPLATE=$TPL2 PATH="$WRAP:$PATH" timeout 1500 bash "$SUITE" 2>&1); rc=$?
# the run renamed its database for the drop that failed: <name>_zd<its OID>_<its claim process>
for n in $("${PQ[@]}" -c "select datname || '|' || oid from pg_database where datname like '${DB2}\_zd%'"); do LEFT+=("${n%|*} ${n#*|}"); done
[ -n "$(dboid "$DB2")" ] && LEFT+=("$DB2 $(dboid "$DB2")")
[ $rc != 0 ] && [[ "$out" == *"FAIL cleanup: $DB2 (OID "*"could not be dropped"* ]] && ok "a database the run made but could not drop: the run fails (rc $rc)" \
  || bad "a failed drop$(tail_of "$out" $rc)"

# 3. the run's claim session ends just before its cleanup drops the database, and another run claims the name
#    meanwhile (simulated here: a session of this test takes the claim): the database is kept, never dropped from under
#    that run, and the run fails, naming it
cat > "$WRAP/psql" <<WRAPEOF
#!/usr/bin/env bash
if [ ! -e "$WRAP/killed" ] && [[ "\$*" == *ZCLAIM_NAME_HELD* ]] && [[ "\$*" == *"rename to %I', '$DB3'"* ]]; then
  touch "$WRAP/killed"
  K="select hashtextextended('zella_test_db:' || '$DB3', 0) k"
  "$REAL_PSQL" -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "select pg_terminate_backend(l.pid) from pg_locks l, (\$K) x where l.locktype = 'advisory' and l.granted and l.objsubid = 1 and l.classid = ((x.k >> 32) & 4294967295)::oid and l.objid = (x.k & 4294967295)::oid" > "$WRAP/kill_out" 2>&1
  PGAPPNAME=$HOLDER_APP nohup "$REAL_PSQL" -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "select pg_advisory_lock(hashtextextended('zella_test_db:' || '$DB3', 0))" -c "select pg_sleep(900)" > /dev/null 2>&1 &
  for i in \$(seq 1 200); do
    [ "\$("$REAL_PSQL" -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "select count(*) from pg_locks l join pg_stat_activity a on a.pid = l.pid, (\$K) x where a.application_name = '$HOLDER_APP' and l.locktype = 'advisory' and l.granted and l.objsubid = 1 and l.classid = ((x.k >> 32) & 4294967295)::oid and l.objid = (x.k & 4294967295)::oid")" = 1 ] && { touch "$WRAP/held"; break; }
    sleep 0.05
  done
fi
exec "$REAL_PSQL" "\$@"
WRAPEOF
chmod +x "$WRAP/psql"
out=$(ZSFX=${ZSFX}_c DB=$DB3 ZPG_TEMPLATE=$TPL3 PATH="$WRAP:$PATH" timeout 1500 bash "$SUITE" 2>&1); rc=$?
o3=$(dboid "$DB3")
stop_holder
[ -n "$o3" ] && LEFT+=("$DB3 $o3"); t3=$(dboid "$TPL3"); [ -n "$t3" ] && LEFT+=("$TPL3 $t3")
[ -e "$WRAP/killed" ] && grep -qx 't' "$WRAP/kill_out" && [ -e "$WRAP/held" ] || bad "the claim was never moved to another session ($(cat "$WRAP/kill_out" 2> /dev/null))$(tail_of "$out" $rc)"
[ -n "$o3" ] && ok "a database whose name another run claimed after this run's claim session ended is kept (OID $o3)" || bad "$DB3 was dropped from under the run now holding its name$(tail_of "$out" $rc)"
[ $rc != 0 ] && [[ "$out" == *"FAIL cleanup: $DB3 is claimed by another run now"* ]] && ok "and the run fails (rc $rc), naming it" \
  || bad "a lost claim must fail the run$(tail_of "$out" $rc)"
# the template this run made: its claim went with the session, and no other run took it, so it is still dropped
[ -z "$t3" ] && ok "and the template the run made is still dropped (OID checked in the same step)" || bad "the template $TPL3 was left behind (OID $t3)$(tail_of "$out" $rc)"

echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
