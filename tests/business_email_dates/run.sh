#!/usr/bin/env bash
# sql/zella_business_email_dates.sql (AA27, American dates): the three business email functions live since 13 Dec 2026
# write "Dec 15, 2026", never "15 Dec 2026". On an ISOLATED copy of production plus the pending files before it
# (tests/lib/build_live.sh, tests/lib/pending_until.sh); never production (QA-1). No data needed: the dates are read
# from each function's own text, and one real call checks the words a person sees.
#   tests/business_email_dates/run.sh            apply, run again, roll back exactly, twice, apply again, drift refused
#   BEFORE=1 tests/business_email_dates/run.sh   the checks without the file (they must fail)
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${ZTEST_DB:-zt_business_email_dates}
. "$REPO/tests/lib/own_state.sh" zella_business_email_dates   # applied (sql/MANIFEST): the state before it, then production now
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
q() { "${P[@]}" -c "$1" 2>&1 | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\|NOTICE\)' | grep -v '^$' | tail -1; }
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_business_email_dates.sql"; RB="$REPO/sql/rollback/zella_business_email_dates_rollback.sql"
SIGS="'public.zella_business_email_mailbox_link_issue(uuid,uuid,text)'::regprocedure, 'public.zella_business_email_pending_domains_run()'::regprocedure, 'public.zella_business_email_status(uuid)'::regprocedure"
FP="select md5(string_agg(p.oid::regprocedure::text || md5(pg_get_functiondef(p.oid)) || coalesce(array_to_string(p.proacl, ','), ''), ',' order by p.oid::regprocedure::text)) from pg_proc p where p.pronamespace = 'public'::regnamespace"
checks() {
  [ "$(q "select count(*) from pg_proc where oid in ($SIGS) and prosrc like '%FMDD Mon YYYY%'")" = 0 ] \
    && ok "no business email function writes day before month ('15 Dec 2026')" || bad "a business email function still writes '15 Dec 2026'"
  [ "$(q "select count(*) from pg_proc where oid in ($SIGS) and prosrc like '%''Mon FMDD, YYYY''%'")" = 3 ] \
    && ok "all three write 'Dec 15, 2026' (AA27)" || bad "the American date is missing in one of the three"
  [ "$(q "select to_char(timestamptz '2026-12-15 15:00+00' at time zone 'America/New_York', 'Mon FMDD, YYYY')")" = "Dec 15, 2026" ] \
    && ok "the words a person sees: Dec 15, 2026" || bad "date words"
}
# before the file: the two checks of the functions' own text must fail (the third, the date words, holds either way);
# the run fails when they don't, so a check that stopped catching the missing file shows
if [ "${BEFORE:-}" = 1 ]; then checks; echo "$passes passed, $fails failed (before the file: the two text checks must fail)"; [ $fails -eq 2 ]; exit $?; fi
before=$(q "$FP")
if ! zown_now; then
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$passes passed, $fails failed"; exit 1; }
after=$(q "$FP")
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(q "$FP")" = "$after" ] && ok "a second run changes nothing (DB-2)" || bad "second run"
fi
checks
[ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_business_email_dates'")" = 3 ] && ok "the three earlier versions are archived" || bad "archive"
if ! zown_now; then
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(q "$FP")" = "$before" ] && [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_business_email_dates'")" = 0 ] \
  && ok "the rollback puts back all three exactly (md5 and grants of every public function)" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(q "$FP")" = "$before" ] && ok "the rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(q "$FP")" = "$after" ] && ok "applies again after the rollback" || bad "re-apply"
# drift: a changed function stops both, and nothing changes
"${P[@]}" -c "create or replace function public.zella_business_email_status(p_business_id uuid) returns jsonb language sql as 'select null::jsonb'" > /dev/null
drift=$(q "$FP")
[ "$(q "$(cat "$RB")")" = ROLLBACK_DRIFT ] && [ "$(q "$FP")" = "$drift" ] && ok "the rollback refuses a changed function (ROLLBACK_DRIFT), nothing changed" || bad "rollback drift"
"${P[@]}" -c "delete from public.zella_function_archive where migration = 'zella_business_email_dates'" > /dev/null
[ "$(q "$(cat "$F")")" = VERSION_MISMATCH ] && [ "$(q "$FP")" = "$drift" ] && ok "the file refuses a changed function (VERSION_MISMATCH), nothing changed" || bad "apply drift"
fi
echo "$passes passed, $fails failed"; [ $fails = 0 ]
