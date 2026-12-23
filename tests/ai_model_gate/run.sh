#!/usr/bin/env bash
# sql/zella_ai_model_gate.sql on an ISOLATED copy of production's schema (tests/lib/build_live.sh), never production
# (QA-1). Made up people and made up model values only (SEC-4: test-model-a, test-model-b; never a real model name,
# AI-19). Checks: before, the server key writes any model value live for everyone (the gap); applies, again, rolls back,
# again, applies again; the allowed list starts with the stored values; only an owner adds a value; a request needs
# ai.configure, a listed value and a reason; with no evaluation run, or a failed one, the owner's approval is refused
# (NEEDS_PASSING_EVAL) and nothing changes; after a passing run an owner who did not ask approves and it applies,
# audited with the run; reject, expiry, cancel; the server key can't write a model setting directly; grants; the
# rollback refuses while a request waits, then removes the functions and keeps every row.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zella_fixc}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "${ZPG_HOST:-/var/lib/postgresql/zella-sec}" "${ZPG_PORT:-55433}" "$DB" || exit 1   # its own database: never another server's, never the shared template
# sql/zella_ai_model_gate.sql is applied on production (sql/MANIFEST), and later files changed functions it guards, so a
# build of production now refuses it (VERSION_MISMATCH). Every check below is about this file, so the copy is
# production as it was just before the file (build_live --until), the state the file was written for and applied to.
"$REPO/tests/lib/build_live.sh" "$DB" --until zella_ai_model_gate || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
F="$REPO/sql/zella_ai_model_gate.sql"; RB="$REPO/sql/rollback/zella_ai_model_gate_rollback.sql"
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1"; }
srv() { "${P[@]}" -c "set client_min_messages = warning" -c "set role service_role" -c "$1" 2>&1 | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | head -1; }
U=c9000000-0000-0000-0000-00000000000
# 1 owner, 2 second owner, 3 platform operations with ai.configure, 4 read only admin
q "insert into auth.users (id, email, invited_at) values ('${U}1','owner@model.test',now()), ('${U}2','owner2@model.test',now()), ('${U}3','ops@model.test',now()), ('${U}4','ro@model.test',now());
   insert into public.platform_admins (user_id, role) values ('${U}1','zella_owner'), ('${U}2','zella_owner'), ('${U}3','platform_operations'), ('${U}4','read_only_admin');
   delete from public.platform_role_permissions where role in ('platform_operations','read_only_admin');
   insert into public.platform_role_permissions (role, permission) values ('platform_operations','ai.configure'), ('platform_operations','businesses.view'), ('read_only_admin','businesses.view');
   insert into public.platform_settings (key, value) values ('voice_llm_model', '\"test-model-a\"'), ('voice_llm_provider', '\"test-provider\"'), ('call_intel_model', '{\"not\": \"a string\"}')
   on conflict (key) do update set value = excluded.value" > /dev/null || exit 1
val() { q "select value #>> '{}' from public.platform_settings where key = '$1'"; }

[ "$(srv "begin; update public.platform_settings set value = '\"anything-at-all\"' where key = 'voice_llm_model' returning value #>> '{}'; rollback")" = "anything-at-all" ] \
  && ok "before: the server key writes any model value, live for every business (the gap)" || bad "before"

state() { q "select (select count(*) from pg_proc where proname like 'zella_ai_model_%') || '/' || (select count(*) from pg_trigger where tgname = 'zella_ai_model_guard')"; }
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = "8/1" ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; exit 1; }
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies again (idempotent)" || bad "second apply"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(state)" = "0/0" ] && ok "rollback removes the functions and the guard" || bad "rollback: $(state)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = "8/1" ] && ok "applies again after the rollback" || bad "re-apply"
[ "$(val voice_llm_model)" = "test-model-a" ] && ok "applying changes no setting" || bad "apply changed a value"
[ "$(q "select string_agg(setting_key || '=' || value, ',' order by setting_key) from public.ai_model_choices")" = "voice_llm_model=test-model-a,voice_llm_provider=test-provider" ] \
  && ok "the allowed list starts with the stored values only (no names written by the file)" || bad "seed: $(q "select string_agg(setting_key || '=' || value, ',') from public.ai_model_choices")"

