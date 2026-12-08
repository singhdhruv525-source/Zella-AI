#!/usr/bin/env bash
# The cleanup of tests/fallback_number_required/run.sh (CodeAnt on #681). Checks:
#   - the OID check and the drop are one step: when the run's database is dropped and made again under the same name
#     between the run's check and its drop (another session, simulated here just before the run's cleanup acts on the
#     name), the database now under the name is kept, never dropped (the check used to be separate from a drop by name);
#   - a database the run made but could not drop fails the run (it used to warn and pass).
# $1 (optional) the suite to run, for example an older copy of it. Isolated server only (QA-1). Made-up names, unique
# to this run; it drops only databases under those names (and the run's renamed ones, which carry this run's suffix).
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; SUITE=${1:-$REPO/tests/fallback_number_required/run.sh}
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
ZSFX=${ZSFX:-$$_$RANDOM}; [[ "$ZSFX" =~ ^[a-z0-9_]+$ ]] || { echo "REFUSED: ZSFX $ZSFX"; exit 1; }
DB=zr12_cl_$ZSFX; TPL=zr12_cl_tpl_$ZSFX; DB2=zr12_cl_b_$ZSFX; TPL2=zr12_cl_tplb_$ZSFX
. "$REPO/tests/lib/isolated_guard.sh"
for n in "$DB" "$TPL" "$DB2" "$TPL2"; do zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$n" || exit 1; done
PQ=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d postgres)
dboid() { "${PQ[@]}" -c "select oid from pg_database where datname = '$1'"; }
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
for n in "$DB" "$TPL" "$DB2" "$TPL2"; do [ -z "$(dboid "$n")" ] || { echo "REFUSED: $n already exists"; exit 1; }; done
WRAP=$(mktemp -d)
# every name here is this test's own (unique to this run): whatever is left under them is dropped, a template unmarked first
cleanup() { local n; rm -rf "$WRAP"
  for n in "$DB" "$TPL" "$DB2" "$TPL2" $("${PQ[@]}" -c "select datname from pg_database where datname like 'zdrop\_%\_$ZSFX\_%' or datname like 'zdrop\_%\_$ZSFX'"); do
    [ -n "$(dboid "$n")" ] || continue
    "${PQ[@]}" -c "alter database \"$n\" is_template false" -c "drop database \"$n\" with (force)" > /dev/null || echo "cleanup: could not drop $n" >&2
  done; }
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
[ -e "$WRAP/swapped" ] && [ -n "$other" ] || bad "the swap never ran (rc $rc): $(echo "$out" | grep -m3 -E '^FAIL|passed,')"
[ -n "$other" ] && [ "$(dboid "$DB")" = "$other" ] && ok "a database made again under the run's name before its drop is kept (OID $other)" \
  || bad "the database made again under $DB was dropped (it had OID $other; now '$(dboid "$DB")'): $(echo "$out" | grep -m2 cleanup)"
[ -z "$(dboid "$TPL")" ] && ok "and the template the run made is still dropped" || bad "the template $TPL was left behind"
"${PQ[@]}" -c "drop database \"$DB\" with (force)" > /dev/null 2>&1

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
[ $rc != 0 ] && [[ "$out" == *"FAIL cleanup: could not drop $DB2"* ]] && ok "a database the run made but could not drop: the run fails (rc $rc)" \
  || bad "a failed drop (rc $rc): $(echo "$out" | grep -E 'cleanup|passed,' | head -3)"

echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
