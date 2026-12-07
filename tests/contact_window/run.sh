#!/usr/bin/env bash
# Every message and call to a customer keeps its window on the business's own clock, with the customer's night check
# on top (owner decisions AA20, AA21, AA22, 2 Dec 2026; COM-3, COM-14, COM-15, DB-10, AUT-4): sql/zella_contact_window.sql.
#   part 1  the window itself, for every automation that uses it, at fixed instants: New York, Chicago and Los Angeles
#           businesses at the same instant; a customer in another zone (the night check); the spring-forward and the
#           fall-back weeks; a business open 24/7 and one with office hours; a message that moves and is not dropped
#   part 2  each automation really uses its window: its own database function, run for real (now() is the server's
#           clock, so these compare with zella_contact_window at the same instant, in one transaction)
#   part 3  the final check when work is handed to n8n, with businesses and customers in zones where it is now day or
#           night (whole-hour zones picked at run time as the nearest day-night pair, so the result never depends on
#           when the test runs)
# Runs on production's state (tests/lib/build_live.sh) plus PR #168's pending migrations and sql/zella_live_switches.sql
# (applied first: messaging safety order, tests/messaging_safety_order/run.sh). Isolated server only, never
# production (QA-1); fake data only (SEC-4). Nothing is sent and no call is made (NN-3): work is only planned and claimed.
#   tests/contact_window/run.sh            apply, roll back, apply again, then every behavior check
#   BEFORE=1 tests/contact_window/run.sh   the behavior checks without sql/zella_contact_window.sql (they should fail)
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433} ZPG_TEMPLATE=${ZPG_TEMPLATE:-ztzf_live}
DB=${ZTEST_DB:-ztzf_contact_window}
# it builds the same database more than once (tests/lib/build_live.sh): its own list, exported before the first build, so
# build_live records each build and takes over its own database the next time (CodeAnt P1 on #288; conduct 19)
export ZELLA_OWN_DBS; ZELLA_OWN_DBS=$(mktemp)
. "$REPO/tests/lib/isolated_guard.sh"   # zella_own_db_cleanup: the EXIT trap drops this run's databases by their recorded OIDs
trap '[ -n "${KEEP:-}" ] || zella_own_db_cleanup "$ZPG_HOST" "$ZPG_PORT" || { echo "FAIL cleanup: a database this run made is still there (see above)"; exit 1; }' EXIT
"$REPO/tests/lib/build_live.sh" $DB || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1" 2>&1 | sed -E 's/^ERROR: +([A-Za-z_:]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\|SQL statement\|SQL function\|NOTICE\)' | tail -1; }
fails=0; passes=0
ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
t() { local got; got=$(q "$2"); [ "$got" = "$3" ] && ok "$1" || bad "$1: got [$got] want [$3]"; }
run() { "${P[@]}" -f "$1" > /dev/null 2>&1; }

for f in zella_customer_timezone zella_reminder_times zella_usage_month zella_admin_access_safety zella_live_switches; do
  run "$REPO/sql/$f.sql" || { bad "apply sql/$f.sql"; echo "$passes passed, $fails failed"; exit 1; }
done
M="$REPO/sql/zella_contact_window.sql"; MRB="$REPO/sql/rollback/zella_contact_window_rollback.sql"
# every public function's definition, owner and grants (grantee and privilege)
FP="select md5(string_agg(p.oid::regprocedure::text || ':' || md5(pg_get_functiondef(p.oid)) || ':' || p.proowner::regrole::text || ':'
        || coalesce((select string_agg(a.grantee::regrole::text || '=' || a.privilege_type, ',' order by a.grantee::regrole::text, a.privilege_type) from aclexplode(p.proacl) a), 'default'),
        ',' order by p.oid::regprocedure::text))
      from pg_proc p where p.pronamespace = 'public'::regnamespace"
# a grant on the reminder planner that no file makes: the planner is dropped and created again, and keeps it both ways
PLANGRANT="do \$\$ begin if not exists (select 1 from pg_roles where rolname = 'ztest_planner') then create role ztest_planner nologin; end if; end \$\$;
  grant execute on function public.zella_reminder_plan(timestamptz, timestamptz, numeric[], text, text) to ztest_planner; select 1"
NEW="select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('zella_subject_time_zone', 'zella_contact_class', 'zella_contact_next', 'zella_contact_window', 'zella_contact_no_time')"
if [ "${BEFORE:-}" != 1 ]; then
  q "$PLANGRANT" > /dev/null
  before=$(q "$FP")
  run "$M" && [ "$(q "$NEW")" = 5 ] && ok "migration: applies (5 functions added, 21 replaced, the reminder plan widened)" || { bad "apply: $("${P[@]}" -f "$M" 2>&1 | grep -m1 ERROR)"; echo "$passes passed, $fails failed"; exit 1; }
  after=$(q "$FP")
  run "$M" && [ "$(q "$FP")" = "$after" ] && ok "migration: a second run changes nothing (DB-2)" || bad "second apply"
  t "migration: the reminder planner, dropped and created again, keeps its owner and grants" \
    "select has_function_privilege('ztest_planner', 'public.zella_reminder_plan(timestamptz,timestamptz,numeric[],text,text)', 'execute')
        and not has_function_privilege('anon', 'public.zella_reminder_plan(timestamptz,timestamptz,numeric[],text,text)', 'execute')" t
  run "$MRB" && [ "$(q "$FP")" = "$before" ] && ok "migration: the rollback puts back every function exactly (md5 of every public function, DB-4)" || bad "rollback: $("${P[@]}" -f "$MRB" 2>&1 | grep -m1 ERROR)"
  run "$MRB" && [ "$(q "$FP")" = "$before" ] && ok "migration: the rollback runs twice" || bad "second rollback"
  run "$M"; ! run "$REPO/sql/rollback/zella_reminder_times_rollback.sql" && ok "migration: sql/zella_reminder_times.sql can't be rolled back while this file is applied (ROLLBACK_DRIFT)" || bad "order"
  run "$MRB"
  "${P[@]}" -c "create or replace function public.zella_skip_followup_task(p_task_id uuid, p_reason text) returns text language sql as 'select ''x''::text'" > /dev/null
  ! run "$M" && [ "$(q "$NEW")" = 0 ] && ok "migration: a drifted zella_skip_followup_task stops it (VERSION_MISMATCH), nothing changed (DB-3)" || bad "drift not refused"
  "$REPO/tests/lib/build_live.sh" $DB || exit 1
  for f in zella_customer_timezone zella_reminder_times zella_usage_month zella_admin_access_safety zella_live_switches; do run "$REPO/sql/$f.sql"; done
  q "$PLANGRANT" > /dev/null
  run "$M" && [ "$(q "$FP")" = "$after" ] && ok "migration: applies again after the rollback" || bad "re-apply"
  t "migration: zella_contact_window_rollback refuses while a later change sits on top (ROLLBACK_DRIFT)" \
    "begin; create or replace function public.zella_contact_class(p_channel text, p_kind text) returns text language sql immutable as 'select ''service''::text'; commit; select 1" 1
  drifted=$(q "$FP"); err=$("${P[@]}" -f "$MRB" 2>&1); rc=$?
  [ $rc -ne 0 ] && echo "$err" | grep -q 'ROLLBACK_DRIFT: public.zella_contact_class(text,text) has changed' && [ "$(q "$FP")" = "$drifted" ] \
    && ok "migration: ... and changes nothing (every definition, owner and grant as before the refused rollback)" || bad "rollback drift not refused or changed something: $(echo "$err" | grep -m1 ERROR)"
  "$REPO/tests/lib/build_live.sh" $DB || exit 1
  for f in zella_customer_timezone zella_reminder_times zella_usage_month zella_admin_access_safety zella_live_switches; do run "$REPO/sql/$f.sql"; done
  run "$M" || { bad "final apply"; exit 1; }
fi
"${P[@]}" -f "$REPO/tests/contact_window/fixture.sql" > /dev/null 2>&1 || { bad "fixture: $("${P[@]}" -f "$REPO/tests/contact_window/fixture.sql" 2>&1 | grep -m1 ERROR)"; echo "$passes passed, $fails failed"; exit 1; }
B=e1000000-0000-0000-0000-00000000000; K=e2000000-0000-0000-0000-0000000000

