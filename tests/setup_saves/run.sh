#!/bin/bash
# The setup wizard's nine saves, each one database transaction (sql/zella_setup_saves.sql; owner decision, 3 Dec 2026):
#   zella_setup_save_business / _owner / _operations / _team / _receptionist / _integrations / _spam / _automations /
#   _terminology   authorize first (businesses.manage and a two step sign in), write the step's data, record the step's
#                  saved marker in setup_data.saved_steps and write the audit row, all or nothing
#   zella_setup_live_sync   after a save commits: the transfer and fallback numbers and the language reach the live
#                           receptionist (server only); a failure is only a warning for the save
# Who may run them, that a failure after the data write leaves nothing saved, that data, marker and audit commit in one
# transaction, that another business is never touched (TEN-7, NN-1), the transfer and fallback rule (ported from
# setup_sync_test.ts), the automation status rule (ported from live_test.ts), apply / rollback / drift.
# Isolated server only (tests/lib/build_live.sh); never production (QA-1). Fake data only (SEC-4).
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZT_DB:-zt_setup_saves}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
"$REPO/tests/lib/build_live.sh" "$DB" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
q() { "${P[@]}" -c "$1"; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_setup_saves.sql"; RB="$REPO/sql/rollback/zella_setup_saves_rollback.sql"
[ -f "$F" ] && [ -f "$RB" ] || { echo "FAIL the migration and its rollback exist"; echo "1 failed"; exit 1; }
q "truncate public.industries cascade" > /dev/null 2>&1
"$REPO/tests/fixtures/load_reference.sh" "$DB" > /dev/null || { echo "FAIL reference industries"; exit 1; }
STEPS="business owner operations team receptionist integrations spam automations terminology"
fns() { q "select count(*) from pg_proc where proname like 'zella\_setup\_save\_%' or proname in ('zella_setup_live_sync','zella_setup_transfer_patch','zella_setup_fallback_patch','zella_setup_automation_status')"; }
ALL_FNS=17   # nine saves, live sync, three rules, the four helpers (_authorize, _as_server, _done, _mark)

# ---- apply, again, roll back, again, apply again (DB-2, DB-4)
[ "$(fns)" = 0 ] || bad "a clean database to start with: $(fns)"
"${P[@]}" -f "$F" > /dev/null && [ "$(fns)" = $ALL_FNS ] && ok "applies ($ALL_FNS functions)" || { bad "apply: $(fns) $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
"${P[@]}" -f "$F" > /dev/null && [ "$(fns)" = $ALL_FNS ] && ok "applies again" || bad "second apply"
"${P[@]}" -f "$RB" > /dev/null && [ "$(fns)" = 0 ] && ok "rollback removes every function" || bad "rollback: $(fns)"
"${P[@]}" -f "$RB" > /dev/null && [ "$(fns)" = 0 ] && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null && [ "$(fns)" = $ALL_FNS ] && ok "applies again after the rollback" || bad "re-apply"
FLAGS=$(q "select string_agg(distinct p.prosecdef::text || array_to_string(p.proconfig, ','), ' ') from pg_proc p where p.proname like 'zella\_setup\_save\_%'")
[ "$FLAGS" = "truesearch_path=public" ] && ok "every save is security definer with its search_path pinned (SEC-5)" || bad "flags: $FLAGS"
GRANTS=$(q "select string_agg(p.proname || '=' || has_function_privilege('authenticated', p.oid, 'execute')::text || '/' || has_function_privilege('anon', p.oid, 'execute')::text, ' ' order by p.proname)
  from pg_proc p where p.proname like 'zella\_setup\_%' and (p.proname like 'zella\_setup\_save\_%' or p.proname in ('zella_setup_live_sync','zella_setup_transfer_patch','zella_setup_fallback_patch','zella_setup_automation_status'))")
EXPECT=""
for s in $STEPS; do EXPECT="$EXPECT zella_setup_save_$s=true/false"; done
for s in _as_server _authorize _done _mark; do EXPECT="$EXPECT zella_setup_save$s=false/false"; done
EXPECT="$EXPECT zella_setup_live_sync=false/false zella_setup_transfer_patch=false/false zella_setup_fallback_patch=false/false zella_setup_automation_status=false/false"
[ "$(echo $GRANTS | tr ' ' '\n' | sort | tr '\n' ' ')" = "$(echo $EXPECT | tr ' ' '\n' | sort | tr '\n' ' ')" ] \
  && ok "signed in admins may call the nine saves; helpers, rules and the live sync are server only; signed out nobody (SEC-6, SEC-7)" || bad "grants: $GRANTS"
[ "$(q "select bool_and(has_function_privilege('service_role', 'public.zella_setup_live_sync(uuid)', 'execute'))")" = t ] && ok "the live sync runs for the server" || bad "live sync grant"

# ---- people: 1 a Zella Voice owner, 2 a support admin without businesses.manage, 3 business A's owner (a member, not an
# admin), 4 a signed in user who isn't an admin, 5 a read only admin with businesses.view only
U=c7000000-0000-0000-0000-00000000000
q "insert into auth.users (id, email, invited_at) values ('${U}1','admin@saves.test',now()), ('${U}2','support@saves.test',now()),
   ('${U}3','owner@saves.test',now()), ('${U}4','someone@saves.test',now()), ('${U}5','viewer@saves.test',now())" > /dev/null
q "insert into public.platform_admins (user_id, role) values ('${U}1','zella_owner'), ('${U}2','support_admin'), ('${U}5','read_only_admin')" > /dev/null
q "insert into public.profiles (id) values ('${U}1') on conflict do nothing" > /dev/null   # every admin has a profile (automations.created_by)
q "delete from public.platform_role_permissions where role in ('support_admin','read_only_admin');
   insert into public.platform_role_permissions (role, permission) values ('support_admin','support.manage'), ('read_only_admin','businesses.view')" > /dev/null
# as <user digit> <sql> [aal]: runs as that signed in person; prints the answer, or the error code
as() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '${U}$1', 'role', 'authenticated', 'aal', '${3:-aal2}')::text, true);
  set local role authenticated; $2; commit;" 2>&1 | grep -v '^{"sub"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | head -1; }
CTX="'{\"ip\":\"203.0.113.7\",\"user_agent\":\"setup-saves-test\"}'::jsonb"

# ---- two dental drafts: A (the one being set up) and B (the other tenant), each with a receptionist
DEN=$(q "select id from public.industries where slug='dental'"); SAL=$(q "select id from public.industries where slug='beauty-salon'")
mk() { local b a; b=$(q "insert into public.businesses (name, industry_id, onboarding_status, setup_data, timezone) values ('$1', '$DEN', 'owner_setup', '{}'::jsonb, 'America/New_York') returning id" | head -1)
  a=$(q "insert into public.ai_agents (business_id, name, agent_type, status) values ('$b', 'Receptionist', 'receptionist', 'paused') returning id" | head -1)
  q "insert into public.ai_agent_configs (agent_id, business_id, personality, knowledge_base, escalation_rules, voice_config) values ('$a', '$b', 'friendly', '{\"about\":\"About $1\"}', '{}', '{\"language\":\"en-US\"}')" > /dev/null
  echo "$b"; }
BA=$(mk 'Alpha Dental'); BB=$(mk 'Beta Dental')
q "insert into public.staff_members (business_id, name, email, sort_order) values ('$BB', 'Bea Beta', 'bea@beta.test', 0)" > /dev/null
B_STAFF=$(q "select id from public.staff_members where business_id = '$BB'")
# everything a save can touch, for one business (any change shows)
snap() { q "select md5(concat_ws('|',
  (select row(b.name, b.legal_name, b.industry_id, b.email, b.phone, b.description, b.terminology_overrides, b.setup_data, b.onboarding_status)::text from public.businesses b where b.id = '$1'),
  (select string_agg(row(h.weekday, h.opens, h.closes)::text, ',' order by h.weekday, h.opens) from public.business_hours h where h.business_id = '$1'),
  (select string_agg(row(s.id, s.name, s.email, s.is_active, s.sort_order)::text, ',' order by s.id) from public.staff_members s where s.business_id = '$1'),
  (select string_agg(row(i.email, i.owner_name, i.status)::text, ',' order by i.id) from public.business_invitations i where i.business_id = '$1'),
  (select string_agg(row(a.name)::text, ',' order by a.id) from public.ai_agents a where a.business_id = '$1'),
  (select string_agg(row(c.personality, c.tone, c.capabilities, c.knowledge_base, c.escalation_rules, c.appointment_rules, c.voice_config)::text, ',' order by c.id) from public.ai_agent_configs c where c.business_id = '$1'),
  (select string_agg(row(l.primary_language, l.extra_languages, l.greeting)::text, ',') from public.business_languages l where l.business_id = '$1'),
  (select string_agg(row(s.enabled, s.call_screening, s.repeat_call_limit)::text, ',') from public.spam_settings s where s.business_id = '$1'),
  (select string_agg(row(a.name, a.status, a.trigger_config)::text, ',' order by a.name) from public.automations a where a.business_id = '$1'),
  (select string_agg(row(r.enabled, r.local_hour)::text, ',') from public.business_report_schedules r where r.business_id = '$1'),
  (select count(*) from public.audit_logs l where l.business_id = '$1')))"; }
