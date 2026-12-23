#!/usr/bin/env bash
# "Today", days, weeks and months are the business's own, and the owner's scheduled notices arrive on the business's
# clock (owner decisions AA20, AA21, 2 Dec 2026; DB-10; A18): sql/zella_business_clock.sql.
# The database's clock can't be moved, so after the migration checks this test puts a test double in place of
# zella_business_local_now (the one function every changed rule reads the business's clock through): with the setting
# ztest.now it answers for that instant instead of now(). That lets each automation run at fixed instants: New York,
# Chicago and Los Angeles businesses at the same instant, the spring-forward and the fall-back weeks.
# Runs on production's state (tests/lib/build_live.sh) plus PR #168's pending migrations, sql/zella_live_switches.sql
# and sql/zella_contact_window.sql.
# Isolated server only, never production (QA-1); fake data only (SEC-4). Nothing is sent (NN-3).
#   tests/business_clock/run.sh            apply, roll back, apply again, then every behavior check
#   BEFORE=1 tests/business_clock/run.sh   the behavior checks without sql/zella_business_clock.sql (they should fail)
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433} ZPG_TEMPLATE=${ZPG_TEMPLATE:-ztzf_live}
DB=${ZTEST_DB:-ztzf_business_clock}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "${ZPG_HOST:-/var/lib/postgresql/zella-sec}" "${ZPG_PORT:-55433}" "$DB" || exit 1   # its own database: never another server's, never the shared template
# the base is production as it was just before this file (tests/lib/state_before.sh: the file is applied, so sql/MANIFEST
# up to it, rebuilt; a pending file would get production now plus the pending files before it;
# deploy queue repair, 15 Dec 2026: the files this suite once applied itself are in production since). base() builds it
# afresh each time, so no build before it (CodeAnt on #845)
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1" 2>&1 | sed -E 's/^ERROR: +([A-Za-z_:]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\|SQL statement\|NOTICE\)' | tail -1; }
fails=0; passes=0
ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
t() { local got; got=$(q "$2"); [ "$got" = "$3" ] && ok "$1" || bad "$1: got [$got] want [$3]"; }
run() { "${P[@]}" -f "$1" > /dev/null 2>&1; }
base() { "$REPO/tests/lib/state_before.sh" $DB zella_business_clock || { bad "the state before sql/zella_business_clock.sql"; echo "$passes passed, $fails failed"; exit 1; }; }

base
M="$REPO/sql/zella_business_clock.sql"; MRB="$REPO/sql/rollback/zella_business_clock_rollback.sql"
FP="select md5(string_agg(p.oid::regprocedure::text || ':' || md5(pg_get_functiondef(p.oid)), ',' order by p.oid::regprocedure::text))
      from pg_proc p where p.pronamespace = 'public'::regnamespace"
NEW="select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('zella_business_local_now', 'zella_business_today', 'zella_business_moment', 'zella_business_timezone_trg', 'zella_performance_review_range')"
if [ "${BEFORE:-}" != 1 ]; then
  before=$(q "$FP")
  run "$M" && [ "$(q "$NEW")" = 5 ] && ok "migration: applies (5 functions and a trigger added, 31 replaced)" || { bad "apply: $("${P[@]}" -f "$M" 2>&1 | grep -m1 ERROR)"; echo "$passes passed, $fails failed"; exit 1; }
  after=$(q "$FP")
  run "$M" && [ "$(q "$FP")" = "$after" ] && ok "migration: a second run changes nothing (DB-2)" || bad "second apply"
  err=$("${P[@]}" -f "$REPO/sql/rollback/zella_contact_window_rollback.sql" 2>&1); rc=$?
  # refused either way, nothing changed: DEPENDENT_FIRST, or ROLLBACK_DRIFT now that production changed what it made
  [ $rc -ne 0 ] && grep -qE 'DEPENDENT_FIRST|ROLLBACK_DRIFT' <<< "$err" && [ "$(q "$FP")" = "$after" ] && ok "migration: sql/zella_contact_window.sql can't be rolled back first (DEPENDENT_FIRST)" || bad "rollback order: $(echo "$err" | grep -m1 ERROR)"
  run "$MRB" && [ "$(q "$FP")" = "$before" ] && [ "$(q "select count(*) from pg_trigger where tgname = 'zella_business_timezone_check'")" = 0 ] \
    && ok "migration: the rollback puts back every function exactly (md5 of every public function) and drops the trigger (DB-4)" || bad "rollback: $("${P[@]}" -f "$MRB" 2>&1 | grep -m1 ERROR)"
  run "$MRB" && [ "$(q "$FP")" = "$before" ] && ok "migration: the rollback runs twice" || bad "second rollback"
  "${P[@]}" -c "create or replace function public.zella_send_gap_reports() returns integer language sql as 'select 0'" > /dev/null
  drifted=$(q "$FP"); err=$("${P[@]}" -f "$M" 2>&1); rc=$?
  [ $rc -ne 0 ] && grep -q 'VERSION_MISMATCH: public.zella_send_gap_reports() is not the version' <<< "$err" && [ "$(q "$FP")" = "$drifted" ] && [ "$(q "$NEW")" = 0 ] \
    && ok "migration: a drifted zella_send_gap_reports stops it (VERSION_MISMATCH), nothing changed (DB-3)" || bad "drift not refused or something changed: $(echo "$err" | grep -m1 ERROR)"
  base
  run "$M" && [ "$(q "$FP")" = "$after" ] && ok "migration: applies again after the rollback" || bad "re-apply"
