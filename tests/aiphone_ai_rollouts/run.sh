#!/usr/bin/env bash
# sql/zella_ai_rollouts.sql on an isolated database (tests/lib/aiphone_fixtures.sh), never production. Made up values
# only; no receptionist or setting changes. Checks: applies, again, rolls back, again, applies again; ai.configure
# proposes an allowed value; approval is blocked without a passing evaluation (no runner exists); the owner or the
# partner approve, never the proposer, never another admin; one pilot business, live and not regulated; 5% for 48 hours;
# a regression holds it with an alert; after 48 hours it waits for the owner again; nothing changes any setting;
# grants; rollback refuses while a rollout is open, then keeps every row.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; DB=${DB:-zaip_rollouts}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "${ZPG_HOST:-/var/lib/postgresql/zella-sec}" "${ZPG_PORT:-55433}" "$DB" || exit 1   # its own database: never another server's, never the shared template
# zella_ai_rollouts is applied (sql/MANIFEST): the copy is built just before it, its own file then applied here
export AIPHONE_UNTIL=${AIPHONE_UNTIL:-zella_ai_rollouts}
. "$REPO/tests/lib/aiphone_fixtures.sh"
F="$REPO/sql/zella_ai_rollouts.sql"; RB="$REPO/sql/rollback/zella_ai_rollouts_rollback.sql"
state() { q "select (select count(*) from pg_proc where proname like 'zella_ai_rollout%') || '/' || (to_regclass('public.ai_change_rollouts') is not null)"; }
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = "9/true" ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies again (idempotent)" || bad "second apply"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(state)" = "0/true" ] && ok "rolls back (keeps the table)" || bad "rollback"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback runs twice" || bad "second rollback"
nocron_cycle "$F" "$RB" && ok "applies and rolls back on a database without pg_cron (the job is skipped)" || bad "without pg_cron"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = "9/true" ] && ok "applies again after the rollback" || bad "re-apply"
q "insert into public.ai_model_choices (setting_key, value, reason) values ('voice_llm_model', 'test-model-b', 'Test value'), ('call_intel_model', 'test-model-c', 'Test value') on conflict do nothing" > /dev/null
before=$(q "select coalesce(md5(string_agg(key || value::text, ',' order by key)), '') from public.platform_settings")
prop() { srv "select public.zella_ai_rollout_propose('$1', '$2', '$3', ${4:-'Faster answers in tests'})"; }
appr() { srv "select public.zella_ai_rollout_approve('$1', '$2', ${3:-'Evaluation checked'})${4:-->> 'status'}"; }
[ "$(prop "${U}5" voice_llm_model test-model-b)" = "NOT_ALLOWED" ] && ok "a read only admin can't propose" || bad "propose read only"
[ "$(prop "${U}3" voice_llm_model not-listed)" = "NOT_IN_ALLOWED_LIST" ] && ok "only a value on the allowed list" || bad "not listed"
R1=$(prop "${U}3" voice_llm_model test-model-b)
[[ "$R1" =~ ^[0-9a-f-]{36}$ ]] && ok "platform operations proposes a change" || bad "propose: $R1"
[ "$(prop "${U}3" voice_llm_model test-model-b)" = "ROLLOUT_OPEN" ] && ok "one open rollout per setting" || bad "open"
[ "$(appr "${U}3" "$R1")" = "APPROVER_REQUIRED" ] && ok "the proposer (not an approver) can't approve" || bad "proposer"
[ "$(appr "${U}6" "$R1")" = "APPROVER_REQUIRED" ] && ok "another admin can't approve" || bad "other"
[ "$(appr "${U}1" "$R1")" = "NEEDS_PASSING_EVAL" ] && ok "the owner can't approve: no evaluation has passed (there is no runner), so approval stays blocked" || bad "no eval"
srv "select public.zella_ai_model_eval_record('voice_llm_model', 'test-model-b', false, 224, 12, 'Twelve cases failed')" > /dev/null
[ "$(appr "${U}1" "$R1")" = "NEEDS_PASSING_EVAL" ] && ok "a failing evaluation still blocks it" || bad "failed eval"
srv "select public.zella_ai_model_eval_record('voice_llm_model', 'test-model-b', true, 224, 0, 'All cases passed')" > /dev/null
[ "$(srv "select public.zella_ai_rollout_pilot('${U}3', '$R1', '$A')")" = "NOT_APPROVED" ] && ok "no pilot before the owner's approval" || bad "pilot early"
[ "$(appr "${U}1" "$R1")" = "approved_for_pilot" ] && ok "with a passing evaluation the owner approves it for one pilot" || bad "approve"
[ "$(srv "select public.zella_ai_rollout_pilot('${U}5', '$R1', '$A')")" = "NOT_ALLOWED" ] && ok "a read only admin can't choose the pilot" || bad "pilot read only"
[ "$(srv "select public.zella_ai_rollout_pilot('${U}3', '$R1', '$C')")" = "REGULATED_INDUSTRY" ] && ok "a regulated industry is never the pilot" || bad "pilot dental"
[ "$(srv "select public.zella_ai_rollout_pilot('${U}3', '$R1', '$S')")" = "NOT_LIVE" ] && ok "nor a business still in setup" || bad "pilot setup"
[ "$(srv "select public.zella_ai_rollout_pilot('${U}3', '$R1', '$A') ->> 'status'")" = "pilot" ] && ok "one live business is the pilot" || bad "pilot"
v=$(srv "select (public.zella_ai_rollout_widen('${U}3', '$R1') ->> 'percent')")
[ "$v" = "5" ] && [ "$(q "select round(extract(epoch from canary_until - canary_started_at) / 3600) from public.ai_change_rollouts where id = '$R1'")" = "48" ] && ok "then 5% for 48 hours" || bad "widen: $v"
[ "$(appr "${U}1" "$R1")" = "NOT_WAITING_FOR_APPROVAL" ] && ok "the owner can't approve for everyone during the 48 hours" || bad "approve early"
[ "$(srv "select public.zella_ai_rollouts_tick()")" = "0" ] && ok "the tick waits for the 48 hours" || bad "tick early"
q "update public.ai_change_rollouts set canary_until = now() - interval '1 minute' where id = '$R1'" > /dev/null
[ "$(srv "select public.zella_ai_rollouts_tick()")" = "1" ] && [ "$(q "select status from public.ai_change_rollouts where id = '$R1'")" = "awaiting_owner" ] && ok "after 48 hours it waits for the owner again" || bad "tick"
[ "$(q "select meta ->> 'for' from public.platform_alerts where kind = 'ai_rollout_waiting' and dedupe_key = '$R1'")" = "owner_and_partner" ] && ok "with an alert for the owner and the partner" || bad "waiting alert"
[ "$(appr "${U}2" "$R1" "'Pilot and 5% were fine'")" = "approved_all" ] && ok "the partner approves it for every business (the owner's second approval)" || bad "final"
[ "$(q "select coalesce(md5(string_agg(key || value::text, ',' order by key)), '') from public.platform_settings")" = "$before" ] && ok "nothing changed any setting: states only" || bad "settings changed"
# a regression holds it
R2=$(prop "${U}3" call_intel_model test-model-c)
srv "select public.zella_ai_model_eval_record('call_intel_model', 'test-model-c', true, 100, 0, null)" > /dev/null
appr "${U}2" "$R2" > /dev/null; srv "select public.zella_ai_rollout_pilot('${U}3', '$R2', '$B')" > /dev/null
[ "$(srv "select public.zella_ai_rollout_report('$R2', true, 'Booking cases failed on the pilot')")" = "held" ] && ok "a reported regression holds the rollout automatically" || bad "held"
[ "$(q "select severity from public.platform_alerts where kind = 'ai_rollout_held' and dedupe_key = '$R2'")" = "urgent" ] && ok "with an urgent alert" || bad "held alert"
[ "$(srv "select public.zella_ai_rollout_widen('${U}3', '$R2')")" = "NOT_IN_PILOT" ] && ok "a held rollout can't widen" || bad "widen held"
[ "$(q "select has_function_privilege('authenticated', 'public.zella_ai_rollout_report(uuid,boolean,text)', 'execute')::text || has_function_privilege('authenticated', 'public.zella_ai_rollout_approve(uuid,uuid,text)', 'execute')::text")" = "falsefalse" ] \
  && ok "only the server calls them" || bad "grants"
