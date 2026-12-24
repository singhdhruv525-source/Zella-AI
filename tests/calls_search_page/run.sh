#!/usr/bin/env bash
# sql/zella_calls_search_page.sql (the CRM's Calls list: search and days) on an ISOLATED copy of production, never production (QA-1).
# Made up data (SEC-4). BEFORE=1 runs the checks without the file: they must fail.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"; N=zella_calls_search_page
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZTEST_DB:-zcallsp_$$}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zcallsp_tpl_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" && zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$ZPG_TEMPLATE" template || exit 1
A=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1); P=("${A[@]}" -d "$DB")
trap '"${A[@]}" -d postgres -c "drop database if exists $DB with (force)" > /dev/null 2>&1; [ "$ZPG_TEMPLATE" != "zcallsp_tpl_$$" ] || "${A[@]}" -d postgres -c "drop database if exists $ZPG_TEMPLATE" > /dev/null 2>&1' EXIT
export ZLIVE_BUSINESSES=1   # a business written as live gets its fallback number first, as a real one (tests/lib/live_businesses.sql)
"$REPO/tests/lib/build_live.sh" "$DB" $(grep -qE "^$N( |$)" "$REPO/sql/MANIFEST" && echo "--until $N") > /dev/null || { echo "FAIL build"; exit 1; }
. "$REPO/tests/lib/now_helpers.sh"; zella_launch_industries
F="$REPO/sql/$N.sql"; R="$REPO/sql/rollback/${N}_rollback.sql"; fails=0; passes=0
is() { if [ "$2" = "$3" ]; then echo "PASS $1"; passes=$((passes + 1)); else echo "FAIL $1: got '$2', expected '$3'"; fails=$((fails + 1)); fi; }
code() { sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p' | head -1; }
fp() { "${P[@]}" -c "select md5(string_agg(p.oid::regprocedure::text || md5(pg_get_functiondef(p.oid)) || coalesce(p.proacl::text, ''), ',' order by p.oid::regprocedure::text collate \"C\")) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f'"; }
before=$(fp)
if [ "${BEFORE:-}" != 1 ]; then
  is "refuses repeatable read" "$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${P[@]}" -f "$F" 2>&1 | code)" ISOLATION_REQUIRED
  "${P[@]}" -f "$F" > /dev/null || { echo "FAIL apply"; exit 1; }; one=$(fp)
  "${P[@]}" -f "$F" > /dev/null; is "applies twice, the same" "$(fp)" "$one"
  is "one new function and nothing else" "$("${P[@]}" -c "select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname = '$N'")" 1
  is "signed in people and the server may run it, nobody else" "$("${P[@]}" -c "select string_agg(coalesce(nullif(a.grantee, 0)::regrole::text, 'public'), ' ' order by a.grantee::regrole::text collate \"C\") from pg_proc p, aclexplode(p.proacl) a where p.proname = '$N'")" "authenticated postgres service_role"
fi
out=$("${P[@]}" -f "$HERE/test.sql" 2>&1); rc=$?
passes=$((passes + $(grep -c '^PASS' <<< "$out"))); grep '^PASS' <<< "$out"
[ $rc = 0 ] || { echo "FAIL test: $(grep -m2 -E 'ERROR|CONTEXT' <<< "$out" | tr '\n' ' ')"; fails=$((fails + 1)); }
if [ "${BEFORE:-}" != 1 ]; then
  "${P[@]}" -c "alter function public.$N(uuid, text, boolean, text, timestamptz, timestamptz, integer, jsonb) cost 7" > /dev/null
  is "a changed copy stops the file" "$("${P[@]}" -f "$F" 2>&1 | code)" VERSION_MISMATCH
  is "and stops the rollback" "$("${P[@]}" -f "$R" 2>&1 | code)" ROLLBACK_DRIFT
  "${P[@]}" -c "alter function public.$N(uuid, text, boolean, text, timestamptz, timestamptz, integer, jsonb) cost 100" > /dev/null
  "${P[@]}" -f "$R" > /dev/null && "${P[@]}" -f "$R" > /dev/null; is "the rollback, twice, gives the functions before back exactly" "$(fp)" "$before"
  "${P[@]}" -f "$F" > /dev/null; is "and the file applies again" "$(fp)" "$one"
fi
echo "$passes passed, $fails failed"; [ $fails = 0 ]
