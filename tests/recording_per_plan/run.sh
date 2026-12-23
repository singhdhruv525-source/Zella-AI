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
#   - English and Spanish wording (owner, 14 Dec 2026, "Yes spanish as well"): an English call hears the English wording
#     counsel approved, a Spanish call the Spanish wording, each as saved; a business records only when there is saved
#     wording for every language its receptionist speaks (any other language has none, so it doesn't record); the
#     Spanish wording is saved with the five argument zella_recording_legal_set, the four argument call leaves it alone,
#     and nobody writes it directly; the per business reads show the Spanish wording only when the plan includes Spanish;
#   - a caller who asks not to be recorded (owner, 14 Dec 2026, option a): the do_not_record tool is offered only while
#     recording is on; zella_call_recording_optout marks only a call this business's assistant was served to (or that is
#     already recorded for it), never another business's; it is idempotent and audited with no content; a marked call
#     keeps no transcript or recording link whether the end of call report comes before or after the mark (a short
#     placeholder stays); an unmarked call is unchanged;
#   - the platform read says calls follow the policy (live_call_path);
#   - (owner, 14 Dec 2026) a caller of an English and Spanish business who switches to Spanish hears the Spanish opening,
#     with the Spanish recording wording only while recording is on, then the call goes on in Spanish (the instruction
#     is in the assembled config), and the same in reverse: a Spanish first business that also speaks English gets the
#     English opening when the caller switches to English (owner, "Same thing should happen"); Vapi's own copy of a call whose caller asked not to be recorded, or that ended before
#     the opening finished, is queued for deletion straight away (nothing is sent while vapi_deletion_live is off); a
#     call that ended before the opening finished (2 words a second) keeps no transcript or recording link;
#   - applies twice; the rollback restores every changed definition exactly and runs twice; it removes the Spanish
#     setting this file added only while it is empty (saved wording is kept).
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
ZSFX="$$_$RANDOM"; DB=${DB:-zrecp_$ZSFX}
. "$REPO/tests/lib/own_state.sh" zella_recording_per_plan   # applied (sql/MANIFEST): the state before it, then production now
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zrecp_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
zclaim_build ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build"; ZCLAIM_STATUS=1; exit 1; }
FILE="$REPO/sql/zella_recording_per_plan.sql"; RB="$REPO/sql/rollback/zella_recording_per_plan_rollback.sql"
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "$1" 2>&1; }
srv() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "set role service_role" -c "$1" 2>&1 | head -1; }
# a signed in member (aal2) reading an expression
as() { q "do \$\$ declare r text; begin perform set_config('request.jwt.claims', json_build_object('sub', '$1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
  perform set_config('request.jwt.claim.sub', '$1', true); set local role authenticated; begin r := $2; exception when others then r := 'ERR:' || sqlerrm; end; reset role;
  raise warning 'R=%', r; end \$\$" 2>&1 | sed -n 's/.*R=//p' | head -1; }
chk() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (got '$2', want '$3')"; fi; }
defs() { local f; f=$(q "select md5(string_agg(s || ':' || coalesce(md5(pg_get_functiondef(to_regprocedure(s))), 'absent'), '|' order by s)) || ':' ||
  (select count(*) from pg_trigger where tgrelid = 'public.calls'::regclass and tgname = 'zella_calls_recording_plan') || ':' ||
  (select count(*) from pg_trigger where tgrelid = 'public.business_recording_policies'::regclass and tgname = 'zella_recording_provider_deletion_guard') from unnest(array[
  'public.zella_recording_effective(uuid)', 'public.zella_call_greeting(uuid,text)', 'public.zella_assistant_config(uuid)',
  'public.zella_recording_legal_set(uuid,boolean,text,text)', 'public.zella_recording_in_plan(uuid)', 'public.zella_recording_calls_trg()',
  'public.zella_recording_status_body(uuid,boolean)', 'public.zella_business_recording_status(uuid)', 'public.zella_recording_status(uuid,uuid)',
  'public.zella_recording_legal_set(uuid,boolean,text,text,text)', 'public.zella_recording_setting_guard()', 'public.zella_recording_policies(uuid)',
  'public.zella_recording_disclosure_gaps(uuid)', 'public.zella_call_recording_optout(text,uuid)', 'public.zella_call_opening(uuid,text)',
  'public.zella_opening_seconds(uuid)', 'public.zella_language_switch_prompt(uuid)',
  'public.zella_recording_provider_deletion_guard()', 'public.zella_recording_optout_neutralize(uuid)']) s")
  f="$f:$(q "select md5(pg_get_constraintdef(oid)) from pg_constraint where conrelid = 'public.provider_deletions'::regclass and conname = 'provider_deletions_reason_check'")"
  # and the Spanish wording setting (owner, 14 Dec 2026): absent before the file
  f="$f:$(q "select coalesce(to_regclass('public.call_recording_optouts')::text, 'no table')")"
  echo "$f:$(q "select coalesce((select value::text from public.platform_settings where key = 'recording_disclosure_text_es'), 'absent')")"; }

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
plan() { # business, version, tier (the owner's price list v11), plan languages (comma separated, default en)
  q "insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, minutes, texts, emails, team_seats, phone_numbers, locations, languages, idempotency_key, values_hash, catalog_version)
     values ('$1', $2, '$3', 'monthly', 10000, 600, 800, 2500, 5, 1, 1, string_to_array('${4:-en}', ','), 'test-$1-$2', 'test', 'v11')" > /dev/null || bad "plan $3"; }
addon() { # business, status
  q "insert into public.business_addons (business_id, catalog_version, addon_code, quantity, status, starts_at) values ('$1', 'v11', 'call_recordings', 1, '$2', case when '$2' = 'active' then now() - interval '1 day' end)" > /dev/null || bad "add-on $2"; }

CORE=$(biz "Core Salon" beauty-salon en-US "Ava"); plan "$CORE" 1 core
CADD=$(biz "Core Salon With Add On" beauty-salon en-US "Ava"); plan "$CADD" 1 core; addon "$CADD" active
CCHO=$(biz "Core Salon Add On Chosen" beauty-salon en-US "Ava"); plan "$CCHO" 1 core; addon "$CCHO" chosen
NOVA=$(biz "Nova Salon" beauty-salon en-US "Ava"); plan "$NOVA" 1 nova
APEX=$(biz "Apex Fitness" fitness en-US ""); plan "$APEX" 1 apex
CUST=$(biz "Custom Electric" electrical en-US "Max"); plan "$CUST" 1 custom
NONE=$(biz "No Plan Salon" beauty-salon en-US "Ava")
# dental stays not launched (zella_industry_launch_gate, L6), so a new dental business is refused INDUSTRY_NOT_LAUNCHED.
# This one stands for a dental business made before the gate (kept working, DB-5): the gate is off only for this insert.
q "alter table public.businesses disable trigger zella_business_industry_gate_trg" > /dev/null || bad "gate off"
DENT=$(biz "Nova Dental" dental en-US "Ava")
q "alter table public.businesses enable trigger zella_business_industry_gate_trg" > /dev/null || bad "gate on"
plan "$DENT" 1 nova
ESNV=$(biz "Salon Lucia" beauty-salon es-US "Lucía"); plan "$ESNV" 1 nova
ESCO=$(biz "Salon Rosa" beauty-salon es-US "Rosa"); plan "$ESCO" 1 core
SAVD=$(biz "Saved Greeting Salon" beauty-salon en-US "Ava"); plan "$SAVD" 1 nova
FRNV=$(biz "Salon Paris" beauty-salon fr "Amélie"); plan "$FRNV" 1 nova
ENFR=$(biz "Bistro Lyon" beauty-salon en-US "Ava"); plan "$ENFR" 1 nova
# owner, 14 Dec 2026: an English business that also speaks Spanish (its plan includes Spanish), and one that also speaks French
ENES=$(biz "Bistro Bilingue" beauty-salon en-US "Ava"); plan "$ENES" 1 nova en,es
# plans name only English and Spanish (owner decision E2), and since zella_plan_limits_closed the receptionist speaks only
# the languages its plan names, so a French extra is never spoken and the business records in English
ENFX=$(biz "Cafe Trois" beauty-salon en-US "Ava"); plan "$ENFX" 1 nova
# owner, 14 Dec 2026 ("Same thing should happen"): a Spanish first business that also speaks English
ESEN=$(biz "Salon Madrid" beauty-salon es "Carmen"); plan "$ESEN" 1 nova en,es
# CodeAnt on #826: a business whose plan no longer covers an extra language it once chose (the receptionist drops it)
ENDG=$(biz "Downgraded Bistro" beauty-salon en-US "Ava"); plan "$ENDG" 1 nova
q "insert into public.subscriptions (business_id, status) values ('$ENDG', 'active')" > /dev/null || bad "subscription"
q "update public.business_languages set extra_languages = array['es'] where business_id = '$ENES';
   update public.business_languages set extra_languages = array['fr'] where business_id = '$ENFX';
   update public.business_languages set extra_languages = array['en-US'] where business_id = '$ESEN';
   update public.business_languages set extra_languages = array['fr'] where business_id = '$ENDG'" > /dev/null || bad "extra languages"
q "update public.business_languages set greeting = 'Hi, you have reached Saved Greeting Salon. This call is recorded. How can we help?' where business_id = '$SAVD'" > /dev/null
# a French business with the language list's own French opening (as setup saves it)
q "update public.business_languages set greeting = (select g ->> 'greeting' from jsonb_array_elements(public.zella_language_catalog()) g where g ->> 'code' = 'fr') where business_id = '$FRNV'" > /dev/null
# an English business that chose to greet in French with the list's French words (they are its own greeting, not English's default)
q "update public.business_languages set greeting = (select g ->> 'greeting' from jsonb_array_elements(public.zella_language_catalog()) g where g ->> 'code' = 'fr') where business_id = '$ENFR'" > /dev/null
q "insert into public.business_members (business_id, user_id, role, status) values ('$CORE', '$M_OWN', 'owner', 'active'), ('$CORE', '$M_STAFF', 'staff', 'active'), ('$NOVA', '$M_OTHER', 'owner', 'active')" > /dev/null || bad "members"
# the owner's legal approval, in this copy only, through the function the owner uses
EN_SAY="Please note that this call may be recorded and transcribed."; ES_SAY="Le informamos que esta llamada puede ser grabada y transcrita."
approve() { srv "select public.zella_recording_legal_set('$OWNER', $1, '${2:-$EN_SAY}', 'Counsel reviewed the wording')::text" > /dev/null; }
# the five argument call (owner, 14 Dec 2026): approval with the English and the Spanish wording; prints the Spanish wording saved
approve_es() { srv "select public.zella_recording_legal_set('$OWNER', true, '$EN_SAY', '$1', 'Counsel reviewed the Spanish wording') ->> 'disclosure_es'"; }
es_now() { q "select coalesce((select value #>> '{}' from public.platform_settings where key = 'recording_disclosure_text_es'), 'absent')"; }
approve true
eff() { q "select public.zella_recording_effective('$1')"; }
greet() { q "select public.zella_call_greeting('$1', (select greeting from public.business_languages where business_id = '$1'))"; }
EN_REC="Thank you for calling Nova Salon. This is Ava, the AI receptionist. Please note that this call may be recorded and transcribed. How may I assist you today?"
EN_NOREC="Thank you for calling Core Salon. This is Ava, the AI receptionist. How may I assist you today?"
ES_REC="Gracias por llamar a Salon Lucia. Le atiende Lucía, recepcionista de inteligencia artificial. $ES_SAY ¿En qué puedo ayudarle hoy?"
ES_NOREC="Gracias por llamar a Salon Rosa. Le atiende Rosa, recepcionista de inteligencia artificial. ¿En qué puedo ayudarle hoy?"

# ---- before the file (the gap: these must fail)
before=0
[ "$(eff "$NOVA")" = t ] || before=$((before + 1))
[ "$(greet "$NOVA")" = "$EN_REC" ] || before=$((before + 1))
if ! zown_now; then
[ "$before" = 2 ] && ok "before the file: Nova doesn't record and the approved opening isn't used (the gap)" || bad "before ($before of 2 failed)"
fi
base=$(defs)

# ---- apply twice
if ! zown_now; then
out=$("${P[@]}" -d "$DB" -f "$FILE" 2>&1) && ok "the file applies" || { bad "apply: $(echo "$out" | grep -m1 ERROR)"; ZCLAIM_STATUS=1; exit 1; }
d1=$(defs); out=$("${P[@]}" -d "$DB" -f "$FILE" 2>&1) && [ "$(defs)" = "$d1" ] && ok "the file applies again, changing nothing" || bad "second apply: $(echo "$out" | grep -m1 ERROR)"
fi
chk "the Spanish wording setting is added empty" "$(es_now)" ""
# the Spanish wording counsel approved, saved beside the English one (owner, 14 Dec 2026, "Yes spanish as well")
chk "the Spanish wording is saved through zella_recording_legal_set" "$(approve_es "$ES_SAY")" "$ES_SAY"
chk "and kept as saved" "$(es_now)" "$ES_SAY"

# ---- owner, 15 Dec 2026 (D-304): nothing records while Zella Voice can't delete Vapi's copy (vapi_deletion_live off,
# as in production today), and turning a business's recording on is refused then, saving nothing
vapi() { q "update public.platform_settings set value = '$1'::jsonb where key = 'vapi_deletion_live'" > /dev/null || bad "vapi_deletion_live $1"; }
vapi false
chk "Vapi deletion off: Nova does not record" "$(eff "$NOVA")" f
chk "Vapi deletion off: the opening says nothing about recording" "$(greet "$NOVA")" "Thank you for calling Nova Salon. This is Ava, the AI receptionist. How may I assist you today?"
chk "Vapi deletion off: Vapi records nothing" "$(q "select (public.zella_assistant_config('$NOVA') #> '{assistant,artifactPlan}')::text")" '{"transcriptPlan": {"enabled": false}, "recordingEnabled": false}'
chk "Vapi deletion off: turning recording on is refused" "$(srv "select public.zella_recording_policy_set('$OPS', '$DENT', true, 'The practice asked for it')::text" | sed -E 's/^ERROR: +([A-Z_]+).*/\1/')" "RECORDING_NEEDS_PROVIDER_DELETION"
chk "and nothing is saved" "$(q "select count(*) from public.business_recording_policies where business_id = '$DENT'")" 0
chk "turning it off still works" "$(srv "select public.zella_recording_policy_set('$OPS', '$DENT', false, 'Off for now') ->> 'recording_on'")" false
q "delete from public.business_recording_policies where business_id = '$DENT'" > /dev/null
chk "the status says why" "$(srv "select public.zella_recording_status('$OPS', '$NOVA') ->> 'reason'")" provider_deletion_off
vapi true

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
  "Gracias por llamar a Salon Lucia. Soy la recepcionista virtual con inteligencia artificial. $ES_SAY ¿En qué le ayudo?"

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

# ---- the caller asks not to be recorded (owner, 14 Dec 2026, option a; D-294)
ASKED="Not kept. The caller asked not to be recorded."
optout() { srv "select public.zella_call_recording_optout('$1', '$2')::text"; }
served() { q "insert into public.assistant_deliveries (business_id, provider_call_id, outcome) values ('$1', '$2', '${3:-served}')" > /dev/null; }
tools() { q "select coalesce(string_agg(t #>> '{function,name}', ',' order by t #>> '{function,name}'), '') from jsonb_array_elements(public.zella_assistant_config('$1') #> '{assistant,model,tools}') t where t #>> '{function,name}' = 'do_not_record'"; }
chk "recording on: the assistant has the do_not_record tool" "$(tools "$NOVA")" do_not_record
chk "recording off: no do_not_record tool" "$(tools "$CORE")" ""
v=$(q "select t #>> '{function,description}' from jsonb_array_elements(public.zella_assistant_config('$NOVA') #> '{assistant,model,tools}') t where t #>> '{function,name}' = 'do_not_record'")
[[ "$v" == *"asks not to be recorded"* ]] && ok "the tool says when to use it" || bad "tool description: $v"
v=$(optout opt-unknown "$NOVA"); [[ "$v" == *'"status": "not_verified"'* && "$v" == *'"ok": false'* ]] && ok "a call this business was never served is refused" || bad "unknown call: $v"
served "$CADD" opt-other
v=$(optout opt-other "$NOVA"); [[ "$v" == *not_verified* ]] && ok "another business's call is refused" || bad "other business: $v"
served "$NOVA" opt-refused not_ready
v=$(optout opt-refused "$NOVA"); [[ "$v" == *not_verified* ]] && ok "a call that wasn't served this business's assistant is refused" || bad "not served: $v"
call "$CADD" opt-shared null null > /dev/null; served "$NOVA" test-opt-shared
v=$(optout test-opt-shared "$NOVA"); [[ "$v" == *not_verified* ]] && ok "a call already recorded for another business is refused" || bad "shared id: $v"
v=$(optout "" "$NOVA"); [[ "$v" == *not_verified* ]] && ok "no call id: refused" || bad "empty id: $v"
chk "nothing was marked by the refusals" "$(q "select count(*) from public.call_recording_optouts")" 0
# the mark during the call, then the end of call report
served "$NOVA" opt-1
v=$(optout opt-1 "$NOVA"); [[ "$v" == *'"ok": true'* && "$v" == *'"status": "noted"'* && "$v" == *"call them back"* ]] && ok "a served call is marked, and the receptionist offers a call back" || bad "mark: $v"
v=$(optout opt-1 "$NOVA"); [[ "$v" == *'"ok": true'* ]] && ok "marking again is fine" || bad "mark again: $v"
chk "marked once" "$(q "select count(*) from public.call_recording_optouts where provider_call_id = 'opt-1'")" 1
chk "audited once" "$(q "select count(*) from public.audit_logs where action = 'call.recording_optout' and business_id = '$NOVA'")" 1
q "insert into public.calls (business_id, direction, status, external_call_id, recording_url, transcript, summary, started_at, ended_at)
   values ('$NOVA', 'inbound', 'completed', 'opt-1', 'https://recordings.example.com/o1.wav', $LONG, 'Asked about a haircut.', now() - interval '5 minutes', now())" > /dev/null
chk "report after the mark: no transcript kept" "$(q "select transcript from public.calls where external_call_id = 'opt-1'")" "$ASKED"
chk "report after the mark: no call summary kept" "$(q "select summary from public.calls where external_call_id = 'opt-1'")" "$ASKED"
q "update public.calls set summary = 'Wants a haircut on Saturday.' where external_call_id = 'opt-1'" > /dev/null
chk "a summary written later to a marked call is not kept" "$(q "select summary from public.calls where external_call_id = 'opt-1'")" "$ASKED"
chk "report after the mark: no recording link kept" "$(q "select coalesce(recording_url, 'none') from public.calls where external_call_id = 'opt-1'")" none
chk "report after the mark: no AI summary queued from it" "$(q "select count(*) from public.call_insights i join public.calls c on c.id = i.call_id where c.external_call_id = 'opt-1'")" 0
q "update public.calls set transcript = $LONG, recording_url = 'https://recordings.example.com/o1b.wav' where external_call_id = 'opt-1'" > /dev/null
chk "a report sent again: still nothing kept" "$(q "select transcript || ' / ' || coalesce(recording_url, 'none') from public.calls where external_call_id = 'opt-1'")" "$ASKED / none"
# the end of call report first, then the mark
CO2=$(call "$NOVA" opt-2 "'https://recordings.example.com/o2.wav'" "$LONG")
chk "before the mark the transcript is kept, and its AI summary queued" "$(q "select left(transcript, 20) || ' / ' || (select count(*) from public.call_insights where call_id = '$CO2')::text from public.calls where id = '$CO2'")" "Caller: I would like / 1"
v=$(optout opt-2 "$NOVA"); [[ "$v" == *not_verified* ]] && ok "a different call id is not this call" || bad "other id: $v"
v=$(optout test-opt-2 "$NOVA"); [[ "$v" == *'"ok": true'* ]] && ok "a recorded call of this business can be marked" || bad "mark recorded: $v"
chk "mark after the report: the transcript and the recording link are removed" "$(col "$CO2" "transcript || ' / ' || coalesce(recording_url, 'none')")" "$ASKED / none"
chk "mark after the report: the waiting AI summary is removed" "$(q "select count(*) from public.call_insights where call_id = '$CO2'")" 0
# CodeAnt on #826: an AI summary already being made, or made, from a marked call's transcript is not kept either
CO4=$(call "$NOVA" opt-4 null "$LONG"); CO5=$(call "$NOVA" opt-5 null "$LONG")
q "update public.call_insights set status = 'processing', claimed_at = now(), attempts = 1 where call_id = '$CO4';
   update public.call_insights set status = 'done', claimed_at = now(), processed_at = now(), summary = 'Wants a haircut on Saturday.', details = '{\"service\": \"haircut\"}' where call_id = '$CO5'" > /dev/null
optout test-opt-4 "$NOVA" > /dev/null; optout test-opt-5 "$NOVA" > /dev/null
chk "a summary being made when the caller asked: removed" "$(q "select count(*) from public.call_insights where call_id = '$CO4'")" 0
chk "its worker's answer is not saved" "$(srv "select public.zella_save_call_insight('$CO4', '{\"summary\": \"Wants a haircut.\", \"intent\": \"book_appointment\"}')::text")" '{"saved": false, "reason": "not_waiting"}'
chk "a summary already made from the transcript: removed" "$(q "select count(*) from public.call_insights where call_id = '$CO5'")" 0
# the call's summary, an AI summary of the call copied onto it, goes too (D-294; CodeAnt 4921757488); a placeholder,
# so the hourly check for finished calls without a summary doesn't raise an alert for it
chk "mark after the report: the status stays, the call's summary is not kept" "$(col "$CO2" "status || ' / ' || summary")" "completed / $ASKED"
# owner, 15 Dec 2026 (D-304): the AI follow-up tasks and the emergency notice made from the call stay, with no words
# from it; through the request (opt-6) and through a report of a call already marked (opt-7, the calls trigger)
NTASK="Call back requested. The caller asked not to be recorded."
NNOTE="Emergency reported on a call. Details weren't kept at the caller's request."
made() { # call id, summary: as zella_save_call_insight leaves them (done, one task, the emergency notice)
  q "update public.call_insights set status = 'done', claimed_at = now(), processed_at = now(), summary = '$2' where call_id = '$1';
     insert into public.crm_tasks (business_id, kind, title, body, source, entity_id) values ('$NOVA', 'follow_up', 'Call follow up: $2', '$2', 'ai', '$1');
     insert into public.staff_notifications (business_id, kind, severity, title, body, page_key) values ('$NOVA', 'call_insight', 'urgent', 'A call sounded like an emergency', '$2', 'calls')" > /dev/null || bad "made $1"; }
task_of() { q "select title || ' / ' || coalesce(body, '') from public.crm_tasks where entity_id = '$1' and source = 'ai'"; }
note_count() { local v=${1//\'/\'\'}; q "select count(*) from public.staff_notifications where business_id = '$NOVA' and kind = 'call_insight' and body = '$v'"; }
CO6=$(call "$NOVA" opt-6 null "$LONG"); made "$CO6" "Burst pipe in the kitchen at 12 Elm Street"
q "insert into public.staff_notifications (business_id, kind, severity, title, body) values ('$NOVA', 'call_insight', 'urgent', 'A call sounded like an emergency', 'Another call: gas smell')" > /dev/null
optout test-opt-6 "$NOVA" > /dev/null
chk "after the request: the AI follow-up task stays, with no words from the call" "$(task_of "$CO6")" "$NTASK / $NTASK"
chk "after the request: the emergency notice stays, with no words from the call" "$(note_count "$NNOTE") $(note_count "Burst pipe in the kitchen at 12 Elm Street")" "1 0"
chk "another call's notice is unchanged" "$(note_count "Another call: gas smell")" 1
CO7=$(call "$NOVA" opt-7 null "$LONG"); made "$CO7" "Water heater leaking at 4 Oak Road"
q "insert into public.call_recording_optouts (business_id, provider_call_id) values ('$NOVA', 'test-opt-7');
   update public.calls set transcript = $LONG where id = '$CO7'" > /dev/null
chk "a report of a marked call: its task keeps no words from the call" "$(task_of "$CO7")" "$NTASK / $NTASK"
chk "a report of a marked call: its emergency notice keeps no words from the call" "$(note_count "Water heater leaking at 4 Oak Road")" 0

# an unmarked call of the same business is unchanged
CO3=$(call "$NOVA" opt-3 "'https://recordings.example.com/o3.wav'" "$LONG")
chk "an unmarked call keeps its transcript and recording link" "$(col "$CO3" "left(transcript, 20) || ' / ' || recording_url")" "Caller: I would like / https://recordings.example.com/o3.wav"
# Vapi's own copy goes straight away once the call has ended (owner, 14 Dec 2026), through the provider deletion queue
pd() { q "select coalesce(string_agg(reason || ':' || status, ',' order by reason), 'none') from public.provider_deletions where external_id = '$1'"; }
chk "Vapi's copy of the call marked during it is queued for deletion once it ended" "$(pd opt-1)" "caller_opt_out:queued"
chk "Vapi's copy of the call marked after its report is queued for deletion" "$(pd test-opt-2)" "caller_opt_out:queued"
chk "an unmarked call is not queued" "$(pd test-opt-3)" none
served "$NOVA" opt-live; optout opt-live "$NOVA" > /dev/null
chk "a call still going on is not queued yet" "$(pd opt-live)" none
vapi false
chk "nothing is sent while vapi_deletion_live is off" "$(srv "select public.zella_provider_deletions_claim(20)::text")" "[]"
vapi true
v=$(q "insert into public.provider_deletions (provider, object_kind, external_id, reason) values ('vapi', 'call', 'x-bad-reason', 'whatever')"); [[ "$v" == *provider_deletions_reason_check* ]] && ok "the deletion reasons are still checked" || bad "reason check: $v"

# a report and a request not to be recorded at the same moment (CodeAnt on #826): whichever commits first, nothing is kept
served "$NOVA" race-1; served "$NOVA" race-2
( "${P[@]}" -d "$DB" -c "begin" -c "insert into public.calls (business_id, direction, status, external_call_id, recording_url, transcript, started_at, ended_at)
    values ('$NOVA', 'inbound', 'completed', 'race-1', 'https://recordings.example.com/r1.wav', $LONG, now() - interval '5 minutes', now())" -c "select pg_sleep(2.5)" -c "commit" > /dev/null 2>&1 ) &
racer=$!; sleep 1; optout race-1 "$NOVA" > /dev/null; wait "$racer"
chk "a request made while the report is being saved: nothing kept" "$(q "select transcript || ' / ' || coalesce(recording_url, 'none') from public.calls where external_call_id = 'race-1'")" "$ASKED / none"
( "${P[@]}" -d "$DB" -c "begin" -c "set role service_role" -c "select public.zella_call_recording_optout('race-2', '$NOVA')" -c "select pg_sleep(2.5)" -c "commit" > /dev/null 2>&1 ) &
racer=$!; sleep 1
q "insert into public.calls (business_id, direction, status, external_call_id, recording_url, transcript, started_at, ended_at)
   values ('$NOVA', 'inbound', 'completed', 'race-2', 'https://recordings.example.com/r2.wav', $LONG, now() - interval '5 minutes', now())" > /dev/null; wait "$racer"
chk "a report saved while the request is being saved: nothing kept" "$(q "select transcript || ' / ' || coalesce(recording_url, 'none') from public.calls where external_call_id = 'race-2'")" "$ASKED / none"
chk "both are queued for deletion at Vapi" "$(pd race-1)$(pd race-2)" "caller_opt_out:queuedcaller_opt_out:queued"

# a report updating the call (its row locked first) while the request not to be recorded is saved: neither waits on
# the other in reverse, so no deadlock, and nothing is kept (CodeAnt 4921757470)
served "$NOVA" dl-1
q "insert into public.calls (business_id, direction, status, external_call_id, recording_url, transcript, started_at, ended_at)
   values ('$NOVA', 'inbound', 'completed', 'dl-1', 'https://recordings.example.com/d1.wav', $LONG, now() - interval '5 minutes', now())" > /dev/null
dlog=$(mktemp)
( "${P[@]}" -d "$DB" -c "begin" -c "select 1 from public.calls where external_call_id = 'dl-1' for update" -c "select pg_sleep(1.5)" \
    -c "update public.calls set transcript = $LONG || ' Again.' where external_call_id = 'dl-1'" -c "commit" > "$dlog" 2>&1 ) &
racer=$!; sleep 0.5
v=$("${P[@]}" -d "$DB" -c "set role service_role" -c "select public.zella_call_recording_optout('dl-1', '$NOVA')::text" 2>&1); wait "$racer"
[[ "$v$(cat "$dlog")" != *deadlock* && "$v" == *noted* ]] && ok "a report holding the call and a request at the same moment: no deadlock" || bad "deadlock: $(echo "$v $(cat "$dlog")" | grep -m1 -E 'ERROR|deadlock')"
rm -f "$dlog"
chk "and nothing of that call is kept" "$(q "select transcript || ' / ' || coalesce(recording_url, 'none') from public.calls where external_call_id = 'dl-1'")" "$ASKED / none"

# the request saved during the call (its row there, nothing kept yet) and the end of call report at the same moment:
# the report waits for the request, then sees the mark
served "$NOVA" dl-2
q "insert into public.calls (business_id, direction, status, external_call_id, started_at) values ('$NOVA', 'inbound', 'answered', 'dl-2', now() - interval '5 minutes')" > /dev/null
( "${P[@]}" -d "$DB" -c "begin" -c "set role service_role" -c "select public.zella_call_recording_optout('dl-2', '$NOVA')" -c "select pg_sleep(1.5)" -c "commit" > /dev/null 2>&1 ) &
racer=$!; sleep 0.5
q "update public.calls set transcript = $LONG, recording_url = 'https://recordings.example.com/d2.wav', summary = 'Asked about a haircut.', status = 'completed', ended_at = now() where external_call_id = 'dl-2'" > /dev/null; wait "$racer"
chk "a report saved while a request made during the call is being saved: nothing kept" "$(q "select transcript || ' / ' || coalesce(recording_url, 'none') || ' / ' || summary from public.calls where external_call_id = 'dl-2'")" "$ASKED / none / $ASKED"

# a call that ended before the opening finished keeps nothing (owner, 14 Dec 2026): the opening at 2 words a second
chk "the opening's length: $EN_REC at 2 words a second" "$(q "select public.zella_opening_seconds('$NOVA')")" 14
short() { # business, id, seconds, direction
  q "insert into public.calls (business_id, direction, status, external_call_id, recording_url, transcript, started_at, ended_at, duration_seconds)
     values ('$1', '${4:-inbound}', 'completed', '$2', 'https://recordings.example.com/$2.wav', $LONG, now() - interval '$3 seconds', now(), $3) returning id" | head -1; }
CS1=$(short "$NOVA" short-1 10)
chk "a 10 second call (opening 14 seconds): no transcript or recording link kept" "$(col "$CS1" "transcript || ' / ' || coalesce(recording_url, 'none')")" "Not kept. The call ended before the opening finished. / none"
chk "its Vapi copy is queued for deletion straight away" "$(pd short-1)" "opening_not_finished:queued"
chk "no AI summary from it" "$(q "select count(*) from public.call_insights where call_id = '$CS1'")" 0
CS6=$(q "insert into public.calls (business_id, direction, status, external_call_id, transcript, summary, started_at, ended_at, duration_seconds)
     values ('$NOVA', 'inbound', 'completed', 'short-6', $LONG, 'Asked about a haircut.', now() - interval '8 seconds', now(), 8) returning id" | head -1)
chk "a call cut short keeps no call summary either" "$(col "$CS6" summary)" "Not kept. The call ended before the opening finished."
# one with neither a transcript nor a recording link kept: Vapi's copy still goes (CodeAnt 4921040031)
v=$(q "insert into public.calls (business_id, direction, status, external_call_id, from_number, started_at, ended_at, duration_seconds)
   values ('$NOVA', 'inbound', 'completed', 'short-7', '+15125550187', now() - interval '5 seconds', now(), 5) returning external_call_id")
[ "$v" = "short-7" ] || bad "the call cut short with nothing kept could not be saved (setup): $v"
chk "a call cut short with nothing kept: its Vapi copy is still queued for deletion" "$(pd short-7)" "opening_not_finished:queued"
CS2=$(short "$NOVA" short-2 14)
chk "a call as long as the opening keeps its transcript" "$(col "$CS2" "left(transcript, 20)")" "Caller: I would like"
chk "and is not queued" "$(pd short-2)" none
CS3=$(short "$NOVA" short-3 5 outbound)
chk "a call Zella Voice placed is not measured against the inbound opening" "$(col "$CS3" "left(transcript, 20)")" "Caller: I would like"
CS4=$(q "insert into public.calls (business_id, direction, status, external_call_id, transcript, started_at) values ('$NOVA', 'inbound', 'answered', 'short-4', $LONG, now() - interval '3 seconds') returning id" | head -1)
chk "a call still going on is not cut short" "$(col "$CS4" "left(transcript, 20)")" "Caller: I would like"
q "update public.calls set ended_at = now(), duration_seconds = 6, status = 'completed' where id = '$CS4'" > /dev/null
chk "when it ends 6 seconds in, nothing is kept" "$(col "$CS4" "transcript || ' / ' || coalesce(recording_url, 'none')")" "Not kept. The call ended before the opening finished. / none"
CS5=$(q "insert into public.calls (business_id, direction, status, external_call_id, transcript, ended_at) values ('$NOVA', 'inbound', 'completed', 'short-5', $LONG, now()) returning id" | head -1)
chk "a call of unknown length keeps its transcript" "$(col "$CS5" "left(transcript, 20)")" "Caller: I would like"
v=$(q "select string_agg(new_data::text || coalesce(old_data::text, ''), ' ') from public.audit_logs where action = 'call.recording_optout'")
[[ "$v" != *Caller* && "$v" != *recordings.example.com* && "$v" != *haircut* ]] && ok "the audit has no call content" || bad "audit content: $v"
chk "the audit says what happened" "$(q "select string_agg((new_data ->> 'removed_from_call') , ',' order by created_at) from public.audit_logs where action = 'call.recording_optout' and new_data ->> 'provider_call_id' in ('opt-1', 'test-opt-2')")" "false,true"
for role in authenticated anon; do
  v=$("${P[@]}" -d "$DB" -c "set role $role" -c "select public.zella_call_recording_optout('opt-1', '$NOVA')" 2>&1 | tail -1)
  [[ "$v" == *"permission denied"* ]] && ok "$role can't mark a call" || bad "$role optout $v"
  v=$("${P[@]}" -d "$DB" -c "set role $role" -c "select count(*) from public.call_recording_optouts" 2>&1 | tail -1)
  [[ "$v" == *"permission denied"* ]] && ok "$role can't read the marks" || bad "$role marks $v"
done
chk "the platform read says calls follow the policy" "$(srv "select public.zella_recording_policies('$OPS') ->> 'live_call_path'")" true

# ---- legal approval
approve false
chk "legal approval withdrawn: nobody records" "$(eff "$NOVA")$(eff "$CADD")$(eff "$DENT")" fff
approve true
chk "approved again: the plan and each business's own choice apply again" "$(eff "$NOVA")$(eff "$CADD")$(eff "$DENT")$(eff "$CUST")" tttf

# owner, 14 Dec 2026: callers hear the wording counsel approved, in every language, never a fixed sentence
approve true "Calls are recorded and transcribed, as counsel approved."
chk "English: the approved wording as saved" "$(greet "$NOVA")" \
  "Thank you for calling Nova Salon. This is Ava, the AI receptionist. Calls are recorded and transcribed, as counsel approved. How may I assist you today?"
chk "the four argument call leaves the Spanish wording as saved" "$(es_now)" "$ES_SAY"
chk "Spanish: the Spanish wording as saved, never the English one" "$(greet "$ESNV")" "$ES_REC"
chk "a saved greeting: the approved wording as saved" "$(greet "$SAVD")" \
  "Hi, you have reached Saved Greeting Salon. I'm the AI receptionist. Calls are recorded and transcribed, as counsel approved. How can we help?"
# no approved wording saved: nothing records, and no recording sentence is made up
q "select set_config('zella.recording_legal', 'on', false); update public.platform_settings set value = '\"\"'::jsonb where key = 'recording_disclosure_text'" > /dev/null
chk "no approved wording: nobody records" "$(eff "$NOVA")$(eff "$ESNV")" ff
chk "no approved wording: English says nothing about recording" "$(greet "$NOVA")" \
  "Thank you for calling Nova Salon. This is Ava, the AI receptionist. How may I assist you today?"
chk "no approved wording: Vapi records nothing" "$(q "select (public.zella_assistant_config('$NOVA') #> '{assistant,artifactPlan}')::text")" '{"transcriptPlan": {"enabled": false}, "recordingEnabled": false}'
approve true

# ---- English and Spanish wording (owner, 14 Dec 2026, "Yes spanish as well"): wording for every language spoken
ENES_REC="Thank you for calling Bistro Bilingue. This is Ava, the AI receptionist. $EN_SAY How may I assist you today?"
ENES_NOREC="Thank you for calling Bistro Bilingue. This is Ava, the AI receptionist. How may I assist you today?"
chk "English and Spanish business, both wordings saved: on" "$(eff "$ENES")" t
chk "English and Spanish business: an English call hears the English wording" "$(greet "$ENES")" "$ENES_REC"
chk "a business that chose French as an extra: its plan names no French, the receptionist speaks English, so it records" "$(eff "$ENFX")" t
# CodeAnt on #826: the languages the receptionist really speaks (zella_business_language_plan, within the plan's allowance)
chk "a French extra the plan no longer covers (one language): the receptionist doesn't speak it, so it records" "$(eff "$ENDG")" t
plan "$ENDG" 2 nova en,es
chk "a plan of two languages without French: the receptionist still doesn't speak it, so it records" "$(eff "$ENDG")" t
plan "$ENDG" 3 nova
chk "a French business: off, even with both wordings saved" "$(eff "$FRNV")" f
fr=$(greet "$FRNV"); [[ "$fr" != *"$EN_SAY"* && "$fr" != *"$ES_SAY"* ]] && ok "a French business hears no recording sentence" || bad "French recording sentence: $fr"
chk "the Spanish wording can be cleared" "$(approve_es "")" ""
chk "no Spanish wording: an English and Spanish business doesn't record" "$(eff "$ENES")" f
chk "no Spanish wording: its opening says nothing about recording" "$(greet "$ENES")" "$ENES_NOREC"
chk "no Spanish wording: Vapi records nothing and keeps no transcript for it" "$(cfg "$ENES")" '{"transcriptPlan": {"enabled": false}, "recordingEnabled": false}'
chk "no Spanish wording: a Spanish business doesn't record" "$(eff "$ESNV")" f
chk "no Spanish wording: the Spanish opening says nothing about recording" "$(greet "$ESNV")" \
  "Gracias por llamar a Salon Lucia. Le atiende Lucía, recepcionista de inteligencia artificial. ¿En qué puedo ayudarle hoy?"
chk "no Spanish wording: an English only business still records with the English wording" "$(eff "$NOVA")" t
chk "no Spanish wording: the English only opening is unchanged" "$(greet "$NOVA")" "$EN_REC"
v=$(srv "select public.zella_recording_status('$OPS', '$ENES')::text")
[[ "$v" == *'"reason": "no_disclosure_for_language"'* && "$v" == *'"languages_without_disclosure": ["es"]'* && "$v" == *'"disclosure_es": ""'* ]] \
  && ok "the admin read says why: no Spanish wording" || bad "admin ENES $v"
chk "the Spanish wording saved again" "$(approve_es "$ES_SAY")" "$ES_SAY"
# a caller who switches to Spanish part way (owner, 14 Dec 2026): the Spanish opening, then the call goes on in Spanish
prompt() { q "select public.zella_assistant_config('$1') #>> '{assistant,model,messages,0,content}'"; }
ES_SWITCH="Gracias por llamar a Bistro Bilingue. Le atiende Ava, recepcionista de inteligencia artificial. $ES_SAY ¿En qué puedo ayudarle hoy?"
v=$(prompt "$ENES"); [[ "$v" == *"say exactly this once: \"$ES_SWITCH\" Then carry on in Spanish"* ]] && ok "English and Spanish business: the switch to Spanish says the Spanish opening with the Spanish recording wording" || bad "switch prompt: ${v: -700}"
v=$(prompt "$NOVA"); [[ "$v" != *"Gracias por llamar"* && "$v" != *"$ES_SAY"* ]] && ok "an English only business has no Spanish opening" || bad "english only prompt has Spanish"
v=$(prompt "$ESNV"); [[ "$v" != *"switches to Spanish"* ]] && ok "a Spanish business already opens in Spanish: no switch line" || bad "spanish business switch"
srv "select public.zella_recording_policy_set('$OPS', '$ENES', false, 'Off for the switch test')" > /dev/null
v=$(prompt "$ENES"); [[ "$v" == *"Gracias por llamar a Bistro Bilingue. Le atiende Ava, recepcionista de inteligencia artificial. ¿En qué puedo ayudarle hoy?"* && "$v" != *"$ES_SAY"* ]] \
  && ok "recording off: the Spanish opening without any recording wording" || bad "switch prompt off: ${v: -400}"
q "delete from public.business_recording_policies where business_id = '$ENES'" > /dev/null
chk "the switch test put the business back on" "$(eff "$ENES")" t
# the same in reverse (owner, "Same thing should happen"): a Spanish first business whose caller switches to English
EN_SWITCH="Thank you for calling Salon Madrid. This is Carmen, the AI receptionist. $EN_SAY How may I assist you today?"
chk "a Spanish first business that also speaks English records" "$(eff "$ESEN")" t
v=$(prompt "$ESEN"); [[ "$v" == *"If the caller switches to English after the opening, before going on in English say exactly this once: \"$EN_SWITCH\" Then carry on in English"* && "$v" != *"switches to Spanish"* ]] \
  && ok "Spanish and English business: the switch to English says the English opening with the English recording wording" || bad "english switch prompt: ${v: -700}"
srv "select public.zella_recording_policy_set('$OPS', '$ESEN', false, 'Off for the switch test')" > /dev/null
v=$(prompt "$ESEN"); [[ "$v" == *"\"Thank you for calling Salon Madrid. This is Carmen, the AI receptionist. How may I assist you today?\" Then carry on in English"* && "$v" != *"$EN_SAY"* ]] \
  && ok "recording off: the English opening without any recording wording" || bad "english switch prompt off: ${v: -400}"
q "delete from public.business_recording_policies where business_id = '$ESEN'" > /dev/null
v=$(prompt "$ESNV"); [[ "$v" != *"switches to English"* && "$v" != *"switches to Spanish"* ]] && ok "a Spanish only business has no switch line" || bad "spanish only switch"
v=$(prompt "$ENES"); [[ "$v" == *"switches to Spanish"* && "$v" != *"switches to English"* ]] && ok "the English first business still gets only the Spanish line" || bad "english first after reverse"
chk "the audit keeps the Spanish wording before and after" \
  "$(q "select (old_data ->> 'disclosure_es') || ' / ' || (new_data ->> 'disclosure_es') from public.audit_logs where action = 'platform.recording_legal_set' order by created_at desc limit 1")" " / $ES_SAY"
for stmt in "update public.platform_settings set value = '\"Grabamos.\"'::jsonb where key = 'recording_disclosure_text_es'" \
            "delete from public.platform_settings where key = 'recording_disclosure_text_es'" \
            "update public.platform_settings set key = 'recording_disclosure_text_es_old' where key = 'recording_disclosure_text_es'"; do
  v=$(q "$stmt"); [[ "$v" == *RECORDING_SETTING_OWNER_ONLY* ]] && ok "a direct write to the Spanish wording is refused (${stmt:0:30})" || bad "direct write ${stmt:0:60}: $v"
done
v=$(q "insert into public.platform_settings (key, value) values ('recording_disclosure_text_es', '\"x\"') on conflict (key) do update set value = excluded.value")
[[ "$v" == *RECORDING_SETTING_OWNER_ONLY* ]] && ok "a direct insert of the Spanish wording is refused" || bad "direct insert: $v"
chk "the Spanish wording is unchanged by the refused writes" "$(es_now)" "$ES_SAY"
v=$(srv "select public.zella_recording_legal_set('$SUPPORT', true, '$EN_SAY', 'Otro texto', 'Not an owner')")
[[ "$v" == *OWNER_REQUIRED* ]] && ok "only an owner saves the Spanish wording" || bad "non owner: $v"
chk "the platform read shows both wordings" "$(srv "select (public.zella_recording_policies('$OPS') ->> 'disclosure') || ' / ' || (public.zella_recording_policies('$OPS') ->> 'disclosure_es')")" "$EN_SAY / $ES_SAY"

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
v=$(srv "select public.zella_recording_status('$OPS', '$ENES')::text")
[[ "$v" == *"\"disclosure\": \"$EN_SAY\""* && "$v" == *"\"disclosure_es\": \"$ES_SAY\""* ]] && ok "the admin read shows the Spanish wording for a plan with Spanish" || bad "admin ENES $v"
v=$(srv "select public.zella_recording_status('$OPS', '$DENT')::text")
[[ "$v" == *"\"disclosure\": \"$EN_SAY\""* && "$v" != *disclosure_es* ]] && ok "the admin read shows only the English wording for a plan without Spanish" || bad "admin DENT $v"
v=$(st "$M_OTHER" "$NOVA"); [[ "$v" == *"\"disclosure\": \"$EN_SAY\""* && "$v" != *disclosure_es* ]] && ok "the CRM read shows no Spanish wording for a plan without Spanish" || bad "crm NOVA $v"
q "insert into public.business_members (business_id, user_id, role, status) values ('$ENES', '$M_STAFF', 'staff', 'active')" > /dev/null
v=$(st "$M_STAFF" "$ENES"); [[ "$v" == *"\"disclosure_es\": \"$ES_SAY\""* ]] && ok "the CRM read shows the Spanish wording for a plan with Spanish" || bad "crm ENES $v"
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
if ! zown_now; then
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

# an archived definition changed since: refused, never executed (CodeAnt 4921390861)
. "$REPO/tests/lib/rollback_archive_missing.sh"
rollback_archive_changed_check "$RB" zella_recording_per_plan 'public.zella_call_greeting(uuid,text)'
rollback_drift_without_archive_check "$RB" zella_recording_per_plan 'public.zella_call_greeting(uuid,text)'
rollback_archive_row_missing_check "$RB" zella_recording_per_plan 'public.zella_call_greeting(uuid,text)' 'public.zella_recording_effective(uuid)'
chk "nothing undone with one archived function missing" "$(defs)" "$pre"
chk "nothing undone from a changed archive" "$(defs)" "$pre"

# ---- rollback (the Spanish wording cleared first: the setting this file added goes only while it is empty)
chk "the Spanish wording cleared before the rollback" "$(approve_es "")" ""
out=$("$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1) && ok "rolls back" || bad "rollback: $(echo "$out" | grep -m1 ERROR)"
out=$("$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1) && ok "rolls back again" || bad "second rollback: $(echo "$out" | grep -m1 ERROR)"
# 11 requests: the 7 above, dl-1 and dl-2 (the two at the same moment as a report), opt-6 and opt-7
chk "the rollback keeps the callers' requests not to be recorded (DB-4)" "$(q "select count(*) from public.call_recording_optouts")" 11
q "drop table public.call_recording_optouts" > /dev/null
# 14 deletions: the 8 above, and short-6, short-7, dl-1, dl-2, opt-6 and opt-7
chk "the rollback keeps the deletion reasons while a deletion uses them (DB-4)" "$(q "select count(*) from public.provider_deletions where reason in ('caller_opt_out', 'opening_not_finished')")" 14
q "delete from public.provider_deletions where reason in ('caller_opt_out', 'opening_not_finished')" > /dev/null
out=$("$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1) && ok "rolls back once they are gone" || bad "rollback after deletions: $(echo "$out" | grep -m1 ERROR)"
chk "after the rollback every definition is exactly as before" "$(defs)" "$base"
chk "after the rollback the archive is empty for this file" "$(q "select count(*) from public.zella_function_archive where migration = 'zella_recording_per_plan'")" 0
out=$("${P[@]}" -d "$DB" -f "$FILE" 2>&1) && [ "$(defs)" = "$d1" ] && ok "applies again after the rollback" || bad "reapply: $(echo "$out" | grep -m1 ERROR)"
# saved Spanish wording is never deleted by the rollback: the setting stays (nothing that remains reads it), all else exact
approve_es "$ES_SAY" > /dev/null
chk "a new copy has no marks" "$(q "select count(*) from public.call_recording_optouts")" 0
out=$("$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1) && ok "rolls back with Spanish wording saved" || bad "rollback with wording: $(echo "$out" | grep -m1 ERROR)"
chk "the rollback keeps saved Spanish wording, every definition exact" "$(defs)" "${base%:absent}:\"$ES_SAY\""
q "select set_config('zella.recording_legal', 'on', false); delete from public.platform_settings where key = 'recording_disclosure_text_es'" > /dev/null
chk "with that setting removed by hand, exactly as before" "$(defs)" "$base"

# a caller's request committed while the rollback waits is seen and kept, never dropped with the table (CodeAnt on #826)
"${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 || bad "reapply for the in flight check"
( "${P[@]}" -d "$DB" -c "begin" -c "insert into public.call_recording_optouts (business_id, provider_call_id) values ('$NOVA', 'in-flight-1')" -c "select pg_sleep(2.5)" -c "commit" > /dev/null 2>&1 ) &
inflight=$!; sleep 1
"$REPO/sql/rollback/run.sh" "$RB" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q > /dev/null 2>&1 || bad "rollback with a request in flight"
wait "$inflight"
chk "a request committed while the rollback waits is kept" "$(q "select count(*) from public.call_recording_optouts where provider_call_id = 'in-flight-1'")" 1
fi
q "drop table if exists public.call_recording_optouts" > /dev/null

echo; [ $fails = 0 ] && echo "ALL PASSED" || echo "$fails FAILED"
ZCLAIM_STATUS=$fails; exit $fails
