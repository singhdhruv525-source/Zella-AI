#!/usr/bin/env bash
# sql/zella_call_answered.sql on an ISOLATED copy of production (tests/lib/build_live.sh): the test fails before the
# migration; the migration applies twice; the test passes (every case of the definition, the admin Overview's answered
# today per business, grants); the rollback runs twice and puts back exactly what was there (the whole public schema's
# fingerprint, and the summary's applied md5); the migration applies again to the same result; a changed summary or a
# different zella_call_answered is refused (VERSION_MISMATCH), and the rollback refuses drift or a function still
# using the definition (ROLLBACK_DRIFT). Never point this at production.
#   [DB=<name>] [ZPG_TEMPLATE=<name>] tests/call_answered/run.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${DB:-zcallans}
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zlive_callans}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P="psql -h $ZPG_HOST -p $ZPG_PORT -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB"
F="$REPO/sql/zella_call_answered.sql"; RB="$REPO/sql/rollback/zella_call_answered_rollback.sql"
rb() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1; }
"$REPO/tests/lib/build_live.sh" "$DB" || { echo "FAIL build"; exit 1; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
fp() { local o; o=$($P -f "$HERE/fingerprint.sql") || { echo FINGERPRINT_FAILED; return; }; [ ${#o} = 32 ] && echo "$o" || echo FINGERPRINT_EMPTY; }
summary_md5() { $P -c "select md5(pg_get_functiondef('public.zella_admin_industry_summary()'::regprocedure))"; }
new_fns() { $P -c "select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('zella_call_answered', 'zella_call_answered_min_seconds')"; }
before=$(fp); case "$before" in FINGERPRINT_*) echo "FAIL the fingerprint query failed"; exit 1;; esac
[ "$(summary_md5)" = 771fb8fa8101544c0bf7605a1ceef6a0 ] && ok "the copy has production's zella_admin_industry_summary (771fb8fa...)" || bad "the copy's summary is $(summary_md5)"
if $P -f "$HERE/test.sql" > /dev/null 2>&1; then bad "the test passes before the migration"; else ok "before the migration the test fails"; fi

for i in 1 2; do out=$($P -f "$F" 2>&1) || bad "migration run $i: $(echo "$out" | grep -m1 ERROR)"; done
[ $fails = 0 ] && ok "sql/zella_call_answered.sql applies twice"
applied=$(fp)
[ "$applied" != "$before" ] && ok "the fingerprint sees the migration's changes" || bad "the fingerprint did not change"
out=$($P -f "$HERE/test.sql" 2>&1); code=$?
echo "$out" | grep -oE 'PASS .*'
[ $code -ne 0 ] && bad "test: $(echo "$out" | grep -m3 -E 'ERROR|CONTEXT' | tr '\n' ' ')"
[ "$(fp)" = "$applied" ] && ok "the test left nothing behind (it rolls back)" || bad "the test changed the schema"

for i in 1 2; do out=$(rb) || bad "rollback run $i: $(echo "$out" | grep -m1 -E 'ERROR|refused')"; done
[ "$(fp)" = "$before" ] && ok "the rollback runs twice and restores everything exactly (whole public schema fingerprint)" || bad "the rollback left a difference"
[ "$(summary_md5)" = 771fb8fa8101544c0bf7605a1ceef6a0 ] && [ "$(new_fns)" = 0 ] \
  && ok "after the rollback: production's summary (771fb8fa...) and neither new function" || bad "after the rollback: summary $(summary_md5), $(new_fns) new functions"
out=$($P -f "$F" 2>&1) || bad "re-apply: $(echo "$out" | grep -m1 ERROR)"
[ "$(fp)" = "$applied" ] && ok "applied again after the rollback: the same result as the first apply" || bad "the re-apply differs from the first apply"

# drift: a function still using the definition stops the rollback, nothing changed
$P -c "create function public.zz_uses_answered() returns boolean language sql as \$\$ select public.zella_call_answered('inbound','completed',now(),30,null,true,null,6) \$\$" > /dev/null
out=$(rb)
$P -c "drop function public.zz_uses_answered()" > /dev/null
echo "$out" | grep -q ROLLBACK_DRIFT && [ "$(summary_md5)" = 9a11c9cf9c599090202f26db35045383 ] && [ "$(new_fns)" = 2 ] && ok "the rollback refuses while another function calls zella_call_answered (ROLLBACK_DRIFT), nothing changed" \
  || bad "rollback with a dependent function: $(echo "$out" | grep -m1 -E 'ERROR|refused')"
# drift: a changed summary is refused by both files
$P -c "create or replace function public.zella_admin_industry_summary() returns jsonb language sql security definer set search_path = public as \$\$ select '{}'::jsonb \$\$" > /dev/null
out=$($P -f "$F" 2>&1); echo "$out" | grep -q VERSION_MISMATCH && ok "apply refuses a changed summary (VERSION_MISMATCH)" || bad "apply with a changed summary: $(echo "$out" | grep -m1 ERROR)"
out=$(rb); echo "$out" | grep -q ROLLBACK_DRIFT && [ "$(new_fns)" = 2 ] \
  && ok "rollback refuses a changed summary (ROLLBACK_DRIFT) and keeps both new functions" || bad "rollback with a changed summary: $(echo "$out" | grep -m1 ERROR)"
# a different zella_call_answered on a production copy is refused, nothing changed
"$REPO/tests/lib/build_live.sh" "$DB" > /dev/null || { echo "FAIL rebuild"; exit 1; }
$P -c "create function public.zella_call_answered(p_direction text, p_status text, p_ended_at timestamptz, p_duration_seconds integer, p_transfer_status text, p_ai_handled boolean, p_ended_reason text, p_min_seconds integer) returns boolean language sql as \$\$ select true \$\$" > /dev/null
out=$($P -f "$F" 2>&1)
echo "$out" | grep -q VERSION_MISMATCH && [ "$(summary_md5)" = 771fb8fa8101544c0bf7605a1ceef6a0 ] && ok "a different zella_call_answered is refused (VERSION_MISMATCH), the summary unchanged" \
  || bad "a different zella_call_answered: $(echo "$out" | grep -m1 ERROR)"
$P -c "drop function public.zella_call_answered(text, text, timestamptz, integer, text, boolean, text, integer)" > /dev/null
$P -c "create function public.zella_call_answered(p_status text) returns boolean language sql as \$\$ select true \$\$" > /dev/null
out=$($P -f "$F" 2>&1)
echo "$out" | grep -q VERSION_MISMATCH && [ "$(summary_md5)" = 771fb8fa8101544c0bf7605a1ceef6a0 ] && ok "another overload of zella_call_answered is refused (VERSION_MISMATCH)" \
  || bad "an overload: $(echo "$out" | grep -m1 ERROR)"
echo; [ $fails = 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
