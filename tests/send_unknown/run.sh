#!/usr/bin/env bash
# A call or a social reply whose provider gave no answer (sql/zella_send_unknown.sql; ARC-4, COM-3, COM-4, NN-11), on an
# ISOLATED copy of production's database (tests/lib/build_live.sh). Never production; fake numbers; nothing is dialled.
# The pretend Vapi that loses answers is in n8n/test.mjs, with the real workflow code.
# It builds its own database (DB, default zsendu_<pid>) and drops it at the end. BEFORE=1 shows what production does today.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zsendu_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
trap 'psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists \"$DB\"" > /dev/null 2>&1' EXIT
P=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtA -v ON_ERROR_STOP=1 -d "$DB")
F="$REPO/sql/zella_send_unknown.sql"; R="$REPO/sql/rollback/zella_send_unknown_rollback.sql"
"$REPO/tests/lib/build_live.sh" "$DB" --until zella_send_unknown || exit 1
q() { "${P[@]}" -c "$1" 2>&1; }
one() { q "$1" | tr '\n' ' ' | sed 's/ $//'; }
n=0; fails=0
is() { n=$((n + 1)); if [ "$2" = "$3" ]; then echo "PASS $1"; else echo "FAIL $1: got [$2], wanted [$3]"; fails=$((fails + 1)); fi; }
has() { n=$((n + 1)); case "$2" in *"$3"*) echo "PASS $1" ;; *) echo "FAIL $1: got [$2], wanted $3"; fails=$((fails + 1)) ;; esac; }
rb() { "$REPO/sql/rollback/run.sh" "$R" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1; }
fp() { q "select md5((select string_agg(p.oid::regprocedure::text || pg_get_functiondef(p.oid) || coalesce(array_to_string(p.proacl, ','), ''), '|' order by p.oid::regprocedure::text) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind = 'f')
  || (select string_agg(table_name || column_name || data_type, '|' order by table_name, ordinal_position) from information_schema.columns where table_schema = 'public')
  || (select string_agg(indexdef, '|' order by indexname) from pg_indexes where schemaname = 'public'))"; }
A=f8500000-0000-4000-8000-00000000000a; B=f8500000-0000-4000-8000-00000000000b; C=f8500000-0000-4000-8000-0000000000c1
ADM=f8500000-0000-4000-8000-0000000000e1; OWN=f8500000-0000-4000-8000-0000000000e2; OUT=f8500000-0000-4000-8000-0000000000e3
T() { echo "f8500000-0000-4000-8000-0000000001$(printf %02d "$1")"; }
DAY="(select name from pg_timezone_names where name ~ '^Etc/GMT[+-][0-9]+\$' and extract(hour from now() at time zone name) = 12 limit 1)"
is "test data" "$(q "insert into auth.users (id, email, email_confirmed_at, invited_at) select x::uuid, x || '@example.test', now(), now() from unnest(array['$ADM', '$OWN', '$OUT']) x;
  insert into public.platform_admins (user_id, role, is_active) values ('$ADM', 'super_admin', true);
  insert into public.businesses (id, name, timezone) select x.id, x.name, $DAY from (values ('$A'::uuid, 'A Test Salon'), ('$B'::uuid, 'B Test Salon')) x(id, name);
  insert into public.business_members (business_id, user_id, role, status) values ('$A', '$OWN', 'owner', 'active'), ('$B', '$OUT', 'owner', 'active');
  insert into public.customers (id, business_id, first_name, phone) values ('$C', '$A', 'Test', '+15556670001')")" ""
[ "$fails" = 0 ] || { echo "send_unknown: setup failed"; exit 1; }
task() { q "insert into public.followup_tasks (id, business_id, customer_id, kind, channel, status, due_at, attempts, max_attempts, claimed_at) values ('$(T "$1")', '$A', '$C', 'no_show_follow_up', 'call', 'in_progress', now(), 1, 2, now())"; }
cb() { q "insert into public.callbacks (id, business_id, customer_id, contact_number, reason, status, auto_call, attempts, max_attempts, due_at, locked_at) values ('$(T "$1")', '$A', '$C', '+1555667$(printf %04d "$1")', 'missed_call', 'in_progress', true, 1, 2, now(), now())"; }
later() { q "update public.followup_tasks set claimed_at = claimed_at - interval '2 hours'; update public.callbacks set locked_at = locked_at - interval '2 hours'" > /dev/null; }
sweep() { q "select public.zella_sweep_stuck_calls(); select public.zella_recover_orphaned_work(); select public.zella_check_engine_health()" > /dev/null; }
t_() { q "select status || ':' || attempts from public.followup_tasks where id = '$(T "$1")'"; }
c_() { q "select status || ':' || attempts from public.callbacks where id = '$(T "$1")'"; }
P1=1234567890123; O=f8500000-0000-4000-8000-0000000000f1
reply() { q "insert into public.meta_connections (business_id, page_id, status) values ('$A', '$P1', 'connected') on conflict do nothing; insert into public.meta_outbox (id, business_id, page_id, channel, kind, recipient, text_body, status, attempts, claimed_at) values ('$1', '$A', '$P1', 'messenger', 'message', '999111', 'Hello', 'sending', 1, now() - interval '$2')"; }

