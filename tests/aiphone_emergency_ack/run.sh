#!/usr/bin/env bash
# sql/zella_emergency_ack.sql on an isolated database (tests/lib/aiphone_fixtures.sh), never production. Made up calls
# only. Checks: applies, again, rolls back, again, applies again; an emergency not acknowledged after 15 minutes alerts
# the business's team and Zella Voice once per 15 minutes, at most 4 times; one acknowledged, resolved, under 15
# minutes or not an emergency doesn't (a resolved one isn't late either); acknowledging closes the platform alert; alerts never carry caller details; the
# Quality list (businesses.view) with minutes; grants; the job starts off; rollback keeps every row.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; DB=${DB:-zaip_emergency}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "${ZPG_HOST:-/var/lib/postgresql/zella-sec}" "${ZPG_PORT:-55433}" "$DB" || exit 1   # its own database: never another server's, never the shared template
# zella_emergency_ack is applied (sql/MANIFEST): the copy is built just before it, its own file then applied here
export AIPHONE_UNTIL=${AIPHONE_UNTIL:-zella_emergency_ack}
. "$REPO/tests/lib/aiphone_fixtures.sh"
F="$REPO/sql/zella_emergency_ack.sql"; RB="$REPO/sql/rollback/zella_emergency_ack_rollback.sql"
state() { q "select (select count(*) from pg_proc where proname in ('zella_emergency_ack_check','zella_aiphone_emergencies')) || '/' || (to_regclass('public.emergency_ack_alerts') is not null)"; }
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = "2/true" ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies again (idempotent)" || bad "second apply"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(state)" = "0/true" ] && ok "rolls back (keeps the table)" || bad "rollback"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback runs twice" || bad "second rollback"
nocron_cycle "$F" "$RB" && ok "applies and rolls back on a database without pg_cron (the job is skipped)" || bad "without pg_cron"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = "2/true" ] && ok "applies again after the rollback" || bad "re-apply"
E=ca000000-0000-0000-0000-0000000e00
q "insert into public.calls (id, business_id, direction, status, from_number, needs_human, escalation_reason, escalated_at, transcript) values
   ('${E}01', '$A', 'inbound', 'completed', '+15125559901', true, 'emergency', now() - interval '20 minutes', 'Caller Jo said the boiler is leaking gas'),
   ('${E}02', '$A', 'inbound', 'completed', '+15125559902', true, 'emergency', now() - interval '5 minutes', null),
   ('${E}03', '$B', 'inbound', 'completed', '+15125559903', true, 'complaint', now() - interval '40 minutes', null),
   ('${E}04', '$B', 'inbound', 'completed', '+15125559904', true, 'emergency', now() - interval '30 minutes', null),
   ('${E}05', '$B', 'inbound', 'completed', '+15125559905', true, 'emergency', now() - interval '30 minutes', null)" > /dev/null || bad "fixtures"
q "update public.calls set escalation_acknowledged_at = now() - interval '25 minutes' where id = '${E}04';
   update public.calls set escalation_resolved_at = now() - interval '25 minutes' where id = '${E}05'" > /dev/null
[ "$(srv "select public.zella_emergency_ack_check()")" = "1" ] && ok "only the emergency waiting over 15 minutes is alerted (not under 15, not acknowledged, not resolved, not a complaint)" || bad "check"
[ "$(q "select count(*) || '/' || max(severity) from public.staff_notifications where kind = 'emergency_unacknowledged' and business_id = '$A' and entity_id = '${E}01'")" = "1/urgent" ] \
  && ok "the business's team and on call get an urgent notice for that call" || bad "notify"
[ "$(q "select severity || '/' || business_id from public.platform_alerts where kind = 'emergency_unacknowledged' and dedupe_key = '${E}01'")" = "urgent/$A" ] && ok "Zella Voice gets an urgent alert" || bad "platform alert"
[ "$(q "select count(*) from public.platform_alerts where kind = 'emergency_unacknowledged' and (detail || title || meta::text) ~ '(9901|Jo|gas)'")" = "0" ] && ok "no caller number, name or words in the alert" || bad "alert content"
[ "$(srv "select public.zella_emergency_ack_check()")" = "0" ] && ok "not again within 15 minutes" || bad "repeat"
for i in 2 3 4; do q "update public.emergency_ack_alerts set last_alerted_at = now() - interval '16 minutes' where call_id = '${E}01'" > /dev/null; srv "select public.zella_emergency_ack_check()" > /dev/null; done
q "update public.emergency_ack_alerts set last_alerted_at = now() - interval '16 minutes' where call_id = '${E}01'" > /dev/null
[ "$(srv "select public.zella_emergency_ack_check()")" = "0" ] && [ "$(q "select times from public.emergency_ack_alerts where call_id = '${E}01'")" = "4" ] \
  && ok "alerted again every 15 minutes, at most 4 times" || bad "max times"
