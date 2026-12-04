#!/bin/bash
# Locations step 5 (sql/zella_location_go_live.sql): each new location's ten step go-live checklist (SUP-4, AA11),
# the business owner's sign-off, the setup test call blocked while the "Setup test calls" switch is off (AA6), going
# live only when ready, metered days starting for a paid extra (LO5), and the exact rollback (DB-4).
# No call is placed: a test call request is only recorded (NN-3).
set -u
. "$(dirname "$0")/../locations/lib.sh"
loc_build ${ZT_DB:-zloc_golive}
M=zella_location_go_live
loc_people
BA=$(mkbiz 'Test Acme Salons'); BB=$(mkbiz 'Test Other Salon')
industry "$BA" beauty-salon; plan "$BA" apex 3 > /dev/null
member "$BA" "${U}01" owner > /dev/null; member "$BA" "${U}02" admin > /dev/null; member "$BA" "${U}03" manager > /dev/null; member "$BB" "${U}06" owner > /dev/null
AG=$(q "insert into public.ai_agents (business_id, name, agent_type, is_default) values ('$BA', 'Receptionist', 'receptionist', true) returning id" | head -1)
q "insert into public.ai_agent_configs (agent_id, business_id, knowledge_base) values ('$AG', '$BA', '{\"services\":[{\"name\":\"Haircut\"},{\"name\":\"Color\"}]}')" > /dev/null
# the business's texting registration (LO12) as sql/zella_texting_registration.sql keeps it (that file is on another branch)
q "create table public.texting_registrations (business_id uuid primary key, status text not null)" > /dev/null
for f in zella_locations zella_location_reservations zella_location_pilot zella_location_lifecycle; do apply $f || { bad "needs $f: $(apply_err $f)"; loc_done; exit 1; }; done
BEFORE=$(snapshot)
apply $M && ok "applies" || { bad "apply: $(apply_err $M)"; loc_done; exit 1; }
AFTER=$(snapshot)
apply $M && [ "$(snapshot)" = "$AFTER" ] && ok "applies again with no change (safe to run twice)" || bad "second apply: $(apply_err $M)"
rollback $M && [ "$(snapshot)" = "$BEFORE" ] && ok "rollback restores everything exactly" || bad "rollback: $(rollback_err $M)"
[ "$(q "select count(*) from public.live_switch_catalog where key = 'setup_test_calls_enabled'")/$(q "select count(*) from public.platform_settings where key = 'setup_test_calls_enabled'")" = 0/0 ] \
  && ok "the rollback removes the switch's catalog row and its setting" || bad "catalog row left after rollback"
rollback $M && [ "$(snapshot)" = "$BEFORE" ] && ok "rollback runs twice" || bad "second rollback"
apply $M && [ "$(snapshot)" = "$AFTER" ] && ok "applies again after the rollback, to the same state" || bad "re-apply"
OLD=$(q "insert into public.live_switch_requests (switch_key, reason, requested_by, created_at, expires_at) values ('setup_test_calls_enabled', 'Old ask', '${U}07', now() - interval '5 days', now() - interval '3 days') returning id" | head -1)
q "update public.live_switch_requests set expires_at = now() + interval '1 day' where id = '$OLD'" > /dev/null
[ "$(rollback_try $M)" = ROLLBACK_BLOCKED ] && ok "rollback refuses while a request to turn test calls on can still be approved" || bad "open request: $(rollback_err $M)"
q "update public.live_switch_requests set expires_at = now() - interval '3 days' where id = '$OLD'" > /dev/null
rollback $M && apply $M && ok "an expired request (still stored as requested) doesn't block the rollback" || bad "expired request: $(rollback_err $M)"
q "delete from public.live_switch_requests where id = '$OLD'" > /dev/null
# a request to turn test calls on that arrives while the rollback runs can't be stored after the switch is gone:
# session 0 holds the requests table so the rollback queues first; the request then arrives and must wait for the rollback
TMPD=$(mktemp -d)
seen() { q "select count(*) from pg_stat_activity where datname = current_database() and application_name = '$1' and ${2:-wait_event_type = 'Lock'}"; }
( PGAPPNAME=zhold "${P[@]}" -c "begin" -c "lock table public.live_switch_requests in share mode" -c "select pg_sleep(4)" -c "commit" > /dev/null 2>&1 ) &
UP=no; for i in $(seq 100); do [ "$(seen zhold "query like 'select pg_sleep%'")" = 1 ] && { UP=yes; break; }; sleep 0.1; done
[ "$UP" = yes ] && ( PGAPPNAME=zrb "${P[@]}" -f "$REPO/sql/rollback/${M}_rollback.sql" > "$TMPD/rb" 2>&1 ) &
RB=no; for i in $(seq 50); do [ "$(seen zrb)" = 1 ] && { RB=yes; break; }; sleep 0.1; done
[ "$RB" = yes ] && ( PGAPPNAME=zreq "${P[@]}" -c "set role service_role" \
    -c "select public.zella_live_switch_request_on('${U}07', 'setup_test_calls_enabled', null, 'Turn on test calls')" > "$TMPD/req" 2>&1 ) &