fi
B=e1000000-0000-0000-0000-00000000000; K=e2000000-0000-0000-0000-0000000000; U=e4000000-0000-0000-0000-00000000000
"${P[@]}" -f "$REPO/tests/contact_window/fixture.sql" > /dev/null 2>&1 || { bad "fixture"; echo "$passes passed, $fails failed"; exit 1; }
q "insert into auth.users (id, email, invited_at) select ('${U}' || n)::uuid, 'bc-owner' || n || '@example.com', now() from generate_series(1, 3) n;
   insert into public.business_members (business_id, user_id, role, status) select ('${B}' || n)::uuid, ('${U}' || n)::uuid, 'owner', 'active' from generate_series(1, 3) n" > /dev/null

# ---- static: no rule the migration replaced still reads the UTC day, week or month
for f in zella_brain_context zella_approval_request zella_approval_decide zella_workflow_due zella_relationship_in_force zella_relationship_save \
         zella_consent_record zella_people_panel zella_add_business_closure zella_business_settings zella_claim_call_insights zella_spam_ai_eligible \
         zella_spam_reports_due zella_spam_save_report zella_check_kpis; do
  t "$f: no UTC current_date or date_trunc(day, week or month of now()) left (DB-10)" \
    "select count(*) from pg_proc where proname = '$f' and pronamespace = 'public'::regnamespace and (prosrc ~ 'current_date' or prosrc ~ 'date_trunc\(''(day|week|month)'', now\(\)\)')" 0
done
t "zella_today_operations: no UTC fallback (America/New_York, like every other function)" "select count(*) from pg_proc where proname = 'zella_today_operations' and prosrc ~ '''UTC'''" 0

# ---- the test double: zella_business_local_now answers for ztest.now when it is set (only for "now", never for a given time)
q "create or replace function public.zella_business_local_now(p_business uuid, p_at timestamptz default now(), p_location uuid default null) returns timestamp
   language sql stable security definer set search_path = public as \$\$
     select (case when p_at = now() then coalesce(nullif(current_setting('ztest.now', true), '')::timestamptz, now()) else p_at end)
            at time zone public.zella_subject_time_zone(p_business, p_location) \$\$" > /dev/null
