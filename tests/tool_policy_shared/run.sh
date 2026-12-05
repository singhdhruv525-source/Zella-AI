#!/usr/bin/env bash
# sql/zella_tool_policy_shared.sql on an isolated copy of production's schema: the test fails without the file, passes
# with it (applied twice); the rollback (twice) restores production's structure exactly; the file applies again.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=zpr_tool_policy_$$
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB"
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -qtAX -v ON_ERROR_STOP=1)
"$REPO/tests/lib/build_live.sh" "$DB"
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
F="$REPO/sql/zella_tool_policy_shared.sql"; RB="$REPO/sql/rollback/zella_tool_policy_shared_rollback.sql"
fp() { "${P[@]}" -f "$REPO/sql/live/fingerprint.sql" | md5sum | cut -c1-32; }
if "${P[@]}" -f "$HERE/test.sql" > /dev/null 2>&1; then echo "FAIL the test passed without the migration"; exit 1; fi
echo "PASS the test fails without the migration"
before=$(fp)
"${P[@]}" -f "$F"; "${P[@]}" -f "$F"
"${P[@]}" -f "$HERE/test.sql"
"$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q
"$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q
[ "$(fp)" = "$before" ] || { echo "FAIL the rollback did not restore production's structure exactly"; exit 1; }
echo "PASS rollback twice restores production's structure exactly"
"${P[@]}" -f "$F"
echo "PASS applies again after the rollback"
# review 6200608422: while a call is still in progress whose emergency marker this file made possible (its business's
# old emergency setting is off), the rollback refuses (the old destination check would honor the marker) and changes
# nothing; once the call has ended it runs. No call data is changed either way (DB-4).
"${P[@]}" -c "insert into public.businesses (id, name) values ('f2000000-0000-0000-0000-000000000020', 'Rollback R');
  insert into public.ai_agents (id, business_id, name, agent_type, is_default) values ('f3000000-0000-0000-0000-000000000020', 'f2000000-0000-0000-0000-000000000020', 'Receptionist', 'receptionist', true);
  insert into public.ai_agent_configs (agent_id, business_id, business_context, escalation_rules) values ('f3000000-0000-0000-0000-000000000020', 'f2000000-0000-0000-0000-000000000020',
    '{\"disabled_tools\": [\"transfer_to_human\"]}', '{\"emergency_enabled\": false, \"transfer_enabled\": true, \"transfer_number\": \"+15555550195\", \"transfer_open_hours_only\": false}');
  insert into public.calls (business_id, direction, status, external_call_id, from_number) values ('f2000000-0000-0000-0000-000000000020', 'inbound', 'answered', 'zt-call-rb1', '+15555550139');" > /dev/null
"${P[@]}" -c "select public.zella_ai_voice('zt-call-rb1', 'f2000000-0000-0000-0000-000000000020', 'emergency', '{\"phone\": \"+15555550139\", \"summary\": \"Fire\"}')" > /dev/null
[ "$("${P[@]}" -c "select escalation_reason from public.calls where external_call_id = 'zt-call-rb1'")" = "emergency" ] || { echo "FAIL the emergency did not mark the call"; exit 1; }
if out=$("$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1); then echo "FAIL the rollback ran while an emergency call was in progress"; exit 1; fi
grep -q "ROLLBACK_BLOCKED" <<< "$out" || { echo "FAIL the rollback failed for another reason: $out"; exit 1; }
[ "$("${P[@]}" -c "select to_regprocedure('public.zella_emergencies_always_on()') is not null")" = "t" ] || { echo "FAIL the refused rollback changed something"; exit 1; }
"${P[@]}" -c "update public.calls set status = 'completed', ended_at = now() where external_call_id = 'zt-call-rb1'" > /dev/null
"$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q
[ "$("${P[@]}" -c "select escalation_reason from public.calls where external_call_id = 'zt-call-rb1'")" = "emergency" ] || { echo "FAIL the rollback changed the call's record"; exit 1; }
"${P[@]}" -c "delete from public.callbacks where business_id = 'f2000000-0000-0000-0000-000000000020'; delete from public.call_messages where business_id = 'f2000000-0000-0000-0000-000000000020';
  delete from public.staff_notifications where business_id = 'f2000000-0000-0000-0000-000000000020'; delete from public.calls where business_id = 'f2000000-0000-0000-0000-000000000020';
  delete from public.ai_agent_configs where agent_id = 'f3000000-0000-0000-0000-000000000020'; delete from public.ai_agents where id = 'f3000000-0000-0000-0000-000000000020';
  delete from public.businesses where id = 'f2000000-0000-0000-0000-000000000020'" > /dev/null
echo "PASS the rollback waits while an emergency call it would expose is in progress, then runs; the call's record is kept"
"${P[@]}" -f "$F"
# sql/zella_transfer_numbers_us.sql's zella_transfer_destination (built, not applied): patched the same way, and the
# rollback gives it back
md() { "${P[@]}" -c "select md5(pg_get_functiondef('public.zella_transfer_destination(text,text,text,text)'::regprocedure))"; }
"$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q
awk '/^-- at call time a saved transfer/,/^end \$\$;/' "$REPO/sql/zella_transfer_numbers_us.sql" | "${P[@]}" -f - > /dev/null
[ "$(md)" = "9d3e7323b6afb696564d1fbad550ed9d" ] || { echo "FAIL the transfer_numbers_us version is not the expected one"; exit 1; }
"${P[@]}" -f "$F"
[ "$(md)" = "0ea3527d90777272974bb2d83ec7eec6" ] || { echo "FAIL the transfer_numbers_us version was not patched as expected"; exit 1; }
"$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q
[ "$(md)" = "9d3e7323b6afb696564d1fbad550ed9d" ] || { echo "FAIL the rollback did not give the transfer_numbers_us version back"; exit 1; }
echo "PASS patches sql/zella_transfer_numbers_us.sql's transfer destination too, and rolls back to it"
