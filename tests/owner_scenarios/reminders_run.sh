#!/usr/bin/env bash
# The owner's three booking notes, end to end in the database (DB-9, DB-10, COM-3, COM-15, TEN-7):
#   note 1  one business never has two appointments at the same time for the same staff member or resource (one slot,
#           booked once, two concurrent attempts included: the second gets slot_taken); two different staff members
#           of one business at the same time is allowed
#   note 2  two businesses booking at the same moment both succeed, and each one's automations act on its own booking
#           only: its own reminders, none missing, none duplicated, nothing crossing to the other business
#   note 3  businesses in different time zones (New York, Los Angeles) get their reminders in their own local time,
#           inside 07:00-21:00 and moved earlier when needed, across a daylight saving week
# Runs on the production state (tests/lib/build_live.sh, which holds sql/zella_customer_timezone.sql,
# sql/zella_reminder_times.sql, sql/zella_usage_month.sql and sql/zella_contact_window.sql) plus the pending migrations
# up to sql/zella_business_clock.sql. Isolated server only, never production (QA-1);
# fake data only (SEC-4). Visits are in 2038 (2027's calendar and daylight saving days) so they stay ahead of the
# server's clock for years. Nothing here sends a message or makes a call (NN-3): reminders are only planned.
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZTEST_DB:-zella_owner_notes}
export ZLIVE_BUSINESSES=1   # a business written as live gets its fallback number first, as a real one (tests/lib/live_businesses.sql)
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "${ZPG_HOST:-/var/lib/postgresql/zella-sec}" "${ZPG_PORT:-55433}" "$DB" || exit 1   # its own database: never another server's, never the shared template
# the base is production now plus the pending files up to and including sql/zella_business_clock.sql in the deploy
# order (tests/lib/pending_until.sh up to the file after it; deploy queue repair, 15 Dec 2026): the other files this
# suite once applied itself are in production since
"$REPO/tests/lib/build_live.sh" $DB || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1" 2>&1 | sed -E 's/^ERROR: +([A-Za-z_:]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\|SQL statement\)' | head -1; }
fails=0; passes=0
ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
t() { local got; got=$(q "$2"); [ "$got" = "$3" ] && ok "$1" || bad "$1: got [$got] want [$3]"; }
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT

# the files it needs are applied (sql/MANIFEST), so production now is what it checks and nothing is applied
"${P[@]}" -f "$REPO/tests/owner_scenarios/fixture.sql" > /dev/null 2>&1 || { bad "fixture"; echo "$passes passed, $fails failed"; exit 1; }

# business n: 1 = New York, 2 = Los Angeles; staff <n><s>: s 1 = Kim, 2 = Lee; chair n
B=e1000000-0000-0000-0000-00000000000; S=e2000000-0000-0000-0000-0000000000; R=e3000000-0000-0000-0000-00000000000
TZS=(x America/New_York America/Los_Angeles); NY=America/New_York; LA=America/Los_Angeles
UUID='^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
isid() { [[ "$1" =~ $UUID ]]; }

