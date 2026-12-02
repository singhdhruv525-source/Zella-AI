#!/bin/bash
# Closing with choices (sql/zella_location_close_choices.sql, LO13 flow): bookings that fit move to another location of
# the same business, clashes are listed and cancelled only when chosen, open callbacks move; customers hear through the
# existing queue, never directly, and in a regulated industry only through drafts a person approves (COM-5).
set -u
. "$(dirname "$0")/../locations/lib.sh"
loc_build ${ZT_DB:-zloc_closechoices}
M=zella_location_close_choices
loc_people
BA=$(mkbiz 'Test Acme Salons'); BD=$(mkbiz 'Test Smile Dental'); BB=$(mkbiz 'Test Other Salon')
industry "$BA" beauty-salon; industry "$BD" dental; industry "$BB" beauty-salon
member "$BA" "${U}01" owner > /dev/null; member "$BA" "${U}02" admin > /dev/null; member "$BA" "${U}03" manager > /dev/null
member "$BD" "${U}11" owner > /dev/null; member "$BB" "${U}06" owner > /dev/null
apply_until $M
apply_cycle $M
setup() { # business -> "main closing" location ids; hours every day 08:00-20:00 New York
  q "insert into public.business_hours (business_id, weekday, opens, closes) select '$1', d, '08:00', '23:00' from generate_series(0, 6) d" > /dev/null
  echo "$(q "select id from public.locations where business_id = '$1'") $(q "insert into public.locations (business_id, name, status) values ('$1', 'Lakeside', 'active') returning id" | head -1)"
}
read LA LK <<< "$(setup "$BA")"; read DA DK <<< "$(setup "$BD")"; LB=$(q "select id from public.locations where business_id = '$BB'")
cust() { q "insert into public.customers (business_id, first_name, phone) values ('$1', 'Pat', '$2') returning id" | head -1; }
CA=$(cust "$BA" '+15555550111'); CD=$(cust "$BD" '+15555550112')
D3="(date_trunc('day', now() at time zone 'America/New_York') + interval '3 days 10 hours') at time zone 'America/New_York'"
book() { q "insert into public.appointments (business_id, customer_id, title, start_time, end_time, location_id) values ('$1', '$2', '$3', $D3 + interval '$4 hours', $D3 + interval '$4 hours' + interval '1 hour', '$5') returning id" | head -1; }
# one booking at 10:00 fits; one at 21:00 local is after the main location closes (20:00) and clashes
A1=$(book "$BA" "$CA" Fits 0 "$LK"); A2=$(book "$BA" "$CA" Late 11 "$LK")
H20='[{"weekday":0,"opens":"08:00","closes":"20:00"},{"weekday":1,"opens":"08:00","closes":"20:00"},{"weekday":2,"opens":"08:00","closes":"20:00"},{"weekday":3,"opens":"08:00","closes":"20:00"},{"weekday":4,"opens":"08:00","closes":"20:00"},{"weekday":5,"opens":"08:00","closes":"20:00"},{"weekday":6,"opens":"08:00","closes":"20:00"}]'
q "insert into public.location_settings (business_id, location_id, setting_key, value) values ('$BA', '$LA', 'hours', '$H20'), ('$BD', '$DA', 'hours', '$H20')" > /dev/null   # main closes at 20:00
q "insert into public.callbacks (business_id, location_id, due_at) values ('$BA', '$LK', now() + interval '1 hour')" > /dev/null

P1=$(as "${U}01" "select public.zella_location_close_preview('$LK', '$LA')")
echo "$P1" | grep -q '"clash": "target_closed_then"' && echo "$P1" | grep -q '"open_callbacks": 1' && [ "$(as "${U}01" "select count(*) from jsonb_array_elements(public.zella_location_close_preview('$LK', '$LA') -> 'bookings') b where (b ->> 'fits')::boolean")" = 1 ] \
  && ok "the preview: 1 booking fits at the main location, 1 clashes (main is closed then), 1 open callback" || bad "preview $P1"
