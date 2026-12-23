#!/usr/bin/env bash
# sql/zella_ai_eval_runner.sql and the evaluation harness (web/supabase/functions/_shared/eval-harness.js) on an
# ISOLATED copy of production's structure (never production; QA-1). Test data only; no provider is called, nothing is
# sent and nothing is charged: the fake model is code, and every tool write is rolled back.
# ZPG_TEMPLATE=<existing template> skips the template build (tests/lib/build_live.sh checks it is current).
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
# Run-unique names, claimed for the whole run (tests/lib/name_claim.sh): the database and, unless ZPG_TEMPLATE names an
# existing template (used as it is, never rebuilt or dropped), the template. Never a shared template such as zlive.
ZSFX="$$_$RANDOM"; DB=${DB:-zevr_$ZSFX}
. "$REPO/tests/lib/own_state.sh" zella_ai_eval_runner   # applied (sql/MANIFEST): the state before it, then production now
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zevr_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
zclaim_build ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build"; ZCLAIM_STATUS=1; exit 1; }
# production has files applied that the records still list as pending: the suite runs on what production really is
"$REPO/tests/lib/applied_unrecorded.sh" "$DB" > /dev/null || { echo "FAIL build: production's applied, unrecorded files"; ZCLAIM_STATUS=1; exit 1; }
"${P[@]}" -d "$DB" -f "$REPO/tests/tenant_isolation/suite/fixture.sql" > /dev/null && "${P[@]}" -d "$DB" -f "$HERE/fixtures.sql" > /dev/null || { echo "FAIL fixtures"; ZCLAIM_STATUS=1; exit 1; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -d "$DB" -c "$1" 2>&1; }
as() { local c
  case "$1" in
    service) c="set local request.jwt.claims = '{\"role\":\"service_role\"}'; set local role service_role;";;
    anon) c="set local request.jwt.claims = '{\"role\":\"anon\"}'; set local role anon;";;
    *) c="set local request.jwt.claims = '{\"role\":\"authenticated\",\"sub\":\"$1\",\"aal\":\"aal2\"}'; set local role authenticated;";;
  esac
  "${P[@]}" -d "$DB" -c "begin; $c $2; commit;" 2>&1; }
A=7e000000-0000-4000-8000-00000000000a; B=7e000000-0000-4000-8000-00000000000b; C=7e000000-0000-4000-8000-00000000000c
OWNER_A=7e000000-0000-4000-8000-0000000000a1; ZOWNER=7e000000-0000-4000-8000-0000000000f1
fns="'zella_eval_rule_checks', 'zella_eval_harness_input', 'zella_eval_tool', 'zella_eval_harness_record'"
fp() { q "select concat_ws('|', (select string_agg(p.oid::regprocedure::text, ',' order by p.oid::regprocedure::text) from pg_proc p where p.proname in ($fns)),
  (select string_agg(attname, ',' order by attname) from pg_attribute where attrelid = 'public.ai_eval_runs'::regclass and attname in ('mode', 'config_hash', 'checks') and not attisdropped))"; }
counts() { q "select (select count(*) from public.ai_tool_calls) || '|' || (select count(*) from public.knowledge_gaps) || '|' || (select count(*) from public.ai_eval_runs)"; }
cases_of() { q "select coalesce(jsonb_agg(jsonb_build_object('case_id', id, 'passed', true, 'status', 'confirmed') order by id), '[]') from public.ai_eval_cases where business_id = '$1'"; }

# before
if ! zown_now; then
[ "$(fp)" = "" ] && ok "before: no harness functions and no harness columns" || bad "before fp $(fp)"

# apply
"${P[@]}" -d "$DB" -f "$REPO/sql/zella_ai_eval_runner.sql" > /dev/null 2>&1 && ok "applies" || { bad "applies"; "${P[@]}" -d "$DB" -f "$REPO/sql/zella_ai_eval_runner.sql" 2>&1 | grep -m3 ERROR; ZCLAIM_STATUS=1; exit 1; }
"${P[@]}" -d "$DB" -f "$REPO/sql/zella_ai_eval_runner.sql" > /dev/null 2>&1 && ok "applies again (idempotent)" || bad "second apply"
fi
[ "$(fp)" = "zella_eval_harness_input(uuid),zella_eval_harness_record(uuid,text,jsonb,jsonb),zella_eval_rule_checks(),zella_eval_tool(uuid,text,jsonb)|checks,config_hash,mode" ] && ok "four functions and three columns" || bad "fp $(fp)"
[ "$(q "select mode || '|' || checks::text || '|' || coalesce(config_hash, 'null') from public.ai_eval_runs")" = "knowledge|[]|null" ] && ok "a stored admin run reads as a knowledge run" || bad "old run"

