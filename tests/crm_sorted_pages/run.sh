#!/usr/bin/env bash
# CRM sorted pages checks on an ISOLATED copy of production (tests/lib/build_live.sh: sql/baseline plus sql/MANIFEST):
# sql/zella_crm_sorted_pages.sql applied twice, tests/crm_sorted_pages/test.sql, then the rollback, which must leave
# zella_leads_page exactly as it was. Never point this at production.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${DB:-zcrmsort_$$}
. "$REPO/tests/lib/own_state.sh" zella_crm_sorted_pages   # applied (sql/MANIFEST): the state before it, then production now
[[ "$DB" =~ ^[a-z0-9_]+$ ]] || { echo "REFUSED: DB must be lowercase letters, digits and underscores" >&2; exit 1; }
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P="psql -h $ZPG_HOST -p $ZPG_PORT -U postgres -qtAX -v ON_ERROR_STOP=1"
# applied since (batch 4, 16 Dec 2026): tests/lib/state_before.sh builds production as it was just before it
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} || { echo "FAIL build of the state before sql/zella_crm_sorted_pages.sql"; exit 1; }
. "$REPO/tests/lib/now_helpers.sh"; zown_sql "$HERE/test.sql"
fails=0
before=$($P -d "$DB" -c "select md5(string_agg(prosrc, '' order by oid)) from pg_proc where proname = 'zella_leads_page'")
for i in 1 2; do out=$($P -d "$DB" -f "$REPO/sql/zella_crm_sorted_pages.sql" 2>&1) || { echo "FAIL migration run $i: $(echo "$out" | grep -m1 ERROR)"; fails=1; }; done
[ $fails = 0 ] && echo "PASS sql/zella_crm_sorted_pages.sql applies twice"
out=$($P -d "$DB" -f "$HERE/test.sql" 2>&1); code=$?
echo "$out" | grep -oE '(PASS|FIXTURE) .*'
[ $code -ne 0 ] && { echo "FAIL test: $(echo "$out" | grep -m3 -E 'ERROR|CONTEXT' | tr '\n' ' ')"; fails=$((fails + 1)); }
out=$($P -d "$DB" -f "$REPO/sql/rollback/zella_crm_sorted_pages_rollback.sql" 2>&1) || { echo "FAIL rollback: $out"; fails=$((fails + 1)); }
left=$($P -d "$DB" -c "select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('zella_clients_page', 'zella_leads_page_sorted', 'zella_sort_cursor')")
after=$($P -d "$DB" -c "select md5(string_agg(prosrc, '' order by oid)) from pg_proc where proname = 'zella_leads_page'")
[ "$left" = 0 ] && [ "$before" = "$after" ] && echo "PASS rollback removes the three functions and leaves zella_leads_page as it was" \
  || { echo "FAIL rollback: $left left, zella_leads_page changed: $([ "$before" = "$after" ] && echo no || echo yes)"; fails=$((fails + 1)); }
echo; [ $fails = 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
