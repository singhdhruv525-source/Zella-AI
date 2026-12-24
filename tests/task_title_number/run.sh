#!/usr/bin/env bash
# sql/zella_task_title_number.sql (a task's title never holds a phone number) on an ISOLATED copy of production, never production
# (QA-1). Made up data (SEC-4). BEFORE=1 runs the checks without the file: they must fail.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"; N=zella_task_title_number
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZTEST_DB:-ztasktn_$$}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-ztasktn_tpl_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" && zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$ZPG_TEMPLATE" template || exit 1
A=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1); P=("${A[@]}" -d "$DB")
trap '"${A[@]}" -d postgres -c "drop database if exists $DB with (force)" > /dev/null 2>&1; [ "$ZPG_TEMPLATE" != "ztasktn_tpl_$$" ] || "${A[@]}" -d postgres -c "drop database if exists $ZPG_TEMPLATE" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" $(grep -qE "^$N( |$)" "$REPO/sql/MANIFEST" && echo "--until $N") > /dev/null || { echo "FAIL build"; exit 1; }
. "$REPO/tests/lib/now_helpers.sh"; zella_launch_industries
F="$REPO/sql/$N.sql"; R="$REPO/sql/rollback/${N}_rollback.sql"; fails=0; passes=0
is() { if [ "$2" = "$3" ]; then echo "PASS $1"; passes=$((passes + 1)); else echo "FAIL $1: got '$2', expected '$3'"; fails=$((fails + 1)); fi; }
code() { sed -nE 's/^.*ERROR: +([A-Z_]+):.*/\1/p' | head -1; }
fp() { "${P[@]}" -c "select md5((select string_agg(p.oid::regprocedure::text || md5(pg_get_functiondef(p.oid)) || coalesce(p.proacl::text, ''), ',' order by p.oid::regprocedure::text collate \"C\") from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f') || (select string_agg(pg_get_triggerdef(oid) || tgenabled::text, ',' order by tgrelid::regclass::text collate \"C\", tgname collate \"C\") from pg_trigger where not tgisinternal))" | grep -E '^[0-9a-f]{32}$' || echo "no fingerprint $RANDOM$RANDOM"; }
before=$(fp)
if [ "${BEFORE:-}" != 1 ]; then
  is "refuses repeatable read" "$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${P[@]}" -f "$F" 2>&1 | code)" ISOLATION_REQUIRED
  "${P[@]}" -f "$F" > /dev/null || { echo "FAIL apply"; exit 1; }; one=$(fp)
  "${P[@]}" -f "$F" > /dev/null; is "applies twice, the same" "$(fp)" "$one"
  is "nobody signed in can call it" "$("${P[@]}" -c "select has_function_privilege('anon', 'public.$N()', 'execute') or has_function_privilege('authenticated', 'public.$N()', 'execute')")" f
fi
out=$("${P[@]}" -f "$HERE/test.sql" 2>&1); rc=$?
passes=$((passes + $(grep -c '^PASS' <<< "$out"))); grep '^PASS' <<< "$out"
[ $rc = 0 ] || { echo "FAIL test: $(grep -m2 -E 'ERROR|CONTEXT' <<< "$out" | tr '\n' ' ')"; fails=$((fails + 1)); }
if [ "${BEFORE:-}" != 1 ]; then
  "${P[@]}" -c "alter function public.$N() cost 7" > /dev/null
  is "a changed copy stops the file" "$("${P[@]}" -f "$F" 2>&1 | code)" VERSION_MISMATCH
  is "and stops the rollback" "$("${P[@]}" -f "$R" 2>&1 | code)" ROLLBACK_DRIFT
  "${P[@]}" -c "alter function public.$N() cost 100" > /dev/null
  "${P[@]}" -f "$R" > /dev/null && "${P[@]}" -f "$R" > /dev/null; is "the rollback, twice, gives what was there before back exactly" "$(fp)" "$before"
  "${P[@]}" -f "$F" > /dev/null; is "and the file applies again" "$(fp)" "$one"
fi
echo "$passes passed, $fails failed"; [ $fails = 0 ]
