#!/usr/bin/env bash
# Builds an ISOLATED copy (as tests/calls/run.sh, without the call stack) + sql/zella_order_lookup_assurance.sql (twice),
# runs assurance_test.sql and checks the rollback. Never point this at production.   WITHOUT_FIX=1 runs without the fix.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${DB:-zorders}
. "$REPO/tests/lib/isolated_guard.sh"
zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P="psql -h $ZPG_HOST -p $ZPG_PORT -U postgres -qtAX -v ON_ERROR_STOP=1"
. "$REPO/tests/lib/seventeen.sh"; zella_restore_with_fixes "$DB"
for m in "${ZELLA_SEVENTEEN[@]}" zella_setup_enforcement zella_message_settings_fix; do
  out=$($P -d $DB -f "$REPO/sql/$m.sql" 2>&1) || { echo "FAIL $m: $(echo "$out" | grep -m1 ERROR)"; exit 1; }
done
FNS="select string_agg(md5(pg_get_functiondef(p.oid)), ',' order by p.proname) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname = 'public' and p.proname in ('zella_store_lookup_context', 'zella_store_lookup_log')"
before=$($P -d $DB -c "$FNS")
if [ "${WITHOUT_FIX:-}" != 1 ]; then
  for i in 1 2; do out=$($P -d $DB -f "$REPO/sql/zella_order_lookup_assurance.sql" 2>&1) || { echo "FAIL fix: $(echo "$out" | grep -m1 ERROR)"; exit 1; }; done
fi
out=$($P -d $DB -f "$HERE/assurance_test.sql" 2>&1); code=$?
echo "$out" | grep -o 'PASS .*'; [ $code -ne 0 ] && { echo "FAIL $(echo "$out" | grep -m3 -E 'ERROR|CONTEXT')"; exit 1; }
if [ "${WITHOUT_FIX:-}" != 1 ]; then
  $P -d $DB -f "$REPO/sql/rollback/zella_order_lookup_assurance_rollback.sql" > /dev/null 2>&1 || { echo "FAIL rollback did not run"; exit 1; }
  [ "$($P -d $DB -c "$FNS")" = "$before" ] && [ "$($P -d $DB -c "select count(*) from pg_proc where proname = 'zella_order_lookup_report'")" = 0 ] \
    || { echo "FAIL the rollback does not restore the two functions exactly"; exit 1; }
  $P -d $DB -f "$REPO/sql/zella_order_lookup_assurance.sql" > /dev/null 2>&1 || { echo "FAIL re-applying after the rollback"; exit 1; }
  echo "PASS rollback restores the two functions exactly and removes the report; the fix applies again after it"
fi
echo "ALL PASSED"