marker() { q "select coalesce(setup_data -> 'saved_steps' ->> '$2', '-') from public.businesses where id = '$1'"; }

# each step's request, as the edge function sends it (validated and built there; BE-1)
declare -A IN
IN[business]="'{\"name\":\"Alpha Dental Care\",\"legal_name\":\"\",\"industry_id\":\"$DEN\",\"email\":\"hello@alpha.test\",\"phone\":\"+15555550100\",\"website\":\"\",\"address_line_1\":\"\",\"address_line_2\":\"\",\"city\":\"Austin\",\"state\":\"TX\",\"postal_code\":\"\",\"country\":\"US\",\"timezone\":\"America/Chicago\"}'::jsonb"
IN[owner]="'{\"name\":\"Ada Alpha\",\"email\":\"ada@alpha.test\",\"phone\":\"+15555550111\"}'::jsonb"
IN[operations]="'{\"hours\":[{\"weekday\":1,\"opens\":\"09:00\",\"closes\":\"17:00\"},{\"weekday\":2,\"opens\":\"09:00\",\"closes\":\"17:00\"}],
  \"setup\":{\"details\":[{\"key\":\"parking\",\"label\":\"Parking\",\"value\":true}],\"booking\":{\"default_minutes\":30},\"appointments\":true},
  \"about\":\"A friendly dental office.\",\"knowledge\":{\"about\":\"A friendly dental office.\",\"hours\":{\"mon\":{\"closed\":false,\"open\":\"09:00\",\"close\":\"17:00\"}},
  \"services\":[{\"name\":\"Cleaning\",\"description\":\"\",\"price\":\"\",\"duration\":\"\"}],\"service_area\":\"\",\"business_details\":[{\"label\":\"Parking\",\"value\":\"Yes\"}]},
  \"booking\":{\"default_minutes\":30,\"buffer_minutes\":0,\"min_notice_hours\":2,\"max_days_ahead\":60,\"arrival_window_minutes\":0}}'::jsonb"