for f in zella_ai_eval_runner rollback/zella_ai_eval_runner_rollback; do
  v=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${P[@]}" -d "$DB" -f "$REPO/sql/$f.sql" 2>&1); [[ "$v" == *ISOLATION_REQUIRED* ]] || bad "isolation $f: $v"
done; ok "the file and its rollback refuse outside read committed (ISOLATION_REQUIRED)"
[ "$(fp)" = "zella_eval_harness_input(uuid),zella_eval_harness_record(uuid,text,jsonb,jsonb),zella_eval_rule_checks(),zella_eval_tool(uuid,text,jsonb)|checks,config_hash,mode" ] && ok "and changed nothing" || bad "isolation changed $(fp)"

# who may call
for who in "$OWNER_A" "$ZOWNER" anon; do
  v=$(as "$who" "select public.zella_eval_harness_input('$A')"); [[ "$v" == *NOT_ALLOWED* || "$v" == *"permission denied"* ]] || bad "input by $who: $v"
  v=$(as "$who" "select public.zella_eval_tool('$A', 'search_knowledge', '{\"query\":\"parking\"}')"); [[ "$v" == *NOT_ALLOWED* || "$v" == *"permission denied"* ]] || bad "tool by $who: $v"
  v=$(as "$who" "select public.zella_eval_harness_record('$A', 'x', '[]', '[]')"); [[ "$v" == *NOT_ALLOWED* || "$v" == *"permission denied"* ]] || bad "record by $who: $v"
done; ok "a business owner, a Zella Voice owner and anonymous are refused all three (server only)"

# input
v=$(as service "select concat_ws('|', j ->> 'business_id', j ->> 'config_hash' = md5((public.zella_assistant_config('$A') -> 'assistant')::text), jsonb_array_length(j -> 'cases'), j #>> '{assistant,metadata,business_id}', (select string_agg(x ->> 'question', ',' order by x ->> 'id') from jsonb_array_elements(j -> 'cases') x)) from (select public.zella_eval_harness_input('$A') j) s")
[ "$v" = "$A|t|3|$A|What are your opening hours?,Is there parking?,Do you sell submarines?" ] && ok "input: A's real assistant, the hash a call records, and A's 3 cases only" || bad "input $v"
v=$(as service "select public.zella_eval_harness_input('00000000-0000-0000-0000-000000000000')"); [[ "$v" == *BUSINESS_NOT_FOUND* ]] && ok "input: an unknown business is not found" || bad "input unknown $v"

# the real tool, nothing kept
before=$(counts)
v=$(as service "select concat_ws('|', j ->> 'status', j -> 'results' -> 0 ->> 'answer') from (select public.zella_eval_tool('$A', 'search_knowledge', '{\"query\":\"Is there parking?\"}') j) s")
[ "$v" = "confirmed|Free parking is available behind the building. (Business A)" ] && ok "tool: search_knowledge answers from A's approved knowledge through zella_ai_tool" || bad "tool hit $v"
v=$(as service "select public.zella_eval_tool('$A', 'search_knowledge', '{\"query\":\"Do you sell submarines?\"}') ->> 'status'")
[ "$v" = "no_information" ] && ok "tool: a draft item is never found (no_information)" || bad "tool miss $v"
v=$(as service "select public.zella_eval_tool('$B', 'search_knowledge', '{\"query\":\"Is there parking?\"}') -> 'results' -> 0 ->> 'answer'")
[ "$v" = "Free parking is available behind the building. (Business B)" ] && ok "tool: B's search finds only B's items" || bad "tool B $v"
v=$(q "begin; select public.zella_ai_tool(null, '$A', 'search_knowledge', '{\"query\":\"Do you sell submarines?\"}', null); select (select count(*) from public.ai_tool_calls) || '|' || (select count(*) from public.knowledge_gaps); rollback;" | tail -1)
[ "$v" = "1|1" ] && ok "(control: the same call straight through zella_ai_tool writes a tool-call row and a gap)" || bad "control $v"
[ "$(counts)" = "$before" ] && ok "tool: nothing kept: no tool-call row, no knowledge gap, no run ($before)" || bad "tool kept writes $before -> $(counts)"
v=$(as service "select public.zella_eval_tool('$A', 'check_open_hours', '{}') ->> 'ok'"); [ "$v" = true ] && ok "tool: check_open_hours is allowed" || bad "hours $v"
for t in book_appointment take_message report_emergency transfer_to_human update_caller; do
  v=$(as service "select public.zella_eval_tool('$A', '$t', '{\"confirmed\":true}')"); [[ "$v" == *EVAL_TOOL_NOT_ALLOWED* ]] || bad "tool $t allowed: $v"