if [ "${BEFORE:-}" = 1 ]; then
  is "two calls being made" "$(task 1; cb 2)" ""; later; sweep
  is "a follow-up call with no answer is not put back to be dialled again" "$(t_ 1 | cut -d: -f1)" in_progress
  is "nor a callback" "$(c_ 2 | cut -d: -f1)" in_progress
  is "a reply being sent when the run stopped" "$(reply "$O" '20 minutes')" ""
  is "is not sent again" "$(q "select jsonb_array_length(public.zella_meta_claim_outbox(10))")" 0
  echo "send_unknown (before): $((n - fails)) passed, $fails failed"; [ "$fails" = 0 ]; exit
fi
for f in zella_text_unknown zella_email_same_key; do   # the files it follows, until they are applied (then the baseline has them)
  case $f in zella_text_unknown) s='zella_hold_followup_task(uuid,text)' ;; *) s='zella_email_send_begin(uuid,jsonb)' ;; esac
  [ "$(q "select to_regprocedure('public.$s') is not null")" = t ] || "${P[@]}" -f "$REPO/sql/$f.sql" > /dev/null 2>&1 || exit 1
done
before=$(fp)
is "the file applies" "$("${P[@]}" -f "$F" 2>&1)" ""; after=$(fp)
is "a second run changes nothing" "$("${P[@]}" -f "$F" 2>&1 | grep -v NOTICE)$(fp)" "$after"
begin_() { q "select public.zella_call_attempt_begin('$1', '$(T "$2")', 'assistant_1', 'pn_1')"; }
att() { q "select id from public.outbound_call_attempts where source_id = '$(T "$1")' order by started_at desc limit 1"; }
ast() { q "select status from public.outbound_call_attempts where id = '$1'"; }
due() { q "update public.outbound_call_attempts set next_check_at = now() where status in ('placing', 'placed', 'unknown')" > /dev/null; }
check() { due; q "select public.zella_call_attempts_to_check(10)"; }
checked() { q "select public.zella_call_attempt_checked('$1', $2, $3, $4, $5, $6, $7)"; }

# ---- written down first, parked, never dialled twice ----
task 1; cb 2
has "a follow-up call is written down before it is asked for" "$(begin_ task 1)" '"ok": true'; X=$(att 1)
has "so is a callback" "$(begin_ callback 2)" '"ok": true'; Y=$(att 2)
has "a second attempt of the same item is refused" "$(begin_ task 1)" earlier_attempt_open
has "an item not being called now is refused" "$(q "insert into public.followup_tasks (id, business_id, customer_id, kind, channel, status, due_at) values ('$(T 3)', '$A', '$C', 'quote_follow_up', 'call', 'pending', now() + interval '1 day')"; begin_ task 3)" not_in_progress
is "no answer: unknown" "$(q "select public.zella_call_attempt_result('$X', 'unknown', null, 'vapi_no_answer')")" unknown
later; sweep
is "no sweep puts either back, and the try still counts" "$(t_ 1) $(c_ 2)" "in_progress:1 in_progress:1"
is "no claim takes them" "$(q "select public.zella_claim_followup_calls(10)")$(q "select public.zella_claim_callback_calls(10)")" "[][]"
is "the dispatcher sees it is due a look only when it is" "$(q "select public.zella_call_checks_due()"; q "update public.outbound_call_attempts set next_check_at = now() where id = '$X'" > /dev/null; q "select public.zella_call_checks_due()")" "0
1"

