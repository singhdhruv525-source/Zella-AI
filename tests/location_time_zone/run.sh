#!/bin/bash
# REQ-LOC-07 (sql/zella_location_time_zone.sql): an appointment's time zone is its location's when set there, otherwise
# its business's. A New York business with a Chicago branch. Exact rollback.
set -u
. "$(dirname "$0")/../locations/lib.sh"
loc_build ${ZT_DB:-zloc_timezone}
M=zella_location_time_zone
loc_people
BA=$(mkbiz 'Test Acme Salons' 'America/New_York'); BD=$(mkbiz 'Test Denver Spa' 'America/Denver')
member "$BA" "${U}01" owner > /dev/null
apply zella_locations || { bad "needs zella_locations"; loc_done; exit 1; }
BEFORE=$(snapshot)
apply $M && ok "applies" || { bad "apply: $(apply_err $M)"; loc_done; exit 1; }
AFTER=$(snapshot)
apply $M && [ "$(snapshot)" = "$AFTER" ] && ok "applies again with no change" || bad "second apply"
rollback $M && [ "$(snapshot)" = "$BEFORE" ] && ok "rollback restores everything exactly" || bad "rollback: $(rollback_err $M)"
rollback $M && [ "$(snapshot)" = "$BEFORE" ] && ok "rollback runs twice" || bad "second rollback: $(rollback_err $M)"
apply $M || bad "re-apply"
LNY=$(q "select id from public.locations where business_id = '$BA'")
LCH=$(q "insert into public.locations (business_id, name, status) values ('$BA', 'Chicago', 'active') returning id" | head -1)
LSAME=$(q "insert into public.locations (business_id, name, status) values ('$BA', 'Brooklyn', 'active') returning id" | head -1)
as "${U}01" "select public.zella_location_setting_set('$LCH', 'time_zone', '\"America/Chicago\"')" > /dev/null
ap() { q "insert into public.appointments (business_id, title, start_time, end_time ${4:+, location_id}) values ('$1', '$2', now() + interval '$3 days', now() + interval '$3 days 1 hour' ${4:+, '$4'}) returning id" | head -1; }
A1=$(ap "$BA" 'At main' 2 "$LNY"); A2=$(ap "$BA" 'At Chicago' 3 "$LCH"); A3=$(ap "$BA" 'At Brooklyn' 4 "$LSAME"); A4=$(ap "$BD" 'Denver' 2)
[ "$(q "update public.appointments set location_id = null where id = '$A4' returning location_id is null")" = t ] && ok "(fixture: the Denver booking has no location)" || bad "denver fixture"
tz() { q "select public.zella_appointment_time_zone('$1')"; }
[ "$(tz "$A1")" = America/New_York ] && ok "a booking at the New York main location uses New York" || bad "main $(tz "$A1")"
[ "$(tz "$A2")" = America/Chicago ] && ok "a booking at the Chicago branch uses Chicago (its location's zone)" || bad "chicago $(tz "$A2")"
[ "$(tz "$A3")" = America/New_York ] && ok "a branch with no zone of its own uses the business's" || bad "same $(tz "$A3")"
[ "$(tz "$A4")" = America/Denver ] && ok "a booking with no location uses its business's zone (Denver)" || bad "denver $(tz "$A4")"
as "${U}01" "select public.zella_location_setting_reset('$LCH', 'time_zone')" > /dev/null
[ "$(tz "$A2")" = America/New_York ] && ok "resetting the branch to the business's zone changes its bookings' zone with it" || bad "reset"
[ "$(q "select public.zella_appointment_time_zone('00000000-0000-0000-0000-000000000000') is null")" = t ] && ok "an unknown booking has no zone (null, never a guess)" || bad "unknown"
[ -n "$(as "${U}01" "select public.zella_appointment_time_zone('$A1')" | grep -i 'permission denied')" ] && ok "server only: signed in users can't call it" || bad "grant"
loc_done