# caller_sql <business>: a new caller (customer) with the next fake number; cust: that caller, in the same session
caller_sql() { echo "insert into public.customers (business_id, first_name, phone) values ('${B}$1', 'Caller', '+1555555' || lpad(nextval('owner_test.phone')::text, 4, '0'))"; }
cust() { echo "(select id from public.customers where business_id = '${B}$1' and phone = '+1555555' || lpad(currval('owner_test.phone')::text, 4, '0'))"; }
# book_sql <business> <staff digit> <local start>: a new caller books through the booking function every path uses
# (the AI's tool, the CRM, links)
book_sql() { echo "$(caller_sql $1); select public.zella_book_appointment('${B}$1', $(cust $1), 'Cut', timestamp '$3' at time zone '${TZS[$1]}', 60, '${S}$1$2')"; }
book() { q "$(book_sql "$@")"; }
# insert_sql <business> <staff digit> <local start> [chair]: a direct write to the table, as the CRM's calendar does
insert_sql() { echo "$(caller_sql $1); insert into public.appointments (business_id, customer_id, title, start_time, end_time, status, booking_state, staff_id, resource_ids)
  values ('${B}$1', $(cust $1), 'Cut', timestamp '$3' at time zone '${TZS[$1]}', (timestamp '$3' at time zone '${TZS[$1]}') + interval '1 hour', 'scheduled', 'confirmed', '${S}$1$2',
          $([ -n "${4:-}" ] && echo "'{${R}$1}'" || echo null)) returning id"; }
ins() { q "$(insert_sql "$@")"; }
# held <business> <local start> [staff digit]: appointments holding that start time
held() { q "select count(*) from public.appointments where business_id = '${B}$1' and start_time = timestamp '$2' at time zone '${TZS[$1]}'
  and public.zella_appointment_holds_time(status, booking_state, hold_expires_at) $([ -n "${3:-}" ] && echo "and staff_id = '${S}$1$3'")"; }
# opened <label>: waits (up to 10 s) until the session named <label> has done its write and sits in pg_sleep inside its
# still open transaction; fails if it never gets there (its write failed, or it never started)
opened() { local i; for i in $(seq 100); do
  [ "$(q "select count(*) from pg_stat_activity where application_name = '$1' and wait_event = 'PgSleep'")" = 1 ] && return 0; sleep 0.1; done; return 1; }
# race <label> <sql A> <sql B>: A opens a transaction, does its write and keeps it open 2 s; B starts only once A's write
# is done and still uncommitted. Prints "<A's answer>|<B's answer>|<B's seconds>" ("not_open|..." when A never got there)
race() {
  PGAPPNAME=$1 "${P[@]}" -c "begin; $2; select pg_sleep(2); commit;" > "$TMP/$1.a" 2>&1 &
  opened "$1" || { wait; echo "not_open|$(norm "$TMP/$1.a")|0"; return; }
  local t0 t1; t0=$(date +%s%N)
  "${P[@]}" -c "$3" > "$TMP/$1.b" 2>&1; t1=$(date +%s%N); wait
  echo "$(norm "$TMP/$1.a")|$(norm "$TMP/$1.b")|$(( (t1 - t0) / 100000000 ))"; }   # tenths of a second
# both <label> <sql A> <sql B>: started at the same instant, no head start
both() {
  "${P[@]}" -c "$2" > "$TMP/$1.a" 2>&1 & "${P[@]}" -c "$3" > "$TMP/$1.b" 2>&1 & wait
  echo "$(norm "$TMP/$1.a")|$(norm "$TMP/$1.b")"; }
norm() { sed -E 's/^ERROR: +([A-Za-z_:]+).*/\1/' "$1" | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\|SQL statement\|INSERT\)' | grep -v '^$' | grep -v '^COMMIT$' | head -1 | sed -E "s/$UUID/id/; s/^[0-9a-f-]{36}$/id/"; }
# pending <appointment id> <zone>: its waiting reminders, "hours@local time", earliest first ("-" when none)
pending() { q "select coalesce(string_agg(rtrim(to_char(hours_before, 'FM990.99'), '.') || '@' || to_char(due_at at time zone '$2', 'YYYY-MM-DD HH24:MI'), ',' order by due_at), '-')
  from public.appointment_reminders where appointment_id = '$1' and kind = 'reminder' and status = 'pending'"; }
appt_at() { q "select id from public.appointments where business_id = '${B}$1' and start_time = timestamp '$2' at time zone '${TZS[$1]}' and staff_id = '${S}$1$3'
  and public.zella_appointment_holds_time(status, booking_state, hold_expires_at)"; }

# ================= note 1: the same staff member or resource is never booked twice at one time (DB-9)
a=$(book 1 1 '2038-01-12 10:00'); isid "$a" && ok "note 1: Kim's 10:00 at the New York salon is booked" || bad "note 1: first booking: [$a]"
t "note 1: the same stylist (Kim) at the same 10:00 again is refused with slot_taken: one person can't be in two appointments at once" "$(book_sql 1 1 '2038-01-12 10:00')" SLOT_TAKEN
t "note 1: Kim at 10:30, overlapping her 10:00-11:00, is refused with slot_taken too" "$(book_sql 1 1 '2038-01-12 10:30')" SLOT_TAKEN
t "note 1: the CRM's direct calendar write for Kim at 10:00 is refused by the database with slot_taken as well (not only the booking function)" "$(insert_sql 1 1 '2038-01-12 10:00')" SLOT_TAKEN
l=$(book 1 2 '2038-01-12 10:00'); isid "$l" && ok "note 1: a different stylist (Lee) of the same business at the same 10:00 is booked: two staff members in parallel is allowed, it is not a double booking" || bad "note 1: Lee 10:00: [$l]"
[ "$(held 1 '2038-01-12 10:00')/$(held 1 '2038-01-12 10:00' 1)/$(held 1 '2038-01-12 10:00' 2)" = 2/1/1 ] \
  && ok "note 1: the business holds exactly 2 appointments at 10:00, one for Kim and one for Lee" || bad "note 1: 10:00 holds $(held 1 '2038-01-12 10:00')/$(held 1 '2038-01-12 10:00' 1)/$(held 1 '2038-01-12 10:00' 2)"
# concurrency: the second writer waits for the first and is then refused
r=$(race s1 "$(book_sql 1 1 '2038-01-12 13:00')" "$(book_sql 1 1 '2038-01-12 13:00')")
[ "${r%|*}" = "id|SLOT_TAKEN" ] && [ "${r##*|}" -ge 8 ] && [ "$(held 1 '2038-01-12 13:00' 1)" = 1 ] \
  && ok "note 1: two concurrent bookings of Kim at 13:00: the first is kept, the second waits for it ($(( ${r##*|} / 10 )).$(( ${r##*|} % 10 )) s) and gets slot_taken; 1 appointment" || bad "note 1: concurrent same stylist: [$r] held $(held 1 '2038-01-12 13:00' 1)"
r=$(race s2 "$(insert_sql 1 1 '2038-01-12 15:00')" "$(book_sql 1 1 '2038-01-12 15:00')")
[ "${r%|*}" = "id|SLOT_TAKEN" ] && [ "$(held 1 '2038-01-12 15:00' 1)" = 1 ] \
  && ok "note 1: concurrent, two paths (CRM calendar write, then the booking function) for Kim at 15:00: one kept, the second gets slot_taken" || bad "note 1: concurrent two paths: [$r] held $(held 1 '2038-01-12 15:00' 1)"
okr=0; out=""
for h in 16 17 18 19 20; do
  r=$(both r$h "$(book_sql 1 1 "2038-01-12 $h:00")" "$(book_sql 1 1 "2038-01-12 $h:00")")
  case "$r" in "id|SLOT_TAKEN"|"SLOT_TAKEN|id") [ "$(held 1 "2038-01-12 $h:00" 1)" = 1 ] && okr=$((okr + 1)) || out="$out $h:00 held $(held 1 "2038-01-12 $h:00" 1);";; *) out="$out $h:00 [$r];";; esac
done
[ $okr = 5 ] && ok "note 1: 5 rounds of two bookings of Kim started at the same instant: every round exactly 1 appointment, the other gets slot_taken" || bad "note 1: simultaneous rounds $okr/5:$out"
r=$(race s3 "$(book_sql 1 1 '2038-01-12 21:00')" "$(book_sql 1 2 '2038-01-12 21:00')")
[ "${r%|*}" = "id|id" ] && [ "$(held 1 '2038-01-12 21:00')" = 2 ] \
  && ok "note 1: concurrent bookings of Kim and Lee at 21:00 (different staff): both kept, 2 appointments" || bad "note 1: concurrent different staff: [$r] held $(held 1 '2038-01-12 21:00')"
# a resource: the one chair takes one booking at a time, whoever the stylist is
c=$(ins 1 1 '2038-01-13 10:00' chair); isid "$c" && ok "note 1: Kim books Chair 1 at 10:00 on 13 January" || bad "note 1: chair booking: [$c]"
t "note 1: Lee booking the same Chair 1 at the same 10:00 is refused with slot_taken: the same resource is never booked twice" "$(insert_sql 1 2 '2038-01-13 10:00' chair)" SLOT_TAKEN
l=$(ins 1 2 '2038-01-13 10:00'); isid "$l" && ok "note 1: Lee at 10:00 without the chair is booked (a different staff member, no shared resource)" || bad "note 1: Lee without chair: [$l]"
r=$(race s4 "$(insert_sql 1 1 '2038-01-13 13:00' chair)" "$(insert_sql 1 2 '2038-01-13 13:00' chair)")
[ "${r%|*}" = "id|SLOT_TAKEN" ] && [ "$(q "select count(*) from public.appointments where business_id = '${B}1' and '${R}1' = any (resource_ids) and start_time = timestamp '2038-01-13 13:00' at time zone '$NY'")" = 1 ] \
  && ok "note 1: two concurrent bookings of Chair 1 at 13:00 by Kim and Lee: one kept, the second gets slot_taken" || bad "note 1: concurrent chair: [$r]"
t "note 1: no stylist and no chair of the New York salon holds two overlapping appointments anywhere in this run" \
  "select count(*) from public.appointments a join public.appointments b on a.business_id = b.business_id and a.id < b.id
    and a.start_time < b.end_time and b.start_time < a.end_time
    and public.zella_appointment_holds_time(a.status, a.booking_state, a.hold_expires_at) and public.zella_appointment_holds_time(b.status, b.booking_state, b.hold_expires_at)
    and (a.staff_id = b.staff_id or a.resource_ids && b.resource_ids) where a.business_id = '${B}1'" 0

# ================= note 2: two businesses at the same moment, each one's automations on its own booking only
# the same instant: 14 January 2038 18:00 UTC = 13:00 in New York, 10:00 in Los Angeles
# Los Angeles starts only once New York's booking is written and its transaction is still open (opened)
r=$(PGAPPNAME=n2 "${P[@]}" -c "begin; $(book_sql 1 1 '2038-01-14 13:00'); select pg_sleep(2); commit;" > "$TMP/n2.a" 2>&1 &
    rd=no; opened n2 && rd=yes
    t0=$(date +%s%N); "${P[@]}" -c "$(book_sql 2 1 '2038-01-14 10:00')" > "$TMP/n2.b" 2>&1; t1=$(date +%s%N)
    vis=$(q "select count(*) from public.appointments where business_id = '${B}1' and start_time = timestamptz '2038-01-14 18:00Z'")
    wait; echo "$(norm "$TMP/n2.a")|$(norm "$TMP/n2.b")|$(( (t1 - t0) / 100000000 ))|$vis|$rd")
IFS='|' read -r ra rb rt rv rd <<< "$r"
[ "$rd" = yes ] && [ "$ra|$rb" = "id|id" ] && [ "$rt" -lt 8 ] && [ "$rv" = 0 ] \
  && ok "note 2: New York (13:00) and Los Angeles (10:00) book the same instant, 18:00 UTC, concurrently: both succeed, and LA didn't wait for New York's open booking (0.$rt s)" \
  || bad "note 2: same instant: NY open before LA started: $rd, NY [$ra] LA [$rb] LA took ${rt}/10 s, NY visible early: $rv"
N2NY=$(appt_at 1 '2038-01-14 13:00' 1); N2LA=$(appt_at 2 '2038-01-14 10:00' 1)
t "note 2: the two appointments are at the same instant, one per business" \
  "select count(*) || '/' || count(distinct business_id) || '/' || count(distinct start_time) from public.appointments where id in ('$N2NY', '$N2LA')" "2/2/1"
[ "$(pending "$N2NY" $NY)" = "24@2038-01-13 13:00,2@2038-01-14 11:00" ] && ok "note 2: New York's booking has its own 2 reminders, 24 h and 2 h before (13:00 the day before, 11:00 New York time)" || bad "note 2: NY reminders: $(pending "$N2NY" $NY)"
[ "$(pending "$N2LA" $LA)" = "24@2038-01-13 10:00,2@2038-01-14 08:00" ] && ok "note 2: Los Angeles's booking has its own 2 reminders (10:00 the day before, 8:00 Los Angeles time)" || bad "note 2: LA reminders: $(pending "$N2LA" $LA)"
t "note 2: nothing missing, nothing duplicated: 2 waiting reminders per appointment, 2 different times each, 4 in all" \
  "select string_agg(n || '/' || d, ',' order by b) from (select a.business_id b, count(r.id) n, count(distinct r.hours_before) d from public.appointments a
     left join public.appointment_reminders r on r.appointment_id = a.id and r.kind = 'reminder' and r.status = 'pending' where a.id in ('$N2NY', '$N2LA') group by a.business_id) x" "2/2,2/2"
t "note 2: nothing crosses: every reminder, follow-up task and confirmation code carries its own appointment's business and customer" \
  "select (select count(*) from public.appointment_reminders r join public.appointments a on a.id = r.appointment_id where r.business_id <> a.business_id or r.customer_id is distinct from a.customer_id)
        + (select count(*) from public.followup_tasks f join public.appointments a on a.id = f.appointment_id where f.business_id <> a.business_id or f.customer_id is distinct from a.customer_id)
        + (select count(*) from public.appointment_confirmation_codes c join public.appointments a on a.id = c.appointment_id where c.business_id <> a.business_id)" 0
t "note 2: each booking got exactly one booking follow-up task and one confirmation code, in its own business" \
  "select string_agg((select count(*) from public.followup_tasks f where f.appointment_id = a.id and f.kind = 'booking_follow_up' and f.business_id = a.business_id)
     || '/' || (select count(*) from public.appointment_confirmation_codes c where c.appointment_id = a.id and c.business_id = a.business_id), ',') from public.appointments a where a.id in ('$N2NY', '$N2LA')" "1/1,1/1"