IN[team]="'{\"team\":[{\"id\":\"\",\"name\":\"Ann Alpha\",\"title\":\"Hygienist\",\"phone\":\"\",\"email\":\"ann@alpha.test\"},{\"id\":\"$B_STAFF\",\"name\":\"Not Bea\",\"title\":\"\",\"phone\":\"\",\"email\":\"\"}],
  \"colors\":[\"#8a5a3c\",\"#3c6e8a\"],\"days\":[\"sun\",\"mon\",\"tue\",\"wed\",\"thu\",\"fri\",\"sat\"]}'::jsonb"
IN[receptionist]="'{\"agent_name\":\"Riley\",\"personality\":\"professional\",\"tone\":\"Warm\",\"capabilities\":[\"take_messages\"],
  \"knowledge\":{\"faqs\":[{\"question\":\"Do you take walk ins?\",\"answer\":\"Yes, in the morning.\"}],\"policies\":{},\"restrictions\":[]},
  \"escalation\":{\"triggers\":[\"angry_caller\"],\"transfer_to\":{\"type\":\"owner\",\"name\":\"\",\"phone\":\"\"}},
  \"appointment\":{\"can_book\":false,\"can_reschedule\":false,\"can_cancel\":false,\"notes\":\"\"},
  \"voice_config\":{\"greeting\":\"Thanks for calling Alpha Dental. You are speaking with the Zella Voice AI receptionist.\",\"language\":\"en-US\",\"voice_id\":null},
  \"language\":null,\"greeting\":null,\"voice\":{\"changed\":false,\"voice_id\":null},\"audit\":{\"personality\":\"professional\"}}'::jsonb"
IN[integrations]="'{\"choices\":{\"phone\":{\"mode\":\"new_number\",\"area_code\":\"512\",\"forward_from\":\"\",\"forward_when\":\"\"},\"transfer_number\":\"\",\"fallback_number\":\"+15555550123\",
  \"calendar\":\"none\",\"email\":\"none\",\"lead_sources\":{\"meta\":false,\"website\":true,\"google\":false}},
  \"audit\":{\"phone_mode\":\"new_number\",\"calendar\":\"none\",\"email\":\"none\",\"lead_sources\":{\"website\":true}}}'::jsonb"
IN[spam]="'{\"enabled\":true,\"call_screening\":\"flag\",\"ai_spam_handling\":\"end_politely\",\"repeat_call_limit\":7,\"repeat_window_minutes\":60,\"sms_monitoring\":true,
  \"sms_flood_limit\":10,\"email_monitoring\":true,\"email_flood_limit\":10,\"booking_protection\":true,\"booking_daily_limit\":3,\"auto_restrict\":true,\"notify_high_risk\":true}'::jsonb"