# ---- looked up ----
got=$(check)
has "the look names our own attempt" "$got" "$X"
has "and one whose run stopped before any answer" "$got" "$Y"
is "never the customer's number" "$(echo "$got" | grep -c 5556670001)" 0
is "not found once is not proof" "$(checked "$X" 200 false true null null null) $(t_ 1)" "check_again in_progress:1"
due; check > /dev/null
is "found, still running: looked at again" "$(checked "$X" 200 true true "'call_1'" null null) $(q "select provider_call_id from public.followup_tasks where id = '$(T 1)'")" "check_again call_1"
due; has "then that one call is asked for" "$(q "select public.zella_call_attempts_to_check(10)")" call_1
is "found and ended: its result is recorded once" "$(checked "$X" 200 true true "'call_1'" "'rescheduled'" "'Moved to Friday'") $(q "select status || ':' || outcome from public.followup_tasks where id = '$(T 1)'") $(ast "$X")" "recorded done:rescheduled finished"
is "a late second answer changes nothing" "$(checked "$X" 200 true true "'call_1'" "'declined'" null)" already_finished

# ---- never answered: a person decides ----
r=; for i in 1 2 3 4 5 6; do due; check > /dev/null; r=$(checked "$Y" 200 false true null null null); [ "$r" = held ] && break; done
is "after the last look the callback goes to Needs review, with AI calls off" "$r $(q "select status || ':' || outcome || ':' || auto_call || ':' || attempts from public.callbacks where id = '$(T 2)'")" "held needs_review:unknown:false:1"
is "one alert here and one notice to the business" "$(q "select count(*) from public.platform_alerts where kind = 'call_unknown'") $(q "select count(*) from public.staff_notifications where business_id = '$A' and kind = 'callback_review'")" "1 1"
is "it is never looked at or called again by itself" "$(due; q "select public.zella_call_attempts_to_check(10)") $(q "select public.zella_claim_callback_calls(10)")" "[] []"
task 4; begin_ task 4 > /dev/null; Z=$(att 4); q "select public.zella_call_attempt_result('$Z', 'unknown')" > /dev/null
q "update public.outbound_call_attempts set checks = 5 where id = '$Z'" > /dev/null; check > /dev/null
is "a follow-up call is held as unknown" "$(checked "$Z" null false false null null null) $(t_ 4)" "held unknown:1"
as() { echo "select set_config('request.jwt.claims', '{\"sub\":\"$1\",\"role\":\"authenticated\",\"aal\":\"aal2\"}', false); set role authenticated;"; }
has "an admin records it was not made: due once more, its try counted" "$(q "$(as "$ADM") select public.zella_followup_reconcile('$(T 4)', false)") $(t_ 4)" "pending:1"
q "update public.followup_tasks set status = 'in_progress', claimed_at = now(), attempts = 2 where id = '$(T 4)'" > /dev/null
has "then a new attempt may start" "$(begin_ task 4)" '"ok": true'; Z=$(att 4)

# ---- clear answers ----
is "placed: remembered; its report ends it as before" "$(q "select public.zella_call_attempt_result('$Z', 'placed', 'call_4')") $(q "select public.zella_record_call_result('task', '$(T 4)', 'declined', 'call_4', 'No thanks')") $(t_ 4)" "placed recorded done:2"
is "and the attempt is over at the next look" "$(due; q "select public.zella_call_attempts_to_check(10)") $(ast "$Z")" "[] finished"
cb 5; begin_ callback 5 > /dev/null; V=$(att 5)
is "a clear refusal is a failed try, tried again later as before" "$(q "select public.zella_call_attempt_result('$V', 'refused', null, 'vapi_400')") $(c_ 5) $(ast "$V")" "refused retry_scheduled:1 refused"
q "update public.callbacks set status = 'in_progress', locked_at = now(), attempts = 2 where id = '$(T 5)'" > /dev/null
has "and its next try is a new attempt" "$(begin_ callback 5)" '"ok": true'; V=$(att 5)
q "select public.zella_call_attempt_result('$V', 'placed', 'call_5'); update public.outbound_call_attempts set started_at = now() - interval '46 minutes'" > /dev/null
has "a call placed whose report never came is looked up, not dialled again" "$(check)" call_5

