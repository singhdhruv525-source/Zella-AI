#!/usr/bin/env bash
# An opt-out always wins at the moment of sending (sql/zella_opt_out_at_send.sql; NN-8, REQ-AUT-06, REQ-AUT-07, REQ-MSG-02; audit
# R4-1): the last database step before every provider checks again under a lock the opt-out also takes, and an opt-out ends
# the person's waiting messages and calls. ISOLATED copy of production plus every file before this one in the deploy order;
# never production; fake numbers; nothing is sent. Builds its own databases (DB, default zoptout_<pid>) and drops them.
#   BEFORE=1  the same checks without the file: they fail, which is the finding
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; NAME=zella_opt_out_at_send
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zoptout_$$}; DB1=$DB; DB2=${DB}_b
. "$REPO/tests/lib/isolated_guard.sh"; for d in "$DB" "$DB2"; do zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$d" || exit 1; done
A0=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -q); W=$(mktemp -d)
trap '"${A0[@]}" -c "drop database if exists \"$DB2\" with (force)" -c "drop database if exists \"$DB1\" with (force)" > /dev/null 2>&1; rm -rf "$W"' EXIT
F="$REPO/sql/$NAME.sql"; R="$REPO/sql/rollback/${NAME}_rollback.sql"
{ "$REPO/tests/lib/build_live.sh" "$DB" && "$REPO/tests/lib/state_before.sh" "$DB" $NAME; } > /dev/null || { echo "FAIL build"; exit 1; }
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtA -v ON_ERROR_STOP=1 -d "$DB")
q() { "${P[@]}" -c "$1" 2>&1; }
one() { q "$1" | tr '\n' ' ' | sed 's/ $//'; }
n=0; fails=0
is() { n=$((n + 1)); if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: got [$2], wanted [$3]"; fails=$((fails + 1)); fi; }
has() { n=$((n + 1)); case "$2" in *"$3"*) echo "PASS $1" ;; *) echo "FAIL $1: got [$2], wanted $3"; fails=$((fails + 1)) ;; esac; }
rb() { "$REPO/sql/rollback/run.sh" "$R" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1; }
fp() { q "select md5((select string_agg(p.oid::regprocedure::text || pg_get_functiondef(p.oid) || coalesce(array_to_string(p.proacl, ','), ''), '|' order by p.oid::regprocedure::text) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f')
  || (select string_agg(tgrelid::regclass::text || pg_get_triggerdef(oid), '|' order by tgrelid::regclass::text, tgname) from pg_trigger where not tgisinternal)
  || (select string_agg(indexdef, '|' order by indexname) from pg_indexes where schemaname = 'public'))"; }

if [ "${BEFORE:-}" != 1 ]; then
  before=$(fp); is "the file applies" "$("${P[@]}" -f "$F" 2>&1)" ""; after=$(fp)
  is "a second run changes nothing" "$("${P[@]}" -f "$F" 2>&1)$(fp)" "$after"
  is "the new functions are the server's own: no app or service key calls them" "$(q "select count(*) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('zella_contact_address_lock', 'zella_item_purpose', 'zella_send_purpose', 'zella_send_refused', 'zella_opt_out_cancel', 'zella_opt_out_lock_trg', 'zella_opt_out_cancel_trg', 'zella_opt_out_flags_trg')
    and (has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('authenticated', p.oid, 'execute') or has_function_privilege('service_role', p.oid, 'execute'))")" 0
  "${A0[@]}" -c "create database \"$DB2\" template \"$DB\"" || { echo "FAIL copy"; exit 1; }
fi

# ---- fixtures: business A with its own registered number stood in for (that check has its own suite), business B ----
A=f9400000-0000-4000-8000-00000000000a; B=f9400000-0000-4000-8000-00000000000b; OWN=f9400000-0000-4000-8000-0000000000e1
id() { echo "f9400000-0000-4000-8000-0000000$(printf %05d "$1")"; }
DAY="(select name from pg_timezone_names where name ~ '^Etc/GMT[+-][0-9]+\$' and extract(hour from now() at time zone name) = 12 limit 1)"
is "test data" "$(q "create or replace function public.zella_text_sender(p_business_id uuid) returns jsonb language sql stable as \$f\$ select jsonb_build_object('from', '+15555550100') \$f\$;
  insert into auth.users (id, email, email_confirmed_at) values ('$OWN', 'owner@example.test', now());
  insert into public.businesses (id, name, timezone) select x.id, x.name, $DAY from (values ('$A'::uuid, 'A Test Salon'), ('$B'::uuid, 'B Test Salon')) x(id, name);
  insert into public.business_members (business_id, user_id, role, status) values ('$A', '$OWN', 'owner', 'active');
  insert into public.profiles (id, phone) values ('$OWN', '+15556679999') on conflict (id) do update set phone = excluded.phone;
  alter table public.followup_tasks disable trigger zella_message_policy; alter table public.customers disable trigger zella_welcome_new_customer")" ""
