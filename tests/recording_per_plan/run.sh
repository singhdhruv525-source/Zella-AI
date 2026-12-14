#!/usr/bin/env bash
# sql/zella_recording_per_plan.sql (owner, 14 Dec 2026, D-294) on an ISOLATED copy of production's structure (never
# production; QA-1). Test data only (SEC-4). Nothing is called and no switch outside this copy is touched.
# Checks:
#   - before the file, recording ignores the plan (these checks must fail);
#   - recording and transcripts follow the plan: Nova, Apex and Custom include them; Core only with the "Call recordings
#     and transcripts" add-on once it is active; no plan, a chosen (unpaid) add-on, or a downgrade to Core = off;
#   - healthcare, dental, legal and financial services are off by default; a per-business choice overrides either way;
#   - nothing records without the owner's legal approval;
#   - the opening the owner approved, in English and Spanish, with the receptionist's own name, with and without the
#     recording sentence; a saved greeting keeps its words and gets the approved sentence;
#   - Vapi is told the same thing for recording and transcripts;
#   - a call's transcript and recording link are kept only while recording is on (a short placeholder otherwise, so
#     missed call detection and AI summaries behave as before); retention placeholders still apply;
#   - the CRM status: every member sees whether it is included, only the owner and admins see the offer (the add-on
#     price or the plan that includes it); another business can't read it; the admin read needs businesses.view;
#   - applies twice; the rollback restores every changed definition exactly and runs twice.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
ZSFX="$$_$RANDOM"; DB=${DB:-zrecp_$ZSFX}
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zrecp_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
zclaim_build > /dev/null || { echo "FAIL build"; ZCLAIM_STATUS=1; exit 1; }
FILE="$REPO/sql/zella_recording_per_plan.sql"; RB="$REPO/sql/rollback/zella_recording_per_plan_rollback.sql"
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "$1" 2>&1; }
srv() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "set role service_role" -c "$1" 2>&1 | head -1; }
# a signed in member (aal2) reading an expression
as() { q "do \$\$ declare r text; begin perform set_config('request.jwt.claims', json_build_object('sub', '$1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
  perform set_config('request.jwt.claim.sub', '$1', true); set local role authenticated; begin r := $2; exception when others then r := 'ERR:' || sqlerrm; end; reset role;
  raise warning 'R=%', r; end \$\$" 2>&1 | sed -n 's/.*R=//p' | head -1; }
chk() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (got '$2', want '$3')"; fi; }
defs() { q "select md5(string_agg(s || ':' || coalesce(md5(pg_get_functiondef(to_regprocedure(s))), 'absent'), '|' order by s)) || ':' ||
  (select count(*) from pg_trigger where tgrelid = 'public.calls'::regclass and tgname = 'zella_calls_recording_plan') from unnest(array[
  'public.zella_recording_effective(uuid)', 'public.zella_call_greeting(uuid,text)', 'public.zella_assistant_config(uuid)',
  'public.zella_recording_legal_set(uuid,boolean,text,text)', 'public.zella_recording_in_plan(uuid)', 'public.zella_recording_calls_trg()',
  'public.zella_recording_status_body(uuid,boolean)', 'public.zella_business_recording_status(uuid)', 'public.zella_recording_status(uuid,uuid)']) s"; }

OWNER=e9100000-0000-4000-8000-000000000001; OPS=e9100000-0000-4000-8000-000000000002; SUPPORT=e9100000-0000-4000-8000-000000000003
M_OWN=e9100000-0000-4000-8000-000000000011; M_STAFF=e9100000-0000-4000-8000-000000000012; M_OTHER=e9100000-0000-4000-8000-000000000013
q "insert into auth.users (id, email, invited_at) values ('$OWNER', 'owner@rec.test', now()), ('$OPS', 'ops@rec.test', now()), ('$SUPPORT', 'support@rec.test', now()),
     ('$M_OWN', 'core-owner@rec.test', now()), ('$M_STAFF', 'core-staff@rec.test', now()), ('$M_OTHER', 'nova-owner@rec.test', now());
   insert into public.platform_admins (user_id, role) values ('$OWNER', 'zella_owner'), ('$OPS', 'platform_operations'), ('$SUPPORT', 'support_admin') on conflict do nothing;
   insert into public.platform_role_permissions (role, permission) values ('platform_operations', 'businesses.view'), ('platform_operations', 'businesses.manage') on conflict do nothing;
   delete from public.platform_role_permissions where role = 'support_admin' and permission = 'businesses.view'" > /dev/null || { echo "FAIL users"; ZCLAIM_STATUS=1; exit 1; }
biz() { # name, industry slug, primary language, receptionist name ('' = none)
  local b; b=$(q "insert into public.businesses (name, industry_id, onboarding_status, timezone) values ('$1', (select id from public.industries where slug = '$2'), 'active', 'America/Chicago') returning id" | head -1)
  q "insert into public.business_languages (business_id, primary_language) values ('$b', '$3') on conflict (business_id) do update set primary_language = excluded.primary_language" > /dev/null || bad "language $1"
  [ -n "$4" ] && { q "insert into public.ai_agents (business_id, name, agent_type, status, channels, is_default) values ('$b', '$4', 'receptionist', 'active', array['voice'], true)" > /dev/null || bad "agent $1"; }
  echo "$b"; }
plan() { # business, version, tier (the owner's price list v11)
  q "insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, minutes, texts, emails, team_seats, phone_numbers, locations, languages, idempotency_key, values_hash, catalog_version)
     values ('$1', $2, '$3', 'monthly', 10000, 600, 800, 2500, 5, 1, 1, array['en'], 'test-$1-$2', 'test', 'v11')" > /dev/null || bad "plan $3"; }
addon() { # business, status
  q "insert into public.business_addons (business_id, catalog_version, addon_code, quantity, status, starts_at) values ('$1', 'v11', 'call_recordings', 1, '$2', case when '$2' = 'active' then now() - interval '1 day' end)" > /dev/null || bad "add-on $2"; }

CORE=$(biz "Core Salon" beauty-salon en-US "Ava"); plan "$CORE" 1 core
CADD=$(biz "Core Salon With Add On" beauty-salon en-US "Ava"); plan "$CADD" 1 core; addon "$CADD" active
CCHO=$(biz "Core Salon Add On Chosen" beauty-salon en-US "Ava"); plan "$CCHO" 1 core; addon "$CCHO" chosen
NOVA=$(biz "Nova Salon" beauty-salon en-US "Ava"); plan "$NOVA" 1 nova
APEX=$(biz "Apex Fitness" fitness en-US ""); plan "$APEX" 1 apex
CUST=$(biz "Custom Electric" electrical en-US "Max"); plan "$CUST" 1 custom
NONE=$(biz "No Plan Salon" beauty-salon en-US "Ava")
DENT=$(biz "Nova Dental" dental en-US "Ava"); plan "$DENT" 1 nova
ESNV=$(biz "Salon Lucia" beauty-salon es-US "Lucía"); plan "$ESNV" 1 nova
ESCO=$(biz "Salon Rosa" beauty-salon es-US "Rosa"); plan "$ESCO" 1 core
SAVD=$(biz "Saved Greeting Salon" beauty-salon en-US "Ava"); plan "$SAVD" 1 nova
FRNV=$(biz "Salon Paris" beauty-salon fr "Amélie"); plan "$FRNV" 1 nova
ENFR=$(biz "Bistro Lyon" beauty-salon en-US "Ava"); plan "$ENFR" 1 nova
q "update public.business_languages set greeting = 'Hi, you have reached Saved Greeting Salon. This call is recorded. How can we help?' where business_id = '$SAVD'" > /dev/null
# a French business with the language list's own French opening (as setup saves it)
q "update public.business_languages set greeting = (select g ->> 'greeting' from jsonb_array_elements(public.zella_language_catalog()) g where g ->> 'code' = 'fr') where business_id = '$FRNV'" > /dev/null
# an English business that chose to greet in French with the list's French words (they are its own greeting, not English's default)
q "update public.business_languages set greeting = (select g ->> 'greeting' from jsonb_array_elements(public.zella_language_catalog()) g where g ->> 'code' = 'fr') where business_id = '$ENFR'" > /dev/null
q "insert into public.business_members (business_id, user_id, role, status) values ('$CORE', '$M_OWN', 'owner', 'active'), ('$CORE', '$M_STAFF', 'staff', 'active'), ('$NOVA', '$M_OTHER', 'owner', 'active')" > /dev/null || bad "members"
# the owner's legal approval, in this copy only, through the function the owner uses
approve() { srv "select public.zella_recording_legal_set('$OWNER', $1, '${2:-Please note that this call may be recorded and transcribed.}', 'Counsel reviewed the wording')::text" > /dev/null; }
approve true
eff() { q "select public.zella_recording_effective('$1')"; }
greet() { q "select public.zella_call_greeting('$1', (select greeting from public.business_languages where business_id = '$1'))"; }
EN_REC="Thank you for calling Nova Salon. This is Ava, the AI receptionist. Please note that this call may be recorded and transcribed. How may I assist you today?"
EN_NOREC="Thank you for calling Core Salon. This is Ava, the AI receptionist. How may I assist you today?"
ES_REC="Gracias por llamar a Salon Lucia. Le atiende Lucía, recepcionista de inteligencia artificial. Please note that this call may be recorded and transcribed. ¿En qué puedo ayudarle hoy?"
ES_NOREC="Gracias por llamar a Salon Rosa. Le atiende Rosa, recepcionista de inteligencia artificial. ¿En qué puedo ayudarle hoy?"

# ---- before the file (the gap: these must fail)
before=0
[ "$(eff "$NOVA")" = t ] || before=$((before + 1))
[ "$(greet "$NOVA")" = "$EN_REC" ] || before=$((before + 1))
[ "$before" = 2 ] && ok "before the file: Nova doesn't record and the approved opening isn't used (the gap)" || bad "before ($before of 2 failed)"
base=$(defs)

# ---- apply twice
out=$("${P[@]}" -d "$DB" -f "$FILE" 2>&1) && ok "the file applies" || { bad "apply: $(echo "$out" | grep -m1 ERROR)"; ZCLAIM_STATUS=1; exit 1; }
d1=$(defs); out=$("${P[@]}" -d "$DB" -f "$FILE" 2>&1) && [ "$(defs)" = "$d1" ] && ok "the file applies again, changing nothing" || bad "second apply: $(echo "$out" | grep -m1 ERROR)"

# ---- the plan decides
chk "Core without the add-on: off" "$(eff "$CORE")" f
chk "Core with the add-on active: on" "$(eff "$CADD")" t
chk "Core with the add-on only chosen (not paid yet): off" "$(eff "$CCHO")" f
chk "Nova: on" "$(eff "$NOVA")" t
chk "Apex: on" "$(eff "$APEX")" t
chk "Custom: on" "$(eff "$CUST")" t
chk "no plan yet: off" "$(eff "$NONE")" f
chk "a dental business on Nova: off by default" "$(eff "$DENT")" f
v=$(srv "select public.zella_recording_policy_set('$OPS', '$DENT', true, 'The practice asked for it')::text")
chk "the dental business switched on by the team: on" "$(eff "$DENT")" t
srv "select public.zella_recording_policy_set('$OPS', '$CUST', false, 'The business asked not to record')" > /dev/null
chk "a business switched off by the team: off, even on Custom" "$(eff "$CUST")" f
srv "select public.zella_recording_policy_set('$OPS', '$CORE', true, 'Trying to switch on')" > /dev/null
chk "switching on a business whose plan doesn't include it: still off" "$(eff "$CORE")" f
srv "select public.zella_recording_policy_set('$OPS', '$CORE', false, 'Back off')" > /dev/null

# ---- the opening (with the receptionist's own name)
chk "English with recording: the approved wording" "$(greet "$NOVA")" "$EN_REC"
chk "English without recording: the approved wording" "$(greet "$CORE")" "$EN_NOREC"
chk "Spanish with recording: the approved wording" "$(greet "$ESNV")" "$ES_REC"
chk "Spanish without recording: the approved wording" "$(greet "$ESCO")" "$ES_NOREC"
chk "no receptionist name: 'This is the AI receptionist.'" "$(greet "$APEX")" "Thank you for calling Apex Fitness. This is the AI receptionist. Please note that this call may be recorded and transcribed. How may I assist you today?"
chk "a saved greeting keeps its words; the old recording line is replaced by the approved one before the question" "$(greet "$SAVD")" \
  "Hi, you have reached Saved Greeting Salon. I'm the AI receptionist. Please note that this call may be recorded and transcribed. How can we help?"
chk "a business name with a quote is spoken as written" "$(q "update public.businesses set name = 'Rosa''s Salon' where id = '$ESCO'; select public.zella_call_greeting('$ESCO', null)")" \
  "Gracias por llamar a Rosa's Salon. Le atiende Rosa, recepcionista de inteligencia artificial. ¿En qué puedo ayudarle hoy?"

# CodeAnt on #826: a saved greeting that is one question still hears the notices before it is asked
chk "a one sentence question greeting: the notices come before the question" \
  "$(q "select public.zella_call_greeting('$SAVD', 'Thanks for calling Saved Greeting Salon, how can we help?')")" \
  "Thanks for calling Saved Greeting Salon. I'm the AI receptionist. Please note that this call may be recorded and transcribed. How can we help?"
chk "a question alone: the notices come first" \
  "$(q "select public.zella_call_greeting('$SAVD', 'How can we help you today?')")" \
  "I'm the AI receptionist. Please note that this call may be recorded and transcribed. How can we help you today?"
chk "a Spanish one sentence question: the question keeps its opening mark and a capital" \
  "$(q "select public.zella_call_greeting('$ESNV', 'Gracias por llamar a Salon Lucia, ¿en qué le ayudo?')")" \
  "Gracias por llamar a Salon Lucia. Soy la recepcionista virtual con inteligencia artificial. Please note that this call may be recorded and transcribed. ¿En qué le ayudo?"

# CodeAnt on #830: the approved opening is English and Spanish only; another language keeps the list's own opening
fr=$(greet "$FRNV")
case "$fr" in "Merci d'avoir appelé Salon Paris."*) ok "French keeps the language list's own opening";; *) bad "French keeps the language list's own opening (got: ${fr:0:120})";; esac
# CodeAnt on #826: only the business's own language's default is replaced; another language's words are the business's own
enfr=$(greet "$ENFR")
case "$enfr" in "Merci d'avoir appelé Bistro Lyon."*) ok "an English business's saved French opening is kept";; *) bad "an English business's saved French opening is kept (got: ${enfr:0:120})";; esac

