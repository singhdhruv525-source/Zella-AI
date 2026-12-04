#!/bin/bash
# Each location's number (sql/zella_location_numbers.sql): a new number through the existing number orders (approved
# there, AA1) landing at its location, or the location's own number forwarded and verified by the setup test call
# (AA6); add with the choice; who may do what (TEN-7). Nothing is bought or called here (NN-3).
set -u
. "$(dirname "$0")/../locations/lib.sh"
loc_build ${ZT_DB:-zloc_numbers}
M=zella_location_numbers
loc_people
q "insert into public.platform_role_permissions (role, permission) values ('platform_operations', 'telephony.manage') on conflict do nothing" > /dev/null
BA=$(mkbiz 'Test Acme Salons'); BB=$(mkbiz 'Test Other Salon')
industry "$BA" beauty-salon; plan "$BA" apex 3 > /dev/null
member "$BA" "${U}01" owner > /dev/null; member "$BA" "${U}02" admin > /dev/null; member "$BA" "${U}03" manager > /dev/null; member "$BB" "${U}06" owner > /dev/null
apply_until $M
apply_cycle $M
pilot_on "$BA"
R=$(as "${U}02" "select public.zella_location_add_with_number('$BA', 'Uptown', null, null, null, 'forward', '(555) 555-0142')")
LUP=$(echo "$R" | grep -oE '"location_id": "[0-9a-f-]+"' | head -1 | grep -oE '[0-9a-f-]{36}')
echo "$R" | grep -q '"status": "forward_unverified"' && echo "$R" | grep -q '"e164": "+15555550142"' && ok "an admin adds Uptown forwarding its own number: recorded, not verified yet" || bad "add forward: $R"
[ "$(as "${U}01" "select public.zella_location_add_with_number('$BA', 'Lakeside', null, null, null, 'share', null)")" = BAD_CHOICE ] && ok "there is no 'share Main's number' choice (LO3)" || bad "share"
[ "$(as "${U}01" "select public.zella_location_number_choose('$LUP', 'forward', '+445555550142')")" = INVALID_NUMBER ] && ok "forwarding takes US numbers only (BIZ-8)" || bad "intl"
[ "$(as "${U}03" "select public.zella_location_number_choose('$LUP', 'new')")" = NOT_ALLOWED ] && ok "a manager can't choose the number" || bad "manager"
[ "$(as "${U}06" "select public.zella_location_number_choose('$LUP', 'new')")" = NOT_ALLOWED ] && ok "another business's owner can't" || bad "cross"
# the go-live number step waits for the test call even with a Zella Voice number in place
q "insert into public.business_phone_numbers (business_id, e164, status, location_id) values ('$BA', '+15555550190', 'active', '$LUP')" > /dev/null
gs() { as "${U}01" "select public.zella_location_go_live_state('$LUP') -> 'steps' -> 0 ->> '$1'"; }
[ "$(gs state)/$(gs detail)" = "to_do/forward_unverified" ] && ok "the number step stays to do until the forwarding is verified" || bad "step $(gs state)/$(gs detail)"
TC=$(q "insert into public.location_test_calls (business_id, location_id, number_id, reason, requested_by) select '$BA', '$LUP', id, 'Setup check', '${U}09' from public.business_phone_numbers where e164 = '+15555550190' returning id" | head -1)
srv "select public.zella_location_test_call_result('$TC', true, 'Forwarding rang through')" > /dev/null
[ "$(gs state)/$(gs detail)" = "done/forward_verified" ] && ok "a passed setup test call verifies the forwarding; the step is done" || bad "verified $(gs state)/$(gs detail)"

