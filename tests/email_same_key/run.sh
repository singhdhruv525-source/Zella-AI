#!/usr/bin/env bash
# An email whose provider gave no answer (sql/zella_email_same_key.sql; ARC-4, AUT-4, TEN-13), on an ISOLATED copy of
# production's database (tests/lib/build_live.sh). Never production; test addresses; nothing is sent. The pretend Resend
# that accepts an email and loses the answer is in n8n/test.mjs, with the real workflow code.
# It builds its own database (DB, default zsamek_<pid>) and drops it at the end.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zsamek_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists \"$DB\"" > /dev/null 2>&1' EXIT
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtA -v ON_ERROR_STOP=1 -d "$DB")
F="$REPO/sql/zella_email_same_key.sql"; R="$REPO/sql/rollback/zella_email_same_key_rollback.sql"
"$REPO/tests/lib/build_live.sh" "$DB" --until zella_email_same_key || exit 1
q() { "${P[@]}" -c "$1" 2>&1; }
one() { q "$1" | tr '\n' ' ' | sed 's/ $//'; }
n=0; fails=0
is() { n=$((n + 1)); if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: got [$2], wanted [$3]"; fails=$((fails + 1)); fi; }
has() { n=$((n + 1)); case "$2" in *"$3"*) echo "PASS $1" ;; *) echo "FAIL $1: got [$2], wanted $3"; fails=$((fails + 1)) ;; esac; }
rb() { "$REPO/sql/rollback/run.sh" "$R" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1; }
fp() { q "select md5((select string_agg(p.oid::regprocedure::text || pg_get_functiondef(p.oid) || coalesce(array_to_string(p.proacl, ','), ''), '|' order by p.oid::regprocedure::text) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f')
  || (select string_agg(table_name || column_name || data_type, '|' order by table_name, ordinal_position) from information_schema.columns where table_schema = 'public')
  || (select string_agg(indexdef, '|' order by indexname) from pg_indexes where schemaname = 'public'))"; }
# the file it follows, until that one is applied (then the baseline has it)
[ "$(q "select to_regprocedure('public.zella_hold_followup_task(uuid,text)') is not null")" = t ] || "${P[@]}" -f "$REPO/sql/zella_text_unknown.sql" > /dev/null || exit 1
before=$(fp)
is "the file applies" "$("${P[@]}" -f "$F" 2>&1)" ""; after=$(fp)
is "a second run changes nothing" "$("${P[@]}" -f "$F" 2>&1 | grep -v NOTICE)$(fp)" "$after"

A=f8400000-0000-4000-8000-00000000000a; B=f8400000-0000-4000-8000-00000000000b; C=f8400000-0000-4000-8000-0000000000c1
AP=f8400000-0000-4000-8000-0000000000a1; ADM=f8400000-0000-4000-8000-0000000000e1
id() { echo "f8400000-0000-4000-8000-0000000001$(printf %02d "$1")"; }
DAY="(select name from pg_timezone_names where name ~ '^Etc/GMT[+-][0-9]+\$' and extract(hour from now() at time zone name) = 12 limit 1)"
is "test data" "$(q "insert into auth.users (id, email, email_confirmed_at, invited_at) values ('$ADM', 'admin@example.test', now(), now());
  insert into public.platform_admins (user_id, role, is_active) values ('$ADM', 'super_admin', true);
  insert into public.businesses (id, name, timezone) select x.id, x.name, $DAY from (values ('$A'::uuid, 'A Test Salon'), ('$B'::uuid, 'B Test Salon')) x(id, name);
  insert into public.customers (id, business_id, first_name, email) values ('$C', '$A', 'Test', 'ana@example.test');
  insert into public.appointments (id, business_id, customer_id, title, status, start_time, end_time, timezone) select '$AP', '$A', '$C', 'Visit', 'confirmed', now() + interval '3 days', now() + interval '73 hours', $DAY;
  delete from public.appointment_reminders where appointment_id = '$AP'")" ""