IN[automations]="'{\"standard\":[{\"trigger_type\":\"appointment_reminder\",\"enabled\":true,\"name\":\"Appointment reminders\",\"description\":\"Reminds customers.\",
  \"trigger_config\":{\"notify_via\":\"both\"},\"actions\":[{\"type\":\"send_sms\"}]}],\"rules\":null,\"early\":false,\"start_on_save\":false,
  \"audit\":{\"enabled\":[\"appointment_reminder\"]}}'::jsonb"
IN[terminology]="'{\"overrides\":{\"customers\":\"Patients\"},\"requested\":{\"customers\":\"Patients\"}}'::jsonb"
# the step's own audit action (one row per save)
declare -A ACT=([business]=business.updated [owner]=owner.saved [operations]=business.operations_updated [team]=business.team_updated
  [receptionist]=ai_receptionist.updated [integrations]=integrations.preferences_updated [spam]=spam.settings_updated
  [automations]=automations.updated [terminology]=terminology.updated)
# the saved-step marker each save records (spam shares Phone and integrations; terminology is the CRM step)
declare -A MK=([business]=business [owner]=owner [operations]=operations [team]=team [receptionist]=receptionist [integrations]=integrations
  [spam]=integrations [automations]=automations [terminology]=crm)
call() { if [ "$1" = business ]; then echo "select public.zella_setup_save_business('$2', ${IN[business]}, null, $CTX)"; else echo "select public.zella_setup_save_$1('$2', ${IN[$1]}, $CTX)"; fi; }

# ---- who may save (TEN-3, TEN-7, SEC-9): every step, every wrong caller refused, nothing changed
BEFORE_A=$(snap "$BA")
for s in $STEPS; do
  R="$(as 2 "$(call $s "$BA")")/$(as 3 "$(call $s "$BA")")/$(as 4 "$(call $s "$BA")")/$(as 5 "$(call $s "$BA")")/$(as 1 "$(call $s "$BA")" aal1)"
  [ "$R" = "NOT_ALLOWED/NOT_ALLOWED/NOT_ALLOWED/NOT_ALLOWED/MFA_REQUIRED" ] && ok "$s: refused without businesses.manage (support admin, the business's own owner, a user, a read only admin) and without a two step sign in" || bad "$s refusals: $R"
done
[ "$(snap "$BA")" = "$BEFORE_A" ] && ok "the refused saves changed nothing" || bad "a refused save wrote"
[ "$(as 1 "select public.zella_setup_save_spam('c7ffffff-0000-0000-0000-000000000000', ${IN[spam]}, $CTX)")" = NOT_FOUND ] && ok "an unknown business: NOT_FOUND" || bad "unknown business"

# ---- a failure after the data write leaves nothing saved: the audit row is the last write, made to fail
q "create function public.zt_audit_down() returns trigger language plpgsql as \$\$ begin raise exception 'zt audit down'; end \$\$;
   create trigger zt_audit_down before insert on public.audit_logs for each row when (new.business_id = '$BA'::uuid) execute function public.zt_audit_down()" > /dev/null
for s in $STEPS; do
  R=$(as 1 "$(call $s "$BA")")
  [ "$(snap "$BA")" = "$BEFORE_A" ] && [ "$(marker "$BA" ${MK[$s]})" = - ] && ok "$s: an audit write that fails undoes the data and the marker too (nothing saved)" || bad "$s half saved: $R"
done
q "drop trigger zt_audit_down on public.audit_logs; drop function public.zt_audit_down()" > /dev/null

# ---- each save: data, marker and audit row, written by one transaction (the same xmin)
BEFORE_B=$(snap "$BB")
for s in $STEPS; do
  R=$(as 1 "$(call $s "$BA")")
  TX=$(q "select count(distinct x) from (
      select b.xmin::text as x from public.businesses b where b.id = '$BA'
      union all select (select l.xmin::text from public.audit_logs l where l.business_id = '$BA' and l.action = '${ACT[$s]}' order by l.created_at desc limit 1)) t")
  [ "$(marker "$BA" ${MK[$s]})" != - ] && [ "$TX" = 1 ] && [ "$(q "select count(*) from public.audit_logs where business_id = '$BA' and action = '${ACT[$s]}'")" = 1 ] \
    && ok "$s: saved with its marker and one audit row in the same transaction" || bad "$s: marker $(marker "$BA" ${MK[$s]}) transactions $TX answer $R"
done
[ "$(snap "$BB")" = "$BEFORE_B" ] && ok "business B is untouched by every save of business A, even one naming B's team member (TEN-5, NN-1)" || bad "business B changed"
[ "$(q "select name from public.staff_members where id = '$B_STAFF'")" = "Bea Beta" ] && ok "B's team member named in A's team save stays B's" || bad "cross tenant staff"

