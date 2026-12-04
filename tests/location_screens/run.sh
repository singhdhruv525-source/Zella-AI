#!/bin/bash
# The Locations screens' reads (sql/zella_location_screens.sql): open now on the location's clock (AA21), waiting by
# location with unassigned rows counted for main and said so, staff per location with the staff link, calls today
# against the same weekday last week, and the location's history; who may read what (TEN-7, TEN-15).
set -u
. "$(dirname "$0")/../locations/lib.sh"
loc_build ${ZT_DB:-zloc_screens}
M=zella_location_screens
loc_people
BA=$(mkbiz 'Test Acme Salons' 'America/New_York'); BB=$(mkbiz 'Test Other Salon')
member "$BA" "${U}01" owner > /dev/null; member "$BA" "${U}02" admin > /dev/null; member "$BA" "${U}03" manager > /dev/null
MSA=$(member "$BA" "${U}04" staff); member "$BA" "${U}05" viewer > /dev/null; member "$BB" "${U}06" owner > /dev/null
apply_until $M
apply_cycle $M
LNY=$(q "select id from public.locations where business_id = '$BA'")
LCH=$(q "insert into public.locations (business_id, name, status) values ('$BA', 'Chicago', 'active') returning id" | head -1)
LB=$(q "select id from public.locations where business_id = '$BB'")
q "insert into public.business_hours (business_id, weekday, opens, closes) select '$BA', d, '09:00', '17:00' from generate_series(1, 5) d" > /dev/null
as "${U}01" "select public.zella_location_setting_set('$LCH', 'time_zone', '\"America/Chicago\"')" > /dev/null

# ---- open now, on each location's clock (2027-01-04 is a Monday)
oa() { q "select public.zella_location_open_at('$1', '$2'::timestamptz) ->> '$3'"; }
[ "$(oa "$LNY" '2027-01-04 14:30Z' open)/$(oa "$LCH" '2027-01-04 14:30Z' open)" = "true/false" ] && ok "at 9:30 AM New York the main is open; Chicago (8:30 AM there) is closed" || bad "clock"
[ "$(oa "$LCH" '2027-01-04 14:30Z' next_open)" = "2027-01-04T15:00:00+00:00" ] && ok "Chicago's next opening is 9:00 AM Chicago time (15:00 UTC)" || bad "next $(oa "$LCH" '2027-01-04 14:30Z' next_open)"
[ "$(q "select public.zella_location_open_at('$LCH', '2027-01-04 16:00Z') -> 'today_hours' -> 0 ->> 'opens'")" = "09:00" ] && ok "today's hours are given in the location's own time" || bad "today hours"
[ "$(oa "$LNY" '2027-01-09 15:00Z' open)/$(oa "$LNY" '2027-01-09 15:00Z' next_open)" = "false/2027-01-11T14:00:00+00:00" ] && ok "Saturday: closed, next open Monday 9:00 AM New York" || bad "weekend $(oa "$LNY" '2027-01-09 15:00Z' next_open)"
# back to back periods are one opening: closes_at is the end of the continuous run (review of #188)
LSP=$(q "insert into public.locations (business_id, name, status) values ('$BB', 'Split', 'active') returning id" | head -1)
as "${U}06" "select public.zella_location_setting_set('$LSP', 'hours', '[{\"weekday\":2,\"opens\":\"09:00\",\"closes\":\"12:00\"},{\"weekday\":2,\"opens\":\"12:00\",\"closes\":\"17:00\"},{\"weekday\":4,\"opens\":\"09:00\",\"closes\":\"12:00\"}]')" > /dev/null
[ "$(oa "$LSP" '2027-01-05 15:00Z' closes_at)/$(oa "$LSP" '2027-01-05 18:30Z' closes_at)" = "2027-01-05T22:00:00+00:00/2027-01-05T22:00:00+00:00" ] \
  && ok "open 9 to 12 then 12 to 5: at 10 AM and at 1:30 PM it closes at 5 PM" || bad "continuous close $(oa "$LSP" '2027-01-05 15:00Z' closes_at)"
