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
[ "$(rollback_err $M)" = ROLLBACK_BLOCKED ] && ok "rollback refuses once a choice is recorded (DB-4)" || bad "rollback not blocked"
loc_done