# what each save wrote
[ "$(q "select name || '|' || timezone || '|' || coalesce(email, '-') from public.businesses where id = '$BA'")" = "Alpha Dental Care|America/Chicago|hello@alpha.test" ] && ok "business: the details are saved" || bad "business values"
[ "$(q "select new_data -> 'contact_fields_changed' from public.audit_logs where business_id = '$BA' and action = 'business.updated'")" = '["email", "phone"]' ] \
  && [ "$(q "select (new_data ? 'email')::text from public.audit_logs where business_id = '$BA' and action = 'business.updated'")" = false ] \
  && ok "business: the audit names changed contact fields, never their values (PRV-2)" || bad "business audit: $(q "select new_data from public.audit_logs where business_id = '$BA' and action = 'business.updated'")"
[ "$(q "select email || '|' || owner_name || '|' || status from public.business_invitations where business_id = '$BA'")" = "ada@alpha.test|Ada Alpha|pending" ] \
  && [ "$(q "select setup_data -> 'owner' ->> 'phone' from public.businesses where id = '$BA'")" = "+15555550111" ] && ok "owner: the invitation and the owner's phone are saved" || bad "owner"
[ "$(q "select new_data ->> 'email' from public.audit_logs where business_id = '$BA' and action = 'owner.saved'")" = "a…@alpha.test" ] && ok "owner: the audit masks the email" || bad "owner audit mask"
[ "$(q "select count(*) from public.business_hours where business_id = '$BA'")/$(q "select knowledge_base -> 'services' -> 0 ->> 'name' from public.ai_agent_configs where business_id = '$BA'")/$(q "select knowledge_base ->> 'about' from public.ai_agent_configs where business_id = '$BA'")" = "2/Cleaning/A friendly dental office." ] \
  && ok "operations: hours, services and what the receptionist knows are saved" || bad "operations"
[ "$(q "select string_agg(name || ':' || coalesce(email, '-'), ',' order by sort_order) from public.staff_members where business_id = '$BA' and is_active")" = "Ann Alpha:ann@alpha.test,Not Bea:-" ] \
  && [ "$(q "select working_hours -> 'mon' ->> 'start' from public.staff_members where business_id = '$BA' and name = 'Ann Alpha'")" = "09:00" ] && ok "team: members saved; a new member works the opening hours" || bad "team"
[ "$(q "select a.name || '|' || c.personality || '|' || (c.knowledge_base ->> 'about') || '|' || jsonb_array_length(c.knowledge_base -> 'faqs') from public.ai_agents a join public.ai_agent_configs c on c.agent_id = a.id where a.business_id = '$BA'")" = "Riley|professional|A friendly dental office.|1" ] \
  && ok "receptionist: saved, and the operations step's answers stay" || bad "receptionist: $(q "select a.name || '|' || c.personality || '|' || (c.knowledge_base ->> 'about') from public.ai_agents a join public.ai_agent_configs c on c.agent_id = a.id where a.business_id = '$BA'")"
[ "$(q "select setup_data -> 'integrations' ->> 'fallback_number' from public.businesses where id = '$BA'")" = "+15555550123" ] && ok "integrations: the choices are saved" || bad "integrations"
[ "$(q "select repeat_call_limit from public.spam_settings where business_id = '$BA'")" = 7 ] && ok "spam: the settings are saved" || bad "spam"
[ "$(q "select status from public.automations where business_id = '$BA' and trigger_type = 'appointment_reminder'")" = paused ] && ok "automations: an enabled automation of a business not live yet waits as paused" || bad "automations"
[ "$(q "select terminology_overrides ->> 'customers' from public.businesses where id = '$BA'")" = Patients ] && ok "terminology: saved" || bad "terminology"
[ "$(q "select setup_data ->> 'saved_steps_from' from public.businesses where id = '$BA'")" = owner_setup ] && ok "the first marker of a draft keeps the ladder it had before, once (saved_steps_from)" || bad "saved_steps_from"
KEYS=$(q "select string_agg(k, ',' order by k) from jsonb_object_keys((select setup_data -> 'saved_steps' from public.businesses where id = '$BA')) k")
[ "$KEYS" = "automations,business,crm,integrations,operations,owner,receptionist,team" ] && ok "spam and integrations share the Phone marker; terminology records crm" || bad "markers: $KEYS"
[ "$(q "select setup_data ? 'owner' and setup_data ? 'operations' and setup_data ? 'integrations' from public.businesses where id = '$BA'")" = t ] && ok "each save merges only its own setup_data key" || bad "setup_data keys"