# the notices a job posted in this run are stamped with the test's instant (created_at is the real clock's): SEEN keeps
# the notices that existed before the run, so only the new ones are stamped, whatever the real date is
SEEN="drop table if exists zseen; create temp table zseen as select id from public.staff_notifications;"
STAMP="update public.staff_notifications set created_at = current_setting('ztest.now')::timestamptz where id not in (select id from zseen)"
run_at() { echo "$SEEN set ztest.now = '$1+00'; select public.$2(); $STAMP;"; }
# as <owner n> <instant> <sql>: a signed-in owner of business n, at that instant
as() { "${P[@]}" -c "begin; set local ztest.now = '$2+00'; select set_config('request.jwt.claims', json_build_object('sub', '${U}$1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
  set local role authenticated; $3; commit;" 2>&1 | grep -v '^{"sub"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | tail -1; }

# ---- "today" (DB-10). 03:30Z on 12 Jan 2027: the UTC date is the 12th; it is still the 11th in New York, Chicago and LA
X="2027-01-12 03:30"
t "today: New York, Chicago and Los Angeles at the same instant are each on their own date (the 11th; UTC is the 12th)" \
  "set ztest.now = '$X+00'; select string_agg(public.zella_business_today(('${B}' || n)::uuid)::text, ',' order by n) from generate_series(1, 3) n" "2027-01-11,2027-01-11,2027-01-11"
t "today: at 05:30Z New York has moved to the 12th, Chicago and Los Angeles have not" \
  "set ztest.now = '2027-01-12 05:30+00'; select string_agg(public.zella_business_today(('${B}' || n)::uuid)::text, ',' order by n) from generate_series(1, 3) n" "2027-01-12,2027-01-11,2027-01-11"
# (the clock is set in its own statement before each question, never inside the expression that reads it)
t "today, spring forward: 04:30Z on 14 Mar 2027 is 23:30 EST on the 13th" "set ztest.now = '2027-03-14 04:30+00'; select public.zella_business_today('${B}1')" 2027-03-13
t "today, spring forward: 05:30Z is 00:30 on the 14th" "set ztest.now = '2027-03-14 05:30+00'; select public.zella_business_today('${B}1')" 2027-03-14
t "today, fall back: 03:30Z on 7 Nov 2027 is 23:30 EDT on the 6th" "set ztest.now = '2027-11-07 03:30+00'; select public.zella_business_today('${B}1')" 2027-11-06
t "today, fall back: 04:30Z is 00:30 on the 7th" "set ztest.now = '2027-11-07 04:30+00'; select public.zella_business_today('${B}1')" 2027-11-07
q "insert into public.business_closures (business_id, starts_on, ends_on, label) select ('${B}' || n)::uuid, date '2027-01-11', date '2027-01-11', 'Closed today' from generate_series(1, 3) n" > /dev/null
# the receptionist's closures come from zella_brain_closures(business, now()) since zella_closures_local_day (production),
# which reads the business's own date; this file leaves zella_brain_context as production has it. The test double
# above can't reach now() there, so the instants are given to zella_brain_closures directly (deploy queue repair)
t "receptionist's closures (zella_brain_context reads zella_brain_closures)" \
  "select count(*) from pg_proc where proname = 'zella_brain_context' and pronamespace = 'public'::regnamespace and prosrc like '%zella_brain_closures(p_business_id, now())%'" 1
t "receptionist's closures: at 19:30 PST a closure ending today is still told to the AI in New York, Chicago and Los Angeles (audit row 2)" \
  "select count(*) from generate_series(1, 3) n where public.zella_brain_closures(('${B}' || n)::uuid, '$X+00')::text like '%Closed today%'" 3
t "receptionist's closures: the next morning (New York 08:00) it is gone in New York" \
  "select count(*) from generate_series(1, 1) n where public.zella_brain_closures(('${B}' || n)::uuid, '2027-01-12 13:00+00')::text like '%Closed today%'" 0
[ "$(as 3 "$X" "select count(*) from jsonb_array_elements(public.zella_business_settings('${B}3') -> 'closures')")" = 1 ] && ok "business settings: Los Angeles at 19:30 lists today's closure" || bad "settings closures: $(as 3 "$X" "select public.zella_business_settings('${B}3') -> 'closures'")"
[ "$(as 1 "2027-01-12 15:00" "select public.zella_add_business_closure('${B}1', date '2027-01-12', date '2027-01-12', 'Today')" | grep -cE '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$')" = 1 ] \
  && [ "$(q "select count(*) from public.business_closures where business_id = '${B}1' and starts_on = date '2027-01-12' and label = 'Today'")" = 1 ] && [ "$(as 1 "2027-01-12 15:00" "select public.zella_add_business_closure('${B}1', date '2027-01-11', date '2027-01-11', 'Yesterday')")" = IN_THE_PAST ] \
  && ok "closures (zella_add_business_closure): today, local, is accepted; a closure that ended yesterday, local, is refused" || bad "add closure"
[ "$(as 3 "$X" "select public.zella_add_business_closure('${B}3', date '2027-01-11', date '2027-01-11', 'Tonight')" | grep -c -- -)" = 1 ] && ok "closures: Los Angeles at 19:30 on the 11th can still add a closure for the 11th (UTC is already the 12th)" || bad "add closure LA"
t "relationship in force (zella_relationship_in_force): valid until the 11th counts through 23:59 on the 11th, local" \
  "set ztest.now = '$X+00'; select public.zella_relationship_in_force(jsonb_populate_record(null::public.customer_relationships, jsonb_build_object('business_id', '${B}3', 'verified_at', now(), 'valid_until', '2027-01-11')))" t
t "relationship in force: ... and not on the 12th, local" \
  "set ztest.now = '2027-01-12 08:30+00'; select public.zella_relationship_in_force(jsonb_populate_record(null::public.customer_relationships, jsonb_build_object('business_id', '${B}3', 'verified_at', now(), 'valid_until', '2027-01-11')))" f

# ---- the business's time zone must be a real one (audit row 51)
t "business time zone: an unknown one is refused (BAD_TIMEZONE)" "update public.businesses set timezone = 'Mars/Olympus' where id = '${B}5' returning 'ok'" BAD_TIMEZONE
t "business time zone: blank is stored as unknown (the platform default is used)" "update public.businesses set timezone = '  ' where id = '${B}5' returning coalesce(timezone, 'null')" null
t "business time zone: a real one is kept" "update public.businesses set timezone = 'America/Chicago' where id = '${B}5' returning timezone" America/Chicago

# ---- owner-facing jobs: each acts for a business in that business's own hour
NOTE="select string_agg(right(business_id::text, 1), '' order by business_id) from public.staff_notifications where business_id in ('${B}1','${B}2','${B}3') and kind ="
# KPI check, "yesterday" is the business's own: 6 missed calls late on the 11th local (already the 12th in UTC)
q "insert into public.calls (business_id, direction, status, from_number, created_at)
   select ('${B}' || n)::uuid, 'inbound', 'missed', '+1555555019' || k, (timestamp '2027-01-11 23:30' at time zone (array['America/New_York','America/Chicago','America/Los_Angeles'])[n]) - make_interval(mins => k)
     from generate_series(1, 3) n, generate_series(1, 6) k" > /dev/null
t "KPI check (zella_check_kpis) at 13:00Z: New York (08:00) is told about yesterday's 6 missed calls; Chicago (07:00) and Los Angeles (05:00) not yet" \
  "$(run_at '2027-01-12 13:00' zella_check_kpis) $NOTE 'kpi_missed_calls'" 1
t "KPI check at 14:00Z: Chicago's 08:00, its own yesterday" "$(run_at '2027-01-12 14:00' zella_check_kpis) $NOTE 'kpi_missed_calls'" 12
t "KPI check at 16:00Z: Los Angeles's 08:00; each business told once (running the hour again adds nothing)" \
  "$(run_at '2027-01-12 16:00' zella_check_kpis) $(run_at '2027-01-12 16:00' zella_check_kpis) $NOTE 'kpi_missed_calls'" 123
t "KPI check: the old UTC day would have missed them (the calls are on the 12th in UTC)" \
  "select count(*) from public.calls where business_id = '${B}1' and status = 'missed' and (created_at at time zone 'UTC')::date = date '2027-01-12'" 6
# weekly review: Monday 00:00 local covers the business's own Monday-to-Sunday week; emailed from 08:00 local
q "insert into public.calls (business_id, direction, status, created_at)
   select ('${B}' || n)::uuid, 'inbound', 'completed', timestamp '2027-01-17 23:30' at time zone (array['America/New_York','America/Chicago','America/Los_Angeles'])[n] from generate_series(1, 3) n
   union all select ('${B}' || n)::uuid, 'inbound', 'completed', timestamp '2027-01-10 23:30' at time zone (array['America/New_York','America/Chicago','America/Los_Angeles'])[n] from generate_series(1, 3) n" > /dev/null
q "update public.businesses set onboarding_status = 'active' where id in ('${B}1','${B}2','${B}3')" > /dev/null
t "weekly review (zella_post_weekly_reviews) at Monday 05:00Z: New York's Monday 00:00 only (Chicago is still Sunday 23:00, Los Angeles 21:00)" \
  "$(run_at '2027-01-18 05:00' zella_post_weekly_reviews) $NOTE 'weekly_review'" 1
t "weekly review at 06:00Z and 08:00Z: Chicago, then Los Angeles; once each" \
  "$(run_at '2027-01-18 06:00' zella_post_weekly_reviews) $(run_at '2027-01-18 08:00' zella_post_weekly_reviews) $(run_at '2027-01-18 08:00' zella_post_weekly_reviews) $NOTE 'weekly_review'" 123
t "weekly review: it counts the business's own week: Monday the 11th (6 missed calls) to Sunday 23:30 local are in, the Sunday before is out (7 calls, each business)" \
  "select string_agg(split_part(body, ' ', 1), ',' order by business_id) from public.staff_notifications where business_id in ('${B}1','${B}2','${B}3') and kind = 'weekly_review'" "7,7,7"
t "weekly review email: held at New York's 00:00 (not claimed)" "set ztest.now = '2027-01-18 05:00+00'; select count(*) from jsonb_array_elements(public.zella_claim_notification_emails(50)) x where x->>'kind' = 'weekly_review'" 0
t "weekly review email: sent from 08:00 local (13:00Z: New York only)" "set ztest.now = '2027-01-18 13:00+00'; select string_agg(right(x->>'business_id', 1), '') from jsonb_array_elements(public.zella_claim_notification_emails(50)) x where x->>'kind' = 'weekly_review'" 1
q "delete from public.staff_notifications where kind = 'weekly_review'; delete from public.calls where business_id in ('${B}1','${B}2','${B}3') and status = 'completed'" > /dev/null
q "insert into public.calls (business_id, direction, status, created_at) values
   ('${B}1', 'inbound', 'completed', timestamptz '2027-03-08 05:30+00'), ('${B}1', 'inbound', 'completed', timestamptz '2027-03-08 04:30+00')" > /dev/null
t "weekly review, spring-forward week: Monday 15 Mar 00:00 EDT (04:00Z) covers from Monday 8 Mar 00:00 EST (05:00Z): 167 hours, 1 call" \
  "set ztest.now = '2027-03-15 04:00+00'; select public.zella_post_weekly_reviews(); select split_part(body, ' ', 1) from public.staff_notifications where business_id = '${B}1' and kind = 'weekly_review'" 1
q "delete from public.staff_notifications where kind = 'weekly_review'; delete from public.calls where business_id = '${B}1' and status = 'completed';
   insert into public.calls (business_id, direction, status, created_at) values
   ('${B}1', 'inbound', 'completed', timestamptz '2027-11-01 04:30+00'), ('${B}1', 'inbound', 'completed', timestamptz '2027-11-01 03:30+00')" > /dev/null
t "weekly review, fall-back week: Monday 8 Nov 00:00 EST (05:00Z) covers from Monday 1 Nov 00:00 EDT (04:00Z): 169 hours" \
  "set ztest.now = '2027-11-08 05:00+00'; select public.zella_post_weekly_reviews(); select split_part(body, ' ', 1) from public.staff_notifications where business_id = '${B}1' and kind = 'weekly_review'" 1
q "delete from public.staff_notifications where kind = 'weekly_review'; delete from public.calls where business_id = '${B}1' and status = 'completed';
   insert into public.calls (business_id, direction, status, created_at) values
   ('${B}1', 'inbound', 'completed', timestamptz '2027-01-18 05:15+00'), ('${B}1', 'inbound', 'completed', timestamptz '2027-01-18 05:20+00'),
   ('${B}1', 'inbound', 'completed', timestamptz '2027-01-25 05:15+00')" > /dev/null
t "weekly review run at 00:30 on Monday 25 Jan: the completed week, Monday 18 Jan 00:00 to 25 Jan 00:00 local: both calls at 00:15 and 00:20 on the 18th, not 00:15 on the 25th" \
  "set ztest.now = '2027-01-25 05:30+00'; select public.zella_post_weekly_reviews(); select split_part(body, ' ', 1) from public.staff_notifications where business_id = '${B}1' and kind = 'weekly_review'" 2
# knowledge gap report: Monday 08:00 local
q "insert into public.knowledge_gaps (business_id, question, question_key) select ('${B}' || n)::uuid, 'Do you park?', 'park' from generate_series(1, 3) n" > /dev/null
t "knowledge gap report (zella_send_gap_reports) at Monday 13:00Z: New York's 08:00 only" "set ztest.now = '2027-01-18 13:00+00'; select public.zella_send_gap_reports(); $NOTE 'knowledge_report'" 1
t "knowledge gap report: not on a Tuesday 08:00" "set ztest.now = '2027-01-19 14:00+00'; select public.zella_send_gap_reports(); $NOTE 'knowledge_report'" 1
t "knowledge gap report at Monday 14:00Z and 16:00Z: Chicago, then Los Angeles" \
  "set ztest.now = '2027-01-18 14:00+00'; select public.zella_send_gap_reports(); set ztest.now = '2027-01-18 16:00+00'; select public.zella_send_gap_reports(); $NOTE 'knowledge_report'" 123
# owner notices: 08:00 local
# each failed text went to its business's own customer (the dispatch destination rule, applied 8 Dec 2026)
q "insert into public.customers (business_id, first_name, phone) select ('${B}' || n)::uuid, 'Casey', '+1555055' || lpad((100 + n)::text, 4, '0') from generate_series(1, 3) n" > /dev/null
q "insert into public.sms_messages (business_id, customer_id, to_number, direction, status, created_at) select c.business_id, c.id, c.phone, 'outbound', 'failed', timestamp '2027-01-11 12:00' at time zone (array['America/New_York','America/Chicago','America/Los_Angeles'])[n] from generate_series(1, 3) n join public.customers c on c.business_id = ('${B}' || n)::uuid and c.phone like '+1555055%'" > /dev/null
t "failed messages notice (zella_notify_message_failures) at 13:00Z: New York's 08:00 only (was 23:00 EST)" "set ztest.now = '2027-01-12 13:00+00'; select public.zella_notify_message_failures(); $NOTE 'messages_failed'" 1
t "failed messages notice at 03:00Z (the old daily 04:00 UTC run would be 23:00 EST): nobody" "set ztest.now = '2027-01-13 04:00+00'; select public.zella_notify_message_failures(); $NOTE 'messages_failed'" 1
t "failed messages notice at 14:00Z and 16:00Z: Chicago, then Los Angeles" \
  "set ztest.now = '2027-01-12 14:00+00'; select public.zella_notify_message_failures(); set ztest.now = '2027-01-12 16:00+00'; select public.zella_notify_message_failures(); $NOTE 'messages_failed'" 123
# fall back: the 08:00 runs on 6 and 7 Nov 2027 are 25 hours apart; a failure at 08:30 EDT on the 6th is in the 7th's notice
q "delete from public.staff_notifications where business_id = '${B}1' and kind = 'messages_failed';
   insert into public.sms_messages (business_id, customer_id, to_number, direction, status, created_at) select c.business_id, c.id, c.phone, 'outbound', 'failed', v.t
     from public.customers c, (values (timestamptz '2027-11-06 12:30+00'), (timestamptz '2027-11-06 11:30+00')) v(t) where c.business_id = '${B}1' and c.phone like '+1555055%'" > /dev/null
t "failed messages notice, fall-back week: 08:00 EST on 7 Nov counts from 08:00 EDT on the 6th (25 hours): the 08:30 EDT failure is in, the 07:30 EDT one was the 6th's" \
  "set ztest.now = '2027-11-07 13:00+00'; select public.zella_notify_message_failures(); select title from public.staff_notifications where business_id = '${B}1' and kind = 'messages_failed'" "1 message could not be sent"
# the same in a fall-back week already past on the real clock (1 Nov 2026): every bound of the scan follows the
# business's clock, so the check holds whatever the real date is
q "delete from public.staff_notifications where business_id = '${B}1' and kind = 'messages_failed';
   insert into public.sms_messages (business_id, customer_id, to_number, direction, status, created_at) select c.business_id, c.id, c.phone, 'outbound', 'failed', v.t
     from public.customers c, (values (timestamptz '2026-10-31 12:30+00'), (timestamptz '2026-10-31 11:30+00')) v(t) where c.business_id = '${B}1' and c.phone like '+1555055%'" > /dev/null
t "failed messages notice, fall-back week of 2026 (before the real date): 08:00 EST on 1 Nov counts the 08:30 EDT failure of 31 Oct" \
  "set ztest.now = '2026-11-01 13:00+00'; select public.zella_notify_message_failures(); select title from public.staff_notifications where business_id = '${B}1' and kind = 'messages_failed'" "1 message could not be sent"
q "update public.businesses set onboarding_status = 'business_info', created_at = now() - interval '10 days' where id in ('${B}1','${B}2','${B}3')" > /dev/null
t "setup incomplete notice (zella_check_setup_incomplete) at 14:00Z: Chicago's 08:00 only" "set ztest.now = '2027-01-12 14:00+00'; select public.zella_check_setup_incomplete(); $NOTE 'setup_incomplete'" 2
q "update public.businesses set onboarding_status = 'active' where id in ('${B}1','${B}2','${B}3')" > /dev/null
IRN="select coalesce(string_agg(right(business_id::text, 1) || ':' || (body like 'Zella Voice works best%')::text, '' order by business_id), '-') from public.staff_notifications where business_id in ('${B}1','${B}2','${B}3') and kind = 'integration_reminder'"
t "integration reminder (zella_remind_integrations) at Monday 12:00Z: nobody yet (New York is at 07:00)" "$(run_at '2027-01-18 12:00' zella_remind_integrations) $IRN" "-"
t "integration reminder at Monday 13:00Z: New York's 08:00 only; brand in full (NN-12)" "$(run_at '2027-01-18 13:00' zella_remind_integrations) $IRN" "1:true"
t "integration reminder at Monday 16:00Z: Chicago (10:00) and Los Angeles (08:00) too; New York not again" "$(run_at '2027-01-18 16:00' zella_remind_integrations) $IRN" "1:true2:true3:true"
# once per the business's own week: Los Angeles on Monday 8 Mar 2027 (08:00 PST, 16:00Z) and Monday 15 Mar (08:00 PDT,
# 15:00Z, 167 hours later, after the clocks change): both weeks get their reminder; a second run in a week doesn't
IRSTAMP="update public.staff_notifications set created_at = current_setting('ztest.now')::timestamptz
          where kind = 'integration_reminder' and id not in (select id from zseen)"
q "update public.staff_notifications set created_at = timestamptz '2027-01-18 16:00+00' where business_id = '${B}3' and kind = 'integration_reminder'" > /dev/null   # the one above, at its instant
t "integration reminder: Monday 8 Mar, 08:00 PST in Los Angeles: sent" "$SEEN set ztest.now = '2027-03-08 16:00+00'; select public.zella_remind_integrations(); $IRSTAMP; select count(*) from public.staff_notifications where business_id = '${B}3' and kind = 'integration_reminder' and created_at = timestamptz '2027-03-08 16:00+00'" 1
t "integration reminder: the next Monday, 08:00 PDT (167 hours later): sent again, its own week" "$SEEN set ztest.now = '2027-03-15 15:00+00'; select public.zella_remind_integrations(); $IRSTAMP; select count(*) from public.staff_notifications where business_id = '${B}3' and kind = 'integration_reminder' and created_at = timestamptz '2027-03-15 15:00+00'" 1
t "integration reminder: a second run in the same local week sends nothing" "set ztest.now = '2027-03-15 15:30+00'; select public.zella_remind_integrations()" 0
# a failed or missed Monday 08:00 run is made up later in the same local week, in the business's daytime (08:00-20:59)
IR3="select count(*) from public.staff_notifications where business_id = '${B}3' and kind = 'integration_reminder' and created_at = current_setting('ztest.now')::timestamptz"
t "integration reminder: Monday 22 Mar at 07:00 PDT in Los Angeles: not yet" "$SEEN set ztest.now = '2027-03-22 14:00+00'; select public.zella_remind_integrations(); $IRSTAMP; $IR3" 0
t "integration reminder: the 08:00 run failed; at 09:00 PDT the week's reminder is still sent" "$SEEN set ztest.now = '2027-03-22 16:00+00'; select public.zella_remind_integrations(); $IRSTAMP; $IR3" 1
t "integration reminder: a week whose Monday was missed: Tuesday 03:00 PDT, the business's night: not sent" "$SEEN set ztest.now = '2027-03-30 10:00+00'; select public.zella_remind_integrations(); $IRSTAMP; $IR3" 0
t "integration reminder: ... Tuesday 09:00 PDT: sent, once that week" "$SEEN set ztest.now = '2027-03-30 16:00+00'; select public.zella_remind_integrations(); $IRSTAMP; $IR3" 1
for f in zella_check_trials zella_check_renewals zella_check_data_rights_due zella_remind_reconnects; do
  t "$f: acts only in the business's own 08:00 (its loop reads zella_business_local_now)" \
    "select count(*) from pg_proc where proname = '$f' and prosrc ~ 'extract\(hour from public.zella_business_local_now\([a-z_.]+\)\) = 8'" 1
done
t "data-rights notice: 'Due Mon DD' in the business's zone (audit row 44)" "select count(*) from pg_proc where proname = 'zella_check_data_rights_due' and prosrc ~ 'to_char\(public.zella_business_local_now\(r.business_id, r.due_at\)'" 1
# spam weekly report: the business's own week, due Monday 08:00 local
# The incidents are from this week's Sunday night (the function's 16-day prefilter reads the real clock), and the test's
# Monday is this week's: every instant is that Monday's local time, so it holds in any season.
MON=$(q "select date_trunc('week', now() at time zone 'UTC')::date")
at() { q "select to_char((timestamp '$MON $1' at time zone '$2') at time zone 'UTC', 'YYYY-MM-DD HH24:MI')"; }
q "insert into public.spam_incidents (business_id, channel, sender, risk_score, risk_level, action, dedupe_key, first_seen_at)
   select ('${B}' || n)::uuid, 'call', '+15555550100', 90, 'high', 'blocked', 'k' || n, (timestamp '$MON 00:00' - interval '30 minutes') at time zone (array['America/New_York','America/Chicago','America/Los_Angeles'])[n] from generate_series(1, 3) n" > /dev/null
t "spam weekly report (zella_spam_reports_due) at Monday 08:00 in New York: due for New York only (Chicago is at 07:00), its week starting that Monday" \
  "set ztest.now = '$(at 08:00 America/New_York)+00'; select string_agg(right(business_id::text, 1) || '@' || week_start, ',') from public.zella_spam_reports_due(100) where business_id in ('${B}1','${B}2','${B}3')" "1@$MON"
t "spam weekly report at Monday 08:00 in Los Angeles: all three; Sunday 23:30 local was in each one's last week" \
  "set ztest.now = '$(at 08:00 America/Los_Angeles)+00'; select count(*) from public.zella_spam_reports_due(100) where business_id in ('${B}1','${B}2','${B}3')" 3
t "spam weekly report: at Monday 02:00 in Los Angeles (08:00 UTC has passed) nothing is due for Los Angeles" \
  "set ztest.now = '$(at 02:00 America/Los_Angeles)+00'; select count(*) from public.zella_spam_reports_due(100) where business_id = '${B}3'" 0
# AI caps: the business's own month
t "AI caps (zella_claim_call_insights, zella_spam_ai_eligible): the month starts at the business's midnight on the 1st (LA: 08:00Z)" \
  "select (public.zella_business_month('${B}3', timestamptz '2027-01-15 00:00+00')).month_start = timestamptz '2027-01-01 08:00+00'
     and (select count(*) from pg_proc where proname in ('zella_claim_call_insights', 'zella_spam_ai_eligible') and prosrc ~ 'zella_business_month') = 2" t

t "order lookup (zella_store_lookup_begin): the receptionist gets the business's time zone to say the order's day (audit row 46)" \
  "select count(*) from pg_proc where proname = 'zella_store_lookup_begin' and prosrc like '%''timezone'', public.zella_subject_time_zone(p_business_id)%'" 1

# ---- the scheduler groups
G="select pg_get_functiondef('public.zella_run_schedule_group(text)'::regprocedure)"
t "scheduler: the business-hour jobs run hourly and no longer in the daily or weekly group" \
  "select count(*) from ($G) g(d), unnest(array['zella_check_kpis','zella_check_setup_incomplete','zella_check_trials','zella_check_renewals','zella_notify_message_failures','zella_check_data_rights_due','zella_remind_reconnects','zella_post_weekly_reviews','zella_remind_integrations','zella_send_gap_reports']) j
    where position('''' || j || '''' in split_part(split_part(d, 'when ''hourly''', 2), 'when ''daily''', 1)) > 0
      and position('''' || j || '''' in split_part(split_part(d, 'when ''daily''', 2), 'when ''weekly''', 1)) = 0
      and position('''' || j || '''' in split_part(split_part(d, 'when ''weekly''', 2), 'else', 1)) = 0" 10
# each group's result has exactly the jobs of its list (read from zella_run_schedule_group itself), by name, each 'ok':
# the expected names with '=ok', sorted, must equal the result's keys and values, sorted; the count guards an empty list
GJ() { echo "with e as (select distinct m[1] as j from ($G) g(d), regexp_matches(split_part(split_part(d, 'when ''$1''', 2), 'when ''', 1), '''(zella_[a-z_]+)''', 'g') m),
  r as (select key, value from jsonb_each_text(public.zella_run_schedule_group('$1')))
  select (select count(*) from e) || '/' || ((select string_agg(j || '=ok', ',' order by j) from e) = (select string_agg(key || '=' || value, ',' order by key) from r))"; }