# ---- part 1: the window at fixed instants. w <class> <business n> <customer nk|-> <instant UTC>: the answer in UTC
w() { q "select to_char(public.zella_contact_window('$1', '${B}$2', $([ "$3" = - ] && echo null || echo "'${K}$3'"), timestamptz '$4+00') at time zone 'UTC', 'YYYY-MM-DD HH24:MI')"; }
# expected answers by class: service, marketing, call, call_followup, reminder, prompt
declare -A E
#            same instant 13:00Z: NY 08:00 EST, Chicago 07:00 CST, LA 05:00 PST
E[service,ny]="2027-01-12 14:00"; E[service,chi]="2027-01-12 15:00"; E[service,la]="2027-01-12 17:00"
E[call,ny]="2027-01-12 13:00";    E[call,chi]="2027-01-12 14:00";    E[call,la]="2027-01-12 16:00"
E[reminder,ny]="2027-01-12 13:00"; E[reminder,chi]="2027-01-12 13:00"; E[reminder,la]="2027-01-12 15:00"
E[prompt,ny]="2027-01-12 13:00";  E[prompt,chi]="2027-01-12 13:00";  E[prompt,la]="2027-01-12 13:00"
#            New York business, Los Angeles customer, 14:00Z = 09:00 EST, 06:00 PST
E[service,night]="2027-01-12 15:00"; E[call,night]="2027-01-12 16:00"; E[call_followup,night]="2027-01-12 15:00"; E[reminder,night]="2027-01-12 15:00"; E[prompt,night]="2027-01-12 15:00"
#            Los Angeles business, New York customer, 02:30Z = 18:30 PST (open), 21:30 EST (night): moved to the next morning
E[service,eve]="2027-01-13 17:00"; E[call,eve]="2027-01-13 16:00"; E[call_followup,eve]="2027-01-13 16:00"; E[reminder,eve]="2027-01-13 15:00"; E[prompt,eve]="2027-01-13 12:00"
#            spring forward, Sunday 14 Mar 2027, 06:30Z = 01:30 EST (clocks jump at 07:00Z): 09:00 is EDT, 13:00Z
E[service,spring]="2027-03-14 13:00"; E[call,spring]="2027-03-14 12:00"; E[reminder,spring]="2027-03-14 11:00"; E[prompt,spring]="2027-03-14 06:30"
#            ... and Los Angeles the same day, 09:30Z = 01:30 PST: 09:00 PDT is 16:00Z
E[service,springla]="2027-03-14 16:00"; E[call,springla]="2027-03-14 15:00"; E[reminder,springla]="2027-03-14 14:00"; E[prompt,springla]="2027-03-14 09:30"
#            fall back, Sunday 7 Nov 2027, 05:30Z = 01:30 EDT (clocks fall back at 06:00Z): 09:00 is EST, 14:00Z
E[service,fall]="2027-11-07 14:00"; E[call,fall]="2027-11-07 13:00"; E[reminder,fall]="2027-11-07 12:00"; E[prompt,fall]="2027-11-07 05:30"
#            open 24/7, Tuesday 22:00 EST (03:00Z): calls 08:00-21:00, so 08:00 EST next morning
E[service,247]="2027-01-13 14:00"; E[call,247]="2027-01-13 13:00"; E[reminder,247]="2027-01-13 12:00"; E[prompt,247]="2027-01-13 03:00"
#            office hours Mon-Fri 10:00-18:00, the same instant: calls wait for the 10:00 opening
E[service,office]="2027-01-13 14:00"; E[call,office]="2027-01-13 15:00"; E[reminder,office]="2027-01-13 12:00"; E[prompt,office]="2027-01-13 03:00"
#            office hours, Friday 17:30 EST (22:30Z): calls go now; at 18:30 EST (23:30Z) they wait for Monday 10:00
E[call,fri]="2027-01-15 22:30"; E[call,friclosed]="2027-01-18 15:00"
#            moves, never dropped: New York, 20:00 EST (01:00Z) -> the next allowed time
E[service,late]="2027-01-12 14:00"; E[call,late]="2027-01-12 01:00"; E[reminder,late]="2027-01-12 01:00"; E[prompt,late]="2027-01-12 01:00"
#            waitlist offers for a slot within 24 hours (owner decision 3 Dec 2026): at once, but 07:00-21:00 in the
#            customer's zone, or the business's when the customer's is unknown
E[offer,ny]="2027-01-12 13:00"; E[offer,chi]="2027-01-12 13:00"; E[offer,la]="2027-01-12 15:00"; E[offer,night]="2027-01-12 15:00"; E[offer,eve]="2027-01-13 12:00"
E[offer,spring]="2027-03-14 11:00"; E[offer,springla]="2027-03-14 14:00"; E[offer,fall]="2027-11-07 12:00"; E[offer,247]="2027-01-13 12:00"; E[offer,office]="2027-01-13 12:00"; E[offer,late]="2027-01-12 01:00"
ex() { local c=$1 s=$2; [ "$c" = marketing ] && c=service
  if [ "$c" = call_followup ] && [ -z "${E[$c,$s]:-}" ]; then c=call; fi
  echo "${E[$c,$s]}"; }

# automation | class (sql/zella_contact_window.sql zella_contact_class)
AUTOS=(
  "missed-call callback|call" "lead call|call" "callback retry|call" "follow-up call (no-show, quote, reschedule offer by call)|call"
  "text after the last callback attempt|call_followup" "lead follow-up text or email|call_followup"
  "no-show follow-up text|service" "post-visit follow-up|service" "feedback and review request|service"
  "waitlist offer, slot more than 24 h away|service" "quote follow-up|service" "service due|service" "welcome new customer|service"
  "record status update|service" "failed text re-sent by email|service" "reschedule offer when staff are away|service"
  "lead reactivation (marketing)|marketing" "cross-sell (marketing)|marketing"
  "waitlist offer, slot within 24 h|offer" "cancellation or reschedule confirmation|prompt"
  "appointment reminder (final check)|reminder")
