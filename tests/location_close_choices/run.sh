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
CB=$(q "insert into public.callbacks (business_id, location_id, due_at) values ('$BA', '$LK', now() + interval '1 hour') returning id" | head -1)

P1=$(as "${U}01" "select public.zella_location_close_preview('$LK', '$LA')")
echo "$P1" | grep -q '"clash": "target_closed_then"' && echo "$P1" | grep -q '"open_callbacks": 1' && [ "$(as "${U}01" "select count(*) from jsonb_array_elements(public.zella_location_close_preview('$LK', '$LA') -> 'bookings') b where (b ->> 'fits')::boolean")" = 1 ] \
  && ok "the preview: 1 booking fits at the main location, 1 clashes (main is closed then), 1 open callback" || bad "preview $P1"
[ "$(as "${U}03" "select public.zella_location_close_preview('$LK', '$LA')")" = NOT_ALLOWED ] && ok "a manager can't read the close preview" || bad "manager preview"
[ "$(as "${U}06" "select public.zella_location_close_preview('$LK', '$LA')")" = NOT_ALLOWED ] && ok "another business can't" || bad "cross preview"
[ "$(as "${U}01" "select public.zella_location_close_move('$LK', '$LB', false, 'Lease ended')")" = LOCATION_NOT_IN_BUSINESS ] && ok "bookings can't move to another business's location (TEN-5)" || bad "cross target"
[ "$(as "${U}02" "select public.zella_location_close_move('$LK', '$LA', false, 'Lease ended')")" = NOT_ALLOWED ] && ok "a business admin can't move them (the owner closes, LO9)" || bad "admin move"
# platform admins: businesses.view reads the preview but can't move; businesses.manage moves only with a reason (LO9)
[ "$(as "${U}08" "select public.zella_location_close_preview('$LK', '$LA') ->> 'location_id'" aal2)" = "$LK" ] && ok "a support admin (businesses.view) reads the preview" || bad "support preview"
[ "$(as "${U}08" "select public.zella_location_close_move('$LK', '$LA', false, 'Owner asked')" aal2)" = NOT_ALLOWED ] && ok "a support admin can't move bookings (view only)" || bad "support move"
[ "$(as "${U}09" "select public.zella_location_close_move('$LK', '$LA', false, null)" aal2)" = REASON_REQUIRED ] && ok "a platform admin with businesses.manage is refused without a reason" || bad "platform move no reason"
# Lakeside becomes the main location while the move waits for the business lock: the move reads it again under the lock and refuses
TMPD=$(mktemp -d)
( PGAPPNAME=zmain1 "${P[@]}" -c "begin" -c "select 1 from public.businesses where id = '$BA' for update" \
    -c "update public.locations set is_main = false where id = '$LA'" -c "update public.locations set is_main = true where id = '$LK'" -c "select pg_sleep(4)" -c "commit" > "$TMPD/m1" 2>&1 ) &
