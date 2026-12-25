#!/usr/bin/env bash
# sql/zella_siva_transfer_number.sql (NN-6, UX-3; audit of 25 Dec 2026): the Siva page accepts, and shows, the number calls are really transferred to. On an ISOLATED copy of
# production now and the pending files before it (tests/lib/pending_cycle.sh), never production (QA-1). Made up people, businesses and numbers only (SEC-4).
# BEFORE=1 runs it without the file: the business whose number an admin left in transfer_to.phone, and the one whose transfers an admin sent to its fallback number, must then be refused.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"; DB=${DB:-zsivatn_$$}
export ZLIVE_BUSINESSES=1
. "$REPO/tests/lib/pending_cycle.sh"; pcy_start zella_siva_transfer_number; pcy_cycle
Z=6db00000-0000-4000-8000-0000000000; U=6db00000-0000-4000-8000-0000000001
A=${Z}a1; B=${Z}b1; C=${Z}c1; D=${Z}d1; E=${Z}e1; H=${Z}f1; GA=${Z}a2; GB=${Z}b2; GC=${Z}c2; GD=${Z}d2; GE=${Z}e2; GH=${Z}f2; ADMIN=${U}90
X=+12125550119; SAYS="Enter the number calls are transferred to."
# A: setup left its number in transfer_to.phone; 01 owner, 02 manager, 03 staff. B: transfers on with no number at all, 04 owner. C: the usual shape (transfer_number), 05 owner.
# D: a number from outside the US in transfer_to.phone, saved before the US rule, 06 owner. E: no transfer number, a fallback number; an admin sends its transfers there, 07 owner.
# H: the route says fallback and there is no number of any kind, 08 owner. 90: a Zella Voice admin
o=$(q "set session_replication_role = replica;
insert into auth.users (id, email, email_confirmed_at) select ('$U' || lpad(n::text, 2, '0'))::uuid, 'p' || n || '@sivanumber.test', now() from generate_series(1, 8) n;
insert into auth.users (id, email, email_confirmed_at) values ('$ADMIN', 'admin@sivanumber.test', now());
insert into public.platform_admins (user_id, role) values ('$ADMIN', 'zella_owner');
insert into public.businesses (id, name, timezone, is_active, onboarding_status) values ('$A','Maple Test Salon','America/New_York',true,'active'), ('$B','Birch Test Salon','America/New_York',true,'active'),
  ('$C','Cedar Test Salon','America/New_York',true,'active'), ('$D','Dogwood Test Salon','America/New_York',true,'active'), ('$E','Elm Test Salon','America/New_York',true,'active'), ('$H','Fir Test Salon','America/New_York',true,'active');
insert into public.business_members (business_id, user_id, role, status) values ('$A','${U}01','owner','active'), ('$A','${U}02','manager','active'), ('$A','${U}03','staff','active'),
  ('$B','${U}04','owner','active'), ('$C','${U}05','owner','active'), ('$D','${U}06','owner','active'), ('$E','${U}07','owner','active'), ('$H','${U}08','owner','active');
delete from public.ai_agents where business_id in ('$A','$B','$C','$D','$E','$H');
insert into public.ai_agents (id, business_id, name, agent_type, status, is_default) values ('$GA','$A','Siva','receptionist','active',true), ('$GB','$B','Nora','receptionist','active',true),
  ('$GC','$C','Cleo','receptionist','active',true), ('$GD','$D','Dara','receptionist','active',true), ('$GE','$E','Elsa','receptionist','active',true), ('$GH','$H','Fern','receptionist','active',true);
insert into public.ai_agent_configs (agent_id, business_id, system_prompt, personality, tone, escalation_rules, appointment_rules)
  select g, b, 'Greet callers and help them book a visit.', 'warm', '', '{\"after_hours_mode\": \"take_message\", \"fallback_number\": \"+12125550120\"}' || r::jsonb, '{\"default_minutes\": 30}'
    from (values ('$GA'::uuid, '$A'::uuid, '{\"transfer_enabled\": true, \"transfer_to\": {\"type\": \"phone_number\", \"phone\": \"$X\"}}'), ('$GB', '$B', '{\"transfer_enabled\": true}'),
                 ('$GC', '$C', '{\"transfer_enabled\": true, \"transfer_number\": \"+12125550133\"}'), ('$GD', '$D', '{\"transfer_enabled\": true, \"transfer_to\": {\"type\": \"phone_number\", \"phone\": \"+442071838750\"}}'), ('$GE', '$E', '{}'),
                 ('$GH', '$H', '{\"transfer_enabled\": true, \"transfer_route\": \"fallback\", \"fallback_number\": \"\"}')) x(g, b, r);
insert into public.business_phone_numbers (business_id, e164, status) values ('$A','+12125550142','active'), ('$B','+12125550143','active'), ('$C','+12125550144','active'), ('$D','+12125550145','active'), ('$E','+12125550146','active'), ('$H','+12125550147','active');"); grep -m1 ERROR <<< "$o" && bad "fixtures"
said() { local o; o=$(cat); if [[ "$o" == *ERROR* ]]; then sed -nE 's/.*ERROR: +([A-Z_]+|permission denied|duplicate key).*/\1/p' <<< "$o" | head -1; else echo "$o"; fi; }
ask() { asq "$U$1" "select $2" | said; }
page() { ask "$1" "public.zella_siva_page('$2') #>> '{$3}'"; }
state() { ask "$1" "public.zella_siva_page('$2') ->> 'state'"; }
# the way the web app saves: everything the page holds (what is live, or the draft), with one setting changed
save() { ask "$1" "public.zella_siva_draft_save('$2', (select coalesce(p #> '{draft,config}', p -> 'live') from (select public.zella_siva_page('$2') p) y) || '$3', '$(state "$1" "$2")') #>> '{${4:-draft,errors}}'"; }
# every call rule as it is saved, with some of them changed: what the page sends when the owner changes one
rules() { q "select jsonb_build_object('escalation_rules', escalation_rules || \$j\$$2\$j\$::jsonb) from public.ai_agent_configs where agent_id = '$1'"; }
publish() { ask "$1" "public.zella_siva_publish('$2', '$(state "$1" "$2")') #>> '{${3:-versions,0,live}}'"; }
stored() { q "select coalesce(escalation_rules #>> '{$2}', '-') from public.ai_agent_configs where agent_id = '$1'"; }
goes_to() { q "select coalesce(x ->> 'number', x ->> 'reason') from (select public.zella_transfer_destination(null, '$1', null, '+12125550170') x) y"; }
emails() { q "select count(*) from public.billing_email_intents where business_id = '$1' and code = 'M25'"; }

echo "-- the shape an admin's save leaves"
is "the admin sees the number, and saves call routing without changing it" "$(asq "$ADMIN" "select public.zella_admin_routing_get('$A') ->> 'transfer_number'") $(asq "$ADMIN" "select public.zella_admin_routing_save('$A', '{\"transfer_enabled\": true, \"transfer_number\": \"$X\", \"fallback_number\": \"+12125550120\", \"transfer_route\": \"primary\", \"transfer_open_hours_only\": false}', 'Owner asked by phone') ->> 'transfer_number'" | said)" "$X $X"
is "transfers are on, transfer_number is empty and the number stays in transfer_to.phone" "$(stored $GA transfer_enabled) '$(stored $GA transfer_number)' $(stored $GA transfer_to,phone)" "true '' $X"
is "a call is transferred to it" "$(goes_to +12125550142)" "$X"
WAS=$(q "select md5(escalation_rules::text) from public.ai_agent_configs where agent_id = '$GA'")

echo "-- the owner changes the receptionist's name only"
is "the page shows the number calls are transferred to" "$(page 01 $A live,escalation_rules,transfer_number)" "$X"
is "the rest of what is live is shown as it is saved" "$(asq "${U}01" "select (public.zella_siva_page('$A') #> '{live,escalation_rules}') - 'transfer_number' = (select escalation_rules - 'transfer_number' from public.ai_agent_configs where agent_id = '$GA')")" t
is "a manager reads the same; a team member and another business's owner read nothing" "$(page 02 $A live,escalation_rules,transfer_number) $(page 03 $A agent) $(page 04 $A agent)" "$X NOT_ALLOWED NOT_ALLOWED"
is "the draft with the new name has nothing to fix" "$(save 01 $A '{"name": "Asha"}')" "[]"
is "it counts one change, and shows the number" "$(page 01 $A draft,changes) $(page 01 $A draft,config,escalation_rules,transfer_number)" "[\"name\"] $X"
is "the number came back unchanged, so the draft keeps it where it is" "'$(q "select config #>> '{escalation_rules,transfer_number}' from public.agent_config_versions where agent_id = '$GA' and status = 'valid'")' $(q "select config #>> '{escalation_rules,transfer_to,phone}' from public.agent_config_versions where agent_id = '$GA' and status = 'valid'")" "'' $X"
is "published" "$(publish 01 $A) $(q "select name from public.ai_agents where id = '$GA'") $(q "select count(*) from public.agent_config_versions where agent_id = '$GA' and status = 'published'")" "true Asha 1"
is "what calls use is as the admin left it, to the letter" "$(q "select md5(escalation_rules::text) from public.ai_agent_configs where agent_id = '$GA'")" "$WAS"
is "a call is still transferred to it, and nobody is told that the number changed" "$(goes_to +12125550142) $(emails $A)" "$X 0"
is "back to what is live: the draft goes" "$(save 01 $A '{"tone": "calm"}' draft,changes) $(save 01 $A '{"tone": ""}' draft)$(q "select count(*) from public.agent_config_versions where agent_id = '$GA' and status <> 'published'")" '["tone"] 0'
save 01 $A '{"tone": "calm"}' > /dev/null
is "the next version says only what changed" "$(publish 01 $A) $(page 01 $A versions,0,changes)" 'true ["tone"]'
is "the booking rules are saved" "$(ask 01 "public.zella_booking_rules_save('$A', '{\"min_notice_hours\": 4}', '$(state 01 $A)') #>> '{live,appointment_rules,min_notice_hours}'")" 4
is "the way a script publishes (tests/e2e, scenario 6): settings with transfer_to.phone only" "$(asq "${U}01" "with d as (select public.zella_save_agent_config_draft('$GA', public.zella_agent_config_current('$GA') || jsonb_build_object('escalation_rules', public.zella_agent_config_current('$GA') -> 'escalation_rules' || '{\"transfer_to\": {\"type\": \"phone_number\", \"phone\": \"+12125550155\"}}')) id) select public.zella_validate_agent_config((select id from d))::text || ' ' || (public.zella_publish_agent_config((select id from d)) > 0)" | said) $(goes_to +12125550142)" "[] true +12125550155"

echo "-- what is still refused"
has "transfers on with no number anywhere: the same sentence" "$(save 04 $B '{"name": "Nell"}')" "$SAYS"
is "and nothing goes live" "$(publish 04 $B draft,errors,0) $(q "select name from public.ai_agents where id = '$GB'")" "$SAYS Nora"
has "both numbers taken away" "$(save 01 $A "$(rules $GA '{"transfer_number": "", "transfer_to": {"type": "phone_number", "phone": ""}}')")" "$SAYS"
has "a new number from outside the US, typed on the page" "$(save 01 $A "$(rules $GA '{"transfer_number": "+442071838750"}')")" "US phone number"
has "the same in transfer_to.phone" "$(save 01 $A "$(rules $GA '{"transfer_number": "", "transfer_to": {"type": "phone_number", "phone": "+442071838750"}}')")" "US phone number"
has "and in the usual shape" "$(save 05 $C "$(rules $GC '{"transfer_number": "+18765550123"}')")" "US phone number"
is "a manager's save and another business's owner's are refused" "$(save 02 $A '{"name": "Mine"}') $(save 04 $A '{"name": "Mine"}')" "NOT_ALLOWED NOT_ALLOWED"
ask 01 "public.zella_siva_draft_discard('$A', '$(state 01 $A)') is not null" > /dev/null; ask 05 "public.zella_siva_draft_discard('$C', '$(state 05 $C)') is not null" > /dev/null

echo "-- transfers sent to the fallback number (the route an admin sets, or repeated failed transfers)"
OWN=+12125550120
is "an admin sends transfers to the fallback number, with no transfer number" "$(asq "$ADMIN" "select x ->> 'transfer_route' || ' ' || coalesce(x ->> 'transfer_number', '-') from (select public.zella_admin_routing_save('$E', '{\"transfer_enabled\": true, \"transfer_number\": \"\", \"fallback_number\": \"$OWN\", \"transfer_route\": \"fallback\"}', 'Owner asked by phone') x) y" | said)" "fallback -"
is "a call is transferred to the fallback number" "$(goes_to +12125550146)" "$OWN"
is "the name alone has nothing to fix" "$(save 07 $E '{"name": "Erin"}')" "[]"
is "it goes live, and what calls use is untouched" "$(publish 07 $E) $(q "select name from public.ai_agents where id = '$GE'") $(stored $GE transfer_route) '$(stored $GE transfer_number)' $(goes_to +12125550146)" "true Erin fallback '' $OWN"
is "the page never shows the fallback number as the transfer number; it gives the route and the number" "'$(page 07 $E live,escalation_rules,transfer_number)' $(page 07 $E live,escalation_rules,transfer_route) $(page 07 $E live,escalation_rules,fallback_number)" "'' fallback $OWN"
has "a transfer number from outside the US is still refused there" "$(save 07 $E "$(rules $GE '{"transfer_number": "+442071838750"}')")" "US phone number"
is "the route says fallback, and there is no fallback number and no other: a call has nowhere to go" "$(goes_to +12125550147)" "no_valid_number"
has "so it is refused with the same sentence" "$(save 08 $H '{"name": "Faye"}')" "$SAYS"
is "and nothing goes live" "$(publish 08 $H draft,errors,0) $(q "select name from public.ai_agents where id = '$GH'")" "$SAYS Fern"
has "a fallback number that only the draft holds doesn't count: a version never brings one back" "$(save 08 $H "$(rules $GH '{"fallback_number": "+12125550120"}')")" "$SAYS"
is "with a transfer number, calls go there while there is no fallback number" "$(save 08 $H "$(rules $GH '{"transfer_number": "+12125550188"}')") $(publish 08 $H) $(goes_to +12125550147)" "[] true +12125550188"

echo "-- a number the owner types"
is "the field emptied while transfer_to.phone holds the number: nothing to save, and calls and the page keep it (the switch stops transfers)" "$(save 01 $A "$(rules $GA '{"transfer_number": null}')" draft)|$(goes_to +12125550142) $(page 01 $A live,escalation_rules,transfer_number)" "|+12125550155 +12125550155"
is "a new US number has nothing to fix" "$(save 01 $A "$(rules $GA '{"transfer_number": "+12125550177"}')")" "[]"
is "it is saved as the transfer number, which calls use first" "$(publish 01 $A) $(stored $GA transfer_number) $(goes_to +12125550142)" "true +12125550177 +12125550177"

echo "-- the usual shape, and a number saved before the US rule"
is "a business with a transfer number sees what is saved" "$(asq "${U}05" "select public.zella_siva_page('$C') #> '{live,escalation_rules}' = (select escalation_rules from public.ai_agent_configs where agent_id = '$GC')") $(page 05 $C live,escalation_rules,transfer_number)" "t +12125550133"
is "its name change goes live, its settings untouched" "$(save 05 $C '{"name": "Cora"}') $(publish 05 $C) $(stored $GC transfer_number) $(q "select name from public.ai_agents where id = '$GC'")" "[] true +12125550133 Cora"
is "a number in transfer_to.phone from before the US rule is shown, and unchanged it is not checked again" "$(page 06 $D live,escalation_rules,transfer_number) $(save 06 $D '{"name": "Dana"}')" "+442071838750 []"
is "the name goes live and the number stays where it was" "$(publish 06 $D) $(q "select name from public.ai_agents where id = '$GD'") '$(stored $GD transfer_number)' $(stored $GD transfer_to,phone)" "true Dana '-' +442071838750"

is "who may call them is as before" "$(q "select string_agg(has_function_privilege(r, f, 'execute')::text, ' ') from unnest(array['public.zella_validate_agent_config(uuid)','public.zella_siva_page(uuid)','public.zella_siva_draft_save(uuid,jsonb,text)']) f, unnest(array['anon','authenticated','service_role']) r")" "false true true false true false false true false"
pcy_drift "do \$x\$ begin execute replace(pg_get_functiondef('public.zella_validate_agent_config(uuid)'::regprocedure), 'too short', 'too brief'); end \$x\$"
pcy_end
