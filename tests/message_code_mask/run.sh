#!/usr/bin/env bash
# sql/zella_message_code_mask.sql on an isolated copy of production's schema: the test fails without the file, passes
# with it (applied twice); the rollback (twice) restores production's structure exactly; the file applies again.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=zpr_message_code_mask_$$
. "$REPO/tests/lib/own_state.sh" zella_message_code_mask   # applied (sql/MANIFEST): the state before it, then production now
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB"
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"}
. "$REPO/tests/lib/now_helpers.sh"; zown_sql "$HERE/test.sql"
F="$REPO/sql/zella_message_code_mask.sql"; RB="$REPO/sql/rollback/zella_message_code_mask_rollback.sql"
fp() { "${P[@]}" -f "$REPO/sql/live/fingerprint.sql" | md5sum | cut -c1-32; }
if "${P[@]}" -f "$HERE/test.sql" > /dev/null 2>&1; then echo "FAIL the test passed without the migration"; exit 1; fi
echo "PASS the test fails without the migration"
before=$(fp)
"${P[@]}" -f "$F"; "${P[@]}" -f "$F"
"${P[@]}" -f "$HERE/test.sql"
# a message log view changed since: the file refuses (VERSION_MISMATCH) and the rollback refuses (ROLLBACK_DRIFT),
# both leaving the view as it is
"${P[@]}" -c "create or replace view public.sms_message_log with (security_invoker = false, security_barrier = true) as
  select * from public.sms_message_log where false"
vd() { "${P[@]}" -c "select md5(pg_get_viewdef('public.sms_message_log'::regclass))"; }
drifted=$(vd)
out=$("${P[@]}" -f "$F" 2>&1) && { echo "FAIL the file replaced a changed view"; exit 1; }
[[ "$out" == *VERSION_MISMATCH* ]] && [ "$(vd)" = "$drifted" ] || { echo "FAIL drift on apply: $out"; exit 1; }
out=$("${P[@]}" -f "$RB" 2>&1) && { echo "FAIL the rollback dropped a changed view"; exit 1; }
[[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$(vd)" = "$drifted" ] || { echo "FAIL drift on rollback: $out"; exit 1; }
echo "PASS a changed message log view stops the file and the rollback, and stays as it is"
"${P[@]}" -c "drop view public.sms_message_log"; "${P[@]}" -f "$F"
"$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q
"$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q
[ "$(fp)" = "$before" ] || { echo "FAIL the rollback did not restore production's structure exactly"; exit 1; }
echo "PASS rollback twice restores production's structure exactly"
"${P[@]}" -f "$F"
echo "PASS applies again after the rollback"