v=$(srv "select (j ->> 'evaluation_runner') || '/' || jsonb_array_length(j -> 'rollouts') from public.zella_ai_rollouts('${U}5') j")
[ "$v" = "false/2" ] && ok "the list says there is no evaluation runner" || bad "list: $v"
# a regression reported late, after the tick moved it to the owner, still holds it before the second approval
q "insert into public.ai_model_choices (setting_key, value, reason) values ('voice_llm_model', 'test-model-d', 'Test value') on conflict do nothing" > /dev/null
R3=$(prop "${U}3" voice_llm_model test-model-d)
srv "select public.zella_ai_model_eval_record('voice_llm_model', 'test-model-d', true, 224, 0, null)" > /dev/null
appr "${U}2" "$R3" > /dev/null; srv "select public.zella_ai_rollout_pilot('${U}3', '$R3', '$A')" > /dev/null; srv "select public.zella_ai_rollout_widen('${U}3', '$R3')" > /dev/null
q "update public.ai_change_rollouts set canary_until = now() - interval '1 minute' where id = '$R3'" > /dev/null; srv "select public.zella_ai_rollouts_tick()" > /dev/null
[ "$(q "select status from public.ai_change_rollouts where id = '$R3'")" = "awaiting_owner" ] && ok "a third change finishes its 48 hours and waits for the owner" || bad "R3 waiting"
[ "$(srv "select public.zella_ai_rollout_report('$R3', true, 'Late report: booking cases failed')")" = "held" ] && ok "a regression reported after the 48 hours still holds it" || bad "late hold"
[ "$(q "select severity from public.platform_alerts where kind = 'ai_rollout_held' and dedupe_key = '$R3'")/$(q "select count(*) from public.audit_logs where action = 'ai.rollout_held' and entity_id = '$R3'")" = "urgent/1" ] \
  && ok "with an urgent alert and an audit record" || bad "late hold alert"
