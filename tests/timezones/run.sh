#!/usr/bin/env bash
# Reminder times chosen by each business, kept inside 07:00-21:00 in the recipient's local time, across US time zones
# and daylight-saving changes (owner decisions 1 Dec 2026; DB-10, COM-3, COM-15, ARC-5, ARC-6):
#   sql/zella_customer_timezone.sql  customers.timezone (optional), zella_recipient_timezone()
#   sql/zella_reminder_times.sql     zella_reminder_plan(), the business > industry > platform precedence, the database
#                                    check on reminder times, re-planning on time zone changes, the claim-time check
# Isolated server only (tests/lib/build_live.sh); never production (QA-1). Fake data only (SEC-4).
#   tests/timezones/run.sh            apply, roll back, apply again, then every behavior check
#   BEFORE=1 tests/timezones/run.sh   the behavior checks without the apply and rollback parts (both files are in
#                                     production since 9 Dec 2026, so on the today base they now pass)
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
# #729 (tenant review of 85e6b8d6): this suite runs twice, on today's production (the full sql/MANIFEST, base "today")
# and on production just before #678 (--until zella_message_caller_match, base "before"), the state it was written for.
# Both files are applied (sql/MANIFEST, 9 Dec 2026), so (deploy queue repair, 15 Dec 2026):
#   before  applies, rolls back and applies them again on the state they were written for, and the T4 recalculation of
#           reminders already waiting when they are applied (both need a database without them)
#   today   checks production holds them and refuses a re-run it wasn't written for, then runs every behavior check on
#           production as it was up to sql/zella_business_clock.sql (tests/lib/state_before.sh: sql/MANIFEST up to
#           it, rebuilt), the state they now live in. sql/zella_business_clock.sql was rebased onto production and refuses on "before"
if [ -z "${ZBASE:-}" ]; then
  zrc=0; for zb in today before; do echo "== base: $zb"; ZBASE=$zb bash "$0" "$@" || zrc=1; done; exit $zrc
fi
UNTIL=(); [ "$ZBASE" = before ] && UNTIL=(--until zella_message_caller_match)
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZTEST_DB:-zella_tz}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "${ZPG_HOST:-/var/lib/postgresql/zella-sec}" "${ZPG_PORT:-55433}" "$DB" || exit 1   # its own database: never another server's, never the shared template
"$REPO/tests/lib/build_live.sh" $DB "${UNTIL[@]}" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1" 2>&1 | sed -E 's/^ERROR: +([A-Za-z_:]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\|SQL statement\)' | head -1; }
fails=0; passes=0
ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
t() { local got; got=$(q "$2"); [ "$got" = "$3" ] && ok "$1" || bad "$1: got [$got] want [$3]"; }

C="$REPO/sql/zella_customer_timezone.sql"; CRB="$REPO/sql/rollback/zella_customer_timezone_rollback.sql"
R="$REPO/sql/zella_reminder_times.sql"; RRB="$REPO/sql/rollback/zella_reminder_times_rollback.sql"
FNS="select string_agg(p.proname || '=' || md5(pg_get_functiondef(p.oid)), ',' order by p.proname) from pg_proc p
  where p.pronamespace = 'public'::regnamespace and p.proname in ('zella_replace_reminders', 'zella_resync_reminders', 'zella_claim_reminders', 'zella_reminder_settings_trg')"
NEW="select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('zella_recipient_timezone', 'zella_customer_timezone_trg',
  'zella_reminder_window', 'zella_reminder_plan', 'zella_reminder_offsets', 'zella_reminder_offsets_valid', 'zella_schedule_reminders', 'zella_replan_reminders',
  'zella_reminder_hours_trg', 'zella_reminder_timezone_trg')"
COL="select count(*) from information_schema.columns where table_schema = 'public' and table_name = 'customers' and column_name = 'timezone'"
TRG="select count(*) from pg_trigger where not tgisinternal and tgname in ('zella_customer_timezone_check', 'zella_reminder_hours_check',
  'zella_customer_timezone_replan', 'zella_business_timezone_replan')"
state() { echo "$(q "$NEW")/$(q "$COL")/$(q "$TRG")"; }
run() { "${P[@]}" -f "$1" > /dev/null 2>&1; }

if [ "${BEFORE:-}" != 1 ] && [ "$ZBASE" = today ]; then
  # production holds both files; a re-run of the reminder file refuses (VERSION_MISMATCH: later applied files changed
  # zella_claim_reminders since) and changes nothing (DB-3); the customer time zone file runs again unchanged (DB-2)
  live=$(q "$FNS")
  [ "$(state)" = 10/1/4 ] && ok "production holds both migrations (10 functions, 1 column, 4 triggers)" || bad "production state: $(state)"
  [[ "$("${P[@]}" -f "$R" 2>&1)" == *"VERSION_MISMATCH: public.zella_claim_reminders(integer,text)"* ]] && [ "$(state)" = 10/1/4 ] && [ "$(q "$FNS")" = "$live" ] \
    && ok "a re-run of the reminder migration on production refuses (VERSION_MISMATCH), changing nothing" || bad "re-run on production: $(state)"
  run "$C" && [ "$(state)" = 10/1/4 ] && [ "$(q "$FNS")" = "$live" ] && ok "the customer time zone migration runs again on production, unchanged (DB-2)" || bad "customer time zone re-run: $(state)"