# a retried save is safe: the same request again changes the data to the same values and records one more audit row
AGAIN=$(snap "$BA"); as 1 "$(call team "$BA")" > /dev/null
[ "$(q "select count(*) from public.staff_members where business_id = '$BA' and is_active")" = 2 ] && ok "team: the same request again adds no second member (retry safe)" || bad "team retry"

# ---- the first save makes the business: one creation key, one business (BIZ-14), its marker and audit with it
KEY=c7aaaaaa-0000-4000-8000-000000000001
NEWB=$(as 1 "select public.zella_setup_save_business(null, ${IN[business]}, '$KEY', $CTX) ->> 'businessId'")
AGAIN=$(as 1 "select public.zella_setup_save_business(null, ${IN[business]}, '$KEY', $CTX) ->> 'businessId'")
[ -n "$NEWB" ] && [ "$NEWB" = "$AGAIN" ] && [ "$(marker "$NEWB" business)" != - ] && [ "$(q "select count(*) from public.audit_logs where business_id = '$NEWB' and action = 'business.draft_created'")" = 1 ] \
  && [ "$(q "select coalesce(setup_data ->> 'saved_steps_from', 'none') from public.businesses where id = '$NEWB'")" = none ] \
  && ok "the first save creates the draft with its marker and audit; a retry with the same key returns it" || bad "create: $NEWB / $AGAIN"

# ---- refusals in words, nothing saved
q "update public.businesses set onboarding_status = 'active' where id = '$BB'" > /dev/null
[ "$(as 1 "select public.zella_setup_save_business('$BB', jsonb_set(${IN[business]}, '{industry_id}', to_jsonb('$SAL'::text)), null, $CTX)")" = INDUSTRY_LOCKED ] && ok "business: the industry can't change after setup is finished (INDUSTRY_LOCKED)" || bad "industry lock"
q "update public.businesses set onboarding_status = 'owner_setup' where id = '$BB'" > /dev/null
q "update public.business_invitations set status = 'sent' where business_id = '$BA'" > /dev/null
[ "$(as 1 "select public.zella_setup_save_owner('$BA', '{\"name\":\"Ada\",\"email\":\"other@alpha.test\",\"phone\":\"\"}'::jsonb, $CTX)")" = INVITE_EMAIL_LOCKED ] && ok "owner: a sent invitation's email can't change here (INVITE_EMAIL_LOCKED)" || bad "invite lock"
[ "$(as 1 "select public.zella_setup_save_owner('$BB', ${IN[owner]}, $CTX)")" = INVITE_ELSEWHERE ] && ok "owner: an email with a pending invitation for another business is refused (INVITE_ELSEWHERE)" || bad "invite elsewhere"
NOREC=$(q "insert into public.businesses (name, industry_id, onboarding_status, setup_data) values ('No Receptionist', '$DEN', 'ai_setup', '{}') returning id" | head -1)
[ "$(as 1 "$(call receptionist "$NOREC")")/$(as 1 "$(call operations "$NOREC")")" = "NO_RECEPTIONIST/NO_RECEPTIONIST" ] && ok "receptionist and operations: a business without a receptionist is refused before anything is written" || bad "no receptionist"

# ---- the transfer and fallback rule (ported from setup_sync_test.ts; the database's copy is the only one)
tp() { q "select coalesce(public.zella_setup_transfer_patch($1) ->> 'transfer_number', case when public.zella_setup_transfer_patch($1) is null then 'none' else 'null' end)"; }
[ "$(tp "'owner', '+15550001', '+15550002', '+15550003', null, null")/$(tp "'owner', null, '+15550002', '+15550003', null, null")/$(tp "'owner', null, null, '+15550003', null, null")/$(tp "'manager', null, null, '+15550003', null, null")" = "+15550001/+15550002/+15550003/none" ] \
  && ok "transfer number: receptionist phone, then integrations number, then the owner's phone (owner only)" || bad "transfer pick"
[ "$(tp "'owner', null, null, '+15550003', '+15559999', null")/$(tp "'owner', null, null, '+15550003', '+15550001', 'setup'")/$(tp "'owner', null, null, '+15550003', '+15550003', 'setup'")/$(tp "'owner', null, null, null, '+15550001', 'setup'")" = "none/+15550003/none/null" ] \
  && ok "a number set in admin call routing is never replaced; setup's own number follows setup and is cleared with it" || bad "transfer keep"
