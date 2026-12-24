#!/usr/bin/env bash
# zella_same_business_links on an ISOLATED copy of production (tests/lib/build_live.sh): the test fails before the
# migration (a cross-business link is accepted), passes after it is applied twice, the rollback runs twice and leaves
# the schema exactly as before, and existing cross-business rows are refused before anything changes.
# Never point this at production.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${DB:-zsamebiz_$$}
. "$REPO/tests/lib/own_state.sh" zella_same_business_links   # applied (sql/MANIFEST): the state before it, then production now
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P="psql -h $ZPG_HOST -p $ZPG_PORT -U postgres -qtAX -v ON_ERROR_STOP=1"
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
export ZLIVE_PENDING="${ZLIVE_PENDING-zella_tenant_late_links}"   # found by this suite, 23 Dec 2026; empty: production as it is
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} || { echo "FAIL build"; exit 1; }
. "$REPO/tests/lib/now_helpers.sh"; zown_sql "$HERE/test.sql"
fails=0
q="select md5(coalesce(string_agg(x, ',' order by x), '')) from (select conrelid::regclass || ':' || conname || ':' || pg_get_constraintdef(oid) x from pg_constraint where connamespace = 'public'::regnamespace and contype = 'f' union all select indexrelid::regclass::text from pg_index i join pg_class c on c.oid = i.indrelid where c.relnamespace = 'public'::regnamespace) s"
before=$($P -d "$DB" -c "$q")
if $P -d "$DB" -f "$HERE/test.sql" > /dev/null 2>&1; then echo "FAIL the test passes before the migration"; fails=$((fails + 1));
else echo "PASS before the migration the test fails (a cross-business link is accepted)"; fi
for i in 1 2; do out=$($P -d "$DB" -f "$REPO/sql/zella_same_business_links.sql" 2>&1) || { echo "FAIL migration run $i: $(echo "$out" | grep -m1 ERROR)"; fails=$((fails + 1)); }; done
[ $fails = 0 ] && echo "PASS sql/zella_same_business_links.sql applies twice ($($P -d "$DB" -c "select string_agg(kind || ' ' || n, ', ') from (select kind, count(*) n from public.zella_same_business_links group by 1 order by 1) s"))"
out=$($P -d "$DB" -f "$HERE/test.sql" 2>&1); code=$?
echo "$out" | grep -oE 'PASS .*'
[ $code -ne 0 ] && { echo "FAIL test: $(echo "$out" | grep -m3 -E 'ERROR|CONTEXT' | tr '\n' ' ')"; fails=$((fails + 1)); }
for i in 1 2; do out=$($P -d "$DB" -f "$REPO/sql/rollback/zella_same_business_links_rollback.sql" 2>&1) || { echo "FAIL rollback run $i: $out"; fails=$((fails + 1)); }; done
after=$($P -d "$DB" -c "$q")
[ "$before" = "$after" ] && [ -z "$($P -d "$DB" -c "select to_regclass('public.zella_same_business_links')")" ] && echo "PASS the rollback runs twice and leaves every foreign key and index exactly as before" \
  || { echo "FAIL rollback left a difference"; fails=$((fails + 1)); }
# an invalid unique index on the parent (left by a failed concurrent build) is not counted: a usable one is still added
$P -d "$DB" -c "create unique index zz_invalid_biz_id on public.conversations (business_id, id); update pg_index set indisvalid = false where indexrelid = 'public.zz_invalid_biz_id'::regclass;" > /dev/null
out=$($P -d "$DB" -f "$REPO/sql/zella_same_business_links.sql" 2>&1)
if [ $? = 0 ] && [ "$($P -d "$DB" -c "select count(*) from pg_constraint where conname = 'conversation_notes_conversation_id_fkey_same_biz' and convalidated")" = 1 ]; then
  echo "PASS an invalid parent index is ignored and a usable one is added"
else echo "FAIL an invalid parent index was counted: $(echo "$out" | grep -m1 ERROR)"; fails=$((fails + 1)); fi
$P -d "$DB" -f "$REPO/sql/rollback/zella_same_business_links_rollback.sql" > /dev/null; $P -d "$DB" -c "drop index public.zz_invalid_biz_id" > /dev/null
# a long transaction writing to a linked table: the migration gives up quickly (lock_timeout) instead of queueing
# behind it while holding locks that block every other write, and changes nothing
$P -d "$DB" -c "begin; lock table public.conversations in row exclusive mode; select pg_sleep(20); commit;" > /dev/null 2>&1 &
holder=$!; sleep 1
s0=$(date +%s); out=$($P -d "$DB" -f "$REPO/sql/zella_same_business_links.sql" 2>&1); code=$?; took=$(( $(date +%s) - s0 ))
kill $holder 2>/dev/null; wait $holder 2>/dev/null
$P -d "$DB" -c "select pg_terminate_backend(pid) from pg_stat_activity where datname = current_database() and pid <> pg_backend_pid() and query like '%pg_sleep(20)%'" > /dev/null
if [ $code != 0 ] && [ $took -lt 10 ] && grep -q "lock timeout" <<< "$out" && [ -z "$($P -d "$DB" -c "select to_regclass('public.zella_same_business_links')")" ]; then
  echo "PASS a blocking transaction makes the migration stop within the lock timeout (${took}s), with nothing changed"
else echo "FAIL the migration waited ${took}s behind a blocking transaction: $(echo "$out" | grep -m1 ERROR)"; fails=$((fails + 1)); fi
# an existing cross-business row: refused, nothing changed
$P -d "$DB" -f "$REPO/tests/batch3/fixture.sql" > /dev/null
$P -d "$DB" -c "insert into public.conversations (id, business_id, channel) values ('b3000000-0000-0000-0000-00000000c0a2', 'b3000000-0000-0000-0000-0000000000a1', 'sms'); insert into public.conversation_notes (business_id, conversation_id, body) values ('b3000000-0000-0000-0000-0000000000b1', 'b3000000-0000-0000-0000-00000000c0a2', 'old cross');" > /dev/null
mid=$($P -d "$DB" -c "$q")
out=$($P -d "$DB" -f "$REPO/sql/zella_same_business_links.sql" 2>&1)
if grep -q "VERSION_MISMATCH: rows already link two businesses: conversation_notes.conversation_id" <<< "$out" && [ "$($P -d "$DB" -c "$q")" = "$mid" ]; then
  echo "PASS existing cross-business rows are named and refused before anything changes (VERSION_MISMATCH)"
else echo "FAIL existing cross-business rows were not refused: $(echo "$out" | grep -m1 ERROR)"; fails=$((fails + 1)); fi
echo; [ $fails = 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