# ---- social replies ----
is "a reply being sent" "$(reply "$O" '1 minute')" ""
is "no clear answer: held" "$(q "select public.zella_meta_send_unknown('$O', 'no_clear_answer_timeout')") $(q "select status from public.meta_outbox where id = '$O'")" "unknown unknown"
is "one alert, one notice" "$(q "select count(*) from public.platform_alerts where kind = 'meta_send_unknown'") $(q "select count(*) from public.staff_notifications where kind = 'social_reply_unknown'")" "1 1"
O2=${O%1}2; reply "$O2" '20 minutes' > /dev/null
is "one a stopped run left is held too, never sent again" "$(q "select public.zella_meta_claim_outbox(10)") $(q "select status from public.meta_outbox where id = '$O2'")" "[] unknown"
has "the business sees both on Sending failed" "$(q "$(as "$OWN") select 'n=' || jsonb_array_length(public.zella_failed_work('$A') -> 'social') || (public.zella_failed_work('$A') -> 'social' -> 0 ->> 'unknown')")" "n=2true"
# a failed follow up says why: its reason is on the task, and the newest are the ones listed (CodeAnt on PR 951)
q "alter table public.followup_tasks disable trigger user; insert into public.followup_tasks (business_id, customer_id, kind, channel, status, outcome, outcome_notes, due_at, updated_at)
  select '$A', '$C', 'quote_follow_up', 'sms', 'failed', 'failed', case when g = 60 then 'Telnyx returned 400 (code 40310).' else 'older' end, now(), now() - interval '1 day' + make_interval(mins => g) from generate_series(1, 60) g; alter table public.followup_tasks enable trigger user" > /dev/null
is "a failed follow up comes with its reason, the newest first" "$(q "$(as "$OWN") select e.v ->> 'error' || ' ' || (e.v ->> 'outcome') || ' ' || jsonb_array_length(public.zella_failed_work('$A') -> 'tasks') from (select v from jsonb_array_elements(public.zella_failed_work('$A') -> 'tasks') v where v ->> 'kind' = 'quote_follow_up' limit 1) e" | tail -1)" "Telnyx returned 400 (code 40310). failed 50"
q "delete from public.followup_tasks where kind = 'quote_follow_up' and outcome = 'failed'" > /dev/null
# each state has its own room on the list, so newer failures never hide a reply that needs a person (CodeAnt on PR 951)
q "insert into public.meta_outbox (business_id, page_id, channel, kind, recipient, text_body, status, attempts, last_error, created_at)
  select '$A', '$P1', 'messenger', 'message', '999222', 'Hello', 'failed', 1, 'HTTP 400', now() + make_interval(secs => g) from generate_series(1, 60) g" > /dev/null
soc() { q "$(as "$OWN") select $1 from jsonb_array_elements(public.zella_failed_work('$A') -> 'social') with ordinality x(e, n)" | tail -1; }
is "60 newer failures: both unanswered replies are still listed, first; the 50 newest failures after them" "$(soc "count(*) filter (where (e ->> 'unknown')::boolean) || ' ' || max(n) filter (where (e ->> 'unknown')::boolean) || ' ' || count(*) filter (where not (e ->> 'unknown')::boolean)")" "2 2 50"
q "update public.meta_outbox set status = 'unknown' where recipient = '999222'; update public.meta_outbox set status = 'failed' where id = '$O2'" > /dev/null
is "more unanswered than fit: the oldest first, and a failure still has its own place" "$(soc "count(*) filter (where (e ->> 'unknown')::boolean) || ' ' || bool_or(e ->> 'id' = '$O')  || ' ' || count(*) filter (where not (e ->> 'unknown')::boolean)")" "50 true 1"
q "delete from public.meta_outbox where recipient = '999222'; update public.meta_outbox set status = 'unknown' where id = '$O2'" > /dev/null
has "another business can't settle it" "$(q "$(as "$OUT") select public.zella_social_mark_sent('$A', '$O')")" NOT_ALLOWED
has "nor through its own" "$(q "$(as "$OUT") select public.zella_social_mark_sent('$B', '$O')")" NOT_UNKNOWN
has "it was sent" "$(q "$(as "$OWN") select public.zella_social_mark_sent('$A', '$O')")" sent
has "it was not: sent again" "$(q "$(as "$OWN") select public.zella_retry_failed('$A', 'social', '$O2')")" queued
is "both audited" "$(q "select count(*) from public.audit_logs where business_id = '$A' and action in ('social_reply.reconciled', 'failed_work_retried')")" 2