RQ=no; for i in $(seq 50); do [ "$(seen zreq)" = 1 ] && { RQ=yes; break; }; sleep 0.1; done
wait
[ "$RB/$RQ" = yes/yes ] && ! grep -q ERROR "$TMPD/rb" && grep -q UNKNOWN_SWITCH "$TMPD/req" \
  && [ "$(q "select count(*) from public.live_switch_requests where switch_key = 'setup_test_calls_enabled' and status = 'requested'")" = 0 ] \
  && ok "a request that arrives during the rollback waits, then finds the switch gone (UNKNOWN_SWITCH): no request is left to turn it back on" \
  || bad "request during rollback: rollback waited $RB, request waited $RQ; $(grep -m1 ERROR "$TMPD/rb"); $(grep -m1 -E 'ERROR|^[0-9a-f-]{36}$' "$TMPD/req")"
q "delete from public.live_switch_requests where switch_key = 'setup_test_calls_enabled'" > /dev/null; rm -rf "$TMPD"
apply $M || bad "re-apply after the request race: $(apply_err $M)"
[ "$(q "select value from public.platform_settings where key = 'setup_test_calls_enabled'")/$(q "select count(*) from public.live_switch_catalog where key = 'setup_test_calls_enabled'")" = "false/1" ] \
  && ok "the Setup test calls switch exists in the live switch catalog and starts off (AA6, ARC-8)" || bad "switch"