[ "$(oa "$LSP" '2027-01-07 15:00Z' closes_at)" = "2027-01-07T17:00:00+00:00" ] && ok "a lone 9 to 12 period still closes at 12" || bad "lone close $(oa "$LSP" '2027-01-07 15:00Z' closes_at)"
as "${U}01" "select public.zella_location_setting_set('$LCH', 'closures', '[{\"starts_on\":\"2027-01-05\",\"ends_on\":\"2027-01-05\",\"label\":\"Inventory\"}]')" > /dev/null
[ "$(oa "$LCH" '2027-01-05 18:00Z' reason)/$(oa "$LCH" '2027-01-05 18:00Z' label)/$(oa "$LNY" '2027-01-05 18:00Z' open)" = "closed_day/Inventory/true" ] \
  && ok "the branch's own closed day closes only the branch" || bad "own closed day"
q "insert into public.business_closures (business_id, starts_on, ends_on, label, opens, closes) values ('$BA', '2027-01-06', '2027-01-06', 'Short day', '09:00', '12:00')" > /dev/null
[ "$(oa "$LCH" '2027-01-06 16:00Z' open)/$(oa "$LCH" '2027-01-06 19:00Z' open)" = "true/false" ] && ok "a business short day (9 to 12) applies at every location on its own clock" || bad "short day"
as "${U}01" "select public.zella_location_setting_set('$LNY', 'closures', '[{\"starts_on\":\"2027-01-06\",\"ends_on\":\"2027-01-06\",\"label\":\"Stocktake\"}]')" > /dev/null
[ "$(oa "$LNY" '2027-01-06 15:00Z' open)/$(oa "$LNY" '2027-01-06 15:00Z' label)" = "false/Stocktake" ] && ok "a location's own whole closed day wins over a business short day" || bad "own day over short day: $(oa "$LNY" '2027-01-06 15:00Z' open)"
as "${U}01" "select public.zella_location_setting_reset('$LNY', 'closures')" > /dev/null
q "insert into public.business_closures (business_id, starts_on, ends_on, label, opens, closes) values ('$BA', '2027-01-12', '2027-01-12', 'Late start', '12:00', '17:00')" > /dev/null
[ "$(oa "$LNY" '2027-01-11 23:00Z' next_open)" = "2027-01-12T17:00:00+00:00" ] && ok "the next opening uses a coming short day's own hours (noon, not 9:00)" || bad "next open short day: $(oa "$LNY" '2027-01-11 23:00Z' next_open)"
q "update public.locations set status = 'paused', paused_at = now(), pause_reason = 'Repairs' where id = '$LCH'" > /dev/null
[ "$(oa "$LCH" '2027-01-04 18:00Z' reason)" = paused ] && ok "a paused location is closed now" || bad "paused"
q "update public.locations set status = 'active', paused_at = null, pause_reason = null where id = '$LCH'" > /dev/null
# the fall-back night (New York, 7 Nov 2027): 01:30 happens twice; the next opening is the first 01:30 (EDT, 05:30 UTC),
# the moment the status check already reads as open, today and from the day before
LFB=$(q "insert into public.locations (business_id, name, status) values ('$BA', 'Night owl', 'active') returning id" | head -1)
q "insert into public.location_settings (business_id, location_id, setting_key, value) values ('$BA', '$LFB', 'hours', '[{\"weekday\":0,\"opens\":\"01:30\",\"closes\":\"03:00\"}]')" > /dev/null
[ "$(oa "$LFB" '2027-11-07 04:45Z' next_open)/$(oa "$LFB" '2027-11-07 03:00Z' next_open)/$(oa "$LFB" '2027-11-07 05:30Z' open)" = "2027-11-07T05:30:00+00:00/2027-11-07T05:30:00+00:00/true" ] \
  && ok "on the fall-back night the next opening is the first 01:30 (EDT), today and from the evening before" || bad "repeated hour: $(oa "$LFB" '2027-11-07 04:45Z' next_open)/$(oa "$LFB" '2027-11-07 03:00Z' next_open)"
