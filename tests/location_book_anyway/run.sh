#!/bin/bash
# AA17 (sql/zella_location_book_anyway.sql): "book anyway" is off by default; only the business owner turns it on, with
# a reason, audited; while off an attempt is refused like any double booking; while on each use is recorded (who, when,
# which booking); another business is never affected (TEN-7). Exact rollback (DB-4).
set -u
. "$(dirname "$0")/../locations/lib.sh"
loc_build ${ZT_DB:-zloc_bookanyway}
M=zella_location_book_anyway
loc_people
BA=$(mkbiz 'Test Acme Salons'); BB=$(mkbiz 'Test Other Salon')
member "$BA" "${U}01" owner > /dev/null; member "$BA" "${U}02" admin > /dev/null; member "$BA" "${U}03" manager > /dev/null; member "$BA" "${U}04" staff > /dev/null
member "$BB" "${U}06" owner > /dev/null; member "$BB" "${U}11" admin > /dev/null
SA=$(q "insert into public.staff_members (business_id, name) values ('$BA', 'Sam') returning id" | head -1)
SB=$(q "insert into public.staff_members (business_id, name) values ('$BB', 'Sam B') returning id" | head -1)
# one base moment for the whole run, read once (an expression would move on at the hour between statements)
T0="timestamptz '$(q "select date_trunc('hour', now()) + interval '3 days'")'"
for f in zella_locations zella_location_reservations; do apply $f || { bad "needs $f"; loc_done; exit 1; }; done
# an overlap placed before this file by the team (allowed then): must stay
q "insert into public.appointments (business_id, title, staff_id, start_time, end_time) values ('$BA', 'Old 1', '$SA', $T0 + interval '50 hours', $T0 + interval '51 hours')" > /dev/null
as "${U}01" "insert into public.appointments (business_id, title, staff_id, start_time, end_time, metadata) values ('$BA', 'Old 2', '$SA', $T0 + interval '50 hours', $T0 + interval '51 hours', '{\"allow_overlap\":true}')" > /dev/null
[ "$(q "select count(*) from public.appointments where title like 'Old %'")" = 2 ] || bad "fixture: the old override did not save"
OLD2=$(q "select id from public.appointments where title = 'Old 2'")
BEFORE=$(snapshot)
apply $M && ok "applies" || { bad "apply: $(apply_err $M)"; loc_done; exit 1; }
AFTER=$(snapshot)
apply $M && [ "$(snapshot)" = "$AFTER" ] && ok "applies again with no change (safe to run twice)" || bad "second apply: $(apply_err $M)"
rollback $M && [ "$(snapshot)" = "$BEFORE" ] && ok "rollback restores everything exactly (the reservation sync as it was)" || bad "rollback: $(rollback_err $M)"
rollback $M && [ "$(snapshot)" = "$BEFORE" ] && ok "rollback runs twice" || bad "second rollback"
apply $M && [ "$(snapshot)" = "$AFTER" ] && ok "applies again after the rollback, to the same state" || bad "re-apply"
[ "$(q "select count(*) from public.book_anyway_uses where kind = 'existing'")" = 1 ] && ok "the overlap that already existed is recorded once as existing; nothing is cancelled" || bad "existing"
[ -n "$OLD2" ] && [ "$(q "update public.appointments set status = 'confirmed' where id = '$OLD2' returning id" 2>&1 | head -1)" = "$OLD2" ] && ok "and it can still be edited without being refused (the one row, by its id)" || bad "existing edit refused"