pilot_on "$BA"
LMAIN=$(q "select id from public.locations where business_id = '$BA' and is_main")
LUP=$(as "${U}01" "select public.zella_location_add('$BA', 'Uptown', 'America/Chicago') ->> 'location_id'")
gl() { as "${U}01" "select public.zella_location_go_live_state('$LUP') $1"; }
[ "$(as "${U}01" "select public.zella_location_go_live_state('$LMAIN') ->> 'uses_business_checklist'")" = true ] && ok "the main location keeps the business's own checklist" || bad "main"
[ "$(gl "->> 'total'")/$(gl "->> 'done'")/$(gl "->> 'ready'")" = "10/1/false" ] && ok "a new location has ten steps, one done (the business's services), not ready" || bad "initial $(gl "")"
[ "$(gl "-> 'steps' -> 7 ->> 'state'")/$(gl "-> 'steps' -> 7 ->> 'blocking'")" = "warning/false" ] && ok "no staff is a warning, never a block (LO7)" || bad "staff"
[ "$(as "${U}06" "select public.zella_location_go_live_state('$LUP')")" = NOT_ALLOWED ] && ok "another business can't read the checklist" || bad "cross read"
[ "$(as "${U}01" "select public.zella_location_go_live('$LUP')")" = NOT_READY ] && ok "it can't go live before every step is done" || bad "early live"
# do the steps a business does
q "insert into public.business_phone_numbers (business_id, e164, status, location_id) values ('$BA', '+15555550142', 'active', '$LUP')" > /dev/null
q "insert into public.business_hours (business_id, weekday, opens, closes) values ('$BA', 1, '09:00', '17:00')" > /dev/null
as "${U}02" "select public.zella_location_setting_set('$LUP', 'transfers', '{\"transfer_number\":\"+15555550199\"}')" > /dev/null
as "${U}02" "select public.zella_location_setting_set('$LUP', 'greeting', '\"Thank you for calling Acme Salons, Uptown.\"')" > /dev/null
as "${U}02" "select public.zella_location_setting_set('$LUP', 'services', '[\"Haircut\"]')" > /dev/null
as "${U}02" "select public.zella_location_setting_set('$LUP', 'knowledge', '[{\"question\":\"Where do I park?\",\"answer\":\"Behind the building.\"}]')" > /dev/null
[ "$(gl "->> 'next'")" = texting ] && ok "number, hours, transfers and greeting done: next is texting" || bad "next texting $(gl "->> 'next'")"
q "insert into public.texting_registrations values ('$BA', 'approved')" > /dev/null
[ "$(gl "->> 'next'")" = test_call ] && ok "texting, services and knowledge done (AA11): next is the test call" || bad "next test call $(gl "->> 'next'")"
[ "$(as "${U}01" "select public.zella_location_signoff('$LUP')")" = STEPS_NOT_DONE ] && ok "the owner can't sign off before the test call" || bad "early signoff"

# ---- the test call (AA6): off by default, two people to turn on, only the location's own number, every one logged
[ "$(as "${U}09" "select public.zella_location_test_call_request('$LUP', 'Setup check')" aal2)" = SETUP_TEST_CALLS_OFF ] && ok "with the switch off, no test call can be asked for" || bad "switch off"
[ "$(q "select count(*) from public.location_test_calls")" = 0 ] && ok "(nothing was recorded)" || bad "recorded while off"
ID=$(srv "select public.zella_live_switch_request_on('${U}10', 'setup_test_calls_enabled', null, 'Setup week')")
[ "$(q "select value from public.platform_settings where key = 'setup_test_calls_enabled'")" = false ] && ok "asked by the partner only: still off (AA2)" || bad "one person"
srv "select public.zella_live_switch_decide('${U}07', '$ID', true, 'ON', 'Owner agrees')" > /dev/null
[ "$(as "${U}01" "select public.zella_location_test_call_request('$LUP', 'Setup check')")" = NOT_ALLOWED ] && ok "a business owner can't ask for one (platform admins place setup calls)" || bad "owner test call"
[ "$(as "${U}08" "select public.zella_location_test_call_request('$LUP', 'Setup check')" aal2)" = NOT_ALLOWED ] && ok "businesses.view alone can't" || bad "view test call"
[ "$(as "${U}09" "select public.zella_location_test_call_request('$LUP', 'x')" aal2)" = REASON_REQUIRED ] && ok "a reason is required" || bad "reason"
TC=$(as "${U}09" "select public.zella_location_test_call_request('$LUP', 'Setup check') ->> 'test_call_id'" aal2)
[ "$(q "select n.e164 from public.location_test_calls t join public.business_phone_numbers n on n.id = t.number_id where t.id = '$TC'")" = "+15555550142" ] \
  && ok "with the switch on, a platform admin asks; it can only go to the location's own number" || bad "request $TC"