fb() { q "select coalesce(public.zella_setup_fallback_patch($1)::text, 'none')"; }
[ "$(fb "'(555) 210-3000', null, null")" = '{"fallback_number": "+15552103000", "fallback_number_source": "setup", "fallback_number_from_setup": "+15552103000"}' ] && ok "fallback number: E.164 from what people type" || bad "fallback e164: $(fb "'(555) 210-3000', null, null")"
[ "$(fb "'(555) 210-3000', '+15559990000', null")/$(fb "'(555) 210-3000', '+15559990000', '+15551110000'")/$(fb "'(555) 210-3000', '+15552103000', '+15552103000'")/$(fb "'bad', null, null")" = "none/none/none/none" ] \
  && [ "$(q "select public.zella_setup_fallback_patch('(555) 210-3000', '+15551110000', '+15551110000') ->> 'fallback_number'")" = "+15552103000" ] \
  && ok "fallback number: never replaces an admin's number; updates only what setup wrote" || bad "fallback keep"

# ---- the live sync, after the save: the numbers reach the receptionist; a business with none is only a warning
q "update public.ai_agent_configs set escalation_rules = '{\"transfer_to\":{\"type\":\"owner\"}}' where business_id = '$BA'" > /dev/null
SYNC=$("${P[@]}" -c "begin; set local role service_role; select public.zella_setup_live_sync('$BA'); commit;" 2>&1 | grep '^{')
[ "$(q "select escalation_rules ->> 'transfer_number' || '|' || (escalation_rules ->> 'fallback_number') from public.ai_agent_configs where business_id = '$BA'")" = "+15555550111|+15555550123" ] \
  && ok "the live sync puts the owner's phone and the fallback number into the receptionist's rules ($SYNC)" || bad "live sync: $SYNC"
[ "$("${P[@]}" -c "begin; set local role service_role; select jsonb_array_length(public.zella_setup_live_sync('$NOREC') -> 'warnings') > 0; commit;" 2>&1 | grep -E '^(t|f)$')" = t ] && ok "the live sync of a business without a receptionist answers a warning, never an error" || bad "live sync warning"
[ "$(as 1 "select public.zella_setup_live_sync('$BA')")" = permission ] && ok "the live sync is not callable by a signed in admin (server only)" || bad "live sync open: $(as 1 "select public.zella_setup_live_sync('$BA')")"

# ---- the automation status rule (ported from live_test.ts savedStatus; BIZ-07)
st() { q "select (s).status || '/' || (s).paused_by_suspension from (select public.zella_setup_automation_status($1) s) x"; }
[ "$(st "'standard', false, 'active', 'active', true, null, null, true")" = disabled/false ] && ok "a switched off automation is disabled" || bad "off"
[ "$(st "'standard', true, 'active', 'owner_setup', false, null, null, false")/$(st "'standard', true, 'paused', 'active', true, null, null, false")/$(st "'rule', true, null, 'testing', true, null, null, false")/$(st "'rule', true, null, 'owner_setup', false, null, null, false")" = "active/false/paused/false/active/false/paused/false" ] \
  && ok "switch off: a standard one stays active only if it was; a rule is active whenever the business is active" || bad "switch off"
[ "$(st "'standard', true, null, 'active', true, null, null, true")/$(st "'standard', true, null, 'active', true, now(), null, true")/$(st "'rule', true, null, 'testing', true, null, null, true")/$(st "'standard', true, null, 'active', true, null, now(), true")" = "active/false/paused/true/paused/false/paused/false" ] \
  && ok "switch on: live is active; went live and suspended is paused and flagged; not live yet or cancelled is paused" || bad "switch on"

# the whole matrix, ported from live_test.ts (six kinds of business, four current statuses, both kinds, both switch states)
BAD=$(q "with b(k, st, act, susp, canc) as (values ('draft','automation_setup',false,null::timestamptz,null::timestamptz), ('testing','testing',true,null,null),
    ('live','active',true,null,null), ('suspended','active',false,now(),null), ('suspendedDraft','testing',false,now(),null), ('cancelled','active',false,null,now())),
  c(cur) as (values (null::text), ('paused'), ('active'), ('disabled')),
  off as (select b.k, c.cur,
    (public.zella_setup_automation_status('standard', true, c.cur, b.st, b.act, b.susp, b.canc, false)).status as std,
    (public.zella_setup_automation_status('rule', true, c.cur, b.st, b.act, b.susp, b.canc, false)).status as rule,
    (public.zella_setup_automation_status('standard', false, c.cur, b.st, b.act, b.susp, b.canc, false)).status as offed from b, c)
  select count(*) from off where std <> case when cur = 'active' then 'active' else 'paused' end
     or rule <> case when (select act from b where b.k = off.k) then 'active' else 'paused' end or offed <> 'disabled'")