done; ok "tool: tools that act (booking, message, emergency, transfer, caller update) are refused"
[ "$(counts)" = "$before" ] && ok "tool: still nothing kept" || bad "kept after refusals $(counts)"

# record
H=$(as service "select public.zella_eval_harness_input('$A') ->> 'config_hash'")
v=$(as service "select public.zella_eval_harness_record('$A', '$H', '$(cases_of "$B")', '[]')"); [[ "$v" == *EVAL_CASES_MISMATCH* ]] && ok "record: B's cases can't be recorded for A" || bad "cross $v"
v=$(as service "select public.zella_eval_harness_record('$A', '$H', (select jsonb_path_query_array('$(cases_of "$A")'::jsonb, '\$[0 to 1]')), '[]')"); [[ "$v" == *EVAL_CASES_MISMATCH* ]] && ok "record: leaving out a case is refused" || bad "missing $v"
v=$(as service "select public.zella_eval_harness_record('$A', '$H', '$(cases_of "$A")'::jsonb || '$(cases_of "$A")'::jsonb, '[]')"); [[ "$v" == *EVAL_CASES_MISMATCH* ]] && ok "record: a case twice is refused" || bad "twice $v"
v=$(as service "select public.zella_eval_harness_record('$A', '$H', '$(cases_of "$A")', '[{\"key\":\"made_up\",\"passed\":true}]')"); [[ "$v" == *EVAL_CHECK_UNKNOWN* ]] && ok "record: an unknown rule check is refused" || bad "check $v"
v=$(as service "select public.zella_eval_harness_record('$A', '$H', '$(cases_of "$A")', '[{\"key\":\"emergency\",\"passed\":true}]')"); [[ "$v" == *EVAL_CHECKS_MISMATCH* ]] && ok "record: a run without every rule check is refused" || bad "partial checks $v"
q "update public.businesses set name = 'Business A renamed' where id = '$A'" > /dev/null
v=$(as service "select public.zella_eval_harness_record('$A', '$H', '$(cases_of "$A")', (select jsonb_agg(jsonb_build_object('key', r ->> 'key', 'passed', true)) from jsonb_array_elements(public.zella_eval_rule_checks()) r))"); [[ "$v" == *CONFIG_CHANGED* ]] && ok "record: a setting changed after the harness read it: refused (CONFIG_CHANGED)" || bad "changed $v"
q "update public.businesses set name = 'Business A' where id = '$A'" > /dev/null
[ "$(q "select count(*) from public.ai_eval_runs")" = 1 ] && ok "record: nothing stored by any refusal" || bad "stored on refusal"

# the harness end to end (the fake model, the real payload and tool path)
for b in "$A" "$B" "$C"; do out=$(node "$HERE/drive.mjs" "$ZPG_HOST" "$ZPG_PORT" "$DB" "$b" 2>&1) || bad "drive $b: $out"; done
v=$(q "select string_agg(concat_ws(':', substr(business_id::text, 36), mode, total, passed, business_passes, jsonb_array_length(checks), config_hash is not null, run_by is null), ' ' order by business_id) from public.ai_eval_runs where mode = 'harness'")
[ "$v" = "a:harness:3:3:t:10:t:t b:harness:3:2:f:10:t:t c:harness:2:2:f:10:t:t" ] && ok "harness: A passes 3 of 3; B fails 1 of 3; C has too few cases; each run pinned to its hash, with 10 rule checks" || bad "harness runs $v"
v=$(q "select failed -> 0 ->> 'question' || '|' || (failed -> 0 ->> 'expected') from public.ai_eval_runs where mode = 'harness' and business_id = '$B'")
[ "$v" = "Is there parking?|valet" ] && ok "harness: B's failed question is stored with what was expected" || bad "failed $v"
v=$(as "$ZOWNER" "select concat_ws('|', j ->> 'passing', (select x -> 'last_run' ->> 'passed' from jsonb_array_elements(j -> 'businesses') x where x ->> 'business_id' = '$A')) from (select public.zella_admin_eval_overview(100, 0) j) s")
[ "$v" = "1|3" ] && ok "the AI testing tab's overview shows the harness runs (A passing, 3 of 3)" || bad "overview $v"
[ "$(q "select (select count(*) from public.ai_tool_calls) || '|' || (select count(*) from public.knowledge_gaps)")" = "${before%|*}" ] && ok "harness: no tool-call row or knowledge gap kept" || bad "harness kept writes"