t "scheduler: the hourly group returns exactly its 28 jobs by name, each 'ok'" "$(GJ hourly)" "28/true"
t "scheduler: the ten business-hour jobs are among the hourly results, each 'ok'" \
  "select count(*) from jsonb_each_text(public.zella_run_schedule_group('hourly')) where value = 'ok' and key in ('zella_check_kpis','zella_check_setup_incomplete','zella_check_trials','zella_check_renewals','zella_notify_message_failures','zella_check_data_rights_due','zella_remind_reconnects','zella_post_weekly_reviews','zella_remind_integrations','zella_send_gap_reports')" 10
t "scheduler: the daily group returns exactly its 14 jobs by name, each 'ok'" "$(GJ daily)" "14/true"
t "scheduler: the weekly group returns exactly its one job by name, 'ok'" "$(GJ weekly)" "1/true"

PRIV=$(q "select count(*) from pg_proc p, unnest(array['anon','authenticated']) r where p.pronamespace = 'public'::regnamespace
  and p.proname in ('zella_business_local_now','zella_business_today','zella_business_moment','zella_business_timezone_trg','zella_performance_review_range') and has_function_privilege(r, p.oid, 'execute')")
[ "$PRIV" = 0 ] && ok "signed-in and signed-out callers can run none of the new functions (SEC-7)" || bad "execute grants: $PRIV"
echo "$passes passed, $fails failed"
[ $fails -eq 0 ]
