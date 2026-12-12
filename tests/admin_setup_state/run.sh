#!/bin/bash
# The Setup builder's one read (sql/zella_admin_setup_state.sql):
#   zella_admin_setup_state(p_business_id uuid)   every setup step's saved values, the progress, the readiness ladder
#                                                  and the go-live checks of one business, read only
# Who may read it, that it shows one business only (TEN-7, NN-1), what it never shows, the go-live checks against the
# rules setup_finish uses, apply / rollback / drift, and its speed among 1,000 businesses.
# Isolated server only (tests/lib/build_live.sh); never production (QA-1). Fake data only (SEC-4).
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# a run-unique database by default, dropped when the run ends; one named in ZT_DB is the caller's and is kept
# (a fixed default name let two runs drop each other's database: CodeAnt on #776, the 7 Dec zella_fixc lesson)
DROP_DB_AT_END=""   # never inherited: only a name this run makes up is dropped (CodeAnt on #776)
if [ -n "${ZT_DB:-}" ]; then DB=$ZT_DB; else
  DB=zt_admin_setup_state_$$_$RANDOM
  DROP_DB_AT_END=1
fi
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1   # this shell too: no PGHOSTADDR reaches psql below
# dropped at the end only once the guard has confirmed the isolated test server, and only a name this run made up
# ... and only the very database this run built: its OID is recorded after each build (DB_OID), and one that
# no longer has it is left alone (CodeAnt on #776)
zdb_oid() { psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "select oid from pg_database where datname = '$DB'" 2> /dev/null; }
zdrop_own() { local o; o=$(zdb_oid); { [ -n "$o" ] && [ "$o" = "${DB_OID:-}" ]; } || return 0
  psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists \"$DB\" with (force)" > /dev/null 2>&1 \
    || { echo "FAIL cleanup: $DB could not be dropped; drop it by this exact name"; return 1; }; }
DB_OID=""
[ -n "${DROP_DB_AT_END:-}" ] && trap 'rc=$?; zdrop_own || rc=1; exit $rc' EXIT   # a failed drop fails the run
"$REPO/tests/lib/build_live.sh" "$DB" --until zella_admin_setup_state || exit 1   # applied 9 Dec (sql/MANIFEST): the state just before it
DB_OID=$(zdb_oid)
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
q() { "${P[@]}" -c "$1"; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_admin_setup_state.sql"; RB="$REPO/sql/rollback/zella_admin_setup_state_rollback.sql"
q "truncate public.industries cascade" > /dev/null 2>&1
"$REPO/tests/fixtures/load_reference.sh" "$DB" > /dev/null || { echo "FAIL reference industries"; exit 1; }
fns() { q "select count(*) from pg_proc where proname in ('zella_admin_setup_state', 'zella_admin_setup_resume')"; }   # the read and the list's resume read

# apply, again, roll back, again, apply again
[ "$(fns)" = 0 ] || bad "a clean database to start with"
"${P[@]}" -f "$F" > /dev/null && [ "$(fns)" = 2 ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
"${P[@]}" -f "$F" > /dev/null && [ "$(fns)" = 2 ] && ok "applies again" || bad "second apply"
"${P[@]}" -f "$RB" > /dev/null && [ "$(fns)" = 0 ] && ok "rollback removes it" || bad "rollback"
"${P[@]}" -f "$RB" > /dev/null && [ "$(fns)" = 0 ] && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null && [ "$(fns)" = 2 ] && ok "applies again after the rollback" || bad "re-apply"
[ "$(q "select provolatile::text || prosecdef::text || array_to_string(proconfig, ',') from pg_proc where proname = 'zella_admin_setup_state'")" = "struesearch_path=public" ] \
  && ok "stable (reads only), security definer, search_path pinned (SEC-5)" || bad "function flags"

# people: 1 a Zella Voice owner, 2 a support admin without businesses.view, 3 business A's owner (member, not an admin),
# 4 a signed in user who isn't an admin, 5 a read only admin with businesses.view only, 6 business B's staff member
U=c6000000-0000-0000-0000-00000000000
q "insert into auth.users (id, email, invited_at) values ('${U}1','admin@state.test',now()), ('${U}2','support@state.test',now()),
   ('${U}3','owner@state.test',now()), ('${U}4','someone@state.test',now()), ('${U}5','viewer@state.test',now()), ('${U}6','staff@state.test',now())" > /dev/null
q "insert into public.platform_admins (user_id, role) values ('${U}1','zella_owner'), ('${U}2','support_admin'), ('${U}5','read_only_admin')" > /dev/null
q "delete from public.platform_role_permissions where role in ('support_admin','read_only_admin');
   insert into public.platform_role_permissions (role, permission) values ('support_admin','support.manage'), ('read_only_admin','businesses.view')" > /dev/null
as() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '${U}$1', 'role', 'authenticated', 'aal', '${3:-aal2}')::text, true);
  set local role authenticated; $2; commit;" 2>&1 | grep -v '^{"sub"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | head -1; }
