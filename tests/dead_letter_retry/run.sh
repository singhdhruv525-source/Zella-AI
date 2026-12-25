#!/usr/bin/env bash
# sql/zella_dead_letter_retry.sql (AUT-3, AUT-4, audit of 25 Dec 2026): a dead letter's retry sends an event back only when zella_retry_event would, "Mark as reviewed" works on
# a run that has a dead letter, and the Health tab's count is the open dead letters only. On an ISOLATED copy of production now and the pending files before it (tests/lib/pending_cycle.sh), never production (QA-1). Made up people,
# businesses, events and runs only (SEC-4). BEFORE=1 runs it without the file: the event that already ran must then go back, the review of a run with a dead letter must fail, and the count must be every dead letter.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"; DB=${DB:-zdeadletter_$$}
. "$REPO/tests/lib/pending_cycle.sh"; pcy_start zella_dead_letter_retry; pcy_cycle; applied=$(fp)
RETRY='public.zella_retry_dead_letter(uuid)'; REVIEWED='public.zella_admin_run_reviewed(text,uuid,text)'; EVENT_RETRY='public.zella_retry_event(uuid,text)'
OVERVIEW='public.zella_admin_automation_overview(timestamp with time zone,timestamp with time zone)'
Z=6d1e0000-0000-4000-8000-0000000000; A=${Z}a1; B=${Z}b1; NONE='{}'
# the business's people: e1 owner, e2 admin, e3 manager, e4 staff, e5 viewer, e6 a suspended manager, e7 a manager with a second sign-in step set up; e9 owns another business.
# Zella Voice admins: f1 the owner, f2 platform operations (integrations.manage), f3 support (without it), f4 platform operations, suspended
sql="insert into public.businesses (id, name, timezone) values ('$A','Maple Test Salon','America/New_York'), ('$B','Birch Test Salon','America/New_York');
  insert into public.platform_role_permissions (role, permission) values ('platform_operations','integrations.manage'), ('support_admin','support.manage') on conflict do nothing;"; n=0
for r in owner admin manager staff viewer manager manager; do n=$((n+1)); sql="$sql insert into auth.users (id, email, email_confirmed_at) values ('${Z}e$n', 'member$n@example.test', now());
  insert into public.business_members (business_id, user_id, role, status) values ('$A','${Z}e$n','$r','$([ $n = 6 ] && echo suspended || echo active)');"; done
sql="$sql insert into auth.users (id, email, email_confirmed_at) values ('${Z}e9', 'other@example.test', now()); insert into public.business_members (business_id, user_id, role, status) values ('$B','${Z}e9','owner','active');
  insert into auth.mfa_factors (user_id, status) values ('${Z}e7', 'verified');"
for n in 1 2 3 4; do sql="$sql insert into auth.users (id, email, email_confirmed_at) values ('${Z}f$n', 'admin$n@example.test', now());
  insert into auth.identities (user_id, provider, email, identity_data) values ('${Z}f$n', 'email', 'admin$n@example.test', jsonb_build_object('sub', '${Z}f$n', 'email', 'admin$n@example.test', 'email_verified', true));"; done