[ "$(appr "${U}1" "$R3")" = "NOT_WAITING_FOR_APPROVAL" ] && ok "so the owner can't approve it for every business" || bad "approve held"
# open rollouts are always listed, however many closed ones are newer
q "insert into public.ai_change_rollouts (setting_key, value, reason, status, proposed_by, created_at)
   select 'voice_llm_model', 'test-model-b', 'Old test change', 'cancelled', '${U}3', now() + g * interval '1 second' from generate_series(1, 50) g" > /dev/null
v=$(srv "select jsonb_array_length(j -> 'rollouts') || '/' || (j -> 'rollouts' -> 0 ->> 'status') || '/' || (j -> 'rollouts' -> 1 ->> 'status') || '/' || (j -> 'rollouts' -> 2 ->> 'status')
         || '/' || (select count(*) from jsonb_array_elements(j -> 'rollouts') x where x ->> 'id' in ('$R2', '$R3')) from public.zella_ai_rollouts('${U}5') j")
[ "$v" = "52/held/held/cancelled/2" ] && ok "both held rollouts are listed first, then the latest 50 closed ones" || bad "open listed: $v"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && bad "rollback with an open rollout" || ok "rollback refuses while a rollout is open"
[ "$(srv "select public.zella_ai_rollout_cancel('${U}5', '$R2', 'Not mine')")" = "NOT_ALLOWED" ] && ok "someone else can't cancel it" || bad "cancel other"
[ "$(srv "select public.zella_ai_rollout_cancel(null, '$R2', 'No actor')")" = "NOT_ALLOWED" ] && ok "with no actor nobody can cancel it (fails closed)" || bad "cancel null actor"
cc() { srv "select r ->> 'can_cancel' from jsonb_array_elements(public.zella_ai_rollouts('$1') -> 'rollouts') r where r ->> 'id' = '$2'"; }
closed() { srv "select bool_or((r ->> 'can_cancel')::boolean)::text from jsonb_array_elements(public.zella_ai_rollouts('${U}2') -> 'rollouts') r where r ->> 'status' in ('cancelled', 'approved_all', 'rejected')"; }
[ "$(cc "${U}3" "$R2")/$(cc "${U}2" "$R2")/$(cc "${U}5" "$R2")/$(closed)" = "true/true/false/false" ] \
  && ok "the list says who may cancel: the proposer and the partner on an open rollout, not a read only admin, nobody on a closed one" || bad "can_cancel: $(cc "${U}3" "$R2")/$(cc "${U}2" "$R2")/$(cc "${U}5" "$R2")/$(closed)"
[ "$(srv "select public.zella_ai_rollout_cancel('${U}3', '$R2', 'Regression') ->> 'status'")" = "cancelled" ] && ok "the proposer cancels it" || bad "cancel"
srv "select public.zella_ai_rollout_cancel('${U}1', '$R3', 'Regression after the 48 hours')" > /dev/null
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(state)" = "0/true" ] && [ "$(q "select count(*) from public.ai_change_rollouts")" = "53" ] && ok "rollback keeps all 53 rollouts" || bad "final rollback"
finish