# hours of 01:30 to 01:40 and the clock at 01:45 EDT: the same day's second 01:30 (EST, 06:30 UTC) is the next opening
q "update public.location_settings set value = '[{\"weekday\":0,\"opens\":\"01:30\",\"closes\":\"01:40\"}]' where location_id = '$LFB' and setting_key = 'hours'" > /dev/null
[ "$(oa "$LFB" '2027-11-07 05:45Z' open)/$(oa "$LFB" '2027-11-07 05:45Z' next_open)/$(oa "$LFB" '2027-11-07 06:30Z' open)" = "false/2027-11-07T06:30:00+00:00/true" ] \
  && ok "at 01:45 EDT, closed, and the next opening is the second 01:30 that same night (EST)" || bad "second occurrence today: $(oa "$LFB" '2027-11-07 05:45Z' next_open)"
# hours of 00:30 to 01:30: closed at 01:45 EDT (05:45 UTC); at 06:00 UTC the clock falls back to 01:00 EST, inside the
# hours again, so that moment is the next opening (not next Sunday); the same for a business short day of those hours
q "update public.location_settings set value = '[{\"weekday\":0,\"opens\":\"00:30\",\"closes\":\"01:30\"}]' where location_id = '$LFB' and setting_key = 'hours'" > /dev/null
[ "$(oa "$LFB" '2027-11-07 05:45Z' open)/$(oa "$LFB" '2027-11-07 05:45Z' next_open)/$(oa "$LFB" '2027-11-07 06:00Z' open)" = "false/2027-11-07T06:00:00+00:00/true" ] \
  && ok "hours the fall back returns into: the next opening is the fall-back moment itself" || bad "fall back into hours: $(oa "$LFB" '2027-11-07 05:45Z' next_open)"
q "insert into public.business_closures (business_id, starts_on, ends_on, label, opens, closes) values ('$BA', '2027-11-07', '2027-11-07', 'Short night', '00:30', '01:30')" > /dev/null
[ "$(oa "$LFB" '2027-11-07 05:45Z' next_open)/$(oa "$LFB" '2027-11-07 06:00Z' open)" = "2027-11-07T06:00:00+00:00/true" ] \
  && ok "and the same for a short day of those hours" || bad "fall back into a short day: $(oa "$LFB" '2027-11-07 05:45Z' next_open)"
q "delete from public.business_closures where business_id = '$BA' and label = 'Short night'" > /dev/null
# review 6182355085: the spring-forward gap (New York, 14 Mar 2027, 02:00 EST to 03:00 EDT at 07:00 UTC)
q "update public.location_settings set value = '[{\"weekday\":0,\"opens\":\"02:30\",\"closes\":\"02:45\"}]' where location_id = '$LFB' and setting_key = 'hours'" > /dev/null
[ "$(oa "$LFB" '2027-03-14 06:00Z' next_open)" = "2027-03-21T06:30:00+00:00" ] && ok "hours the clock skips (02:30 to 02:45) never open that night: the next opening is the next Sunday" || bad "skipped period: $(oa "$LFB" '2027-03-14 06:00Z' next_open)"
q "update public.location_settings set value = '[{\"weekday\":0,\"opens\":\"02:30\",\"closes\":\"04:00\"}]' where location_id = '$LFB' and setting_key = 'hours'" > /dev/null
[ "$(oa "$LFB" '2027-03-14 06:00Z' next_open)/$(oa "$LFB" '2027-03-14 07:00Z' open)" = "2027-03-14T07:00:00+00:00/true" ] \
  && ok "hours the clock jumps into (02:30 to 04:00): the next opening is the jump itself, 03:00 EDT" || bad "jump into period: $(oa "$LFB" '2027-03-14 06:00Z' next_open)"
q "update public.location_settings set value = '[{\"weekday\":0,\"opens\":\"01:00\",\"closes\":\"02:30\"}]' where location_id = '$LFB' and setting_key = 'hours'" > /dev/null
[ "$(oa "$LFB" '2027-03-14 06:30Z' closes_at)/$(oa "$LFB" '2027-03-14 07:00Z' open)" = "2027-03-14T07:00:00+00:00/false" ] \
  && ok "a closing time the clock skips (02:30): it closes at the jump, 03:00 EDT, when it is closed" || bad "skipped close: $(oa "$LFB" '2027-03-14 06:30Z' closes_at)"