o=$(q "$sql insert into public.platform_admins (user_id, role, is_active) values ('${Z}f1','zella_owner',true), ('${Z}f2','platform_operations',true), ('${Z}f3','support_admin',true), ('${Z}f4','platform_operations',false)"); [[ "$o" == *ERROR* ]] && bad "fixture: $o"
E1=${Z}e1; E3=${Z}e3; F1=${Z}f1; F2=${Z}f2
# ans <person> <aal> <call>: the call as that person, after the check every request gets (zella_pre_request); its answer, or the words of its refusal
ans() { local o; o=$(q "begin; $(as "$1" "$2") select public.zella_pre_request(); $3; commit"); grep -m1 'ERROR:' <<< "$o" | sed 's/^.*ERROR: *//' || tail -1 <<< "$o"; }
retry() { ans "${2:-$E3}" "${3:-aal2}" "select public.zella_retry_dead_letter('$1')"; }
event_retry() { ans "$F1" aal2 "select public.zella_retry_event('$1', 'Made up reason')"; }
review() { ans "${2:-$F2}" "${3:-aal2}" "select public.zella_admin_run_reviewed('workflow', '$1', ${4:-'Made up note'})"; }
# mk <business> <event status> <run status, or - for no run> <steps> <provider refs>: an event, its run and its open dead letter; prints "event dead_letter"
mk() { q "with e as (insert into public.automation_events (business_id, event_type, source, idempotency_key, status, attempts, error_category, error_message, processed_at)
            values ('$1', 'test.made_up', 'system', gen_random_uuid()::text, '$2', 5, 'invalid_input', 'Made up failure', now()) returning id, business_id),
       w as (insert into public.workflow_executions (workflow_key, event_id, business_id, status, steps, provider_refs, finished_at)
            select 'made_up_flow', id, business_id, '$3', '${4:-[]}'::jsonb, '${5:-$NONE}'::jsonb, now() from e where '$3' <> '-' returning id),
       d as (insert into public.automation_dead_letters (business_id, source_table, source_id, event_id, reason, error_category)
            select business_id, 'automation_events', id, id, 'Made up failure', 'invalid_input' from e returning id)
     select e.id || ' ' || d.id from e, d"; }
add_run() { q "insert into public.workflow_executions (workflow_key, event_id, business_id, status, steps, provider_refs, finished_at) values ('made_up_flow', '$1', '$A', '$2', '$3'::jsonb, '${4:-$NONE}'::jsonb, now())" > /dev/null; }
run_of() { q "select id from public.workflow_executions where event_id = '$1' order by started_at, id limit 1"; }
# everything stored about an event: the event, its dead letters, its runs and how many audit rows name it
snap() { q "select md5(coalesce((select to_jsonb(e)::text from public.automation_events e where e.id = '$1'), 'no event')
  || coalesce((select jsonb_agg(to_jsonb(d) order by d.id)::text from public.automation_dead_letters d where d.source_id = '$1' or d.event_id = '$1'), 'no dead letter')
  || coalesce((select jsonb_agg(to_jsonb(w) order by w.id)::text from public.workflow_executions w where w.event_id = '$1'), 'no run')
  || (select count(*) from public.audit_logs a where a.entity_id = '$1' or a.new_data ->> 'event_id' = '$1'))"; }
event() { q "select status || ':' || attempts || ':' || coalesce(next_attempt_at::text, 'no next try') || ':' || coalesce(error_category, 'no error') || ':' || (processed_at is null) from public.automation_events where id = '$1'"; }
letter() { q "select status || ':' || coalesce(resolved_by::text, 'nobody') || ':' || (resolved_at is not null) from public.automation_dead_letters where id = '$1'"; }
would_claim() { q "begin; select count(*) from public.zella_claim_events(100) c where c.id = '$1'; rollback"; }   # what the worker's next claim takes, undone again

# ---- the Health tab's count (zella_admin_automation_overview): the open dead letters, not every dead letter ----
overview() { ans "${1:-$F1}" "${2:-aal2}" "select public.zella_admin_automation_overview(null, null) ->> 'dead_letters_open'"; }
is "the copy starts with no dead letter" "$(q "select count(*) from public.automation_dead_letters") $(overview)" "0 0"
q "insert into public.automation_dead_letters (business_id, source_table, source_id, reason, status, resolved_by, resolved_at) values ('$A', 'made_up_table', gen_random_uuid(), 'Made up failure', 'open', null, null),
     ('$A', 'made_up_table', gen_random_uuid(), 'Made up failure', 'retried', '$E3', now()), ('$B', 'made_up_table', gen_random_uuid(), 'Made up failure', 'dismissed', '${Z}e9', now())" > /dev/null
is "one open, one retried and one dismissed dead letter count as 1" "$(overview)" 1
is "the rest of the answer has the parts it had" "$(ans "$F1" aal2 "select string_agg(k, ' ' order by k) from jsonb_object_keys(public.zella_admin_automation_overview(null, null)) k")" "automations dead_letters_open from latest_failure runs success_rate to waiting workflows"
for p in e1:"the business's owner" f3:"an admin without businesses.view" f4:"a suspended admin"; do is "${p#*:} can't read the Health numbers" "$(overview "${Z}${p%:*}")" NOT_ALLOWED; done
has "signed out: no" "$(q "begin; set local role anon; select public.zella_admin_automation_overview(null, null); commit")" "permission denied"; has "an admin before giving the code: no" "$(overview "$F1" aal1)" MFA_REQUIRED
q "delete from public.automation_dead_letters where source_table = 'made_up_table'" > /dev/null

