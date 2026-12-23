#!/usr/bin/env bash
# sql/zella_call_samples.sql on an isolated database (tests/lib/aiphone_fixtures.sh), never production. Made up calls
# and customers only. Checks: applies, again, rolls back, again, applies again; the weekly build picks 2% rounded up,
# at most 5 a business, only live businesses, never a sensitive industry, only answered inbound calls the receptionist
# handled, nothing twice; the queue needs calls.content and shows no caller details; opening a transcript needs a
# reason, is audited and is masked (numbers, email, the customer's name); verdicts once, a note for wrong fact, an
# alert for the owner and the partner; the summary is theirs only; grants; rollback keeps every verdict.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; DB=${DB:-zaip_samples}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "${ZPG_HOST:-/var/lib/postgresql/zella-sec}" "${ZPG_PORT:-55433}" "$DB" || exit 1   # its own database: never another server's, never the shared template
# zella_call_samples is applied (sql/MANIFEST): the copy is built just before it, its own file then applied here
export AIPHONE_UNTIL=${AIPHONE_UNTIL:-zella_call_samples}
. "$REPO/tests/lib/aiphone_fixtures.sh"
F="$REPO/sql/zella_call_samples.sql"; RB="$REPO/sql/rollback/zella_call_samples_rollback.sql"
state() { q "select (select count(*) from pg_proc where proname in ('zella_mask_call_text','zella_call_samples_build','zella_call_samples','zella_call_sample_open','zella_call_sample_verdict','zella_call_samples_summary')) || '/' || (to_regclass('public.call_samples') is not null)"; }
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = "6/true" ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies again (idempotent)" || bad "second apply"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(state)" = "0/true" ] && ok "rolls back (keeps the table)" || bad "rollback"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback runs twice" || bad "second rollback"
nocron_cycle "$F" "$RB" && ok "applies and rolls back on a database without pg_cron (the job is skipped)" || bad "without pg_cron"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = "6/true" ] && ok "applies again after the rollback" || bad "re-apply"
W=$(q "select date_trunc('week', now() at time zone 'UTC')::date")
CU=ca000000-0000-0000-0000-00000000cc01; K=ca000000-0000-0000-0000-00000000ca11
q "insert into public.customers (id, business_id, first_name, last_name, phone) values ('$CU', '$A', 'Jordan', 'Pike', '+15125559911');
   insert into public.calls (business_id, direction, status, ai_handled, started_at)
     select '$A', 'inbound', 'completed', true, '$W'::date - interval '2 days' + g * interval '1 minute' from generate_series(1, 299) g;
   insert into public.calls (business_id, direction, status, ai_handled, started_at)
     select '$B', 'inbound', 'completed', true, '$W'::date - interval '1 day' + g * interval '1 minute' from generate_series(1, 40) g;
   insert into public.calls (business_id, direction, status, ai_handled, started_at)
     select '$C', 'inbound', 'completed', true, '$W'::date - interval '1 day' + g * interval '1 minute' from generate_series(1, 50) g;
   insert into public.calls (business_id, direction, status, ai_handled, started_at)
     select '$S', 'inbound', 'completed', true, '$W'::date - interval '1 day' + g * interval '1 minute' from generate_series(1, 10) g;
   insert into public.calls (business_id, direction, status, ai_handled, started_at, from_number)
     select '$B', d, s, ai, '$W'::date - interval '1 day', '+15125559000' from (values ('outbound', 'completed', true), ('inbound', 'failed', true), ('inbound', 'completed', false)) v(d, s, ai), generate_series(1, 60);
   insert into public.calls (business_id, direction, status, ai_handled, started_at)
     select '$B', 'inbound', 'completed', true, '$W'::date + interval '1 hour' from generate_series(1, 30)" > /dev/null || bad "fixtures"
[ "$(srv "select public.zella_call_samples_build('$W'::date + 1)")" = "NOT_A_MONDAY" ] && ok "a week starts on a Monday" || bad "monday"
# the session runs in Los Angeles time: the week is still Monday to Monday in UTC, so the 30 calls just after it stay out
[ "$(srv "set timezone = 'America/Los_Angeles'; select public.zella_call_samples_build('$W')")" = "6" ] && ok "the build picks 6 calls, whatever the session's time zone" || bad "build: $(q "select count(*) from public.call_samples")"
v=$(q "select string_agg(b.name || ':' || n, ',' order by b.name) from (select business_id, count(*) n from public.call_samples group by business_id) x join public.businesses b on b.id = x.business_id")
[ "$v" = "Birch Test Salon:1,Maple Test Salon:5" ] && ok "5 from the busy business (2% capped at 5), 1 from the small one (2% rounded up)" || bad "per business: $v"
[ "$(q "select count(*) from public.call_samples where business_id in ('$C', '$S')")" = "0" ] && ok "never the dental business (sensitive industry) or one still in setup" || bad "excluded"
[ "$(q "select count(*) from public.call_samples s join public.calls c on c.id = s.call_id where c.direction <> 'inbound' or not c.ai_handled or c.status <> 'completed' or c.started_at >= '$W'")" = "0" ] \
  && ok "only answered inbound calls the receptionist handled, in the week before" || bad "kinds"