for a in "${AUTOS[@]}"; do n=${a%%|*}; c=${a##*|}
  got="$(w $c 1 11 '2027-01-12 13:00')/$(w $c 2 21 '2027-01-12 13:00')/$(w $c 3 31 '2027-01-12 13:00')"
  want="$(ex $c ny)/$(ex $c chi)/$(ex $c la)"
  [ "$got" = "$want" ] && ok "$n: New York, Chicago, Los Angeles at the same instant each get their own local window ($want UTC)" || bad "$n: same instant: got $got want $want"
  [ "$(w $c 1 12 '2027-01-12 14:00')" = "$(ex $c night)" ] && ok "$n: night check, New York business, customer in Los Angeles: never before $([ $c = call ] && echo 08:00 || echo 07:00) their time" || bad "$n: night: $(w $c 1 12 '2027-01-12 14:00') want $(ex $c night)"
  [ "$(w $c 3 32 '2027-01-13 02:30')" = "$(ex $c eve)" ] && ok "$n: night check, Los Angeles business at 18:30, customer in New York at 21:30: moved to the next allowed time, not dropped" || bad "$n: eve: $(w $c 3 32 '2027-01-13 02:30') want $(ex $c eve)"
  [ "$(w $c 1 11 '2027-03-14 06:30')/$(w $c 3 31 '2027-03-14 09:30')" = "$(ex $c spring)/$(ex $c springla)" ] && ok "$n: spring-forward week: the local window keeps its clock time in New York and Los Angeles" || bad "$n: spring: $(w $c 1 11 '2027-03-14 06:30')/$(w $c 3 31 '2027-03-14 09:30')"
  [ "$(w $c 1 11 '2027-11-07 05:30')" = "$(ex $c fall)" ] && ok "$n: fall-back week: the local window keeps its clock time" || bad "$n: fall: $(w $c 1 11 '2027-11-07 05:30') want $(ex $c fall)"
  [ "$(w $c 4 41 '2027-01-13 03:00')" = "$(ex $c 247)" ] && ok "$n: business open 24/7 at 22:00: $([ ${c%_*} = call ] && echo 'calls keep 08:00-21:00' || echo 'its own window')" || bad "$n: 24/7: $(w $c 4 41 '2027-01-13 03:00') want $(ex $c 247)"
  [ "$(w $c 5 51 '2027-01-13 03:00')" = "$(ex $c office)" ] && ok "$n: business with office hours at 22:00: $([ ${c%_*} = call ] && echo 'waits for the next opening' || echo 'its own window')" || bad "$n: office: $(w $c 5 51 '2027-01-13 03:00') want $(ex $c office)"
  got=$(w $c 1 11 '2027-01-12 01:00'); [ -n "$got" ] && [ "$got" = "$(ex $c late)" ] && ok "$n: at 20:00 it moves to its next allowed time and is never dropped ($got UTC)" || bad "$n: late: $got want $(ex $c late)"
done
[ "$(w call 5 51 '2027-01-15 22:30')/$(w call 5 51 '2027-01-15 23:30')" = "${E[call,fri]}/${E[call,friclosed]}" ] && ok "calls: open Friday 17:30 goes now; closed Friday 18:30 waits for Monday 10:00 (opening hours, COM-3)" || bad "calls friday: $(w call 5 51 '2027-01-15 22:30')/$(w call 5 51 '2027-01-15 23:30')"
q "insert into public.business_closures (business_id, starts_on, ends_on, label) values ('${B}5', '2027-01-18', '2027-01-18', 'Holiday')" > /dev/null
[ "$(w call 5 51 '2027-01-15 23:30')" = "2027-01-19 15:00" ] && ok "calls: a closure day is skipped: Tuesday 10:00" || bad "closure: $(w call 5 51 '2027-01-15 23:30')"
t "waitlist offer (owner decision 3 Dec 2026): 22:00 business time, customer's zone unknown: goes at 07:00 business time" \
  "select to_char(public.zella_contact_window('offer', '${B}1', '${K}11', timestamptz '2027-01-13 03:00+00') at time zone 'America/New_York', 'YYYY-MM-DD HH24:MI')" "2027-01-13 07:00"
t "replies: at once, at any hour (COM-3)" "select public.zella_contact_window('immediate', '${B}1', '${K}12', timestamptz '2027-01-12 08:00+00') = timestamptz '2027-01-12 08:00+00'" t
t "an automation's own narrower window (no-show 10:00-12:00) is kept on the business's clock" \
  "select to_char(public.zella_contact_window('service', '${B}2', '${K}21', timestamptz '2027-01-12 13:00+00', null, time '10:00', time '12:00') at time zone 'America/Chicago', 'HH24:MI')" "10:00"
t "an unknown class is refused (BAD_CONTACT_CLASS)" "select public.zella_contact_window('whenever', '${B}1', null, now())" BAD_CONTACT_CLASS
t "another business's customer's zone is never used (TEN-3): New York business, Los Angeles business's customer" \
  "select to_char(public.zella_contact_window('service', '${B}1', '${K}32', timestamptz '2027-01-12 13:00+00') at time zone 'UTC', 'HH24:MI')" "14:00"
t "zella_subject_time_zone: the business's zone; an unknown or empty one falls back to New York" \
  "update public.businesses set timezone = 'Mars/Olympus' where id = '${B}7'; select public.zella_subject_time_zone('${B}3') || ',' || public.zella_subject_time_zone('${B}7') || ',' || public.zella_subject_time_zone(gen_random_uuid())" \
  "America/Los_Angeles,America/New_York,America/New_York"
q "update public.businesses set timezone = 'America/New_York' where id = '${B}7'" > /dev/null

# ---- reminders on the business's clock, the night check on top (AA21), and AA22
pl() { q "select coalesce(string_agg(rtrim(to_char(hours_before, 'FM990.99'), '.') || '@' || to_char(due_at at time zone '$5', 'YYYY-MM-DD HH24:MI') || coalesce(':' || skipped, ''), ',' order by due_at), '-')
  from public.zella_reminder_plan(timestamp '$1' at time zone '$3', timestamp '$2' at time zone '$3', '$4'::numeric[], '$3', '$5')"; }
[ "$(pl '2027-01-12 09:00' '2027-01-05 10:00' America/New_York '{4}' America/Los_Angeles)" = "4@2027-01-11 17:00" ] \
  && ok "reminder plan: New York business, Los Angeles customer: 5:00 EST is 2:00 PST; 20:00 PST would be 23:00 EST, so 20:00 EST (17:00 PST)" || bad "plan NY/LA: $(pl '2027-01-12 09:00' '2027-01-05 10:00' America/New_York '{4}' America/Los_Angeles)"
[ "$(pl '2027-01-12 08:00' '2027-01-11 22:00' America/New_York '{2}' America/New_York)" = "2@2027-01-12 06:00:no_time_before_visit" ] \
  && ok "reminder plan (AA22): booked 22:00 for 8:00, the 2 h reminder can't land in its window before the visit: skipped with its reason" || bad "plan AA22: $(pl '2027-01-12 08:00' '2027-01-11 22:00' America/New_York '{2}' America/New_York)"
[ "$(pl '2027-03-14 10:00' '2027-03-01 09:00' America/Chicago '{24,2}' America/Chicago)" = "24@2027-03-13 10:00,2@2027-03-14 08:00" ] \
  && ok "reminder plan, spring forward in Chicago: 10:00 the day before, 8:00 the same day" || bad "plan spring chi"
[ "$(pl '2027-11-07 08:00' '2027-11-01 09:00' America/Los_Angeles '{2}' America/Los_Angeles)" = "2@2027-11-06 20:00" ] \
  && ok "reminder plan, fall back in Los Angeles: 6:00 PST moves to 20:00 PDT the evening before" || bad "plan fall la: $(pl '2027-11-07 08:00' '2027-11-01 09:00' America/Los_Angeles '{2}' America/Los_Angeles)"
q "insert into public.automations (business_id, name, trigger_type, status, trigger_config) values ('${B}1', 'Reminders', 'appointment_reminder', 'active', '{\"hours_before\": [24, 2], \"channel\": \"sms\"}')" > /dev/null
A=e3000000-0000-0000-0000-0000000000
q "insert into public.appointments (id, business_id, customer_id, title, start_time, end_time, status) values ('${A}01', '${B}1', '${K}11', 'Cut',
     (date_trunc('day', now() at time zone 'America/New_York') + interval '1 day 7 hours 30 minutes') at time zone 'America/New_York',
     (date_trunc('day', now() at time zone 'America/New_York') + interval '1 day 8 hours 30 minutes') at time zone 'America/New_York', 'scheduled');
   update public.appointments set booking_state = 'confirmed' where id = '${A}01' and booking_state <> 'confirmed'" > /dev/null
# before 20:00 New York time it waits for 20:00 tonight; from 20:00 it is kept as skipped 'no_time_before_visit'
AA22="select case when now() at time zone 'America/New_York' >= date_trunc('day', now() at time zone 'America/New_York') + interval '20 hours'
            then (select string_agg(status || '/' || coalesce(error, '-'), ',') from public.appointment_reminders where appointment_id = '${A}01' and hours_before = 2 and status <> 'cancelled')
                 = 'skipped/no_time_before_visit'
            else (select string_agg(status || '/' || to_char(due_at at time zone 'America/New_York', 'YYYY-MM-DD HH24:MI'), ',') from public.appointment_reminders where appointment_id = '${A}01' and hours_before = 2 and status <> 'cancelled')
                 = 'pending/' || to_char(date_trunc('day', now() at time zone 'America/New_York') + interval '20 hours', 'YYYY-MM-DD HH24:MI') end"
t "reminders (AA22): a visit tomorrow at 7:30, its 2 h reminder (5:30) can only move to 20:00 tonight: pending at 20:00 before then; from 20:00 kept as skipped 'no_time_before_visit', never sent at night" "$AA22" t
q "select public.zella_replace_reminders('${A}01', false, 'booked')" > /dev/null
t "reminders (AA22): planning again keeps exactly one 2 h reminder in the same state (no duplicate, none lost)" "$AA22" t

# ---- part 2: each automation uses its window, at the same instant for New York, Chicago and Los Angeles
same() { t "$1: New York, Chicago and Los Angeles at the same instant (and a customer in another zone) are each planned in their own window" "$2" "$3"; }
# (one transaction per check: now() is the same instant for every business and for the comparison)
same "missed-call callback (A2)" "select public.zella_create_callback(('${B}' || n)::uuid, '+155555501' || n || k, 'missed_call', 'normal', null, null, ('${K}' || n || k)::uuid)
          from generate_series(1, 3) n, generate_series(1, 2) k;
  select count(*) filter (where c.due_at = public.zella_contact_window('call', c.business_id, c.customer_id, now() + interval '5 minutes'))
    from public.callbacks c where c.business_id in ('${B}1','${B}2','${B}3') and c.reason = 'missed_call'" 6
same "lead call (A5)" "select public.zella_create_callback(('${B}' || n)::uuid, '+155555501' || n || '2', 'new_lead', 'normal', null, null, ('${K}' || n || '2')::uuid, null, null, 'ai', 'new_lead_callback')
          from generate_series(1, 3) n;
  select count(*) filter (where c.due_at = public.zella_contact_window('call', c.business_id, c.customer_id, now() + interval '5 minutes'))
    from public.callbacks c where c.business_id in ('${B}1','${B}2','${B}3') and c.reason = 'new_lead'" 3
t "a callback asked for at 23:00 the customer's time moves into the window and says so" \
  "select public.zella_create_callback('${B}1', '+15555550199', 'requested', 'normal', null, timestamptz '2027-01-13 07:00+00', '${K}12');
   select (c.due_at = public.zella_contact_window('call', c.business_id, c.customer_id, timestamptz '2027-01-13 07:00+00'))::text || '/' || (c.note is not null)::text
     from public.callbacks c where c.business_id = '${B}1' and c.reason = 'requested'" "true/true"
same "callback retry" "select public.zella_record_callback_attempt(c.id, 'no_answer') from public.callbacks c where c.business_id in ('${B}1','${B}2','${B}3') and c.reason = 'missed_call';
  select count(*) filter (where c.status = 'retry_scheduled' and c.due_at = public.zella_contact_window('call', c.business_id, c.customer_id, now() + interval '120 minutes'))
    from public.callbacks c where c.business_id in ('${B}1','${B}2','${B}3') and c.reason = 'missed_call'" 6
same "text after the last callback attempt (call_followup)" "select public.zella_record_callback_attempt(c.id, 'no_answer') from public.callbacks c where c.business_id in ('${B}1','${B}2','${B}3') and c.reason = 'missed_call';
  select count(*) filter (where f.due_at = public.zella_contact_window('call_followup', f.business_id, f.customer_id, now()))
    from public.followup_tasks f where f.kind = 'callback_sms' and f.business_id in ('${B}1','${B}2','${B}3')" 6
t "the owner note names the brand in full (NN-12)" "select count(*) from public.staff_notifications where business_id = '${B}1' and kind = 'callback_review' and body like 'Zella Voice tried %'" 2
q "insert into public.appointments (id, business_id, customer_id, staff_id, title, start_time, end_time, status)
   select ('${A}' || n || k)::uuid, ('${B}' || n)::uuid, ('${K}' || n || k)::uuid, ('e5000000-0000-0000-0000-00000000000' || n)::uuid, 'Visit',
          now() - interval '3 hours' - make_interval(hours => k * 2), now() - interval '2 hours' - make_interval(hours => k * 2), 'scheduled'
     from generate_series(1, 3) n, generate_series(1, 2) k" > /dev/null
same "no-show follow-up (A11)" "update public.appointments set status = 'no_show' where business_id in ('${B}1','${B}2','${B}3') and title = 'Visit' and customer_id::text like '%1';
  select count(*) filter (where f.due_at = public.zella_contact_window('service', f.business_id, f.customer_id, now() + interval '15 minutes', null, time '09:00', time '19:00'))
    from public.followup_tasks f where f.kind = 'no_show_follow_up' and f.business_id in ('${B}1','${B}2','${B}3')" 3
same "post-visit follow-up (A12)" "update public.appointments set status = 'completed' where business_id in ('${B}1','${B}2','${B}3') and title = 'Visit' and customer_id::text like '%2';
  select count(*) filter (where f.due_at = public.zella_contact_window('service', f.business_id, f.customer_id, now() + interval '24 hours'))
    from public.followup_tasks f where f.kind = 'post_appointment_follow_up' and f.business_id in ('${B}1','${B}2','${B}3')" 3
q "insert into public.waitlist_entries (business_id, customer_id, duration_minutes) select ('${B}' || n)::uuid, ('${K}' || n || '2')::uuid, 30 from generate_series(1, 3) n" > /dev/null
same "waitlist offer, slot within 24 h (A14)" "select sum(public.zella_offer_slot(('${B}' || n)::uuid, now() + interval '20 hours', now() + interval '21 hours', null)) from generate_series(1, 3) n;
  select count(*) filter (where f.due_at = public.zella_contact_window('offer', f.business_id, f.customer_id, now()) and e.offer_expires_at = f.due_at + interval '30 minutes')
    from public.followup_tasks f join public.waitlist_entries e on e.id = f.entity_ref where f.kind = 'waitlist_offer' and f.business_id in ('${B}1','${B}2','${B}3')" 3
q "update public.waitlist_entries set status = 'waiting', offered_start = null, offered_end = null, offer_expires_at = null where business_id in ('${B}1','${B}2','${B}3');
   update public.followup_tasks set status = 'cancelled' where kind = 'waitlist_offer'" > /dev/null
same "waitlist offer, slot more than 24 h away" "select sum(public.zella_offer_slot(('${B}' || n)::uuid, now() + interval '3 days', now() + interval '3 days 1 hour', null)) from generate_series(1, 3) n;
  select count(*) filter (where f.due_at = public.zella_contact_window('service', f.business_id, f.customer_id, now()) and e.offer_expires_at = f.due_at + interval '30 minutes')
    from public.followup_tasks f join public.waitlist_entries e on e.id = f.entity_ref where f.kind = 'waitlist_offer' and f.status = 'pending' and f.business_id in ('${B}1','${B}2','${B}3')" 3
q "insert into public.quotes (business_id, customer_id, title, status, issued_at, follow_ups_sent, max_follow_ups, follow_up_every_days, next_follow_up_at)
   select ('${B}' || n)::uuid, ('${K}' || n || '2')::uuid, 'Quote', 'issued', now() - interval '3 days', 0, 3, 3, now() - interval '1 minute' from generate_series(1, 3) n" > /dev/null
same "quote follow-up" "select public.zella_queue_quote_followups();
  select count(*) filter (where f.due_at = public.zella_contact_window('service', f.business_id, f.customer_id, now())) from public.followup_tasks f where f.kind = 'quote_follow_up' and f.business_id in ('${B}1','${B}2','${B}3')" 3
q "update public.customers set lead_stage = 'lost', reactivate_after = now() - interval '1 day' where id::text like 'e2000000-%' and right(id::text, 2) in ('12', '22', '32')" > /dev/null
same "lead reactivation (marketing)" "select public.zella_queue_lead_reactivation(100);
  select count(*) filter (where f.due_at = public.zella_contact_window('marketing', f.business_id, f.customer_id, now())) from public.followup_tasks f where f.kind = 'lead_reactivation' and f.business_id in ('${B}1','${B}2','${B}3')" 3
q "insert into public.appointments (id, business_id, customer_id, staff_id, title, start_time, end_time, status)
   select ('${A}' || n || '9')::uuid, ('${B}' || n)::uuid, ('${K}' || n || '2')::uuid, ('e5000000-0000-0000-0000-00000000000' || n)::uuid, 'Later', now() + interval '2 days', now() + interval '2 days 1 hour', 'scheduled'
     from generate_series(1, 3) n; update public.appointments set booking_state = 'confirmed' where title = 'Later' and booking_state <> 'confirmed'" > /dev/null
same "reschedule offer when staff are away" "select sum(public.zella_handle_staff_unavailable(('${B}' || n)::uuid, ('e5000000-0000-0000-0000-00000000000' || n)::uuid, now() + interval '1 day', now() + interval '3 days', 'away')) from generate_series(1, 3) n;
  select count(*) filter (where f.due_at = public.zella_contact_window('service', f.business_id, f.customer_id, now())) from public.followup_tasks f where f.kind = 'reschedule_offer' and f.business_id in ('${B}1','${B}2','${B}3')" 3
same "follow-up call retry (zella_complete_followup_task)" "update public.followup_tasks set channel = 'call', status = 'in_progress', attempts = 1, max_attempts = 3 where kind = 'reschedule_offer' and business_id in ('${B}1','${B}2','${B}3');
  select count(*) filter (where public.zella_complete_followup_task(f.id, 'no_answer', null, null, null, 120) = 'pending') from public.followup_tasks f where f.kind = 'reschedule_offer' and f.business_id in ('${B}1','${B}2','${B}3');
  select count(*) filter (where f.due_at = public.zella_contact_window('call', f.business_id, f.customer_id, now() + interval '120 minutes')) from public.followup_tasks f where f.kind = 'reschedule_offer' and f.business_id in ('${B}1','${B}2','${B}3')" 3
U=e4000000-0000-0000-0000-00000000000
q "insert into auth.users (id, email, invited_at) values ('${U}1','cw-owner1@example.com',now()); insert into public.business_members (business_id, user_id, role, status) values ('${B}1','${U}1','owner','active')" > /dev/null
as() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '${U}$1', 'role', 'authenticated', 'aal', 'aal2')::text, true); set local role authenticated; $2; commit;" 2>&1 | grep -v '^{"sub"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep . | tail -1; }
CB=$(q "select id from public.callbacks where business_id = '${B}1' and customer_id = '${K}12' and reason = 'requested'")
as 1 "select public.zella_reschedule_callback('$CB', timestamptz '2027-01-13 07:00+00')" > /dev/null
t "callback moved by a person (zella_reschedule_callback): 23:00 PST is moved into the window" "select due_at = public.zella_contact_window('call', business_id, customer_id, timestamptz '2027-01-13 07:00+00') from public.callbacks where id = '$CB'" t
as 1 "select public.zella_update_callback('$CB', null, null, timestamptz '2027-01-14 07:00+00')" > /dev/null
t "callback time changed by a person (zella_update_callback): moved into the window" "select due_at = public.zella_contact_window('call', business_id, customer_id, timestamptz '2027-01-14 07:00+00') from public.callbacks where id = '$CB'" t