# ---- (a) the audit's case, made by the real functions: an event fails, an admin sends it back, it runs and sends a message; its dead letter is still open ----
EV=$(q "insert into public.automation_events (business_id, event_type, source, idempotency_key) values ('$A', 'test.made_up', 'system', gen_random_uuid()::text) returning id")
is "the worker claims the event" "$(q "select count(*) from public.zella_claim_events(100) c where c.id = '$EV'")" 1
R1=$(q "select public.zella_start_execution('made_up_flow', '$A', '$EV')")
is "its run fails before any step is done, and the event becomes a dead letter" "$(q "select public.zella_finish_execution('$R1', false, 'route', '[{\"name\":\"route\",\"status\":\"failed\"}]', '{}', 'invalid_input', 'Made up failure', true)::text || ' ' || public.zella_complete_event('$EV', false, 'invalid_input', 'Made up failure')")" "true dead_letter"
DL=$(q "select id from public.automation_dead_letters where source_id = '$EV'")
is "an admin sends the event back; its dead letter stays open" "$(event_retry "$EV") $(letter "$DL")" "queued open:nobody:false"
q "select count(*) from public.zella_claim_events(100)" > /dev/null; R2=$(q "select public.zella_start_execution('made_up_flow', '$A', '$EV')")
is "this time it runs: a text is sent and the event is processed" "$(q "select public.zella_finish_execution('$R2', true, 'send_text', '[{\"name\":\"send_text\",\"status\":\"sent\"}]', '{}')::text || ' ' || public.zella_complete_event('$EV', true)")" "true processed"
s=$(snap "$EV"); want=$(event_retry "$EV"); got=$(retry "$DL")
is "a manager's retry of that dead letter is refused, in the words zella_retry_event gives" "$got" "NOT_RETRYABLE: Only failed events can be sent back. Reload the page."
is "the same answer as zella_retry_event's for that event" "$got" "$want"
is "nothing changed: the event, its runs, its dead letter, the audit record" "$(snap "$EV")" "$s"
is "the event is still processed and its dead letter open" "$(q "select status from public.automation_events where id = '$EV'") $(letter "$DL")" "processed open:nobody:false"
is "the worker's next claim does not take it, so the text is not sent twice" "$(would_claim "$EV")" 0
has "and no new run of it can start" "$(q "select public.zella_start_execution('made_up_flow', '$A', '$EV')")" EVENT_NOT_CLAIMED
is "it has its two runs, one sent step" "$(q "select count(*) || ' ' || count(*) filter (where steps @> '[{\"status\":\"sent\"}]') from public.workflow_executions where event_id = '$EV'")" "2 1"
is "the manager can dismiss the dead letter instead" "$(ans "$E3" aal2 "select public.zella_dismiss_dead_letter('$DL', 'Made up note')") $(letter "$DL")" "t dismissed:$E3:true"

