#!/usr/bin/env bash
# The Siva page (sql/zella_siva_page.sql, D-380) on an ISOLATED copy of production now (tests/lib/pending_cycle.sh), never production (QA-1). Made up people
# and businesses only (SEC-4). BEFORE=1 runs the same checks without the file: they must fail. Checks: who reads and changes, and nothing of another
# business; one draft with its changes counted; what a draft is refused for; publish applies the name, voice and greeting and never an old own number; two
# people at once; restore and the booking rules keep a waiting draft; calls and texts switched off and on, and where a call then goes; the week; twice, exact rollback, drift.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"; DB=${DB:-zsivapg_$$}
export ZLIVE_BUSINESSES=1
. "$REPO/tests/lib/pending_cycle.sh"; pcy_start zella_siva_page; pcy_cycle
Z=6da00000-0000-4000-8000-0000000000; U=6da00000-0000-4000-8000-0000000001; A=${Z}a1; B=${Z}b1; GA=${Z}a2; GB=${Z}b2
# A: 01 owner, 02 admin, 03 manager, 04 staff, 05 viewer, 06 an admin who left. B: 09 owner
o=$(q "set session_replication_role = replica;
insert into auth.users (id, email, email_confirmed_at) select ('$U' || lpad(n::text, 2, '0'))::uuid, 'p' || n || '@siva.test', now() from generate_series(1, 9) n;
insert into public.profiles (id, first_name, last_name) values ('${U}01','Maya','Example'), ('${U}02','Theo','Example') on conflict (id) do update set first_name = excluded.first_name, last_name = excluded.last_name;
insert into public.businesses (id, name, timezone, is_active, onboarding_status) values ('$A','Maple Test Salon','America/New_York',true,'active'), ('$B','Birch Test Salon','America/New_York',true,'active');
insert into public.business_members (business_id, user_id, role, status) values ('$A','${U}01','owner','active'), ('$A','${U}02','admin','active'), ('$A','${U}03','manager','active'), ('$A','${U}04','staff','active'), ('$A','${U}05','viewer','active'),
  ('$A','${U}06','admin','suspended'), ('$B','${U}09','owner','active');
delete from public.ai_agents where business_id in ('$A','$B');
insert into public.ai_agents (id, business_id, name, agent_type, status, is_default) values ('$GA','$A','Siva','receptionist','active',true), ('$GB','$B','Nora','receptionist','active',true);
insert into public.ai_agent_configs (agent_id, business_id, system_prompt, personality, tone, knowledge_base, escalation_rules, appointment_rules)
  select g, b, 'Greet callers and help them book a visit.', 'warm', '', '{\"restrictions\": [\"Give medical advice\"]}', jsonb_build_object('transfer_enabled', true, 'transfer_number', '+12125550119', 'after_hours_mode', 'take_message',
    'triggers', '[\"upset_customer\"]'::jsonb, 'fallback_number', '+12125550120'), '{\"default_minutes\": 30}' from (values ('$GA'::uuid,'$A'::uuid), ('$GB'::uuid,'$B'::uuid)) x(g, b);
insert into public.business_phone_numbers (business_id, e164, status) values ('$A','+12125550142','active'), ('$B','+12125550143','active');" ); grep -m1 ERROR <<< "$o" && bad "fixtures"
said() { local o; o=$(cat); if [[ "$o" == *ERROR* ]]; then sed -nE 's/.*ERROR: +([A-Z_]+|permission denied|duplicate key).*/\1/p' <<< "$o" | head -1; else echo "$o"; fi; }
ask() { asq "$U$1" "select $2" | said; }
page() { ask "$1" "public.zella_siva_page('$A') #>> '{$2}'"; }
state() { ask "${1:-01}" "public.zella_siva_page('$A') ->> 'state'"; }
save() { ask "$1" "public.zella_siva_draft_save('$A', '$2', '${3-$(state)}') #>> '{${4:-draft,changes}}'"; }
VOICE=$(q "select c ->> 'id' from jsonb_array_elements(public.zella_voice_choices()) c where public.zella_voice_fits('$A', c) limit 1")

echo "-- who"
is "an owner, an admin and a manager read it" "$(page 01 agent,name) $(page 02 agent,name) $(page 03 agent,name)" "Siva Siva Siva"
is "a team member, a viewer, someone who left and another business don't" "$(page 04 agent) $(page 05 agent) $(page 06 agent) $(page 09 agent)" "NOT_ALLOWED NOT_ALLOWED NOT_ALLOWED NOT_ALLOWED"
is "without the second step it says so" "$(q "begin; $(as "${U}01" aal1) insert into public.business_members select * from public.business_members where false; select public.zella_siva_page('$A'); commit" | grep -oE 'MFA_REQUIRED|permission denied' | head -1)" "$(q "select case when exists (select 1 from pg_proc where proname = 'zella_mfa_satisfied') then 'permission denied' end")"
is "only an owner or admin may change" "$(page 01 can_change) $(page 02 can_change) $(page 03 can_change)" "true true false"
is "a manager's save, publish, restore, switch and booking rules are refused" "$(save 03 '{"tone":"calm"}') $(ask 03 "public.zella_siva_publish('$A','x')") $(ask 03 "public.zella_siva_restore('$A',gen_random_uuid(),'x')") $(ask 03 "public.zella_siva_answering('$A',false,null)") $(ask 03 "public.zella_booking_rules_save('$A','{}','x')")" "NOT_ALLOWED NOT_ALLOWED NOT_ALLOWED NOT_ALLOWED NOT_ALLOWED"
is "another business's owner changes nothing here" "$(save 09 '{"tone":"calm"}') $(ask 09 "public.zella_siva_answering('$A',false,null)")" "NOT_ALLOWED NOT_ALLOWED"
is "the settings and versions are read by owners, admins and managers only" "$(for n in 01 02 03 04 05 09; do asq "$U$n" "select count(*) from public.ai_agent_configs where business_id = '$A'"; done | tr '\n' ' ')" "1 1 1 0 0 0 "
is "the helpers aren't for the app" "$(ask 01 "public.zella_siva_draft('$GA')") $(ask 01 "public.zella_siva_hold('$A','x')") $(ask 01 "public.zella_siva_draft_move(gen_random_uuid(), true)")" "permission denied permission denied permission denied"
is "the alerts go to the owner, by name" "$(page 01 alerts_to)" '["Maya Example"]'

echo "-- the draft"
is "what counts as a change, the same answers the web app gives (changes.json, web/tests/sivaPage.test.mjs)" "$(q "select coalesce(string_agg(x ->> 'why', '; '), 'all') from jsonb_array_elements(\$j\$$(cat "$HERE/changes.json")\$j\$::jsonb) x where to_jsonb(public.zella_siva_changes(x -> 'was', x -> 'now')) <> x -> 'says'")" all
is "nothing changed yet" "$(page 01 draft)" ""
is "a change is counted by its name" "$(save 01 '{"tone":"calm"}')" '["tone"]'
is "two changes, one inside the call rules" "$(save 02 '{"tone":"calm","escalation_rules":{"transfer_enabled":true,"transfer_number":"+12125550119","after_hours_mode":"book_only","triggers":["upset_customer"]}}')" '["escalation_rules.after_hours_mode", "tone"]'
is "still one draft, and its number is the next one" "$(q "select count(*) || ' ' || max(version) from public.agent_config_versions where agent_id = '$GA'")" "1 1"
is "calls still use what is live" "$(q "select coalesce(nullif(tone, ''), '-') || ' ' || (escalation_rules ->> 'after_hours_mode') from public.ai_agent_configs where agent_id = '$GA'")" "- take_message"
is "a save made on an older page is refused, never written over" "$(save 01 '{"tone":"loud"}' "$(printf '%032d' 0)") $(page 01 draft,config,tone)" "CHANGED_SINCE calm"
is "back to what is live: the draft goes" "$(save 01 '{"tone":"","escalation_rules":{"transfer_enabled":true,"transfer_number":"+12125550119","after_hours_mode":"take_message","triggers":["upset_customer"],"fallback_number":"+12125550120"}}' "$(state)" draft)$(q "select count(*) from public.agent_config_versions where agent_id = '$GA'")" "0"
save 01 '{"tone":"calm"}' > /dev/null
is "thrown away" "$(ask 01 "public.zella_siva_draft_discard('$A','$(state)') ->> 'draft'")$(q "select count(*) from public.agent_config_versions where agent_id = '$GA'")" "0"
errs() { save 01 "$1" "$(state)" draft,errors; }
has "a greeting that doesn't say it is an AI" "$(errs '{"greeting":"Hello, this is Siva."}')" "speaking with an AI"
has "a greeting with a link" "$(errs '{"greeting":"I am an AI, see https://example.com"}')" "links or symbols"
has "a name of nothing" "$(errs '{"name":"  "}')" "1 to 80 characters"
has "a voice that isn't offered" "$(errs '{"voice_id":"nope"}')" "isn't offered"
has "transfers with no number" "$(errs '{"escalation_rules":{"transfer_enabled":true,"after_hours_mode":"take_message"}}')" "number calls are transferred to"
has "a number outside the US" "$(errs '{"escalation_rules":{"transfer_enabled":true,"transfer_number":"+442071838750","after_hours_mode":"take_message"}}')" "US phone number"
is "one with a mistake doesn't go live, and says what to fix" "$(ask 01 "jsonb_array_length(public.zella_siva_publish('$A','$(state)') #> '{draft,errors}')") $(q "select count(*) from public.agent_config_versions where status = 'published' and agent_id = '$GA'")" "1 0"
is "not a set of settings" "$(save 01 '[]') $(save 01 '"x"')" "INVALID_INPUT INVALID_INPUT"

echo "-- live"
RULES='{"transfer_enabled":true,"transfer_number":"+12125550119","after_hours_mode":"book_only","triggers":["upset_customer"],"fallback_number":"+12125550199"}'
save 01 "{\"name\":\"Asha\",\"greeting\":\"Hello, this is Asha, an AI receptionist.\",\"voice_id\":\"$VOICE\",\"tone\":\"calm\",\"escalation_rules\":$RULES}" > /dev/null
q "update public.ai_agent_configs set escalation_rules = escalation_rules || '{\"fallback_number\":\"+12125550121\"}' where agent_id = '$GA'" > /dev/null
is "published" "$(ask 01 "public.zella_siva_publish('$A','$(state)') #>> '{versions,0,live}'") $(page 01 draft)" "true "
is "the name, voice, greeting, tone and rules are the live ones" "$(q "select a.name || '|' || (select voice_id = '$VOICE' from public.business_voice where business_id = '$A') || '|' || (select greeting from public.business_languages where business_id = '$A') || '|' || c.tone || '|' || (c.escalation_rules ->> 'after_hours_mode') from public.ai_agents a join public.ai_agent_configs c on c.agent_id = a.id where a.id = '$GA'")" "Asha|true|Hello, this is Asha, an AI receptionist.|calm|book_only"
is "the business's own number, set since, is kept" "$(q "select escalation_rules ->> 'fallback_number' from public.ai_agent_configs where agent_id = '$GA'")" "+12125550121"
is "the other business's receptionist is untouched" "$(q "select name || ' ' || (select count(*) from public.business_languages where business_id = '$B') from public.ai_agents where id = '$GB'")" "Nora 0"
is "nothing left to publish" "$(ask 01 "public.zella_siva_publish('$A','$(state)')")" NOTHING_TO_PUBLISH
save 02 '{"name":"Siva","greeting":"","tone":"warm"}' > /dev/null; ask 02 "public.zella_siva_publish('$A','$(state)')" > /dev/null
is "each version says who and what changed" "$(page 01 versions,0,by) $(page 01 versions,0,changes) $(page 01 versions,1,by) $(page 01 versions,1,changes)" 'Theo Example ["greeting", "name", "tone"] Maya Example '
is "the standard greeting is back" "$(q "select greeting is null from public.business_languages where business_id = '$A'")" t
save 01 '{"tone":"bright"}' > /dev/null; V1=$(q "select id from public.agent_config_versions where agent_id = '$GA' and version = 1")
is "a restore is a new version" "$(ask 01 "public.zella_siva_restore('$A','$V1','$(state)') #>> '{agent,name}'") $(page 01 versions,0,version)" "Asha 3"
is "and the draft that was waiting still waits" "$(page 01 draft,config,tone) $(q "select version from public.agent_config_versions where agent_id = '$GA' and status = 'valid'")" "bright 4"
is "a version of another business, a draft and the live one can't be restored" "$(ask 01 "public.zella_siva_restore('$A',(select id from public.agent_config_versions where version = 4 limit 1),'$(state)')") $(ask 01 "public.zella_siva_restore('$A',gen_random_uuid(),'$(state)')")" "NOT_FOUND NOT_FOUND"
is "the booking rules go live at once and into the draft" "$(ask 01 "public.zella_booking_rules_save('$A','{\"min_notice_hours\":4,\"notes\":\"Arrive early.\"}','$(state)') #>> '{live,appointment_rules,min_notice_hours}'") $(page 01 draft,config,appointment_rules,min_notice_hours) $(page 01 live,appointment_rules,default_minutes) $(page 01 draft,changes)" '4 4 30 ["greeting", "name", "tone"]'
is "a rule out of range or unknown" "$(ask 01 "public.zella_booking_rules_save('$A','{\"min_notice_hours\":999}','$(state)')") $(ask 01 "public.zella_booking_rules_save('$A','{\"x\":1}','$(state)')")" "INVALID_INPUT INVALID_INPUT"

echo "-- two people at once"
ST=$(state); for n in 01 02; do ( "${PD[@]}" -c "begin; $(as "$U$n") select public.zella_siva_draft_save('$A', '{\"tone\":\"by $n\"}', '$ST') is not null; select pg_sleep(0.3); commit" 2>&1 | grep -oE '^t$|CHANGED_SINCE' | head -1 > /tmp/$DB.$n ) & done; wait
is "one is saved, the other is told" "$(cat /tmp/$DB.01 /tmp/$DB.02 | sort | tr '\n' ' ')" "CHANGED_SINCE t "; rm -f /tmp/$DB.0[12]

echo "-- answering"
call() { q "select (x ->> 'outcome') || ' ' || coalesce(x ->> 'reason', '-') || ' ' || coalesce(x ->> 'forward_number', '-') from (select public.zella_assistant_for_call('+12125550142', null, 'call-$1') x) y" | tail -1; }
on=$(call 1); case "$on" in "forward switched_off"*) bad "a call is sent on while it answers";; *) ok "switched on, the switch sends no call on";; esac
is "an admin switches calls off" "$(ask 02 "public.zella_siva_answering('$A',false,null) #>> '{answering,calls}'")" false
is "the call goes to the business's own number, and is recorded so" "$(call 2) $(q "select outcome from public.assistant_deliveries where provider_call_id = 'call-2'")" "forward switched_off +12125550121 forwarded_off"
is "the owners are told, and it is in the audit log" "$(q "select count(*) from public.staff_notifications where business_id = '$A' and kind = 'receptionist_answering'") $(q "select count(*) from public.audit_logs where business_id = '$A' and action = 'receptionist.answers_calls_changed' and user_id = '${U}02'")" "1 1"
q "set session_replication_role = replica; update public.ai_agent_configs set escalation_rules = escalation_rules - 'fallback_number' where agent_id = '$GA'" > /dev/null
is "its number gone since: the receptionist answers, no call is dropped" "$(call 3 | grep -c switched_off)" 0
ask 01 "public.zella_siva_answering('$A',true,null)" > /dev/null
is "without a number it can't be switched off" "$(ask 01 "public.zella_siva_answering('$A',false,null)") $(page 01 answering,calls)" "OWN_NUMBER_NEEDED true"
is "texts wait for Zella Voice texting" "$(ask 01 "public.zella_siva_answering('$A',null,true)") $(page 01 answering,texts_why)" "TEXTING_NOT_LIVE not_live"
q "insert into public.business_ai_texting (business_id, enabled) values ('$A', true)" > /dev/null
is "and are switched off at any time" "$(ask 01 "public.zella_siva_answering('$A',null,false) #>> '{answering,texts}'")" false