[ "$fails" = 0 ] || { echo "opt_out_at_send: setup failed"; exit 1; }
# person <n> [<business>]: a customer with a phone and an email of their own
PH() { echo "+1555667$(printf %04d "$1")"; }; EM() { echo "p$1@example.test"; }
person() { q "insert into public.customers (id, business_id, first_name, phone, email) values ('$(id "$1")', '${2:-$A}', 'Test', '${3:-$(PH "$1")}', '${4-$(EM "$1")}')"; }
# task <n> <person> <kind> <channel> [<status>] ; rem <n> <person> <channel> [<status>]: with the claim token tok when claimed
task() { q "insert into public.followup_tasks (id, business_id, customer_id, kind, channel, status, due_at, attempts, max_attempts, claimed_at, claim_token_hash, claim_expires_at)
  select '$(id "$1")', '${6:-$A}', '$(id "$2")', '$3', '$4', '${5:-pending}', now(), 1, 3, case when '${5:-pending}' = 'in_progress' then now() end,
         case when '${5:-pending}' = 'in_progress' and '$4' = 'sms' then encode(sha256('tok'), 'hex') end, case when '${5:-pending}' = 'in_progress' and '$4' = 'sms' then now() + interval '20 minutes' end"; }
rem() { q "insert into public.appointments (id, business_id, customer_id, title, status, start_time, end_time, timezone) values ('$(id $((50000 + $1)))', '$A', '$(id "$2")', 'Visit', 'confirmed', now() + interval '$1 days', now() + interval '$1 days 1 hour', 'America/New_York');
  delete from public.appointment_reminders where appointment_id = '$(id $((50000 + $1)))';
  insert into public.appointment_reminders (id, business_id, appointment_id, customer_id, kind, channel, due_at, status, attempts, claim_token_hash) values ('$(id "$1")', '$A', '$(id $((50000 + $1)))', '$(id "$2")', 'reminder', '$3', now(), '${4:-pending}', 1,
    case when '${4:-pending}' = 'sending' then encode(sha256('tok'), 'hex') end)"; }
ts() { q "select status || ':' || coalesce(outcome, '-') || ':' || channel from public.followup_tasks where id = '$(id "$1")'"; }
rs() { q "select status || ':' || coalesce(error, '-') || ':' || channel from public.appointment_reminders where id = '$(id "$1")'"; }
sms() { q "select public.zella_log_outbound_sms('$A', '$(id "$2")', '${4:-$(PH "$2")}', '+15555550100', 'Hello. Reply STOP to opt out.', '$3:$(id "$1")', 'queued', jsonb_build_object('$([ "$3" = task ] && echo task_id || echo reminder_id)', '$(id "$1")', 'claim_token', 'tok'))"; }
mail() { q "select public.zella_log_outbound_email('$A', '$(id "$2")', '$(EM "$2")', 'hello@zella.example', 'Hello', 'text', '<p>text</p>', '$3:$(id "$1")', 'queued', jsonb_build_object('$([ "$3" = task ] && echo task_id || echo reminder_id)', '$(id "$1")', 'claim_token', 'tok', 'transport', '${4:-resend}'))"; }
stop() { q "select public.zella_handle_inbound_sms_keyword('$A', '${2:-$(PH "$1")}', 'STOP')"; }
unsub() { q "select public.zella_unsubscribe_email(public.zella_unsubscribe_token('$A', '$(id "$1")'))"; }
msgs() { q "select count(*) from public.$1 where direction = 'outbound' and customer_id = '$(id "$2")'${3:+ and status = '$3'}"; }
quiet() { "${P[@]}" -c "$1" > /dev/null 2>&1; }
# the opt-out without its waiting work ended: what the last check has to catch by itself (the switch is a trigger the file makes)
nocancel() { quiet "alter table public.contact_consents ${1} trigger zzz_zella_opt_out_cancel"; quiet "alter table public.customers ${1} trigger zzz_zella_opt_out_flags"; }

# ---- 1. the text: prepared, then STOP, then logged to send ----
nocancel disable
person 1 > /dev/null; task 101 1 quote_follow_up sms in_progress > /dev/null
has "prepare allows the text" "$(q "select public.zella_can_contact('$A', '$(id 1)', 'sms', 'transactional')")" t
has "then STOP arrives" "$(stop 1)" opted_out
has "the last step refuses the text" "$(sms 101 1 task)" '"status": "blocked"'
is "nothing is queued, so nothing is counted or billed" "$(msgs sms_messages 1)" 0
is "the item is finished as opted out" "$(ts 101)" "skipped:opted_out:sms"
is "and the worker's own late finish changes nothing" "$(q "select public.zella_skip_followup_task('$(id 101)', '$A', 'tok', 'x')") $(ts 101)" "CLAIM_LOST skipped:opted_out:sms"
person 2 > /dev/null; rem 102 2 sms sending > /dev/null; stop 2 > /dev/null
has "a reminder the same" "$(sms 102 2 reminder)" opted_out; is "finished as opted out" "$(rs 102)" "skipped:opted_out:sms"
person 3 > /dev/null; task 103 3 quote_follow_up sms in_progress > /dev/null
has "someone who opted out of nothing still gets theirs" "$(sms 103 3 task)" '"status": "queued"'
is "with no claim token stored" "$(q "select count(*) from public.sms_messages where metadata ? 'claim_token'")" 0
stop 3 > /dev/null; is "a text already handed over is answered as before: it can't be called back" "$(sms 103 3 task | grep -o '"duplicate": true\|"status": "queued"' | sort | tr '\n' ' ')" '"duplicate": true "status": "queued" '
person 4 > /dev/null; person 5 "$A" "$(PH 4)" > /dev/null; task 105 5 quote_follow_up sms in_progress > /dev/null; stop 4 > /dev/null
has "a STOP from a phone two customers share stops both" "$(sms 105 5 task "$(PH 4)")" opted_out
person 6 > /dev/null; person 7 "$B" "$(PH 6)" > /dev/null; stop 6 > /dev/null
is "but never another business's" "$(q "select public.zella_can_contact('$B', '$(id 7)', 'sms', 'transactional')")" t
person 8 > /dev/null; task 108 8 quote_follow_up sms in_progress > /dev/null; quiet "update public.customers set do_not_contact = true where id = '$(id 8)'"
has "do not contact, set by staff, is caught too" "$(sms 108 8 task)" opted_out
person 9 > /dev/null; rem 109 9 sms sending > /dev/null; quiet "update public.appointment_reminders set status = 'cancelled', claim_token_hash = null where id = '$(id 109)'"
has "a reminder cancelled meanwhile (the booking moved) is not sent" "$(sms 109 9 reminder)" '"reason": "cancelled"'
is "a staff alert is not a customer message: a text with no customer is untouched" "$(q "select public.zella_log_outbound_sms('$A', null, '+15556679999', '+15555550100', 'Team note. Reply STOP to opt out.', 'staffnote:1', 'queued', '{\"staff_alert\": \"true\"}') ->> 'status'")" queued

# ---- 2. email: logged, then opted out, then the step right before Resend or the mailbox ----
person 11 > /dev/null; task 111 11 quote_follow_up email in_progress > /dev/null; quiet "update public.customers set do_not_email = true where id = '$(id 11)'"
has "an email is refused where it is logged" "$(mail 111 11 task)" opted_out; is "finished as opted out" "$(ts 111) $(msgs email_messages 11)" "skipped:opted_out:email 0"
person 12 > /dev/null; rem 112 12 email sending > /dev/null; quiet "update public.customers set do_not_email = true where id = '$(id 12)'"
has "an email reminder is refused too" "$(mail 112 12 reminder)" opted_out; is "its claim is finished by its token" "$(rs 112)" "skipped:opted_out:email"
# as Follow-up Emails calls it: that queue has no work envelope yet (ARCHITECTURE, F-06), so its items have no token to give (CodeAnt on PR 968)
person 91 > /dev/null; task 191 91 quote_follow_up email in_progress > /dev/null; quiet "update public.customers set do_not_email = true where id = '$(id 91)'"
is "the claim for follow-up emails, its base included, makes no claim token" "$(q "select count(*) > 0 and not bool_or(prosrc ~ 'claim_token') from pg_proc where pronamespace = 'public'::regnamespace and proname ~ '^zella_claim_followup_emails'")" t
is "a claimed follow-up email holds no claim token" "$(q "select claim_token_hash is null from public.followup_tasks where id = '$(id 191)'")" t
has "with none given, the last check still refuses it" "$(q "select public.zella_log_outbound_email('$A', '$(id 91)', '$(EM 91)', 'hello@zella.example', 'Hello', 'text', '<p>text</p>', 'task:$(id 191)', 'queued', jsonb_build_object('task_id', '$(id 191)', 'transport', 'resend'))")" opted_out
is "and finishes it, with nothing logged to send" "$(ts 191) $(msgs email_messages 91)" "skipped:opted_out:email 0"
req() { echo "{\"from\": \"S <hello@zella.example>\", \"to\": [\"$(EM "$1")\"], \"subject\": \"Hello\", \"text\": \"text\", \"html\": \"<p>text</p>\"}"; }
mid() { q "select id from public.email_messages where metadata ->> 'dedupe_key' = '$2:$(id "$1")'"; }
person 13 > /dev/null; task 113 13 quote_follow_up email in_progress > /dev/null; mail 113 13 task > /dev/null; quiet "update public.customers set do_not_email = true where id = '$(id 13)'"
has "logged, then opted out: the last step before Resend refuses" "$(q "select public.zella_email_send_begin('$(mid 113 task)', '$(req 13)')")" '"state": "blocked"'
is "its message is blocked, never failed" "$(msgs email_messages 13 blocked)" 1
person 14 > /dev/null; task 114 14 quote_follow_up email in_progress > /dev/null; mail 114 14 task > /dev/null; M=$(mid 114 task); q "select public.zella_email_send_begin('$M', '$(req 14)')" > /dev/null
quiet "update public.customers set do_not_email = true where id = '$(id 14)'"
has "an earlier try with no answer may have gone out: held for a person, not sent again, not called blocked" "$(q "select public.zella_email_send_begin('$M', '$(req 14)')")" '"state": "hold"'
is "its message stays as it was" "$(msgs email_messages 14 queued)" 1
person 15 > /dev/null; task 115 15 quote_follow_up email in_progress > /dev/null; mail 115 15 task gmail > /dev/null; quiet "update public.customers set do_not_email = true where id = '$(id 15)'"
has "the business's own mailbox gets no key for it" "$(q "select public.zella_business_email_mailbox_credentials('$(mid 115 task)')")" '"reason": "opted_out"'
is "and the message is blocked" "$(msgs email_messages 15 blocked)" 1
# CodeAnt on PR 950: a try through the mailbox that was never answered never goes out again through Resend, opted out meanwhile or not
person 90 > /dev/null; task 190 90 quote_follow_up email in_progress > /dev/null; mail 190 90 task gmail > /dev/null
has "a lost mailbox try: the next run is told it is still waiting" "$(mail 190 90 task resend)" '"status": "queued", "duplicate": true'
has "and the step before Resend holds it" "$(q "select public.zella_email_send_begin('$(mid 190 task)', '$(req 90)')")" '"state": "hold"'
quiet "update public.customers set do_not_email = true where id = '$(id 90)'"
has "opted out since: still held, as it may have gone out" "$(q "select public.zella_email_send_begin('$(mid 190 task)', '$(req 90)')")" '"state": "hold"'
is "and never called blocked" "$(msgs email_messages 90 queued)" 1
person 16 > /dev/null; q "select public.zella_record_consent('$A', 'email', 'opted_in', 'web_form', '$(id 16)', null, '$(EM 16)', 'marketing')" > /dev/null
task 116 16 lead_reactivation email in_progress > /dev/null; rem 117 16 email sending > /dev/null; unsub 16 > /dev/null
has "an unsubscribe stops the marketing email" "$(mail 116 16 task)" opted_out
has "and leaves the booking reminder alone" "$(mail 117 16 reminder)" '"status": "queued"'

# ---- 3. calls and social replies ----
person 21 > /dev/null; task 121 21 quote_follow_up call in_progress > /dev/null; quiet "update public.customers set do_not_call = true where id = '$(id 21)'"
has "a call is refused where it is written down, right before Vapi" "$(q "select public.zella_call_attempt_begin('task', '$(id 121)', 'a', 'p')")" '"why": "opted_out"'
is "no attempt exists, the task is over" "$(q "select count(*) from public.outbound_call_attempts where source_id = '$(id 121)'") $(ts 121)" "0 cancelled:opted_out:call"
cb() { q "insert into public.callbacks (id, business_id, customer_id, contact_number, reason, status, auto_call, attempts, max_attempts, locked_at) values ('$(id "$1")', '$A', $2, '$3', 'requested', '${4:-in_progress}', true, 1, 2, case when '${4:-in_progress}' = 'in_progress' then now() end)"; }
cs() { q "select status || ':' || coalesce(outcome, '-') || ':' || auto_call from public.callbacks where id = '$(id "$1")'"; }
person 22 > /dev/null; cb 122 "'$(id 22)'" "$(PH 22)" > /dev/null; quiet "update public.customers set do_not_call = true where id = '$(id 22)'"
has "a callback the same" "$(q "select public.zella_call_attempt_begin('callback', '$(id 122)', 'a', 'p')")" opted_out; is "and it is over" "$(cs 122)" "cancelled:do_not_contact:false"
cb 123 null +15556670023 > /dev/null; q "select public.zella_record_consent('$A', 'call', 'opted_out', 'verbal_call', null, '+15556670023', null, 'transactional')" > /dev/null
has "a caller who is no customer yet, by their number" "$(q "select public.zella_call_attempt_begin('callback', '$(id 123)', 'a', 'p')")" opted_out
person 24 > /dev/null; cb 124 "'$(id 24)'" "$(PH 24)" > /dev/null; stop 24 > /dev/null
has "a STOP to texts doesn't stop a call they asked for" "$(q "select public.zella_call_attempt_begin('callback', '$(id 124)', 'a', 'p')")" '"ok": true'
is "social test data" "$(q "insert into public.meta_connections (business_id, page_id, status) values ('$A', '1234567', 'connected')" | head -1)" ""
reply() { person "$1" > /dev/null; q "insert into public.conversations (id, business_id, customer_id, channel, status) values ('$(id $((60000 + $1)))', '$A', '$(id "$1")', 'messenger', 'open');
  insert into public.meta_outbox (id, business_id, conversation_id, page_id, channel, kind, recipient, text_body, status, claimed_at) values ('$(id $((61000 + $1)))', '$A', '$(id $((60000 + $1)))', '1234567', 'messenger', 'message', '12345', 'Hi', '${2:-sending}', now())"; }
ms() { q "select status || ':' || coalesce(last_error, '-') from public.meta_outbox where id = '$(id $((61000 + $1)))'"; }
is "a social reply being sent" "$(reply 25)" ""; quiet "update public.customers set do_not_contact = true where id = '$(id 25)'"
q "select public.zella_meta_send_token('$(id 61025)')" > /dev/null; is "do not contact: it gets no key and is cancelled" "$(ms 25)" "cancelled:opted_out"

# ---- 4. two sessions: never both an opt-out and a text queued after it ----
bg() { ( "${P[@]}" -c "$1" > "$W/$2" 2>&1 ) & }
waiting() { local i; for i in $(seq 60); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and wait_event_type = 'Lock'")" -gt 0 ] && return 0; sleep 0.1; done; return 1; }
# the other session has done its part and holds its locks (it sleeps before it commits); no fixed wait, the server is shared
holding() { local i; for i in $(seq 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and wait_event = 'PgSleep'")" -gt 0 ] && return 0; sleep 0.1; done; echo "FAIL the other session never got its locks"; fails=$((fails + 1)); return 1; }
person 31 > /dev/null; task 131 31 quote_follow_up sms in_progress > /dev/null
bg "begin; select public.zella_handle_inbound_sms_keyword('$A', '$(PH 31)', 'STOP'); select pg_sleep(2); commit" stop; holding
( sms 131 31 task > "$W/text" ) & is "STOP first, not yet saved: the text waits for it" "$(waiting && echo waits)" waits; wait
has "and is refused" "$(cat "$W/text")" opted_out
is "nothing went" "$(msgs sms_messages 31)" 0
person 32 > /dev/null; person 33 "$A" "$(PH 32)" > /dev/null; task 133 33 quote_follow_up sms in_progress > /dev/null
bg "begin; select public.zella_handle_inbound_sms_keyword('$A', '$(PH 32)', 'STOP'); select pg_sleep(2); commit" stop; holding
( sms 133 33 task "$(PH 32)" > "$W/text" ) & is "the same when the STOP is recorded on the other customer of that phone" "$(waiting && echo waits)" waits; wait
has "and is refused too" "$(cat "$W/text")" opted_out
person 34 > /dev/null; task 134 34 quote_follow_up sms in_progress > /dev/null
bg "begin; select public.zella_log_outbound_sms('$A', '$(id 34)', '$(PH 34)', '+15555550100', 'Hello. Reply STOP to opt out.', 'task:$(id 134)', 'queued', jsonb_build_object('task_id', '$(id 134)', 'claim_token', 'tok')); select pg_sleep(1.2); commit" send; holding
t0=$(date +%s%N); ( stop 34 > "$W/late"; echo $((($(date +%s%N) - t0) / 1000000)) > "$W/took" ) & is "the text first: the STOP waits a moment" "$(waiting && echo waits)" waits; wait
has "then is recorded" "$(cat "$W/late")" opted_out; took=$(cat "$W/took")
is "that text was handed over before the opt-out, the only one that may go" "$(q "select bool_and(m.created_at < c.recorded_at) from public.sms_messages m, public.contact_consents c where m.customer_id = '$(id 34)' and c.customer_id = '$(id 34)' and c.purpose = 'marketing'")" t
is "the opt-out waited only for that one step" "$([ $took -lt 3000 ] && echo yes || echo "$took ms")" yes
nocancel enable

# ---- 5. the opt-out ends what is waiting ----
person 41 "$A" "$(PH 41)" "" > /dev/null; rem 141 41 sms > /dev/null; task 142 41 quote_follow_up sms > /dev/null; task 143 41 quote_follow_up sms in_progress > /dev/null; rem 144 41 sms sending > /dev/null
stop 41 > /dev/null
is "a waiting reminder and follow up text are cancelled, with the reason" "$(rs 141) $(ts 142)" "cancelled:opted_out:sms cancelled:opted_out:sms"
is "claimed ones too, and their claims are void" "$(rs 144) $(ts 143) $(q "select (select claim_token_hash from public.appointment_reminders where id = '$(id 144)') is null and (select claim_token_hash from public.followup_tasks where id = '$(id 143)') is null")" "cancelled:opted_out:sms cancelled:opted_out:sms t"
is "the worker holding one is told so and sends nothing" "$(sms 143 41 task | grep -c opted_out) $(msgs sms_messages 41)" "1 0"
person 42 > /dev/null; rem 145 42 sms > /dev/null; task 146 42 quote_follow_up sms > /dev/null; task 147 42 reply_help sms > /dev/null; stop 42 > /dev/null
is "with an email address the service ones go by email, as they did before; a reply to the text ends" "$(rs 145) $(ts 146) $(ts 147)" "pending:-:email pending:-:email cancelled:opted_out:sms"
person 43 > /dev/null; q "select public.zella_record_consent('$A', 'email', 'opted_in', 'web_form', '$(id 43)', null, '$(EM 43)', 'marketing')" > /dev/null
task 148 43 lead_reactivation email > /dev/null; rem 149 43 email > /dev/null; task 150 43 lead_reactivation email in_progress > /dev/null; unsub 43 > /dev/null
is "a marketing unsubscribe ends marketing email only: the booking reminder stays" "$(ts 148) $(ts 150) $(rs 149)" "cancelled:opted_out:email cancelled:opted_out:email pending:-:email"
person 44 "$A" "$(PH 44)" "" > /dev/null; task 151 44 quote_follow_up sms in_progress > /dev/null; sms 151 44 task > /dev/null; task 152 44 quote_follow_up sms > /dev/null;
rem 153 44 sms > /dev/null; quiet "update public.appointment_reminders set status = 'unknown' where id = '$(id 153)'"; stop 44 > /dev/null
is "one already handed to the provider and one held as unknown are left alone; the waiting one ends" "$(ts 151) $(rs 153) $(ts 152)" "in_progress:-:sms unknown:-:sms cancelled:opted_out:sms"
person 45 > /dev/null; task 154 45 quote_follow_up call > /dev/null; cb 155 "'$(id 45)'" "$(PH 45)" scheduled > /dev/null; rem 156 45 sms > /dev/null
q "select public.zella_record_consent('$A', 'call', 'opted_out', 'verbal_call', '$(id 45)', null, null, 'transactional')" > /dev/null
is "don't call me: the callback ends, the follow up goes by text, texts stay" "$(cs 155) $(ts 154) $(rs 156)" "cancelled:do_not_contact:false pending:-:sms pending:-:sms"
person 46 > /dev/null; rem 157 46 sms > /dev/null; task 158 46 quote_follow_up email in_progress > /dev/null; reply 47 queued > /dev/null
quiet "update public.customers set do_not_contact = true where id in ('$(id 46)', '$(id 47)')"
is "do not contact ends everything, social replies too" "$(rs 157) $(ts 158) $(ms 47)" "cancelled:opted_out:sms cancelled:opted_out:email cancelled:opted_out"
person 48 > /dev/null; person 49 "$B" "$(PH 48)" > /dev/null; task 159 49 quote_follow_up sms pending "$B" > /dev/null; stop 48 > /dev/null
is "another business's waiting text is untouched" "$(ts 159)" "pending:-:sms"
# the shared number (D-124, D-178): every business that texted them from it
quiet "insert into public.sms_messages (business_id, customer_id, direction, status, to_number, message_body, sent_at) select business_id, id, 'outbound', 'sent', phone, 'x', now() from public.customers where id in ('$(id 48)', '$(id 49)')"
q "select public.zella_shared_number_stop('$(PH 48)', 'STOP')" > /dev/null
is "a STOP to the shared number ends the waiting text of every business it covers" "$(ts 159 | cut -d: -f1-2)" "$(q "select case when public.zella_valid_email(email) then 'pending:-' else 'cancelled:opted_out' end from public.customers where id = '$(id 49)'")"
is "by text never again there" "$(q "select public.zella_can_contact('$B', '$(id 49)', 'sms', 'transactional')")" f
person 50 "$A" "$(PH 50)" "" > /dev/null; person 51 "$A" "+15556679051" "" > /dev/null; task 160 50 quote_follow_up sms > /dev/null; stop 51 +15556679051 > /dev/null
is "a merge that brings an opt-out ends the kept customer's waiting texts" "$(q "begin; select set_config('request.jwt.claims', '{\"sub\":\"$OWN\",\"role\":\"authenticated\",\"aal\":\"aal2\"}', true); select public.zella_merge_customers('$A', '$(id 50)', '$(id 51)') ->> 'kept'; commit" | tail -1 | cut -c1-8) $(ts 160)" "f9400000 cancelled:opted_out:sms"
person 55 > /dev/null; person 56 > /dev/null; for i in 55 56; do q "select public.zella_record_consent('$A', 'email', 'opted_in', 'web_form', '$(id $i)', null, '$(EM $i)', 'marketing')" > /dev/null; done
task 163 55 lead_reactivation email > /dev/null; task 164 55 quote_follow_up email > /dev/null; unsub 56 > /dev/null
q "begin; select set_config('request.jwt.claims', '{\"sub\":\"$OWN\",\"role\":\"authenticated\",\"aal\":\"aal2\"}', true); select public.zella_merge_customers('$A', '$(id 55)', '$(id 56)') ->> 'kept'; commit" > /dev/null
is "a merge that brings only a marketing unsubscribe ends only the marketing email" "$(ts 163) $(ts 164)" "cancelled:opted_out:email pending:-:email"
person 52 "$A" "$(PH 52)" "" > /dev/null; task 161 52 quote_follow_up sms > /dev/null
q "begin; select set_config('request.jwt.claims', '{\"sub\":\"$OWN\",\"role\":\"authenticated\",\"aal\":\"aal2\"}', true); set local role authenticated; select public.zella_set_contact_preferences('$A', '$(id 52)', null, true, null, null); commit" > /dev/null
is "staff ticking no texts does the same" "$(ts 161)" "cancelled:opted_out:sms"
person 53 "$A" "$(PH 53)" "" > /dev/null; q "insert into public.conversations (id, business_id, customer_id, channel, status) values ('$(id 60053)', '$A', '$(id 53)', 'sms', 'open'); select public.zella_sms_queue_reply('$A', '$(id 53)', '$(id 60053)', 'Hello there')" > /dev/null; stop 53 > /dev/null
is "a typed reply still waiting is blocked, with the reason" "$(q "select status || ':' || (metadata ->> 'error') from public.sms_messages where customer_id = '$(id 53)' and direction = 'outbound'")" "blocked:opted_out"
person 54 "$A" "$(PH 54)" "" > /dev/null; task 162 54 quote_follow_up sms > /dev/null; stop 54 > /dev/null; q "select public.zella_handle_inbound_sms_keyword('$A', '$(PH 54)', 'START')" > /dev/null
is "START later doesn't bring the cancelled one back" "$(ts 162)" "cancelled:opted_out:sms"
is "and a new text is allowed again" "$(q "select public.zella_can_contact('$A', '$(id 54)', 'sms', 'transactional')")" t

# ---- 6. no deadlock, and an opt-out is never refused ----
person 71 "$A" "$(PH 71)" "" > /dev/null; task 171 71 quote_follow_up sms > /dev/null
bg "begin; select 1 from public.followup_tasks where id = '$(id 171)' for update; select pg_sleep(1.5); commit" hold; holding
t0=$(date +%s%N); has "a waiting item someone else holds doesn't hold the opt-out up" "$(stop 71)" opted_out; took=$((($(date +%s%N) - t0) / 1000000)); wait
is "it is skipped, not waited for" "$([ $took -lt 1200 ] && echo yes || echo "$took ms")" yes
quiet "update public.followup_tasks set status = 'in_progress', claimed_at = now(), claim_token_hash = encode(sha256('tok'), 'hex') where id = '$(id 171)'"; has "and the last step still refuses it" "$(sms 171 71 task)" opted_out
person 72 > /dev/null; person 73 "$A" "$(PH 72)" "$(EM 72)" > /dev/null
for i in $(seq 1 25); do task $((20100 + i)) $((72 + i % 2)) quote_follow_up sms > /dev/null; done
storm() { local i; for i in $(seq 1 25); do case $1 in
  send) sms $((20000 + $2 * 100 + i)) $((72 + i % 2)) task "$(PH 72)";; stop) stop 72;; start) q "select public.zella_handle_inbound_sms_keyword('$A', '$(PH 72)', 'START')";;
  pref) q "update public.customers set do_not_sms = not do_not_sms where id = '$(id 73)'"; q "select public.zella_record_consent('$A', 'sms', 'opted_out', 'system', '$(id 73)', '$(PH 72)', null, 'transactional')";;
  mail) q "select public.zella_log_outbound_email('$A', '$(id $((72 + i % 2)))', '$(EM 72)', 'hello@zella.example', 'Hello', 'text', '<p>text</p>', 'task:$(id $((30000 + i)))', 'queued', jsonb_build_object('task_id', '$(id $((30000 + i)))'))" ;;
  unsub) q "select public.zella_unsubscribe_email(public.zella_unsubscribe_token('$A', '$(id $((72 + i % 2)))'))"; q "update public.customers set do_not_email = not do_not_email where id = '$(id 72)'";;
  dnc) q "update public.customers set do_not_contact = not do_not_contact where phone = '$(PH 72)'";;
  esac; done; }