st() { as "${3:-1}" "select public.zella_admin_setup_state('$1') #>> '{$2}'"; }

# two businesses with the same kinds of setup data: A (dental, being set up) and B (beauty salon, the other tenant)
DEN=$(q "select id from public.industries where slug='dental'"); SAL=$(q "select id from public.industries where slug='beauty-salon'")
mk() { q "insert into public.businesses (name, industry_id, onboarding_status, setup_data, inbound_email_token)
  values ('$1', '$2', '$3', '$4'::jsonb, 'secret-token-$1') returning id" | head -1; }
BA=$(mk 'Alpha Dental' "$DEN" ai_setup '{"owner":{"phone":"+15555550101"},"operations":{"appointments":true},"integrations":{"phone":{"mode":"call_forwarding","forward_from":"(555) 555-0199"}}}')
BB=$(mk 'Beta Salon' "$SAL" active '{"owner":{"phone":"+15555550202"}}')
q "insert into public.business_members (business_id, user_id, role, status) values ('$BA','${U}3','owner','active'), ('$BB','${U}6','staff','active')" > /dev/null
for B in "$BA" "$BB"; do
  AG=$(q "insert into public.ai_agents (business_id, name, agent_type, status) values ('$B', 'Receptionist', 'receptionist', 'paused') returning id" | head -1)
  q "insert into public.ai_agent_configs (agent_id, business_id, personality, knowledge_base, escalation_rules) values ('$AG', '$B', 'friendly', '{\"about\":\"About $B\"}', '{}')" > /dev/null
done
q "insert into public.staff_members (business_id, name, email, sort_order) values ('$BA','Ann Alpha','ann@alpha.test',0), ('$BA','Al Alpha','al@alpha.test',1),
   ('$BB','Bea Beta','bea@beta.test',0)" > /dev/null
q "insert into public.staff_members (business_id, name, is_active) values ('$BA','Gone Alpha',false)" > /dev/null
q "insert into public.business_hours (business_id, weekday, opens, closes) values ('$BB',1,'09:00','17:00'), ('$BB',2,'09:00','17:00')" > /dev/null
doc() { q "insert into public.business_verification_documents (business_id, kind, file_path, file_name, mime_type, size_bytes, status)
  values ('$1', '$2', '$1/$2/$3', '$3', 'application/pdf', 100, '$4') returning id" | head -1; }
doc "$BA" business_registration a-reg-old.pdf replaced > /dev/null
A_REG=$(doc "$BA" business_registration a-reg.pdf pending_review)
doc "$BA" owner_identity a-id.pdf rejected > /dev/null
doc "$BB" business_registration b-reg.pdf verified > /dev/null; doc "$BB" owner_identity b-id.pdf verified > /dev/null
q "insert into public.business_invitations (business_id, email, owner_name, status, role, invited_by) values ('$BB', 'owner@beta.test', 'Bea', 'accepted', 'owner', '${U}1')" > /dev/null
q "insert into public.provisioning_steps (business_id, step, status) values ('$BA', 'modules', 'done'), ('$BA', 'receptionist', 'failed'), ('$BB', 'finish', 'done')" > /dev/null
q "insert into public.spam_settings (business_id, repeat_call_limit, updated_by) values ('$BB', 9, '${U}1')" > /dev/null
q "insert into public.automations (business_id, name, trigger_type, status) values ('$BA', 'Alpha reminder', 'appointment_reminder', 'paused'), ('$BB', 'Beta reminder', 'appointment_reminder', 'active')" > /dev/null

# ---- who may read it (TEN-7, SEC-6, SEC-9)
[ "$(st "$BA" businessId 4)" = NOT_ALLOWED ] && ok "a signed in user who isn't an admin is refused" || bad "non admin: $(st "$BA" businessId 4)"
[ "$(st "$BA" businessId 3)" = NOT_ALLOWED ] && ok "business A's own owner is refused (members never get the admin read)" || bad "business owner"
[ "$(st "$BA" businessId 6)" = NOT_ALLOWED ] && ok "business B's staff member is refused for business A" || bad "other tenant staff"
[ "$(st "$BB" businessId 6)" = NOT_ALLOWED ] && ok "business B's staff member is refused for business B too" || bad "own staff"
[ "$(st "$BA" businessId 2)" = NOT_ALLOWED ] && ok "an admin role without businesses.view is refused" || bad "support admin: $(st "$BA" businessId 2)"
[ "$(as 1 "select public.zella_admin_setup_state('$BA')" aal1)" = MFA_REQUIRED ] && ok "an admin without two step sign in is refused" || bad "aal1"
[ "$(st "$BA" businessId 5)" = "$BA" ] && ok "a read only admin with businesses.view may read it (the permission of setup_load)" || bad "viewer: $(st "$BA" businessId 5)"
[ -n "$(st "$BA" readiness,state 5)" ] && ok "a read only admin gets the readiness ladder too (zella_business_readiness admits businesses.view)" || bad "viewer readiness: $(st "$BA" readiness 5)"
[ "$(as 1 "select public.zella_admin_setup_state('c6ffffff-0000-0000-0000-000000000000')")" = NOT_FOUND ] && ok "an unknown business: NOT_FOUND" || bad "not found"
PRIV=$(q "select string_agg(has_function_privilege(r, 'public.zella_admin_setup_state(uuid)', 'execute')::text, ',' order by r) from unnest(array['anon','public']) r")
[ "$PRIV" = "false,false" ] && ok "signed out callers can't run it" || bad "anon/public execute: $PRIV"
SIGNED_OUT=$("${P[@]}" -c "begin; set local role anon; select public.zella_admin_setup_state('$BA'); commit;" 2>&1 | grep -c 'permission denied')
[ "$SIGNED_OUT" -ge 1 ] && ok "signed out: permission denied" || bad "signed out ran it"

# ---- one business only (NN-1, TEN-8): A's state holds A's rows and none of B's
A=$(as 1 "select public.zella_admin_setup_state('$BA')::text")
leaks=0; for leak in "Bea Beta" "bea@beta.test" "b-reg.pdf" "b-id.pdf" "owner@beta.test" "Beta reminder" "About $BB" "+15555550202" "$BB"; do
  case "$A" in *"$leak"*) bad "business A's state shows B's data: $leak"; leaks=1;; esac
done
[ ${#A} -gt 500 ] && [ $leaks = 0 ] && ok "business A's state holds none of business B's staff, documents, invitation, automations, knowledge, phone or id"
leaks=0; for hidden in "secret-token" "creation_key" "inbound_email_token" "file_path" "/business_registration/" "price_cents" "updated_by"; do
  case "$A" in *"$hidden"*) bad "the state shows $hidden"; leaks=1;; esac
done
[ $leaks = 0 ] && ok "no inbound email token, creation key, file path, price or editor id"

# ---- every step's saved values
[ "$(st "$BA" business,name)|$(st "$BA" business,industry_slug)|$(st "$BA" progress,status)|$(st "$BA" progress,locked)" = "Alpha Dental|dental|ai_setup|false" ] && ok "business and progress" || bad "business: $(st "$BA" business,name) $(st "$BA" progress)"
[ "$(as 1 "select string_agg(s->>'step' || '=' || (s->>'status'), ',') from jsonb_array_elements(public.zella_admin_setup_state('$BA')#>'{progress,steps}') s")" = "modules=done,receptionist=failed" ] && ok "progress: each recorded setup step and its outcome" || bad "steps"
[ "$(st "$BA" team,total)|$(as 1 "select string_agg(t->>'name', ',') from jsonb_array_elements(public.zella_admin_setup_state('$BA')#>'{team,rows}') t")" = "2|Ann Alpha,Al Alpha" ] && ok "team: active members only, in order, with the total" || bad "team: $(st "$BA" team)"
[ "$(as 1 "select string_agg(d->>'file_name' || '=' || (d->>'status'), ',') from jsonb_array_elements(public.zella_admin_setup_state('$BA')#>'{documents,rows}') d")" = "a-id.pdf=rejected,a-reg.pdf=pending_review" ] && ok "documents: replaced copies left out, newest first" || bad "documents: $(st "$BA" documents)"
[ "$(st "$BA" documents,missing)" = '["owner_identity"]' ] && ok "documents: a rejected required document counts as missing" || bad "missing: $(st "$BA" documents,missing)"
[ "$(st "$BA" owner,phone)|$(st "$BA" owner,invitation)|$(st "$BA" operations,appointments)" = "+15555550101||true" ] && ok "owner phone, no invitation yet, operations answers" || bad "owner: $(st "$BA" owner)"
[ "$(st "$BA" receptionist,personality)|$(st "$BA" receptionist,status)|$(st "$BA" receptionist,knowledgeBase,about)" = "friendly|paused|About $BA" ] && ok "receptionist settings" || bad "receptionist: $(st "$BA" receptionist)"
[ "$(st "$BB" spam,repeat_call_limit)|$(st "$BA" spam)|$(st "$BA" dailyReport)" = "9||" ] && ok "spam settings when saved, null otherwise; no daily report yet" || bad "spam: $(st "$BB" spam)"
[ "$(as 1 "select string_agg(a->>'name', ',') from jsonb_array_elements(public.zella_admin_setup_state('$BA')->'automations') a")" = "Alpha reminder" ] && ok "automations: this business's only" || bad "automations"
[ "$(st "$BA" terminology,overrides)" = "{}" ] && [ -n "$(st "$BA" terminology,industry)" ] && ok "terminology: the industry's words and the overrides" || bad "terminology"
[ "$(st "$BA" readiness,state)" = "$(as 1 "select public.zella_business_readiness('$BA')->>'state'")" ] && [ -n "$(st "$BA" readiness,state)" ] && ok "readiness: the database's own ladder, as it is" || bad "readiness"
MODS=$(as 1 "select count(*) from jsonb_array_elements(public.zella_admin_setup_state('$BA')->'modules')"); REAL=$(q "select count(*) from public.industry_modules where industry_id = '$DEN' and is_active")
[ "$MODS" = "$REAL" ] && ok "modules: the industry's $REAL active modules" || bad "modules: $MODS of $REAL"

# ---- go-live checks (the rules setup_finish uses, from saved data)
fails_of() { as 1 "select string_agg(c->>'key', ',' order by o) from jsonb_array_elements(public.zella_admin_setup_state('$1')#>'{goLive,checks}') with ordinality x(c, o) where not (c->>'ok')::boolean"; }
[ "$(fails_of "$BA")" = "owner_invitation,hours,documents,plan,fallback_number" ] && [ "$(st "$BA" goLive,ready)" = false ] && [ "$(st "$BA" goLive,invitation)" = missing ] \
  && ok "a half set up business: owner, hours, documents, plan and fallback number still needed" || bad "go-live A: $(fails_of "$BA")"
q "insert into public.business_invitations (business_id, email, owner_name, status, role, expires_at, invited_by) values ('$BA', 'owner@alpha.test', 'Ann', 'sent', 'owner', now() - interval '1 day', '${U}1')" > /dev/null
[ "$(st "$BA" goLive,invitation)" = expired ] && [ "$(fails_of "$BA" | cut -d, -f1)" = owner_invitation ] && ok "an invitation sent whose link ran out: expired, not ready" || bad "expired invitation"
q "update public.business_invitations set status = 'pending', expires_at = null where business_id = '$BA'" > /dev/null
q "insert into public.business_hours (business_id, weekday, opens, closes) values ('$BA',1,'09:00','12:00'), ('$BA',1,'13:00','17:00'), ('$BA',3,'09:00','17:00')" > /dev/null
doc "$BA" owner_identity a-id-2.pdf pending_review > /dev/null
q "insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, minutes, texts, emails, team_seats, phone_numbers, locations, languages, idempotency_key, values_hash, created_by)
   values ('$BA', 1, 'base', 'monthly', 9900, 100, 100, 100, 1, 1, 1, '{en}', 'state-test-1', 'hash', '${U}1')" > /dev/null
# the fallback number is the forwarded line itself (5555550199 written two ways): calls would loop, so it doesn't count
q "update public.ai_agent_configs set escalation_rules = '{\"fallback_number\":\"+1 555 555 0199\"}' where business_id = '$BA'" > /dev/null
[ "$(fails_of "$BA")" = fallback_number ] && ok "a fallback number on the forwarded line doesn't count (setup_sync.ts sameLine)" || bad "same line: $(fails_of "$BA")"
q "update public.ai_agent_configs set escalation_rules = '{\"fallback_number\":\"555-555-0123\"}' where business_id = '$BA'" > /dev/null
[ "$(fails_of "$BA")" = "" ] && [ "$(st "$BA" goLive,ready)" = true ] && [ "$(st "$BA" goLive,invitation)" = send ] && [ "$(st "$BA" plan,saved)|$(st "$BA" plan,version)" = "true|1" ] \
  && ok "everything saved: ready, a 10 digit fallback number counts (toE164), the invitation goes out on finish" || bad "ready: $(fails_of "$BA")"
HOURS=$(as 1 "select c->>'detail' from jsonb_array_elements(public.zella_admin_setup_state('$BA')#>'{goLive,checks}') c where c->>'key' = 'hours'")
[ "$HOURS" = "Opening hours saved for 2 days" ] && ok "hours count open days, not rows" || bad "hours detail: $HOURS"
q "update public.businesses set suspended_at = now() where id = '$BA'" > /dev/null
[ "$(fails_of "$BA")" = not_suspended ] && ok "a suspended business isn't ready" || bad "suspended: $(fails_of "$BA")"
q "update public.businesses set suspended_at = null where id = '$BA'" > /dev/null
[ "$(fails_of "$BB")" = "plan,fallback_number" ] && [ "$(st "$BB" goLive,invitation)" = accepted ] && ok "business B's own checks: accepted owner, its own documents" || bad "go-live B: $(fails_of "$BB")"

# ---- reads only: nothing written, even the audit log
BEFORE=$(q "select (select count(*) from public.audit_logs) || '/' || (select max(updated_at) from public.businesses)")
as 1 "select public.zella_admin_setup_state('$BA')" > /dev/null
[ "$(q "select (select count(*) from public.audit_logs) || '/' || (select max(updated_at) from public.businesses)")" = "$BEFORE" ] && ok "reading writes nothing" || bad "a read wrote"

# ---- the Businesses list's resume read (owner decision, 4 Dec 2026): what the wizard's resume step is computed from,
# for a page of businesses, so the card names the step the wizard opens
q "update public.businesses set setup_data = setup_data || '{\"saved_steps\":{\"business\":\"t\",\"owner\":\"t\"},\"saved_steps_from\":\"started\",\"live_sync_pending\":{\"owner\":\"t\"}}' where id = '$BA'" > /dev/null
PLAN_BA=$(q "select exists (select 1 from public.business_plans where business_id = '$BA')"); [ "$PLAN_BA" = t ] && PLAN_BA=true || PLAN_BA=false
RS=$(as 1 "select public.zella_admin_setup_resume(array['$BA', '$BB']::uuid[])")
[ "$(echo "$RS" | jq -r "map(select(.id == \"$BA\")) | .[0] | [.status, (.savedSteps | keys | join(\",\")), .savedFrom, (.liveSyncPending | keys | join(\",\")), (.planSaved | tostring)] | join(\"|\")")" = "ai_setup|business,owner|started|owner|$PLAN_BA" ] \
  && [ "$(echo "$RS" | jq length)" = 2 ] && ok "the resume read answers each business's status, saved steps, ladder before, pending live updates and saved plan" || bad "resume read: $RS"
[ "$(echo "$RS" | jq -r 'map(keys) | add | unique | join(",")')" = "id,liveSyncPending,planSaved,savedFrom,savedSteps,status" ] && ok "the resume read answers nothing else (no setup data, tokens or keys)" || bad "resume fields: $RS"
[ "$(as 4 "select public.zella_admin_setup_resume(array['$BA']::uuid[])")/$(as 3 "select public.zella_admin_setup_resume(array['$BA']::uuid[])")/$(as 1 "select public.zella_admin_setup_resume(array['$BA']::uuid[])" aal1)" = "NOT_ALLOWED/NOT_ALLOWED/MFA_REQUIRED" ] \
  && [ "$(as 5 "select jsonb_array_length(public.zella_admin_setup_resume(array['$BA']::uuid[]))")" = 1 ] \
  && ok "the resume read: businesses.view and a two step sign in (a read only admin may; a member or a user may not)" || bad "resume access"
[ "$(as 1 "select public.zella_admin_setup_resume(array(select gen_random_uuid() from generate_series(1, 101)))")" = INVALID_INPUT ] && ok "the resume read takes at most 100 businesses (one page)" || bad "resume limit"
q "update public.businesses set setup_data = setup_data - 'saved_steps' - 'saved_steps_from' - 'live_sync_pending' where id = '$BA'" > /dev/null

# ---- speed among 1,000 businesses (SCL-1): one business's rows through business_id indexes
# the timing below means nothing on a smaller database: a fixture that fails to load stops the run
scale() { q "$1" > /dev/null || { bad "scale fixture: $2"; echo "$fails failed"; exit 1; }; }
scale "insert into public.businesses (name, industry_id, onboarding_status) select 'Many ' || g, '$DEN', 'owner_setup' from generate_series(1, 1000) g" businesses
scale "insert into public.staff_members (business_id, name) select b.id, 'Staff ' || g from public.businesses b, generate_series(1, 5) g where b.name like 'Many %'" staff
scale "insert into public.business_verification_documents (business_id, kind, file_path, file_name, mime_type, size_bytes)
   select b.id, 'business_registration', b.id || '/r.pdf', 'r.pdf', 'application/pdf', 10 from public.businesses b where b.name like 'Many %'" documents
scale "insert into public.business_hours (business_id, weekday, opens, closes) select b.id, g, '09:00', '17:00' from public.businesses b, generate_series(0, 6) g where b.name like 'Many %'" hours
SCALE=$(q "select (select count(*) from public.businesses where name like 'Many %') || '/' || (select count(*) from public.staff_members s join public.businesses b on b.id = s.business_id where b.name like 'Many %')
   || '/' || (select count(*) from public.business_verification_documents d join public.businesses b on b.id = d.business_id where b.name like 'Many %')
   || '/' || (select count(*) from public.business_hours h join public.businesses b on b.id = h.business_id where b.name like 'Many %')")
[ "$SCALE" = "1000/5000/1000/7000" ] && ok "the scale fixture holds 1,000 businesses, 5,000 staff, 1,000 documents, 7,000 hours rows" \
  || { bad "scale fixture counts: $SCALE (expected 1000/5000/1000/7000)"; echo "$fails failed"; exit 1; }
q "analyze" > /dev/null
MS=$("${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '${U}1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
  set local role authenticated; do \$\$ declare t0 timestamptz; worst float := 0; i int; begin
  for i in 1..20 loop t0 := clock_timestamp(); perform public.zella_admin_setup_state('$BA'); worst := greatest(worst, extract(epoch from clock_timestamp() - t0) * 1000); end loop;
  raise notice 'WORST %', round(worst::numeric, 1); end \$\$; commit;" 2>&1 | sed -n 's/.*WORST //p')
[ -n "$MS" ] && awk "BEGIN{exit !($MS < 100)}" && ok "among 1,000 businesses the slowest of 20 reads took $MS ms (budget 100)" || bad "speed: $MS ms"
[ "$(st "$BA" team,total)" = 2 ] && ok "other businesses' rows stay out at scale" || bad "scale leak"

# ---- drift
# the read needs a session verified with a code by itself, whatever zella_mfa_satisfied is: with the older helper (the
# one sql/zella_admin_mfa.sql's rollback puts back, which lets an admin with no authenticator through at aal1) still in
# place, an admin at aal1 is refused, and the read applies and works at aal2 (#182 review, MFA helper rollback order)
MFA_DEF=$(q "select pg_get_functiondef('public.zella_mfa_satisfied()'::regprocedure)")
q "drop function public.zella_admin_setup_state(uuid)" > /dev/null
q "create or replace function public.zella_mfa_satisfied() returns boolean language sql stable security definer set search_path = '' as \$\$
  select case when auth.uid() is null then true when coalesce(auth.jwt() ->> 'aal', 'aal1') = 'aal2' then true
  else not exists (select 1 from auth.mfa_factors f where f.user_id = auth.uid() and f.status = 'verified') end; \$\$" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fns)" = 2 ] && [ "$(as 1 "select public.zella_admin_setup_state('$BA')" aal1)" = MFA_REQUIRED ] && [ "$(st "$BA" businessId)" = "$BA" ] \
  && ok "with the older two step sign in helper, an admin at aal1 is still refused (the read checks the session itself)" || bad "older mfa helper: $(fns) / $(as 1 "select public.zella_admin_setup_state('$BA')" aal1)"
"${P[@]}" -c "$MFA_DEF" > /dev/null && "${P[@]}" -f "$F" > /dev/null && [ "$(fns)" = 2 ] && ok "applies again with the admin two step sign in helper" || bad "re-apply after mfa check"
q "create or replace function public.zella_admin_setup_state(p_business_id uuid) returns jsonb language sql as \$\$ select '{}'::jsonb \$\$" > /dev/null
[ "$("${P[@]}" -f "$F" 2>&1 | grep -c VERSION_MISMATCH)" -ge 1 ] && ok "apply refuses a changed function (VERSION_MISMATCH)" || bad "apply drift"
[ "$("${P[@]}" -f "$RB" 2>&1 | grep -c ROLLBACK_DRIFT)" -ge 1 ] && [ "$(fns)" = 2 ] && ok "rollback refuses a changed function (ROLLBACK_DRIFT) and changes nothing" || bad "rollback drift"
q "drop function public.zella_admin_setup_state(uuid)" > /dev/null; "${P[@]}" -f "$F" > /dev/null && [ "$(fns)" = 2 ] && ok "applies again once the changed function is gone" || bad "re-apply after drift"
echo "$fails failed"; [ $fails -eq 0 ]