[ "$fails" = 0 ] || { echo "email_same_key: setup failed"; exit 1; }
log() { q "select public.zella_log_outbound_email('$A', '$C', 'ana@example.test', 'hello@zella.example', '$2', '${3:-text one}', '${4:-<p>html</p>}', '$1', 'queued', '$5'::jsonb)"; }
req() { echo "{\"from\": \"Test Salon <hello@zella.example>\", \"to\": [\"ana@example.test\"], \"subject\": \"$1\", \"text\": \"${2:-text one}\", \"html\": \"${3:-<p>html</p>}\", \"reply_to\": \"salon@example.test\", \"headers\": {\"List-Unsubscribe\": \"<https://x.example/u>\"}}"; }
begin_() { q "select public.zella_email_send_begin('$1', '$2'::jsonb)"; }
# the same email and key; "again" is its own check
same() { [ "$(sed 's/"again": [a-z]*//' <<< "$1")" = "$(sed 's/"again": [a-z]*//' <<< "$2")" ] && echo same || echo "different: $1 / $2"; }
task() { q "insert into public.followup_tasks (id, business_id, customer_id, kind, channel, status, due_at, attempts, max_attempts, claimed_at) values ('$(id "$1")', '$A', '$C', 'quote_follow_up', 'email', 'in_progress', now(), 2, 2, now())"; }
mid() { q "select id from public.email_messages where metadata ->> 'dedupe_key' = '$1'"; }
unsure() { q "select public.zella_email_unsure('task', '$(id "$1")', '$2', $3, 'No answer', 15)"; }

# ---- one email, one key, one body ----
task 1; log "task:$(id 1)" "Your quote" "" "" "{\"task_id\": \"$(id 1)\", \"transport\": \"resend\"}" > /dev/null; M=$(mid "task:$(id 1)")
first=$(begin_ "$M" "$(req 'Your quote')")
has "the first try sends what the worker brought" "$first" '"state": "send"'
has "and says it is the first" "$first" '"again": false'
has "with the parts that have no column of their own" "$first" 'List-Unsubscribe'
is "the logged row says what is sent; no address is copied beside the key" "$(one "select subject || '|' || body_text from public.email_messages where id = '$M'; select metadata -> 'send' -> 'request' ? 'to' from public.email_messages where id = '$M'")" "Your quote|text one f"
is "no answer: the same email is due again, its try given back, its message still waiting" "$(unsure 1 "$M" false) $(one "select status || ':' || attempts || ':' || (due_at between now() + interval '14 minutes' and now() + interval '1 day') from public.followup_tasks where id = '$(id 1)'; select status from public.email_messages where id = '$M'")" "same_email_again pending:1:true queued"
q "update public.followup_tasks set status = 'in_progress', claimed_at = now() where id = '$(id 1)'" > /dev/null
has "the next run is told an earlier try is still waiting" "$(log "task:$(id 1)" "A new subject" "other words" "" "{\"task_id\": \"$(id 1)\"}")" '"status": "queued", "duplicate": true'
is "and gets exactly the first email and key back, whatever it brings now" "$(same "$first" "$(begin_ "$M" "$(req 'A new subject' 'other words')")")" same
has "and is told it was tried before, so no refusal of the repeat proves anything" "$(begin_ "$M" '{}')" '"again": true'
# a longer text than its column is sent whole both times
task 2; long=$(printf 'x%.0s' $(seq 1 41000)); q "insert into public.email_messages (id, business_id, customer_id, direction, status, from_email, to_email, subject, metadata) values ('$(id 2)', '$A', '$C', 'outbound', 'queued', 'hello@zella.example', 'ana@example.test', 's', '{\"task_id\": \"$(id 2)\", \"dedupe_key\": \"task:$(id 2)\"}')" > /dev/null
long1=$(echo "select public.zella_email_send_begin('$(id 2)', '$(req s t "$long")'::jsonb);" | "${P[@]}" -f - 2>&1); long2=$(begin_ "$(id 2)" '{}')
is "an email longer than its column is sent whole, and the same again" "$(same "$long1" "$long2") $(echo "$long1" | grep -c "$long")" "same 1"