( storm send 1 & storm mail 6 & storm mail 7 & storm unsub 8 & storm dnc 9 & storm send 2 & storm stop 3 & storm start 4 & storm pref 5 & wait ) > "$W/storm" 2>&1
is "the storm really sent and stopped" "$(grep -c '"duplicate": false' "$W/storm" | sed 's/^[1-9][0-9]*$/yes/') $(grep -c '"action": "opted_out"' "$W/storm")" "yes 25"
is "texts, emails, STOPs, STARTs, unsubscribes and staff changes for two customers with one phone and email, 9 sessions at once: no deadlock, no error" "$(grep -ciE 'deadlock|ERROR' "$W/storm")" 0
is "no text is ever logged while the latest answer was an opt-out" "$(q "select count(*) from public.sms_messages m where m.direction = 'outbound' and m.customer_id in ('$(id 72)', '$(id 73)') and m.metadata ->> 'dedupe_key' like 'task:%'
  and (select c.status from public.contact_consents c where c.business_id = '$A' and c.phone_digits = public.zella_digits(m.to_number) and c.channel = 'sms' and c.purpose = 'transactional' and c.recorded_at < m.created_at - interval '3 seconds' order by c.recorded_at desc limit 1) = 'opted_out'
  and not exists (select 1 from public.contact_consents c where c.business_id = '$A' and c.phone_digits = public.zella_digits(m.to_number) and c.channel = 'sms' and c.purpose = 'transactional' and c.status = 'opted_in' and c.recorded_at between m.created_at - interval '3 seconds' and m.created_at + interval '3 seconds')")" 0
