#!/usr/bin/env bash
# zella_partition_monthly_1 on an ISOLATED copy of production (tests/lib/build_live.sh) with synthetic rows: the
# behaviour test fails before the migration, the migration applies twice and keeps every rule, grant, index, trigger
# and row, the rollback runs twice and restores the tables exactly, and an unexpected shape is refused.
# Never point this at production.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${DB:-zpartition1_$$}
. "$REPO/tests/lib/own_state.sh" zella_partition_monthly_1   # applied (sql/MANIFEST): the state before it, then production now
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P="psql -h $ZPG_HOST -p $ZPG_PORT -U postgres -qtAX -v ON_ERROR_STOP=1"
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} || { echo "FAIL build"; exit 1; }
fails=0
$P -d "$DB" -f "$HERE/seed.sql" > /dev/null || { echo "FAIL seed"; exit 1; }
fp() { local o; o=$($P -d "$DB" -v mode="$1" -f "$HERE/fingerprint.sql") || { echo "FINGERPRINT_FAILED"; return; }; [ "$(echo "$o" | grep -c ' rows=')" = 3 ] && echo "$o" || echo "FINGERPRINT_EMPTY"; }
before=$(fp plain); before_parent=$(fp parent)
case "$before$before_parent" in *FINGERPRINT_*) echo "FAIL the fingerprint query failed"; exit 1;; esac
if ! zown_now; then
if $P -d "$DB" -f "$HERE/test.sql" > /dev/null 2>&1; then echo "FAIL the test passes before the migration"; fails=$((fails + 1));
else echo "PASS before the migration the test fails (plain tables)"; fi
for i in 1 2; do out=$($P -d "$DB" -f "$REPO/sql/zella_partition_monthly_1.sql" 2>&1) || { echo "FAIL migration run $i: $(echo "$out" | grep -m1 ERROR)"; fails=$((fails + 1)); }; done
[ $fails = 0 ] && echo "PASS sql/zella_partition_monthly_1.sql applies twice"
after_parent=$(fp parent)
[ "$before_parent" = "$after_parent" ] && echo "PASS every column, default, index, foreign key, check, policy, grant, trigger, comment and row is kept" \
  || { echo "FAIL the partitioned tables differ:"; diff <(echo "$before_parent") <(echo "$after_parent"); fails=$((fails + 1)); }
fi
out=$($P -d "$DB" -f "$HERE/test.sql" 2>&1); code=$?
echo "$out" | grep -oE 'PASS .*'
[ $code -ne 0 ] && { echo "FAIL test: $(echo "$out" | grep -m3 -E 'ERROR|CONTEXT' | tr '\n' ' ')"; fails=$((fails + 1)); }
# two sessions inserting the same id at once (different months): the second waits for the first, then is refused
dupid=$($P -d "$DB" -c "select gen_random_uuid()")
( $P -d "$DB" -c "begin; insert into public.notifications (id, business_id, type, title, created_at) values ('$dupid', 'b3000000-0000-0000-0000-0000000000a1', 'race', 'A', now()); select pg_sleep(2); commit;" > /dev/null 2>&1 ) &
sleep 0.5
out=$($P -d "$DB" -c "insert into public.notifications (id, business_id, type, title, created_at) values ('$dupid', 'b3000000-0000-0000-0000-0000000000a1', 'race', 'B', now() - interval '200 days')" 2>&1)
wait
if echo "$out" | grep -q DUPLICATE_ID && [ "$($P -d "$DB" -c "select count(*) from public.notifications where id = '$dupid'")" = 1 ]; then
  echo "PASS two sessions inserting one id at once: the second waits and is refused (DUPLICATE_ID)"
else echo "FAIL concurrent duplicate id: $(echo "$out" | head -1)"; fails=$((fails + 1)); fi
$P -d "$DB" -c "delete from public.notifications where type = 'race'" > /dev/null
if ! zown_now; then
# a row written after the migration must survive the rollback, and a row deleted after it (a retention purge) must
# stay deleted
$P -d "$DB" -c "insert into public.notifications (business_id, type, title) values ('b3000000-0000-0000-0000-0000000000a1', 'after', 'Written after the migration')" > /dev/null
purged=$($P -d "$DB" -c "select id from public.audit_logs order by created_at limit 1")
purged_row=$($P -d "$DB" -c "select to_jsonb(a) from public.audit_logs a where id = '$purged'")
$P -d "$DB" -c "delete from public.audit_logs where id = '$purged'" > /dev/null
for i in 1 2; do out=$($P -d "$DB" -f "$REPO/sql/rollback/zella_partition_monthly_1_rollback.sql" 2>&1) || { echo "FAIL rollback run $i: $(echo "$out" | grep -m1 ERROR)"; fails=$((fails + 1)); }; done
if [ "$($P -d "$DB" -c "select count(*) from public.notifications where type = 'after'")" = 1 ]; then echo "PASS a row written after the migration survives the rollback";
else echo "FAIL the row written after the migration was lost"; fails=$((fails + 1)); fi
$P -d "$DB" -c "delete from public.notifications where type = 'after'" > /dev/null
if [ -n "$purged" ] && [ "$($P -d "$DB" -c "select count(*) from public.audit_logs where id = '$purged'")" = 0 ]; then echo "PASS a row deleted after the migration stays deleted after the rollback";
else echo "FAIL a row deleted after the migration came back with the rollback"; fails=$((fails + 1)); fi
# put it back (on the restored plain table) so the exact comparison below still holds
$P -d "$DB" -c "insert into public.audit_logs select * from jsonb_populate_record(null::public.audit_logs, \$j\$$purged_row\$j\$::jsonb)" > /dev/null
after=$(fp plain)
[ "$before" = "$after" ] && echo "PASS the rollback runs twice and restores the three tables exactly" \
  || { echo "FAIL rollback differs:"; diff <(echo "$before") <(echo "$after"); fails=$((fails + 1)); }
[ -z "$($P -d "$DB" -c "select 1 from pg_class where relname like '%\_pre\_partition' or relname like '%\_y20%m%' limit 1")" ] && \
  [ -z "$($P -d "$DB" -c "select 1 from pg_proc where proname in ('zella_partitions_extend', 'zella_partition_id_guard')")" ] && echo "PASS no partition, backup or helper is left" \
  || { echo "FAIL something was left behind"; fails=$((fails + 1)); }
# an unexpected shape is refused
$P -d "$DB" -c "create unique index zz_test_unique on public.notifications (business_id, title)" > /dev/null
out=$($P -d "$DB" -f "$REPO/sql/zella_partition_monthly_1.sql" 2>&1)
if echo "$out" | grep -q VERSION_MISMATCH; then echo "PASS an unexpected table shape is refused (VERSION_MISMATCH)";
else echo "FAIL an unexpected shape was not refused: $(echo "$out" | grep -m1 ERROR)"; fails=$((fails + 1)); fi
fi
echo; [ $fails = 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
