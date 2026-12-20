#!/usr/bin/env bash
# zella_hide_inbound_email_token on an ISOLATED copy of production (tests/lib/build_live.sh): the test fails before the
# migration (members read the token), passes after it is applied twice, and the rollback restores the grants exactly.
# Never point this at production.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${DB:-zhidetoken}
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zlive_hidetoken}
[[ "$DB" =~ ^[a-z0-9_]+$ ]] || { echo "REFUSED: DB must be lowercase letters, digits and underscores" >&2; exit 1; }
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P="psql -h $ZPG_HOST -p $ZPG_PORT -U postgres -qtAX -v ON_ERROR_STOP=1"
# applied since (batch 4, 16 Dec 2026): tests/lib/state_before.sh builds production as it was just before it
"$REPO/tests/lib/state_before.sh" "$DB" zella_hide_inbound_email_token || { echo "FAIL build of the state before sql/zella_hide_inbound_email_token.sql"; exit 1; }
fails=0
q="select coalesce((select string_agg(privilege_type, ',' order by privilege_type) from information_schema.role_table_grants where table_schema = 'public' and table_name = 'businesses' and grantee = 'authenticated'), '') || '|' || (select count(*) from information_schema.column_privileges where table_schema = 'public' and table_name = 'businesses' and grantee = 'authenticated')"
before=$($P -d "$DB" -c "$q")
if $P -d "$DB" -f "$HERE/test.sql" > /dev/null 2>&1; then echo "FAIL the test passes before the migration (it no longer shows the gap)"; fails=$((fails + 1));
else echo "PASS before the migration the test fails (members read the token)"; fi
for i in 1 2; do out=$($P -d "$DB" -f "$REPO/sql/zella_hide_inbound_email_token.sql" 2>&1) || { echo "FAIL migration run $i: $(echo "$out" | grep -m1 ERROR)"; fails=$((fails + 1)); }; done
[ $fails = 0 ] && echo "PASS sql/zella_hide_inbound_email_token.sql applies twice"
out=$($P -d "$DB" -f "$HERE/test.sql" 2>&1); code=$?
echo "$out" | grep -oE 'PASS .*'
[ $code -ne 0 ] && { echo "FAIL test: $(echo "$out" | grep -m3 -E 'ERROR|CONTEXT' | tr '\n' ' ')"; fails=$((fails + 1)); }
for i in 1 2; do out=$($P -d "$DB" -f "$REPO/sql/rollback/zella_hide_inbound_email_token_rollback.sql" 2>&1) || { echo "FAIL rollback run $i: $out"; fails=$((fails + 1)); }; done
after=$($P -d "$DB" -c "$q")
[ "$before" = "$after" ] && echo "PASS the rollback runs twice and restores the grants exactly ($after)" || { echo "FAIL rollback left $after, expected $before"; fails=$((fails + 1)); }
# an unexpected grant state is refused, not overwritten
# (each must fail with VERSION_MISMATCH itself, not with any other error)
$P -d "$DB" -c "grant update (name) on public.businesses to authenticated" > /dev/null
out=$($P -d "$DB" -f "$REPO/sql/zella_hide_inbound_email_token.sql" 2>&1)
if echo "$out" | grep -q "VERSION_MISMATCH"; then echo "PASS the migration refuses an unexpected column write (VERSION_MISMATCH)";
else echo "FAIL the migration did not refuse an unexpected column write: $(echo "$out" | grep -m1 ERROR)"; fails=$((fails + 1)); fi
out=$($P -d "$DB" -f "$REPO/sql/rollback/zella_hide_inbound_email_token_rollback.sql" 2>&1)
if echo "$out" | grep -q "VERSION_MISMATCH"; then echo "PASS the rollback refuses an unexpected column write (VERSION_MISMATCH)";
else echo "FAIL the rollback did not refuse an unexpected column write: $(echo "$out" | grep -m1 ERROR)"; fails=$((fails + 1)); fi
echo; [ $fails = 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