book() { as "$1" "insert into public.appointments (business_id, title, staff_id, start_time, end_time, metadata) values ('$2', '$3', '$4', $T0 + interval '$5 hours', $T0 + interval '$5 hours' + interval '1 hour', '$6') returning id"; }
book "${U}01" "$BA" First "$SA" 10 '{}' > /dev/null
# ---- off by default: an attempt is refused like any double booking
[ "$(as "${U}01" "select public.zella_book_anyway_uses('$BA') ->> 'book_anyway'")" = false ] && ok "book anyway starts off for every business" || bad "default"
[ "$(book "${U}01" "$BA" Over "$SA" 10 '{"allow_overlap":true}')" = SLOT_TAKEN ] && ok "while off, the owner's own book anyway attempt is refused: SLOT_TAKEN" || bad "off owner"
[ "$(book "${U}02" "$BA" Over "$SA" 10 '{"allow_overlap":true}')" = SLOT_TAKEN ] && ok "while off, an admin's attempt is refused too" || bad "off admin"
bt=0; for v in '"TRUE"' '"t"' '"yes"' '"on"' '"1"'; do [ "$(book "${U}01" "$BA" Over "$SA" 10 "{\"allow_overlap\":$v}")" = SLOT_TAKEN ] && bt=$((bt + 1)); done
[ "$bt" = 5 ] && ok "while off, other spellings of true (TRUE, t, yes, on, 1) are refused too: SLOT_TAKEN" || bad "off spellings: $bt of 5 refused"
YES=$(book "${U}01" "$BA" Spelled "$SA" 30 '{"allow_overlap":"yes"}')
[ "$(q "select (metadata ? 'allow_overlap') or conflict_note is not null from public.appointments where id = '$YES'")" = f ] \
  && ok "while off, the flag is removed whatever its spelling: the conflict guard runs its check and records no team override" || bad "spelled flag used: $YES"
[ "$(q "select count(*) from public.book_anyway_uses where kind = 'used'")" = 0 ] && ok "nothing is recorded for a refused attempt" || bad "recorded while off"
# ---- only the business owner turns it on (wrong roles, other business, platform)
den=0; for who in 02 03 04 06 11; do [ "$(as "${U}$who" "select public.zella_book_anyway_set('$BA', true, 'We need it')")" = NOT_ALLOWED ] && den=$((den + 1)) || bad "person $who turned it on"; done
[ "$den" = 5 ] && ok "an admin, a manager, staff, and the owner and admin of another business can't turn it on (5 refused)"
[ "$(as "${U}07" "select public.zella_book_anyway_set('$BA', true, 'Platform')" aal2)" = NOT_ALLOWED ] && ok "a Zella Voice platform owner can't either (AA17: the business owner only)" || bad "platform"
[ "$(as "${U}01" "select public.zella_book_anyway_set('$BA', true, '')")" = REASON_REQUIRED ] && ok "turning it on needs a reason" || bad "reason"
[ "$(as "${U}01" "select public.zella_book_anyway_set('$BA', true, 'Double booked clients at the front desk') ->> 'book_anyway'")" = true ] \
  && [ "$(q "select count(*) from public.audit_logs where action = 'booking.book_anyway_on' and business_id = '$BA'")" = 1 ] && ok "the business owner turns it on; audited" || bad "on"
# ---- on: each use recorded
OV=$(book "${U}02" "$BA" Over "$SA" 10 '{"allow_overlap":true}')
[ -n "$(echo "$OV" | grep -E '^[0-9a-f-]{36}$')" ] && ok "while on, an admin books over another appointment" || bad "on use: $OV"
[ "$(q "select used_by || '|' || kind || '|' || (used_at > now() - interval '1 minute') from public.book_anyway_uses where appointment_id = '$OV'")" = "${U}02|used|true" ] \
  && ok "the use is recorded: who, when, which booking" || bad "record"
[ "$(q "select count(*) from public.audit_logs where action = 'booking.book_anyway_used' and entity_id = '$OV'")" = 1 ] && ok "and audited" || bad "use audit"
[ "$(q "select bool_and(overlap_allowed) from public.resource_reservations where appointment_id = '$OV'")" = t ] && ok "its reservation is the one allowed to overlap" || bad "reservation"
[ "$(as "${U}03" "update public.appointments set start_time = start_time + interval '15 minutes', end_time = end_time + interval '15 minutes' where id = '$OV'")" = SLOT_TAKEN ] \
  && ok "moving it later without book anyway is checked again: refused" || bad "move"
[ "$(q "insert into public.appointments (business_id, title, staff_id, start_time, end_time, metadata) values ('$BA', 'Server', '$SA', $T0 + interval '10 hours', $T0 + interval '11 hours', '{\"allow_overlap\":true}')" 2>&1 | grep -o SLOT_TAKEN)" = SLOT_TAKEN ] \
  && ok "a server caller still can't use it (only a person who can edit)" || bad "server"
[ "$(as "${U}01" "select jsonb_array_length(public.zella_book_anyway_uses('$BA') -> 'items')")" = 2 ] && ok "the owner reads the uses" || bad "read uses"
[ "$(as "${U}06" "select public.zella_book_anyway_uses('$BA')")" = NOT_ALLOWED ] && ok "another business can't read them" || bad "cross read"
[ "$(as "${U}08" "select public.zella_book_anyway_uses('$BA')" aal2)" = NOT_ALLOWED ] && ok "a platform admin with businesses.view can't read them either (owners and admins only)" || bad "platform read"
q "update public.appointments set conflict_note = repeat('n', 500) where id = '$OV'" > /dev/null   # the note at its cap
R=$(as "${U}02" "update public.appointments set start_time = start_time + interval '15 minutes', end_time = end_time + interval '15 minutes', metadata = metadata || '{\"allow_overlap\":true}' where id = '$OV' returning id")
[ "$R" = "$OV" ] && [ "$(q "select count(*) from public.book_anyway_uses where appointment_id = '$OV' and kind = 'used'")" = 2 ] \
  && ok "with the note at its 500 character cap, booking over again is still recorded as a new use" || bad "capped note: $R"
q "update public.appointments set status = 'cancelled' where id = '$OV'; update public.appointments set conflict_note = repeat('n', 500) where id = '$OV'" > /dev/null
SA2=$(q "insert into public.staff_members (business_id, name) values ('$BA', 'Second') returning id" | head -1)
# Second is already booked at that time (a confirmed booking), so moving the canceled one onto them is a real overlap
[ -n "$(q "insert into public.appointments (business_id, title, staff_id, start_time, end_time, status) select '$BA', 'Busy', '$SA2', start_time, end_time, 'confirmed' from public.appointments where id = '$OV' returning id" | head -1)" ] || bad "fixture: Second's booking did not save"
R=$(as "${U}02" "update public.appointments set staff_id = '$SA2', metadata = metadata || '{\"allow_overlap\":true}' where id = '$OV' returning id")
[ "$R" = "$OV" ] && [ "$(q "select count(*) from public.book_anyway_uses where appointment_id = '$OV' and kind = 'used'")" = 2 ] \
  && ok "a cancelled booking (capped note, flag set, staff changed) records no use: the guard accepted no override" || bad "cancelled use: $R, $(q "select count(*) from public.book_anyway_uses where appointment_id = '$OV' and kind = 'used'") uses"
# ---- a use counts only where it was made: moved away and back without book anyway is checked again (review of #188)
book "${U}01" "$BA" Base2 "$SA" 20 '{}' > /dev/null
OV2=$(book "${U}02" "$BA" Over3 "$SA" 20 '{"allow_overlap":true}')
[ "$(as "${U}03" "update public.appointments set location_id = location_id where id = '$OV2' returning id")" = "$OV2" ] && ok "a location only update keeps the recorded use" || bad "location only update"
[ "$(as "${U}03" "update public.appointments set start_time = start_time + interval '20 hours', end_time = end_time + interval '20 hours' where id = '$OV2' returning id")" = "$OV2" ] || bad "fixture: move away"
[ "$(as "${U}03" "update public.appointments set start_time = start_time - interval '20 hours', end_time = end_time - interval '20 hours' where id = '$OV2' returning id")" = SLOT_TAKEN ] \
  && ok "moved away and back without book anyway: refused (SLOT_TAKEN)" || bad "stale use reused"
# the same move past the older conflict guard (as an older path would): the reservations' exclusion refuses it too, as
# the old use no longer counts there
R=$(q "begin; alter table public.appointments disable trigger zella_appointment_conflict_guard;
  update public.appointments set start_time = start_time - interval '20 hours', end_time = end_time - interval '20 hours' where id = '$OV2' returning id;
  alter table public.appointments enable trigger zella_appointment_conflict_guard; commit;" 2>&1)
echo "$R" | grep -qE 'SLOT_TAKEN|exclusion constraint|conflicting key' && [ "$(q "select count(*) from public.appointments where id = '$OV2' and start_time = $T0 + interval '40 hours'")" = 1 ] \
  && ok "and below that guard the reservation exclusion refuses it as well: the stale use gives no exemption" || bad "stale exemption: $(echo "$R" | grep -m1 -E 'ERROR|^[0-9a-f-]{36}$')"
[ "$(q "select count(*) || '|' || count(superseded_at) from public.book_anyway_uses where appointment_id = '$OV2'")" = "1|1" ] && ok "the old use is kept, marked superseded" || bad "superseded"
# an owner suspended while turning it on: the check waits for the suspension and refuses (the member row is locked)
as "${U}01" "select public.zella_book_anyway_set('$BA', false, 'Off for the lock test')" > /dev/null
member "$BA" "${U}05" owner > /dev/null
( PGAPPNAME=zsus1 "${P[@]}" -c "begin" -c "update public.business_members set status = 'suspended' where business_id = '$BA' and user_id = '${U}05'" -c "select pg_sleep(2)" -c "commit" > /dev/null 2>&1 ) &
UP=no; for i in $(seq 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zsus1' and query like 'select pg_sleep%'")" = 1 ] && { UP=yes; break; }; sleep 0.1; done
R=$(as "${U}05" "select public.zella_book_anyway_set('$BA', true, 'Turned on while being suspended') ->> 'book_anyway'"); wait
[ "$UP" = yes ] && [ "$R" = NOT_ALLOWED ] && [ "$(q "select count(*) from public.business_book_anyway where business_id = '$BA'")" = 0 ] \
  && ok "an owner suspended at the same moment can't turn it on (NOT_ALLOWED, nothing saved)" || bad "suspension race: $UP $R"
as "${U}01" "select public.zella_book_anyway_set('$BA', true, 'Back on after the lock test')" > /dev/null
# ---- review 6182355085
# only the JSON boolean true is the override; the string "true" is checked like any booking
book "${U}01" "$BA" Base4 "$SA" 90 '{}' > /dev/null
[ "$(book "${U}02" "$BA" Str "$SA" 90 '{"allow_overlap":"true"}')" = SLOT_TAKEN ] && ok "while on, the string \"true\" is not the override (only the JSON boolean): SLOT_TAKEN" || bad "string true accepted"
# a room added to a booked-over booking (its time unchanged) is checked: the use was for the person, not that room
RX=$(q "insert into public.resources (business_id, name, kind, capacity) values ('$BA', 'Room X', 'room', 1) returning id" | head -1)
RY=$(q "insert into public.resources (business_id, name, kind, capacity) values ('$BA', 'Room Y', 'room', 1) returning id" | head -1)
SA3=$(q "insert into public.staff_members (business_id, name) values ('$BA', 'Third') returning id" | head -1)
q "insert into public.appointments (business_id, title, staff_id, resource_ids, start_time, end_time) values ('$BA', 'Room busy', '$SA3', array['$RX']::uuid[], $T0 + interval '90 hours', $T0 + interval '91 hours')" > /dev/null
OV5=$(book "${U}02" "$BA" Over5 "$SA" 90 '{"allow_overlap":true}')
[ "$(as "${U}03" "update public.appointments set resource_ids = array['$RX']::uuid[] where id = '$OV5' returning id")" = SLOT_TAKEN ] \
  && [ "$(q "select count(*) from public.resource_reservations where resource_id = '$RX' and active")" = 1 ] \
  && ok "a room added to a booked-over booking is checked: the taken room is refused (SLOT_TAKEN), never double booked" || bad "room reused the use: $(q "select count(*) from public.resource_reservations where resource_id = '$RX' and active")"
[ "$(as "${U}03" "update public.appointments set resource_ids = array['$RY']::uuid[] where id = '$OV5' returning id")" = "$OV5" ] \
  && [ "$(q "select string_agg(case when staff_id is not null then 'staff' else 'room' end || '=' || overlap_allowed, ',' order by staff_id is null) from public.resource_reservations where appointment_id = '$OV5'")" = "staff=true,room=false" ] \
  && ok "a free room is added; the person keeps the overlap that was booked, the room holds its time alone" || bad "free room: $(q "select string_agg(overlap_allowed::text, ',') from public.resource_reservations where appointment_id = '$OV5'")"
# an override taken when a cancelled booking comes back (time unchanged, note already at its cap) is recorded and holds
SA4=$(q "insert into public.staff_members (business_id, name) values ('$BA', 'Fourth') returning id" | head -1)
OV6=$(book "${U}01" "$BA" Back "$SA4" 95 '{}')
q "update public.appointments set status = 'cancelled' where id = '$OV6'" > /dev/null
book "${U}01" "$BA" Took "$SA4" 95 '{}' > /dev/null
q "update public.appointments set conflict_note = repeat('n', 500) where id = '$OV6'" > /dev/null
R=$(as "${U}02" "update public.appointments set status = 'confirmed', metadata = metadata || '{\"allow_overlap\":true}' where id = '$OV6' returning id")
[ "$R" = "$OV6" ] && [ "$(q "select count(*) from public.book_anyway_uses where appointment_id = '$OV6' and kind = 'used'")" = 1 ] \
  && ok "a cancelled booking brought back over another (note at its cap) is recorded as a use and saved" || bad "comeback override: $R"
# ---- the other business is untouched
book "${U}06" "$BB" First "$SB" 10 '{}' > /dev/null
[ "$(book "${U}06" "$BB" Over "$SB" 10 '{"allow_overlap":true}')" = SLOT_TAKEN ] && ok "Acme turning it on changes nothing for another business: its attempt is refused" || bad "cross effect"
# ---- off again
as "${U}01" "select public.zella_book_anyway_set('$BA', false, 'Back to normal')" > /dev/null
[ "$(book "${U}01" "$BA" Over2 "$SA" 10 '{"allow_overlap":true}')" = SLOT_TAKEN ] && ok "turned off again, attempts are refused at once" || bad "off again"
[ "$(q "select count(*) from pg_class where relname in ('business_book_anyway','book_anyway_uses') and relrowsecurity")" = 2 ] \
  && [ "$(q "select count(*) from (values ('anon'), ('authenticated')) r(r), (values ('public.business_book_anyway'), ('public.book_anyway_uses')) t(t),
              (values ('select'), ('insert'), ('update'), ('delete'), ('truncate'), ('references'), ('trigger')) p(p) where has_table_privilege(r, t, p)")" = 0 ] \
  && ok "row security on both tables, no client grants (none of the 7 table privileges for signed out or signed in users)" || bad "rls or grants"
[ "$(rollback_try $M)" = ROLLBACK_BLOCKED ] && ok "rollback refuses once a person has used it (DB-4)" || bad "rollback not blocked"
loc_done
