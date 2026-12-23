#!/usr/bin/env bash
# Release 1 relationship and consent checks on an ISOLATED copy of production just before the file (tests/lib/own_state.sh):
# sql/zella_relationships.sql twice, tests/relationships/test.sql, the rollback, and a second apply after it. On production now: test.sql again.
# Never point this at production.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${DB:-zrel_$$}
. "$REPO/tests/lib/own_state.sh" zella_relationships   # applied (sql/MANIFEST): the state before it, then production now
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)   # an array: each value stays one argument
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists \"$DB\" with (force)" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build"; exit 1; }
"${P[@]}" -d "$DB" -f "$REPO/tests/calls/industries_28.sql" > /dev/null || { echo "FAIL production's other industries"; exit 1; }
. "$REPO/tests/lib/now_helpers.sh"; zella_launch_industries
if ! zown_now; then "${P[@]}" -d "$DB" -f "$REPO/tests/channel/fixture.sql" > /dev/null || { echo "FAIL fixture"; exit 1; }; fi   # settings saved before the file
fails=0
if zown_now; then   # production now: the same checks, whatever has replaced a function since
  if out=$("${P[@]}" -d "$DB" -f "$HERE/test.sql" 2>&1); then grep -o 'PASS .*' <<< "$out"; echo "PASS test.sql on production now"; exit 0; fi
  grep -o 'PASS .*' <<< "$out"; echo "FAIL test.sql on production now: $(grep -m3 -E 'ERROR|CONTEXT' <<< "$out" | tr '\n' ' ')"; exit 1
fi
# the guard itself, with psql stood in (no database is touched): refusals must come from the guard's own checks
if out=$(bash "$REPO/tests/lib/isolated_guard_test.sh" 2>&1); then echo "$out" | grep '^PASS'; else echo "FAIL guard checks: $(echo "$out" | grep -m1 -E 'FAIL|REFUSED|rror')"; fails=$((fails + 1)); fi
merge_before=$("${P[@]}" -d "$DB" -c "select md5(pg_get_functiondef('public.zella_merge_customers(uuid,uuid,uuid)'::regprocedure))")
for i in 1 2; do out=$("${P[@]}" -d "$DB" -f "$REPO/sql/zella_relationships.sql" 2>&1) || { echo "FAIL migration run $i: $(echo "$out" | grep -m1 ERROR)"; fails=$((fails + 1)); }; done
if [ $fails = 0 ]; then echo "PASS sql/zella_relationships.sql applies twice"; fi
out=$("${P[@]}" -d "$DB" -f "$HERE/test.sql" 2>&1); code=$?
echo "$out" | grep -o 'PASS .*'
[ $code -ne 0 ] && { echo "FAIL test.sql: $(echo "$out" | grep -m3 -E 'ERROR|CONTEXT' | tr '\n' ' ')"; fails=$((fails + 1)); }
# every new SECURITY DEFINER function sets search_path; nothing new for anon (a failed query is a failure, never a pass)
FN="p.pronamespace = 'public'::regnamespace and p.proname ~ '^zella_(people|relationship|consent|is_authorized)'"
if res=$("${P[@]}" -d "$DB" -c "select count(*) filter (where p.prosecdef), count(*) filter (where p.prosecdef and not exists (select 1 from unnest(coalesce(p.proconfig, '{}')) c where c like 'search\_path=%')), coalesce(string_agg(p.proname, ',') filter (where p.prosecdef and not exists (select 1 from unnest(coalesce(p.proconfig, '{}')) c where c like 'search\_path=%')), '') from pg_proc p where $FN"); then
  IFS='|' read -r ndef nbad badnames <<< "$res"
  if [ "$ndef" -eq 12 ] && [ "$nbad" = 0 ]; then echo "PASS exactly the 12 new SECURITY DEFINER functions exist and all set a search path"; else echo "FAIL search path: $ndef definer functions found, without: ${badnames:-none}"; fails=$((fails + 1)); fi
else echo "FAIL search path check could not run"; fails=$((fails + 1)); fi
if res=$("${P[@]}" -d "$DB" -c "select count(*), coalesce(string_agg(p.proname, ',') filter (where has_function_privilege('anon', p.oid, 'execute')), '') from pg_proc p where $FN"); then
  IFS='|' read -r nfn anon <<< "$res"
  if [ "$nfn" -eq 14 ] && [ -z "$anon" ]; then echo "PASS exactly the 14 new functions exist and the anonymous role can run none of them"; else echo "FAIL anon: $nfn functions found, anon can run: ${anon:-none}"; fails=$((fails + 1)); fi