echo "-- the week"
q "set session_replication_role = replica; insert into public.calls (business_id, direction, status, ai_handled, duration_seconds, transfer_status, outcome, created_at) values
  ('$A','inbound','completed',true,120,null,null,now()), ('$A','inbound','completed',true,60,'connected',null,now()), ('$A','inbound','missed',false,null,null,null,now()), ('$A','inbound','completed',true,600,null,'spam',now()),
  ('$A','outbound','completed',true,600,null,null,now()), ('$A','inbound','completed',true,60,null,null,now() - interval '8 days'), ('$B','inbound','completed',true,60,null,null,now());
insert into public.appointments (business_id, title, start_time, end_time, metadata, created_at) values ('$A','Haircut',now(),now() + interval '1 hour','{\"source\":\"ai_call\"}',now()), ('$A','Haircut',now(),now() + interval '1 hour','{\"source\":\"staff\"}',now())" > /dev/null
is "this business's calls and bookings, without spam or its own calls out" "$(ask 03 "(x ->> 'answered') || ' of ' || (x ->> 'calls') || ', ' || (x ->> 'answered_before') || ' before, ' || (x ->> 'transferred') || ' moved, ' || (x ->> 'average_seconds') || ' s, ' || (x ->> 'booked') || ' booked' from (select public.zella_siva_week('$A') x) y")" "2 of 3, 1 before, 1 moved, 90 s, 1 booked"
is "not for a team member or another business" "$(ask 04 "public.zella_siva_week('$A')") $(ask 09 "public.zella_siva_week('$A')")" "NOT_ALLOWED NOT_ALLOWED"
pcy_drift "do \$x\$ begin execute replace(pg_get_functiondef('public.zella_siva_week(uuid)'::regprocedure), 'average_seconds', 'average_secs'); end \$x\$"
pcy_end