# ---- grants, guard, rollback ----
is "server only: functions and table" "$(q "select bool_or(has_function_privilege(r, p.oid, 'execute')) from pg_proc p, unnest(array['anon','authenticated']) r where p.pronamespace = 'public'::regnamespace and p.proname in ('zella_call_attempt_begin', 'zella_call_attempt_result', 'zella_call_attempt_checked', 'zella_call_attempts_to_check', 'zella_call_checks_due', 'zella_meta_send_unknown')") $(q "select bool_or(has_table_privilege(r, 'public.outbound_call_attempts', 'select')) or not (select relrowsecurity from pg_class where oid = 'public.outbound_call_attempts'::regclass) from unnest(array['anon','authenticated']) r") $(q "select has_function_privilege('anon', 'public.zella_social_mark_sent(uuid,uuid)', 'execute')")" "f f f"
has "rollback refuses while a call is open" "$(rb)" SEND_UNKNOWN; is "and changes nothing" "$(fp)" "$after"
q "update public.outbound_call_attempts set status = 'finished' where status in ('placing', 'placed', 'unknown')" > /dev/null
# two sessions: no call starts and no reply becomes unknown between the rollback's check and its end (CodeAnt on PR 950)
task 9 > /dev/null; ( "${P[@]}" -c "begin; select public.zella_call_attempt_begin('task', '$(T 9)', 'asst', 'phone'); select pg_sleep(2); commit" > /dev/null 2>&1 ) & sleep 0.7
has "a call not yet saved: the rollback waits for it, then refuses" "$(rb)" SEND_UNKNOWN; wait; is "and changes nothing" "$(fp)" "$after"
q "update public.outbound_call_attempts set status = 'finished'; update public.followup_tasks set status = 'done' where id = '$(T 9)'" > /dev/null
task 10 > /dev/null; O3=${O%1}3; reply "$O3" '1 minute' > /dev/null
slow=$(mktemp --suffix=.sql); sed 's/^commit;$/select pg_sleep(3);\ncommit;/' "$R" > "$slow"; r1=$(mktemp)
( "${P[@]}" -f "$slow" > /dev/null 2>&1 ) & sleep 0.7
( q "select public.zella_meta_send_unknown('$O3', 'no_clear_answer_timeout')" > "$r1" ) &
has "a call that comes during the rollback is refused" "$(begin_ task 10)" NOT_AVAILABLE; wait
has "and so is a reply's hold" "$(cat "$r1")" meta_outbox_status_check
is "nothing is left open or unknown" "$(q "select count(*) from public.outbound_call_attempts where status <> 'finished'")$(q "select status from public.meta_outbox where id = '$O3'")" "0sending"
rm -f "$slow" "$r1"; q "update public.meta_outbox set status = 'failed' where id = '$O3'" > /dev/null; "${P[@]}" -f "$F" > /dev/null 2>&1; is "applied once more" "$(fp)" "$after"
# ---- the two step sign in policy every table has (tests/mfa_policy_gap/guard.sh checks the final state) ----
pol() { q "select count(*) from pg_policies p join pg_policies k on k.tablename = 'platform_alerts' and k.policyname = p.policyname where p.tablename = 'outbound_call_attempts' and p.policyname = 'zella_mfa_required'
  and (p.permissive, p.cmd, p.roles, p.qual, p.with_check) is not distinct from (k.permissive, k.cmd, k.roles, k.qual, k.with_check)"; }
is "outbound_call_attempts has the two step policy, in the form every other table has" "$(pol)" 1
q "drop policy zella_mfa_required on public.outbound_call_attempts; create policy zella_mfa_required on public.outbound_call_attempts for all to authenticated using (true)" > /dev/null
has "apply refuses another policy of that name" "$("${P[@]}" -f "$F" 2>&1)" "VERSION_MISMATCH: zella_mfa_required"
has "rollback refuses it too" "$(rb)" "ROLLBACK_DRIFT: zella_mfa_required"
q "drop policy zella_mfa_required on public.outbound_call_attempts" > /dev/null; "${P[@]}" -f "$F" > /dev/null 2>&1; is "a missing one is put back" "$(pol)" 1

def=$(q "select pg_get_functiondef('public.zella_failed_work(uuid)'::regprocedure)")
q "create or replace function public.zella_failed_work(p_business_id uuid) returns jsonb language sql stable security definer set search_path = public as 'select null::jsonb'" > /dev/null
has "apply refuses a changed function" "$("${P[@]}" -f "$F" 2>&1)" VERSION_MISMATCH
has "rollback refuses it too" "$(rb)" ROLLBACK_DRIFT; q "$def" > /dev/null; is "and nothing changed" "$(fp)" "$after"
rb > /dev/null; is "rollback keeps the record of calls asked for" "$(q "select count(*) > 0 from public.outbound_call_attempts")" t
is "with its two step policy" "$(pol)" 1
q "delete from public.outbound_call_attempts" > /dev/null; rb > /dev/null; is "with no record left, everything is back exactly" "$(fp)" "$before"
is "it applies again" "$("${P[@]}" -f "$F" 2>&1 | grep -v NOTICE)$(fp)" "$after"
echo "send_unknown: $((n - fails)) passed, $fails failed"; [ "$fails" = 0 ]