# ---- the same dead letter pressed at each moment after an admin's retry: while the event waits again, while it runs, after it ran ----
ONLY_FAILED="NOT_RETRYABLE: Only failed events can be sent back. Reload the page."
EV=$(q "insert into public.automation_events (business_id, event_type, source, idempotency_key) values ('$A', 'test.made_up', 'system', gen_random_uuid()::text) returning id")
q "select count(*) from public.zella_claim_events(100)" > /dev/null; R1=$(q "select public.zella_start_execution('made_up_flow', '$A', '$EV')")
q "select public.zella_finish_execution('$R1', false, 'route', '[{\"name\":\"route\",\"status\":\"failed\"}]', '{}', 'invalid_input', 'Made up failure', true), public.zella_complete_event('$EV', false, 'invalid_input', 'Made up failure')" > /dev/null
DL=$(q "select id from public.automation_dead_letters where source_id = '$EV'")
is "an admin sends a failed event back: it waits again, its dead letter still open" "$(event_retry "$EV") $(q "select status || ':' || attempts from public.automation_events where id = '$EV'") $(letter "$DL")" "queued received:0 open:nobody:false"
s=$(snap "$EV"); is "a manager's retry of that dead letter, while the event waits again, is refused" "$(retry "$DL")" "$ONLY_FAILED"
is "nothing changed: the event waits as the admin left it, the dead letter is open, no audit row" "$(snap "$EV")" "$s"
is "the worker takes the event once" "$(q "select count(*) from public.zella_claim_events(100) c where c.id = '$EV'") $(q "select status || ':' || attempts from public.automation_events where id = '$EV'")" "1 processing:1"
R2=$(q "select public.zella_start_execution('made_up_flow', '$A', '$EV')"); s=$(snap "$EV")
is "pressed while its new run is going: refused" "$(retry "$DL")" "$ONLY_FAILED"; is "nothing changed, and the claim is still the worker's" "$(snap "$EV") $(q "select status || ':' || attempts from public.automation_events where id = '$EV'")" "$s processing:1"
is "the run sends its text and the event is processed" "$(q "select public.zella_finish_execution('$R2', true, 'send_text', '[{\"name\":\"send_text\",\"status\":\"sent\"}]', '{}')::text || ' ' || public.zella_complete_event('$EV', true)")" "true processed"
s=$(snap "$EV"); is "pressed after it ran and succeeded: refused" "$(retry "$DL")" "$ONLY_FAILED"; is "nothing changed" "$(snap "$EV")" "$s"
is "the worker's next claim does not take it" "$(would_claim "$EV")" 0
is "the text went out once: two runs, one sent step, the event processed after one more try" "$(q "select count(*) || ' ' || count(*) filter (where steps @> '[{\"status\":\"sent\"}]') from public.workflow_executions where event_id = '$EV'") $(q "select status || ':' || attempts from public.automation_events where id = '$EV'")" "2 1 processed:1"
is "the dead letter is still open, for a person to close" "$(letter "$DL")" "open:nobody:false"

# ---- (b) every case zella_retry_event refuses is refused here too, with its words, and nothing changes ----
same_refusal() {   # <what> <event> <dead letter>
  local s a b; s=$(snap "$2"); a=$(event_retry "$2"); b=$(retry "$3")
  [[ "$a" == NOT_RETRYABLE:* ]] && [ "$b" = "$a" ] && [ "$(snap "$2")" = "$s" ] && ok "refused as zella_retry_event refuses it, nothing changed: $1" \
    || bad "$1: zella_retry_event said '$a', the dead letter's retry said '$b', changed: $([ "$(snap "$2")" = "$s" ] && echo no || echo "yes, the event is $(event "$2")")"; }