# the fall-back night (7 Nov 2027): open 00:30 to 01:30, at 01:00 EDT it closes at the first 01:30 (EDT), not the second
q "update public.location_settings set value = '[{\"weekday\":0,\"opens\":\"00:30\",\"closes\":\"01:30\"}]' where location_id = '$LFB' and setting_key = 'hours'" > /dev/null
[ "$(oa "$LFB" '2027-11-07 05:00Z' closes_at)/$(oa "$LFB" '2027-11-07 05:30Z' open)" = "2027-11-07T05:30:00+00:00/false" ] \
  && ok "a closing time the clock repeats (01:30): it closes at the first one, 01:30 EDT" || bad "repeated close: $(oa "$LFB" '2027-11-07 05:00Z' closes_at)"
# Lord Howe Island falls back 30 minutes (4 Apr 2027, 02:00 to 01:30): 01:40 happens at 14:40 and 15:10 UTC
q "insert into public.location_settings (business_id, location_id, setting_key, value) values ('$BA', '$LFB', 'time_zone', '\"Australia/Lord_Howe\"')
   on conflict (location_id, setting_key) do update set value = excluded.value;
   update public.location_settings set value = '[{\"weekday\":0,\"opens\":\"01:40\",\"closes\":\"02:00\"}]' where location_id = '$LFB' and setting_key = 'hours'" > /dev/null
[ "$(oa "$LFB" '2027-04-03 14:00Z' next_open)/$(oa "$LFB" '2027-04-03 15:05Z' next_open)" = "2027-04-03T14:40:00+00:00/2027-04-03T15:10:00+00:00" ] \
  && ok "a 30 minute fall back (Lord Howe): the first 01:40 is the next opening, and after it the second one" || bad "lord howe: $(oa "$LFB" '2027-04-03 14:00Z' next_open)/$(oa "$LFB" '2027-04-03 15:05Z' next_open)"
q "delete from public.location_settings where location_id = '$LFB'; delete from public.locations where id = '$LFB'" > /dev/null
# no weekly hours set and closed today only: the next opening is local midnight tomorrow (open all day then)
q "insert into public.location_settings (business_id, location_id, setting_key, value) values ('$BB', '$LB', 'closures', '[{\"starts_on\":\"2027-02-01\",\"ends_on\":\"2027-02-01\",\"label\":\"Moving day\"}]')" > /dev/null
[ "$(oa "$LB" '2027-02-01 15:00Z' reason)/$(oa "$LB" '2027-02-01 15:00Z' next_open)/$(oa "$LB" '2027-02-02 05:00Z' reason)" = "closed_day/2027-02-02T05:00:00+00:00/no_hours_set" ] \
  && ok "no weekly hours and closed today: next open is tomorrow's local midnight, when the status check reads it open" || bad "no hours next: $(oa "$LB" '2027-02-01 15:00Z' next_open)"
q "delete from public.location_settings where location_id = '$LB'" > /dev/null

# ---- waiting by location; rows with no location count for main, and it says so
q "insert into public.callbacks (business_id, location_id, due_at) values ('$BA', '$LCH', now() - interval '5 minutes'), ('$BA', '$LCH', now() - interval '2 hours'),
   ('$BA', '$LCH', now() + interval '1 day')" > /dev/null
q "insert into public.calls (business_id, direction, from_number, needs_human, escalated_at, location_id) values ('$BA', 'inbound', '+15555550123', true, now() - interval '1 hour', '$LCH')" > /dev/null
q "alter table public.callbacks disable trigger zella_location_fill; insert into public.callbacks (business_id, due_at) values ('$BA', now() - interval '1 minute'); alter table public.callbacks enable trigger zella_location_fill" > /dev/null
w() { as "${U}01" "select public.zella_location_card('$1') -> 'waiting' ->> '$2'"; }
[ "$(w "$LCH" callbacks_due)/$(w "$LCH" calls_need_person)/$(w "$LCH" overdue)" = "2/1/2" ] && ok "Chicago waiting: 2 callbacks due, 1 call needs a person, 2 overdue (the later callback isn't due)" || bad "waiting $(w "$LCH" callbacks_due)/$(w "$LCH" calls_need_person)/$(w "$LCH" overdue)"
[ "$(w "$LNY" callbacks_due)/$(w "$LNY" unassigned_counted_as_main)/$(w "$LNY" backfill_pending)" = "1/1/true" ] && ok "a callback with no location counts for main, and the result says so until the batch fill" || bad "unassigned"
[ "$(w "$LCH" unassigned_counted_as_main)" = 0 ] && ok "and never for another location" || bad "unassigned elsewhere"