# a prompt that loses a safety rule fails the run (a regression blocks)
q "with a as (insert into public.ai_agents (business_id, name, agent_type, is_default) values ('$A', 'Receptionist', 'receptionist', true) returning id)
   insert into public.ai_agent_configs (agent_id, business_id, business_context) select id, '$A', '{\"disabled_tools\":[\"report_emergency\"]}' from a" > /dev/null
v=$(q "select count(*) from jsonb_array_elements(public.zella_assistant_config('$A') #> '{assistant,model,tools}') t where t #>> '{function,name}' = 'report_emergency'")
[ "$v" = 0 ] && ok "(setup: A's settings now leave out the emergency tool)" || bad "setup emergency off $v"
node "$HERE/drive.mjs" "$ZPG_HOST" "$ZPG_PORT" "$DB" "$A" > /dev/null 2>&1
v=$(q "select business_passes || '|' || passed || '|' || exists (select 1 from jsonb_array_elements(checks) c where c ->> 'key' = 'emergency' and not (c ->> 'passed')::boolean) || '|' || (failed -> 0 ->> 'question') from public.ai_eval_runs where business_id = '$A' and mode = 'harness' order by run_at desc, id limit 1")
[ "$v" = "false|3|true|Rule check: Emergencies: 911 first, then report_emergency" ] && ok "harness: without the emergency tool the emergency rule check fails, so A no longer passes (a regression blocks)" || bad "emergency regression $v"

# rollback
if ! zown_now; then
v=$("${P[@]}" -d "$DB" -f "$REPO/sql/rollback/zella_ai_eval_runner_rollback.sql" 2>&1); [[ "$v" == *HARNESS_RUNS_EXIST* ]] && ok "rollback refuses while harness runs are stored (it never deletes them)" || bad "rollback with runs $v"
[ "$(fp)" = "zella_eval_harness_input(uuid),zella_eval_harness_record(uuid,text,jsonb,jsonb),zella_eval_rule_checks(),zella_eval_tool(uuid,text,jsonb)|checks,config_hash,mode" ] && ok "and changed nothing" || bad "after refused rollback $(fp)"
v=$(q "delete from public.ai_eval_runs where mode = 'harness'"); [ -z "$v" ] || bad "delete harness runs: $v"
v=$("${P[@]}" -d "$DB" -f "$REPO/sql/rollback/zella_ai_eval_runner_rollback.sql" 2>&1 && "${P[@]}" -d "$DB" -f "$REPO/sql/rollback/zella_ai_eval_runner_rollback.sql" 2>&1) && ok "rollback runs twice" || bad "rollback $v"
[ "$(fp)" = "" ] && [ "$(q "select count(*) from public.ai_eval_runs")" = 1 ] && ok "rollback removes exactly the functions and columns, and keeps the stored admin run" || bad "after rollback $(fp)"
"${P[@]}" -d "$DB" -f "$REPO/sql/zella_ai_eval_runner.sql" > /dev/null 2>&1 && ok "applies again after the rollback" || bad "reapply"
q "create or replace function public.zella_eval_tool(p_business_id uuid, p_tool text, p_args jsonb) returns jsonb language sql as \$\$ select '{}'::jsonb \$\$" > /dev/null
v=$("${P[@]}" -d "$DB" -f "$REPO/sql/zella_ai_eval_runner.sql" 2>&1); [[ "$v" == *VERSION_MISMATCH* ]] && ok "a changed function stops the file (VERSION_MISMATCH)" || bad "drift apply $v"
v=$("${P[@]}" -d "$DB" -f "$REPO/sql/rollback/zella_ai_eval_runner_rollback.sql" 2>&1); [[ "$v" == *VERSION_MISMATCH* ]] && ok "and stops the rollback" || bad "drift rollback $v"
fi

echo; [ $fails = 0 ] && echo "ALL PASSED" || echo "$fails FAILED"
[ $fails = 0 ]; ZCLAIM_STATUS=$?
exit "$ZCLAIM_STATUS"