[ "$(srv "select public.zella_call_samples_build('$W')")" = "0" ] && ok "building the same week again adds nothing" || bad "twice"
# the call with a transcript is added after the build, so the build can't have picked it already
q "insert into public.calls (id, business_id, customer_id, direction, status, ai_handled, started_at, transcript, summary) values
     ('$K', '$A', '$CU', 'inbound', 'completed', true, '$W'::date - interval '3 days',
      'Hi, this is Jordan Pike, call me on (512) 555-9911 or jordan@example.com about my booking.', 'Jordan Pike asked about a booking');
   insert into public.call_samples (week_start, business_id, call_id) values ('$W', '$A', '$K')" > /dev/null || bad "sample fixture"
SK=$(q "select id from public.call_samples where call_id = '$K'")
[ "$(srv "select public.zella_call_samples('${U}5', '$W')")" = "NOT_ALLOWED" ] && ok "a read only admin can't see the queue" || bad "queue read only"
[ "$(srv "select public.zella_call_samples('${U}4', '$W')")" = "NOT_ALLOWED" ] && ok "support can't either" || bad "queue support"
v=$(srv "select (j ->> 'total') || '/' || (j ->> 'reviewed') || '/' || jsonb_array_length(j -> 'samples') from public.zella_call_samples('${U}6', '$W') j")
[ "$v" = "7/0/7" ] && ok "the content reviewer sees the queue: 7, none reviewed" || bad "queue: $v"
[ "$(srv "select public.zella_call_samples('${U}6', '$W')::text ~ '(Jordan|Pike|9911|example.com|transcript|summary)'")" = "f" ] && ok "the queue shows no caller name, number, summary or transcript" || bad "queue masked"
[ "$(srv "select public.zella_call_sample_open('${U}5', '$SK', 'Weekly review')")" = "NOT_ALLOWED" ] && ok "a read only admin can't open a transcript" || bad "open read only"
[ "$(srv "select public.zella_call_sample_open('${U}6', '$SK', '')")" = "REASON_REQUIRED" ] && ok "opening a transcript needs a reason" || bad "open reason"
v=$(srv "select public.zella_call_sample_open('${U}6', '$SK', 'Weekly review') ->> 'transcript'")
[ "$v" = "Hi, this is [name] [name], call me on [number ending 9911] or [email] about my booking." ] && ok "the transcript is masked: name, number (last 4), email" || bad "masked: $v"
[ "$(q "select (new_data ->> 'reason') || '/' || business_id from public.audit_logs where action = 'calls.sample_transcript_opened' and user_id = '${U}6'")" = "Weekly review/$A" ] \
  && ok "opening it is audited with the reason on the business (AA5)" || bad "open audit"
q "update public.call_samples set business_id = '$C' where id = (select id from public.call_samples where business_id = '$B' limit 1)" > /dev/null 2>&1
[ "$(srv "select public.zella_call_sample_verdict('${U}5', '$SK', 'right', null)")" = "NOT_ALLOWED" ] && ok "a read only admin can't record a verdict" || bad "verdict read only"
[ "$(srv "select public.zella_call_sample_verdict('${U}6', '$SK', 'great', null)")" = "INVALID_VERDICT" ] && ok "only the four verdicts" || bad "verdict invalid"
[ "$(srv "select public.zella_call_sample_verdict('${U}6', '$SK', 'wrong_fact', null)")" = "NOTE_REQUIRED" ] && ok "a wrong fact needs a note" || bad "verdict note"
[ "$(srv "select public.zella_call_sample_verdict('${U}6', '$SK', 'wrong_fact', 'Told Jordan Pike we open at 8, we open at 9. Call (512) 555-9911') ->> 'status'")" = "reviewed" ] && ok "the reviewer records a wrong fact" || bad "verdict"
[ "$(q "select note from public.call_samples where id = '$SK'")" = "Told [name] [name] we open at 8, we open at 9. Call [number ending 9911]" ] && ok "the customer's name and a number in the note are masked too" || bad "note masked: $(q "select note from public.call_samples where id = '$SK'")"
[ "$(srv "select public.zella_call_sample_verdict('${U}6', '$SK', 'right', null)")" = "ALREADY_REVIEWED" ] && ok "a verdict is recorded once" || bad "verdict once"
[ "$(q "select (meta ->> 'for') || '/' || business_id from public.platform_alerts where kind = 'call_sample_wrong_fact' and dedupe_key = '$SK'")" = "owner_and_partner/$A" ] && ok "a wrong fact alerts the owner and the partner" || bad "wrong fact alert"
[ "$(srv "select public.zella_call_samples_summary('${U}6', '$W')")" = "APPROVER_REQUIRED" ] && ok "the reviewer can't read the owner's summary" || bad "summary reviewer"
v=$(srv "select (j -> 'by_verdict' ->> 'wrong_fact') || '/' || jsonb_array_length(j -> 'wrong_facts') || '/' || (j ->> 'reviewed') from public.zella_call_samples_summary('${U}2', '$W') j")
[ "$v" = "1/1/1" ] && ok "the partner's weekly summary lists the wrong fact" || bad "summary: $v"
[ "$(q "select has_function_privilege('authenticated', 'public.zella_call_sample_open(uuid,uuid,text)', 'execute')::text || has_function_privilege('service_role', 'public.zella_mask_call_text(text,uuid)', 'execute')::text || has_function_privilege('service_role', 'public.zella_call_samples_build(date)', 'execute')::text")" = "falsefalsetrue" ] \
  && ok "only the server calls them; the mask helper is internal" || bad "grants"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(state)" = "0/true" ] && [ "$(q "select count(*) from public.call_samples where status = 'reviewed'")" = "1" ] && ok "rollback keeps every verdict" || bad "final rollback"
finish