# ---- when it stops ----
q "update public.email_messages set metadata = jsonb_set(metadata, '{send,at}', to_jsonb(now() - interval '19 hours 30 minutes')) where id = '$M'" > /dev/null
has "19 and a half hours after the first try it still goes, under the same key" "$(begin_ "$M" '{}')" "$(echo "$first" | grep -o '"key": "[^"]*"')"
q "update public.email_messages set metadata = jsonb_set(metadata, '{send,at}', to_jsonb(now() - interval '20 hours 1 minute')) where id = '$M'" > /dev/null
has "after 20 hours it is never sent again" "$(begin_ "$M" '{}')" '"state": "hold"'
is "a report by then holds it, even when a retry was asked for" "$(unsure 1 "$M" false) $(q "select status from public.followup_tasks where id = '$(id 1)'") $(q "select count(*) || severity from public.platform_alerts where kind = 'followup_unknown' group by severity")" "unknown unknown 1urgent"
key() { q "select metadata -> 'send' ->> 'key' from public.email_messages where id = '$1'"; }
K=$(key "$(id 2)")
is "told to hold (the same key with another body, 409): held at once" "$(unsure 2 "$(id 2)" true) $(q "select status from public.followup_tasks where id = '$(id 2)'")" "unknown unknown"
is "with its own urgent alert, its message still waiting, its key as it was: nothing sends it under a new one" "$(q "select count(*) || severity from public.platform_alerts where kind = 'followup_unknown' and meta ->> 'task_id' = '$(id 2)' group by severity") $(q "select status from public.email_messages where id = '$(id 2)'") $([ "$(key "$(id 2)")" = "$K" ] && echo same)" "1urgent queued same"
has "a run that logged it again would still be told it is waiting, never given a fresh one" "$(q "select public.zella_log_outbound_email('$A', '$C', 'ana@example.test', 'hello@zella.example', 's2', 't2', 'h2', 'task:$(id 2)', 'queued', '{}')" > /dev/null; q "select metadata -> 'send' ->> 'key' from public.email_messages where id = '$(id 2)'")" "$K"
rec() { q "select set_config('request.jwt.claims', '{\"sub\":\"$ADM\",\"role\":\"authenticated\",\"aal\":\"aal2\"}', false); set role authenticated; select public.$1"; }
has "an admin records it was not sent: it goes out once more" "$(rec "zella_followup_reconcile('$(id 1)', false)")" '"status": "pending"'
has "as a fresh email" "$(log "task:$(id 1)" "A new subject" "other words" "" "{\"task_id\": \"$(id 1)\"}")" '"duplicate": false'
fresh=$(begin_ "$M" "$(req 'A new subject' 'other words')"); has "with today's words" "$fresh" "A new subject"
is "and a new key" "$([ "$(echo "$first" | grep -o '"key": "[^"]*"')" != "$(echo "$fresh" | grep -o '"key": "[^"]*"')" ] && echo new)" new
q "select public.zella_update_outbound_email('$M', 'failed', null, 'Resend returned 422'); select public.zella_update_outbound_email('$M', 'sent', 're_1')" > /dev/null
has "a message already answered is not sent" "$(begin_ "$M" '{}')" '"state": "not_queued"'

task 5; log "task:$(id 5)" "First words" "" "" "{\"task_id\": \"$(id 5)\"}" > /dev/null; M5=$(mid "task:$(id 5)"); a5=$(begin_ "$M5" "$(req 'First words')")
is "a clear refusal of the first try is the one way to a fresh email with a new key" "$(q "select public.zella_update_outbound_email('$M5', 'failed', null, 'refused')" > /dev/null; log "task:$(id 5)" "Better words" "" "" "{\"task_id\": \"$(id 5)\"}" > /dev/null; b5=$(begin_ "$M5" "$(req 'Better words')"); echo "$b5" | grep -o '"again": [a-z]*\|Better words' | sort -u | tr '\n' ' '; [ "$(grep -o '"key": "[^"]*"' <<< "$a5")" != "$(grep -o '"key": "[^"]*"' <<< "$b5")" ] && echo new)" '"again": false Better words new'

# ---- whose email ----
task 3; log "task:$(id 3)" "s" "" "" "{\"task_id\": \"$(id 3)\"}" > /dev/null; M3=$(mid "task:$(id 3)")
has "never to another address than the one logged" "$(begin_ "$M3" '{"from": "a@b.co", "to": ["someone@else.test"], "subject": "s"}')" INVALID_REQUEST
has "another item's message is refused" "$(unsure 3 "$(id 2)" false)" MESSAGE_MISMATCH
q "update public.email_messages set metadata = metadata || '{\"transport\": \"gmail\"}' where id = '$M3'" > /dev/null
has "one tried through the business's mailbox has no key: held, never sent through Resend as well" "$(begin_ "$M3" "$(req s)")" '"state": "hold"'
# the way each try goes is on its row, as the worker's own log call writes it: the second try never leaves by another path (CodeAnt on PR 950)
for w in gmail outlook; do
  k=$([ $w = gmail ] && echo 6 || echo 7); task $k; meta() { echo "{\"task_id\": \"$(id $k)\", \"transport\": \"$1\"}"; }
  log "task:$(id $k)" "By mailbox" "" "" "$(meta $w)" > /dev/null; MK=$(mid "task:$(id $k)")
  has "$w, never answered: the next run, now through Resend, is told it is still waiting" "$(log "task:$(id $k)" "By mailbox" "" "" "$(meta resend)")" '"status": "queued", "duplicate": true'
  has "$w: and is held, with no key made for Resend" "$(begin_ "$MK" "$(req 'By mailbox')") $(q "select metadata ? 'send' from public.email_messages where id = '$MK'")" 'may have been sent."} f'
  q "select public.zella_business_email_mailbox_refused('$MK', 'quota')" > /dev/null
  has "$w: clearly refused, the fallback is a fresh email" "$(log "task:$(id $k)" "By fallback" "" "" "$(meta resend)")" '"duplicate": false'
  has "$w: and it is sent through Resend, not held" "$(begin_ "$MK" "$(req 'By fallback')")" '"state": "send"'
  q "select public.zella_update_outbound_email('$MK', 'failed', null, 'refused')" > /dev/null; log "task:$(id $k)" "By mailbox" "" "" "$(meta $w)" > /dev/null
  has "$w after a refusal by Resend, never answered: held as well" "$(begin_ "$MK" "$(req 'By mailbox')")" '"state": "hold"'
done
is "a finished item's report changes nothing" "$(q "update public.followup_tasks set status = 'done' where id = '$(id 3)'"; unsure 3 "$M3" false)" not_in_progress

# ---- reminders, with their work envelope ----
q "insert into public.appointment_reminders (id, appointment_id, business_id, customer_id, kind, channel, hours_before, due_at, status, attempts, claim_token_hash, claimed_at) values ('$(id 9)', '$AP', '$A', '$C', 'reminder', 'email', 24, now(), 'sending', 1, encode(sha256('tok'), 'hex'), now())"
log "reminder:$(id 9)" "Reminder" "" "" "{\"reminder_id\": \"$(id 9)\", \"transport\": \"resend\"}" > /dev/null; M9=$(mid "reminder:$(id 9)"); begin_ "$M9" "$(req Reminder)" > /dev/null
ru() { q "select public.zella_email_unsure('reminder', '$(id 9)', '$M9', $1, 'No answer', 15, '${3:-$A}', '${2:-tok}')"; }
has "another business's envelope is refused" "$(ru false tok "$B")" TENANT_MISMATCH
is "another run's token changes nothing" "$(ru false wrong)" CLAIM_LOST
is "no answer: the same reminder is due again" "$(ru false) $(q "select status || ':' || attempts || ':' || (claim_token_hash is null) from public.appointment_reminders where id = '$(id 9)'")" "same_email_again pending:0:true"
q "update public.appointment_reminders set status = 'sending', claim_token_hash = encode(sha256('tok'), 'hex') where id = '$(id 9)'" > /dev/null
is "told to hold: unknown" "$(ru true) $(q "select status from public.appointment_reminders where id = '$(id 9)'")" "unknown unknown"
has "an admin records it was sent" "$(rec "zella_reminder_reconcile('$(id 9)', true)")" '"status": "sent"'
is "its email is sent too" "$(q "select status from public.email_messages where id = '$M9'")" sent
q "insert into public.appointment_reminders (id, appointment_id, business_id, customer_id, kind, channel, hours_before, due_at, status, attempts) values ('$(id 10)', '$AP', '$A', '$C', 'reminder', 'email', 48, now(), 'unknown', 1)" > /dev/null
log "reminder:$(id 10)" "Reminder" "" "" "{\"reminder_id\": \"$(id 10)\", \"transport\": \"resend\"}" > /dev/null; M10=$(mid "reminder:$(id 10)"); k10=$(begin_ "$M10" "$(req Reminder)" | grep -o '"key": "[^"]*"')
has "an admin records one was not sent" "$(rec "zella_reminder_reconcile('$(id 10)', false)")" '"id": "'
is "its email is failed, so its next try is a fresh one, never dropped as a duplicate" "$(q "select status from public.email_messages where id = '$M10'") $(log "reminder:$(id 10)" "Reminder" "" "" "{\"reminder_id\": \"$(id 10)\"}" | grep -o '"duplicate": [a-z]*') $([ "$(begin_ "$M10" "$(req Reminder)" | grep -o '"key": "[^"]*"')" != "$k10" ] && echo new)" 'failed "duplicate": false new'

# ---- alert digests to the admins ----
is "email is on, in this test copy only" "$(q "set session_replication_role = replica; insert into public.platform_settings (key, value) values ('email_live', 'true'), ('email_from_address', '\"hello@zella.example\"') on conflict (key) do update set value = excluded.value")" ""
q "delete from public.platform_alerts; select public.zella_platform_alert('test_kind', 'Something happened', 'x', 'urgent', null, 'k1')" > /dev/null
c1=$(q "select public.zella_claim_admin_alert_email(25)"); ids=$(q "select '{' || string_agg(id::text, ',') || '}' from public.platform_alerts")
has "an alert is handed out" "$c1" "Something happened"
d1=$(q "select public.zella_admin_alert_email_begin('$ids', '{\"to\": [\"admin@example.test\"], \"subject\": \"One alert\"}')"); D=$(echo "$d1" | grep -o '"id": "[^"]*"' | cut -d'"' -f4)
is "no answer: another try is asked for" "$(q "select public.zella_admin_alert_email_unsure('$D', false, 'No answer', 15)")" same_email_again
q "select public.zella_platform_alert('test_kind', 'Something happened', 'other words', 'urgent', null, 'k1'); update public.platform_alerts set notified_at = now() - interval '1 hour'" > /dev/null
is "until then neither it nor its alerts are handed out again" "$(q "select public.zella_claim_admin_alert_email(25) -> 'alerts'") $(q "select public.zella_claim_admin_alert_email(25) ? 'resume'")" "[] f"
q "update public.admin_alert_email_sends set next_try_at = now()" > /dev/null
has "then the same digest is handed back" "$(q "select public.zella_claim_admin_alert_email(25) -> 'resume' ->> 'id'")" "$D"
is "with the same key and body, though the alert has changed" "$(same "$d1" "$(q "select public.zella_admin_alert_email_begin(null, null, '$D')")")" same
is "answered: sent, its addresses and text erased" "$(one "select public.zella_finish_admin_alert_email('$ids', true) ->> 'ok'; select status || ':' || (request is null) from public.admin_alert_email_sends where id = '$D'; select count(*) from public.platform_alerts where meta ? 'emailed_at'")" "true sent:true 1"
D2=$(q "select public.zella_admin_alert_email_begin('$ids', '{\"subject\": \"Two\"}') ->> 'id'"); q "update public.admin_alert_email_sends set next_try_at = now(), first_sent_at = now() - interval '21 hours' where id = '$D2'" > /dev/null
q "select public.zella_claim_admin_alert_email(25)" > /dev/null
is "after 20 hours it is given up as unknown, with one alert" "$(one "select status || ':' || (request is null) from public.admin_alert_email_sends where id = '$D2'; select count(*) from public.platform_alerts where kind = 'admin_alert_email_unknown'")" "unknown:true 1"

# ---- grants, guard, rollback ----
is "server only: functions and table" "$(one "select bool_or(has_function_privilege(r, p.oid, 'execute')) from pg_proc p, unnest(array['anon','authenticated']) r where p.pronamespace = 'public'::regnamespace and p.proname in ('zella_email_send_begin', 'zella_email_unsure', 'zella_admin_alert_email_begin', 'zella_admin_alert_email_resume', 'zella_admin_alert_email_unsure'); select bool_or(has_table_privilege(r, 'public.admin_alert_email_sends', 'select')) or not (select relrowsecurity from pg_class where oid = 'public.admin_alert_email_sends'::regclass) from unnest(array['anon','authenticated']) r")" "f f"
has "rollback refuses while an email is between tries" "$(rb)" EMAIL_UNSURE; is "and changes nothing" "$(fp)" "$after"
q "update public.email_messages set status = 'failed' where status = 'queued'" > /dev/null
# two sessions: no email starts a try between the rollback's check and its end (CodeAnt on PR 950)
q "update public.email_messages set status = 'failed' where status = 'queued'" > /dev/null
E9=f8400000-0000-4000-8000-0000000000e9; BZ=$(q "select business_id from public.email_messages limit 1")
q "alter table public.email_messages disable trigger user; insert into public.email_messages (id, business_id, direction, status, to_email, subject, metadata) values ('$E9', '$BZ', 'outbound', 'queued', 'race@example.test', 'x', '{}'); alter table public.email_messages enable trigger user" > /dev/null
beg() { echo "select public.zella_email_send_begin('$E9', '{\"from\": \"a@example.test\", \"to\": [\"race@example.test\"], \"subject\": \"x\"}')"; }
( "${P[@]}" -c "begin; $(beg); select pg_sleep(2); commit" > /dev/null 2>&1 ) & sleep 0.7
has "a first try not yet saved: the rollback waits for it, then refuses" "$(rb)" EMAIL_UNSURE; wait; is "and changes nothing" "$(fp)" "$after"
q "update public.email_messages set metadata = '{}' where id = '$E9'" > /dev/null
( "${P[@]}" -c "begin; select public.zella_admin_alert_email_begin('$ids', '{\"subject\": \"Race\"}'); select pg_sleep(2); commit" > /dev/null 2>&1 ) & sleep 0.7
has "nor a digest" "$(rb)" EMAIL_UNSURE; wait; q "delete from public.admin_alert_email_sends where status = 'sending'" > /dev/null
slow=$(mktemp --suffix=.sql); sed 's/^commit;$/select pg_sleep(2);\ncommit;/' "$R" > "$slow"
( "${P[@]}" -f "$slow" > /dev/null 2>&1 ) & sleep 0.7
has "a try that comes during the rollback is refused" "$(q "$(beg)")" NOT_AVAILABLE; wait; rm -f "$slow"
is "and leaves no key behind" "$(q "select metadata ? 'send' from public.email_messages where id = '$E9'")" f
q "delete from public.email_messages where id = '$E9'" > /dev/null; "${P[@]}" -f "$F" > /dev/null 2>&1; is "applied once more" "$(fp)" "$after"
# ---- the two step sign in policy every table has (tests/mfa_policy_gap/guard.sh checks the final state) ----
pol() { q "select count(*) from pg_policies p join pg_policies k on k.tablename = 'platform_alerts' and k.policyname = p.policyname where p.tablename = 'admin_alert_email_sends' and p.policyname = 'zella_mfa_required'
  and (p.permissive, p.cmd, p.roles, p.qual, p.with_check) is not distinct from (k.permissive, k.cmd, k.roles, k.qual, k.with_check)"; }
is "admin_alert_email_sends has the two step policy, in the form every other table has" "$(pol)" 1
q "drop policy zella_mfa_required on public.admin_alert_email_sends; create policy zella_mfa_required on public.admin_alert_email_sends for all to authenticated using (true)" > /dev/null
has "apply refuses another policy of that name" "$("${P[@]}" -f "$F" 2>&1)" "VERSION_MISMATCH: zella_mfa_required"
has "rollback refuses it too" "$(rb)" "ROLLBACK_DRIFT: zella_mfa_required"
q "drop policy zella_mfa_required on public.admin_alert_email_sends" > /dev/null; "${P[@]}" -f "$F" > /dev/null 2>&1; is "a missing one is put back" "$(pol)" 1

def=$(q "select pg_get_functiondef('public.zella_finish_admin_alert_email(uuid[],boolean,text)'::regprocedure)")
q "create or replace function public.zella_finish_admin_alert_email(p_ids uuid[], p_ok boolean, p_error text default null) returns jsonb language sql security definer set search_path = public as 'select null::jsonb'" > /dev/null
has "apply refuses a changed function" "$("${P[@]}" -f "$F" 2>&1)" VERSION_MISMATCH
has "rollback refuses it too" "$(rb)" ROLLBACK_DRIFT; q "$def" > /dev/null; is "and nothing changed" "$(fp)" "$after"
q "create temp table x(i int); create table public.keep_zz as select * from public.zella_function_archive where migration = 'zella_email_same_key'; delete from public.zella_function_archive where migration = 'zella_email_same_key'" > /dev/null
has "rollback refuses without the archived originals" "$(rb)" ROLLBACK_ARCHIVE
q "insert into public.zella_function_archive select * from public.keep_zz; drop table public.keep_zz" > /dev/null; is "and changes nothing then either" "$(fp)" "$after"
q "create table public.keep_zz as select * from public.admin_alert_email_sends" > /dev/null
rb > /dev/null; is "rollback keeps the record of what was sent" "$(q "select count(*) from public.admin_alert_email_sends")" 2
is "with its two step policy" "$(pol)" 1
q "drop table public.keep_zz; delete from public.admin_alert_email_sends" > /dev/null
rb > /dev/null; is "with no record left, everything is back exactly" "$(fp)" "$before"
is "it applies again" "$("${P[@]}" -f "$F" 2>&1 | grep -v NOTICE)$(fp)" "$after"
echo "email_same_key: $((n - fails)) passed, $fails failed"; [ "$fails" = 0 ]
