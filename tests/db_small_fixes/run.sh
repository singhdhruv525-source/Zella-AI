#!/usr/bin/env bash
# zella_db_small_fixes on an ISOLATED copy of production (tests/lib/build_live.sh): the test fails before the migration,
# passes after it is applied twice, the rollback runs twice and restores everything exactly, and an unexpected
# zella_module_on body is refused.
# Never point this at production.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${DB:-zdbfix}
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zlive_dbfix}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P="psql -h $ZPG_HOST -p $ZPG_PORT -U postgres -qtAX -v ON_ERROR_STOP=1"
"$REPO/tests/lib/build_live.sh" "$DB" || { echo "FAIL build"; exit 1; }
fails=0
fp() { local o; o=$($P -d "$DB" -f "$HERE/fingerprint.sql") || { echo FINGERPRINT_FAILED; return; }; [ ${#o} = 32 ] && echo "$o" || echo FINGERPRINT_EMPTY; }
before=$(fp)
case "$before" in FINGERPRINT_*) echo "FAIL the fingerprint query failed"; exit 1;; esac
if $P -d "$DB" -f "$HERE/test.sql" > /dev/null 2>&1; then echo "FAIL the test passes before the migration"; fails=$((fails + 1));
else echo "PASS before the migration the test fails"; fi
for i in 1 2; do out=$($P -d "$DB" -f "$REPO/sql/zella_db_small_fixes.sql" 2>&1) || { echo "FAIL migration run $i: $(echo "$out" | grep -m1 ERROR)"; fails=$((fails + 1)); }; done
[ $fails = 0 ] && echo "PASS sql/zella_db_small_fixes.sql applies twice ($($P -d "$DB" -c "select string_agg(kind || ' ' || n, ', ') from (select kind, count(*) n from public.zella_db_small_fixes_record group by 1 order by 1) s"))"
[ "$(fp)" != "$before" ] && echo "PASS the fingerprint sees the migration's changes (so the rollback comparison below means something)" \
  || { echo "FAIL the fingerprint did not change after the migration"; fails=$((fails + 1)); }
out=$($P -d "$DB" -f "$HERE/test.sql" 2>&1); code=$?
echo "$out" | grep -oE 'PASS .*'
[ $code -ne 0 ] && { echo "FAIL test: $(echo "$out" | grep -m3 -E 'ERROR|CONTEXT' | tr '\n' ' ')"; fails=$((fails + 1)); }
for i in 1 2; do out=$($P -d "$DB" -f "$REPO/sql/rollback/zella_db_small_fixes_rollback.sql" 2>&1) || { echo "FAIL rollback run $i: $out"; fails=$((fails + 1)); }; done
after=$(fp)
[ "$before" = "$after" ] && echo "PASS the rollback runs twice and restores everything exactly" || { echo "FAIL rollback left a difference"; fails=$((fails + 1)); }
# an unexpected zella_module_on body is refused
$P -d "$DB" -c "create or replace function public.zella_module_on(p_business_id uuid, p_slug text) returns boolean language sql security definer set search_path = public as \$f\$ select true \$f\$" > /dev/null
out=$($P -d "$DB" -f "$REPO/sql/zella_db_small_fixes.sql" 2>&1)
if echo "$out" | grep -q VERSION_MISMATCH; then echo "PASS an unexpected zella_module_on body is refused (VERSION_MISMATCH)";
else echo "FAIL an unexpected body was not refused: $(echo "$out" | grep -m1 ERROR)"; fails=$((fails + 1)); fi
echo; [ $fails = 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
