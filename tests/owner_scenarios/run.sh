#!/bin/bash
# The owner's three notes (2 Dec 2026), checked on an isolated copy with every locations file applied:
#   note 1: the same business never gets two appointments at the same time for the same person, chair, room or table;
#           different staff or different tables at the same time are normal (DB-9, REQ-APT-ISO-07, AA17)
#   note 2: two businesses booking at the same moment both succeed, and each one's queued work is its own (TEN-1, TEN-13)
#   note 3: businesses in different time zones get their work in their own time zone (DB-10, REQ-LOC-07)
set -u
. "$(dirname "$0")/../locations/lib.sh"
loc_build ${ZT_DB:-zloc_owner}
loc_people
for f in "${LOC_FILES[@]}"; do   # every locations file, in order (tests/locations/lib.sh)
  apply $f || { bad "needs $f: $(apply_err $f)"; loc_done; exit 1; }
done
BA=$(mkbiz 'Test Acme Salons' 'America/New_York'); BB=$(mkbiz 'Test Sunset Salon' 'America/Los_Angeles'); BR=$(mkbiz 'Test Bistro' 'America/New_York')
industry "$BA" beauty-salon; industry "$BB" beauty-salon; industry "$BR" restaurant
member "$BA" "${U}01" owner > /dev/null; member "$BB" "${U}06" owner > /dev/null
SAM=$(q "insert into public.staff_members (business_id, name) values ('$BA', 'Sam') returning id" | head -1)
ALEX=$(q "insert into public.staff_members (business_id, name) values ('$BA', 'Alex') returning id" | head -1)
BSAM=$(q "insert into public.staff_members (business_id, name) values ('$BB', 'Sam at Sunset') returning id" | head -1)
CHAIR=$(q "insert into public.resources (business_id, name, kind, capacity) values ('$BA', 'Chair 1', 'chair', 1) returning id" | head -1)
ROOM=$(q "insert into public.resources (business_id, name, kind, capacity) values ('$BA', 'Color room', 'room', 1) returning id" | head -1)
T1=$(q "insert into public.restaurant_tables (business_id, name, max_party) values ('$BR', 'Table 1', 4) returning id" | head -1)
T2=$(q "insert into public.restaurant_tables (business_id, name, max_party) values ('$BR', 'Table 2', 4) returning id" | head -1)
T3=$(q "insert into public.restaurant_tables (business_id, name, max_party) values ('$BR', 'Table 3', 4) returning id" | head -1)
q "insert into public.table_combinations (business_id, table_ids, min_party, max_party) values ('$BR', array['$T2','$T3']::uuid[], 5, 8)" > /dev/null
CA=$(q "insert into public.customers (business_id, first_name, phone) values ('$BA', 'Ann', '+15555550111') returning id" | head -1)
CB=$(q "insert into public.customers (business_id, first_name, phone) values ('$BB', 'Bo', '+15555550112') returning id" | head -1)
# one base date for the whole run, read once, so two sessions across midnight still mean the same day
DAY="timestamptz '$(q "select date_trunc('day', now())")'"
TEN="$DAY + interval '3 days 10 hours'"; SEVEN="$DAY + interval '3 days 19 hours'"
code() { sed -E 's/^(psql:[^E]*)?ERROR: +([A-Z][A-Z_]+).*/\2/' | grep -m1 -E '^([A-Z_]+|[0-9a-f-]{36}|\{.*\})$'; }
appt() { # business, extra columns, extra values, start, as person (optional)
  local sql="insert into public.appointments (business_id, title, start_time, end_time $2) values ('$1', 'Visit', $4, $4 + interval '1 hour' $3) returning id"
  if [ -n "${5:-}" ]; then as "$5" "$sql"; else q "$sql" 2>&1 | code; fi
}
isid() { echo "$1" | grep -qE '^[0-9a-f-]{36}$'; }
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
  RACE_SEEN=$(q "select coalesce(string_agg(application_name || ':' || coalesce(wait_event_type, '-') || ':' || left(query, 40), '; '), 'none') from pg_stat_activity where datname = current_database() and application_name like 'zrace%'")
  wait
}
TMPD=$(mktemp -d)