v=$(srv "select (j ->> 'total') || '/' || (j ->> 'not_acknowledged') || '/' || (j ->> 'late') from public.zella_aiphone_emergencies('${U}5', 7) j")
[ "$v" = "4/2/1" ] && ok "the Quality list counts 4 emergencies, 2 not acknowledged, 1 past 15 minutes (one resolved after 5 minutes isn't late)" || bad "list counts: $v"
v=$(srv "select (c ->> 'waiting_minutes') || '/' || (c ->> 'times_alerted') || '/' || (c ? 'transcript')::text from jsonb_array_elements(public.zella_aiphone_emergencies('${U}5', 7) -> 'calls') c where c ->> 'call_id' = '${E}01'")
[ "$v" = "20/4/false" ] && ok "each row: minutes waiting and times alerted, no transcript" || bad "list row: $v"
[ "$(srv "select c ->> 'acknowledged_after_minutes' from jsonb_array_elements(public.zella_aiphone_emergencies('${U}5', 7) -> 'calls') c where c ->> 'call_id' = '${E}04'")" = "5" ] && ok "acknowledged ones show after how many minutes" || bad "ack minutes"
q "update public.calls set escalation_acknowledged_at = now() where id = '${E}01'" > /dev/null
srv "select public.zella_emergency_ack_check()" > /dev/null
[ "$(q "select status from public.platform_alerts where kind = 'emergency_unacknowledged' and dedupe_key = '${E}01'")" = "resolved" ] && ok "once acknowledged, the platform alert closes" || bad "resolve"
[ "$(srv "select public.zella_aiphone_emergencies('ca000000-0000-0000-0000-0000000000ee', 7)")" = "NOT_ALLOWED" ] && ok "someone who isn't an admin can't read it" || bad "not admin"
[ "$(q "select has_function_privilege('authenticated', 'public.zella_emergency_ack_check()', 'execute')::text || has_function_privilege('anon', 'public.zella_aiphone_emergencies(uuid,integer)', 'execute')::text")" = "falsefalse" ] && ok "only the server calls them" || bad "grants"
# overlapping runs: a second run that read the calls before the first committed must not alert the same call again.
# Ten older emergencies fill the second run's first fetch; holding the notices table makes it wait there, while
# another run alerts the eleventh call and commits. Then the second run locks that call with an old view of it.
q "insert into public.calls (id, business_id, direction, status, from_number, needs_human, escalation_reason, escalated_at)
   select ('${E}a' || g)::uuid, '$B', 'inbound', 'completed', '+1512555990' || g, true, 'emergency', now() - interval '1 hour' + g * interval '1 minute' from generate_series(0, 9) g;
   insert into public.calls (id, business_id, direction, status, from_number, needs_human, escalation_reason, escalated_at)
   values ('${E}b0', '$B', 'inbound', 'completed', '+15125559910', true, 'emergency', now() - interval '20 minutes')" > /dev/null || bad "overlap fixtures"
{ printf '%s\n' "begin;" "lock table public.staff_notifications in exclusive mode;" "select pg_sleep(2);" \
    "insert into public.emergency_ack_alerts (call_id, business_id) values ('${E}b0', '$B');" "commit;" | "${P[@]}" > /dev/null 2>&1; } &
sleep 0.5
srv "select public.zella_emergency_ack_check()" > /dev/null; wait
[ "$(q "select times from public.emergency_ack_alerts where call_id = '${E}b0'")/$(q "select count(*) from public.staff_notifications where kind = 'emergency_unacknowledged' and entity_id = '${E}b0'")" = "1/0" ] \
  && ok "an overlapping run doesn't alert a call another run just alerted (rechecked after the lock)" || bad "overlap: $(q "select times from public.emergency_ack_alerts where call_id = '${E}b0'")"
[ "$(q "select count(*) from public.emergency_ack_alerts where call_id::text like '${E}a%' and times = 1")" = "10" ] && ok "the other ten were each alerted once" || bad "overlap others"
# 100 acknowledged emergencies newer than the waiting ones: the waiting ones still come first in the list
q "insert into public.calls (id, business_id, direction, status, from_number, needs_human, escalation_reason, escalated_at, escalation_acknowledged_at)
   select gen_random_uuid(), '$A', 'inbound', 'completed', '+15125559999', true, 'emergency', now() - interval '5 minutes', now() - interval '4 minutes' from generate_series(1, 100)" > /dev/null
v=$(srv "select (j ->> 'not_acknowledged') || '/' || jsonb_array_length(j -> 'calls') || '/' || (select count(*) from jsonb_array_elements(j -> 'calls') c where c ->> 'waiting_minutes' is not null)
         || '/' || (j -> 'calls' -> 0 ->> 'waiting_minutes' is not null) from public.zella_aiphone_emergencies('${U}5', 7) j")
[ "$v" = "12/100/12/true" ] && ok "every waiting emergency is listed, first, even behind 100 newer acknowledged ones" || bad "waiting first: $v"
if [ "$(q "select to_regnamespace('cron') is not null")" = "t" ]; then
  [ "$(q "select active from cron.job where jobname = 'zella_emergency_ack_check'")" = "f" ] && ok "the 5 minute job exists, switched off" || bad "cron"
fi
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(state)" = "0/true" ] && [ "$(q "select count(*) from public.emergency_ack_alerts")" = "12" ] && ok "rollback keeps all 12 alert rows" || bad "final rollback"
finish