# ---- part 3: the final check at hand-over, with zones where it is day or night right now
ZONES="array['Etc/GMT+12','Etc/GMT+11','Etc/GMT+10','Etc/GMT+9','Etc/GMT+8','Etc/GMT+7','Etc/GMT+6','Etc/GMT+5','Etc/GMT+4','Etc/GMT+3','Etc/GMT+2','Etc/GMT+1','Etc/GMT','Etc/GMT-1','Etc/GMT-2','Etc/GMT-3','Etc/GMT-4','Etc/GMT-5','Etc/GMT-6','Etc/GMT-7','Etc/GMT-8','Etc/GMT-9','Etc/GMT-10','Etc/GMT-11','Etc/GMT-12','Etc/GMT-13','Etc/GMT-14']"
# pick <instant>: a day zone (10:00-16:59 there) and a night zone (22:00-05:59), chosen together as the nearest pair,
# so the day business's 09:00-19:00 always meets the night customer's 07:00-21:00 (zones 12 or more hours apart never
# meet: that is AA26, tested below with fixed zones). The database's clock can't be moved and these claims read it
# directly, so the zones follow it instead. Picking the day zone first and its nearest night zone after left the two
# 12 hours apart from 18:00 to 22:59 UTC, and the night-customer checks then failed (QA-2, DB-10, COM-3).
pick() { echo "select d.z d, n.z n from unnest($ZONES) with ordinality d(z, i), unnest($ZONES) with ordinality n(z, j)
   where extract(hour from $1 at time zone d.z) between 10 and 16 and extract(hour from $1 at time zone n.z) in (22, 23, 0, 1, 2, 3, 4, 5)
   order by abs(extract(epoch from ($1 at time zone n.z) - ($1 at time zone d.z))), d.i, n.j limit 1"; }
t "zone pick: at every minute of a day there is a pair, and the day business's 09:00-19:00 meets the night customer's 07:00-21:00 (same result at any time of day)" \
  "select count(p.d) || '/' || count(*) filter (where not exists (select 1 from generate_series(0, 24) h
     where extract(hour from (m.t + make_interval(hours => h)) at time zone p.d) between 9 and 18 and extract(hour from (m.t + make_interval(hours => h)) at time zone p.n) between 7 and 20))
   from generate_series(timestamptz '2027-01-12 00:00+00', timestamptz '2027-01-12 23:59+00', interval '1 minute') m(t) left join lateral ($(pick m.t)) p on true" "1440/0"