# ---------------------------------------------------------------- note 1
A=$(appt "$BA" ", staff_id" ", '$SAM'" "$TEN")
isid "$A" || bad "fixture booking: $A"
[ "$(appt "$BA" ", staff_id" ", '$SAM'" "$TEN")" = SLOT_TAKEN ] && ok "note 1: Sam at 10:00 twice in Acme -> REFUSED (SLOT_TAKEN): the same staff member can't have two appointments at once" || bad "note 1 same staff"
B=$(appt "$BA" ", staff_id" ", '$ALEX'" "$TEN")
isid "$B" && ok "note 1: Sam and Alex both at 10:00 in Acme -> BOTH BOOKED: two different staff members at the same time are normal (DB-9)" || bad "note 1 two staff: $B"
appt "$BA" ", resource_ids" ", array['$CHAIR']::uuid[]" "$TEN" > /dev/null
[ "$(appt "$BA" ", resource_ids" ", array['$CHAIR']::uuid[]" "$TEN + interval '30 minutes'")" = SLOT_TAKEN ] && ok "note 1: Chair 1 at 10:00 and again at 10:30 -> REFUSED (SLOT_TAKEN): one chair, one client at a time" || bad "note 1 chair"
appt "$BA" ", resource_ids" ", array['$ROOM']::uuid[]" "$TEN" > /dev/null
[ "$(appt "$BA" ", resource_ids" ", array['$ROOM']::uuid[]" "$TEN")" = SLOT_TAKEN ] && ok "note 1: the color room at 10:00 twice -> REFUSED (SLOT_TAKEN)" || bad "note 1 room"
race "insert into public.appointments (business_id, title, staff_id, start_time, end_time) values ('$BA', 'Race 1', '$ALEX', $TEN + interval '5 hours', $TEN + interval '6 hours')" \
     "insert into public.appointments (business_id, title, staff_id, start_time, end_time) values ('$BA', 'Race 2', '$ALEX', $TEN + interval '5 hours', $TEN + interval '6 hours')"
[ "$RACE_OVERLAP" = yes ] && [ "$(q "select count(*) from public.appointments where title like 'Race %'")" = 1 ] && grep -q SLOT_TAKEN "$TMPD/r2" \
  && ok "note 1: two bookings of Alex at 3:00 PM sent at the same moment -> EXACTLY ONE BOOKED, the other SLOT_TAKEN" || bad "note 1 race staff: $(cat "$TMPD/r2")"
[ "$(appt "$BA" ", staff_id, metadata" ", '$SAM', '{\"allow_overlap\":true}'" "$TEN" "${U}01")" = SLOT_TAKEN ] \
  && ok "note 1: the owner tries \"book anyway\" for Sam at 10:00 while it is off -> REFUSED (SLOT_TAKEN, AA17)" || bad "note 1 book anyway off"
# restaurant tables (own guard, zella_tables_free)
[ "$(q "select public.zella_table_mode('$BR')")" = t ] || bad "fixture: the bistro is not in table mode"
R1=$(appt "$BR" ", party_size, table_ids" ", 2, array['$T1']::uuid[]" "$SEVEN"); R2=$(appt "$BR" ", party_size, table_ids" ", 2, array['$T2']::uuid[]" "$SEVEN")
isid "$R1" && isid "$R2" && ok "note 1: Table 1 and Table 2 both at 7:00 PM in the bistro -> BOTH BOOKED: different tables at the same time are normal" || bad "note 1 two tables: $R1 $R2"
[ "$(appt "$BR" ", party_size, table_ids" ", 2, array['$T1']::uuid[]" "$SEVEN + interval '30 minutes'")" = SLOT_TAKEN ] && ok "note 1: Table 1 again at 7:30 PM (overlapping) -> REFUSED (SLOT_TAKEN)" || bad "note 1 same table"
[ "$(appt "$BR" ", party_size, table_ids" ", 6, array['$T2','$T3']::uuid[]" "$SEVEN + interval '30 minutes'")" = SLOT_TAKEN ] \
  && ok "note 1: Tables 2 and 3 joined for 6 people at 7:30 PM, while Table 2 is booked -> REFUSED (SLOT_TAKEN)" || bad "note 1 combination"
race "insert into public.appointments (business_id, title, party_size, table_ids, start_time, end_time) values ('$BR', 'Table race 1', 2, array['$T3']::uuid[], $SEVEN + interval '2 hours', $SEVEN + interval '3 hours')" \
     "insert into public.appointments (business_id, title, party_size, table_ids, start_time, end_time) values ('$BR', 'Table race 2', 2, array['$T3']::uuid[], $SEVEN + interval '2 hours', $SEVEN + interval '3 hours')"
