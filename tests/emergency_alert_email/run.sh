#!/usr/bin/env bash
# sql/zella_emergency_alert_email.sql on an isolated copy of production's schema with sql/zella_tool_policy_shared.sql
# (#235) applied first: the test fails without the file, passes with it (applied twice); the rollback (twice) restores
# that state exactly; the file applies again; it also patches sql/zella_business_clock.sql's claim and rolls back to
# it; a changed function stops the file and the rollback; without #235 the file refuses.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=zpr_emergency_email_$$
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB"
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
"$REPO/tests/lib/build_live.sh" "$DB"
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
F="$REPO/sql/zella_emergency_alert_email.sql"; RB="$REPO/sql/rollback/zella_emergency_alert_email_rollback.sql"
rb() { "$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q; }
fp() { "${P[@]}" -f "$REPO/sql/live/fingerprint.sql" | md5sum | cut -c1-32; }
md() { "${P[@]}" -c "select md5(pg_get_functiondef('public.$1'::regprocedure))"; }
if "${P[@]}" -f "$F" > /dev/null 2>&1; then echo "FAIL the file applied without #235"; exit 1; fi
echo "PASS without #235 (sql/zella_tool_policy_shared.sql) the file refuses"
"${P[@]}" -f "$REPO/sql/zella_tool_policy_shared.sql" > /dev/null
if "${P[@]}" -f "$HERE/test.sql" > /dev/null 2>&1; then echo "FAIL the test passed without the migration"; exit 1; fi
echo "PASS the test fails without the migration"
before=$(fp)
"${P[@]}" -f "$F"; "${P[@]}" -f "$F"
"${P[@]}" -f "$HERE/test.sql" 2>&1 | grep -o 'PASS .*'
rb; rb
[ "$(fp)" = "$before" ] || { echo "FAIL the rollback did not restore the state exactly"; exit 1; }
echo "PASS rollback twice restores the state before it exactly"
"${P[@]}" -f "$F"
echo "PASS applies again after the rollback"
# sql/zella_business_clock.sql's claim (built, not applied): patched the same way, and the rollback gives it back
rb
awk '/^CREATE OR REPLACE FUNCTION public.zella_claim_notification_emails/,/^end \$function\$;/' "$REPO/sql/zella_business_clock.sql" \
  | "${P[@]}" -c "set check_function_bodies = off" -f - > /dev/null
clock=$(md "zella_claim_notification_emails(integer)")
"${P[@]}" -f "$F"
[ "$(md "zella_claim_notification_emails(integer)")" = "4fcec37312455fefaa5e4e3dae24b499" ] || { echo "FAIL the business clock claim was not patched as expected"; exit 1; }
rb
[ "$(md "zella_claim_notification_emails(integer)")" = "$clock" ] && [ "$clock" = "6be0e9f364b62a9f1057c588d0cdd566" ] || { echo "FAIL the business clock claim did not come back"; exit 1; }
echo "PASS patches sql/zella_business_clock.sql's claim too, and rolls back to it"
# a changed function stops the rollback without changing anything, and stops the file
"${P[@]}" -f "$F"
"${P[@]}" -c "do \$\$ begin execute replace(pg_get_functiondef('public.zella_claim_notification_emails(integer)'::regprocedure), 'v_found int;', 'v_found int; -- changed'); end \$\$"
if rb > /dev/null 2>&1; then echo "FAIL the rollback ran over a changed function"; exit 1; fi
[ "$("${P[@]}" -c "select count(*) from public.zella_function_archive where migration = 'zella_emergency_alert_email'")" = "2" ] || { echo "FAIL the refused rollback changed something"; exit 1; }
echo "PASS a changed function stops the rollback and nothing changes"
if "${P[@]}" -f "$F" > /dev/null 2>&1; then echo "FAIL the file applied over a changed function"; exit 1; fi
echo "PASS a changed function stops the file (VERSION_MISMATCH)"