UP=no; for i in $(seq 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zmain1' and query like 'select pg_sleep%'")" = 1 ] && { UP=yes; break; }; sleep 0.1; done
[ "$UP" = yes ] && ( PGAPPNAME=zmain2 "${P[@]}" -c "begin" \
    -c "select set_config('request.jwt.claims', json_build_object('sub','${U}01','role','authenticated','aal','aal1')::text, true)" -c "set local role authenticated" \
    -c "select public.zella_location_close_move('$LK', '$LA', false, 'Lease ended')" -c "commit" > "$TMPD/m2" 2>&1 ) &
WAITED=no; for i in $(seq 30); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zmain2' and wait_event_type = 'Lock'")" = 1 ] && { WAITED=yes; break; }; sleep 0.1; done
wait
[ "$WAITED" = yes ] && grep -q 'MAIN_LOCATION' "$TMPD/m2" && [ "$(q "select location_id from public.appointments where id = '$A1'")" = "$LK" ] \
  && ok "a source made main while the move waits for the lock is refused (MAIN_LOCATION) after the wait; nothing moves" \
  || bad "main during move: waited $WAITED; $(grep -m1 -E 'ERROR|moved' "$TMPD/m2")"
q "update public.locations set is_main = false where id = '$LK'; update public.locations set is_main = true where id = '$LA'" > /dev/null; rm -rf "$TMPD"
R=$(as "${U}01" "select public.zella_location_close_move('$LK', '$LA', false, 'Lease ended')")
echo "$R" | grep -q '"moved": 1' && echo "$R" | grep -q '"left": 1' && echo "$R" | grep -q '"callbacks_moved": 1' && echo "$R" | grep -q '"ready_to_close": false' \
  && ok "without cancelling: the fitting booking and the callback move; the clash stays; not ready to close" || bad "move 1: $R"
[ "$(q "select location_id from public.appointments where id = '$A1'")/$(q "select status from public.appointments where id = '$A2'")" = "$LA/scheduled" ] && ok "(the late booking is untouched)" || bad "state 1"
[ "$(q "select location_id from public.callbacks where id = '$CB'")" = "$LA" ] && ok "the open callback is stored at the chosen location" || bad "callback destination"
[ "$(q "select count(*) from public.followup_tasks where appointment_id = '$A1' and kind = 'record_status_update' and status = 'pending' and vars ->> 'status_line' like 'Test Acme Salons: your appointment on % is now at Test Acme Salons.'")" = 1 ] \
  && ok "the customer's move notice is a queued item in the existing message path, naming the business (COM-7), not sent directly" || bad "queued move $(q "select vars from public.followup_tasks where appointment_id = '$A1'")"
[ "$(as "${U}01" "select public.zella_location_close('$LK', 'Lakeside', 'Lease ended')")" = FUTURE_BOOKINGS ] && ok "the close is still refused while a clash is left" || bad "close refused"
MM=$(q "select id from public.business_members where business_id = '$BA' and user_id = '${U}03'")
q "insert into public.member_locations (business_id, member_id, location_id) values ('$BA', '$MM', '$LK')" > /dev/null   # the manager works only at Lakeside
# cancelling is bound to the clashes the preview showed: a different or missing list cancels nothing (CLASHES_CHANGED)
[ "$(as "${U}01" "select public.zella_location_close_move('$LK', '$LA', true, 'Lease ended', '{}'::uuid[])")/$(as "${U}01" "select public.zella_location_close_move('$LK', '$LA', true, 'Lease ended')")/$(q "select status from public.appointments where id = '$A2'")" = "CLASHES_CHANGED/CLASHES_CHANGED/scheduled" ] \
  && ok "canceling with a clash list that isn't the current one, or none, is refused (CLASHES_CHANGED); nothing is canceled" || bad "clash binding"
R=$(as "${U}01" "select public.zella_location_close_move('$LK', '$LA', true, 'Lease ended', array['$A2']::uuid[])")
echo "$R" | grep -q '"cancelled": 1' && [ "$(q "select status from public.appointments where id = '$A2'")" = cancelled ] && ok "choosing to cancel the clashes cancels the late booking" || bad "cancel: $R"
echo "$R" | grep -q '"ready_to_close": false' && echo "$R" | grep -q '"members_only_here": 1' \
  && ok "not ready to close while someone works only there (the same blocker the close checks, MEMBERS_ONLY_HERE)" || bad "ready with member: $R"
q "delete from public.member_locations where member_id = '$MM'" > /dev/null
[ "$(q "select count(*) from public.followup_tasks where appointment_id = '$A2' and kind = 'cancellation_confirmation' and status = 'pending'")" = 1 ] && ok "its cancellation notice is queued by the existing booking path" || bad "cancel queued"
# staff linked only here block the close (no links would mean every location, so their last link isn't removed for them)
SK=$(q "insert into public.staff_members (business_id, name) values ('$BA', 'Kim') returning id" | head -1)
q "insert into public.staff_locations (business_id, staff_id, location_id) values ('$BA', '$SK', '$LK')" > /dev/null
[ "$(as "${U}01" "select public.zella_location_close('$LK', 'Lakeside', 'Lease ended')")/$(q "select status from public.locations where id = '$LK'")" = "STAFF_ONLY_HERE/active" ] \
  && ok "a staff member linked only to the closing location blocks the close (STAFF_ONLY_HERE)" || bad "staff only here"
as "${U}01" "select public.zella_staff_locations_set('$SK', array['$LK','$LA']::uuid[])" > /dev/null
[ "$(as "${U}01" "select public.zella_location_close('$LK', 'Lakeside', 'Lease ended') ->> 'result'")" = closed ] && ok "now the owner can close the location" || bad "close"
# a callback made later from a call at the closed location goes to the main location, never the closed one
CL=$(q "insert into public.calls (business_id, direction, location_id) values ('$BA', 'inbound', '$LK') returning id" | head -1)
[ "$(q "insert into public.callbacks (business_id, call_id, due_at) values ('$BA', '$CL', now()) returning location_id" | head -1)/$(q "insert into public.callbacks (business_id, location_id, due_at) values ('$BA', '$LK', now()) returning location_id" | head -1)" = "$LA/$LA" ] \
  && ok "a new callback for a call at the closed location, or named there, is stored at the main location" || bad "callback at closed location"
# a main change and a close of the old main in one transaction, while a callback with no location is being added: the
# callback waits for them (the business row), then goes to the new main, never the closed old one
BF=$(mkbiz 'Test Swap Salon'); FM=$(q "select id from public.locations where business_id = '$BF'")
FX=$(q "insert into public.locations (business_id, name, status) values ('$BF', 'Harborside', 'active') returning id" | head -1)
TMPD=$(mktemp -d)
( PGAPPNAME=zsw1 "${P[@]}" -c "begin" -c "select 1 from public.businesses where id = '$BF' for update" \
    -c "update public.locations set is_main = false where id = '$FM'" -c "update public.locations set is_main = true where id = '$FX'" \
    -c "update public.locations set status = 'closed', closed_at = now(), close_reason = 'fixture' where id = '$FM'" -c "select pg_sleep(3)" -c "commit" > /dev/null 2>&1 ) &
UP=no; for i in $(seq 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zsw1' and query like 'select pg_sleep%'")" = 1 ] && { UP=yes; break; }; sleep 0.1; done
( PGAPPNAME=zcbx "${P[@]}" -c "insert into public.callbacks (business_id, due_at) values ('$BF', now()) returning location_id" > "$TMPD/cb" 2>&1 ) &
# the wait is seen, not assumed: the insert waits on a lock while the main change still holds the business row
CBW=no; for i in $(seq 25); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zcbx' and wait_event_type = 'Lock'")" = 1 ] \
  && [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zsw1' and query like 'select pg_sleep%'")" = 1 ] && { CBW=yes; break; }; sleep 0.1; done
wait; CBX=$(grep -m1 -E '^[0-9a-f-]{36}$' "$TMPD/cb"); rm -rf "$TMPD"
[ "$UP" = yes ] && [ "$CBW" = yes ] && [ "$CBX" = "$FX" ] && ok "a callback added while the main changes and the old main closes waits (seen waiting on the lock), then is stored at the new main" || bad "callback during main change and close: $UP/$CBW/$CBX (old main $FM, new $FX)"
[ "$(q "select count(*) from public.location_close_moves where location_id = '$LK'")/$(q "select count(*) from public.audit_logs where action = 'location.close_prepared'")" = "2/2" ] && ok "each step is recorded and audited" || bad "records"

# ---- a regulated business: drafts only (COM-5)
B1=$(book "$BD" "$CD" Fits 0 "$DK"); B2=$(book "$BD" "$CD" Late 11 "$DK")
R=$(as "${U}11" "select public.zella_location_close_move('$DK', '$DA', true, 'Lease ended', array['$B2']::uuid[])")
echo "$R" | grep -q '"drafts": 2' && echo "$R" | grep -q '"messages_queued": 0' && ok "dental: the move and the cancellation become 2 drafts, 0 queued" || bad "regulated: $R"
[ "$(q "select count(*) from public.followup_tasks where appointment_id in ('$B1','$B2') and status = 'pending' and kind in ('record_status_update','cancellation_confirmation')")" = 0 ] \
  && [ "$(q "select count(*) from public.followup_tasks where appointment_id = '$B2' and outcome = 'draft_instead' and status = 'cancelled'")" = 1 ] \
  && ok "no move or cancellation notice is left to send; the queued cancellation was stopped (draft_instead)" || bad "regulated queue"
[ "$(q "select count(*) from public.message_drafts where business_id = '$BD' and status = 'pending'")" = 2 ] && ok "a person approves the drafts through the existing drafts path" || bad "drafts"
[ "$(q "select count(*) from public.message_drafts where business_id = '$BA'")" = 0 ] && ok "the salon got no drafts and the dental office no queued messages: nothing crossed" || bad "crossed"
[ "$(rollback_try $M)" = ROLLBACK_BLOCKED ] && ok "rollback refuses once bookings were moved through it (DB-4)" || bad "rollback not blocked"

# ---- review 6182355085: only the clashes the owner approved are cancelled. Main's hours change while the move waits
# for a booking: one that fitted when the clashes were checked and clashes after is left in place, never cancelled
BE=$(mkbiz 'Test Edit Salon'); industry "$BE" beauty-salon; member "$BE" "${U}04" owner > /dev/null
read EM EK <<< "$(setup "$BE")"; CE=$(cust "$BE" '+15555550113')
q "insert into public.location_settings (business_id, location_id, setting_key, value) values ('$BE', '$EM', 'hours', '$H20')" > /dev/null
E1=$(book "$BE" "$CE" Fits 0 "$EK"); E2=$(book "$BE" "$CE" Late 11 "$EK"); E3=$(book "$BE" "$CE" Noon 2 "$EK")
H11=$(echo "$H20" | sed 's/"closes":"20:00"/"closes":"11:00"/g')
TMPD=$(mktemp -d)
( PGAPPNAME=zhr1 "${P[@]}" -c "begin" -c "update public.appointments set title = 'Noon' where id = '$E3'" \
    -c "update public.location_settings set value = '$H11' where location_id = '$EM' and setting_key = 'hours'" -c "select pg_sleep(3)" -c "commit" > /dev/null 2>&1 ) &
UP=no; for i in $(seq 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zhr1' and query like 'select pg_sleep%'")" = 1 ] && { UP=yes; break; }; sleep 0.1; done
R=$(as "${U}04" "select public.zella_location_close_move('$EK', '$EM', true, 'Lease ended', array['$E2']::uuid[])"); wait; rm -rf "$TMPD"
[ "$UP" = yes ] && [ "$(q "select status from public.appointments where id = '$E2'")/$(q "select status from public.appointments where id = '$E3'")" = "cancelled/scheduled" ] \
  && ok "a booking that clashes only after an hours change during the move is left in place; only the approved clash is cancelled" || bad "unapproved cancel: $UP $R E3 $(q "select status from public.appointments where id = '$E3'")"

# ---- what fits, and what is refused before anything moves
BC=$(mkbiz 'Test Gap Salon'); industry "$BC" beauty-salon; member "$BC" "${U}05" owner > /dev/null
read CM CK <<< "$(setup "$BC")"; CO=$(q "insert into public.locations (business_id, name, status, paused_at) values ('$BC', 'Old Town', 'paused', now()) returning id" | head -1)
HL='[{"weekday":0,"opens":"09:00","closes":"12:00"},{"weekday":0,"opens":"13:00","closes":"17:00"},{"weekday":1,"opens":"09:00","closes":"12:00"},{"weekday":1,"opens":"13:00","closes":"17:00"},{"weekday":2,"opens":"09:00","closes":"12:00"},{"weekday":2,"opens":"13:00","closes":"17:00"},{"weekday":3,"opens":"09:00","closes":"12:00"},{"weekday":3,"opens":"13:00","closes":"17:00"},{"weekday":4,"opens":"09:00","closes":"12:00"},{"weekday":4,"opens":"13:00","closes":"17:00"},{"weekday":5,"opens":"09:00","closes":"12:00"},{"weekday":5,"opens":"13:00","closes":"17:00"},{"weekday":6,"opens":"09:00","closes":"12:00"},{"weekday":6,"opens":"13:00","closes":"17:00"}]'
q "insert into public.location_settings (business_id, location_id, setting_key, value) values ('$BC', '$CM', 'hours', '$HL')" > /dev/null   # main closes for lunch
G1=$(q "insert into public.appointments (business_id, title, start_time, end_time, location_id) values ('$BC', 'Over lunch', $D3 + interval '1 hour 30 minutes', $D3 + interval '3 hours 30 minutes', '$CK') returning id" | head -1)
G2=$(q "insert into public.appointments (business_id, title, start_time, end_time, location_id) values ('$BC', 'To noon', $D3 + interval '1 day', $D3 + interval '1 day 2 hours', '$CK') returning id" | head -1)
[ "$(q "select public.zella_location_fit('$G1', '$CM')")/$(q "select coalesce(public.zella_location_fit('$G2', '$CM'), 'fits')")" = "target_closed_then/fits" ] \
  && ok "11:30 to 13:30 doesn't fit a target closed for lunch; 10:00 to 12:00 (ends at closing) fits" || bad "lunch gap"
# back-to-back periods join: 09:00 to 12:00 and 12:00 to 17:00 hold 11:30 to 12:30
HB='[{"weekday":0,"opens":"09:00","closes":"12:00"},{"weekday":0,"opens":"12:00","closes":"17:00"},{"weekday":1,"opens":"09:00","closes":"12:00"},{"weekday":1,"opens":"12:00","closes":"17:00"},{"weekday":2,"opens":"09:00","closes":"12:00"},{"weekday":2,"opens":"12:00","closes":"17:00"},{"weekday":3,"opens":"09:00","closes":"12:00"},{"weekday":3,"opens":"12:00","closes":"17:00"},{"weekday":4,"opens":"09:00","closes":"12:00"},{"weekday":4,"opens":"12:00","closes":"17:00"},{"weekday":5,"opens":"09:00","closes":"12:00"},{"weekday":5,"opens":"12:00","closes":"17:00"},{"weekday":6,"opens":"09:00","closes":"12:00"},{"weekday":6,"opens":"12:00","closes":"17:00"}]'
q "update public.location_settings set value = '$HB' where location_id = '$CM' and setting_key = 'hours'" > /dev/null
G3=$(q "insert into public.appointments (business_id, title, start_time, end_time, location_id) values ('$BC', 'Across noon', $D3 + interval '2 days 1 hour 30 minutes', $D3 + interval '2 days 2 hours 30 minutes', '$CK') returning id" | head -1)
[ "$(q "select coalesce(public.zella_location_fit('$G3', '$CM'), 'fits')")" = fits ] && ok "11:30 to 12:30 fits hours of 09:00 to 12:00 and 12:00 to 17:00 (back-to-back periods)" || bad "back to back: G3 $G3: $(q "select public.zella_location_fit('$G3', '$CM')" 2>&1)"
# the fall-back hour (New York, 7 Nov 2027): 01:00 to 01:30 happens twice; 01:10 EDT to 01:20 EST runs past the first 01:30
HN='[{"weekday":0,"opens":"01:00","closes":"01:30"},{"weekday":1,"opens":"01:00","closes":"01:30"},{"weekday":2,"opens":"01:00","closes":"01:30"},{"weekday":3,"opens":"01:00","closes":"01:30"},{"weekday":4,"opens":"01:00","closes":"01:30"},{"weekday":5,"opens":"01:00","closes":"01:30"},{"weekday":6,"opens":"01:00","closes":"01:30"}]'
q "update public.location_settings set value = '$HN' where location_id = '$CM' and setting_key = 'hours'" > /dev/null
G4=$(q "insert into public.appointments (business_id, title, start_time, end_time, location_id) values ('$BC', 'Fall back', timestamptz '2027-11-07 01:10-04', timestamptz '2027-11-07 01:20-05', '$CK') returning id" | head -1)
F4=$(q "select public.zella_location_fit('$G4', '$CM')"); q "delete from public.appointments where id = '$G4'" > /dev/null   # (a business with no staff: one booking at a time)
G5=$(q "insert into public.appointments (business_id, title, start_time, end_time, location_id) values ('$BC', 'Fall back short', timestamptz '2027-11-07 01:10-04', timestamptz '2027-11-07 01:25-04', '$CK') returning id" | head -1)
[ "$F4/$(q "select coalesce(public.zella_location_fit('$G5', '$CM'), 'fits')")" = "target_closed_then/fits" ] \
  && ok "on the fall-back night, 01:10 EDT to 01:20 EST runs past the first 01:30 and doesn't fit; 01:10 to 01:25 EDT fits" || bad "fall back: $F4/$(q "select public.zella_location_fit('$G5', '$CM')")"
# review 6182355085: the spring-forward night (14 Mar 2027): open 01:00 to 02:30, a time the clock skips; it closes at the
# jump (03:00 EDT, 07:00 UTC), so 01:30 EST to 03:15 EDT doesn't fit and 01:10 to 01:50 EST does
q "update public.location_settings set value = replace('$HN', '\"closes\":\"01:30\"', '\"closes\":\"02:30\"')::jsonb where location_id = '$CM' and setting_key = 'hours'" > /dev/null
q "delete from public.appointments where id in ('$G4', '$G5')" > /dev/null
G6=$(q "insert into public.appointments (business_id, title, start_time, end_time, location_id) values ('$BC', 'Spring', timestamptz '2027-03-14 06:30Z', timestamptz '2027-03-14 07:15Z', '$CK') returning id" | head -1)
F6=$(q "select public.zella_location_fit('$G6', '$CM')"); q "delete from public.appointments where id = '$G6'" > /dev/null
G7=$(q "insert into public.appointments (business_id, title, start_time, end_time, location_id) values ('$BC', 'Spring short', timestamptz '2027-03-14 06:10Z', timestamptz '2027-03-14 06:50Z', '$CK') returning id" | head -1)
[ "$F6/$(q "select coalesce(public.zella_location_fit('$G7', '$CM'), 'fits')")" = "target_closed_then/fits" ] \
  && ok "on the spring-forward night, a booking past the skipped 02:30 close doesn't fit; one before it does" || bad "spring forward fit: $F6/$(q "select public.zella_location_fit('$G7', '$CM')")"
q "delete from public.appointments where id = '$G7'" > /dev/null
q "delete from public.appointments where id in ('$G3', '$G4', '$G5')" > /dev/null
q "delete from public.location_settings where location_id = '$CM'" > /dev/null
S1=$(q "insert into public.staff_members (business_id, name) values ('$BC', 'Lead') returning id" | head -1); S2=$(q "insert into public.staff_members (business_id, name) values ('$BC', 'Crew') returning id" | head -1)
q "insert into public.staff_locations (business_id, staff_id, location_id) values ('$BC', '$S1', '$CK'), ('$BC', '$S1', '$CM'), ('$BC', '$S2', '$CK')" > /dev/null
q "update public.appointments set staff_id = '$S1', crew_staff_ids = array['$S2']::uuid[] where id = '$G2'" > /dev/null
[ "$(q "select public.zella_location_fit('$G2', '$CM')")" = staff_not_at_target ] && ok "a crew member who works only at the closing location makes the booking a clash" || bad "crew"
q "insert into public.callbacks (business_id, location_id, due_at) values ('$BC', '$CK', now() + interval '1 hour')" > /dev/null
[ "$(as "${U}05" "select public.zella_location_close_move('$CK', '$CO', false, 'Lease ended')")" = TARGET_NOT_OPEN ] \
  && [ "$(q "select count(*) from public.callbacks where business_id = '$BC' and location_id = '$CO'")" = 0 ] && ok "a paused target is refused before any callback moves" || bad "inactive target"
[ "$(as "${U}05" "select public.zella_location_close_move('$CM', '$CK', false, 'Lease ended')")" = MAIN_LOCATION ] && ok "nothing moves away from the main location" || bad "main source"
[ "$(as "${U}05" "select public.zella_location_close_preview('$CK', '$CM') ->> 'complete'")" = true ] && ok "a preview of every booking says it is complete" || bad "complete"
q "insert into public.appointments (business_id, title, start_time, end_time, location_id) select '$BC', 'Many', now() + make_interval(days => 10 + g), now() + make_interval(days => 10 + g, hours => 1), '$CK' from generate_series(1, 500) g" > /dev/null
[ "$(as "${U}05" "select public.zella_location_close_preview('$CK', '$CM') ->> 'complete'")/$(as "${U}05" "select public.zella_location_close_move('$CK', '$CM', true, 'Lease ended')")" = "false/TOO_MANY_TO_PREVIEW" ] \
  && [ "$(q "select count(*) from public.appointments where business_id = '$BC' and status = 'cancelled'")" = 0 ] \
  && ok "over 500 bookings: the preview says it is incomplete and cancelling unseen bookings is refused" || bad "preview cap"
R=$(as "${U}09" "select public.zella_location_close_move('$CK', '$CM', false, 'Owner asked by phone') ->> 'moved'" aal2)
[ -n "$R" ] && [ "$R" -gt 0 ] && ok "a platform admin with businesses.manage moves them with a reason ($R moved)" || bad "platform move: $R"
# a target with no hours set is open until local midnight, then checked again: a closed day after midnight refuses the move
BE=$(mkbiz 'Test Open Late'); industry "$BE" beauty-salon
EM=$(q "select id from public.locations where business_id = '$BE'"); EK=$(q "insert into public.locations (business_id, name, status) values ('$BE', 'Night', 'active') returning id" | head -1)
q "insert into public.business_closures (business_id, starts_on, ends_on, label) values ('$BE', '2027-03-11', '2027-03-11', 'Closed day')" > /dev/null
N1=$(q "insert into public.appointments (business_id, title, start_time, end_time, location_id) values ('$BE', 'Past midnight', timestamptz '2027-03-10 23:30-05', timestamptz '2027-03-11 00:30-05', '$EK') returning id" | head -1)
F1=$(q "select coalesce(public.zella_location_fit('$N1', '$EM'), 'fits')"); q "delete from public.appointments where id = '$N1'" > /dev/null
N2=$(q "insert into public.appointments (business_id, title, start_time, end_time, location_id) values ('$BE', 'To midnight', timestamptz '2027-03-10 23:00-05', timestamptz '2027-03-11 00:00-05', '$EK') returning id" | head -1)
[ "$F1/$(q "select coalesce(public.zella_location_fit('$N2', '$EM'), 'fits')")" = "target_closed_then/fits" ] \
  && ok "no hours set: 23:30 to 00:30 into a closed day doesn't fit; 23:00 to midnight fits" || bad "no hours past midnight: $F1"
loc_done