t "note 2: each follow-up states its own business's local time for the same instant (New York 1:00 PM, Los Angeles 10:00 AM)" \
  "select string_agg(f.vars ->> 'when', ' | ' order by f.business_id) from public.followup_tasks f where f.appointment_id in ('$N2NY', '$N2LA') and f.kind = 'booking_follow_up'" "Thu Jan 14 at 1:00 PM | Thu Jan 14 at 10:00 AM"
LAIDS="select string_agg(id || '@' || due_at || '@' || status, ',' order by id) from public.appointment_reminders where business_id = '${B}2'"
before=$(q "$LAIDS")
if "${P[@]}" -c "select public.zella_resync_reminders('${B}1')" > "$TMP/resync" 2>&1; then
  [ "$(q "$LAIDS")" = "$before" ] && ok "note 2: re-planning New York's reminders leaves every Los Angeles reminder untouched" || bad "note 2: NY resync touched LA"
else bad "note 2: re-planning New York's reminders failed: $(norm "$TMP/resync")"; fi
q "update public.appointments set status = 'cancelled' where id = '$N2NY'" > /dev/null
[ "$(pending "$N2NY" $NY)" = - ] && [ "$(pending "$N2LA" $LA)" = "24@2038-01-13 10:00,2@2038-01-14 08:00" ] && [ "$(q "$LAIDS")" = "$before" ] \
  && ok "note 2: New York cancels: its own reminders are withdrawn; Los Angeles's 2 reminders at the same instant still wait, unchanged" || bad "note 2: cancel: NY $(pending "$N2NY" $NY) LA $(pending "$N2LA" $LA)"