# ---- a new number: chosen by the business, requested by telephony, approved at the number order desk
R=$(as "${U}01" "select public.zella_location_add_with_number('$BA', 'Lakeside', null, null, null, 'new', null)")
LLK=$(echo "$R" | grep -oE '"location_id": "[0-9a-f-]+"' | head -1 | grep -oE '[0-9a-f-]{36}')
echo "$R" | grep -q '"status": "waiting_for_order"' && ok "the owner adds Lakeside with a new number: waiting for the order" || bad "add new: $R"
[ "$(as "${U}01" "select public.zella_location_number_order('$LLK', '+15555550155', 'Lakeside number', gen_random_uuid())")" = NOT_ALLOWED ] && ok "a business owner can't place a number order" || bad "owner order"
[ "$(as "${U}09" "select public.zella_location_number_order('$LLK', '+15555550155', 'Lakeside number', gen_random_uuid())" aal1)" = NOT_ALLOWED ] && ok "telephony staff need a two step sign in" || bad "mfa"
[ "$(as "${U}09" "select public.zella_location_number_order('$LUP', '+15555550156', 'x y z', gen_random_uuid())" aal2)" = NO_NEW_NUMBER_CHOSEN ] && ok "no order for a location that chose forwarding" || bad "forward order"
O=$(as "${U}09" "select public.zella_location_number_order('$LLK', '+15555550155', 'Lakeside number', gen_random_uuid())" aal2)
OID=$(echo "$O" | grep -oE '"number_order_id": "[0-9a-f-]+"' | grep -oE '[0-9a-f-]{36}')
[ -n "$OID" ] && [ "$(q "select status || '|' || business_id from public.number_orders where id = '$OID'")" = "requested|$BA" ] && ok "the order is a request at the number order desk; nothing is bought" || bad "order: $O"
[ "$(as "${U}09" "select public.zella_location_number_order('$LLK', '+15555550157', 'again', gen_random_uuid())" aal2)" = NUMBER_ALREADY_ORDERED ] && ok "one order per location" || bad "twice"
[ "$(srv "select public.zella_number_order_decide('${U}09', '$OID', true, 'ok')")" = OWNER_REQUIRED ] && ok "the requester can't approve it (the order desk's own rule)" || bad "self approve"
srv "select public.zella_number_order_decide('${U}07', '$OID', true, 'Approved by the owner')" > /dev/null
[ "$(q "select status from public.number_orders where id = '$OID'")" = approved ] && ok "the owner approves it at the order desk" || bad "approve"
q "insert into public.business_phone_numbers (business_id, e164, status) values ('$BA', '+15555550155', 'active')" > /dev/null   # as the order worker would, once placed
[ "$(q "select location_id from public.business_phone_numbers where e164 = '+15555550155'")/$(q "select status from public.location_number_choices where location_id = '$LLK'")" = "$LLK/assigned" ] \
  && ok "when the ordered number arrives it lands at Lakeside, not at main" || bad "landed"
q "insert into public.business_phone_numbers (business_id, e164, status) values ('$BA', '+15555550158', 'active')" > /dev/null
[ "$(q "select l.is_main from public.business_phone_numbers n join public.locations l on l.id = n.location_id where n.e164 = '+15555550158'")" = t ] && ok "any other new number still goes to the main location" || bad "other number"
[ "$(as "${U}06" "select public.zella_location_number_choose('$LLK', 'new')")" = NOT_ALLOWED ] && ok "another business can't touch Lakeside's number" || bad "cross 2"
[ "$(q "select count(*) from public.audit_logs where action in ('location.number_chosen','location.number_ordered')")" = 3 ] && ok "choices and orders are audited" || bad "audit"