fi
if [ "${BEFORE:-}" != 1 ] && [ "$ZBASE" = before ]; then
  before=$(q "$FNS")
  [ "$(state)" = 0/0/0 ] || bad "a clean database to start with: $(state)"
  run "$C" && run "$R" && [ "$(state)" = 10/1/4 ] && ok "both migrations apply (10 functions, 1 column, 4 triggers)" \
    || { bad "apply: $("${P[@]}" -f "$C" 2>&1 | grep -m1 ERROR) $("${P[@]}" -f "$R" 2>&1 | grep -m1 ERROR) state $(state)"; echo "$passes passed, $fails failed"; exit 1; }
  after=$(q "$FNS")
  run "$C" && run "$R" && [ "$(state)" = 10/1/4 ] && [ "$(q "$FNS")" = "$after" ] && ok "both apply a second time, unchanged (DB-2)" || bad "second apply"
  ! run "$CRB" && [ "$(state)" = 10/1/4 ] && ok "the customer time zone rollback refuses while the reminder migration is applied (DEPENDENT_FIRST)" || bad "rollback order: $(state)"
  run "$RRB" && run "$CRB" && [ "$(state)" = 0/0/0 ] && [ "$(q "$FNS")" = "$before" ] \
    && ok "rollbacks restore the three replaced functions exactly (md5) and remove everything added (DB-4)" || bad "rollback: $(state) $(q "$FNS")"
  run "$RRB" && run "$CRB" && [ "$(state)" = 0/0/0 ] && ok "rollbacks run twice" || bad "second rollback"
  # a replaced function that drifted: the migration refuses and changes nothing (DB-3)
  "${P[@]}" -c "create or replace function public.zella_resync_reminders(p_business_id uuid) returns integer language sql as 'select 0'" > /dev/null
  run "$C"
  ! run "$R" && [ "$(q "$NEW")" = 2 ] && ok "a drifted zella_resync_reminders stops the reminder migration (VERSION_MISMATCH), nothing changed" || bad "drift not refused: $(q "$NEW")"
  run "$CRB"; "$REPO/tests/lib/build_live.sh" $DB "${UNTIL[@]}" || exit 1
  run "$C" && run "$R" && [ "$(state)" = 10/1/4 ] && [ "$(q "$FNS")" = "$after" ] && ok "applies again after the rollback" || bad "re-apply"
  # the customer time zone rollback keeps the column (and its values) once one is stored
  "${P[@]}" -f "$REPO/tests/timezones/fixture.sql" > /dev/null || { bad "fixture"; exit 1; }
  q "update public.customers set timezone = 'America/Chicago' where id = 'f2000000-0000-0000-0000-000000000001'" > /dev/null
  run "$RRB" && run "$CRB" && [ "$(q "$COL")" = 1 ] && [ "$(q "select timezone from public.customers where id = 'f2000000-0000-0000-0000-000000000001'")" = America/Chicago ] \
    && ok "the customer time zone rollback keeps a stored time zone, with its value (never deletes data)" || bad "rollback lost a stored time zone"
  "$REPO/tests/lib/build_live.sh" $DB "${UNTIL[@]}" || exit 1
  run "$C" && run "$R" || { bad "final apply"; exit 1; }