[ "$RACE_OVERLAP" = yes ] && [ "$(q "select count(*) from public.appointments where title like 'Table race %'")" = 1 ] && grep -q SLOT_TAKEN "$TMPD/r2" \
  && ok "note 1: two bookings of Table 3 at 9:00 PM sent at the same moment -> EXACTLY ONE BOOKED, the other SLOT_TAKEN" || bad "note 1 table race: $(q "select count(*) from public.appointments where title like 'Table race %'") booked; $(cat "$TMPD/r2")"

# ---------------------------------------------------------------- note 2
race "insert into public.appointments (business_id, customer_id, title, staff_id, start_time, end_time) values ('$BA', '$CA', 'Same moment A', '$SAM', $TEN + interval '24 hours', $TEN + interval '25 hours')" \
     "insert into public.appointments (business_id, customer_id, title, staff_id, start_time, end_time) values ('$BB', '$CB', 'Same moment B', '$BSAM', $TEN + interval '24 hours', $TEN + interval '25 hours')" nowait
XA=$(q "select id from public.appointments where title = 'Same moment A'"); XB=$(q "select id from public.appointments where title = 'Same moment B'")
[ "$RACE_OVERLAP" = yes ] && isid "$XA" && isid "$XB" && [ "$(q "select count(distinct start_time) from public.appointments where id in ('$XA','$XB')")" = 1 ] && ok "note 2: Acme and Sunset book 10:00 at the same moment -> BOTH BOOKED (different businesses never conflict)" || bad "note 2 both: overlap $RACE_OVERLAP ($RACE_SEEN); $(cat "$TMPD/r2")"
# every row any table holds that names one of the two bookings or customers belongs to that booking's business
WORK=$(q "select string_agg(table_name, ' ') from (select c.table_name from information_schema.columns c join information_schema.tables t on t.table_schema = c.table_schema and t.table_name = c.table_name
          where c.table_schema = 'public' and c.column_name = 'business_id' and t.table_type = 'BASE TABLE' and c.table_name not in ('appointments','customers','audit_logs')) x")
own=0; crossed=0; tabs=""; unread=""
for t in $WORK; do
  r=$(q "select count(*) filter (where (business_id = '$BA' and (to_jsonb(x)::text like '%$XA%' or to_jsonb(x)::text like '%$CA%')) or (business_id = '$BB' and (to_jsonb(x)::text like '%$XB%' or to_jsonb(x)::text like '%$CB%'))),
                count(*) filter (where (business_id <> '$BA' and (to_jsonb(x)::text like '%$XA%' or to_jsonb(x)::text like '%$CA%')) or (business_id <> '$BB' and (to_jsonb(x)::text like '%$XB%' or to_jsonb(x)::text like '%$CB%')))
           from public.$t x" 2>&1) || { unread="$unread $t: $(echo "$r" | grep -m1 ERROR)"; continue; }
  o=${r%%|*}; c=${r#*|}; own=$((own + o)); crossed=$((crossed + c)); [ "$o" != 0 ] && tabs="$tabs $t"
done
[ -z "$unread" ] && [ "$own" -gt 0 ] && [ "$crossed" = 0 ] && ok "note 2: the $own queued and linked rows the two bookings created ($(echo $tabs | tr ' ' ',')) each belong to their own business; 0 crossed or shared" \
  || bad "note 2 work: $own own, $crossed crossed ($tabs); tables not checked:${unread:- none}"
[ "$(q "select count(*) from public.followup_tasks where appointment_id = '$XA' and business_id = '$BA'")" -gt 0 ] && [ "$(q "select count(*) from public.followup_tasks where appointment_id = '$XB' and business_id = '$BB'")" -gt 0 ] \
  && [ "$(q "select count(*) from public.followup_tasks where appointment_id in ('$XA','$XB') and business_id <> case when appointment_id = '$XA' then '$BA'::uuid else '$BB'::uuid end")" = 0 ] \
  && ok "note 2: each booking queued its own work (followup_tasks) under its own business, and none under the other" || bad "note 2 queued work"
[ "$(q "select count(*) from public.resource_reservations where appointment_id in ('$XA','$XB') and business_id = case when appointment_id = '$XA' then '$BA'::uuid else '$BB'::uuid end")" = 2 ] \
  && ok "note 2: each booking holds only its own business's staff member" || bad "note 2 reservations"

# ---------------------------------------------------------------- note 3
[ "$(q "select public.zella_appointment_time_zone('$XA')")/$(q "select public.zella_appointment_time_zone('$XB')")" = "America/New_York/America/Los_Angeles" ] \
  && ok "note 3: the time zone lookup (zella_appointment_time_zone) gives Acme's booking New York and Sunset's Los Angeles" || bad "note 3"
rm -rf "$TMPD"
loc_done