read -r DAY NIGHT <<< "$(q "select d || ' ' || n from ($(pick 'now()')) p")"   # one reading of the clock for both
q "update public.businesses set timezone = '$DAY' where id = '${B}6'; update public.businesses set timezone = '$NIGHT' where id = '${B}7';
   update public.customers set timezone = '$NIGHT' where id = '${K}62'; update public.customers set timezone = null where id in ('${K}61', '${K}71', '${K}72')" > /dev/null
q "update public.followup_tasks set status = 'cancelled' where business_id in ('${B}6', '${B}7')" > /dev/null
# task <business digit><customer digit> <kind> <channel> -> its id; due a minute ago, as if the worker were late
task() { q "insert into public.followup_tasks (business_id, customer_id, kind, channel, due_at, max_attempts) values ('${B}${1:0:1}', '${K}$1', '$2', '$3', now() - interval '1 minute', 2) returning id"; }
st() { q "select status || '/' || case when due_at > now() then 'later' else 'now' end from public.followup_tasks where id = '$1'"; }
claimed() { q "select count(*) from jsonb_array_elements($1) x where x->>'task_id' = '$2' or x->>'id' = '$2' or x->>'callback_id' = '$2'"; }
for kind in welcome_new_customer service_due record_status_update feedback_request lead_follow_up lead_reactivation cross_sell; do
  for ch in sms email; do
    q "delete from public.followup_tasks where business_id in ('${B}6', '${B}7') and kind = '$kind'" > /dev/null   # one check-in per visit (COM-4) would skip the second channel's
    d=$(task 61 $kind $ch); n=$(task 71 $kind $ch); c=$(task 62 $kind $ch)
    R=$(q "select public.zella_claim_followup_$([ $ch = sms ] && echo texts || echo emails)_base(50, array['$kind'])")
    [ "$(st $d)" = "in_progress/now" ] && ok "$kind by $ch: daytime for the business and the customer: handed to n8n" || bad "$kind $ch day: $(st $d)"
    [ "$(st $n)/$(claimed "'$R'::jsonb" $n)" = "pending/later/0" ] && ok "$kind by $ch: night on the business's clock: not sent, moved to its next window (pending, not dropped)" || bad "$kind $ch night business: $(st $n)"
    [ "$(st $c)/$(claimed "'$R'::jsonb" $c)" = "pending/later/0" ] && ok "$kind by $ch: daytime business, night for the customer (zone known): moved, not sent" || bad "$kind $ch night customer: $(st $c)"
    t "$kind by $ch: the moved time is exactly the window" "select due_at = public.zella_contact_window(public.zella_contact_class('$ch', kind), business_id, customer_id, due_at) and due_at > now() from public.followup_tasks where id = '$n'" t
  done
done
for kind in reply_help reply_after_hours; do
  n=$(task 71 $kind sms); q "select public.zella_claim_followup_texts_base(50, array['$kind'])" > /dev/null
  [ "$(st $n)" = "in_progress/now" ] && ok "$kind: a reply goes at once, at night too (COM-3)" || bad "$kind: $(st $n)"
done
c=$(task 62 welcome_new_customer sms); q "update public.followup_tasks set due_at = now() - interval '1 minute' where id = '$c'; update public.customers set timezone = '$DAY' where id = '${K}62'" > /dev/null
t "the payload carries the customer's own zone when known" "select x->'customer'->>'timezone' from jsonb_array_elements(public.zella_claim_followup_texts_base(50, array['welcome_new_customer'])) x where x->>'task_id' = '$c'" "$DAY"
q "update public.customers set timezone = '$NIGHT' where id = '${K}62'" > /dev/null
# waitlist offers at hand-over
q "insert into public.waitlist_entries (id, business_id, customer_id, duration_minutes, status, offered_start, offered_end, offer_expires_at) values
   ('e6000000-0000-0000-0000-000000000071', '${B}7', '${K}71', 30, 'offered', now() + interval '20 hours', now() + interval '21 hours', now() + interval '29 minutes'),
   ('e6000000-0000-0000-0000-000000000062', '${B}6', '${K}62', 30, 'offered', now() + interval '20 hours', now() + interval '21 hours', now() + interval '29 minutes')" > /dev/null
wl() { q "insert into public.followup_tasks (business_id, customer_id, kind, channel, due_at, max_attempts, entity_ref) values ('${B}${1:0:1}', '${K}$1', 'waitlist_offer', 'sms', now() - interval '1 minute', 1, 'e6000000-0000-0000-0000-0000000000$1') returning id"; }
n=$(wl 71); c=$(wl 62); q "select public.zella_claim_followup_texts_base(50, array['waitlist_offer'])" > /dev/null
t "waitlist offer, slot within 24 h, at night on the business's clock, customer's zone unknown: waits for 07:00 business time, not sent; its time to answer moves with it" \
  "select f.status || '/' || to_char(f.due_at at time zone '$NIGHT', 'HH24:MI') || '/' || (e.offer_expires_at > f.due_at) from public.followup_tasks f join public.waitlist_entries e on e.id = f.entity_ref where f.id = '$n'" "pending/07:00/true"
t "waitlist offer, the customer's night: moved, and its time to answer moves with it (it never expires unsent)" \
  "select f.status || '/' || (f.due_at > now()) || '/' || (e.offer_expires_at > f.due_at) from public.followup_tasks f join public.waitlist_entries e on e.id = f.entity_ref where f.id = '$c'" "pending/true/true"
