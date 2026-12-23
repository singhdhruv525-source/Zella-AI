#!/usr/bin/env bash
# A follow-up or staff text whose provider gave no answer (sql/zella_text_unknown.sql; ARC-4, TEN-13, NN-11), on an
# ISOLATED copy of production's database (tests/lib/build_live.sh). Never production; fake numbers; nothing is sent.
# It builds its own database (DB, default ztextu_<pid>) and drops it at the end. BEFORE=1 shows what production does today.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-ztextu_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists \"$DB\"" > /dev/null 2>&1' EXIT
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtA -v ON_ERROR_STOP=1 -d "$DB")
F="$REPO/sql/zella_text_unknown.sql"; R="$REPO/sql/rollback/zella_text_unknown_rollback.sql"
"$REPO/tests/lib/build_live.sh" "$DB" --until zella_text_unknown || exit 1
q() { "${P[@]}" -c "$1" 2>&1; }
one() { q "$1" | tr '\n' ' ' | sed 's/ $//'; }
n=0; fails=0
is() { n=$((n + 1)); if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: got [$2], wanted [$3]"; fails=$((fails + 1)); fi; }
has() { n=$((n + 1)); case "$2" in *"$3"*) echo "PASS $1" ;; *) echo "FAIL $1: got [$2], wanted $3"; fails=$((fails + 1)) ;; esac; }
rb() { "$REPO/sql/rollback/run.sh" "$R" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1; }
fp() { q "select md5((select string_agg(p.oid::regprocedure::text || pg_get_functiondef(p.oid) || coalesce(array_to_string(p.proacl, ','), ''), '|' order by p.oid::regprocedure::text) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f')
  || (select string_agg(pg_get_constraintdef(oid), '|' order by conname) from pg_constraint where conrelid = 'public.followup_tasks'::regclass) || (select string_agg(indexdef, '|' order by indexname) from pg_indexes where tablename = 'followup_tasks'))"; }

A=f8300000-0000-4000-8000-00000000000a; B=f8300000-0000-4000-8000-00000000000b; C=f8300000-0000-4000-8000-0000000000c1
AP=f8300000-0000-4000-8000-0000000000a1; ADM=f8300000-0000-4000-8000-0000000000e1; OWN=f8300000-0000-4000-8000-0000000000e2
T() { echo "f8300000-0000-4000-8000-0000000001$(printf %02d "$1")"; }
DAY="(select name from pg_timezone_names where name ~ '^Etc/GMT[+-][0-9]+\$' and extract(hour from now() at time zone name) = 12 limit 1)"
is "test data" "$(q "insert into auth.users (id, email, email_confirmed_at, invited_at) values ('$ADM', 'admin@example.test', now(), now()), ('$OWN', 'owner@example.test', now(), now()) on conflict do nothing;
  insert into public.platform_admins (user_id, role, is_active) values ('$ADM', 'super_admin', true);
  insert into public.businesses (id, name, timezone) select x.id, x.name, $DAY from (values ('$A'::uuid, 'A Test Salon'), ('$B'::uuid, 'B Test Salon')) x(id, name);
  insert into public.customers (id, business_id, first_name, phone) values ('$C', '$A', 'Test', '+15556670001');
  insert into public.appointments (id, business_id, customer_id, title, status, start_time, end_time, timezone) values ('$AP', '$A', '$C', 'Visit', 'confirmed', now() + interval '2 days', now() + interval '49 hours', 'America/New_York')")" ""
