#!/usr/bin/env bash
# sql/zella_reminder_retry_wait.sql (D-129) on an isolated copy of production's structure (tests/lib/build_live.sh),
# never production. Test data only, rolled back inside each check; nothing is sent.
# Checks (on sql/zella_envelope_reminders.sql, which comes first): test.sql fails without the file; a changed five
# argument envelope completion stops the file (VERSION_MISMATCH, nothing
# changes); applies twice to the recorded md5s; test.sql passes (the wait in minutes, its bounds, the last try, success,
# envelope checks, unknown reminders, grants); the envelope completion answers exactly as before (five_args.sql printed
# before and after); the rollback (twice, through sql/rollback/run.sh) restores the envelope's structure exactly and
# refuses a changed function; the file applies again.
#   tests/reminder_retry_wait/run.sh      (env ZPG_HOST ZPG_PORT DB ZPG_TEMPLATE)
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${DB:-zlr_reminder_retry_wait_$$}
. "$REPO/tests/lib/own_state.sh" zella_reminder_retry_wait   # applied (sql/MANIFEST): the state before it, then production now
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL could not build the copy"; exit 1; }
# the work envelope comes first in deploy order: this file builds on its completion (CodeAnt on #672)
if ! zown_now; then
psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1 -f "$REPO/sql/zella_envelope_reminders.sql" > /dev/null 2>&1 \
  || { echo "FAIL could not apply sql/zella_envelope_reminders.sql"; exit 1; }
fi
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
F="$REPO/sql/zella_reminder_retry_wait.sql"; RB="$REPO/sql/rollback/zella_reminder_retry_wait_rollback.sql"
S5="public.zella_complete_reminder(uuid,uuid,text,boolean,text)"; S6="public.zella_complete_reminder(uuid,uuid,text,boolean,text,integer)"
OLD3="zella_complete_reminder(uuid,boolean,text)=aa9c84b9bac91b2aad5b67e666c5e9cb"
ENV5="$OLD3,zella_complete_reminder(uuid,uuid,text,boolean,text)=2e2ebb809de474f6d3a08eb94311081d"
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
fp() { "${P[@]}" -f "$REPO/sql/live/fingerprint.sql" | md5sum | cut -c1-32; }
md5s() { "${P[@]}" -c "select string_agg(oid::regprocedure::text || '=' || md5(pg_get_functiondef(oid)), ',' order by 1) from pg_proc where proname = 'zella_complete_reminder'"; }
rollback() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1; }

if ! zown_now; then
[ "$(md5s)" = "$ENV5" ] && ok "the copy has the work envelope's completion" || bad "envelope version: $(md5s)"
"${P[@]}" -f "$HERE/test.sql" > /dev/null 2>&1 && bad "test.sql passed without the file" || ok "test.sql fails without the file"
fi
before=$(fp); three_before=$("${P[@]}" -f "$HERE/five_args.sql" 2>&1)

# a changed envelope completion stops the file and changes nothing
if ! zown_now; then
out=$("${P[@]}" -c "begin" -c "create or replace function public.zella_complete_reminder(p_reminder_id uuid, p_business_id uuid, p_claim_token text, p_ok boolean, p_error text default null) returns text language sql as \$\$ select 'changed' \$\$" -f "$F" 2>&1)
echo "$out" | grep -q VERSION_MISMATCH && [ "$(fp)" = "$before" ] && ok "a changed function stops the file (VERSION_MISMATCH), nothing changes" || bad "guard: $out"

"${P[@]}" -f "$F" > /dev/null && "${P[@]}" -f "$F" > /dev/null && ok "applies twice" || bad "apply"
fi
[ "$(md5s)" = "$OLD3,zella_complete_reminder(uuid,uuid,text,boolean,text)=7025088afd7ce58a262d91bd63a69960,zella_complete_reminder(uuid,uuid,text,boolean,text,integer)=25b476c429805101d0a146629cbc4e73" ] \
  && ok "both versions have the md5s the file records" || bad "md5s: $(md5s)"
out=$("${P[@]}" -f "$HERE/test.sql" 2>&1); n=$(echo "$out" | grep -c 'NOTICE:  PASS')
[ "$n" = 6 ] && ! echo "$out" | grep -q FAIL && ok "test.sql: 6 checks pass (waits and bounds, last try, success, envelope checks, unknown, grants)" || bad "test.sql: $out"
if ! zown_now; then
three_after=$("${P[@]}" -f "$HERE/five_args.sql" 2>&1)
[ "$three_after" = "$three_before" ] && ok "the five argument envelope completion answers exactly as before (retry in 10 minutes, last try, success, finished, two arguments, unknown)" || bad "three args differ: $(diff <(echo "$three_before") <(echo "$three_after"))"

# the rollback refuses a changed new function and changes nothing
"${P[@]}" -c "create or replace function public.zella_complete_reminder(p_reminder_id uuid, p_business_id uuid, p_claim_token text, p_ok boolean, p_error text, p_retry_in_minutes integer) returns text language sql as \$\$ select 'changed' \$\$" > /dev/null
changed=$(md5s); out=$(rollback)
echo "$out" | grep -q ROLLBACK_DRIFT && [ "$(md5s)" = "$changed" ] && ok "the rollback refuses a changed function and changes nothing" || bad "rollback drift: $out"
"${P[@]}" -c "drop function $S6" > /dev/null && "${P[@]}" -f "$F" > /dev/null || bad "could not put this file's version back"

rollback > /dev/null && rollback > /dev/null && [ "$(fp)" = "$before" ] \
  && [ "$(md5s)" = "$ENV5" ] \
  && ok "the rollback (twice) restores the envelope's structure exactly and drops the new version" || bad "rollback: $(md5s)"
[ "$("${P[@]}" -f "$HERE/five_args.sql" 2>&1)" = "$three_before" ] && ok "after the rollback the envelope completion answers as before" || bad "after rollback"
"${P[@]}" -f "$F" > /dev/null && "${P[@]}" -f "$HERE/test.sql" > /dev/null 2>&1 && ok "applies again after the rollback, and test.sql passes" || bad "reapply"
fi

echo
[ $fails -eq 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
