#!/bin/bash
# Locations step 2 (sql/zella_location_reservations.sql): the double-booking guard as an exclusion constraint per
# business and person or resource (LO15, DB-9, REQ-APT-ISO-02), its behaviour next to the existing booking guards, two
# bookings at the same moment, other businesses and other staff never conflicting, and the exact rollback (DB-4).
set -u
. "$(dirname "$0")/../locations/lib.sh"
loc_build ${ZT_DB:-zloc_reservations}
M=zella_location_reservations
loc_people
BA=$(mkbiz 'Test Acme Salons'); BB=$(mkbiz 'Test Other Salon')
member "$BA" "${U}01" owner > /dev/null; member "$BB" "${U}06" owner > /dev/null
apply zella_locations || { bad "needs zella_locations: $(apply_err zella_locations)"; loc_done; exit 1; }
SA=$(q "insert into public.staff_members (business_id, name) values ('$BA', 'Sam') returning id" | head -1)
SA2=$(q "insert into public.staff_members (business_id, name) values ('$BA', 'Alex') returning id" | head -1)
SB=$(q "insert into public.staff_members (business_id, name) values ('$BB', 'Sam B') returning id" | head -1)
RA=$(q "insert into public.resources (business_id, name, kind, capacity) values ('$BA', 'Room 1', 'room', 1) returning id" | head -1)
RS=$(q "insert into public.resources (business_id, name, kind, capacity) values ('$BA', 'Studio', 'space', 12) returning id" | head -1)
LA=$(q "select id from public.locations where business_id = '$BA'")
LA2=$(q "insert into public.locations (business_id, name) values ('$BA', 'Uptown') returning id" | head -1)
# one base moment for the whole run, read once (an expression would move on at the hour between statements)
T0="timestamptz '$(q "select date_trunc('hour', now()) + interval '3 days'")'"
book() { # business staff offset_hours [extra columns sql] -> id or error code
  q "insert into public.appointments (business_id, title, staff_id, start_time, end_time ${4:-}) values ('$1', 'Cut', $2, $T0 + interval '$3 hours', $T0 + interval '$3 hours' + interval '1 hour' ${5:-}) returning id" 2>&1 \
    | sed -E 's/^(psql:[^E]*)?ERROR: +([A-Z][A-Z_]+).*/\2/' | head -1
}
# an overlap that already exists before the file (placed by the team on purpose) and one by an older path
O1=$(book "$BA" "'$SA'" 0); O2=$(q "begin; alter table public.appointments disable trigger zella_appointment_conflict_guard;
  insert into public.appointments (business_id, title, staff_id, start_time, end_time) values ('$BA', 'Over', '$SA', $T0 + interval '30 minutes', $T0 + interval '90 minutes') returning id;
  alter table public.appointments enable trigger zella_appointment_conflict_guard; commit;" | grep -E '^[0-9a-f-]{36}$')   # written by an older path

# two bookings sharing a resource within its capacity (3): valid, so the seed must not mark them as allowed overlaps
RS3=$(q "insert into public.resources (business_id, name, kind, capacity) values ('$BA', 'Shared Bay', 'space', 3) returning id" | head -1)
SH1=$(book "$BA" null 70 ", resource_ids" ", array['$RS3']::uuid[]"); SH2=$(book "$BA" null 70 ", resource_ids" ", array['$RS3']::uuid[]")

BEFORE=$(snapshot)
apply $M && ok "applies" || { bad "apply: $(apply_err $M)"; loc_done; exit 1; }
AFTER=$(snapshot)
apply $M && [ "$(snapshot)" = "$AFTER" ] && ok "applies again with no change (safe to run twice)" || bad "second apply: $(apply_err $M)"
rollback $M && [ "$(snapshot)" = "$BEFORE" ] && ok "rollback restores everything exactly (btree_gist removed too)" || bad "rollback: $(rollback_err $M)"
[ "$(q "select count(*) from public.appointments where business_id = '$BA'")" = 4 ] && ok "rollback changes no booking" || bad "bookings changed"
rollback $M && [ "$(snapshot)" = "$BEFORE" ] && ok "rollback runs twice" || bad "second rollback"
apply $M && [ "$(snapshot)" = "$AFTER" ] && ok "applies again after the rollback, to the same state" || bad "re-apply"

# ---- existing bookings
[ "$(q "select count(*) from public.resource_reservations")" = 4 ] && ok "existing future bookings get their reservations once" || bad "backfill count $(q "select count(*) from public.resource_reservations")"
[ "$(q "select overlap_allowed from public.resource_reservations where appointment_id = '$O2'")/$(q "select overlap_allowed from public.resource_reservations where appointment_id = '$O1'")" = "t/f" ] \
  && ok "an overlap that already existed is kept and marked on the later booking, never cancelled" || bad "existing overlap"
[ "$(as "${U}01" "select public.zella_reservation_conflicts('$BA') ->> 'overlaps_kept'")" = 1 ] && ok "the owner can see 1 overlap was kept" || bad "conflicts read"
[ "$(q "begin; update public.resource_reservations set hold_expires_at = now() - interval '1 minute' where appointment_id = '$O2';
        select set_config('request.jwt.claims', json_build_object('sub','${U}01','role','authenticated','aal','aal1')::text, true) is null; set local role authenticated;
        select (public.zella_reservation_conflicts('$BA') ->> 'overlaps_kept'); rollback;" 2>&1 | grep -v '^$' | tail -1)" = 0 ] \
  && ok "a kept overlap whose tentative hold has expired is no longer counted" || bad "expired hold counted"
# mixed flags: the kept overlap's staff member is allowed; a room added to it later (same time) is not
q "update public.appointments set resource_ids = array['$RA']::uuid[] where id = '$O2'" > /dev/null
LA2=$(q "insert into public.locations (business_id, name, status) values ('$BA', 'Second', 'active') returning id" | head -1)
flags() { q "select string_agg(case when staff_id is not null then 'staff' else 'room' end || '=' || overlap_allowed, ',' order by staff_id is null) from public.resource_reservations where appointment_id = '$O2'"; }
F0=$(flags)
R=$(q "update public.appointments set location_id = '$LA2' where id = '$O2'" 2>&1)
[ -z "$R" ] && [ "$F0" = "staff=true,room=false" ] && [ "$(flags)" = "staff=true,room=false" ] && [ "$(q "select count(*) from public.resource_reservations where appointment_id = '$O2' and location_id = '$LA2'")" = 2 ] \
  && ok "moving the kept overlap to another location saves; each holder keeps its own mark (staff kept, the room still exclusive)" || bad "kept overlap move: $R; before $F0, after $(flags)"
[ "$(as "${U}06" "select public.zella_reservation_conflicts('$BA')")" = NOT_ALLOWED ] && ok "another business can't read that count" || bad "cross conflicts"
q "update public.appointments set status = 'cancelled' where id in ('$O1', '$O2')" > /dev/null
[ "$(q "select count(*) from public.resource_reservations where appointment_id in ('$O1', '$O2')")" = 0 ] && ok "cancelling a booking releases its reservations" || bad "cancel release"

# ---- the rule (REQ-APT-ISO-07, rule A and B of section 6.8)
A1=$(book "$BA" "'$SA'" 10)
[ "$(book "$BA" "'$SA'" 10)" = SLOT_TAKEN ] && ok "the same person can't be booked twice at once" || bad "same staff"
[ -n "$(book "$BA" "'$SA2'" 10 | grep -E '^[0-9a-f-]{36}$')" ] && ok "two staff members at 10:00 never conflict" || bad "other staff"
[ -n "$(book "$BB" "'$SB'" 10 | grep -E '^[0-9a-f-]{36}$')" ] && ok "another business at 10:00 never conflicts (rule A)" || bad "other business"
[ "$(book "$BA" "'$SA'" 10 ", location_id" ", '$LA2'")" = SLOT_TAKEN ] && ok "the same person can't be booked at two locations at once (LO15)" || bad "two locations"
[ -n "$(book "$BA" "'$SA'" 11 | grep -E '^[0-9a-f-]{36}$')" ] && ok "back to back bookings ([10:00, 11:00) then 11:00) are allowed" || bad "back to back"
[ "$(q "select location_id from public.resource_reservations where appointment_id = '$A1'")" = "$LA" ] && ok "a reservation carries its booking's location" || bad "location"
R1=$(book "$BA" null 20 ", resource_ids" ", array['$RA']::uuid[]")
[ "$(book "$BA" null 20 ", resource_ids" ", array['$RA']::uuid[]")" = SLOT_TAKEN ] && ok "an exclusive room can't be booked twice at once" || bad "room"
book "$BA" null 22 ", resource_ids" ", array['$RS']::uuid[]" > /dev/null; book "$BA" null 22 ", resource_ids" ", array['$RS']::uuid[]" > /dev/null
[ "$(q "select count(*) from public.resource_reservations where resource_id = '$RS' and not exclusive")" = 2 ] && ok "a shared resource (capacity 12) is not exclusive; its count stays with the capacity check" || bad "shared"
[ -n "$SH1" ] && [ -n "$SH2" ] && [ "$(q "select count(*) || '|' || count(*) filter (where overlap_allowed) from public.resource_reservations where resource_id = '$RS3'")" = "2|0" ] \
  && ok "the seed marks no allowed overlap on a shared resource used within its capacity (only exclusive holders are grandfathered)" || bad "shared seed: $SH1 $SH2 $(q "select count(*) || '|' || count(*) filter (where overlap_allowed) from public.resource_reservations where resource_id = '$RS3'")"
q "update public.appointments set start_time = start_time + interval '5 hours', end_time = end_time + interval '5 hours' where id = '$A1'" > /dev/null
[ "$(q "select count(*) from public.resource_reservations where appointment_id = '$A1' and lower(period) = $T0 + interval '15 hours'")" = 1 ] && ok "moving a booking moves its reservation" || bad "move"
q "insert into public.appointments (business_id, title, staff_id, start_time, end_time) values ('$BA', 'Past', '$SA', now() - interval '2 hours', now() - interval '1 hour')" > /dev/null \
  && [ "$(q "select count(*) from public.resource_reservations r join public.appointments a on a.id = r.appointment_id where a.title = 'Past'")" = 0 ] \
  && ok "recording a visit that is already over holds nothing (as the existing guards)" || bad "past"
R=$(q "insert into public.appointments (business_id, title, staff_id, start_time, end_time, metadata) values ('$BA', 'Team over', '$SA', $T0 + interval '11 hours', $T0 + interval '12 hours', '{\"allow_overlap\":true}')" 2>&1)
# a service caller (no signed in person) can't use the team override: the existing guard refuses, unchanged
echo "$R" | grep -q 'ERROR: *SLOT_TAKEN' && [ "$(q "select count(*) from public.appointments where title = 'Team over'")" = 0 ] \
  && ok "the override still works only as before (not for a server caller: SLOT_TAKEN)" || bad "override: $R"

# ---- the constraint holds when the existing guards are skipped (the backstop)
R=$(q "begin; alter table public.appointments disable trigger zella_appointment_conflict_guard; alter table public.appointments disable trigger zella_resource_guard;
       insert into public.appointments (business_id, title, staff_id, start_time, end_time) values ('$BA', 'Sneaky', '$SA', $T0 + interval '11 hours 30 minutes', $T0 + interval '12 hours 30 minutes'); commit;" 2>&1 \
       | sed -E 's/^(psql:[^E]*)?ERROR: +([A-Z][A-Z_]+).*/\2/' | grep -m1 -E '^[A-Z_]+$')
[ "$R" = SLOT_TAKEN ] && ok "with both booking guards switched off, the database still refuses the double booking (SLOT_TAKEN)" || bad "backstop: $R"
q "select 1" > /dev/null
[ "$(q "select count(*) from pg_trigger where tgname in ('zella_appointment_conflict_guard','zella_resource_guard') and tgenabled = 'O'")" = 2 ] && ok "(the guards are back on after that test)" || bad "guards left off"

# ---- two bookings at the same moment: one wins, one is refused (DB-9 "even concurrently")
race() { # a b wait|nowait: two sessions write; the first holds its transaction open until the second is seen at the database
  # wait: the second must be seen waiting on a lock while the first is still open (the two transactions overlap)
  # nowait: the second must finish while the first is still open (nothing made it wait)
  local a=$1 b=$2 want=${3:-wait} i p2
  RACE_OVERLAP=no
  ( PGAPPNAME=zrace1 "${P[@]}" -c "begin" -c "$a" -c "select pg_sleep(8)" -c "commit" > "$TMPD/r1" 2>&1 ) &
  local up=no
  for i in $(seq 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zrace1' and query like 'select pg_sleep%'")" = 1 ] && { up=yes; break; }; sleep 0.1; done
  # a barrier: session 2 starts only once session 1 has written and holds its transaction; otherwise the race isn't run (and fails)
  if [ "$up" != yes ]; then RACE_SEEN="session 1 never reached its open transaction"; echo "RACE_NOT_RUN" > "$TMPD/r2"; wait; return; fi
  ( PGAPPNAME=zrace2 "${P[@]}" -c "begin" -c "$b" -c "commit" > "$TMPD/r2" 2>&1 ) & p2=$!
  for i in $(seq 70); do
    if [ "$want" = wait ]; then
      [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zrace2' and wait_event_type = 'Lock'")" = 1 ] && { RACE_OVERLAP=yes; break; }
    elif ! kill -0 "$p2" 2> /dev/null; then
      [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zrace1' and query like 'select pg_sleep%'")" = 1 ] && RACE_OVERLAP=yes; break
    fi
    sleep 0.1
  done
  wait
}
TMPD=$(mktemp -d)
race "insert into public.appointments (business_id, title, staff_id, start_time, end_time) values ('$BA', 'Race 1', '$SA2', $T0 + interval '30 hours', $T0 + interval '31 hours')" \
     "insert into public.appointments (business_id, title, staff_id, start_time, end_time) values ('$BA', 'Race 2', '$SA2', $T0 + interval '30 hours 30 minutes', $T0 + interval '31 hours 30 minutes')"
[ "$RACE_OVERLAP" = yes ] && [ "$(q "select count(*) from public.appointments where title like 'Race %'")" = 1 ] && grep -q SLOT_TAKEN "$TMPD/r2" && ok "two bookings of one person at the same moment through the app path: one saved, the other SLOT_TAKEN" || bad "race 1: $(cat "$TMPD/r2")"
RID=$(q "select id from public.appointments where title = 'Race 1'")
race "insert into public.resource_reservations (business_id, appointment_id, staff_id, period) values ('$BA', '$A1', '$SA2', tstzrange($T0 + interval '40 hours', $T0 + interval '41 hours'))" \
     "insert into public.resource_reservations (business_id, appointment_id, staff_id, period) values ('$BA', '$RID', '$SA2', tstzrange($T0 + interval '40 hours 30 minutes', $T0 + interval '41 hours'))"
[ "$RACE_OVERLAP" = yes ] && [ "$(q "select count(*) from public.resource_reservations where staff_id = '$SA2' and lower(period) >= $T0 + interval '40 hours'")" = 1 ] && grep -q 'resource_reservations_staff_free' "$TMPD/r2" \
  && ok "two raw reservations at the same moment, with no lock taken: the second waits, then the exclusion constraint refuses it" || bad "race 2: $(cat "$TMPD/r2")"
race "insert into public.resource_reservations (business_id, appointment_id, staff_id, period) values ('$BA', '$A1', '$SA2', tstzrange($T0 + interval '50 hours', $T0 + interval '51 hours'))" \
     "insert into public.resource_reservations (business_id, appointment_id, staff_id, period) values ('$BB', (select id from public.appointments where business_id = '$BB' limit 1), '$SB', tstzrange($T0 + interval '50 hours', $T0 + interval '51 hours'))" nowait
[ "$RACE_OVERLAP" = yes ] && [ "$(q "select count(*) from public.resource_reservations where lower(period) = $T0 + interval '50 hours'")" = 2 ] && ok "at the same moment, two businesses' reservations both succeed (rule A)" || bad "race 3: $(cat "$TMPD/r2")"
rm -rf "$TMPD"

# ---- tenant links (TEN-5) and access
R=$(q "insert into public.resource_reservations (business_id, appointment_id, staff_id, period) values ('$BA', '$A1', '$SB', tstzrange(now() + interval '9 days', now() + interval '9 days 1 hour'))" 2>&1)
echo "$R" | grep -q 'violates foreign key constraint "resource_reservations_staff_fkey"' && ok "a reservation can't name another business's staff member (composite key)" || bad "cross staff: $R"
R=$(q "insert into public.resource_reservations (business_id, appointment_id, staff_id, period) values ('$BA', '$A1', '$SA2', tstzrange(now() + interval '9 days', now() + interval '9 days 1 hour')) returning staff_id" 2>&1)
[ "$R" = "$SA2" ] && ok "the same reservation with its own business's staff member is stored (control)" || bad "same-business staff: $R"
q "delete from public.resource_reservations where staff_id = '$SA2' and lower(period) > now() + interval '8 days'" > /dev/null
[ "$(q "select count(*) from pg_class where relname = 'resource_reservations' and relrowsecurity")" = 1 ] && ok "row security on" || bad "rls"
[ "$(as "${U}06" "select count(*) from public.resource_reservations where business_id = '$BA'")" = 0 ] && ok "another business sees none of these rows" || bad "cross rls"
# review 6182355085: a member limited to some locations reads only those locations' reservations (as locations itself)
LB=$(book "$BA" "'$SA2'" 60 ", location_id" ", '$LA2'")
MS=$(member "$BA" "${U}04" staff)
q "insert into public.member_locations (business_id, member_id, location_id, created_by) values ('$BA', '$MS', '$LA', '${U}01')" > /dev/null
[ -n "$LB" ] && [ "$(as "${U}04" "select count(*) from public.resource_reservations where location_id = '$LA2'")/$(as "${U}01" "select count(*) from public.resource_reservations where location_id = '$LA2'")" = "0/1" ] \
  && [ "$(as "${U}04" "select count(*) > 0 from public.resource_reservations where location_id = '$LA'")" = t ] \
  && ok "a staff member limited to one location reads none of another location's reservations; the owner still reads them" || bad "limited member reads: $LB $(as "${U}04" "select count(*) from public.resource_reservations where location_id = '$LA2'")"
q "delete from public.member_locations where member_id = '$MS'" > /dev/null
[ "$(as "${U}04" "select count(*) from public.resource_reservations where location_id = '$LA2'")" = 1 ] && ok "with no limit, that staff member reads every location's reservations again" || bad "unlimited member reads"
[ "$(as "${U}01" "insert into public.resource_reservations (business_id, appointment_id, staff_id, period) values ('$BA', '$A1', '$SA', tstzrange(now(), now() + interval '1 hour'))" | grep -c 'permission denied')" = 1 ] \
  && ok "nobody writes reservations directly" || bad "direct write"
[ "$(q "select prosecdef || coalesce(array_to_string(proconfig, ','), '') from pg_proc where proname = 'zella_reservation_sync'")" = "truesearch_path=public" ] && ok "the sync is definer with a pinned search_path" || bad "definer"
[ "$(q "select indexdef ~ '\(appointment_id, business_id\)' from pg_indexes where indexname = 'resource_reservations_appointment_idx'")" = t ] \
  && ok "the sync's delete by appointment has an index that starts with appointment_id" || bad "appointment index"

# ---- the rollback keeps what was there before and refuses while the screens file uses a key
q "create table public.staff_locations (x integer)" > /dev/null
[ "$(rollback_try $M)" = ROLLBACK_ORDER ] && ok "rollback refuses (ROLLBACK_ORDER) while staff_locations uses the staff key" || bad "screens order: $(rollback_err $M)"
q "drop table public.staff_locations" > /dev/null
rollback $M || bad "rollback: $(rollback_err $M)"
q "alter table public.resources add constraint resources_business_id_id_key unique (business_id, id)" > /dev/null
apply $M && rollback $M && [ "$(q "select count(*) from pg_constraint where conname = 'resources_business_id_id_key'")/$(q "select count(*) from pg_constraint where conname = 'appointments_business_id_id_key'")" = "1/0" ] \
  && ok "a (business_id, id) key that existed before the file stays after its rollback; the keys it added go" || bad "pre-existing key"
# review 6182355085: a future booking whose crew still names a staff member who was since deleted (crew_staff_ids has no
# key) doesn't stop the migration; that person holds no time, the rest of the booking does
SX=$(q "insert into public.staff_members (business_id, name) values ('$BA', 'Gone') returning id" | head -1)
GX=$(q "insert into public.appointments (business_id, title, staff_id, crew_staff_ids, start_time, end_time) values ('$BA', 'Crew gone', '$SA', array['$SX']::uuid[], $T0 + interval '80 hours', $T0 + interval '81 hours') returning id" | head -1)
q "delete from public.staff_members where id = '$SX'" > /dev/null
apply $M && [ "$(q "select string_agg(coalesce(staff_id::text, 'none'), ',') from public.resource_reservations where appointment_id = '$GX'")" = "$SA" ] \
  && ok "the migration applies with a booking whose crew names a deleted staff member; only the remaining staff member is reserved" || bad "deleted crew seed: $(apply_err $M)"
rollback $M || bad "rollback after the deleted crew case: $(rollback_err $M)"
# review 6182355085: where neither btree_gist nor the extensions schema existed, the rollback removes both (the schema
# only when it is empty again); a schema that was there before stays (the runs above)
q "alter schema extensions rename to zr_extensions_kept" > /dev/null
apply $M && [ "$(q "select to_regnamespace('extensions') is not null")" = t ] && rollback $M \
  && [ "$(q "select (to_regnamespace('extensions') is null)::text || '/' || (select count(*) from pg_extension where extname = 'btree_gist')")" = "true/0" ] \
  && ok "with no extensions schema before, the rollback removes the schema it made with btree_gist" || bad "schema made by the file: $(apply_err $M) $(rollback_err $M) $(q "select to_regnamespace('extensions') is null")"
q "drop schema if exists extensions cascade" > /dev/null; q "alter schema zr_extensions_kept rename to extensions" > /dev/null
loc_done