t "note 2: and New York's cancellation left Los Angeles's follow-up task waiting" "select status from public.followup_tasks where appointment_id = '$N2LA' and kind = 'booking_follow_up'" pending

# ================= note 3: each business's reminders in its own local time (DB-10, COM-3, COM-15)
# 10:00 local in both, on the same date (19 January 2038, standard time)
book 1 1 '2038-01-19 10:00' > /dev/null; book 2 1 '2038-01-19 10:00' > /dev/null
N3NY=$(appt_at 1 '2038-01-19 10:00' 1); N3LA=$(appt_at 2 '2038-01-19 10:00' 1)
[ "$(pending "$N3NY" $NY)" = "24@2038-01-18 10:00,2@2038-01-19 08:00" ] && ok "note 3: New York, 10:00 local on 19 Jan: reminders at 10:00 the day before and 8:00, New York time" || bad "note 3: NY 10:00: $(pending "$N3NY" $NY)"
[ "$(pending "$N3LA" $LA)" = "24@2038-01-18 10:00,2@2038-01-19 08:00" ] && ok "note 3: Los Angeles, 10:00 local on 19 Jan: reminders at 10:00 the day before and 8:00, Los Angeles time" || bad "note 3: LA 10:00: $(pending "$N3LA" $LA)"
t "note 3: the same local times are different instants: each Los Angeles reminder is 3 hours after New York's (UTC 15:00/13:00 vs 18:00/16:00)" \
  "select string_agg(to_char(l.due_at - n.due_at, 'HH24:MI'), ',' order by n.due_at) from public.appointment_reminders n join public.appointment_reminders l on l.hours_before = n.hours_before
    where n.appointment_id = '$N3NY' and l.appointment_id = '$N3LA' and n.status = 'pending' and l.status = 'pending'" "03:00,03:00"