# the guard
[ "$(srv "update public.platform_settings set value = '\"test-model-b\"' where key = 'voice_llm_model'")" = "MODEL_CHANGE_NEEDS_APPROVAL" ] && ok "the server key can't change a model directly" || bad "direct update"
[ "$(srv "insert into public.platform_settings (key, value) values ('knowledge_ai_model', '\"test-model-b\"')")" = "MODEL_CHANGE_NEEDS_APPROVAL" ] && ok "nor add one" || bad "direct insert"
[ "$(srv "delete from public.platform_settings where key = 'voice_llm_model'")" = "MODEL_CHANGE_NEEDS_APPROVAL" ] && ok "nor remove one" || bad "direct delete"

# the allowed list
add() { srv "select public.zella_ai_model_choice_add('$1', '$2', ${3:-null}, ${4:-null})${5:-}"; }
[ "$(add "${U}3" voice_llm_model "'test-model-b'" "'Cheaper'")" = "OWNER_REQUIRED" ] && ok "only an owner adds a value to the list" || bad "add non owner"
[ "$(add "${U}1" voice_llm_model "'bad value!'" "'Cheaper'")" = "INVALID_VALUE" ] && ok "a value must look like a model id" || bad "add invalid"
[ "$(add "${U}1" some_setting "'test-model-b'" "'Cheaper'")" = "UNKNOWN_SETTING" ] && ok "only model settings" || bad "add unknown"
[ "$(add "${U}1" voice_llm_model "'test-model-b'" "'Cheaper per minute'" "->> 'value'")" = "test-model-b" ] && ok "an owner adds a value with a reason" || bad "add"
[ "$(add "${U}1" voice_llm_model "'test-model-b'" "'Again'")" = "ALREADY_LISTED" ] && ok "a value is listed once" || bad "add twice"
[ "$(q "select count(*) from public.audit_logs where action = 'platform.ai_model_choice_added' and user_id = '${U}1'")" = "1" ] && ok "audited (platform.ai_model_choice_added)" || bad "add audit"

# a change request
req() { srv "select public.zella_ai_model_request('$1', '$2', ${3:-null}, ${4:-null})"; }
dec() { srv "select public.zella_ai_model_decide('$1', '$2', $3, ${4:-null})${5:-}"; }
[ "$(req "${U}4" voice_llm_model "'test-model-b'" "'Cheaper'")" = "NOT_ALLOWED" ] && ok "a read only admin can't ask" || bad "request read only"
[ "$(req "${U}3" voice_llm_model "'free-text-model'" "'Try'")" = "NOT_IN_ALLOWED_LIST" ] && ok "only a value from the list (no free text)" || bad "request free text"
[ "$(req "${U}3" voice_llm_model "'test-model-a'" "'Same'")" = "UNCHANGED" ] && ok "the value in use can't be asked for" || bad "request unchanged"
[ "$(req "${U}3" voice_llm_model "'test-model-b'")" = "REASON_REQUIRED" ] && ok "a request needs a reason" || bad "request reason"
R1=$(req "${U}3" voice_llm_model "'test-model-b'" "'Cheaper per minute'")
[[ "$R1" =~ ^[0-9a-f-]{36}$ ]] && ok "an admin with ai.configure asks for a listed value" || bad "request: $R1"
[ "$(req "${U}1" voice_llm_model "'test-model-b'" "'Again'")" = "REQUEST_OPEN" ] && ok "one open request per setting" || bad "request twice"
[ "$(srv "select r ->> 'eval_state' from jsonb_array_elements(public.zella_ai_model_overview('${U}1') -> 'requests') r where r ->> 'id' = '$R1'")" = "none" ] \
  && ok "the page reads it as needing a passing evaluation (eval_state none)" || bad "overview eval state"