# ---- what Vapi is told
cfg() { q "select (public.zella_assistant_config('$1') #> '{assistant,artifactPlan}')::text"; }
chk "Nova: Vapi records and keeps a transcript" "$(cfg "$NOVA")" '{"transcriptPlan": {"enabled": true}, "recordingEnabled": true}'
chk "Core: Vapi records nothing and keeps no transcript" "$(cfg "$CORE")" '{"transcriptPlan": {"enabled": false}, "recordingEnabled": false}'
chk "the opening Vapi says is the same as above" "$(q "select public.zella_assistant_config('$NOVA') #>> '{assistant,firstMessage}'")" "$EN_REC"

# ---- what is kept from a call
call() { q "insert into public.calls (business_id, direction, status, external_call_id, recording_url, transcript, summary, started_at, ended_at)
  values ('$1', 'inbound', 'completed', 'test-$2', $3, $4, 'Asked about a haircut.', now() - interval '5 minutes', now()) returning id" | head -1; }
LONG="'Caller: I would like to book a haircut for Saturday morning please. Assistant: Of course, let me check.'"
CN=$(call "$NOVA" nova "'https://recordings.example.com/n.wav'" "$LONG")
CC=$(call "$CORE" core "'https://recordings.example.com/c.wav'" "$LONG")
col() { q "select coalesce($2, 'none') from public.calls where id = '$1'"; }
chk "Nova call: transcript kept" "$(col "$CN" "left(transcript, 20)")" "Caller: I would like"
chk "Nova call: recording link kept" "$(col "$CN" recording_url)" "https://recordings.example.com/n.wav"
chk "Core call: transcript not kept (placeholder)" "$(col "$CC" transcript)" "Not kept. Call transcripts are off for this business."
chk "Core call: recording link not kept" "$(col "$CC" recording_url)" none
chk "Core call: no AI summary queued from the placeholder" "$(q "select count(*) from public.call_insights where call_id = '$CC'")" 0
chk "Nova call: AI summary queued as before" "$(q "select count(*) from public.call_insights where call_id = '$CN'")" 1
CE=$(call "$CORE" core2 null null)
q "update public.calls set transcript = $LONG, recording_url = 'https://recordings.example.com/c2.wav' where id = '$CE'" > /dev/null
chk "Core call filled in later (end of call report): still not kept" "$(col "$CE" "transcript || ' / ' || coalesce(recording_url, 'none')")" "Not kept. Call transcripts are off for this business. / none"
chk "Core call status unchanged by the placeholder" "$(col "$CE" status)" completed
plan "$NOVA" 2 core
chk "Nova downgraded to Core: off from now on" "$(eff "$NOVA")" f
q "update public.calls set transcript = 'Removed under the retention policy.', recording_url = null where id = '$CN'" > /dev/null
chk "the retention job can still replace an old transcript after a downgrade" "$(col "$CN" "transcript || ' / ' || coalesce(recording_url, 'none')")" "Removed under the retention policy. / none"
plan "$NOVA" 3 nova

# ---- legal approval
approve false
chk "legal approval withdrawn: nobody records" "$(eff "$NOVA")$(eff "$CADD")$(eff "$DENT")" fff
approve true
chk "approved again: the plan and each business's own choice apply again" "$(eff "$NOVA")$(eff "$CADD")$(eff "$DENT")$(eff "$CUST")" tttf

# owner, 14 Dec 2026: callers hear the wording counsel approved, in every language, never a fixed sentence
approve true "Calls are recorded and transcribed, as counsel approved."
chk "English: the approved wording as saved" "$(greet "$NOVA")" \
  "Thank you for calling Nova Salon. This is Ava, the AI receptionist. Calls are recorded and transcribed, as counsel approved. How may I assist you today?"
chk "Spanish: the approved wording as saved" "$(greet "$ESNV")" \
  "Gracias por llamar a Salon Lucia. Le atiende Lucía, recepcionista de inteligencia artificial. Calls are recorded and transcribed, as counsel approved. ¿En qué puedo ayudarle hoy?"
chk "a saved greeting: the approved wording as saved" "$(greet "$SAVD")" \
  "Hi, you have reached Saved Greeting Salon. I'm the AI receptionist. Calls are recorded and transcribed, as counsel approved. How can we help?"
# no approved wording saved: nothing records, and no recording sentence is made up
q "select set_config('zella.recording_legal', 'on', false); update public.platform_settings set value = '\"\"'::jsonb where key = 'recording_disclosure_text'" > /dev/null
chk "no approved wording: nobody records" "$(eff "$NOVA")$(eff "$ESNV")" ff
chk "no approved wording: English says nothing about recording" "$(greet "$NOVA")" \
  "Thank you for calling Nova Salon. This is Ava, the AI receptionist. How may I assist you today?"
chk "no approved wording: Vapi records nothing" "$(q "select (public.zella_assistant_config('$NOVA') #> '{assistant,artifactPlan}')::text")" '{"transcriptPlan": {"enabled": false}, "recordingEnabled": false}'
approve true

# ---- the CRM status
st() { as "$1" "public.zella_business_recording_status('$2')::text"; }
v=$(st "$M_OWN" "$CORE")
[[ "$v" == *'"in_plan": false'* && "$v" == *'"reason": "not_in_plan"'* && "$v" == *'"addon_price_cents": 1900'* && "$v" == *'"upgrade_tier": "nova"'* ]] && ok "the Core owner sees: not included, the add-on at \$19 or Nova" || bad "owner status $v"
v=$(st "$M_STAFF" "$CORE")
[[ "$v" == *'"in_plan": false'* && "$v" != *addon_price_cents* && "$v" != *upgrade_tier* ]] && ok "staff see it isn't included, but no prices" || bad "staff status $v"
v=$(st "$M_OTHER" "$CORE"); [[ "$v" == *NOT_ALLOWED* ]] && ok "another business's owner can't read it" || bad "other business $v"
v=$(st "$M_OTHER" "$NOVA"); [[ "$v" == *'"in_plan": true'* && "$v" == *'"recording_on": true'* && "$v" != *addon_price_cents* ]] && ok "a Nova owner sees it is included and on, no offer" || bad "nova status $v"
v=$(srv "select public.zella_recording_status('$OPS', '$DENT')::text"); [[ "$v" == *'"in_plan": true'* && "$v" == *'"setting": "on"'* && "$v" == *'"default_on": false'* ]] && ok "the admin read: dental, switched on over its default" || bad "admin $v"
v=$(srv "select public.zella_recording_status('$SUPPORT', '$DENT')::text"); [[ "$v" == *NOT_ALLOWED* ]] && ok "the admin read needs businesses.view" || bad "support $v"
for role in authenticated anon; do
  v=$("${P[@]}" -d "$DB" -c "set role $role" -c "select public.zella_recording_status('$OWNER', '$DENT')" 2>&1 | tail -1)
  [[ "$v" == *"permission denied"* ]] && ok "$role can't call the admin read" || bad "$role admin read $v"
  v=$("${P[@]}" -d "$DB" -c "set role $role" -c "select public.zella_recording_in_plan('$NOVA')" 2>&1 | tail -1)
  [[ "$v" == *"permission denied"* ]] && ok "$role can't call the plan check" || bad "$role in_plan $v"
done
v=$("${P[@]}" -d "$DB" -c "set role anon" -c "select public.zella_business_recording_status('$NOVA')" 2>&1 | tail -1)
[[ "$v" == *"permission denied"* ]] && ok "anonymous can't call the CRM status" || bad "anon crm $v"

# ---- the rollback refuses what it can't do exactly (CodeAnt on #828 and #830, as zella_photo_id_only's rollback)
pre=$(defs)
out=$("${P[@]}" -d "$DB" -c "set default_transaction_isolation = 'repeatable read'" -f "$RB" 2>&1)
case "$out" in *ISOLATION_REQUIRED*) ok "the rollback refuses repeatable read";; *) bad "the rollback refuses repeatable read (got: ${out:0:160})";; esac
chk "nothing undone at repeatable read" "$(defs)" "$pre"
saved=$(mktemp); "${P[@]}" -d "$DB" -c "select pg_get_functiondef('public.zella_call_greeting(uuid,text)'::regprocedure)" > "$saved"
q "drop function public.zella_call_greeting(uuid, text)" > /dev/null
out=$("${P[@]}" -d "$DB" -f "$RB" 2>&1)
case "$out" in *ROLLBACK_DRIFT*) ok "the rollback stops on a replaced function dropped since";; *) bad "the rollback stops on a replaced function dropped since (got: ${out:0:160})";; esac
chk "the dropped function is not recreated" "$(q "select to_regprocedure('public.zella_call_greeting(uuid,text)') is null")" "t"
"${P[@]}" -d "$DB" -f "$saved" > /dev/null 2>&1; rm -f "$saved"
q "revoke all on function public.zella_call_greeting(uuid, text) from public, anon, authenticated; grant execute on function public.zella_call_greeting(uuid, text) to service_role" > /dev/null
chk "the test put the function back" "$(defs)" "$pre"

# ---- rollback
out=$("$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1) && ok "rolls back" || bad "rollback: $(echo "$out" | grep -m1 ERROR)"
out=$("$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1) && ok "rolls back again" || bad "second rollback: $(echo "$out" | grep -m1 ERROR)"
chk "after the rollback every definition is exactly as before" "$(defs)" "$base"
chk "after the rollback the archive is empty for this file" "$(q "select count(*) from public.zella_function_archive where migration = 'zella_recording_per_plan'")" 0
out=$("${P[@]}" -d "$DB" -f "$FILE" 2>&1) && [ "$(defs)" = "$d1" ] && ok "applies again after the rollback" || bad "reapply: $(echo "$out" | grep -m1 ERROR)"

echo; [ $fails = 0 ] && echo "ALL PASSED" || echo "$fails FAILED"
ZCLAIM_STATUS=$fails; exit $fails