# the same instant, 21 January 15:00 UTC = 10:00 in New York, 7:00 in Los Angeles
book 1 1 '2038-01-21 10:00' > /dev/null; book 2 1 '2038-01-21 07:00' > /dev/null
I3NY=$(appt_at 1 '2038-01-21 10:00' 1); I3LA=$(appt_at 2 '2038-01-21 07:00' 1)
t "note 3: two bookings at the same instant (21 Jan 15:00 UTC)" "select count(distinct start_time) || '/' || to_char(min(start_time) at time zone 'UTC', 'HH24:MI') from public.appointments where id in ('$I3NY', '$I3LA')" "1/15:00"
[ "$(pending "$I3NY" $NY)" = "24@2038-01-20 10:00,2@2038-01-21 08:00" ] && ok "note 3: same instant, New York (10:00 local): reminders at 10:00 the day before and 8:00 local" || bad "note 3: same instant NY: $(pending "$I3NY" $NY)"
[ "$(pending "$I3LA" $LA)" = "24@2038-01-20 07:00,2@2038-01-20 20:00" ] && ok "note 3: same instant, Los Angeles (7:00 local): 7:00 the day before, and the 2 h reminder (5:00 local) moved earlier to 20:00 the evening before" || bad "note 3: same instant LA: $(pending "$I3LA" $LA)"
# a daylight saving week: clocks spring forward on Sunday 14 March 2038 (2:00 local in each zone, 3 hours apart in UTC)
for d in 13 14 15; do book 1 1 "2038-03-$d 10:00" > /dev/null; book 2 1 "2038-03-$d 10:00" > /dev/null; done
book 1 2 '2038-03-14 08:00' > /dev/null; book 2 2 '2038-03-14 08:00' > /dev/null
for n in 1 2; do z=${TZS[$n]}; c=$([ $n = 1 ] && echo "New York" || echo "Los Angeles")
  got=""; for d in 13 14 15; do got="$got $(pending "$(appt_at $n "2038-03-$d 10:00" 1)" $z)"; done
  [ "$got" = " 24@2038-03-12 10:00,2@2038-03-13 08:00 24@2038-03-13 10:00,2@2038-03-14 08:00 24@2038-03-14 10:00,2@2038-03-15 08:00" ] \
    && ok "note 3: $c, daylight saving week (Sat 13, Sun 14 = spring forward, Mon 15 March), 10:00 local each day: reminders at 10:00 the day before and 8:00, local, every day" || bad "note 3: $c DST week:$got"
  t "note 3: $c, the spring-forward Sunday: '1 day before' keeps the clock time, so it is 23 real hours before (the Monday one is 24)" \
    "select string_agg(extract(epoch from a.start_time - r.due_at)::int / 3600 || 'h', ',' order by a.start_time) from public.appointments a join public.appointment_reminders r on r.appointment_id = a.id and r.status = 'pending' and r.hours_before = 24
      where a.id in ('$(appt_at $n '2038-03-14 10:00' 1)', '$(appt_at $n '2038-03-15 10:00' 1)')" "23h,24h"
  [ "$(pending "$(appt_at $n '2038-03-14 08:00' 2)" $z)" = "24@2038-03-13 08:00,2@2038-03-13 20:00" ] \
    && ok "note 3: $c, 8:00 on the spring-forward Sunday: the 2 h reminder (6:00 local) is moved earlier to 20:00 the evening before" || bad "note 3: $c DST 8:00: $(pending "$(appt_at $n '2038-03-14 08:00' 2)" $z)"
