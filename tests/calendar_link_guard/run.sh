#!/usr/bin/env bash
# sql/zella_calendar_link_guard.sql on an isolated copy of production's schema: the test fails without the file, passes
# with it (applied twice); the rollback (twice) restores production's structure exactly; the file applies again.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=zpr_calendar_link_$$
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB"
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
"$REPO/tests/lib/build_live.sh" "$DB"
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
F="$REPO/sql/zella_calendar_link_guard.sql"; RB="$REPO/sql/rollback/zella_calendar_link_guard_rollback.sql"
fp() { "${P[@]}" -f "$REPO/sql/live/fingerprint.sql" | md5sum | cut -c1-32; }
if "${P[@]}" -f "$HERE/test.sql" > /dev/null 2>&1; then echo "FAIL the test passed without the migration"; exit 1; fi
echo "PASS the test fails without the migration"
# the read only check run before applying: a planted event id no sync recorded counts, a synced one doesn't
"${P[@]}" -c "begin; insert into public.businesses (id, name) values ('0cc00000-0000-0000-0000-0000000000c0', 'Check C');
  insert into public.appointments (id, business_id, title, status, start_time, end_time, external_event_id) values
    ('0cc00000-0000-0000-0000-0000000000c1', '0cc00000-0000-0000-0000-0000000000c0', 'Planted', 'confirmed', now() + interval '5 days', now() + interval '5 days 1 hour', 'planted-event'),
    ('0cc00000-0000-0000-0000-0000000000c2', '0cc00000-0000-0000-0000-0000000000c0', 'Synced', 'confirmed', now() + interval '6 days', now() + interval '6 days 1 hour', 'synced-event');
  insert into public.calendar_sync_queue (business_id, appointment_id, action, status, event_id) values
    ('0cc00000-0000-0000-0000-0000000000c0', '0cc00000-0000-0000-0000-0000000000c2', 'upsert', 'done', 'synced-event'); commit;" > /dev/null
[ "$("${P[@]}" -f "$HERE/pre_apply_check.sql" | tr -d ' ')" = "2|1|1" ] || { echo "FAIL pre apply check: $("${P[@]}" -f "$HERE/pre_apply_check.sql")"; exit 1; }
"${P[@]}" -c "delete from public.calendar_sync_queue where business_id = '0cc00000-0000-0000-0000-0000000000c0';
  delete from public.appointments where business_id = '0cc00000-0000-0000-0000-0000000000c0'; delete from public.businesses where id = '0cc00000-0000-0000-0000-0000000000c0'" > /dev/null
echo "PASS the pre apply check counts an event id no calendar sync recorded, and not a synced one"
before=$(fp)
"${P[@]}" -f "$F"; "${P[@]}" -f "$F"
"${P[@]}" -f "$HERE/test.sql"
"$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q
"$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q
[ "$(fp)" = "$before" ] || { echo "FAIL the rollback did not restore production's structure exactly"; exit 1; }
echo "PASS rollback twice restores production's structure exactly"
"${P[@]}" -f "$F"
echo "PASS applies again after the rollback"
