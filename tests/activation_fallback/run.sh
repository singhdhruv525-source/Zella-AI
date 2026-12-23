#!/usr/bin/env bash
# sql/zella_activation_fallback.sql: the go live checklist has the fallback number, by the same rule that refuses going live without it.
# On an ISOLATED copy of production now (tests/lib/pending_cycle.sh), never production. Made up data only (SEC-4). BEFORE=1 leaves the file
# out: the checks marked "before" must then hold and the rest fail.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"; DB=${DB:-zactfb_$$}
export ZLIVE_BUSINESSES=1   # a business written as live goes live as a real one, with a fallback number (tests/lib/live_businesses.sql)
. "$REPO/tests/lib/pending_cycle.sh"; pcy_start zella_activation_fallback
A=6a900000-0000-4000-8000-0000000000a1; B=6a900000-0000-4000-8000-0000000000b1
OW=6a900000-0000-4000-8000-000000000001; OB=6a900000-0000-4000-8000-000000000002; MA=6a900000-0000-4000-8000-000000000003
q "insert into auth.users (id, email, email_confirmed_at) values ('$OW', 'owner@actfb.test', now()), ('$OB', 'other@actfb.test', now()), ('$MA', 'staff@actfb.test', now())" > /dev/null
q "insert into public.businesses (id, name, timezone, onboarding_status) values ('$A', 'Almost Ready', 'UTC', 'started'), ('$B', 'Other', 'UTC', 'started');
   insert into public.business_members (business_id, user_id, role, status) values ('$A', '$OW', 'owner', 'active'), ('$A', '$MA', 'staff', 'active'), ('$B', '$OB', 'owner', 'active');
   insert into public.ai_agents (id, business_id, name, is_default, agent_type) values ('6a900000-0000-4000-8000-0000000000f1', '$A', 'Receptionist', true, 'receptionist');
   insert into public.ai_agent_configs (agent_id, business_id, system_prompt, escalation_rules) values ('6a900000-0000-4000-8000-0000000000f1', '$A', 'You answer calls for a made up salon.', '{\"rules\": \"Hand over angry callers\"}');
   insert into public.integrations (business_id, provider, integration_type, status) values ('$A', 'telnyx', 'phone', 'active'), ('$A', 'vapi', 'voice', 'active');
   insert into public.knowledge_items (business_id, title, answer, status) values ('$A', 'Hours', 'Nine to five', 'ready');
   insert into public.automations (business_id, name, trigger_type, status) values ('$A', 'Reminders', 'appointment_reminder', 'active');
   insert into public.activation_tests (business_id, ok) values ('$A', true)" | grep -m1 ERROR && { bad setup; exit 1; }
rep() { asq "$1" "select $2 from public.zella_activation_report('$A') r"; }
item() { rep "$1" "coalesce((select c ->> 'ok' from jsonb_array_elements(r -> 'checks') c where c ->> 'key' = 'fallback'), 'not on the list')"; }
others() { q "select coalesce(string_agg(c ->> 'key', ','), 'none') from jsonb_array_elements(public.zella_activation_checks('$A') -> 'checks') c where not (c ->> 'ok')::boolean and c ->> 'key' not in ('fallback', 'identity', 'payment')"; }
is "the made up business has everything else a business needs" "$(others)" none
if [ "${BEFORE:-0}" = 1 ]; then is "before: the missing number is not on the list" "$(item "$OW")" "not on the list"; pcy_end; exit; fi
L0=$(q "select string_agg(c ->> 'key', ',') from jsonb_array_elements(public.zella_activation_checks('$A') -> 'checks') c")
pcy_cycle
is "the other items and their order are as before" "$(q "select string_agg(c ->> 'key', ',') filter (where c ->> 'key' <> 'fallback') from jsonb_array_elements(public.zella_activation_checks('$A') -> 'checks') c")" "$L0"
is "without a number it is on the list, not done, and the business isn't ready" "$(item "$OW") $(rep "$OW" "r ->> 'ready'")" "false false"
has "and going live answers with the list instead of failing" "$(asq "$OW" "select public.zella_request_activation('$A')")" '"ready": false'
is "it did not go live" "$(q "select onboarding_status from public.businesses where id = '$A'")" started
is "staff see the item, without the ready answer, as for every other item" "$(item "$MA") $(rep "$MA" "coalesce(r ->> 'ready', 'not said')")" "false not said"
has "another business's owner sees nothing of it" "$(asq "$OB" "select public.zella_activation_report('$A')")" NOT_ALLOWED
q "update public.ai_agent_configs set escalation_rules = escalation_rules || '{\"fallback_number\": \"+12125550111\"}' where business_id = '$A'" > /dev/null
is "with a number it is done" "$(item "$OW")" true
is "ready again means exactly what it did before, beside this item" "$(q "select (r ->> 'ready')::boolean = (select bool_and((c ->> 'ok')::boolean) from jsonb_array_elements(r -> 'checks') c) from public.zella_activation_checks('$A') r")" t
pcy_drift "create or replace function public.zella_activation_checks(p_business_id uuid) returns jsonb language sql as \$\$ select '{}'::jsonb \$\$"
pcy_end