done
t "note 3: the spring-forward Sunday, 10:00 local: New York's 8:00 reminder is 12:00 UTC (EDT), Los Angeles's is 15:00 UTC (PDT)" \
  "select string_agg(to_char(r.due_at at time zone 'UTC', 'HH24:MI'), ',' order by r.business_id) from public.appointment_reminders r
    where r.appointment_id in ('$(appt_at 1 '2038-03-14 10:00' 1)', '$(appt_at 2 '2038-03-14 10:00' 1)') and r.hours_before = 2 and r.status = 'pending'" "12:00,15:00"
# fall back (7 November 2038): 10:00 local in both
book 1 1 '2038-11-07 10:00' > /dev/null; book 2 1 '2038-11-07 10:00' > /dev/null
for n in 1 2; do z=${TZS[$n]}; c=$([ $n = 1 ] && echo "New York" || echo "Los Angeles"); id=$(appt_at $n '2038-11-07 10:00' 1)
  [ "$(pending "$id" $z)" = "24@2038-11-06 10:00,2@2038-11-07 08:00" ] \
    && [ "$(q "select extract(epoch from a.start_time - r.due_at)::int / 3600 from public.appointments a join public.appointment_reminders r on r.appointment_id = a.id and r.hours_before = 24 and r.status = 'pending' where a.id = '$id'")" = 25 ] \
    && ok "note 3: $c, fall back (7 Nov), 10:00 local: 10:00 the day before (25 real hours) and 8:00, local" || bad "note 3: $c fall back: $(pending "$id" $z)"
