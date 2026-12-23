#!/usr/bin/env bash
# sql/zella_aiphone_today.sql on an isolated database (tests/lib/aiphone_fixtures.sh) with the other AI and phone files,
# never production. Made up calls, tool calls and requests only. Checks: applies, again, rolls back, again, applies
# again; honest minimums (no answer rate under 20 calls, no p95 under 100 tool calls); the numbers when there is enough;
# what waits, who may decide (never the asker), wrong facts only for the owner and the partner; what needs attention;
# the switch strip; no caller number or transcript; admins only; grants.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; DB=${DB:-zaip_today}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "${ZPG_HOST:-/var/lib/postgresql/zella-sec}" "${ZPG_PORT:-55433}" "$DB" || exit 1   # its own database: never another server's, never the shared template
# zella_aiphone_today is applied (sql/MANIFEST): the copy is built just before it, its own file then applied here
export AIPHONE_UNTIL=${AIPHONE_UNTIL:-zella_aiphone_today}
. "$REPO/tests/lib/aiphone_fixtures.sh" zella_setup_test_calls zella_number_order_approvers zella_number_moves zella_emergency_ack zella_call_samples \
  zella_call_search zella_knowledge_gap_counts zella_ai_rollouts zella_provider_rates
F="$REPO/sql/zella_aiphone_today.sql"; RB="$REPO/sql/rollback/zella_aiphone_today_rollback.sql"
state() { q "select count(*) from pg_proc where proname = 'zella_aiphone_today'"; }
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = "1" ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies again (idempotent)" || bad "second apply"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(state)" = "0" ] && ok "rolls back" || bad "rollback"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = "1" ] && ok "applies again after the rollback" || bad "re-apply"
T() { srv "select public.zella_aiphone_today('$1') $2"; }
q "insert into public.calls (business_id, direction, status, ai_handled, created_at, from_number) select '$A', 'inbound', 'completed', true, now() - interval '1 hour', '+15125556601' from generate_series(1, 5)" > /dev/null
[ "$(T "${U}5" "#>> '{hero,answer_rate,not_enough}'")/$(T "${U}5" "#>> '{hero,answer_rate,rate}'")" = "true/" ] && ok "5 calls: no answer rate, 'not enough calls yet' (never a false number)" || bad "minimum"
q "insert into public.calls (business_id, direction, status, ai_handled, created_at, from_number) select '$A', 'inbound', 'completed', true, now() - interval '2 hours', '+15125556601' from generate_series(1, 15);
   insert into public.calls (business_id, direction, status, ai_handled, created_at, from_number, failure_reason) select '$B', 'inbound', 'failed', false, now() - interval '2 hours', '+15125556602', r
     from unnest(array['number_paused','number_paused','number_paused','tool_timeout','tool_timeout']) r;
   insert into public.calls (business_id, direction, status, ai_handled, created_at, from_number) select '$A', 'inbound', 'completed', true, now() - interval '30 hours', '+15125556601' from generate_series(1, 19);
   insert into public.calls (business_id, direction, status, ai_handled, created_at, from_number, failure_reason) values ('$A', 'inbound', 'failed', false, now() - interval '30 hours', '+15125556601', 'unknown');
   insert into public.calls (business_id, direction, status, created_at, from_number) values ('$A', 'inbound', 'ringing', now() - interval '1 minute', '+15125556601')" > /dev/null || bad "call fixtures"
v=$(T "${U}5" "-> 'hero' -> 'answer_rate'")
[ "$(echo "$v" | grep -o '"rate": [0-9.]*')/$(echo "$v" | grep -o '"previous_rate": [0-9.]*')/$(echo "$v" | grep -o '"calls": [0-9]*')" = '"rate": 80.0/"previous_rate": 95.0/"calls": 25' ] \
  && ok "25 ended calls: 80.0% answered, 95.0% the 24 hours before; a call still ringing isn't counted" || bad "rate: $v"
[ "$(T "${U}5" "#>> '{hero,failed_calls,count}'")/$(T "${U}5" "#>> '{hero,failed_calls,top_reason}'")" = "5/number_paused" ] && ok "5 failed calls, top reason number paused" || bad "failed"
q "insert into public.ai_tool_calls (business_id, tool, status, created_at, finished_at) select '$A', 'check_availability', 'done', now() - interval '1 hour', now() - interval '1 hour' + interval '900 milliseconds' from generate_series(1, 50)" > /dev/null
[ "$(T "${U}5" "#>> '{hero,tool_p95,not_enough}'")/$(T "${U}5" "#>> '{hero,tool_p95,p95_ms}'")" = "true/" ] && ok "50 tool calls: no p95 yet" || bad "p95 minimum"
# 60 more still running (no finish time): 110 tool calls, but only 50 durations, so still no p95
q "insert into public.ai_tool_calls (business_id, tool, status, created_at) select '$A', 'check_availability', 'running', now() - interval '1 minute' from generate_series(1, 60)" > /dev/null
v=$(T "${U}5" "-> 'hero' -> 'tool_p95'")
[ "$(echo "$v" | grep -o '"tool_calls": [0-9]*')/$(echo "$v" | grep -o '"finished": [0-9]*')/$(echo "$v" | grep -o '"not_enough": [a-z]*')/$(echo "$v" | grep -o '"p95_ms": [a-z0-9]*')" = '"tool_calls": 110/"finished": 50/"not_enough": true/"p95_ms": null' ] \
  && ok "110 tool calls, 50 finished: still no p95 (only finished calls count toward the 100)" || bad "p95 unfinished: $v"
q "insert into public.ai_tool_calls (business_id, tool, status, created_at, finished_at) select '$B', 'book_appointment', 'done', now() - interval '1 hour', now() - interval '1 hour' + interval '900 milliseconds' from generate_series(1, 67);
   insert into public.ai_tool_calls (business_id, tool, status, created_at) select '$B', 'book_appointment', 'failed', now() - interval '1 hour' from generate_series(1, 3)" > /dev/null
[ "$(T "${U}5" "#>> '{hero,tool_p95,p95_ms}'")/$(T "${U}5" "#>> '{hero,tool_p95,within_target}'")/$(T "${U}5" "#>> '{hero,tool_p95,failed}'")" = "900/false/3" ] && ok "117 finished of 180 tool calls: p95 900 ms, over the 800 ms target, 3 failed" || bad "p95"
# waiting
O=$(srv "select public.zella_number_order_request('${U}3', 'purchase', '+15125550401', '$A', null, 'New line', gen_random_uuid()) ->> 'id'")
srv "select public.zella_number_move_prepare('${U}3', '$NB', '$C', 'Owner agreed by email', now() - interval '1 hour', 'Changed hands')" > /dev/null
srv "select public.zella_live_switch_request_on('${U}3', 'calls_live', null, 'Calls ready')" > /dev/null
# a made up switch that drives nothing, listed and on, stands in for a live one: no real live flag is switched on (NN-3)
q "insert into public.live_switch_catalog (key, sort) values ('test_only_stub_live', 999) on conflict (key) do nothing;
   insert into public.platform_settings (key, value) values ('test_only_stub_live', 'true') on conflict (key) do update set value = 'true'" > /dev/null || bad "stub switch"
srv "select public.zella_live_switch_ask_stop('${U}3', 'test_only_stub_live', null, 'Odd answers')" > /dev/null
[ "$(q "select count(*) from public.platform_settings where key like '%\_live' and key <> 'test_only_stub_live' and value = 'true'::jsonb")" = "0" ] && ok "no real live switch is on in this test" || bad "a live switch is on"
q "insert into public.ai_model_choices (setting_key, value, reason) values ('voice_llm_model', 'test-model-t', 'Test') on conflict do nothing" > /dev/null
srv "select public.zella_ai_rollout_propose('${U}3', 'voice_llm_model', 'test-model-t', 'Faster')" > /dev/null
q "select public.zella_platform_alert('call_sample_wrong_fact', 'A sampled call gave a wrong fact', null, 'warning', '$A', 'sample-1', '{}'::jsonb)" > /dev/null
q "update public.number_orders set created_at = now() - interval '50 hours' where id = '$O'" > /dev/null
[ "$(T "${U}2" "#>> '{waiting,total}'")" = "6" ] && ok "the partner sees 6 things waiting (order, move, switch on, ask to stop, AI rollout, wrong fact)" || bad "waiting partner: $(T "${U}2" "-> 'waiting'")"
[ "$(T "${U}5" "#>> '{waiting,total}'")" = "5" ] && ok "a read only admin sees 5: wrong facts are only for the owner and the partner" || bad "waiting read only"
v=$(srv "select string_agg(i ->> 'can_decide', ',' order by i ->> 'kind') from jsonb_array_elements(public.zella_aiphone_today('${U}2') -> 'waiting' -> 'items') i")
[ "$v" = "true,true,true,true,true,true" ] && ok "the partner may decide each of them" || bad "partner decide: $v"
v=$(srv "select string_agg(i ->> 'can_decide', ',') from jsonb_array_elements(public.zella_aiphone_today('${U}3') -> 'waiting' -> 'items') i")
[ "$v" = "false,false,false,false,false" ] && ok "the admin who asked may decide none (never their own)" || bad "ops decide: $v"
[ "$(srv "select i ->> 'reminded' from jsonb_array_elements(public.zella_aiphone_today('${U}1') -> 'waiting' -> 'items') i where i ->> 'kind' = 'number_order'")" = "true" ] && ok "a number order waiting 48 hours shows as reminded" || bad "reminded"
[ "$(srv "select i ->> 'kind' from jsonb_array_elements(public.zella_aiphone_today('${U}1') -> 'waiting' -> 'items') i limit 1")" = "number_order" ] && ok "oldest first" || bad "order"
# attention
q "insert into public.calls (business_id, direction, status, from_number, needs_human, escalation_reason, escalated_at) values ('$B', 'inbound', 'completed', '+15125556603', true, 'emergency', now() - interval '25 minutes'),
     ('$B', 'inbound', 'completed', '+15125556604', true, 'emergency', now() - interval '3 days');
   insert into public.business_phone_numbers (business_id, e164, status) values ('$A', '+15125550205', 'active'), ('$C', '+15125550206', 'active');
   update public.businesses set cancelled_at = now() where id = '$C'" > /dev/null
v=$(srv "select string_agg(i ->> 'kind', ',') from jsonb_array_elements(public.zella_aiphone_today('${U}5') -> 'attention' -> 'items') i")
[ "$v" = "emergency_not_acknowledged,emergency_not_acknowledged,number_not_linked,number_on_closed_business" ] && ok "attention: both emergencies first (one nobody handled for 3 days still shows), then a number not linked to voice, then one on a closed business" || bad "attention: $v"
[ "$(T "${U}5" "#>> '{hero,numbers_needing_attention}'")" = "2" ] && ok "2 numbers need attention (the setup business's unlinked number doesn't count)" || bad "numbers"
v=$(T "${U}5" "-> 'switches'")
[ "$(echo "$v" | grep -o '"requests_waiting": [0-9]*')/$(echo "$v" | grep -o '"stop_asks_open": [0-9]*')/$(echo "$v" | grep -o '"on": [0-9]*')" = '"requests_waiting": 1/"stop_asks_open": 1/"on": 1' ] && ok "the switch strip: 1 on, 1 request waiting, 1 ask to stop" || bad "switches: $v"
[ "$(T "${U}2" "::text" | grep -cE '555660|5125550401|transcript|unit_cost|estimated_cost')" = "0" ] && ok "no caller number, full number, transcript or money anywhere" || bad "leak"
[ "$(T "${U}2" "->> 'me'")/$(T "${U}5" "->> 'me'")" = "partner/" ] && ok "it says who is reading: the partner, or neither" || bad "me"
[ "$(T "ca000000-0000-0000-0000-0000000000ee" "")" = "NOT_ALLOWED" ] && ok "someone who isn't an admin is refused" || bad "not admin"
[ "$(q "select has_function_privilege('authenticated', 'public.zella_aiphone_today(uuid)', 'execute')::text || has_function_privilege('service_role', 'public.zella_aiphone_today(uuid)', 'execute')::text")" = "falsetrue" ] && ok "only the server calls it" || bad "grants"
finish