[ "$fails" = 0 ] || { echo "text_unknown: the test data was refused"; exit 1; }
# a claimed text task (token tok) with its logged message still queued, claimed 10 minutes ago
task() { q "insert into public.followup_tasks (id, business_id, customer_id, appointment_id, kind, channel, status, due_at, attempts, max_attempts, claimed_at, claim_token_hash, claim_expires_at)
    values ('$(T "$1")', '$A', '$C', ${3:-null}, '${2:-reply_help}', 'sms', 'in_progress', now(), 2, 2, now() - interval '10 minutes', encode(sha256('tok'), 'hex'), now() + interval '5 minutes');
  insert into public.sms_messages (business_id, customer_id, direction, status, from_number, to_number, message_body, metadata)
    values ('$A', '$C', 'outbound', 'queued', '+15555550101', '+15556670001', 'x', jsonb_build_object('task_id', '$(T "$1")', 'dedupe_key', 'task:$(T "$1")'))"; }
st() { one "select status || ':' || coalesce(outcome, '-') from public.followup_tasks where id = '$(T "$1")'; select status from public.sms_messages where metadata ->> 'task_id' = '$(T "$1")'"; }
hold() { q "select public.zella_hold_followup_task('$(T "$1")', '${3:-$A}', '${2:-tok}', 'No answer from the provider (timed out); the text may have been sent.')"; }
alerts() { q "select count(*) || ':' || coalesce(max(severity), '-') from public.platform_alerts where kind = '$1'"; }
sweep() { q "update public.followup_tasks set claimed_at = now() - interval '2 hours'; select public.zella_check_engine_health(); select public.zella_recover_orphaned_work()" > /dev/null; }

if [ "${BEFORE:-}" = 1 ]; then
  is "a text task claimed" "$(task 1)" ""
  has "today: nothing can hold it" "$(hold 1)" "does not exist"
  is "today: no alert names it" "$(alerts followup_unknown)" "0:-"
  q "update public.followup_tasks set attempts = 1 where id = '$(T 1)'" > /dev/null; sweep
  is "a text that got no answer is not put back to be sent again" "$(st 1 | cut -d: -f1)" "unknown"
  echo "text_unknown (before): $((n - fails)) passed, $fails failed"; [ "$fails" = 0 ]; exit
fi

before=$(fp)
is "the file applies" "$("${P[@]}" -f "$F" 2>&1)" ""; after=$(fp)
is "a second run changes nothing" "$("${P[@]}" -f "$F" 2>&1)$(fp)" "$after"

# ---- holding ----
is "a text task claimed, tied to a booking" "$(task 1 reply_confirmed "'$AP'")" ""
is "another run's token holds nothing" "$(hold 1 wrong) $(st 1)" "CLAIM_LOST in_progress:- queued"
has "another business's envelope is refused" "$(hold 1 tok "$B")" TENANT_MISMATCH
has "the version without an envelope refuses an enveloped task" "$(q "select public.zella_hold_followup_task('$(T 1)', 'x')")" CLAIM_TOKEN_REQUIRED
is "the right one holds it; the message stays as logged" "$(hold 1) $(st 1)" "unknown unknown:unknown queued"
is "one urgent alert names it" "$(alerts followup_unknown)" "1:urgent"
is "a second report changes nothing and raises nothing" "$(hold 1) $(alerts followup_unknown) $(q "select occurrences from public.platform_alerts where kind = 'followup_unknown'")" "CLAIM_LOST 1:urgent 1"
sweep; is "the sweeps leave it alone" "$(st 1)" "unknown:unknown queued"
is "no claim takes it" "$(q "select public.zella_claim_followup_texts_enveloped(10)")" "[]"
is "a late finish with the old token changes nothing" "$(q "select public.zella_complete_followup_task(p_task_id => '$(T 1)', p_business_id => '$A', p_claim_token => 'tok', p_outcome => 'failed', p_notes => 'late', p_retry_in_minutes => 15)") $(st 1)" "CLAIM_LOST unknown:unknown queued"
has "nothing queues a second one of its kind for the booking" "$(q "insert into public.followup_tasks (business_id, customer_id, appointment_id, kind, channel, due_at) values ('$A', '$C', '$AP', 'reply_confirmed', 'sms', now())")" followup_tasks_one_per_appointment_idx
as() { echo "select set_config('request.jwt.claims', '{\"sub\":\"$1\",\"role\":\"authenticated\",\"aal\":\"$2\"}', false);"; }
is "the overview counts it" "$(q "$(as "$ADM" aal2) select public.zella_admin_messaging_overview(null, null) -> 'waiting' ->> 'followups_unknown'" | tail -1)" 1

# ---- resolving ----
rec() { q "$(as "${3:-$ADM}" "${4:-aal2}") set role authenticated; select public.zella_followup_reconcile('$(T "$1")', $2, 'Checked Telnyx')"; }
has "a business owner can't resolve it" "$(rec 1 true "$OWN")" NOT_ALLOWED
has "an admin without two step sign in can't" "$(rec 1 true "$ADM" aal1)" MFA_REQUIRED
has "an answer is needed" "$(rec 1 null)" INVALID_INPUT
has "it was sent: done, and its message is sent" "$(rec 1 true) $(st 1)" '"status": "done"}'
is "as recorded" "$(st 1)" "done:sms_sent sent"
has "only an unknown one is resolved" "$(rec 1 true)" NOT_UNKNOWN
task 2 > /dev/null; hold 2 > /dev/null
has "it was not sent: queued once more" "$(rec 2 false)" '"status": "pending"'
is "its message is failed, so it can be sent again" "$(st 2)" "pending:- failed"
is "it is due in the allowed time and has one try left" "$(q "select due_at <= now() + interval '1 day' and attempts < max_attempts from public.followup_tasks where id = '$(T 2)'")" t
task 3 > /dev/null; hold 3 > /dev/null; q "alter table public.followup_tasks disable trigger user; update public.followup_tasks set updated_at = now() - interval '8 days' where id = '$(T 3)'; alter table public.followup_tasks enable trigger user" > /dev/null
has "not sent, a week later: skipped, no longer timely" "$(rec 3 false)" '"status": "skipped"'
is "each answer has one audit row, with no note text" "$(q "select count(*) || ':' || bool_or(new_data::text like '%Checked%')::text from public.audit_logs where action = 'followup.reconciled'")" "3:false"
q "insert into public.followup_tasks (id, business_id, customer_id, kind, channel, status, due_at, claimed_at) values ('$(T 4)', '$A', '$C', 'callback', 'call', 'in_progress', now(), now())" > /dev/null
is "a task claimed without an envelope is held by the short form" "$(q "select public.zella_hold_followup_task('$(T 4)', 'No answer')")" unknown
has "a call isn't resolved here" "$(rec 4 true)" CHANNEL_NOT_SUPPORTED

# ---- staff texts ----
M=f8300000-0000-4000-8000-0000000000d1; O=f8300000-0000-4000-8000-0000000000d2
is "a team member who gets texts, and two logged texts" "$(q "insert into public.profiles (id, phone) values ('$OWN', '+15556670009') on conflict (id) do update set phone = excluded.phone;
  insert into public.business_members (business_id, user_id, role, status) values ('$A', '$OWN', 'owner', 'active') on conflict do nothing;
  insert into public.sms_messages (id, business_id, customer_id, direction, status, to_number, message_body, metadata) values ('$M', '$A', null, 'outbound', 'queued', '+15556670009', 'x', '{\"staff_alert\": \"true\"}'), ('$O', '$A', '$C', 'outbound', 'queued', '+15556670001', 'x', '{}')")" ""
is "a staff text with no answer is unknown, still queued, never failed" "$(one "select public.zella_hold_staff_text('$M', 'No answer'); select status || ':' || (metadata ->> 'send_unknown') from public.sms_messages where id = '$M'")" "unknown queued:true"
is "one alert names it" "$(alerts staff_text_unknown)" "1:warning"
is "a customer's text isn't held this way" "$(q "select public.zella_hold_staff_text('$O', 'x')")" not_waiting
is "the overview counts it" "$(q "$(as "$ADM" aal2) select public.zella_admin_messaging_overview(null, null) -> 'waiting' ->> 'staff_texts_unknown'" | tail -1)" 1
srec() { q "$(as "${2:-$ADM}" aal2) set role authenticated; select public.zella_staff_text_reconcile('$M', $1, null)"; }
has "a business owner can't resolve it" "$(srec true "$OWN")" NOT_ALLOWED
has "rollback refuses while one is unknown" "$(rb)" UNKNOWN_TEXTS; is "and changes nothing" "$(fp)" "$after"
has "it was not sent: failed, never sent again" "$(srec false)" '"status": "failed"'
has "resolved once" "$(srec true)" NOT_UNKNOWN

q "update public.followup_tasks set status = 'done' where status = 'unknown'" > /dev/null
# ---- a staff text the provider refused for its rate limit: sent again once, 30 minutes later (CodeAnt on PR 950) ----
N=f8300000-0000-4000-8000-0000000000f1; q "delete from public.sms_messages where metadata ->> 'staff_alert' = 'true';
  update public.business_members set sms_alerts = true where business_id = '$A';
  alter table public.platform_settings disable trigger user;
  insert into public.platform_settings (key, value) values ('sms_live', 'true'), ('sms_from_number', '\"+15555550100\"') on conflict (key) do update set value = excluded.value; alter table public.platform_settings enable trigger user" > /dev/null
alert() { q "delete from public.staff_notifications where id = '$1'; insert into public.staff_notifications (id, business_id, kind, title, severity) values ('$1', '$A', 'test_alert', 'Something needs you', 'urgent')"; }
claim() { q "select public.zella_claim_staff_sms(10)"; }
mid() { q "select id from public.sms_messages where metadata ->> 'dedupe_key' like 'staffsms:$1:%'"; }
limited() { q "select public.zella_staff_text_rate_limited('$1', 'Rate limited (429).')"; }
sms() { one "select status || ':' || coalesce(metadata ->> 'tries', '1') || ':' || coalesce(metadata ->> 'error', '-') from public.sms_messages where id = '$1'"; }
due() { q "select (count(*) = 1)::text from public.staff_notifications where id = '$1' and sms_status = 'sending' and sms_claimed_at < now() - interval '15 minutes' + interval '$2'"; }
is "an urgent alert waits for its text" "$(alert "$N")$(q "select sms_status from public.staff_notifications where id = '$N'")" pending
first=$(claim); K=$(mid "$N"); has "the text is handed out" "$first" "$K"
is "refused for the rate limit: it goes out again" "$(limited "$K") $(sms "$K")" "again queued:2:Rate limited (429)."
is "a second report changes nothing" "$(limited "$K") $(sms "$K")" "not_waiting queued:2:Rate limited (429)."
is "in 30 minutes, not before" "$(due "$N" '29 minutes') $(due "$N" '31 minutes') $(claim)" "false true []"
q "update public.staff_notifications set sms_claimed_at = now() - interval '16 minutes' where id = '$N'" > /dev/null
is "then the very same text is handed out" "$(claim)" "$first"
is "with no second message, and never by itself again" "$(q "select count(*) from public.sms_messages where metadata ->> 'dedupe_key' like 'staffsms:$N:%'") $(claim)" "1 []"
is "refused again: failed, its two tries used" "$(limited "$K") $(sms "$K")" "failed failed:2:Rate limited (429)."
q "update public.staff_notifications set sms_claimed_at = now() - interval '1 day'" > /dev/null; is "and no claim takes it" "$(claim)" "[]"
N2=f8300000-0000-4000-8000-0000000000f2; alert "$N2" > /dev/null; claim > /dev/null; K2=$(mid "$N2"); limited "$K2" > /dev/null
q "update public.staff_notifications set sms_claimed_at = now() - interval '16 minutes' where id = '$N2'; update public.business_members set sms_alerts = false where business_id = '$A'" > /dev/null
is "the person turned texts off meanwhile: not sent, and recorded so" "$(claim) $(sms "$K2")" "[] failed:2:Not sent: the provider was limiting texts, then the alert was no longer due."
q "update public.business_members set sms_alerts = true where business_id = '$A'" > /dev/null
N3=f8300000-0000-4000-8000-0000000000f3; alert "$N3" > /dev/null; claim > /dev/null; K3=$(mid "$N3"); q "update public.staff_notifications set created_at = now() - interval '5 hours 30 minutes' where id = '$N3'" > /dev/null
is "an alert that would be too old by then is not tried again" "$(limited "$K3") $(sms "$K3")" "failed failed:1:Rate limited (429)."
is "a customer's text isn't handled this way" "$(limited "$O")" not_waiting
N4=f8300000-0000-4000-8000-0000000000f4; q "delete from public.sms_messages where metadata ->> 'staff_alert' = 'true'" > /dev/null; alert "$N4" > /dev/null; claim > /dev/null; K4=$(mid "$N4"); limited "$K4" > /dev/null
has "rollback refuses while one waits" "$(rb)" UNKNOWN_TEXTS; is "and changes nothing then" "$(fp)" "$after"
q "update public.platform_settings set value = 'false' where key = 'sms_live'; update public.staff_notifications set sms_claimed_at = now() - interval '16 minutes' where id = '$N4'" > /dev/null
is "texting switched off: the waiting one is settled as not sent" "$(claim) $(sms "$K4" | cut -d: -f1,2) $(q "select sms_status from public.staff_notifications where id = '$N4'")" "[] failed:2 dry_run"

# however long the claims were stopped, a waiting text is settled by the next one, and the rollback is free again
N5=f8300000-0000-4000-8000-0000000000f5; q "delete from public.sms_messages where metadata ->> 'staff_alert' = 'true'; update public.platform_settings set value = 'true' where key = 'sms_live'" > /dev/null; alert "$N5" > /dev/null; claim > /dev/null; K5=$(mid "$N5"); limited "$K5" > /dev/null
q "update public.sms_messages set created_at = now() - interval '3 days' where id = '$K5'; update public.staff_notifications set created_at = now() - interval '3 days', sms_claimed_at = now() - interval '3 days' where id = '$N5'" > /dev/null
is "no claim ran for 3 days: the next one settles the waiting text as not sent" "$(claim) $(sms "$K5" | cut -d: -f1,2)" "[] failed:2"
is "and nothing waits that the rollback would refuse" "$(q "select count(*) from public.sms_messages where status = 'queued' and metadata ->> 'rate_limited' = 'true'")" 0
is "the search for waiting texts has its own index" "$(q "set enable_seqscan = off; explain (costs off) select 1 from public.sms_messages where status = 'queued' and metadata ->> 'rate_limited' = 'true'" | grep -c sms_messages_rate_limited_idx)" 1
q "update public.platform_settings set value = 'false' where key = 'sms_live'" > /dev/null

# ---- two sessions: nothing becomes unknown between the rollback's check and its end ----
q "insert into public.sms_messages (id, business_id, direction, status, to_number, message_body, metadata) values ('$M', '$A', 'outbound', 'queued', '+15556670009', 'x', '{\"staff_alert\": \"true\"}')" > /dev/null
out=$(mktemp); ( "${P[@]}" -c "begin; select public.zella_hold_staff_text('$M', 'No answer'); select pg_sleep(2); commit" > /dev/null 2>&1 ) & sleep 0.7
has "a hold not yet saved: the rollback waits for it, then refuses" "$(rb)" UNKNOWN_TEXTS; wait; is "and changes nothing" "$(fp)" "$after"
q "update public.sms_messages set metadata = metadata - 'send_unknown' - 'error' where id = '$M'" > /dev/null
seen() { q "select coalesce(sum(occurrences), 0) from public.platform_alerts where kind = 'staff_text_unknown'"; }; was=$(seen)
slow=$(mktemp --suffix=.sql); sed 's/^commit;$/select pg_sleep(2);\ncommit;/' "$R" > "$slow"
( "${P[@]}" -f "$slow" > "$out" 2>&1 ) & sleep 0.7
has "a hold that comes during the rollback is refused" "$(q "select public.zella_hold_staff_text('$M', 'No answer')")" NOT_AVAILABLE; wait
is "nothing is left marked, no alert is raised, and production is back exactly" "$(q "select count(*) from public.sms_messages where metadata ? 'send_unknown'") $(seen) $([ "$(fp)" = "$before" ] && echo same)" "0 $was same"
rm -f "$out" "$slow"; "${P[@]}" -f "$F" > /dev/null 2>&1; is "applied once more" "$(fp)" "$after"

# ---- grants, guard, rollback ----
is "holding is server only; resolving is never for anyone signed out" "$(one "select bool_or(has_function_privilege(r, p.oid, 'execute')) from pg_proc p, unnest(array['anon','authenticated']) r where p.proname in ('zella_hold_followup_task', 'zella_hold_staff_text', 'zella_staff_text_rate_limited', 'zella_staff_texts_settle'); select bool_or(has_function_privilege('anon', p.oid, 'execute')) from pg_proc p where p.proname in ('zella_followup_reconcile', 'zella_staff_text_reconcile')")" "f f"
def=$(q "select pg_get_functiondef('public.zella_message_policy_trg()'::regprocedure)")
q "create or replace function public.zella_message_policy_trg() returns trigger language plpgsql security definer set search_path = public as 'begin return new; end'" > /dev/null
has "apply refuses a changed function" "$("${P[@]}" -f "$F" 2>&1)" VERSION_MISMATCH
has "rollback refuses it too" "$(rb)" ROLLBACK_DRIFT; q "$def" > /dev/null; is "and nothing changed" "$(fp)" "$after"
q "create table keep as select * from public.zella_function_archive where migration = 'zella_text_unknown'; delete from public.zella_function_archive where migration = 'zella_text_unknown'" > /dev/null
has "rollback refuses without the archived originals" "$(rb)" ROLLBACK_ARCHIVE; is "and changes nothing then either" "$(fp)" "$after"
q "insert into public.zella_function_archive select * from keep; drop table keep" > /dev/null
rb > /dev/null; is "rollback brings production back exactly" "$(fp)" "$before"
rb > /dev/null; is "a second rollback changes nothing" "$(fp)" "$before"
is "it applies again" "$("${P[@]}" -f "$F" 2>&1)$(fp)" "$after"
echo "text_unknown: $((n - fails)) passed, $fails failed"; [ "$fails" = 0 ]