[ "$(as "${U}09" "select public.zella_location_test_call_request('$LUP', 'Again')" aal2)" = TEST_CALL_OPEN ] && ok "one open test call per location" || bad "open"
[ "$(q "select count(*) from public.audit_logs where action = 'location.test_call_requested'")" = 1 ] && ok "every test call is logged and audited" || bad "audit"
[ -n "$(as "${U}09" "select public.zella_location_test_call_result('$TC', true)" aal2 | grep -i 'permission denied')" ] && ok "only the server records the result" || bad "result grant"
srv "select public.zella_location_test_call_result('$TC', true, 'Answered as Uptown')" > /dev/null
[ "$(gl "->> 'next'")" = owner_signoff ] && ok "a passed test call: next is the owner's sign-off" || bad "after test call"
# a later request whose transaction started earlier (an older created_at) still supersedes the pass: request order counts
TCX=$(q "insert into public.location_test_calls (business_id, location_id, number_id, reason, requested_by, created_at) select '$BA', '$LUP', number_id, 'Again', '${U}09', now() - interval '1 hour' from public.location_test_calls where id = '$TC' returning id" | head -1)
[ "$(gl "->> 'next'")" = test_call ] && ok "a newer test call request, still open, supersedes the earlier pass even with an older start time" || bad "request order: $(gl "->> 'next'")"
q "delete from public.location_test_calls where id = '$TCX'" > /dev/null
[ "$(as "${U}02" "select public.zella_location_signoff('$LUP')")" = NOT_ALLOWED ] && ok "a business admin can't sign off for the owner (AA11)" || bad "admin signoff"
[ "$(as "${U}09" "select public.zella_location_signoff('$LUP', 'Owner asked')" aal2)" = NOT_ALLOWED ] && ok "a platform admin can't sign off for the owner" || bad "platform signoff"
[ "$(as "${U}01" "select public.zella_location_signoff('$LUP') ->> 'ready'")" = true ] && ok "the business owner signs off: ready" || bad "signoff"
[ "$(as "${U}03" "select public.zella_location_go_live('$LUP')")" = NOT_ALLOWED ] && ok "a manager can't take it live" || bad "manager live"
[ "$(as "${U}02" "select public.zella_location_go_live('$LUP') ->> 'result'")" = live ] && [ "$(q "select status || '|' || (went_live_at is not null) from public.locations where id = '$LUP'")" = "active|true" ] \
  && ok "an admin takes it live" || bad "live"
