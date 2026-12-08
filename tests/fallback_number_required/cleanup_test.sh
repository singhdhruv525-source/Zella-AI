#!/usr/bin/env bash
# The cleanup of tests/fallback_number_required/run.sh (CodeAnt on #681). Checks:
#   - the OID check and the drop are one step: when the run's database is dropped and made again under the same name
#     between the run's check and its drop (another session, simulated here just before the run's cleanup acts on the
#     name), the database now under the name is kept, never dropped (the check used to be separate from a drop by name);
#     and the run fails (CodeAnt on #681: it used to keep it and pass, unlike #283);
#   - a database the run made but could not drop fails the run (it used to warn and pass);
#   - when the run's claim session has ended (or no longer holds its names) before the cleanup, nothing is dropped and
#     the run fails (CodeAnt on #681: there was no liveness check).
# When an inner run doesn't behave as expected, its last lines are printed (CodeAnt on #681: only '^FAIL|passed,' lines
# were, which hid a REFUSED or a failed build).
# $1 (optional) the suite to run, for example an older copy of it. Isolated server only (QA-1). Made-up names, unique
# to this run. What the runs leave behind is dropped with the suite's own zdrop (tests/fallback_number_required/zdrop.sh),
# each by the OID this test saw, and a drop that fails, or anything left under this test's names, fails the test.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; SUITE=${1:-$REPO/tests/fallback_number_required/run.sh}
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
ZSFX=${ZSFX:-$$_$RANDOM}; [[ "$ZSFX" =~ ^[a-z0-9_]+$ ]] || { echo "REFUSED: ZSFX $ZSFX"; exit 1; }
DB=zr12_cl_$ZSFX; TPL=zr12_cl_tpl_$ZSFX; DB2=zr12_cl_b_$ZSFX; TPL2=zr12_cl_tplb_$ZSFX; DB3=zr12_cl_c_$ZSFX; TPL3=zr12_cl_tplc_$ZSFX
. "$REPO/tests/lib/isolated_guard.sh"
for n in "$DB" "$TPL" "$DB2" "$TPL2" "$DB3" "$TPL3"; do zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$n" || exit 1; done
PQ=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d postgres)
dboid() { "${PQ[@]}" -c "select oid from pg_database where datname = '$1'"; }
. "$REPO/tests/fallback_number_required/zdrop.sh"
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
for n in "$DB" "$TPL" "$DB2" "$TPL2" "$DB3" "$TPL3"; do [ -z "$(dboid "$n")" ] || { echo "REFUSED: $n already exists"; exit 1; }; done
WRAP=$(mktemp -d)
# what the runs leave behind, as "name oid", each recorded when this test saw it made or kept
LEFT=()
# the inner run's last lines, when it didn't do what the check expected
tail_of() { echo; echo "  --- last lines of the run (rc $2) ---"; echo "$1" | tail -n 25 | sed 's/^/  | /'; }
# every name here is this test's own (unique to this run). Each database a run left behind is dropped with the suite's
# zdrop, by the OID this test recorded; a failed drop, or anything else still under this test's names, fails the test
cleanup() { local rc=$? e n left
  rm -rf "$WRAP"
  for e in "${LEFT[@]}"; do zdrop "${e% *}" "${e#* }" || rc=1; done
  left=$("${PQ[@]}" -c "select string_agg(datname, ' ') from pg_database where datname in ('$DB', '$TPL', '$DB2', '$TPL2', '$DB3', '$TPL3')
                         or datname like 'zdrop\_%\_$ZSFX\_%' or datname like 'zdrop\_%\_$ZSFX'") || left="(the check failed)"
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
if [[ "\$*" == *'drop database "$DB2" with'* ]] || [[ "\$*" == *'drop database "zdrop_'*"_${ZSFX}_b\" with"* ]]; then
  echo "psql: error: connection lost (simulated by tests/fallback_number_required/cleanup_test.sh)" >&2; exit 2
fi
exec "$REAL_PSQL" "\$@"
WRAPEOF
chmod +x "$WRAP/psql"
out=$(ZSFX=${ZSFX}_b DB=$DB2 ZPG_TEMPLATE=$TPL2 PATH="$WRAP:$PATH" timeout 1500 bash "$SUITE" 2>&1); rc=$?
# the run renamed its database before the drop that failed: zdrop_<its OID>_<its suffix>
for n in $("${PQ[@]}" -c "select datname || ' ' || oid from pg_database where datname like 'zdrop\_%\_${ZSFX}\_b'" | tr ' ' '|'); do LEFT+=("${n%|*} ${n#*|}"); done
[ -n "$(dboid "$DB2")" ] && LEFT+=("$DB2 $(dboid "$DB2")")
[ $rc != 0 ] && [[ "$out" == *"FAIL cleanup: could not drop $DB2"* ]] && ok "a database the run made but could not drop: the run fails (rc $rc)" \
  || bad "a failed drop$(tail_of "$out" $rc)"

# 3. the run's claim session ends before its cleanup (another run may now own the names): nothing is dropped, the run
#    fails, and the database and template are kept under their names with the OIDs the run reports
cat > "$WRAP/psql" <<WRAPEOF
#!/usr/bin/env bash
if [ ! -e "$WRAP/killed" ] && [[ "\$*" == *'/* zalive */'* ]]; then
  touch "$WRAP/killed"
  K="select hashtextextended('zella_test_db:' || '$DB3', 0) k"
  "$REAL_PSQL" -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "select pg_terminate_backend(l.pid) from pg_locks l, (\$K) x where l.locktype = 'advisory' and l.granted and l.objsubid = 1 and l.classid = ((x.k >> 32) & 4294967295)::oid and l.objid = (x.k & 4294967295)::oid" > "$WRAP/kill_out" 2>&1
  for i in \$(seq 1 100); do
    [ "\$("$REAL_PSQL" -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "select count(*) from pg_locks l, (\$K) x where l.locktype = 'advisory' and l.objsubid = 1 and l.classid = ((x.k >> 32) & 4294967295)::oid and l.objid = (x.k & 4294967295)::oid")" = 0 ] && break
  done
fi
exec "$REAL_PSQL" "\$@"
WRAPEOF
chmod +x "$WRAP/psql"
out=$(ZSFX=${ZSFX}_c DB=$DB3 ZPG_TEMPLATE=$TPL3 PATH="$WRAP:$PATH" timeout 1500 bash "$SUITE" 2>&1); rc=$?
o3=$(dboid "$DB3"); t3=$(dboid "$TPL3")
[ -n "$o3" ] && LEFT+=("$DB3 $o3"); [ -n "$t3" ] && LEFT+=("$TPL3 $t3")
[ -e "$WRAP/killed" ] && grep -qx 't' "$WRAP/kill_out" || bad "the claim session was never ended ($(cat "$WRAP/kill_out" 2> /dev/null))$(tail_of "$out" $rc)"
[ $rc != 0 ] && [[ "$out" == *"FAIL cleanup: the session holding this run's name claims has ended"* ]] && ok "the claim session ended before the cleanup: the run fails (rc $rc)" \
  || bad "a dead claim session must fail the run$(tail_of "$out" $rc)"
[ -n "$o3" ] && [ -n "$t3" ] && [[ "$out" == *"$DB3 (OID $o3)"* ]] && [[ "$out" == *"$TPL3 (OID $t3)"* ]] \
  && ok "and nothing is dropped: the database and the template are kept, named with their OIDs" || bad "kept after a dead claim: $DB3 '$o3', $TPL3 '$t3'$(tail_of "$out" $rc)"

echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
