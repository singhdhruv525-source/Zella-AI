#!/usr/bin/env bash
# sql/zella_scheduler_health_fix.sql: puts back the tested zella_admin_scheduler_health() after the copying slip of
# 15 Dec 2026 ("jsonb_each(v_jobs) e(k, v)" for "jsonb_each(v_intents) e(k, v)"). On an ISOLATED copy of production as it
# was just before it (tests/lib/build_live.sh, tests/lib/state_before.sh: applied, so sql/MANIFEST up to it); never
# production (QA-1).
# The copy is built from the files, so it has the tested version; the test first makes production's slipped version
# from it with the same exact text change and proves its md5 is production's (1cda0f9a...).
#   tests/scheduler_health_fix/run.sh            slipped -> fixed, run again, roll back exactly, twice, apply again,
#                                                drift refused, and on the tested version the file and rollback change nothing
#   BEFORE=1 tests/scheduler_health_fix/run.sh   the checks on the slipped version without the file (they must fail)
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${ZTEST_DB:-zt_scheduler_health_fix}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
# state_before.sh builds it afresh (the file is applied: build_live.sh --until), so no build before it (CodeAnt on #845)
"$REPO/tests/lib/state_before.sh" "$DB" zella_scheduler_health_fix || { echo "FAIL the state before this one"; exit 1; }
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
q() { "${P[@]}" -c "$1" 2>&1 | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\|NOTICE\)' | grep -v '^$' | tail -1; }
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_scheduler_health_fix.sql"; RB="$REPO/sql/rollback/zella_scheduler_health_fix_rollback.sql"
SIG="'public.zella_admin_scheduler_health()'::regprocedure"
SLIPPED=1cda0f9aa2e5e4718f5874f39ccfe583; TESTED=d48abcf888e7fcc35e387969d1891c11
MD5="select md5(pg_get_functiondef($SIG))"
ARCH="select count(*) from public.zella_function_archive where migration = 'zella_scheduler_health_fix'"
FP="select md5(string_agg(p.oid::regprocedure::text || md5(pg_get_functiondef(p.oid)) || coalesce(array_to_string(p.proacl, ','), ''), ',' order by p.oid::regprocedure::text)) from pg_proc p where p.pronamespace = 'public'::regnamespace"
# once zella_business_clock is recorded in sql/MANIFEST, the build already holds production's slip
# (sql/live/production_text.sql): put the tested text back here first, so both cases test the same way
if [ "$(q "$MD5")" = $SLIPPED ]; then
  "${P[@]}" -c "do \$\$ begin execute replace(pg_get_functiondef($SIG), 'jsonb_each(v_jobs) e(k, v)', 'jsonb_each(v_intents) e(k, v)'); end \$\$" > /dev/null
  echo "NOTE the build held production's slipped version (sql/live/production_text.sql); the tested text is put back for the checks below"
fi
# the tested version (zella_business_clock.sql applied from its file)
[ "$(q "$MD5")" = $TESTED ] && ok "the copy has zella_business_clock.sql's tested version" || bad "the copy's version is $(q "$MD5")"
tested_fp=$(q "$FP")
# on the tested version the file and its rollback change nothing (the rehearsal's case)
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(q "$FP")" = "$tested_fp" ] && [ "$(q "$ARCH")" = 0 ] && ok "on the tested version the file changes nothing" || bad "file on the tested version"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(q "$FP")" = "$tested_fp" ] && ok "on the tested version the rollback changes nothing" || bad "rollback on the tested version"
# production's state: the same slip made on the tested definition
"${P[@]}" -c "do \$\$ begin execute replace(pg_get_functiondef($SIG), 'jsonb_each(v_intents) e(k, v)', 'jsonb_each(v_jobs) e(k, v)'); end \$\$" > /dev/null
[ "$(q "$MD5")" = $SLIPPED ] && ok "the slipped version made here is production's exactly ($SLIPPED)" || bad "slipped md5 is $(q "$MD5"), not production's"
# why the fix matters beyond the admin view: with the slip, zella_business_clock.sql's own rollback refuses
slipped_fp=$(q "$FP")
[ "$(q "$(cat "$REPO/sql/rollback/zella_business_clock_rollback.sql")")" = ROLLBACK_DRIFT ] && [ "$(q "$FP")" = "$slipped_fp" ] \
  && ok "with the slip, the business clock rollback refuses (ROLLBACK_DRIFT), nothing changed" || bad "business clock rollback on the slipped version"
checks() {
  [ "$(q "$MD5")" = $TESTED ] && ok "zella_admin_scheduler_health is the tested version" || bad "zella_admin_scheduler_health is $(q "$MD5")"
  [ "$(q "select count(*) from pg_proc where oid = $SIG and prosrc like '%jsonb_each(v_intents) e(k, v)%' and prosrc not like '%jsonb_each(v_jobs) e(k, v)%'")" = 1 ] \
    && ok "intent_only reads the intents, not the jobs" || bad "intent_only still reads the jobs"
}
if [ "${BEFORE:-}" = 1 ]; then checks; echo "$passes passed, $fails failed (before the file: the two checks must fail)"; [ $fails -eq 2 ]; exit $?; fi
before=$(q "$FP")
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$passes passed, $fails failed"; exit 1; }
after=$(q "$FP"); checks
[ "$after" = "$tested_fp" ] && ok "every public function and grant is as zella_business_clock.sql left it" || bad "the fixed copy differs from the tested state"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(q "$FP")" = "$after" ] && ok "a second run changes nothing (DB-2)" || bad "second run"
[ "$(q "$ARCH")" = 1 ] && ok "the slipped version is archived" || bad "archive"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(q "$FP")" = "$before" ] && [ "$(q "$ARCH")" = 0 ] \
  && ok "the rollback puts back the slipped version exactly (md5 and grants of every public function)" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(q "$FP")" = "$before" ] && ok "the rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(q "$FP")" = "$after" ] && ok "applies again after the rollback" || bad "re-apply"
# drift: a changed function stops both, and nothing changes
"${P[@]}" -c "create or replace function public.zella_admin_scheduler_health() returns jsonb language sql as 'select null::jsonb'" > /dev/null
drift=$(q "$FP")
[ "$(q "$(cat "$RB")")" = ROLLBACK_DRIFT ] && [ "$(q "$FP")" = "$drift" ] && ok "the rollback refuses a changed function (ROLLBACK_DRIFT), nothing changed" || bad "rollback drift"
[ "$(q "$(cat "$F")")" = VERSION_MISMATCH ] && [ "$(q "$FP")" = "$drift" ] && ok "the file refuses a changed function (VERSION_MISMATCH), nothing changed" || bad "apply drift"
echo "$passes passed, $fails failed"; [ $fails = 0 ]