[ "$(q "select count(*) from public.location_extra_periods")" = 0 ] && ok "an included location starts no paid days" || bad "included days"
[ "$(as "${U}09" "select public.zella_location_test_call_request('$LUP', 'After live')" aal2)" = NOT_IN_SETUP ] && ok "test calls are for setup only" || bad "after live"
# a paid extra going live starts its metered days (LO5)
as "${U}02" "select public.zella_location_add('$BA', 'Lakeside')" > /dev/null
RID=$(as "${U}01" "select public.zella_location_add('$BA', 'Harbor', null, null, '$LUP', 'Opening in March') ->> 'request_id'")
LHB=$(as "${U}10" "select public.zella_location_request_decide('$RID', true, 'Approved') ->> 'location_id'" aal2)
q "insert into public.business_phone_numbers (business_id, e164, status, location_id) values ('$BA', '+15555550143', 'active', '$LHB')" > /dev/null
as "${U}02" "select public.zella_location_setting_set('$LHB', 'knowledge', '[{\"question\":\"Where is it?\",\"answer\":\"At the harbor.\"}]')" > /dev/null
TC2=$(as "${U}09" "select public.zella_location_test_call_request('$LHB', 'Setup check') ->> 'test_call_id'" aal2); srv "select public.zella_location_test_call_result('$TC2', true)" > /dev/null
# turning the switch off waits for a request that read it as on and is still recording (the switch row is share locked)
TMPD=$(mktemp -d)
( PGAPPNAME=zsw1 "${P[@]}" -c "begin" -c "select 1 from public.locations where id = '$LHB' for update" -c "select pg_sleep(4)" -c "commit" > /dev/null 2>&1 ) &
UP=no; for i in $(seq 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zsw1' and query like 'select pg_sleep%'")" = 1 ] && { UP=yes; break; }; sleep 0.1; done
( PGAPPNAME=zsw2 "${P[@]}" -c "begin" -c "select set_config('request.jwt.claims', json_build_object('sub','${U}09','role','authenticated','aal','aal2')::text, true)" -c "set local role authenticated" \
    -c "select public.zella_location_test_call_request('$LHB', 'Second check') ->> 'test_call_id'" -c "commit" > "$TMPD/r2" 2>&1 ) &
W2=no; for i in $(seq 30); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zsw2' and wait_event_type = 'Lock'")" = 1 ] && { W2=yes; break; }; sleep 0.1; done
( PGAPPNAME=zsw3 "${P[@]}" -c "set role service_role" -c "select public.zella_live_switch_off('${U}07', 'setup_test_calls_enabled', null, 'OFF', 'Pause test calls')" > "$TMPD/r3" 2>&1 ) &
W3=no; for i in $(seq 20); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zsw3' and wait_event_type = 'Lock'")" = 1 ] && { W3=yes; break; }; sleep 0.1; done
wait
TC3=$(grep -m1 -oE '^[0-9a-f-]{36}$' "$TMPD/r2")
[ "$UP/$W2/$W3" = yes/yes/yes ] && [ -n "$TC3" ] && ! grep -q ERROR "$TMPD/r3" && grep -q '"on": false' "$TMPD/r3" \
  && [ "$(q "select count(*) from public.location_test_calls where id = '$TC3'")/$(q "select value #>> '{}' from public.platform_settings where key = 'setup_test_calls_enabled'")" = "1/false" ] && ok "a switch off waits for a request already past its switch check; the request is recorded, then the switch off commits" \
  || bad "switch during request: $UP/$W2/$W3 $(grep -m1 ERROR "$TMPD/r2") $(grep -m1 ERROR "$TMPD/r3")"
rm -rf "$TMPD"
[ -n "$TC3" ] && srv "select public.zella_location_test_call_result('$TC3', true)" > /dev/null
ID2=$(srv "select public.zella_live_switch_request_on('${U}10', 'setup_test_calls_enabled', null, 'Setup week again')"); srv "select public.zella_live_switch_decide('${U}07', '$ID2', true, 'ON', 'Owner agrees')" > /dev/null
as "${U}01" "select public.zella_location_signoff('$LHB')" > /dev/null
q "delete from public.platform_role_permissions where role = 'platform_operations' and permission = 'businesses.view'" > /dev/null
[ "$(as "${U}09" "select public.zella_location_go_live('$LHB', 'Owner asked by phone')" aal2)/$(q "select status from public.locations where id = '$LHB'")" = "NOT_ALLOWED/setting_up" ] \
  && ok "a platform admin with businesses.manage but not businesses.view can't take it live" || bad "manage only"
q "insert into public.platform_role_permissions (role, permission) values ('platform_operations', 'businesses.view')" > /dev/null
as "${U}01" "select public.zella_location_go_live('$LHB')" > /dev/null
[ "$(q "select price_cents_per_month || '|' || (ends_at is null) from public.location_extra_periods where location_id = '$LHB'")" = "3900|true" ] && ok "a paid extra going live starts its days at \$39 a month, not charged (LO5)" || bad "extra days"
srv "select public.zella_live_switch_off('${U}07', 'setup_test_calls_enabled', null, 'OFF', 'Setup done')" > /dev/null
[ "$(as "${U}09" "select public.zella_location_test_call_request('$LHB', 'x y z')" aal2)" = SETUP_TEST_CALLS_OFF ] && ok "the owner switches test calls off again; requests stop at once" || bad "off again"
[ "$(q "select count(*) from pg_class where relname in ('location_go_live_checks','location_test_calls') and relrowsecurity")" = 2 ] && ok "row security on both new tables" || bad "rls"
[ "$(rollback_try $M)" = ROLLBACK_BLOCKED ] && ok "rollback refuses once test calls or sign-offs are recorded (DB-4)" || bad "rollback not blocked"
loc_done