fi
# the test businesses, customers and appointments (tests/timezones/fixture.sql) and the booking helpers, used by the
# behavior checks (today) and by T4 (before)
B=f1000000-0000-0000-0000-00000000000; K=f2000000-0000-0000-0000-00000000000; A=f3000000-0000-0000-0000-0000000000
TZS=(x America/New_York America/Chicago America/Denver America/Phoenix America/Los_Angeles America/Anchorage Pacific/Honolulu)
NY=America/New_York
# book <n: appointment> <business digit> <customer digit> <local start> (bookings far ahead start as requests: confirmed here)
book() { q "insert into public.appointments (id, business_id, customer_id, title, start_time, end_time, status)
  values ('${A}$1', '${B}$2', '${K}$3', 'Cut', timestamp '$4' at time zone '${TZS[$2]}', (timestamp '$4' at time zone '${TZS[$2]}') + interval '1 hour', 'scheduled');
  update public.appointments set booking_state = 'confirmed' where id = '${A}$1' and booking_state <> 'confirmed'; select 'ok'"; }
# pending <n> <zone>: the waiting reminders of an appointment, "hours@local", earliest first
pending() { q "select coalesce(string_agg(rtrim(to_char(hours_before, 'FM990.99'), '.') || '@' || to_char(due_at at time zone '$2', 'YYYY-MM-DD HH24:MI'), ',' order by due_at), '-')
  from public.appointment_reminders where appointment_id = '${A}$1' and kind = 'reminder' and status = 'pending'"; }
setrem() { q "update public.automations set trigger_config = '$2' where business_id = '${B}$1' and trigger_type = 'appointment_reminder' returning 'ok'"; }

# the later migrations (owner decisions AA20-AA22, 2 Dec 2026): reminders keep 07:00-21:00 on the business's clock with
# the customer's night check on top, and a time that can't fit is kept as skipped. sql/zella_usage_month.sql,
# sql/zella_admin_access_safety.sql, sql/zella_live_switches.sql and sql/zella_contact_window.sql are in production;
# sql/zella_business_clock.sql is applied too (and refuses on "before", where the behavior checks no longer run)
if [ "$ZBASE" = before ]; then
  echo "NOTE the behavior checks run on the today base (production up to sql/zella_business_clock.sql); here only T4 follows"
else
"$REPO/tests/lib/state_before.sh" $DB zella_tool_policy_shared || { bad "the state up to sql/zella_business_clock.sql"; echo "$passes passed, $fails failed"; exit 1; }
"${P[@]}" -f "$REPO/tests/timezones/fixture.sql" > /dev/null 2>&1 || { bad "fixture"; echo "$passes passed, $fails failed"; exit 1; }


# ---- the plan itself: zella_reminder_plan(start, now, offsets, business tz, recipient tz), with a fixed "now"
# plan <start local> <now local> <offsets: '{24,2}' or null> <business tz> [recipient tz]: "hours@local time" in the
# recipient's zone, earliest first ("-" when none)
plan() { local rtz=${5:-$4}
  q "select coalesce(string_agg(rtrim(to_char(hours_before, 'FM990.99'), '.') || '@' || to_char(due_at at time zone '$rtz', 'YYYY-MM-DD HH24:MI'), ',' order by due_at), '-')
       from public.zella_reminder_plan(timestamp '$1' at time zone '$4', timestamp '$2' at time zone '$4', $([ "$3" = null ] && echo 'null::numeric[]' || echo "'$3'::numeric[]"), '$4', $([ -n "${5:-}" ] && echo "'$5'" || echo null))
      where skipped is null"; }   # the reminders that go (a time that can't fit comes back as skipped, AA22: tests/contact_window)
[ "$(plan '2027-01-12 10:00' '2027-01-05 10:00' '{24,2}' $NY)" = "24@2027-01-11 10:00,2@2027-01-12 08:00" ] && ok "plan: the business's 24 h and 2 h, inside the window, unchanged" || bad "plan basic: $(plan '2027-01-12 10:00' '2027-01-05 10:00' '{24,2}' $NY)"
[ "$(plan '2027-01-12 09:00' '2027-01-05 10:00' '{4}' $NY)" = "4@2027-01-11 20:00" ] && ok "plan: 4 h before a 9:00 visit (5:00) moves earlier to 20:00 the evening before" || bad "plan early: $(plan '2027-01-12 09:00' '2027-01-05 10:00' '{4}' $NY)"
[ "$(plan '2027-01-12 22:30' '2027-01-05 10:00' '{1}' $NY)" = "1@2027-01-12 20:00" ] && ok "plan: 1 h before a 22:30 visit (21:30) moves earlier to 20:00 the same evening" || bad "plan late: $(plan '2027-01-12 22:30' '2027-01-05 10:00' '{1}' $NY)"
[ "$(plan '2027-01-12 08:00' '2027-01-05 10:00' '{4,2}' $NY)" = "4@2027-01-11 20:00" ] && ok "plan: 2 h and 4 h before 8:00 both land on 20:00 the evening before: one reminder, never a duplicate" || bad "plan dup: $(plan '2027-01-12 08:00' '2027-01-05 10:00' '{4,2}' $NY)"
[ "$(plan '2027-01-12 08:00' '2027-01-11 22:00' '{2}' $NY)" = "-" ] && ok "plan: booked at 22:00 for 8:00, the 2 h reminder would move to before the booking: dropped, never sent at night" || bad "plan past: $(plan '2027-01-12 08:00' '2027-01-11 22:00' '{2}' $NY)"
[ "$(plan '2027-01-12 14:00' '2027-01-12 13:15' '{24,2}' $NY)" = "-" ] && ok "plan: under 1 hour away, the business's 24 h and 2 h are both past: no reminder" || bad "plan <1h: $(plan '2027-01-12 14:00' '2027-01-12 13:15' '{24,2}' $NY)"
[ "$(plan '2027-01-12 14:00' '2027-01-12 13:15' '{0.5}' $NY)" = "0.5@2027-01-12 13:30" ] && ok "plan: under 1 hour away, a business that chose 30 minutes gets it" || bad "plan 30m: $(plan '2027-01-12 14:00' '2027-01-12 13:15' '{0.5}' $NY)"
[ "$(plan '2027-01-12 14:00' '2027-01-12 13:15' null $NY)" = "-" ] && ok "plan: platform default (COM-15), under 1 hour: none" || bad "default <1h"
[ "$(plan '2027-01-12 10:00' '2027-01-05 10:00' null $NY)" = "24@2027-01-11 10:00,2@2027-01-12 08:00" ] && ok "plan: platform default, more than 48 h ahead: 24 h and 2 h" || bad "default >48h: $(plan '2027-01-12 10:00' '2027-01-05 10:00' null $NY)"
[ "$(plan '2027-01-12 16:00' '2027-01-11 10:00' null $NY)" = "2@2027-01-12 14:00" ] && ok "plan: platform default, 1-48 h ahead, not the same day: one, 2 h before" || bad "default 1-48h: $(plan '2027-01-12 16:00' '2027-01-11 10:00' null $NY)"
[ "$(plan '2027-01-12 16:00' '2027-01-12 09:00' null $NY)" = "1@2027-01-12 15:00" ] && ok "plan: platform default, same day: one, 1 h before" || bad "default same day: $(plan '2027-01-12 16:00' '2027-01-12 09:00' null $NY)"
# every zone the owner named: 10:00 local, 24 h and 2 h, the same local times; the instants differ by the zone's offset
for n in 1 2 3 4 5 6 7; do z=${TZS[$n]}
  [ "$(plan '2027-01-12 10:00' '2027-01-05 10:00' '{24,2}' $z)" = "24@2027-01-11 10:00,2@2027-01-12 08:00" ] && ok "plan in $z: 10:00 the day before and 8:00 the same day, local" || bad "plan $z: $(plan '2027-01-12 10:00' '2027-01-05 10:00' '{24,2}' $z)"
done
t "plan: Phoenix keeps standard time in July, Denver doesn't: the same 10:00 visit is an hour apart in UTC" \
  "select (select min(due_at) from public.zella_reminder_plan(timestamp '2027-07-13 10:00' at time zone 'America/Phoenix', timestamp '2027-07-01 10:00' at time zone 'America/Phoenix', '{24}', 'America/Phoenix', null))
        - (select min(due_at) from public.zella_reminder_plan(timestamp '2027-07-13 10:00' at time zone 'America/Denver', timestamp '2027-07-01 10:00' at time zone 'America/Denver', '{24}', 'America/Denver', null))" "01:00:00"
# daylight saving: 14 Mar 2027 (spring forward) and 7 Nov 2027 (fall back) in New York
[ "$(plan '2027-03-14 10:00' '2027-03-01 09:00' '{24}' $NY)" = "24@2027-03-13 10:00" ] && ok "plan, spring forward: 1 day before 10:00 EDT is 10:00 EST the day before (23 real hours), not 9:00" || bad "spring 24h: $(plan '2027-03-14 10:00' '2027-03-01 09:00' '{24}' $NY)"
[ "$(plan '2027-11-07 10:00' '2027-11-01 09:00' '{24}' $NY)" = "24@2027-11-06 10:00" ] && ok "plan, fall back: 1 day before 10:00 EST is 10:00 EDT the day before (25 real hours), not 11:00" || bad "fall 24h: $(plan '2027-11-07 10:00' '2027-11-01 09:00' '{24}' $NY)"
[ "$(plan '2027-03-14 10:00' '2027-03-01 09:00' '{4}' $NY)" = "4@2027-03-13 20:00" ] && ok "plan, spring forward: 4 h before 10:00 is 5:00 by the clock (6:00 EDT), outside the window: 20:00 the evening before" || bad "spring 4h: $(plan '2027-03-14 10:00' '2027-03-01 09:00' '{4}' $NY)"
[ "$(plan '2027-11-07 09:00' '2027-11-01 09:00' '{2}' $NY)" = "2@2027-11-07 07:00" ] && ok "plan, fall back: 2 h before 9:00 EST is 7:00 EST, inside the window" || bad "fall 2h: $(plan '2027-11-07 09:00' '2027-11-01 09:00' '{2}' $NY)"
[ "$(plan '2027-11-07 08:00' '2027-11-01 09:00' '{2}' $NY)" = "2@2027-11-06 20:00" ] && ok "plan, fall back: 2 h before 8:00 EST is 6:00: 20:00 EDT the evening before" || bad "fall 2h early: $(plan '2027-11-07 08:00' '2027-11-01 09:00' '{2}' $NY)"
t "plan, fall back: that 20:00 EDT is 00:00 UTC (the offset of the evening before, not the morning after)" \
  "select (select due_at from public.zella_reminder_plan(timestamp '2027-11-07 08:00' at time zone 'America/New_York', timestamp '2027-11-01 09:00' at time zone 'America/New_York', '{2}', 'America/New_York', null)) at time zone 'UTC'" "2027-11-07 00:00:00"
[ "$(plan '2027-03-14 10:00' '2027-03-01 09:00' '{24}' America/Phoenix)" = "24@2027-03-13 10:00" ] && ok "plan, Phoenix on the spring-forward weekend: exactly 24 hours, no change" || bad "phoenix spring"
# a customer in another zone: the window is the customer's; the visit's time is the business's
# AA21 (2 Dec 2026): 07:00-21:00 on the business's clock, the customer's night check on top (was the customer's clock only)
[ "$(plan '2027-01-12 09:00' '2027-01-05 10:00' '{4}' America/Los_Angeles $NY)" = "4@2027-01-11 20:00" ] && ok "plan: LA business, New York customer: 4 h before 9:00 PST is 5:00 PST, outside the business's window; 20:00 PST is 23:00 for the customer, so 17:00 PST (20:00 theirs)" || bad "cross LA/NY: $(plan '2027-01-12 09:00' '2027-01-05 10:00' '{4}' America/Los_Angeles $NY)"
[ "$(plan '2027-01-12 08:00' '2027-01-05 10:00' '{1}' $NY America/Los_Angeles)" = "1@2027-01-11 17:00" ] && ok "plan: New York business, LA customer: 1 h before 8:00 EST is 4:00 for the customer; 20:00 theirs is 23:00 EST, so 20:00 EST (17:00 theirs)" || bad "cross NY/LA: $(plan '2027-01-12 08:00' '2027-01-05 10:00' '{1}' $NY America/Los_Angeles)"
[ "$(plan '2027-01-12 13:00' '2027-01-05 10:00' '{4}' $NY Pacific/Honolulu)" = "4@2027-01-11 15:00" ] && ok "plan: New York business, Honolulu customer: 4 h before 13:00 EST is 4:00 HST; 20:00 HST is 1:00 EST, so 20:00 EST (15:00 HST)" || bad "cross NY/HNL: $(plan '2027-01-12 13:00' '2027-01-05 10:00' '{4}' $NY Pacific/Honolulu)"

# ---- the database scheduler, through real bookings (now() is the server's clock). Visits are in 2038: it has 2027's
# calendar and daylight saving days (14 Mar, 7 Nov) and stays ahead of now() for years. The plan checks above pass
# their own now and stay in 2027.

for n in 1 2 3 4 5 6 7; do z=${TZS[$n]}
  book 0$n $n $n '2038-01-12 10:00' > /dev/null
  [ "$(pending 0$n $z)" = "24@2038-01-11 10:00,2@2038-01-12 08:00" ] && ok "booked in $z: reminders at 10:00 the day before and 8:00, local" || bad "booked $z: $(pending 0$n $z)"
done
[ "$(setrem 1 '{"hours_before": [4], "channel": "sms"}')" = ok ] || bad "set 4h"
book 11 1 1 '2038-01-13 09:00' > /dev/null
[ "$(pending 11 $NY)" = "4@2038-01-12 20:00" ] && ok "the business's 4 h choice is honored, and moved from 5:00 to 20:00 the evening before" || bad "4h early: $(pending 11 $NY)"
q "update public.appointments set start_time = timestamp '2038-01-13 14:00' at time zone '$NY', end_time = timestamp '2038-01-13 15:00' at time zone '$NY' where id = '${A}11'" > /dev/null
[ "$(pending 11 $NY)" = "4@2038-01-13 10:00" ] && ok "moved to 14:00: recalculated to 10:00, one waiting reminder" || bad "reschedule: $(pending 11 $NY)"
t "moved: the old reminder is canceled, not sent" "select count(*) from public.appointment_reminders where appointment_id = '${A}11' and status = 'cancelled'" 1
q "update public.appointments set status = 'cancelled' where id = '${A}11'" > /dev/null
[ "$(pending 11 $NY)" = "-" ] && ok "canceled: no reminder waits" || bad "cancel: $(pending 11 $NY)"
[ "$(setrem 1 '{"hours_before": [4, 2], "channel": "sms"}')" = ok ] || bad "set 4h 2h"
book 12 1 1 '2038-01-14 08:00' > /dev/null
[ "$(pending 12 $NY)" = "4@2038-01-13 20:00" ] && ok "2 h and 4 h before 8:00 land on the same time: one reminder" || bad "dup: $(pending 12 $NY)"
q "select public.zella_replace_reminders('${A}12', false, 'booked')" > /dev/null; q "select public.zella_replace_reminders('${A}12', false, 'booked')" > /dev/null
[ "$(pending 12 $NY)" = "4@2038-01-13 20:00" ] && ok "planning the same appointment again: still exactly one" || bad "replan dup: $(pending 12 $NY)"
# daylight saving through real bookings
[ "$(setrem 1 '{"hours_before": [24], "channel": "sms"}')" = ok ] || bad "set 24"
book 13 1 1 '2038-03-14 10:00' > /dev/null; book 14 1 1 '2038-11-07 10:00' > /dev/null
[ "$(pending 13 $NY)" = "24@2038-03-13 10:00" ] && ok "booked on the spring-forward day: 10:00 EST the day before" || bad "spring book: $(pending 13 $NY)"
[ "$(pending 14 $NY)" = "24@2038-11-06 10:00" ] && ok "booked on the fall-back day: 10:00 EDT the day before" || bad "fall book: $(pending 14 $NY)"
# a customer in another zone
book 51 5 5 '2038-01-12 09:00' > /dev/null; [ "$(setrem 5 '{"hours_before": [4], "channel": "sms"}')" = ok ] || bad "set LA 4h"
[ "$(pending 51 America/Los_Angeles)" = "4@2038-01-11 20:00" ] && ok "LA business, customer's zone unknown: the business's window (5:00 PST moves to 20:00)" || bad "LA unknown: $(pending 51 America/Los_Angeles)"
q "update public.customers set timezone = 'America/New_York' where id = '${K}5'" > /dev/null
[ "$(pending 51 America/Los_Angeles)" = "4@2038-01-11 17:00" ] && ok "the customer's own zone is set to New York: re-planned to 17:00 PST the day before (20:00 for them; AA21: the business's clock, their night check on top)" || bad "LA NY customer: $(pending 51 America/Los_Angeles)"
q "update public.customers set timezone = null where id = '${K}5'" > /dev/null
[ "$(pending 51 America/Los_Angeles)" = "4@2038-01-11 20:00" ] && ok "the customer's zone cleared: back to the business's window" || bad "LA cleared: $(pending 51 America/Los_Angeles)"
q "update public.businesses set timezone = 'America/New_York' where id = '${B}5'" > /dev/null
t "the business moves to New York: its waiting reminders are re-planned in the new zone" "select count(*) from public.appointment_reminders where appointment_id = '${A}51' and status = 'pending' and due_at = (timestamp '2038-01-12 09:00' at time zone 'America/Los_Angeles') - interval '4 hours'" 1
q "update public.businesses set timezone = 'America/Los_Angeles' where id = '${B}5'" > /dev/null

# ---- precedence: business, then industry, then platform (ARC-6)
q "update public.industry_configurations ic set automation_defaults = jsonb_set(automation_defaults, '{appointment_reminder,settings,hours_before}', '[72]') from public.industries i where i.id = ic.industry_id and i.slug = 'beauty-salon'" > /dev/null
[ "$(setrem 2 '{"channel": "sms"}')" = ok ] || bad "unset 2"
book 21 2 2 '2038-01-20 09:00' > /dev/null
[ "$(pending 21 America/Chicago)" = "72@2038-01-17 09:00" ] && ok "no business choice: the industry's default (here 72 h)" || bad "industry default: $(pending 21 America/Chicago)"
q "update public.industry_configurations ic set automation_defaults = automation_defaults #- '{appointment_reminder,settings,hours_before}' from public.industries i where i.id = ic.industry_id and i.slug = 'beauty-salon'" > /dev/null
q "select public.zella_resync_reminders('${B}2')" > /dev/null
[ "$(pending 21 America/Chicago)" = "24@2038-01-19 09:00,2@2038-01-20 07:00" ] && ok "no business or industry choice: the platform default (COM-15: more than 48 h ahead, 24 h and 2 h)" || bad "platform default: $(pending 21 America/Chicago)"
[ "$(setrem 2 '{"hours_before": [48], "channel": "sms"}')" = ok ] || bad "set 48"
[ "$(pending 21 America/Chicago)" = "48@2038-01-18 09:00" ] && ok "the business's own choice wins over both (48 h)" || bad "business wins: $(pending 21 America/Chicago)"
[ "$(setrem 2 '{"hours_before": [], "channel": "sms"}')" = ok ] || bad "set empty"
[ "$(pending 21 America/Chicago)" = "-" ] && ok "a business that chose no times gets none" || bad "empty: $(pending 21 America/Chicago)"

# ---- the database check on reminder times (1 to 3 times, each 15 minutes to 168 hours in 15 minute steps)
for bad_v in '[1, 2, 3, 4]' '[0.1]' '[169]' '[2, 2]' '["24"]' '[1.3]' '24' '[0]' '[-1]'; do
  t "refused: hours_before $bad_v" "update public.automations set trigger_config = '{\"hours_before\": $bad_v, \"channel\": \"sms\"}' where business_id = '${B}3' and trigger_type = 'appointment_reminder' returning 'ok'" "BAD_FIELD:hours_before"
done
t "accepted: 168, 1.5 and 0.25 hours" "update public.automations set trigger_config = '{\"hours_before\": [168, 1.5, 0.25], \"channel\": \"sms\"}' where business_id = '${B}3' and trigger_type = 'appointment_reminder' returning 'ok'" ok
t "a new automation with 4 times is refused too" "insert into public.automations (business_id, name, trigger_type, status, trigger_config) values ('${B}3', 'Second', 'appointment_reminder', 'paused', '{\"hours_before\": [1, 2, 4, 24]}') returning 'ok'" "BAD_FIELD:hours_before"
q "alter table public.automations disable trigger zella_reminder_hours_check" > /dev/null
q "update public.automations set trigger_config = '{\"hours_before\": [48, 24, 4, 2], \"channel\": \"sms\"}' where business_id = '${B}4' and trigger_type = 'appointment_reminder'" > /dev/null
q "alter table public.automations enable trigger zella_reminder_hours_check" > /dev/null
t "an older automation with 4 times can still be paused (only a change of times is checked)" "update public.automations set status = 'paused' where business_id = '${B}4' and trigger_type = 'appointment_reminder' returning 'ok'" ok
t "and its channel can still change" "update public.automations set trigger_config = trigger_config || '{\"notify_via\": \"email\"}' where business_id = '${B}4' and trigger_type = 'appointment_reminder' returning 'ok'" ok

# ---- customer time zone: validated, optional, one business's member only
t "an unknown time zone is refused" "update public.customers set timezone = 'Mars/Olympus' where id = '${K}6' returning 'ok'" BAD_TIMEZONE
t "an empty time zone is stored as unknown" "update public.customers set timezone = '  ' where id = '${K}6' returning coalesce(timezone, 'null')" null
t "zella_recipient_timezone: the customer's own zone when known" "update public.customers set timezone = 'Pacific/Honolulu' where id = '${K}6'; select public.zella_recipient_timezone('${K}6', '${B}6')" Pacific/Honolulu
t "zella_recipient_timezone: the business's zone otherwise" "select public.zella_recipient_timezone('${K}7', '${B}7')" Pacific/Honolulu
t "zella_recipient_timezone: never another business's customer (falls back to the named business)" "select public.zella_recipient_timezone('${K}6', '${B}1')" America/New_York
U=f4000000-0000-0000-0000-00000000000
q "insert into auth.users (id, email, invited_at) values ('${U}1','owner6@example.com',now()), ('${U}2','owner1@example.com',now()), ('${U}3','viewer6@example.com',now())" > /dev/null
q "insert into public.business_members (business_id, user_id, role, status) values ('${B}6','${U}1','owner','active'), ('${B}1','${U}2','owner','active'), ('${B}6','${U}3','viewer','active')" > /dev/null
as() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '${U}$1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
  set local role authenticated; $2; commit;" 2>&1 | grep -v '^{"sub"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | head -1; }
[ "$(as 1 "update public.customers set timezone = 'America/Anchorage' where id = '${K}6' returning timezone")" = America/Anchorage ] && ok "the business's owner sets a customer's time zone" || bad "owner set: $(as 1 "update public.customers set timezone = 'America/Anchorage' where id = '${K}6' returning timezone")"
t "and, as a signed-in member, that re-plans the customer's waiting reminders" "select count(*) from public.appointment_reminders where appointment_id = '${A}06' and status = 'pending' and reason = 'timezone_changed'" 2
[ -z "$(as 2 "update public.customers set timezone = 'America/Denver' where id = '${K}6' returning timezone")" ] && [ "$(q "select timezone from public.customers where id = '${K}6'")" = America/Anchorage ] \
  && ok "another business's owner can't change it (TEN-7)" || bad "cross-tenant write"
[ -z "$(as 2 "select timezone from public.customers where id = '${K}6'")" ] && ok "another business's owner can't read it" || bad "cross-tenant read"
[ "$(as 3 "update public.customers set timezone = 'America/Denver' where id = '${K}6' returning timezone" | grep -c Denver)" = 0 ] && [ "$(q "select timezone from public.customers where id = '${K}6'")" = America/Anchorage ] \
  && ok "a viewer can't change it (TEN-9)" || bad "viewer write"
PRIV=$(q "select count(*) from pg_proc p, unnest(array['anon','authenticated']) r where p.pronamespace = 'public'::regnamespace
  and p.proname in ('zella_recipient_timezone','zella_reminder_plan','zella_reminder_offsets','zella_schedule_reminders','zella_replan_reminders') and has_function_privilege(r, p.oid, 'execute')")
[ "$PRIV" = 0 ] && ok "signed-in and signed-out callers can run none of the new functions (SEC-7)" || bad "execute grants: $PRIV"

# ---- the final check when the sender claims a reminder (the worker was late; ARC-4, COM-3)
# a zone where it is night now (22:00-05:59) and one where it is day (09:00-18:59), from whole-hour zones
DAY=$(q "select z from unnest(array['Etc/GMT+12','Etc/GMT+11','Etc/GMT+10','Etc/GMT+9','Etc/GMT+8','Etc/GMT+7','Etc/GMT+6','Etc/GMT+5','Etc/GMT+4','Etc/GMT+3','Etc/GMT+2','Etc/GMT+1','Etc/GMT','Etc/GMT-1','Etc/GMT-2','Etc/GMT-3','Etc/GMT-4','Etc/GMT-5','Etc/GMT-6','Etc/GMT-7','Etc/GMT-8','Etc/GMT-9','Etc/GMT-10','Etc/GMT-11','Etc/GMT-12','Etc/GMT-13','Etc/GMT-14']) z where extract(hour from now() at time zone z) between 9 and 18 limit 1")
NIGHT=$(q "select z from unnest(array['Etc/GMT+12','Etc/GMT+11','Etc/GMT+10','Etc/GMT+9','Etc/GMT+8','Etc/GMT+7','Etc/GMT+6','Etc/GMT+5','Etc/GMT+4','Etc/GMT+3','Etc/GMT+2','Etc/GMT+1','Etc/GMT','Etc/GMT-1','Etc/GMT-2','Etc/GMT-3','Etc/GMT-4','Etc/GMT-5','Etc/GMT-6','Etc/GMT-7','Etc/GMT-8','Etc/GMT-9','Etc/GMT-10','Etc/GMT-11','Etc/GMT-12','Etc/GMT-13','Etc/GMT-14']) z where extract(hour from now() at time zone z) in (22, 23, 0, 1, 2, 3, 4, 5)
            order by abs(extract(epoch from (now() at time zone z) - (now() at time zone '$DAY'))) limit 1")   # nearest the day zone, so both 07:00-21:00 windows meet
q "update public.automations set status = 'active', trigger_config = '{\"hours_before\": [24], \"channel\": \"sms\"}' where business_id = '${B}7' and trigger_type = 'appointment_reminder'" > /dev/null
q "update public.businesses set timezone = '$DAY' where id = '${B}7'" > /dev/null   # AA21: the business's clock decides too; daytime there, so the customer's zone is what's tested
q "insert into public.customers (id, business_id, first_name, phone, timezone) values ('${K}8', '${B}7', 'Night', '+15555550108', '$NIGHT'), ('${K}9', '${B}7', 'Day', '+15555550109', '$DAY')" > /dev/null
# three appointments (not overlapping: one business, no staff) far ahead or soon; their reminders are made due now by hand, as if the worker had been down
q "insert into public.appointments (id, business_id, customer_id, title, start_time, end_time, status) values
   ('${A}71', '${B}7', '${K}8', 'Late far', now() + interval '3 days', now() + interval '3 days 1 hour', 'scheduled'),
   ('${A}72', '${B}7', '${K}8', 'Late soon', now() + interval '50 minutes', now() + interval '110 minutes', 'scheduled'),
   ('${A}73', '${B}7', '${K}9', 'Day', now() + interval '3 days 2 hours', now() + interval '3 days 3 hours', 'scheduled')" > /dev/null
q "update public.appointment_reminders set status = 'cancelled' where appointment_id in ('${A}71','${A}72','${A}73')" > /dev/null
q "insert into public.appointment_reminders (business_id, appointment_id, customer_id, kind, hours_before, reason, due_at, channel) values
   ('${B}7', '${A}71', '${K}8', 'reminder', 24, 'late', now() - interval '1 minute', 'sms'),
   ('${B}7', '${A}72', '${K}8', 'reminder', 0.5, 'late', now() - interval '1 minute', 'sms'),
   ('${B}7', '${A}73', '${K}9', 'reminder', 24, 'late', now() - interval '1 minute', 'sms')" > /dev/null
LB=$(q "select now()")   # the claim can't move anything earlier than this
CLAIM=$(q "select coalesce(string_agg(x->>'reminder_id', ','), '') from jsonb_array_elements(public.zella_claim_reminders(100, 'sms')) x")
t "claim: a late reminder for a customer in daytime is sent" "select status from public.appointment_reminders where appointment_id = '${A}73' and reason = 'late'" sending
# the expected time, found without the code under test: the first minute from the claim on that is inside 07:00-21:00
# both in the customer's zone and in the business's (whole-hour zones: windows open on a whole minute)
FIRST="select min(m) from generate_series(date_trunc('minute', '$LB'::timestamptz) + interval '1 minute', '$LB'::timestamptz + interval '3 days', interval '1 minute') m
        where (m at time zone '$NIGHT')::time >= '07:00' and (m at time zone '$NIGHT')::time < '21:00' and (m at time zone '$DAY')::time >= '07:00' and (m at time zone '$DAY')::time < '21:00'"
t "claim: a late reminder for a customer at night waits for the first moment allowed on both clocks, before the visit" \
  "select status || '/' || (due_at = ($FIRST)) || '/' || (due_at < (select start_time from public.appointments where id = '${A}71'))
     from public.appointment_reminders where appointment_id = '${A}71' and reason = 'late'" "pending/true/true"
t "claim: a late reminder at night for a visit before 07:00 is skipped with a reason, never sent at night" \
  "select status || '/' || error from public.appointment_reminders where appointment_id = '${A}72' and reason = 'late'" "skipped/no_time_before_visit"
case ",$CLAIM," in *",$(q "select id from public.appointment_reminders where appointment_id = '${A}71' and reason = 'late'"),"*) bad "the night reminder was handed to the sender";; *) ok "the sender was never given the night reminders";; esac

fi   # end of the behavior checks (today base)

# ---- reminders already waiting when the migration is applied are recalculated (owner decision T4), once (before base:
# the copy without the two files)
if [ "${BEFORE:-}" != 1 ] && [ "$ZBASE" = before ]; then
  "$REPO/tests/lib/build_live.sh" $DB "${UNTIL[@]}" || exit 1
  "${P[@]}" -f "$REPO/tests/timezones/fixture.sql" > /dev/null 2>&1 || { bad "T4 fixture"; exit 1; }
  setrem 1 '{"hours_before": [4], "channel": "sms"}' > /dev/null
  book 81 1 1 '2038-01-13 09:00' > /dev/null      # production's code queues it at 5:00
  book 82 2 2 '2038-01-13 09:00' > /dev/null      # Chicago, 24 h and 2 h: 9:00 and 7:00, already right
  book 83 3 3 '2038-01-13 09:00' > /dev/null
  q "update public.automations set status = 'paused' where business_id = '${B}3' and trigger_type = 'appointment_reminder'" > /dev/null
  q "insert into public.appointment_reminders (business_id, appointment_id, customer_id, kind, hours_before, reason, due_at, channel)
     values ('${B}3', '${A}83', '${K}3', 'reminder', 4, 'booked', timestamp '2038-01-13 05:00' at time zone 'America/Denver', 'sms')" > /dev/null
  [ "$(pending 81 $NY)" = "4@2038-01-13 05:00" ] && ok "T4 setup: production's code left a reminder waiting at 5:00" || bad "T4 setup: $(pending 81 $NY)"
  ROWS="select count(*) || '/' || count(*) filter (where status = 'pending') from public.appointment_reminders"
  r0=$(q "$ROWS"); run "$C"; run "$R" || bad "T4 apply"
  [ "$(pending 81 $NY)" = "4@2038-01-12 20:00" ] && ok "T4: applying the migration recalculates it to 20:00 the evening before" || bad "T4 recalc: $(pending 81 $NY)"
  t "T4: the old one is canceled with a reason, not deleted" "select status || '/' || error from public.appointment_reminders where appointment_id = '${A}81' and due_at = timestamp '2038-01-13 05:00' at time zone '$NY'" "cancelled/reminder_times_applied"
  t "T4: reminders that were already right are left alone" "select count(*) from public.appointment_reminders where appointment_id = '${A}82' and status = 'cancelled'" 0
  t "T4: a business whose reminders are paused is left alone" "select status from public.appointment_reminders where appointment_id = '${A}83' and hours_before = 4" pending
  r1=$(q "$ROWS"); run "$R" || bad "T4 second apply"
  [ "$(q "$ROWS")" = "$r1" ] && [ "$(pending 81 $NY)" = "4@2038-01-12 20:00" ] && ok "T4: applying again changes no row ($r0 before, $r1 after both runs)" || bad "T4 second run: $r1 -> $(q "$ROWS")"
fi

echo "$passes passed, $fails failed"
[ $fails -eq 0 ]
