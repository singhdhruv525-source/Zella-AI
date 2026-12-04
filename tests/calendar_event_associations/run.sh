#!/usr/bin/env bash
# Builds the recorded production schema on the isolated test server only.
set -euo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zcalendar_associations}
. "$REPO/tests/lib/isolated_guard.sh"
zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB"
"$REPO/tests/lib/build_live.sh" "$DB"
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
acl() {
  "${P[@]}" -c "select relacl from pg_class where oid = 'public.appointments'::regclass;
    select attname, attacl from pg_attribute where attrelid = 'public.appointments'::regclass and attnum > 0 order by attnum;"
}
before=$(acl)
migration="$REPO/sql/zella_calendar_event_associations.sql"
"${P[@]}" -f "$migration"
"${P[@]}" -f "$migration"
"${P[@]}" -f "$REPO/tests/calendar_event_associations/test.sql"
"$REPO/sql/rollback/run.sh" "$REPO/sql/rollback/zella_calendar_event_associations_rollback.sql" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q
[[ "$(acl)" == "$before" ]] || { echo "Appointment ACL differs after rollback"; exit 1; }
"${P[@]}" -f "$migration"
echo "PASS calendar association ACL, staff booking and editing, trusted finish, exact rollback and reapply"
