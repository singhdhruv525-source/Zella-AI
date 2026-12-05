#!/usr/bin/env bash
# sql/zella_reminder_retry_wait.sql (D-129) on an isolated copy of production's structure (tests/lib/build_live.sh),
# never production. Test data only, rolled back inside each check; nothing is sent.
# Checks: test.sql fails without the file; a changed three argument version stops the file (VERSION_MISMATCH, nothing
# changes); applies twice to the recorded md5s; test.sql passes (the wait in minutes, its bounds, the last try, success,
# unknown reminders, grants); the three argument version answers exactly as production's did (three_args.sql printed
# before and after); the rollback (twice, through sql/rollback/run.sh) restores production's structure exactly and
# refuses a changed function; the file applies again.
#   tests/reminder_retry_wait/run.sh      (env ZPG_HOST ZPG_PORT DB ZPG_TEMPLATE)
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${DB:-zlr_reminder_retry_wait}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
"$REPO/tests/lib/build_live.sh" "$DB" > /dev/null || { echo "FAIL could not build the copy"; exit 1; }
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
F="$REPO/sql/zella_reminder_retry_wait.sql"; RB="$REPO/sql/rollback/zella_reminder_retry_wait_rollback.sql"
S3="public.zella_complete_reminder(uuid,boolean,text)"; S4="public.zella_complete_reminder(uuid,boolean,text,integer)"
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
fp() { "${P[@]}" -f "$REPO/sql/live/fingerprint.sql" | md5sum | cut -c1-32; }
md5s() { "${P[@]}" -c "select string_agg(oid::regprocedure::text || '=' || md5(pg_get_functiondef(oid)), ',' order by 1) from pg_proc where proname = 'zella_complete_reminder'"; }
rollback() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1; }

[ "$(md5s)" = "zella_complete_reminder(uuid,boolean,text)=d94c4eaa8b17c5d9320d98a8711efd98" ] && ok "the copy has production's version" || bad "production's version: $(md5s)"
"${P[@]}" -f "$HERE/test.sql" > /dev/null 2>&1 && bad "test.sql passed without the file" || ok "test.sql fails without the file"
before=$(fp); three_before=$("${P[@]}" -f "$HERE/three_args.sql" 2>&1)

# a changed three argument version stops the file and changes nothing
out=$("${P[@]}" -c "begin" -c "create or replace function public.zella_complete_reminder(p_reminder_id uuid, p_ok boolean, p_error text default null) returns text language sql as \$\$ select 'changed' \$\$" -f "$F" 2>&1)
echo "$out" | grep -q VERSION_MISMATCH && [ "$(fp)" = "$before" ] && ok "a changed function stops the file (VERSION_MISMATCH), nothing changes" || bad "guard: $out"

"${P[@]}" -f "$F" > /dev/null && "${P[@]}" -f "$F" > /dev/null && ok "applies twice" || bad "apply"
[ "$(md5s)" = "zella_complete_reminder(uuid,boolean,text)=6aeaa464d1351c74f6cf00435a55c37c,zella_complete_reminder(uuid,boolean,text,integer)=dda141c1d4bfb40999cd76f2c818f100" ] \
  && ok "both versions have the md5s the file records" || bad "md5s: $(md5s)"
out=$("${P[@]}" -f "$HERE/test.sql" 2>&1); n=$(echo "$out" | grep -c 'NOTICE:  PASS')
[ "$n" = 5 ] && ! echo "$out" | grep -q FAIL && ok "test.sql: 5 checks pass (waits and bounds, last try, success, unknown, grants)" || bad "test.sql: $out"
three_after=$("${P[@]}" -f "$HERE/three_args.sql" 2>&1)
[ "$three_after" = "$three_before" ] && ok "the three argument version answers exactly as production's did (retry in 10 minutes, last try, success, finished, two arguments, unknown)" || bad "three args differ: $(diff <(echo "$three_before") <(echo "$three_after"))"

# the rollback refuses a changed new function and changes nothing
"${P[@]}" -c "create or replace function public.zella_complete_reminder(p_reminder_id uuid, p_ok boolean, p_error text, p_retry_in_minutes integer) returns text language sql as \$\$ select 'changed' \$\$" > /dev/null
changed=$(md5s); out=$(rollback)
echo "$out" | grep -q ROLLBACK_DRIFT && [ "$(md5s)" = "$changed" ] && ok "the rollback refuses a changed function and changes nothing" || bad "rollback drift: $out"
"${P[@]}" -c "drop function $S4" > /dev/null && "${P[@]}" -f "$F" > /dev/null || bad "could not put this file's version back"

rollback > /dev/null && rollback > /dev/null && [ "$(fp)" = "$before" ] \
  && [ "$(md5s)" = "zella_complete_reminder(uuid,boolean,text)=d94c4eaa8b17c5d9320d98a8711efd98" ] \
  && ok "the rollback (twice) restores production's structure exactly and drops the new version" || bad "rollback: $(md5s)"
[ "$("${P[@]}" -f "$HERE/three_args.sql" 2>&1)" = "$three_before" ] && ok "after the rollback the three argument version answers as before" || bad "after rollback"
"${P[@]}" -f "$F" > /dev/null && "${P[@]}" -f "$HERE/test.sql" > /dev/null 2>&1 && ok "applies again after the rollback, and test.sql passes" || bad "reapply"

echo
[ $fails -eq 0 ] && echo "ALL PASSED" || { echo "$fails FAILED"; exit 1; }