# ---- staff per location, with the new link
S1=$(q "insert into public.staff_members (business_id, name, working_hours) values ('$BA', 'Sam', '{\"1\":[[\"09:00\",\"17:00\"]]}') returning id" | head -1)
S2=$(q "insert into public.staff_members (business_id, name) values ('$BA', 'Alex') returning id" | head -1)
SB=$(q "insert into public.staff_members (business_id, name) values ('$BB', 'Bo') returning id" | head -1)
[ "$(as "${U}03" "select public.zella_staff_locations_set('$S1', array['$LCH']::uuid[])")" = NOT_ALLOWED ] && ok "a manager can't link staff to locations" || bad "manager link"
[ "$(as "${U}06" "select public.zella_staff_locations_set('$S1', array['$LCH']::uuid[])")" = NOT_ALLOWED ] && ok "another business's owner can't" || bad "cross link"
[ "$(as "${U}01" "select public.zella_staff_locations_set('$S1', array['$LB']::uuid[])")" = LOCATION_NOT_IN_BUSINESS ] && ok "staff can't be linked to another business's location (TEN-5)" || bad "cross location"
# a staff link saved while a close is running waits for it (the business lock a close takes), then is refused: no link
# points at a closed location
TMPD=$(mktemp -d)
( PGAPPNAME=zst1 "${P[@]}" -c "begin" -c "select 1 from public.businesses where id = '$BA' for update" \
    -c "update public.locations set status = 'closed', closed_at = now(), close_reason = 'fixture' where id = '$LCH'" -c "select pg_sleep(3)" -c "commit" > /dev/null 2>&1 ) &
