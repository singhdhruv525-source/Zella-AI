#!/usr/bin/env bash
# zella_owner_continue_plan_ended on an ISOLATED copy of production (tests/lib/build_live.sh): the test fails before the
# migration (the bug), passes after it is applied twice, and the rollback restores the function exactly.
# Never point this at production.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${DB:-zcontplanend}
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zlive_contplanend}
[[ "$DB" =~ ^[a-z0-9_]+$ ]] || { echo "REFUSED: DB must be lowercase letters, digits and underscores" >&2; exit 1; }
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P="psql -h $ZPG_HOST -p $ZPG_PORT -U postgres -qtAX -v ON_ERROR_STOP=1"
# applied since (batch 4, 16 Dec 2026): tests/lib/state_before.sh builds production as it was just before it
"$REPO/tests/lib/state_before.sh" "$DB" zella_owner_continue_plan_ended || { echo "FAIL build of the state before sql/zella_owner_continue_plan_ended.sql"; exit 1; }
fails=0
q="select md5(prosrc) from pg_proc where oid = 'public.zella_owner_continue_plan(uuid)'::regprocedure"
before=$($P -d "$DB" -c "$q")
if $P -d "$DB" -f "$HERE/test.sql" > /dev/null 2>&1; then echo "FAIL the test passes before the migration (it no longer shows the bug)"; fails=$((fails + 1));
else echo "PASS before the migration the test fails (an ended plan is continued)"; fi
for i in 1 2; do out=$($P -d "$DB" -f "$REPO/sql/zella_owner_continue_plan_ended.sql" 2>&1) || { echo "FAIL migration run $i: $(echo "$out" | grep -m1 ERROR)"; fails=$((fails + 1)); }; done
[ $fails = 0 ] && echo "PASS sql/zella_owner_continue_plan_ended.sql applies twice"
out=$($P -d "$DB" -f "$HERE/test.sql" 2>&1); code=$?
echo "$out" | grep -oE 'PASS .*'
[ $code -ne 0 ] && { echo "FAIL test: $(echo "$out" | grep -m3 -E 'ERROR|CONTEXT' | tr '\n' ' ')"; fails=$((fails + 1)); }
for i in 1 2; do out=$($P -d "$DB" -f "$REPO/sql/rollback/zella_owner_continue_plan_ended_rollback.sql" 2>&1) || { echo "FAIL rollback run $i: $out"; fails=$((fails + 1)); }; done
after=$($P -d "$DB" -c "$q")
[ "$before" = "$after" ] && echo "PASS the rollback runs twice and restores zella_owner_continue_plan exactly ($after)" || { echo "FAIL rollback left $after, expected $before"; fails=$((fails + 1)); }
# a changed function is refused, not overwritten
$P -d "$DB" -c "create or replace function public.zella_owner_continue_plan(p_business_id uuid) returns boolean language plpgsql security definer set search_path = public as \$f\$ begin return false; end \$f\$" > /dev/null
out=$($P -d "$DB" -f "$REPO/sql/zella_owner_continue_plan_ended.sql" 2>&1)
if echo "$out" | grep -q VERSION_MISMATCH; then echo "PASS an unexpected function body is refused (VERSION_MISMATCH), not overwritten";
else echo "FAIL an unexpected function body was not refused: $(echo "$out" | grep -m1 ERROR)"; fails=$((fails + 1)); fi
echo; [ $fails = 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
