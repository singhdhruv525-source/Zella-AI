#!/usr/bin/env bash
# Isolated manifest fixture only. No calls or notifications are sent.
set -euo pipefail
cd "$(dirname "$0")/../.."
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zcallback_template}
db=${ZTEST_DB:-zcallback_auth}
. tests/lib/isolated_guard.sh
zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$db"
tests/lib/build_live.sh "$db"
p=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$db" -v ON_ERROR_STOP=1 -qtAX)
migration=sql/zella_staff_callback_authorization.sql
rollback=sql/rollback/zella_staff_callback_authorization_rollback.sql
test_sql=tests/staff_callback_authorization/test.sql
snapshot() {
  "${p[@]}" -c "select p.oid::regprocedure, md5(pg_get_functiondef(p.oid)), p.proowner, p.proacl
    from pg_proc p where p.pronamespace = 'public'::regnamespace
      and proname in ('zella_staff_create_callback','zella_call_schedule_callback','zella_create_callback') order by proname"
}

before=$(snapshot)
"${p[@]}" -f "$migration"
after=$(snapshot)
[[ "$before" != "$after" ]]
"${p[@]}" -f "$migration"
[[ "$(snapshot)" == "$after" ]]
"${p[@]}" -f "$rollback" -f "$rollback"
[[ "$(snapshot)" == "$before" ]]
"${p[@]}" -f "$migration"
[[ "$(snapshot)" == "$after" ]]
"${p[@]}" -f "$test_sql"

for f in zella_customer_timezone zella_reminder_times zella_usage_month zella_contact_window; do
  "${p[@]}" -f "sql/$f.sql"
done
"${p[@]}" -f "$test_sql"
"${p[@]}" -f sql/rollback/zella_contact_window_rollback.sql
[[ "$(snapshot)" == "$after" ]]
"${p[@]}" -f "$test_sql"
