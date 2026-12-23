#!/usr/bin/env bash
# zella_db_small_fixes on an ISOLATED copy of production (tests/lib/build_live.sh): the test fails before the migration,
# passes after it is applied twice, the rollback runs twice and restores everything exactly, and an unexpected
# zella_module_on body is refused.
# Never point this at production.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${DB:-zdbfix_$$}
. "$REPO/tests/lib/own_state.sh" zella_db_small_fixes   # applied (sql/MANIFEST): the state before it, then production now
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P="psql -h $ZPG_HOST -p $ZPG_PORT -U postgres -qtAX -v ON_ERROR_STOP=1"
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} || { echo "FAIL build"; exit 1; }
# on production now: with the built file that indexes the newer foreign keys, until it is applied (sql/MANIFEST)
if zown_now && ! grep -qxF zella_fk_indexes_2 "$REPO/sql/MANIFEST"; then
  $P -d "$DB" -f "$REPO/sql/zella_fk_indexes_2.sql" > /dev/null || { echo "FAIL sql/zella_fk_indexes_2.sql"; exit 1; }
  echo "NOTE with sql/zella_fk_indexes_2.sql, built and not applied yet"; fi
. "$REPO/tests/lib/now_helpers.sh"; zown_sql "$HERE/test.sql"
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
# a foreign key whose only index is invalid (a failed concurrent build) still gets a usable index
fk=$($P -d "$DB" -c "select c.conname || '|' || x.indexrelid::regclass from pg_constraint c join pg_class cl on cl.oid = c.conrelid join pg_index x on x.indrelid = c.conrelid
  where c.contype = 'f' and cl.relnamespace = 'public'::regnamespace and cl.relkind = 'r' and array_length(c.conkey, 1) = 1 and (x.indkey::int2[])[0] = c.conkey[1]
    and not x.indisunique and not x.indisprimary
    and (select count(*) from pg_index y where y.indrelid = c.conrelid and (y.indkey::int2[])[0] = c.conkey[1]) = 1 limit 1")
con=${fk%%|*}; idx=${fk#*|}
$P -d "$DB" -c "update pg_index set indisvalid = false where indexrelid = '$idx'::regclass" > /dev/null
out=$($P -d "$DB" -f "$REPO/sql/zella_db_small_fixes.sql" 2>&1)
if [ -n "$con" ] && [ "$($P -d "$DB" -c "select count(*) from public.zella_db_small_fixes_record where kind = 'index' and detail ->> 'for' = '$con'")" = 1 ]; then
  echo "PASS a foreign key whose only index is invalid gets a usable one ($con)"
else echo "FAIL a foreign key with only an invalid index got none ($con): $(echo "$out" | grep -m1 ERROR)"; fails=$((fails + 1)); fi
$P -d "$DB" -f "$REPO/sql/rollback/zella_db_small_fixes_rollback.sql" > /dev/null; $P -d "$DB" -c "update pg_index set indisvalid = true where indexrelid = '$idx'::regclass" > /dev/null
# a helper whose grant carries the grant option comes back exactly, option included
$P -d "$DB" -c "grant execute on function public.zella_valid_email(text) to authenticated with grant option" > /dev/null
acl0=$($P -d "$DB" -c "select proacl::text from pg_proc where oid = 'public.zella_valid_email(text)'::regprocedure")
$P -d "$DB" -f "$REPO/sql/zella_db_small_fixes.sql" > /dev/null 2>&1; $P -d "$DB" -f "$REPO/sql/rollback/zella_db_small_fixes_rollback.sql" > /dev/null 2>&1
acl1=$($P -d "$DB" -c "select proacl::text from pg_proc where oid = 'public.zella_valid_email(text)'::regprocedure")
[ "$acl0" = "$acl1" ] && echo "PASS a grant with the grant option is restored exactly" || { echo "FAIL grant restored as $acl1, was $acl0"; fails=$((fails + 1)); }
$P -d "$DB" -c "revoke grant option for execute on function public.zella_valid_email(text) from authenticated" > /dev/null
# one of the six policies missing: refused, nothing half applied
$P -d "$DB" -c "alter policy legal_acceptances_read on public.legal_acceptances rename to zz_renamed" > /dev/null
out=$($P -d "$DB" -f "$REPO/sql/zella_db_small_fixes.sql" 2>&1)
if grep -q "VERSION_MISMATCH" <<< "$out" && [ -z "$($P -d "$DB" -c "select to_regclass('public.zella_db_small_fixes_record')")" ]; then
  echo "PASS a missing policy is refused (VERSION_MISMATCH), nothing applied"
else echo "FAIL a missing policy was not refused: $(echo "$out" | grep -m1 ERROR)"; fails=$((fails + 1)); fi
$P -d "$DB" -c "alter policy zz_renamed on public.legal_acceptances rename to legal_acceptances_read" > /dev/null
$P -d "$DB" -c "create or replace function public.zella_module_on(p_business_id uuid, p_slug text) returns boolean language sql security definer set search_path = public as \$f\$ select true \$f\$" > /dev/null
out=$($P -d "$DB" -f "$REPO/sql/zella_db_small_fixes.sql" 2>&1)
if grep -q VERSION_MISMATCH <<< "$out"; then echo "PASS an unexpected zella_module_on body is refused (VERSION_MISMATCH)";
else echo "FAIL an unexpected body was not refused: $(echo "$out" | grep -m1 ERROR)"; fails=$((fails + 1)); fi
echo; [ $fails = 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