for st in sent succeeded done ok; do read -r ev dl <<< "$(mk $A failed failed "[{\"status\":\"$st\"},{\"status\":\"failed\"}]")"; same_refusal "a step of its run is $st" "$ev" "$dl"; done
has "it says how many steps" "$(retry "$dl")" "1 step(s) of an earlier run already succeeded"
read -r ev dl <<< "$(mk $A failed failed '[{"status":"failed"}]')"; add_run "$ev" failed '[{"status":"sent"},{"status":"done"}]'; add_run "$ev" cancelled '[{"status":"ok"}]'
same_refusal "steps of other runs of the event succeeded" "$ev" "$dl"; has "counted over every run" "$(retry "$dl")" "3 step(s)"
read -r ev dl <<< "$(mk $A failed failed '[]' '{"telnyx":"made_up_ref"}')"; same_refusal "a provider received a request" "$ev" "$dl"; has "it says so" "$(retry "$dl")" "A provider already received a request"
read -r ev dl <<< "$(mk $A failed failed '[{"status":"failed"}]')"; add_run "$ev" failed '[]' '{"resend":"made_up_ref"}'; same_refusal "a provider received a request in another run" "$ev" "$dl"
for st in succeeded running; do read -r ev dl <<< "$(mk $A failed $st)"; same_refusal "a run of it is $st" "$ev" "$dl"; done
has "it says so" "$(retry "$dl")" "already ran or is running"
read -r ev dl <<< "$(mk $A failed failed '[{"status":"failed"}]')"; add_run "$ev" running '[]'; same_refusal "a second run of it is running" "$ev" "$dl"
for st in received processing processed rejected; do read -r ev dl <<< "$(mk $A $st failed '[{"status":"failed"}]')"; same_refusal "the event is $st, not failed" "$ev" "$dl"; done
read -r ev dl <<< "$(mk $A processing running)"; same_refusal "the event is being worked on now" "$ev" "$dl"
# an event that is gone, and one of another business (only server code writes dead letters; the retry still never crosses, TEN-3)
GONE=$(q "select gen_random_uuid()"); dl=$(q "insert into public.automation_dead_letters (business_id, source_table, source_id, reason) values ('$A', 'automation_events', '$GONE', 'Made up failure') returning id")
same_refusal "its event is no longer stored" "$GONE" "$dl"
evb=$(q "insert into public.automation_events (business_id, event_type, source, idempotency_key, status, attempts) values ('$B', 'test.made_up', 'system', gen_random_uuid()::text, 'failed', 5) returning id")
dl=$(q "insert into public.automation_dead_letters (business_id, source_table, source_id, reason) values ('$A', 'automation_events', '$evb', 'Made up failure') returning id")
s=$(snap "$evb"); has "a dead letter that names another business's event is refused" "$(retry "$dl")" "NOT_RETRYABLE: Only failed events can be sent back."; is "and that event is untouched" "$(snap "$evb")" "$s"

# ---- and what zella_retry_event allows still goes back (one of each pair by the admin, its twin by the dead letter) ----
goes_back() {   # <what> <run status or -> <steps> <provider refs>
  local a b ev dl ev2 dl2; read -r ev dl <<< "$(mk $A failed "$2" "${3:-[]}" "${4:-$NONE}")"; read -r ev2 dl2 <<< "$(mk $A failed "$2" "${3:-[]}" "${4:-$NONE}")"
  a=$(event_retry "$ev"); b=$(retry "$dl2")
  [ "$a" = queued ] && [ "$b" = t ] && [ "$(event "$ev2")" = "received:0:no next try:no error:true" ] && [ "$(letter "$dl2")" = "retried:$E3:true" ] && [ "$(would_claim "$ev2")" = 1 ] \
    && ok "sent back, as zella_retry_event sends it back: $1" || bad "$1: zella_retry_event said '$a', the dead letter's retry said '$b'; the event is $(event "$ev2"), the dead letter $(letter "$dl2")"
  LAST_EV=$ev2; LAST_DL=$dl2; }
goes_back "a failed run with no step done" failed '[{"status":"failed"}]'
is "audited with who and the dead letter's reason" "$(q "select user_id || ' ' || (old_data ->> 'reason') from public.audit_logs where action = 'automation.dead_letter_retried' and entity_id = '$LAST_EV'")" "$E3 Made up failure"
is "a second retry of the same dead letter says it is done" "$(retry "$LAST_DL")" ALREADY_RESOLVED
RETRIED_EV=$LAST_EV; RETRIED_DL=$LAST_DL
goes_back "no run at all" -
goes_back "a cancelled run, steps skipped or failed" cancelled '[{"status":"skipped"},{"status":"failed"}]'
goes_back "steps and provider notes that are not a list or an object" failed '{"status":"sent"}' '[]'
dl=$(q "insert into public.automation_dead_letters (business_id, source_table, source_id, reason) values ('$A', 'made_up_table', gen_random_uuid(), 'Made up failure') returning id")
is "a dead letter of something else is still for a person" "$(retry "$dl")" MANUAL_ONLY
# the rule is zella_retry_event's own text; a file that changes that function must change this one too
RULE="if e\.id is null or e\.status <> 'failed'.*Check the provider first\.';\s+end if;"
is "the checks are zella_retry_event's, word for word" "$(q "select replace(substring(pg_get_functiondef('$EVENT_RETRY'::regprocedure) from \$r\$$RULE\$r\$), 'p_event_id', 'e.id') = substring(pg_get_functiondef('$RETRY'::regprocedure) from \$r\$$RULE\$r\$)")" t
is "zella_retry_event is the version the rule was copied from (a file that changes it changes zella_retry_dead_letter too)" "$(q "select md5(pg_get_functiondef('$EVENT_RETRY'::regprocedure))")" 7684599b2e92746009cba061d7e034d4
# a trigger's refusal on the event (sql/zella_erase_customer_unkeyed_copies.sql adds one for an erased customer's events) reaches the caller as it is
read -r ev dl <<< "$(mk $A failed failed '[{"status":"failed"}]')"; s=$(snap "$ev")
q "create function public.zdlt_refuse() returns trigger language plpgsql as \$f\$ begin raise exception 'NOT_RETRYABLE: This event is about a customer who was erased, so it is never run again.'; end \$f\$;
   create trigger zdlt_refuse before update on public.automation_events for each row when (old.id = '$ev' and new.status is distinct from old.status) execute function public.zdlt_refuse()" > /dev/null
is "a trigger's refusal on the event comes through unchanged" "$(retry "$dl")" "NOT_RETRYABLE: This event is about a customer who was erased, so it is never run again."; is "and nothing changed" "$(snap "$ev")" "$s"
q "drop trigger zdlt_refuse on public.automation_events; drop function public.zdlt_refuse()" > /dev/null

# ---- (c) who may call, as today ----
for p in e1:owner e2:admin e3:manager; do read -r ev dl <<< "$(mk $A failed failed '[{"status":"failed"}]')"; is "the business's ${p#*:} may retry" "$(retry "$dl" "${Z}${p%:*}") $(letter "$dl")" "t retried:${Z}${p%:*}:true"; done
read -r ev dl <<< "$(mk $A failed failed '[{"status":"failed"}]')"; read -r ev2 dl2 <<< "$(mk $A failed failed '[{"status":"sent"}]')"; s=$(snap "$ev")
for p in e4:staff e5:"a viewer" e6:"a suspended manager" e9:"another business's owner" f1:"a Zella Voice owner who is not a member"; do
  is "${p#*:} can't" "$(retry "$dl" "${Z}${p%:*}")" NOT_ALLOWED; is "and learns nothing about the event" "$(retry "$dl2" "${Z}${p%:*}")" NOT_ALLOWED; done
is "a dead letter that isn't there: the same answer" "$(retry "$(q "select gen_random_uuid()")")" NOT_ALLOWED
has "signed out: no" "$(q "begin; set local role anon; select public.zella_retry_dead_letter('$dl'); commit")" "permission denied"
is "server code is not a manager" "$(q "begin; set local role service_role; select public.zella_retry_dead_letter('$dl'); commit" | grep -c NOT_ALLOWED)" 1
has "a manager with a second sign-in step, before giving the code: no" "$(retry "$dl" "${Z}e7" aal1)" MFA_REQUIRED; is "none of them changed anything" "$(snap "$ev")" "$s"
is "with the code: yes" "$(retry "$dl" "${Z}e7" aal2)" t
# "Mark as reviewed", on runs with no dead letter (those worked before too)
plain_run() { q "insert into public.workflow_executions (workflow_key, business_id, status, needs_manual, finished_at) values ('made_up_flow', '$A', 'failed', true, now()) returning id"; }
run=$(plain_run); runs() { q "select needs_manual::text || ' ' || (select count(*) from public.audit_logs where action = 'automation.failure_reviewed' and entity_id = '$1') from public.workflow_executions where id = '$1'"; }
for p in e1:"the business's owner" f3:"an admin without integrations.manage" f4:"a suspended admin"; do is "${p#*:} can't mark a run reviewed" "$(review "$run" "${Z}${p%:*}")" NOT_ALLOWED; done
has "signed out: no" "$(q "begin; set local role anon; select public.zella_admin_run_reviewed('workflow', '$run', 'Made up note'); commit")" "permission denied"
has "an admin before giving the code: no" "$(review "$run" "$F2" aal1)" MFA_REQUIRED
is "a note is needed" "$(review "$run" "$F2" aal2 "'  '")" REASON_REQUIRED; is "only a workflow run" "$(ans "$F2" aal2 "select public.zella_admin_run_reviewed('run', '$run', 'Made up note')")" INVALID_KIND
is "a run that isn't there" "$(review "$(q "select gen_random_uuid()")")" NOT_FOUND; is "none of them changed the run or wrote an audit row" "$(runs "$run")" "true 0"
is "an admin with integrations.manage may, on a run with no dead letter, as before" "$(review "$run") $(runs "$run")" '{"reviewed": true, "dead_letters_resolved": 0} false 1'
run2=$(plain_run); is "and the Zella Voice owner" "$(review "$run2" "$F1") $(runs "$run2")" '{"reviewed": true, "dead_letters_resolved": 0} false 1'
is "who may call them is as before" "$(q "select string_agg(has_function_privilege(r, f, 'execute')::text, ' ') from unnest(array['$RETRY','$REVIEWED','$OVERVIEW']) f, unnest(array['anon','authenticated','service_role']) r")" "false true true false true true false true true"

# ---- (d) "Mark as reviewed" on a run with a dead letter ----
read -r ev dl <<< "$(mk $A failed failed '[{"status":"sent"},{"status":"failed"}]')"; run=$(run_of "$ev"); q "update public.workflow_executions set needs_manual = true where id = '$run'" > /dev/null
read -r evb dlb <<< "$(mk $B failed failed '[{"status":"failed"}]')"; kept=$(q "select md5(to_jsonb(w)::text) from (select id, status, steps, provider_refs, error_category, error_message, finished_at from public.workflow_executions where id = '$run') w")
is "a run with an open dead letter is marked reviewed" "$(review "$run")" '{"reviewed": true, "dead_letters_resolved": 1}'
is "its dead letter is dismissed, with who and when" "$(letter "$dl")" "dismissed:$F2:true"
is "the run no longer needs a person, and is otherwise as it was" "$(q "select needs_manual::text from public.workflow_executions where id = '$run'") $(q "select md5(to_jsonb(w)::text) from (select id, status, steps, provider_refs, error_category, error_message, finished_at from public.workflow_executions where id = '$run') w")" "false $kept"
is "audited: who, the business, the note and how many dead letters" "$(q "select user_id || ' ' || business_id || ' ' || (new_data ->> 'note') || ' ' || (new_data ->> 'dead_letters_resolved') from public.audit_logs where action = 'automation.failure_reviewed' and entity_id = '$run'")" "$F2 $A Made up note 1"
is "the event is not sent back by it" "$(q "select status || ':' || attempts from public.automation_events where id = '$ev'")" "failed:5"
is "no dead letter of the run is left open" "$(q "select count(*) from public.automation_dead_letters where event_id = '$ev' and status = 'open'")" 0
is "another business's dead letter is untouched" "$(letter "$dlb")" "open:nobody:false"
is "the dismissed one can't be retried" "$(retry "$dl")" ALREADY_RESOLVED
w=$(q "select resolved_at from public.automation_dead_letters where id = '$dl'")
is "marked again: nothing left to close, who and when stay the first" "$(review "$run" "$F1") $(letter "$dl") $(q "select resolved_at = '$w' from public.automation_dead_letters where id = '$dl'")" '{"reviewed": true, "dead_letters_resolved": 0} '"dismissed:$F2:true t"
w=$(q "select resolved_at from public.automation_dead_letters where id = '$RETRIED_DL'")
is "a dead letter a manager retried keeps its own who and when" "$(review "$(run_of "$RETRIED_EV")") $(letter "$RETRIED_DL") $(q "select resolved_at = '$w' from public.automation_dead_letters where id = '$RETRIED_DL'")" '{"reviewed": true, "dead_letters_resolved": 0} '"retried:$E3:true t"
is "after all of the above the Health tab counts the open dead letters, fewer than there are" "$(overview) $(q "select (count(*) filter (where status = 'open') < count(*))::text from public.automation_dead_letters")" "$(q "select count(*) filter (where status = 'open') from public.automation_dead_letters") true"
[ "${BEFORE:-0}" = 1 ] || is "only that count's line changed in the function" "$(q "select replace(regexp_replace(pg_get_functiondef('$OVERVIEW'::regprocedure), '\n\s*-- zella_dead_letter_retry:[^\n]*', ''), \$t\$where status = 'open'));\$t\$, \$t\$where status <> 'resolved'));\$t\$) = (select definition from public.zella_function_archive where migration = 'zella_dead_letter_retry' and signature = '$OVERVIEW')")" t
is "every dead letter is in a state the table has" "$(q "select count(*) from public.automation_dead_letters where status not in ('open', 'retried', 'dismissed')")" 0

