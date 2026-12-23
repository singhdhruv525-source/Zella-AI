#!/usr/bin/env bash
# zella_continue_plan_link on an ISOLATED copy of production (tests/lib/build_live.sh): the test fails before the
# migration (no such function), passes after it is applied twice, and the rollback removes it exactly.
# Never point this at production.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${DB:-zcontinueplan_$$}
. "$REPO/tests/lib/own_state.sh" zella_continue_plan_link   # applied (sql/MANIFEST): the state before it, then production now
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P="psql -h $ZPG_HOST -p $ZPG_PORT -U postgres -qtAX -v ON_ERROR_STOP=1"
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} || { echo "FAIL build"; exit 1; }
. "$REPO/tests/lib/now_helpers.sh"; zown_sql "$HERE/test.sql"
fails=0
q="select coalesce((select md5(prosrc) from pg_proc where oid = to_regprocedure('public.zella_continue_plan_link(uuid,timestamptz,boolean,text)')), 'absent')"
before=$($P -d "$DB" -c "$q")
if $P -d "$DB" -f "$HERE/test.sql" > /dev/null 2>&1; then echo "FAIL the test passes before the migration"; fails=$((fails + 1));
else echo "PASS before the migration the test fails (no such function)"; fi
for i in 1 2; do out=$($P -d "$DB" -f "$REPO/sql/zella_continue_plan_link.sql" 2>&1) || { echo "FAIL migration run $i: $(echo "$out" | grep -m1 ERROR)"; fails=$((fails + 1)); }; done
[ $fails = 0 ] && echo "PASS sql/zella_continue_plan_link.sql applies twice"
out=$($P -d "$DB" -f "$HERE/test.sql" 2>&1); code=$?
echo "$out" | grep -oE 'PASS .*'
[ $code -ne 0 ] && { echo "FAIL test: $(echo "$out" | grep -m3 -E 'ERROR|CONTEXT' | tr '\n' ' ')"; fails=$((fails + 1)); }
# a continue that waits on the business row past the end date answers ended: the date is checked when the lock is
# held, not when the call started
a=b3000000-0000-0000-0000-0000000000a1
$P -d "$DB" -f "$REPO/tests/batch3/fixture.sql" > /dev/null
c=$($P -d "$DB" -c "update public.businesses set cancel_at = date_trunc('second', now()) + interval '3 seconds', cancelled_at = null where id = '$a' returning cancel_at")
$P -d "$DB" -c "begin; select 1 from public.businesses where id = '$a' for update; select pg_sleep(5); commit;" > /dev/null 2>&1 &
holder=$!; sleep 1
got=$($P -d "$DB" -c "begin; set local role service_role; select public.zella_continue_plan_link('$a', '$c', true, null) ->> 'status'; commit;" 2>&1)
wait $holder
if [ "$got" = "ended" ] && [ "$($P -d "$DB" -c "select cancel_at is not null from public.businesses where id = '$a'")" = t ]; then
  echo "PASS a continue that waited on the row past the end date answers ended and changes nothing"
else echo "FAIL a continue that waited past the end date answered: $got"; fails=$((fails + 1)); fi
for i in 1 2; do out=$($P -d "$DB" -f "$REPO/sql/rollback/zella_continue_plan_link_rollback.sql" 2>&1) || { echo "FAIL rollback run $i: $out"; fails=$((fails + 1)); }; done
after=$($P -d "$DB" -c "$q")
[ "$before" = "$after" ] && echo "PASS the rollback runs twice and removes the function ($after)" || { echo "FAIL rollback left $after, expected $before"; fails=$((fails + 1)); }
# a different function of that name is refused, not overwritten
$P -d "$DB" -c "create function public.zella_continue_plan_link(p_business_id uuid, p_cancel_at timestamptz, p_continue boolean, p_user_agent text default null) returns jsonb language sql as \$f\$ select '{}'::jsonb \$f\$" > /dev/null
if $P -d "$DB" -f "$REPO/sql/zella_continue_plan_link.sql" > /dev/null 2>&1; then echo "FAIL an unexpected function body was overwritten"; fails=$((fails + 1));
else echo "PASS an unexpected function body is refused (VERSION_MISMATCH), not overwritten"; fi
echo; [ $fails = 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