# ---- one location per number, dead orders, closed locations, the test call proves the forwarding it was asked for
q "insert into public.business_phone_numbers (business_id, e164, status) values ('$BA', '+15555550171', 'active')" > /dev/null   # Main's number
[ "$(as "${U}01" "select public.zella_location_number_choose('$LUP', 'forward', '+15555550171')")" = NUMBER_IN_USE ] && ok "Main's own number can't be chosen as another location's forwarding" || bad "main number"
[ "$(q "select indexdef ~ 'UNIQUE' from pg_indexes where indexname = 'location_number_choices_e164_key'")" = t ] && ok "the database keeps one location per number (unique), for two saves at once" || bad "unique e164"
LPI=$(q "insert into public.locations (business_id, name, status) values ('$BA', 'Pier', 'setting_up') returning id" | head -1)
as "${U}01" "select public.zella_location_number_choose('$LPI', 'new')" > /dev/null
O2=$(as "${U}09" "select public.zella_location_number_order('$LPI', '+15555550172', 'Pier number', gen_random_uuid()) ->> 'number_order_id'" aal2)
srv "select public.zella_number_order_decide('${U}07', '$O2', false, 'Not that number')" > /dev/null
O3=$(as "${U}09" "select public.zella_location_number_order('$LPI', '+15555550173', 'Pier number again', gen_random_uuid()) ->> 'number_order_id'" aal2)
[ -n "$(echo "$O3" | grep -E '^[0-9a-f-]{36}$')" ] && [ "$O3" != "$O2" ] && ok "after the desk rejects an order, the location's number can be ordered again (not stuck)" || bad "reorder: $O3"
q "update public.locations set status = 'closed', closed_at = now(), close_reason = 'fixture' where id = '$LPI'" > /dev/null
srv "select public.zella_number_order_decide('${U}07', '$O3', false, 'Closed')" > /dev/null
[ "$(as "${U}09" "select public.zella_location_number_order('$LPI', '+15555550174', 'Pier', gen_random_uuid())" aal2)" = LOCATION_CLOSED ] && ok "a closed location can't have a number ordered" || bad "closed order"
as "${U}01" "select public.zella_location_number_choose('$LUP', 'forward', '+15555550143')" > /dev/null
TC3=$(q "insert into public.location_test_calls (business_id, location_id, number_id, reason, requested_by) select '$BA', '$LUP', id, 'Setup check', '${U}09' from public.business_phone_numbers where e164 = '+15555550190' returning id" | head -1)
as "${U}01" "select public.zella_location_number_choose('$LUP', 'forward', '+15555550144')" > /dev/null   # changed while the test is open
srv "select public.zella_location_test_call_result('$TC3', true)" > /dev/null
[ "$(q "select status from public.location_number_choices where location_id = '$LUP'")" = forward_unverified ] && ok "a test call asked before the forwarding changed doesn't verify the new forwarding" || bad "stale test"
TC4=$(q "insert into public.location_test_calls (business_id, location_id, number_id, reason, requested_by) select '$BA', '$LUP', id, 'Setup check', '${U}09' from public.business_phone_numbers where e164 = '+15555550190' returning id" | head -1)
srv "select public.zella_location_test_call_result('$TC4', true)" > /dev/null
[ "$(q "select status from public.location_number_choices where location_id = '$LUP'")" = forward_verified ] && ok "a test call of the forwarding as it is verifies it" || bad "fresh test"
# a forwarding change still in flight when the test call is asked for: the request waits for it, then records that revision
TMPD=$(mktemp -d)
( PGAPPNAME=zch1 "${P[@]}" -c "begin" -c "select set_config('request.jwt.claims', json_build_object('sub','${U}01','role','authenticated','aal','aal1')::text, true)" \
    -c "set local role authenticated" -c "select public.zella_location_number_choose('$LUP', 'forward', '+15555550145')" -c "reset role" -c "select pg_sleep(4)" -c "commit" > "$TMPD/c1" 2>&1 ) &