[ "$(dec "${U}3" "$R1" true)" = "OWNER_REQUIRED" ] && ok "only an owner approves (E4)" || bad "approve non owner"
[ "$(dec "${U}1" "$R1" true)" = "NEEDS_PASSING_EVAL" ] && [ "$(val voice_llm_model)" = "test-model-a" ] && ok "with no evaluation run the owner's approval is refused and nothing changes" || bad "no eval"
ev() { srv "select public.zella_ai_model_eval_record('$1', '$2', $3, $4, $5)"; }
[ "$(ev voice_llm_model test-model-b true 8 1)" = "INVALID_RESULT" ] && ok "a run with failures can't be recorded as passed" || bad "eval shape"
[ "$(ev voice_llm_model free-text-model true 8 0)" = "NOT_IN_ALLOWED_LIST" ] && ok "a run is only for a listed value" || bad "eval unlisted"
ev voice_llm_model test-model-b false 8 2 > /dev/null
[ "$(dec "${U}1" "$R1" true)" = "NEEDS_PASSING_EVAL" ] && ok "with a failed run it is still refused" || bad "failed eval"
E1=$(ev voice_llm_model test-model-b true 8 0)
[ "$(srv "select (r ->> 'eval_state') from jsonb_array_elements(public.zella_ai_model_overview('${U}1') -> 'requests') r where r ->> 'id' = '$R1'")" = "passed" ] && ok "the latest run passing shows as passed" || bad "overview passed"
[ "$(dec "${U}1" "$R1" false)" = "REASON_REQUIRED" ] && ok "rejecting needs a reason" || bad "reject reason"
[ "$(dec "${U}1" "$R1" true "'Evaluation passed'" "->> 'status'")" = "applied" ] && [ "$(val voice_llm_model)" = "test-model-b" ] && ok "after a passing run, an owner approves and it applies" || bad "approve"
[ "$(q "select (old_data ->> 'value') || '>' || (new_data ->> 'value') || '/' || (new_data ->> 'eval_run') from public.audit_logs where action = 'platform.ai_model_changed'")" = "test-model-a>test-model-b/$E1" ] \
  && ok "audited with before, after and the evaluation run (platform.ai_model_changed)" || bad "change audit: $(q "select old_data::text || new_data::text from public.audit_logs where action = 'platform.ai_model_changed'")"
# own request, a newer failing run, expiry, cancel
R2=$(req "${U}1" voice_llm_model "'test-model-a'" "'Back to the old one'")
[ "$(dec "${U}1" "$R2" true)" = "OWN_REQUEST" ] && ok "an owner can't approve their own request" || bad "own"
ev voice_llm_model test-model-a true 8 0 > /dev/null; sleep 0.01; ev voice_llm_model test-model-a false 8 3 > /dev/null
[ "$(dec "${U}2" "$R2" true)" = "NEEDS_PASSING_EVAL" ] && ok "the latest run counts: a newer failing run blocks it" || bad "latest run"
# review 6182355085: a pass then a failure recorded in one transaction (one now()): the failure is the latest
srv "begin; select public.zella_ai_model_eval_record('voice_llm_model', 'test-model-a', true, 8, 0); select public.zella_ai_model_eval_record('voice_llm_model', 'test-model-a', false, 8, 1); commit" > /dev/null
[ "$(dec "${U}2" "$R2" true)" = "NEEDS_PASSING_EVAL" ] && [ "$(srv "select (r ->> 'eval_state') from jsonb_array_elements(public.zella_ai_model_overview('${U}1') -> 'requests') r where r ->> 'id' = '$R2'")" = "failed" ] \
  && ok "a pass then a failure in one transaction: the failure is the latest (recording order), for the approval and the page" || bad "same transaction order"