# ---- (e) drift: a changed version stops the file and the rollback, and changes nothing ----
if [ "${BEFORE:-0}" != 1 ]; then
  is "the suite's own rows changed no function, trigger or archive row" "$(fp)" "$applied"
  def=$(q "select pg_get_functiondef('$RETRY'::regprocedure)")
  q "create or replace function public.zella_retry_dead_letter(p_id uuid) returns boolean language sql security definer set search_path = 'public' as \$\$ select true \$\$" > /dev/null; c=$(fp)
  has "a changed zella_retry_dead_letter stops the file" "$(run "$F")" VERSION_MISMATCH; has "and the rollback" "$(run "$RB")" ROLLBACK_DRIFT; is "neither changed anything" "$(fp)" "$c"
  "${PD[@]}" -c "$def" > /dev/null; is "put back" "$(fp)" "$applied"
  def=$(q "select pg_get_functiondef('$EVENT_RETRY'::regprocedure)")
  q "do \$\$ begin execute replace(pg_get_functiondef('$EVENT_RETRY'::regprocedure), 'Reload the page.', 'Reload.'); end \$\$" > /dev/null; c=$(fp)
  has "a zella_retry_event that is not the one the rule was copied from stops the file" "$(run "$F")" "VERSION_MISMATCH: public.zella_retry_event(uuid,text)"; is "which changed nothing" "$(fp)" "$c"
  "${PD[@]}" -c "$def" > /dev/null; is "put back" "$(fp)" "$applied"
  def=$(q "select pg_get_functiondef('$OVERVIEW'::regprocedure)")
  q "do \$\$ begin execute replace(pg_get_functiondef('$OVERVIEW'::regprocedure), '30 days', '31 days'); end \$\$" > /dev/null; c=$(fp)
  has "a changed zella_admin_automation_overview stops the file" "$(run "$F")" VERSION_MISMATCH; has "and the rollback" "$(run "$RB")" ROLLBACK_DRIFT; is "neither changed anything" "$(fp)" "$c"
  "${PD[@]}" -c "$def" > /dev/null; is "put back" "$(fp)" "$applied"
  q "alter table public.automation_dead_letters drop constraint automation_dead_letters_status_check, add constraint automation_dead_letters_status_check check (status in ('open', 'retried', 'dismissed', 'resolved'))" > /dev/null
  has "another list of dead letter states stops the file" "$(run "$F")" "VERSION_MISMATCH: automation_dead_letters_status_check"
  q "alter table public.automation_dead_letters drop constraint automation_dead_letters_status_check, add constraint automation_dead_letters_status_check check (status = any (array['open'::text, 'retried'::text, 'dismissed'::text]))" > /dev/null
  run "$F" > /dev/null && [ "$(fp)" = "$applied" ] && ok "with production's list it applies again, changing nothing" || bad "the file after the check was put back"
  q "create table public.zdlt_hold as select * from public.zella_function_archive where migration = 'zella_dead_letter_retry' and signature = '$RETRY'; delete from public.zella_function_archive where migration = 'zella_dead_letter_retry' and signature = '$RETRY'" > /dev/null; c=$(fp)
  has "an original missing from the archive stops the rollback" "$(run "$RB")" ROLLBACK_ARCHIVE; has "and the file" "$(run "$F")" VERSION_MISMATCH; is "neither changed anything" "$(fp)" "$c"
  q "insert into public.zella_function_archive select * from public.zdlt_hold; drop table public.zdlt_hold" > /dev/null; is "put back" "$(fp)" "$applied"
fi
pcy_drift "create or replace function public.zella_admin_run_reviewed(p_kind text, p_id uuid, p_note text) returns jsonb language sql security definer set search_path = 'public' as \$\$ select '{}'::jsonb \$\$"
pcy_end
