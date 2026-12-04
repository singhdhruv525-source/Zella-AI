#!/usr/bin/env bash
# sql/zella_callback_scheduling_edit.sql on an isolated copy of production's schema before it (never production): the test fails
# without the file and passes with it (applied twice); the rollback (twice) restores both functions and their grants
# and production's structure exactly; both files refuse a function that drifted (VERSION_MISMATCH); the file applies
# again after the rollback. The role and business cases are tests/security/callback_scheduling_test.sql.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=zpr_callback_edit_$$
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB"
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
# the state just before this file: production now while it is not in sql/MANIFEST, and the state before it once it
# is listed there after rollout, so the before, apply and rollback checks keep testing the change
"$REPO/tests/lib/build_live.sh" "$DB" --until zella_callback_scheduling_edit
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
F="$REPO/sql/zella_callback_scheduling_edit.sql"; RB="$REPO/sql/rollback/zella_callback_scheduling_edit_rollback.sql"
T="$REPO/tests/security/callback_scheduling_test.sql"
rollback() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q; }
fp() { "${P[@]}" -f "$REPO/sql/live/fingerprint.sql" | md5sum | cut -c1-32; }
fns() {
  "${P[@]}" -c "select string_agg(md5(pg_get_functiondef(oid)) || ':' || coalesce(proacl::text, '') || ':' || proowner::regrole::text, ',' order by oid::regprocedure::text)
    from pg_proc where oid in ('public.zella_staff_create_callback(uuid,text,text,timestamptz,uuid,text)'::regprocedure,
                               'public.zella_call_schedule_callback(uuid,timestamptz,text,text)'::regprocedure)"
}
CS="'public.zella_call_schedule_callback(uuid,timestamptz,text,text)'::regprocedure"
# drift: someone changed the function's body since (one extra statement); restore: put the saved definition back
drift() { "${P[@]}" -c "do \$\$ begin execute regexp_replace(pg_get_functiondef($CS), 'begin', 'begin perform 1;'); end \$\$" > /dev/null; }
saved() { "${P[@]}" -c "select pg_get_functiondef($CS)"; }

if "${P[@]}" -f "$T" > /dev/null 2>&1; then echo "FAIL the test passed without the migration"; exit 1; fi
echo "PASS the test fails without the migration (a viewer's callback goes through)"
before=$(fp); before_fns=$(fns)
"${P[@]}" -f "$F" > /dev/null; after_fns=$(fns); "${P[@]}" -f "$F" > /dev/null
[ "$(fns)" = "$after_fns" ] && [ "$after_fns" != "$before_fns" ] || { echo "FAIL the first apply changed nothing or a second apply changed the functions"; exit 1; }
"${P[@]}" -f "$T" | grep -o 'PASS .*'
rollback > /dev/null; rollback > /dev/null
[ "$(fns)" = "$before_fns" ] || { echo "FAIL the rollback did not restore both functions and their grants exactly"; exit 1; }
[ "$(fp)" = "$before" ] || { echo "FAIL the rollback did not restore production's structure exactly"; exit 1; }
echo "PASS rollback twice restores both functions, their grants and production's structure exactly"
def=$(saved); drift
if out=$("${P[@]}" -f "$F" 2>&1); then echo "FAIL the migration applied over a drifted function"; exit 1; fi
[[ "$out" == *VERSION_MISMATCH* ]] || { echo "FAIL expected VERSION_MISMATCH, got: $out"; exit 1; }
printf '%s;\n' "$def" | "${P[@]}" -f - > /dev/null
"${P[@]}" -f "$F" > /dev/null; def=$(saved); drift
if out=$(rollback 2>&1); then echo "FAIL the rollback ran over a drifted function"; exit 1; fi
[[ "$out" == *VERSION_MISMATCH* ]] || { echo "FAIL expected VERSION_MISMATCH, got: $out"; exit 1; }
printf '%s;\n' "$def" | "${P[@]}" -f - > /dev/null
[ "$(fns)" = "$after_fns" ] || { echo "FAIL the refused rollback changed something"; exit 1; }
echo "PASS the migration and the rollback both refuse a function that drifted (VERSION_MISMATCH)"
rollback > /dev/null; "${P[@]}" -f "$F" > /dev/null
[ "$(fns)" = "$after_fns" ] || { echo "FAIL the file did not apply again after the rollback"; exit 1; }
echo "PASS applies again after the rollback"