UP=no; for i in $(seq 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zch1' and query like 'select pg_sleep%'")" = 1 ] && { UP=yes; break; }; sleep 0.1; done
[ "$UP" = yes ] && ( PGAPPNAME=zch2 "${P[@]}" -c "insert into public.location_test_calls (business_id, location_id, number_id, reason, requested_by) select '$BA', '$LUP', id, 'Setup check', '${U}09' from public.business_phone_numbers where e164 = '+15555550190' returning id" > "$TMPD/c2" 2>&1 ) &
WAITED=no; for i in $(seq 30); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zch2' and wait_event_type = 'Lock'")" = 1 ] && { WAITED=yes; break; }; sleep 0.1; done
wait
TC5=$(grep -m1 -oE '^[0-9a-f-]{36}$' "$TMPD/c2")
[ "$WAITED" = yes ] && [ -n "$TC5" ] && [ "$(q "select t.choice_revision = c.revision from public.location_test_calls t join public.location_number_choices c on c.location_id = t.location_id where t.id = '$TC5'")" = t ] \
  && ok "a test call asked while the forwarding is being changed waits for the change and records its revision" || bad "revision order: waited $WAITED; $(head -2 "$TMPD/c2"); $(grep -m1 ERROR "$TMPD/c1")"
srv "select public.zella_location_test_call_result('$TC5', true)" > /dev/null
[ "$(q "select status || '/' || e164 from public.location_number_choices where location_id = '$LUP'")" = "forward_verified/+15555550145" ] \
  && ok "its passing result verifies exactly that forwarding" || bad "revision verify: $(q "select status || '/' || e164 from public.location_number_choices where location_id = '$LUP'")"
rm -rf "$TMPD"
[ "$(as "${U}01" "select public.zella_location_number_choose('$LUP', null)")" = BAD_CHOICE ] && ok "no mode is refused (BAD_CHOICE) before anything is written" || bad "null mode"
# go-live waits for a number choice change still in flight: a location ready in every step, whose verified forwarding is
# being changed (to forward_unverified) at that moment, is refused NOT_READY after the wait and stays setting up
AG=$(q "insert into public.ai_agents (business_id, name, agent_type, is_default) values ('$BA', 'Receptionist', 'receptionist', true) returning id" | head -1)
q "insert into public.ai_agent_configs (agent_id, business_id, knowledge_base) values ('$AG', '$BA', '{\"services\":[{\"name\":\"Haircut\"}]}')" > /dev/null
q "insert into public.business_hours (business_id, weekday, opens, closes) values ('$BA', 1, '09:00', '17:00')" > /dev/null
q "create table if not exists public.texting_registrations (business_id uuid primary key, status text not null); insert into public.texting_registrations values ('$BA', 'approved')" > /dev/null
LGL=$(q "insert into public.locations (business_id, name, status) values ('$BA', 'Ready Point', 'setting_up') returning id" | head -1)
as "${U}01" "select public.zella_location_number_choose('$LGL', 'forward', '+15555550181')" > /dev/null
NGL=$(q "insert into public.business_phone_numbers (business_id, e164, status, location_id) values ('$BA', '+15555550182', 'active', '$LGL') returning id" | head -1)
for kv in "transfers|{\"transfer_number\":\"+15555550199\"}" "greeting|\"Thank you for calling Ready Point.\"" "services|[\"Haircut\"]" "knowledge|[{\"question\":\"Where do I park?\",\"answer\":\"Out front.\"}]"; do
  as "${U}02" "select public.zella_location_setting_set('$LGL', '${kv%%|*}', '${kv#*|}')" > /dev/null
done
TGL=$(q "insert into public.location_test_calls (business_id, location_id, number_id, reason, requested_by) values ('$BA', '$LGL', '$NGL', 'Setup check', '${U}09') returning id" | head -1)
srv "select public.zella_location_test_call_result('$TGL', true)" > /dev/null
as "${U}01" "select public.zella_location_signoff('$LGL')" > /dev/null
RDY=$(as "${U}01" "select (public.zella_location_go_live_state('$LGL') ->> 'ready') || '/' || coalesce(public.zella_location_go_live_state('$LGL') ->> 'next', '')")
[ "$RDY" = "true/" ] && ok "a forwarding verified by its own test call leaves the location ready in every step (the verification is not a new revision)" || bad "ready location: $RDY $(as "${U}01" "select public.zella_location_go_live_state('$LGL') -> 'steps'")"
TMPD=$(mktemp -d)
( PGAPPNAME=zgl1 "${P[@]}" -c "begin" -c "select set_config('request.jwt.claims', json_build_object('sub','${U}01','role','authenticated','aal','aal1')::text, true)" -c "set local role authenticated" \
    -c "select public.zella_location_number_choose('$LGL', 'forward', '+15555550183') ->> 'status'" -c "reset role" -c "select pg_sleep(3)" -c "commit" > "$TMPD/g1" 2>&1 ) &
UP=no; for i in $(seq 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zgl1' and query like 'select pg_sleep%'")" = 1 ] && { UP=yes; break; }; sleep 0.1; done
( PGAPPNAME=zgl2 "${P[@]}" -c "begin" -c "select set_config('request.jwt.claims', json_build_object('sub','${U}01','role','authenticated','aal','aal1')::text, true)" -c "set local role authenticated" \
    -c "select public.zella_location_go_live('$LGL')" -c "commit" > "$TMPD/g2" 2>&1 ) &
WAITED=no; for i in $(seq 25); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zgl2' and wait_event_type = 'Lock'")" = 1 ] && { WAITED=yes; break; }; sleep 0.1; done
wait
[ "$UP/$WAITED" = yes/yes ] && grep -q forward_unverified "$TMPD/g1" && grep -q NOT_READY "$TMPD/g2" && [ "$(q "select status from public.locations where id = '$LGL'")" = setting_up ] \
  && ok "go-live of a ready location waits for a forwarding change in flight, then refuses NOT_READY; it stays setting up" || bad "go-live during choice change: $UP/$WAITED $(grep -m1 ERROR "$TMPD/g2") $(q "select status from public.locations where id = '$LGL'")"
rm -rf "$TMPD"
# a new number chosen after a verified forwarding: the number and test call steps wait for the new number and its own test
as "${U}01" "select public.zella_location_number_choose('$LUP', 'new')" > /dev/null
ts() { as "${U}01" "select public.zella_location_go_live_state('$LUP') -> 'steps' -> 8 ->> '$1'"; }
[ "$(gs state)/$(gs detail)/$(ts state)/$(ts detail)" = "to_do/waiting_for_order/to_do/stale" ] \
  && ok "after switching to a new number, the old number and its passed test no longer count (number and test call steps to do)" || bad "pending new: $(gs state)/$(gs detail)/$(ts state)/$(ts detail)"
# the same key again (a lost reply) returns the order placed, never an error
LRT=$(q "insert into public.locations (business_id, name, status) values ('$BA', 'Retry', 'setting_up') returning id" | head -1)
as "${U}01" "select public.zella_location_number_choose('$LRT', 'new')" > /dev/null
K=$(q "select gen_random_uuid()")
OR1=$(as "${U}09" "select public.zella_location_number_order('$LRT', '+15555550176', 'Retry number', '$K') ->> 'number_order_id'" aal2)
OR2=$(as "${U}09" "select public.zella_location_number_order('$LRT', '+15555550176', 'Retry number', '$K')" aal2)
echo "$OR2" | grep -q "\"number_order_id\": \"$OR1\"" && echo "$OR2" | grep -q '"repeated": true' && [ "$(q "select count(*) from public.number_orders where e164 = '+15555550176'")" = 1 ] \
  && ok "the same person and key again returns the original order (repeated), with no second order" || bad "same key retry: $OR2"
[ "$(as "${U}09" "select public.zella_location_number_order('$LRT', '+15555550176', 'Retry number', gen_random_uuid())" aal2)" = NUMBER_ALREADY_ORDERED ] && ok "a different key is still refused while that order is open" || bad "other key"
# an ordered number that arrives after its location closed goes to the main location, never the closed one
LQ=$(q "insert into public.locations (business_id, name, status) values ('$BA', 'Quay', 'setting_up') returning id" | head -1)
as "${U}01" "select public.zella_location_number_choose('$LQ', 'new')" > /dev/null
O4=$(as "${U}09" "select public.zella_location_number_order('$LQ', '+15555550177', 'Quay number', gen_random_uuid()) ->> 'number_order_id'" aal2)
# the fixture is checked, not assumed: Quay's choice is ordered with that order before it closes (review 6182355085)
[ "$(q "select status || '|' || coalesce(number_order_id::text, '-') from public.location_number_choices where location_id = '$LQ'")" = "ordered|$O4" ] \
  || { bad "fixture: Quay's choice isn't ordered with $O4: $(q "select status || '|' || coalesce(number_order_id::text, '-') from public.location_number_choices where location_id = '$LQ'")"; loc_done; exit 1; }
q "update public.locations set status = 'closed', closed_at = now(), close_reason = 'fixture' where id = '$LQ'" > /dev/null
q "insert into public.business_phone_numbers (business_id, e164, status) values ('$BA', '+15555550177', 'active')" > /dev/null
[ "$(q "select l.is_main from public.business_phone_numbers n join public.locations l on l.id = n.location_id where n.e164 = '+15555550177'")" = t ] \
  && [ "$(q "select status from public.location_number_choices where location_id = '$LQ'")" = assigned ] \
  && ok "a number ordered for a location that closed before it arrived lands at the main location; Quay's choice is assigned" || bad "closed arrival: $(q "select location_id from public.business_phone_numbers where e164 = '+15555550177'")"
# ---- review 6182355085: a close in flight is seen by the number writers (they wait for its locks, then refuse)
closing() { # location: closes it in a held transaction, as zella_location_close does (business, then location)
  ( PGAPPNAME=zcl1 "${P[@]}" -c "begin" -c "select 1 from public.businesses where id = '$BA' for update" \
      -c "update public.locations set status = 'closed', closed_at = now(), close_reason = 'fixture' where id = '$1'" -c "select pg_sleep(3)" -c "commit" > /dev/null 2>&1 ) &
  local i; CLUP=no; for i in $(seq 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zcl1' and query like 'select pg_sleep%'")" = 1 ] && { CLUP=yes; break; }; sleep 0.1; done
}
LC1=$(q "insert into public.locations (business_id, name, status) values ('$BA', 'Cove', 'setting_up') returning id" | head -1)
closing "$LC1"
R=$(as "${U}01" "select public.zella_location_number_choose('$LC1', 'new')"); wait
[ "$CLUP/$R/$(q "select count(*) from public.location_number_choices where location_id = '$LC1'")" = "yes/LOCATION_CLOSED/0" ] \
  && ok "a number chosen while its location is closing waits for the close, then is refused (LOCATION_CLOSED); nothing saved" || bad "choose during close: $CLUP $R"
LC2=$(q "insert into public.locations (business_id, name, status) values ('$BA', 'Dune', 'setting_up') returning id" | head -1)
as "${U}01" "select public.zella_location_number_choose('$LC2', 'new')" > /dev/null
closing "$LC2"
R=$(as "${U}09" "select public.zella_location_number_order('$LC2', '+15555550178', 'Dune number', gen_random_uuid())" aal2); wait
[ "$CLUP/$R/$(q "select count(*) from public.number_orders where e164 = '+15555550178'")" = "yes/LOCATION_CLOSED/0" ] \
  && ok "a number ordered while its location is closing waits for the close, then is refused (LOCATION_CLOSED); no order" || bad "order during close: $CLUP $R"
# the arrival takes the location before its choice (the order the test call and the close use): while the location is
# held, an arriving number waits without holding the choice
LC3=$(q "insert into public.locations (business_id, name, status) values ('$BA', 'Ridge', 'setting_up') returning id" | head -1)
as "${U}01" "select public.zella_location_number_choose('$LC3', 'new')" > /dev/null
as "${U}09" "select public.zella_location_number_order('$LC3', '+15555550179', 'Ridge number', gen_random_uuid())" aal2 > /dev/null
TMPD=$(mktemp -d)
( PGAPPNAME=zlh1 "${P[@]}" -c "begin" -c "select 1 from public.locations where id = '$LC3' for update" -c "select pg_sleep(3)" -c "commit" > /dev/null 2>&1 ) &
UP=no; for i in $(seq 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zlh1' and query like 'select pg_sleep%'")" = 1 ] && { UP=yes; break; }; sleep 0.1; done
( PGAPPNAME=zar1 "${P[@]}" -c "insert into public.business_phone_numbers (business_id, e164, status) values ('$BA', '+15555550179', 'active')" > "$TMPD/a" 2>&1 ) &
AW=no; for i in $(seq 25); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zar1' and wait_event_type = 'Lock'")" = 1 ] && { AW=yes; break; }; sleep 0.1; done
CH=$(q "begin; select 'free' from public.location_number_choices where location_id = '$LC3' for update nowait; commit;" 2>&1 | grep -m1 -oE 'free|could not obtain lock')
wait
[ "$UP/$AW/$CH" = "yes/yes/free" ] && [ "$(q "select location_id from public.business_phone_numbers where e164 = '+15555550179'")" = "$LC3" ] \
  && ok "an arriving number waits for its location before taking its choice (no deadlock with a test call or a close), then lands there" || bad "arrival lock order: $UP/$AW/$CH $(grep -m1 ERROR "$TMPD/a")"
rm -rf "$TMPD"
[ "$(rollback_try $M)" = ROLLBACK_BLOCKED ] && ok "rollback refuses once a choice is recorded (DB-4)" || bad "rollback not blocked"
loc_done
