#!/usr/bin/env bash
# The cleanup of tests/emergency_callback_late_failure/run.sh never reports a drop as done when it couldn't check it
# (CodeAnt nitpick on #292): after "drop database", the lookup that proves the database is gone must itself succeed. A
# psql wrapper fails the first database lookup made right after a drop, as a dropped connection would; the run must
# then say it could not check the drop and fail, never pass. Isolated server only (QA-1); run-unique names; whatever
# this test's run leaves under its names is dropped at the end.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
ZSFX="$$_$RANDOM"; DB=zt292cc_$ZSFX; TPL=zt292cc_tpl_$ZSFX
. "$REPO/tests/lib/isolated_guard.sh"
for n in "$DB" "$TPL"; do zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$n" || exit 1; done
PQ=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d postgres)
dboid() { "${PQ[@]}" -c "select oid from pg_database where datname = '$1'"; }
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
for n in "$DB" "${DB}_w" "${DB}_c" "$TPL"; do [ -z "$(dboid "$n")" ] || { echo "REFUSED: $n already exists"; exit 1; }; done
WRAP=$(mktemp -d)
cleanup() { local n; rm -rf "$WRAP"; for n in "$DB" "${DB}_w" "${DB}_c" "$TPL"; do
    [ -n "$(dboid "$n")" ] || continue
    "${PQ[@]}" -c "comment on database \"$n\" is null" -c "alter database \"$n\" is_template false" -c "drop database \"$n\" with (force)" > /dev/null || echo "cleanup: could not drop $n" >&2
  done; }
trap cleanup EXIT
REAL_PSQL=$(command -v psql); export ZT_FLAGS="$WRAP"
cat > "$WRAP/psql" <<WRAPEOF
#!/usr/bin/env bash
# the first lookup after the run's own cleanup drop of ${DB}_w (with force; build_live's drop has none) fails; every other call is the real psql
if [[ "\$*" == *"drop database if exists \\"${DB}_w\\" with (force)"* ]]; then "$REAL_PSQL" "\$@"; rc=\$?; touch "\$ZT_FLAGS/dropped"; exit \$rc; fi
if [[ "\$*" == *"select oid from pg_database where datname"* ]] && [ -e "\$ZT_FLAGS/dropped" ] && [ ! -e "\$ZT_FLAGS/failed" ]; then
  touch "\$ZT_FLAGS/failed"; echo "psql: error: connection lost (simulated by cleanup_check_test.sh)" >&2; exit 2
fi
exec "$REAL_PSQL" "\$@"
WRAPEOF
chmod +x "$WRAP/psql"
out=$(ZTEST_DB=$DB ZPG_TEMPLATE=$TPL PATH="$WRAP:$PATH" timeout 900 bash "$REPO/tests/emergency_callback_late_failure/run.sh" 2>&1); rc=$?
[ -e "$WRAP/failed" ] && ok "the lookup right after the drop did fail" || bad "the simulated failure never happened"
[ $rc != 0 ] && [[ "$out" == *"FAIL cleanup: ${DB}_w could not be checked after the drop"* ]] \
  && ok "the run says it could not check the drop, and fails" || bad "a drop it couldn't check passed (rc $rc): $(echo "$out" | grep -m3 -E 'FAIL|passed,')"
echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