t "waitlist offer: the expiry job leaves the moved offer alone" "select public.zella_expire_waitlist_offers(); select status from public.waitlist_entries where id = 'e6000000-0000-0000-0000-000000000062'" offered
# calls at hand-over
q "update public.callbacks set status = 'cancelled' where business_id in ('${B}6', '${B}7')" > /dev/null
cb() { q "insert into public.callbacks (business_id, customer_id, reason, priority, status, contact_number, due_at, auto_call, max_attempts, retry_delay_minutes, created_by)
           values ('${B}${1:0:1}', '${K}$1', 'missed_call', 'normal', 'scheduled', '+155555501$1', now() - interval '1 minute', true, 3, 120, 'ai') returning id"; }
d=$(cb 61); n=$(cb 71); c=$(cb 62); R=$(q "select public.zella_claim_callbacks(50)")
t "missed-call callback, daytime: called" "select status from public.callbacks where id = '$d'" in_progress
t "missed-call callback, night on the business's clock: waits for 08:00 (24/7 rule), not dropped" "select status || '/' || (due_at = public.zella_contact_window('call', business_id, customer_id, now())) || '/' || (due_at > now()) from public.callbacks where id = '$n'" "scheduled/true/true"
t "missed-call callback, the customer's night (US calling-time rules): waits, not dropped" "select status || '/' || (due_at > now()) from public.callbacks where id = '$c'" "scheduled/true"
for kind in no_show_follow_up quote_follow_up reschedule_offer; do
  d=$(task 61 $kind call); n=$(task 71 $kind call); q "select public.zella_claim_followup_calls(50, array['$kind'])" > /dev/null
  [ "$(st $d)/$(st $n)" = "in_progress/now/pending/later" ] && ok "$kind by call: daytime called, night moved to the calling window (not dropped)" || bad "$kind call: $(st $d)/$(st $n)"
done
# marketing refused at send time is moved, not skipped (row 15)
q "update public.businesses set timezone = '$NIGHT' where id = '${B}6';
   insert into public.platform_settings (key, value) values ('sms_marketing_allowed', 'true') on conflict (key) do update set value = excluded.value;
   insert into public.contact_consents (business_id, customer_id, channel, purpose, status, source) values ('${B}6', '${K}61', 'sms', 'marketing', 'opted_in', 'staff')" > /dev/null
t "lead reactivation text prepared outside 09:00-19:00: refused as outside_contact_hours, with the time it may go" \
  "select (public.zella_prepare_sms('${B}6', '${K}61', 'lead_reactivation', '{}', 'marketing') ->> 'reason') || '/' || ((public.zella_prepare_sms('${B}6', '${K}61', 'lead_reactivation', '{}', 'marketing') ->> 'retry_at')::timestamptz > now())" "outside_contact_hours/true"
m=$(task 61 lead_reactivation sms); q "update public.followup_tasks set status = 'in_progress', attempts = 1 where id = '$m'" > /dev/null
t "lead reactivation: n8n's skip with that reason moves the text back to pending at its next allowed time (AUT-4)" \
  "select public.zella_skip_followup_task('$m', 'outside_contact_hours'); select status || '/' || (due_at > now()) || '/' || attempts from public.followup_tasks where id = '$m'" "pending/true/0"
t "any other skip reason still skips" "select public.zella_skip_followup_task('$d', 'no_consent'); select status from public.followup_tasks where id = '$d'" skipped
q "update public.businesses set timezone = '$DAY' where id = '${B}6'" > /dev/null
# reminders at hand-over: the business's clock now (AA21)
q "insert into public.automations (business_id, name, trigger_type, status, trigger_config) values ('${B}7', 'Reminders', 'appointment_reminder', 'active', '{\"hours_before\": [24], \"channel\": \"sms\"}')" > /dev/null
q "insert into public.appointments (id, business_id, customer_id, title, start_time, end_time, status) values ('${A}71', '${B}7', '${K}71', 'Far', now() + interval '3 days', now() + interval '3 days 1 hour', 'scheduled');
   update public.appointment_reminders set status = 'cancelled' where appointment_id = '${A}71';
   insert into public.appointment_reminders (business_id, appointment_id, customer_id, kind, hours_before, reason, due_at, channel) values ('${B}7', '${A}71', '${K}71', 'reminder', 24, 'late', now() - interval '1 minute', 'sms')" > /dev/null
q "select public.zella_claim_reminders(50, 'sms')" > /dev/null
t "appointment reminder, night on the business's clock: waits for 07:00 there, not sent" "select status || '/' || to_char(due_at at time zone '$NIGHT', 'HH24:MI') from public.appointment_reminders where appointment_id = '${A}71' and reason = 'late'" "pending/07:00"

# ---- AA25: replies to the customer's own message and confirmations of a booking they just made go at once, any hour
q "update public.customers set timezone = '$NIGHT' where id = '${K}72'" > /dev/null
r=$(task 72 reply_help sms)
t "reply (AA25): the customer texts at $(q "select to_char(now() at time zone '$NIGHT', 'HH24:MI')") their time (zone known, night): the reply goes at once" \
  "select public.zella_claim_followup_texts_base(50, array['reply_help']); select status from public.followup_tasks where id = '$r'" in_progress
q "insert into public.automations (business_id, name, trigger_type, status, trigger_config) values ('${B}7', 'Confirmations', 'appointment_confirmation', 'active', '{\"channel\": \"sms\"}')
   on conflict do nothing;
   insert into public.appointments (id, business_id, customer_id, title, start_time, end_time, status) values ('${A}72', '${B}7', '${K}72', 'Night booking', now() + interval '2 days', now() + interval '2 days 1 hour', 'scheduled');
   update public.appointment_reminders set status = 'cancelled' where appointment_id = '${A}72';
   insert into public.appointment_reminders (business_id, appointment_id, customer_id, kind, reason, due_at, channel) values ('${B}7', '${A}72', '${K}72', 'confirmation', 'booked', now() - interval '1 minute', 'sms')" > /dev/null
t "booking confirmation (AA25): booked by the customer at night their time: confirmed at once" \
  "select public.zella_claim_reminders(50, 'sms'); select status from public.appointment_reminders where appointment_id = '${A}72' and kind = 'confirmation' and reason = 'booked'" sending

# ---- AA26: hours that never overlap the customer's 07:00-21:00: no automated contact, skipped "no allowed time", one staff task
q "update public.businesses set timezone = 'Etc/GMT+12' where id = '${B}7'; update public.customers set timezone = 'Etc/GMT' where id = '${K}71'" > /dev/null
t "no allowed time (AA26): service hours 09:00-19:00 at UTC-12 never meet 07:00-21:00 in UTC: zella_contact_next says none" \
  "select public.zella_contact_next('service', '${B}7', '${K}71', timestamptz '2027-01-12 13:00+00') is null and public.zella_contact_window('service', '${B}7', '${K}71', timestamptz '2027-01-12 13:00+00') = timestamptz '2027-01-12 13:00+00'" t
n=$(task 71 welcome_new_customer sms); e=$(task 71 service_due email)
q "select public.zella_claim_followup_texts_base(50, array['welcome_new_customer']); select public.zella_claim_followup_emails_base(50, array['service_due'])" > /dev/null
t "no allowed time (AA26): the text and the email end as skipped 'no_allowed_time', never sent" \
  "select string_agg(status || '/' || outcome, ',' order by kind desc) from public.followup_tasks where id in ('$n', '$e')" "skipped/no_allowed_time,skipped/no_allowed_time"
t "no allowed time (AA26): one staff task for each item" "select count(*) from public.crm_tasks where kind = 'no_allowed_time' and entity_id in ('$n', '$e') and status = 'open'" 2
t "no allowed time (AA26): asking again never makes a second task" \
  "select public.zella_contact_no_time('${B}7', '${K}71', '$n', 'welcome'); select count(*) from public.crm_tasks where kind = 'no_allowed_time' and entity_id = '$n'" 1
q "update public.customers set timezone = 'Asia/Tokyo' where id = '${K}52'" > /dev/null
c=$(q "insert into public.callbacks (business_id, customer_id, reason, priority, status, contact_number, due_at, auto_call, max_attempts, retry_delay_minutes, created_by)
       values ('${B}5', '${K}52', 'missed_call', 'normal', 'scheduled', '+15555550152', now() - interval '1 minute', true, 3, 120, 'ai') returning id")
t "no allowed time (AA26): open 10:00-18:00 in New York, customer in Tokyo (calls 08:00-21:00 there): no automated call, handed to staff with one task" \
  "select public.zella_claim_callbacks(50); select status || '/' || outcome || '/' || auto_call || '/' || (select count(*) from public.crm_tasks where entity_id = '$c' and kind = 'no_allowed_time') from public.callbacks where id = '$c'" "needs_review/no_allowed_time/false/1"
m=$(task 71 lead_reactivation sms); q "update public.followup_tasks set status = 'in_progress' where id = '$m'" > /dev/null
t "no allowed time (AA26): a marketing text n8n hands back as outside_contact_hours is skipped with the reason and a task, not moved forever" \
  "select public.zella_skip_followup_task('$m', 'outside_contact_hours'); select status || '/' || outcome || '/' || (select count(*) from public.crm_tasks where entity_id = '$m') from public.followup_tasks where id = '$m'" "skipped/no_allowed_time/1"

# ---- review of PR #190: waitlist offers end at the slot's start, and stay inside their business (TEN-3)
q "update public.businesses set timezone = '$DAY' where id = '${B}6'; update public.customers set timezone = '$NIGHT' where id = '${K}62'; update public.customers set timezone = null where id = '${K}61'" > /dev/null
# wle <business n> <customer nk> <title> <slot starts in> <time to answer ends in>: an open offer; wlt: its text, due a minute ago
wle() { q "insert into public.waitlist_entries (business_id, customer_id, title, duration_minutes, status, offered_start, offered_end, offer_expires_at)
           values ('${B}$1', '${K}$2', '$3', 30, 'offered', now() + interval '$4', now() + interval '$4' + interval '30 minutes', now() + interval '$5') returning id"; }
wlt() { q "insert into public.followup_tasks (business_id, customer_id, kind, channel, due_at, max_attempts, entity_ref)
           values ('${B}$1', '${K}$2', 'waitlist_offer', 'sms', now() - interval '1 minute', 1, '$3') returning id"; }
claimtexts() { q "select public.zella_claim_followup_texts_base(50, array['waitlist_offer'])"; }
e=$(wle 6 61 'Started' '-5 minutes' '20 minutes'); w=$(wlt 6 61 $e); R=$(claimtexts)
t "waitlist offer whose slot has already started at hand-over: skipped 'offer_no_longer_open', never sent" \
  "select status || '/' || outcome from public.followup_tasks where id = '$w'" "skipped/offer_no_longer_open"
[ "$(claimed "'$R'::jsonb" $w)" = 0 ] && ok "... and n8n was not given it" || bad "started slot handed to n8n"
e=$(wle 6 62 'Soon' '45 minutes' '60 minutes'); w=$(wlt 6 62 $e); R=$(claimtexts)
t "waitlist offer that could only go after the slot starts (the customer's night lasts past it): skipped, not moved past the slot" \
  "select status || '/' || outcome || '/' || (due_at < now()) from public.followup_tasks where id = '$w'" "skipped/offer_no_longer_open/true"
e=$(wle 6 61 'Capped' '10 minutes' '15 minutes'); q "update public.followup_tasks set due_at = now() - interval '25 minutes' where id = '$(wlt 6 61 $e)'" > /dev/null
R=$(claimtexts)
t "waitlist offer sent 10 minutes before its slot: the 40 minutes to answer restarted at sending end at the slot's start" \
  "select (offer_expires_at = offered_start) from public.waitlist_entries where id = '$e'" t
t "... and the text tells the customer that same deadline" \
  "select (x->'offer'->>'expires_at')::timestamptz = e.offered_start from jsonb_array_elements('$R'::jsonb) x join public.waitlist_entries e on e.id = (x->>'entity_ref')::uuid where e.id = '$e'" t
e=$(wle 7 71 'Other business' '3 hours' '30 minutes'); before=$(q "select offer_expires_at from public.waitlist_entries where id = '$e'")
w=$(wlt 6 61 $e); R=$(claimtexts)
t "cross-business (TEN-3): a waitlist text of business 6 naming business 7's offer is skipped, never sent" \
  "select status || '/' || outcome from public.followup_tasks where id = '$w'" "skipped/offer_no_longer_open"
[ "$(claimed "'$R'::jsonb" $w)" = 0 ] && ok "cross-business: n8n got nothing of the other business's offer" || bad "cross-business offer handed to n8n"
t "cross-business: the other business's offer is untouched (its time to answer not moved)" \
  "select offer_expires_at = '$before'::timestamptz and status = 'offered' from public.waitlist_entries where id = '$e'" t

# ---- review of PR #190: zella_offer_slot counts an offer only when it is made
q "update public.waitlist_entries set status = 'removed' where business_id = '${B}6' and status in ('waiting', 'offered');
   update public.followup_tasks set status = 'cancelled' where business_id = '${B}6' and kind = 'waitlist_offer' and status in ('pending', 'in_progress')" > /dev/null
q "insert into public.waitlist_entries (business_id, customer_id, title, duration_minutes, status, created_at) values
     ('${B}6', '${K}62', 'Night first', 30, 'waiting', now() - interval '2 days'), ('${B}6', '${K}61', 'Day second', 30, 'waiting', now() - interval '1 day')" > /dev/null
n=$(q "select public.zella_offer_slot('${B}6', now() + interval '40 minutes', now() + interval '70 minutes', null)")
t "waitlist (offers: 1): the first in line can't be reached before the slot, so the offer goes to the next one" \
  "select '$n' || '/' || string_agg(title || ':' || status, ',' order by created_at) from public.waitlist_entries where business_id = '${B}6' and title in ('Night first', 'Day second')" \
  "1/Night first:waiting,Day second:offered"

# ---- review of PR #190: the no-show follow-up call keeps the automation's own window at queue time, claim and retry
t "no-show call window: a 16:00-18:00 window on a business with no hours set: due 10:15 is planned for 16:00" \
  "select to_char(public.zella_contact_window('call', '${B}1', '${K}11', timestamptz '2027-01-12 15:15+00', null, time '16:00', time '18:00') at time zone 'America/New_York', 'HH24:MI')" "16:00"
t "no-show call window: inside it, at once" \
  "select public.zella_contact_window('call', '${B}1', '${K}11', timestamptz '2027-01-12 21:30+00', null, time '16:00', time '18:00') = timestamptz '2027-01-12 21:30+00'" t
# B6 is in a zone where it is now 10:00-16:59; its window starts two hours on, for one hour
WS=$(q "select to_char(date_trunc('hour', now() at time zone '$DAY') + interval '2 hours', 'HH24:MI')"); WE=$(q "select to_char(date_trunc('hour', now() at time zone '$DAY') + interval '3 hours', 'HH24:MI')")
q "update public.automations set trigger_config = jsonb_build_object('channel', 'call', 'minutes_after', 15, 'window_start', '$WS', 'window_end', '$WE') where business_id = '${B}6' and trigger_type = 'no_show_follow_up'" > /dev/null
n=$(task 61 no_show_follow_up call); q "select public.zella_claim_followup_calls(50, array['no_show_follow_up'])" > /dev/null
t "no-show call window at claim: due now, outside the $WS-$WE window: not called, moved to $WS" \
  "select status || '/' || to_char(due_at at time zone '$DAY', 'HH24:MI') from public.followup_tasks where id = '$n'" "pending/$WS"
q "update public.followup_tasks set status = 'in_progress', attempts = 1, max_attempts = 3 where id = '$n'" > /dev/null
t "no-show call window at retry: no answer, try again in 5 minutes: waits for $WS" \
  "select public.zella_complete_followup_task('$n', 'no_answer', null, null, null, 5); select status || '/' || to_char(due_at at time zone '$DAY', 'HH24:MI') from public.followup_tasks where id = '$n'" "pending/$WS"

# ---- review of PR #190: work is never handed over before its window opens, not even by seconds
OPENS=$(q "select to_char((now() at time zone '$DAY') + interval '30 seconds', 'HH24:MI:SS')")
q "insert into public.business_hours (business_id, weekday, opens, closes) select '${B}6', d, time '$OPENS', time '23:59' from generate_series(0, 6) d" > /dev/null
q "update public.callbacks set status = 'cancelled' where business_id = '${B}6'" > /dev/null
c=$(cb 61); q "select public.zella_claim_callbacks(50)" > /dev/null
t "callback due 30 seconds before the business opens: not called yet, due at the opening" \
  "select status || '/' || (due_at > now()) || '/' || to_char(due_at at time zone '$DAY', 'HH24:MI:SS') from public.callbacks where id = '$c'" "scheduled/true/$OPENS"
q "delete from public.business_hours where business_id = '${B}6'" > /dev/null

# ---- review of PR #190: a business closed for longer than the search has no allowed time (no contact on a closed day)
q "insert into public.business_closures (business_id, starts_on, ends_on, label) values ('${B}5', '2027-02-01', '2027-05-31', 'Closed for the season')" > /dev/null
t "closed for 4 months (full-day closures): zella_contact_next finds no time for a call, not a time on a closed day" \
  "select public.zella_contact_next('call', '${B}5', '${K}51', timestamptz '2027-02-02 15:00+00') is null" t

# ---- review of PR #190: overlapping skips make one staff task
m=$(task 61 welcome_new_customer sms); q "update public.followup_tasks set status = 'in_progress', attempts = 1 where id = '$m'" > /dev/null
"${P[@]}" -c "begin; select public.zella_skip_followup_task('$m', 'no_allowed_time'); select pg_sleep(2); commit;" > /dev/null 2>&1 &
bg=$!; sleep 0.5
"${P[@]}" -c "select public.zella_skip_followup_task('$m', 'no_allowed_time')" > /dev/null 2>&1; fg_rc=$?
wait $bg; bg_rc=$?
[ $fg_rc -eq 0 ] && [ $bg_rc -eq 0 ] && ok "two overlapping 'no_allowed_time' reports: both calls succeed" || bad "overlapping skips: exit codes foreground $fg_rc, background $bg_rc"
t "two overlapping 'no_allowed_time' reports for one follow-up: one staff task, one skip" \
  "select (select count(*) from public.crm_tasks where entity_id = '$m' and kind = 'no_allowed_time') || '/' || status || '/' || outcome from public.followup_tasks where id = '$m'" "1/skipped/no_allowed_time"

# ---- second review of PR #190: a business open 24/7 still closes on its closure days (COM-3 calls in opening hours)
q "insert into public.business_closures (business_id, starts_on, ends_on, label) values ('${B}4', '2027-01-20', '2027-01-20', 'Closed')" > /dev/null
for c in call call_followup; do
  t "$c: business open 24/7 with a full-day closure: due at noon that day waits for 08:00 the next morning" \
    "select to_char(public.zella_contact_next('$c', '${B}4', '${K}41', timestamptz '2027-01-20 17:00+00') at time zone 'America/New_York', 'YYYY-MM-DD HH24:MI')" "2027-01-21 08:00"
done
t "call: business open 24/7, the day before its closure: at once (08:00-21:00 still applies)" \
  "select public.zella_contact_next('call', '${B}4', '${K}41', timestamptz '2027-01-19 17:00+00') = timestamptz '2027-01-19 17:00+00'" t
t "call: business open 24/7, 21:30 the evening before its closure: the morning after the closure, never on the closed day" \
  "select to_char(public.zella_contact_next('call', '${B}4', '${K}41', timestamptz '2027-01-20 02:30+00') at time zone 'America/New_York', 'YYYY-MM-DD HH24:MI')" "2027-01-21 08:00"

# ---- second review of PR #190: an automation's window only narrows 09:00-19:00 for service and marketing messages
for c in service marketing; do
  t "$c: an automation window of 06:00-20:00 is narrowed: 06:30 waits for 09:00" \
    "select to_char(public.zella_contact_window('$c', '${B}1', '${K}11', timestamptz '2027-01-12 11:30+00', null, time '06:00', time '20:00') at time zone 'America/New_York', 'YYYY-MM-DD HH24:MI')" "2027-01-12 09:00"
  t "$c: ... and 19:30 waits for 09:00 the next morning" \
    "select to_char(public.zella_contact_window('$c', '${B}1', '${K}11', timestamptz '2027-01-13 00:30+00', null, time '06:00', time '20:00') at time zone 'America/New_York', 'YYYY-MM-DD HH24:MI')" "2027-01-13 09:00"
done
t "service: a window entirely before 09:00 (06:00-08:00) falls back to 09:00-19:00, never 06:00" \
  "select to_char(public.zella_contact_window('service', '${B}1', '${K}11', timestamptz '2027-01-12 11:30+00', null, time '06:00', time '08:00') at time zone 'America/New_York', 'HH24:MI')" "09:00"

# ---- second review of PR #190: the no-show follow-up text and email keep the automation's own window at claim
q "update public.automations set trigger_config = jsonb_build_object('channel', 'sms', 'minutes_after', 15, 'window_start', '$WS', 'window_end', '$WE') where business_id = '${B}6' and trigger_type = 'no_show_follow_up'" > /dev/null
for ch in sms email; do
  q "update public.followup_tasks set status = 'cancelled' where business_id = '${B}6' and kind = 'no_show_follow_up' and status = 'pending'" > /dev/null
  n=$(task 61 no_show_follow_up $ch); R=$(q "select public.zella_claim_followup_$([ $ch = sms ] && echo texts || echo emails)_base(50, array['no_show_follow_up'])")
  t "no-show follow-up by $ch at claim: due now, outside the $WS-$WE window: not sent, moved to $WS" \
    "select status || '/' || to_char(due_at at time zone '$DAY', 'HH24:MI') || '/' || (select count(*) from jsonb_array_elements('$R'::jsonb) x where x->>'task_id' = '$n') from public.followup_tasks where id = '$n'" "pending/$WS/0"
done

# ---- second review of PR #190: an entry offered again never keeps its old offer's text waiting
q "update public.waitlist_entries set status = 'removed' where business_id = '${B}6' and status in ('waiting', 'offered');
   update public.followup_tasks set status = 'cancelled' where business_id = '${B}6' and kind = 'waitlist_offer' and status in ('pending', 'in_progress')" > /dev/null
e=$(q "insert into public.waitlist_entries (business_id, customer_id, title, duration_minutes, status) values ('${B}6', '${K}61', 'Re-offer', 30, 'waiting') returning id")
q "select public.zella_offer_slot('${B}6', now() + interval '3 days', now() + interval '3 days 1 hour', null)" > /dev/null
old=$(q "select id from public.followup_tasks where entity_ref = '$e' and kind = 'waitlist_offer' and status = 'pending'")
q "update public.waitlist_entries set offer_expires_at = now() - interval '1 minute' where id = '$e'; select public.zella_expire_waitlist_offers()" > /dev/null
q "select public.zella_offer_slot('${B}6', now() + interval '4 days', now() + interval '4 days 1 hour', null)" > /dev/null
t "waitlist: an entry offered again: its expired offer's text is cancelled ('offer_replaced'), one text waits for the new offer" \
  "select (select status || ':' || coalesce(outcome, '-') from public.followup_tasks where id = '$old') || '/' || (select count(*) from public.followup_tasks where entity_ref = '$e' and kind = 'waitlist_offer' and status = 'pending')
     || '/' || (select status from public.waitlist_entries where id = '$e')" "cancelled:offer_replaced/1/offered"

# ---- second review of PR #190: an offer whose slot starts while the claim waits for its lock is never handed over
q "update public.waitlist_entries set status = 'removed' where business_id = '${B}6' and status in ('waiting', 'offered');
   update public.followup_tasks set status = 'cancelled' where business_id = '${B}6' and kind = 'waitlist_offer' and status in ('pending', 'in_progress')" > /dev/null
e=$(wle 6 61 'Starts soon' '2 seconds' '1 minute'); w=$(wlt 6 61 "$e")
"${P[@]}" -c "begin; select 1 from public.waitlist_entries where id = '$e' for update; select pg_sleep(4); commit;" > /dev/null 2>&1 &
bg=$!; sleep 0.5
R=$(q "select public.zella_claim_followup_texts_base(50, array['waitlist_offer'])"); wait $bg
t "waitlist offer whose slot starts while the claim waits for the offer's lock: skipped 'offer_no_longer_open', never sent" \
  "select status || '/' || coalesce(outcome, '-') || '/' || (select count(*) from jsonb_array_elements('$R'::jsonb) x where x->>'task_id' = '$w') from public.followup_tasks where id = '$w'" "skipped/offer_no_longer_open/0"

# ---- second review of PR #190: after waiting for the offer's lock, the window is checked at the moment the claim got
# the lock, not when its transaction began (a wait across 21:00 in the customer's time would otherwise send at night).
# The database clock can't be moved to 21:00 on demand, so zella_contact_next is wrapped for this one check: the
# wrapper records the instant it was asked about and the claim transaction's start, then calls the real function.
NEXTSIG="public.zella_contact_next(text,uuid,uuid,timestamp with time zone,uuid,time without time zone,time without time zone)"
NEXTMD5=$(q "select md5(pg_get_functiondef('$NEXTSIG'::regprocedure))")
q "do \$\$ begin execute replace(pg_get_functiondef('$NEXTSIG'::regprocedure), 'FUNCTION public.zella_contact_next(', 'FUNCTION public.ztest_contact_next_orig('); end \$\$;
   create table if not exists public.ztest_next_at (asked timestamptz, tx timestamptz);
   create or replace function public.zella_contact_next(p_class text, p_business uuid, p_customer uuid, p_at timestamptz, p_location uuid default null, p_start time default null, p_end time default null)
   returns timestamptz language plpgsql volatile security definer set search_path = public as \$f\$
   begin insert into public.ztest_next_at values (p_at, now()); return public.ztest_contact_next_orig(p_class, p_business, p_customer, p_at, p_location, p_start, p_end); end \$f\$; select 1" > /dev/null
q "update public.waitlist_entries set status = 'removed' where business_id = '${B}6' and status in ('waiting', 'offered');
   update public.followup_tasks set status = 'cancelled' where business_id = '${B}6' and kind = 'waitlist_offer' and status in ('pending', 'in_progress')" > /dev/null
e=$(wle 6 61 'Lock wait' '3 hours' '1 hour'); w=$(wlt 6 61 "$e")
"${P[@]}" -c "begin; select 1 from public.waitlist_entries where id = '$e' for update; select pg_sleep(3); commit;" > /dev/null 2>&1 &
bg=$!; sleep 0.5
q "select public.zella_claim_followup_texts_base(50, array['waitlist_offer'])" > /dev/null; wait $bg
t "waitlist offer claimed after a 3 second lock wait: its window is checked at the moment after the lock, not the transaction's start" \
  "select count(*) from public.ztest_next_at where asked >= tx + interval '2 seconds'" 1
q "do \$\$ begin execute replace(pg_get_functiondef('public.ztest_contact_next_orig(text,uuid,uuid,timestamp with time zone,uuid,time without time zone,time without time zone)'::regprocedure), 'FUNCTION public.ztest_contact_next_orig(', 'FUNCTION public.zella_contact_next('); end \$\$;
   drop function public.ztest_contact_next_orig(text, uuid, uuid, timestamptz, uuid, time, time); drop table public.ztest_next_at; select 1" > /dev/null
t "zella_contact_next is put back exactly after that check" "select md5(pg_get_functiondef('$NEXTSIG'::regprocedure))" "$NEXTMD5"

PRIV=$(q "select count(*) from pg_proc p, unnest(array['anon','authenticated']) r where p.pronamespace = 'public'::regnamespace
  and p.proname in ('zella_subject_time_zone','zella_contact_class','zella_contact_next','zella_contact_window','zella_contact_no_time','zella_reminder_plan') and has_function_privilege(r, p.oid, 'execute')")
[ "$PRIV" = 0 ] && ok "signed-in and signed-out callers can run none of the new functions (SEC-7)" || bad "execute grants: $PRIV"
echo "$passes passed, $fails failed"
[ $fails -eq 0 ]