[ "$(dec "${U}2" "$R2" false "'Failing now'" "->> 'status'")" = "rejected" ] && [ "$(val voice_llm_model)" = "test-model-b" ] && ok "another owner rejects it; nothing changes" || bad "reject"
R3=$(req "${U}3" voice_llm_model "'test-model-a'" "'Try again'")
q "update public.ai_model_change_requests set expires_at = now() - interval '1 minute' where id = '$R3'" > /dev/null
[ "$(dec "${U}1" "$R3" true "'Late'" "->> 'status'")" = "expired" ] && ok "after 7 days a request expires" || bad "expiry"
R4=$(req "${U}3" voice_llm_model "'test-model-a'" "'Once more'")
[ "$(srv "select public.zella_ai_model_cancel('${U}4', '$R4')")" = "NOT_ALLOWED" ] && ok "someone else can't cancel it" || bad "cancel other"
[ "$(srv "select public.zella_ai_model_cancel(null, '$R4')")" = "NOT_ALLOWED" ] && ok "no actor can't cancel it either (fails closed)" || bad "cancel null actor"
[ "$(srv "select public.zella_ai_model_cancel('${U}3', '$R4')")" = "cancelled" ] && ok "the requester cancels it" || bad "cancel"
v=$(srv "select (j ->> 'can_request') || '/' || (j ->> 'owner') || '/' || (select string_agg(c ->> 'value' || ':' || (c ->> 'eval_state'), ',') from jsonb_array_elements(j -> 'settings') s, jsonb_array_elements(s -> 'choices') c where s ->> 'key' = 'voice_llm_model') from public.zella_ai_model_overview('${U}3') j")
[ "$v" = "true/false/test-model-a:failed,test-model-b:passed" ] && ok "the page read: choices with each value's latest evaluation" || bad "overview: $v"
[ "$(srv "select public.zella_ai_model_overview('${U}9')")" = "NOT_ALLOWED" ] && ok "someone who isn't an admin can't read it" || bad "overview access"

# grants
for fn in "zella_ai_model_request(uuid,text,text,text)" "zella_ai_model_decide(uuid,uuid,boolean,text)" "zella_ai_model_eval_record(text,text,boolean,integer,integer,text)" "zella_ai_model_choice_add(uuid,text,text,text)" "zella_ai_model_overview(uuid)"; do
  v=$(q "select has_function_privilege('authenticated', 'public.$fn', 'execute')::text || has_function_privilege('anon', 'public.$fn', 'execute')::text || has_function_privilege('service_role', 'public.$fn', 'execute')::text")
  [ "$v" = "falsefalsetrue" ] && ok "only the server calls $fn" || bad "grant $fn: $v"
done
[ "$(srv "insert into public.ai_model_eval_runs (setting_key, value, passed, cases, failed) values ('voice_llm_model', 'test-model-a', true, 8, 0)" | grep -c 'permission denied')" = "1" ] \
  && ok "the server key can't write an evaluation run directly" || bad "eval direct"

# rollback
R5=$(req "${U}3" voice_llm_model "'test-model-a'" "'Waiting'")
"${P[@]}" -f "$RB" > /dev/null 2>&1 && bad "rollback with a waiting request" || ok "rollback refuses while a request is waiting"
srv "select public.zella_ai_model_cancel('${U}3', '$R5')" > /dev/null
q "create or replace function public.zella_ai_model_cancel(p_actor uuid, p_id uuid) returns text language sql as \$\$ select 'changed' \$\$" > /dev/null
[ "$("${P[@]}" -f "$F" 2>&1 | grep -c VERSION_MISMATCH)" -ge 1 ] && ok "apply refuses a changed function (VERSION_MISMATCH)" || bad "apply drift"
[ "$("${P[@]}" -f "$RB" 2>&1 | grep -c ROLLBACK_DRIFT)" -ge 1 ] && [ "$(state)" = "8/1" ] && ok "rollback refuses a changed function and changes nothing" || bad "rollback drift"
q "drop function public.zella_ai_model_cancel(uuid, uuid)" > /dev/null; "${P[@]}" -f "$F" > /dev/null 2>&1 || bad "re-apply after drift"
rows=$(q "select (select count(*) from public.ai_model_choices) || '/' || (select count(*) from public.ai_model_eval_runs) || '/' || (select count(*) from public.ai_model_change_requests)")
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(state)" = "0/0" ] && [ "$(q "select (select count(*) from public.ai_model_choices) || '/' || (select count(*) from public.ai_model_eval_runs) || '/' || (select count(*) from public.ai_model_change_requests)")" = "$rows" ] \
  && ok "rollback removes the functions and keeps every row ($rows)" || bad "final rollback: $(state)"
[ "$(val voice_llm_model)" = "test-model-b" ] && ok "rolling back changes no setting" || bad "rollback changed a value"

echo "$fails failed"; [ "$fails" = 0 ]