[ "$(as "${U}03" "select public.zella_location_close_preview('$LK', '$LA')")" = NOT_ALLOWED ] && ok "a manager can't read the close preview" || bad "manager preview"
[ "$(as "${U}06" "select public.zella_location_close_preview('$LK', '$LA')")" = NOT_ALLOWED ] && ok "another business can't" || bad "cross preview"
[ "$(as "${U}01" "select public.zella_location_close_move('$LK', '$LB', false, 'Lease ended')")" = LOCATION_NOT_IN_BUSINESS ] && ok "bookings can't move to another business's location (TEN-5)" || bad "cross target"
[ "$(as "${U}02" "select public.zella_location_close_move('$LK', '$LA', false, 'Lease ended')")" = NOT_ALLOWED ] && ok "a business admin can't move them (the owner closes, LO9)" || bad "admin move"
R=$(as "${U}01" "select public.zella_location_close_move('$LK', '$LA', false, 'Lease ended')")
echo "$R" | grep -q '"moved": 1' && echo "$R" | grep -q '"left": 1' && echo "$R" | grep -q '"callbacks_moved": 1' && echo "$R" | grep -q '"ready_to_close": false' \
  && ok "without cancelling: the fitting booking and the callback move; the clash stays; not ready to close" || bad "move 1: $R"
[ "$(q "select location_id from public.appointments where id = '$A1'")/$(q "select status from public.appointments where id = '$A2'")" = "$LA/scheduled" ] && ok "(the late booking is untouched)" || bad "state 1"
[ "$(q "select count(*) from public.followup_tasks where appointment_id = '$A1' and kind = 'record_status_update' and status = 'pending' and vars ->> 'status_line' like 'Test Acme Salons: your appointment on % is now at Test Acme Salons.'")" = 1 ] \
  && ok "the customer's move notice is a queued item in the existing message path, naming the business (COM-7), not sent directly" || bad "queued move $(q "select vars from public.followup_tasks where appointment_id = '$A1'")"
[ "$(as "${U}01" "select public.zella_location_close('$LK', 'Lakeside', 'Lease ended')")" = FUTURE_BOOKINGS ] && ok "the close is still refused while a clash is left" || bad "close refused"
R=$(as "${U}01" "select public.zella_location_close_move('$LK', '$LA', true, 'Lease ended')")
echo "$R" | grep -q '"cancelled": 1' && [ "$(q "select status from public.appointments where id = '$A2'")" = cancelled ] && ok "choosing to cancel the clashes cancels the late booking" || bad "cancel: $R"
[ "$(q "select count(*) from public.followup_tasks where appointment_id = '$A2' and kind = 'cancellation_confirmation' and status = 'pending'")" = 1 ] && ok "its cancellation notice is queued by the existing booking path" || bad "cancel queued"
[ "$(as "${U}01" "select public.zella_location_close('$LK', 'Lakeside', 'Lease ended') ->> 'result'")" = closed ] && ok "now the owner can close the location" || bad "close"
[ "$(q "select count(*) from public.location_close_moves where location_id = '$LK'")/$(q "select count(*) from public.audit_logs where action = 'location.close_prepared'")" = "2/2" ] && ok "each step is recorded and audited" || bad "records"

# ---- a regulated business: drafts only (COM-5)
B1=$(book "$BD" "$CD" Fits 0 "$DK"); B2=$(book "$BD" "$CD" Late 11 "$DK")
R=$(as "${U}11" "select public.zella_location_close_move('$DK', '$DA', true, 'Lease ended')")
echo "$R" | grep -q '"drafts": 2' && echo "$R" | grep -q '"messages_queued": 0' && ok "dental: the move and the cancellation become 2 drafts, 0 queued" || bad "regulated: $R"
[ "$(q "select count(*) from public.followup_tasks where appointment_id in ('$B1','$B2') and status = 'pending' and kind in ('record_status_update','cancellation_confirmation')")" = 0 ] \
  && [ "$(q "select count(*) from public.followup_tasks where appointment_id = '$B2' and outcome = 'draft_instead' and status = 'cancelled'")" = 1 ] \
  && ok "no move or cancellation notice is left to send; the queued cancellation was stopped (draft_instead)" || bad "regulated queue"
[ "$(q "select count(*) from public.message_drafts where business_id = '$BD' and status = 'pending'")" = 2 ] && ok "a person approves the drafts through the existing drafts path" || bad "drafts"
[ "$(q "select count(*) from public.message_drafts where business_id = '$BA'")" = 0 ] && ok "the salon got no drafts and the dental office no queued messages: nothing crossed" || bad "crossed"
[ "$(rollback_err $M)" = ROLLBACK_BLOCKED ] && ok "rollback refuses once bookings were moved through it (DB-4)" || bad "rollback not blocked"
loc_done