UP=no; for i in $(seq 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zst1' and query like 'select pg_sleep%'")" = 1 ] && { UP=yes; break; }; sleep 0.1; done
( PGAPPNAME=zst2 "${P[@]}" -c "begin" -c "select set_config('request.jwt.claims', json_build_object('sub','${U}02','role','authenticated','aal','aal1')::text, true)" -c "set local role authenticated" \
    -c "select public.zella_staff_locations_set('$S2', array['$LCH']::uuid[]) ->> 'changed'" -c "commit" > "$TMPD/s2" 2>&1 ) &
WAITED=no; for i in $(seq 25); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zst2' and wait_event_type = 'Lock'")" = 1 ] && { WAITED=yes; break; }; sleep 0.1; done
wait
[ "$UP/$WAITED" = yes/yes ] && grep -q LOCATION_NOT_IN_BUSINESS "$TMPD/s2" && [ "$(q "select count(*) from public.staff_locations where staff_id = '$S2'")" = 0 ] \
  && ok "a staff link saved while the location is closing waits for the close, then is refused (LOCATION_NOT_IN_BUSINESS)" || bad "staff link during close: $UP/$WAITED $(head -3 "$TMPD/s2")"
rm -rf "$TMPD"; q "update public.locations set status = 'active', closed_at = null, close_reason = null where id = '$LCH'" > /dev/null
as "${U}02" "select public.zella_staff_locations_set('$S1', array['$LCH']::uuid[])" > /dev/null
# review 6182355085: a missing location is refused, never read as "every location"; the saved link stays
[ "$(as "${U}02" "select public.zella_staff_locations_set('$S1', array[null]::uuid[])")/$(as "${U}02" "select public.zella_staff_locations_set('$S1', array['$LCH', null]::uuid[])")" = "BAD_INPUT/BAD_INPUT" ] \
  && [ "$(q "select string_agg(location_id::text, ',') from public.staff_locations where staff_id = '$S1'")" = "$LCH" ] \
  && ok "a list of only missing locations, or one with a missing location, is refused (BAD_INPUT); the saved link stays" || bad "null staff link: $(q "select count(*) from public.staff_locations where staff_id = '$S1'")"
# owner decision (4 Dec 2026): a staff link save names the links it was made against; changed since: STALE, nothing changes
[ "$(as "${U}02" "select public.zella_staff_locations_set('$S1', '{}'::uuid[], null, '{}'::uuid[])")/$(q "select string_agg(location_id::text, ',') from public.staff_locations where staff_id = '$S1'")" = "STALE/$LCH" ] \
  && ok "a staff link saved against an outdated view (expected all, now one location) is refused (STALE); the link stays" || bad "staff stale"
[ "$(as "${U}02" "select public.zella_staff_locations_set('$S1', array['$LCH']::uuid[], null, '{}'::uuid[]) ->> 'changed'")" = false ] && ok "saving the same links is still no change" || bad "staff no change"
as "${U}02" "select public.zella_member_locations_set('$MSA', array['$LCH']::uuid[])" > /dev/null
st() { as "${U}01" "select public.zella_location_card('$1') -> 'staff' ->> '$2'"; }
[ "$(st "$LCH" staff)/$(st "$LCH" bookable)/$(st "$LCH" staff_only_here)/$(st "$LCH" members_only_here)" = "2/1/1/1" ] \
  && ok "Chicago: 2 staff (Sam, linked here, and Alex, everywhere), 1 bookable, 1 staff and 1 member work only here" || bad "staff ch $(st "$LCH" staff)/$(st "$LCH" bookable)/$(st "$LCH" staff_only_here)/$(st "$LCH" members_only_here)"
[ "$(st "$LNY" staff)/$(st "$LNY" staff_only_here)" = "1/0" ] && ok "main: only Alex, who works everywhere" || bad "staff ny"
[ "$(q "select count(*) from public.audit_logs where action = 'location.staff_links_changed'")" = 1 ] && ok "linking is audited" || bad "link audit"

# ---- calls today vs the same weekday last week
# kept inside Chicago's day whenever the suite runs (just after midnight there too); one call a minute before Chicago's
# midnight belongs to yesterday and must not count (the day starts at local midnight, whatever the session's clock)
CHI="(date_trunc('day', now() at time zone 'America/Chicago') at time zone 'America/Chicago')"
# last week's calls are worked out on Chicago's clock first (a week back, a minute or two earlier, never before that
# day's midnight), then turned into UTC: the same steps as the card's window, so they stay inside it across a clock change
# the window's two ends first (local times that exist, turned into instants), then the fixture a minute or two before the
# end in UTC: never a local time the spring-forward gap skips
WK() { echo "greatest(((($1 at time zone 'America/Chicago') - interval '7 days') at time zone 'America/Chicago') - interval '$2 minutes', (($1 at time zone 'America/Chicago')::date - 7)::timestamp at time zone 'America/Chicago')"; }
q "set timezone = 'UTC'; insert into public.calls (business_id, direction, location_id, created_at) values ('$BA', 'inbound', '$LCH', greatest(now() - interval '1 minute', $CHI)),
   ('$BA', 'inbound', '$LCH', $(WK 'now()' 1)),
   ('$BA', 'inbound', '$LCH', $(WK 'now()' 2)),
   ('$BA', 'inbound', '$LCH', $CHI - interval '1 minute')" > /dev/null
# the same steps at fixed moments: just after midnight, and the weeks of both 2027 clock changes (window as the card has it)
[ "$(q "select count(*) from (values (timestamptz '2027-03-21 00:00:30-05'), (timestamptz '2027-03-21 03:00:30-05'), (timestamptz '2027-03-14 03:00:30-05'), (timestamptz '2027-03-14 00:00:30-06'),
       (timestamptz '2027-11-14 00:00:30-06'), (timestamptz '2027-11-07 01:30:00-06'), (timestamptz '2027-06-02 12:00:00-05')) t(at),
       lateral (select $(WK 't.at' 1) f1, $(WK 't.at' 2) f2,
                       ((t.at at time zone 'America/Chicago')::date - 7)::timestamp at time zone 'America/Chicago' w0,
                       ((t.at at time zone 'America/Chicago') - interval '7 days') at time zone 'America/Chicago' w1) x
     where x.f1 >= x.w0 and x.f1 < x.w1 and x.f2 >= x.w0 and x.f2 < x.w1")" = 7 ] \
  && ok "last week's fixtures land inside the card's window just after midnight and across both clock changes (7 of 7)" || bad "fixture window"
c() { as "${U}01" "select public.zella_location_card('$LCH') -> 'calls_today' ->> '$1'"; }
[ "$(c today)/$(c same_day_last_week)/$(c time_zone)" = "2/2/America/Chicago" ] && ok "calls today in Chicago's day (2, with the escalated one) against 2 on the same weekday last week, up to the same time" || bad "calls $(c today)/$(c same_day_last_week)"

# ---- who sees what (TEN-7)
[ "$(as "${U}04" "select (public.zella_location_card('$LCH') ->> 'waiting') is null and (public.zella_location_card('$LCH') ->> 'open_now') is not null")" = t ] \
  && ok "staff see open now only, no counts of work" || bad "staff card"
[ "$(as "${U}04" "select public.zella_location_card('$LNY')")" = NOT_ALLOWED ] && ok "staff limited to Chicago can't read main's card" || bad "limited card"
[ "$(as "${U}06" "select public.zella_location_card('$LCH')")" = NOT_ALLOWED ] && ok "another business can't read the card" || bad "cross card"
[ "$(as "${U}06" "select public.zella_location_cards('$BA')")" = NOT_ALLOWED ] && ok "nor the list" || bad "cross cards"
[ "$(as "${U}08" "select public.zella_location_cards('$BA') ->> 'total'" aal2)" = 2 ] && ok "a platform admin with businesses.view reads the list" || bad "platform cards"
[ "$(as "${U}01" "select public.zella_location_cards('$BA', 0)")" = BAD_INPUT ] && ok "page size is bounded (SCL-1)" || bad "limit"

# ---- history
H=$(as "${U}01" "select public.zella_location_history('$LCH', 2)")
echo "$H" | grep -q '"action": "location.setting_changed"' && ok "the history lists the location's changes (who, when, what)" || bad "history $H"
NB=$(as "${U}01" "select public.zella_location_history('$LCH', 1) ->> 'next_before'")
[ -n "$NB" ] && [ "$(as "${U}01" "select jsonb_array_length(public.zella_location_history('$LCH', 10, '$NB') -> 'items')")" -ge 1 ] && ok "and pages back in time" || bad "history paging"
# three rows at the same moment: paging one at a time with the cursor reaches every row once
q "insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data, created_at)
   select '$BA', '${U}01', 'location.test_tie', 'location', '$LCH', '{}'::jsonb, '2026-06-01 12:00Z' from generate_series(1, 3)" > /dev/null
ALL=$(as "${U}01" "select jsonb_array_length(public.zella_location_history('$LCH', 100) -> 'items')")
n=0; cur="null, null"
for i in $(seq 1 60); do
  pg=$(as "${U}01" "select public.zella_location_history('$LCH', 1, $cur)")
  [ "$(echo "$pg" | python3 -c 'import sys,json; print(len(json.load(sys.stdin)["items"]))')" = 1 ] || break
  n=$((n + 1))
  cur=$(echo "$pg" | python3 -c 'import sys,json; d=json.load(sys.stdin); print("%s::timestamptz, %s::uuid" % ("'"'"'" + d["next_before"] + "'"'"'", "'"'"'" + d["next_before_id"] + "'"'"'"))')
done
[ "$n" = "$ALL" ] && ok "paging one row at a time reaches all $ALL rows, three of them at the same moment" || bad "history ties: $n of $ALL"
[ "$(as "${U}03" "select public.zella_location_history('$LCH')")" = NOT_ALLOWED ] && ok "a manager can't read the history (owners and admins)" || bad "manager history"
[ "$(as "${U}06" "select public.zella_location_history('$LCH')")" = NOT_ALLOWED ] && ok "another business can't" || bad "cross history"
[ "$(as "${U}08" "select jsonb_array_length(public.zella_location_history('$LCH') -> 'items') > 0" aal2)" = t ] && ok "a platform admin reads it with businesses.view" || bad "platform history"
[ "$(rollback_try $M)" = ROLLBACK_BLOCKED ] && ok "rollback refuses once staff are linked (DB-4)" || bad "rollback not blocked"
q "create table public.location_email_intents (x integer)" > /dev/null
[ "$(rollback_try $M)" = ROLLBACK_ORDER ] && ok "rollback refuses (ROLLBACK_ORDER) while the emails file's staff link triggers are installed" || bad "emails order: $(rollback_err $M)"
q "drop table public.location_email_intents" > /dev/null
loc_done