ON=$(q "with b(k, st, act, susp, canc) as (values ('draft','automation_setup',false,null::timestamptz,null::timestamptz), ('testing','testing',true,null,null),
    ('live','active',true,null,null), ('suspended','active',false,now(),null), ('suspendedDraft','testing',false,now(),null), ('cancelled','active',false,null,now()))
  select string_agg(k || ':' || (public.zella_setup_automation_status('standard', true, 'paused', st, act, susp, canc, true)).status || '/'
                    || (public.zella_setup_automation_status('standard', true, 'paused', st, act, susp, canc, true)).paused_by_suspension
                    || '/' || (public.zella_setup_automation_status('rule', true, null, st, act, susp, canc, true)).status, ' ' order by k) from b")
[ "$BAD" = 0 ] && [ "$ON" = "cancelled:paused/false/paused draft:paused/false/paused live:active/false/active suspended:paused/true/paused suspendedDraft:paused/false/paused testing:paused/false/paused" ] \
  && ok "the automation status matrix is the one live.ts had (switch off: as before; switch on: BIZ-07)" || bad "status matrix: off mismatches $BAD; on $ON"

# ---- the audit rows (BIZ-17, DB-13, PRV-2): before and after where there was a before, never a full email or phone number
AUD=$(q "select string_agg(action, ',' order by action) from public.audit_logs where business_id = '$BA'
  and action in ('business.updated','owner.saved','terminology.updated','ai_receptionist.updated','integrations.preferences_updated','automations.updated')
  and (old_data is null or old_data = '{}'::jsonb or new_data is null or new_data = '{}'::jsonb)")
[ -z "$AUD" ] && ok "every save with a before records before and after values" || bad "audit without before or after: $AUD"
LEAK=$(q "select string_agg(action, ',') from public.audit_logs where business_id = '$BA' and action in ($(for s in $STEPS; do printf "'%s'," "${ACT[$s]}"; done | sed 's/,$//'))
  and (coalesce(old_data::text, '') || coalesce(new_data::text, '')) ~ '[A-Za-z0-9._%+-]{2,}@[A-Za-z0-9.-]+\.[a-z]{2,}|[0-9]{7,}'")
[ -z "$LEAK" ] && ok "no audit row of a save holds a full email or phone number" || bad "audit leaks: $LEAK"
[ "$(q "select (old_data ? 'config_hash') and (new_data ? 'config_hash') from public.audit_logs where business_id = '$BA' and action = 'ai_receptionist.updated'")" = t ] \
  && ok "receptionist edits record which configuration calls got before and after (COM-04)" || bad "config hash"
[ "$(q "select (old_data ? 'name') and (old_data ? 'timezone') and not (old_data ? 'email') from public.audit_logs where business_id = '$BA' and action = 'business.updated'")" = t ] \
  && ok "business: the audit keeps the fields that changed, before and after" || bad "business old_data"

# ---- drift (DB-3): a changed function makes the apply and the rollback stop, changing nothing
q "create or replace function public.zella_setup_save_spam(p_business_id uuid, p_input jsonb, p_context jsonb) returns jsonb language sql as \$\$ select '{}'::jsonb \$\$" > /dev/null
[ "$("${P[@]}" -f "$F" 2>&1 | grep -c VERSION_MISMATCH)" -ge 1 ] && ok "apply refuses a changed save (VERSION_MISMATCH)" || bad "apply drift"
[ "$("${P[@]}" -f "$RB" 2>&1 | grep -c ROLLBACK_DRIFT)" -ge 1 ] && [ "$(fns)" = $ALL_FNS ] && ok "rollback refuses a changed save (ROLLBACK_DRIFT) and changes nothing" || bad "rollback drift: $(fns)"
q "drop function public.zella_setup_save_spam(uuid, jsonb, jsonb)" > /dev/null
"${P[@]}" -f "$F" > /dev/null && [ "$(fns)" = $ALL_FNS ] && ok "applies again once the changed function is gone" || bad "re-apply after drift"
# a missing prerequisite (here the voice apply, sql/zella_cartesia_voices.sql) stops the apply before anything changes
"${P[@]}" -f "$RB" > /dev/null
q "alter function public.zella_setup_voice_apply(uuid, text, uuid) rename to zt_voice_apply_away" > /dev/null
[ "$("${P[@]}" -f "$F" 2>&1 | grep -c 'VERSION_MISMATCH: a prerequisite')" -ge 1 ] && [ "$(fns)" = 0 ] && ok "apply refuses without a prerequisite (zella_setup_voice_apply) and changes nothing" || bad "prerequisite guard: $(fns)"
q "alter function public.zt_voice_apply_away(uuid, text, uuid) rename to zella_setup_voice_apply" > /dev/null
"${P[@]}" -f "$F" > /dev/null && [ "$(fns)" = $ALL_FNS ] && ok "applies once the prerequisite is back" || bad "apply after prerequisite"
echo "$fails failed"; [ $fails -eq 0 ]