else echo "FAIL anon check could not run"; fails=$((fails + 1)); fi
# replaying sql/zella_customer_records.sql (it redefines the merge) must keep the relationship step, then everything passes again
merge_hooked=$("${P[@]}" -d "$DB" -c "select md5(pg_get_functiondef('public.zella_merge_customers(uuid,uuid,uuid)'::regprocedure))")
if out=$("${P[@]}" -d "$DB" -f "$REPO/sql/zella_customer_records.sql" 2>&1); then
  hook=$("${P[@]}" -d "$DB" -c "select position('zella_relationships_merge' in pg_get_functiondef('public.zella_merge_customers(uuid,uuid,uuid)'::regprocedure)) > 0")
  replayed=$("${P[@]}" -d "$DB" -c "select md5(pg_get_functiondef('public.zella_merge_customers(uuid,uuid,uuid)'::regprocedure))")
  if [ "$hook" = t ] && [ "$replayed" = "$merge_hooked" ] && out=$("${P[@]}" -d "$DB" -f "$HERE/test.sql" 2>&1); then
    echo "PASS a replay of sql/zella_customer_records.sql keeps the relationship step in the merge (same definition), and all checks pass after it"
  else echo "FAIL after replaying zella_customer_records.sql: hook $hook, same definition $([ "$replayed" = "$merge_hooked" ] && echo yes || echo no) $(echo "$out" | grep -m1 ERROR)"; fails=$((fails + 1)); fi
else echo "FAIL replay of zella_customer_records.sql: $(echo "$out" | grep -m1 ERROR)"; fails=$((fails + 1)); fi
# rollback keeps the data (renamed tables), removes the functions; a second apply works
"${P[@]}" -d "$DB" -c "insert into public.businesses (id, name, timezone) values ('c7000000-0000-0000-0000-0000000000f1', 'R1 Rollback', 'UTC');
  insert into public.customers (id, business_id, first_name) values ('c7000000-0000-0000-0000-0000000001f1', 'c7000000-0000-0000-0000-0000000000f1', 'A'), ('c7000000-0000-0000-0000-0000000001f2', 'c7000000-0000-0000-0000-0000000000f1', 'B');
  insert into public.customer_relationships (business_id, customer_id, related_customer_id, kind) values ('c7000000-0000-0000-0000-0000000000f1', 'c7000000-0000-0000-0000-0000000001f1', 'c7000000-0000-0000-0000-0000000001f2', 'household');
  insert into public.customer_consents (business_id, customer_id, kind, status, given_by_customer_id) values ('c7000000-0000-0000-0000-0000000000f1', 'c7000000-0000-0000-0000-0000000001f1', 'terms', 'granted', 'c7000000-0000-0000-0000-0000000001f1');" > /dev/null
before=$("${P[@]}" -d "$DB" -c "select count(*) from public.customer_relationships")
before_c=$("${P[@]}" -d "$DB" -c "select count(*) from public.customer_consents")
out=$("${P[@]}" -d "$DB" -f "$REPO/sql/rollback/zella_relationships_rollback.sql" 2>&1) || { echo "FAIL rollback: $(echo "$out" | grep -m1 ERROR)"; fails=$((fails + 1)); }
left=$("${P[@]}" -d "$DB" -c "select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname ~ '^zella_(people|relationship|consent|is_authorized)'")
kept=$("${P[@]}" -d "$DB" -c "select count(*) from public.customer_relationships_rolled_back")
kept_c=$("${P[@]}" -d "$DB" -c "select count(*) from public.customer_consents_rolled_back")
merge_after=$("${P[@]}" -d "$DB" -c "select md5(pg_get_functiondef('public.zella_merge_customers(uuid,uuid,uuid)'::regprocedure))")
if [ "$merge_after" = "$merge_before" ]; then echo "PASS rollback restores the customer merge function exactly"; else echo "FAIL rollback changed zella_merge_customers"; fails=$((fails + 1)); fi
if [ "$left" = 0 ] && [ "$before" -ge 1 ] && [ "$kept" = "$before" ] && [ "$before_c" -ge 1 ] && [ "$kept_c" = "$before_c" ]; then echo "PASS rollback removes the functions and keeps the data: $kept relationship row(s) and $kept_c consent row(s) in the *_rolled_back tables"; else echo "FAIL rollback left $left functions, kept $kept of $before relationship and $kept_c of $before_c consent rows"; fails=$((fails + 1)); fi
out=$("${P[@]}" -d "$DB" -f "$REPO/sql/zella_relationships.sql" 2>&1) || { echo "FAIL re-apply: $(echo "$out" | grep -m1 ERROR)"; fails=$((fails + 1)); }
idx=$("${P[@]}" -d "$DB" -c "select count(*) from pg_indexes where tablename = 'customer_relationships'")
if out=$("${P[@]}" -d "$DB" -f "$HERE/test.sql" 2>&1) && [ "$idx" -ge 6 ]; then echo "PASS re-apply after the rollback: fresh tables with their $idx indexes, all checks pass again"
else echo "FAIL after re-apply (indexes $idx): $(echo "$out" | grep -m1 ERROR)"; fails=$((fails + 1)); fi
echo; [ $fails = 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