done
t "note 3: every waiting reminder of both businesses is between 07:00 and 21:00 in its business's own time zone, and before its visit" \
  "select count(*) || '/' || count(*) filter (where (r.due_at at time zone b.timezone)::time not between '07:00' and '21:00' or r.due_at >= a.start_time)
     from public.appointment_reminders r join public.appointments a on a.id = r.appointment_id join public.businesses b on b.id = r.business_id
    where r.status = 'pending' and r.kind = 'reminder' and r.business_id in ('${B}1', '${B}2')" \
  "$(q "select count(*) from public.appointment_reminders where status = 'pending' and kind = 'reminder' and business_id in ('${B}1', '${B}2')")/0"
t "note 3: never two waiting reminders for one appointment at the same time" \
  "select count(*) from (select appointment_id, due_at from public.appointment_reminders where status = 'pending' and business_id in ('${B}1', '${B}2') group by 1, 2 having count(*) > 1) x" 0

t "notes 1-3: every booking this test made is a real, confirmed booking (none held as a request, which would hold no time and plan no reminders)" \
  "select count(*) from public.appointments where business_id in ('${B}1', '${B}2') and status <> 'cancelled' and booking_state is distinct from 'confirmed'" 0

echo "$passes passed, $fails failed"
[ $fails -eq 0 ]