person 74 "$A" "$(PH 74)" "" > /dev/null; task 174 74 quote_follow_up sms > /dev/null
quiet "create function public.zz_boom() returns trigger language plpgsql as \$f\$ begin raise exception 'BOOM'; end \$f\$; create trigger zz_boom before update on public.followup_tasks for each row execute function public.zz_boom()"
has "even when ending the waiting work fails, the opt-out is recorded" "$(stop 74)" opted_out
is "and one alert says so" "$(q "select count(*) from public.platform_alerts where kind = 'opt_out_cancel_failed' and business_id = '$A'")" 1
quiet "drop trigger zz_boom on public.followup_tasks; drop function public.zz_boom()"

if [ "${BEFORE:-}" = 1 ]; then echo "opt_out_at_send (before the file): $((n - fails)) passed, $fails failed"; [ "$fails" = 0 ]; exit; fi

# ---- 7. drift and rollback, on the copy without test data ----
DB=$DB2; P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtA -v ON_ERROR_STOP=1 -d "$DB")
q "create or replace function public.zella_item_purpose(p_kind text) returns text language sql immutable as \$f\$ select 'x' \$f\$" > /dev/null
has "the rollback refuses a function changed since" "$(rb)" ROLLBACK_DRIFT
has "and so does the file" "$("${P[@]}" -f "$F" 2>&1)" VERSION_MISMATCH
quiet "drop function public.zella_item_purpose(text)"; is "a missing one is made again" "$("${P[@]}" -f "$F" 2>&1)$(fp)" "$after"
rb > /dev/null; is "rollback brings everything back exactly" "$(fp)" "$before"
rb > /dev/null; is "a second rollback changes nothing" "$(fp)" "$before"
"${P[@]}" -f "$F" > /dev/null 2>&1; is "it applies again" "$(fp)" "$after"
echo "opt_out_at_send: $((n - fails)) passed, $fails failed"; [ "$fails" = 0 ]
