#!/bin/bash
# The setup wizard's nine saves, each one database transaction (sql/zella_setup_saves.sql; owner decision, 3 Dec 2026):
#   zella_setup_save_business / _owner / _operations / _team / _receptionist / _integrations / _spam / _automations /
#   _terminology   server only (the edge function checks the admin's session, businesses.manage and the two step
#                  sign in, then calls them with the service key and the admin as p_actor); each re-checks that p_actor
#                  is an active admin with businesses.manage, writes the step's data, records the step's saved marker in
#                  setup_data.saved_steps and writes the audit row, all or nothing (owner decision, 3 Dec 2026)
#   sql/zella_setup_actor.sql   the inner audit writers name that admin (zella.actor) when there is no signed in user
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
. "$REPO/tests/lib/own_state.sh" zella_setup_saves zella_setup_actor   # applied (sql/MANIFEST): the state before it, then production now
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
q() { "${P[@]}" -c "$1"; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_setup_saves.sql"; RB="$REPO/sql/rollback/zella_setup_saves_rollback.sql"
FA="$REPO/sql/zella_setup_actor.sql"; RBA="$REPO/sql/rollback/zella_setup_actor_rollback.sql"
if ! zown_now; then
[ -f "$F" ] && [ -f "$RB" ] && [ -f "$FA" ] && [ -f "$RBA" ] || { echo "FAIL the migrations and their rollbacks exist"; echo "1 failed"; exit 1; }
fi
# (never truncate: append only tables that belong to a business refuse it)
q "delete from public.industries" > /dev/null || { echo "FAIL clearing the industries"; exit 1; }
"$REPO/tests/fixtures/load_reference.sh" "$DB" > /dev/null || { echo "FAIL reference industries"; exit 1; }
. "$REPO/tests/lib/now_helpers.sh"; zella_launch_industries   # the fixtures use a regulated industry
STEPS="business owner operations team receptionist integrations spam automations terminology"
fns() { q "select count(*) from pg_proc where proname like 'zella\_setup\_save\_%' or proname in ('zella_setup_live_sync','zella_setup_transfer_patch','zella_setup_fallback_patch','zella_setup_automation_status','zella_setup_spam_write')"; }
ALL_FNS=17   # nine saves, live sync, three rules, the four helpers (_authorize, _done, _mark, spam_write)
if ! zown_now; then

# ---- the actor fallback (sql/zella_setup_actor.sql): apply twice, roll back twice, apply; it comes first (a prerequisite)
ACTOR_FNS="'zella_request_actor','zella_audit_privileged','zella_set_report_schedule','zella_knowledge_version_log','zella_knowledge_guard','zella_setup_language_apply'"
adefs() { q "select md5(string_agg(pg_get_functiondef(p.oid), '|' order by p.proname)) from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ($ACTOR_FNS)"; }
ORIG=$(adefs)
"${P[@]}" -f "$FA" > /dev/null && [ "$(q "select count(*) from pg_proc where proname = 'zella_request_actor'")" = 1 ] && ok "actor fallback applies" || { bad "actor apply: $("${P[@]}" -f "$FA" 2>&1 | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
AFTER_A=$(adefs)
"${P[@]}" -f "$FA" > /dev/null && [ "$(adefs)" = "$AFTER_A" ] && ok "actor fallback applies again" || bad "actor second apply"
"${P[@]}" -f "$RBA" > /dev/null && [ "$(adefs)" = "$ORIG" ] && ok "actor rollback restores the five functions exactly and drops the helper" || bad "actor rollback"
"${P[@]}" -f "$RBA" > /dev/null && [ "$(adefs)" = "$ORIG" ] && ok "actor rollback runs twice" || bad "actor second rollback"
[ "$("${P[@]}" -f "$F" 2>&1 | grep -c 'VERSION_MISMATCH: a prerequisite')" -ge 1 ] && [ "$(fns)" = 0 ] && ok "the saves refuse to apply without the actor fallback" || bad "saves without actor fallback: $(fns)"
# a different zella_request_actor() already there: the apply refuses and changes nothing (4794547273)
q "create function public.zella_request_actor() returns uuid language sql stable as \$\$ select null::uuid \$\$" > /dev/null
[ "$("${P[@]}" -f "$FA" 2>&1 | grep -c 'VERSION_MISMATCH')" -ge 1 ] && [ "$(adefs | head -1)" != "$AFTER_A" ] && ok "actor fallback refuses a different helper already in place" || bad "actor helper drift on apply"
q "drop function public.zella_request_actor()" > /dev/null
"${P[@]}" -f "$FA" > /dev/null && [ "$(adefs)" = "$AFTER_A" ] && ok "actor fallback applies again after its rollback" || bad "actor re-apply"
# a changed helper since the apply: the rollback refuses and changes nothing (4794547260)
q "create or replace function public.zella_request_actor() returns uuid language sql stable security definer set search_path = public as \$\$ select auth.uid() \$\$" > /dev/null
CHANGED=$(adefs)
[ "$("${P[@]}" -f "$RBA" 2>&1 | grep -c 'ROLLBACK_DRIFT')" -ge 1 ] && [ "$(adefs)" = "$CHANGED" ] && ok "actor rollback refuses a helper changed since, and changes nothing" || bad "actor helper drift on rollback"
q "drop function public.zella_request_actor()" > /dev/null; "${P[@]}" -f "$FA" > /dev/null
[ "$(adefs)" = "$AFTER_A" ] && ok "actor fallback back in place" || bad "actor restore after drift check"
[ "$(q "select has_function_privilege('authenticated', 'public.zella_request_actor()', 'execute')::text || has_function_privilege('anon', 'public.zella_request_actor()', 'execute')::text")" = falsefalse ] && ok "the actor helper is server only" || bad "actor helper grants"

# ---- apply, again, roll back, again, apply again (DB-2, DB-4)
[ "$(fns)" = 0 ] || bad "a clean database to start with: $(fns)"
"${P[@]}" -f "$F" > /dev/null && [ "$(fns)" = $ALL_FNS ] && ok "applies ($ALL_FNS functions)" || { bad "apply: $(fns) $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
"${P[@]}" -f "$F" > /dev/null && [ "$(fns)" = $ALL_FNS ] && ok "applies again" || bad "second apply"
"${P[@]}" -f "$RB" > /dev/null && [ "$(fns)" = 0 ] && ok "rollback removes every function" || bad "rollback: $(fns)"
"${P[@]}" -f "$RB" > /dev/null && [ "$(fns)" = 0 ] && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null && [ "$(fns)" = $ALL_FNS ] && ok "applies again after the rollback" || bad "re-apply"
fi
FLAGS=$(q "select string_agg(distinct p.prosecdef::text || array_to_string(p.proconfig, ','), ' ') from pg_proc p where p.proname like 'zella\_setup\_save\_%'")
[ "$FLAGS" = "truesearch_path=public" ] && ok "every save is security definer with its search_path pinned (SEC-5)" || bad "flags: $FLAGS"
GRANTS=$(q "select string_agg(p.proname || '=' || has_function_privilege('authenticated', p.oid, 'execute')::text || '/' || has_function_privilege('anon', p.oid, 'execute')::text, ' ' order by p.proname)
  from pg_proc p where p.proname like 'zella\_setup\_%' and (p.proname like 'zella\_setup\_save\_%' or p.proname in ('zella_setup_live_sync','zella_setup_transfer_patch','zella_setup_fallback_patch','zella_setup_automation_status','zella_setup_spam_write'))")
EXPECT=""
for s in $STEPS; do EXPECT="$EXPECT zella_setup_save_$s=false/false"; done
for s in _authorize _done _mark; do EXPECT="$EXPECT zella_setup_save$s=false/false"; done
zown_now && EXPECT="$EXPECT zella_setup_save_ai_texting=false/false" && EXPECT="$EXPECT zella_setup_save_texting=false/false"   # two saves since: sql/zella_ai_texting.sql, sql/zella_texting_details.sql
EXPECT="$EXPECT zella_setup_spam_write=false/false zella_setup_live_sync=false/false zella_setup_transfer_patch=false/false zella_setup_fallback_patch=false/false zella_setup_automation_status=false/false"
[ "$(echo $GRANTS | tr ' ' '\n' | sort | tr '\n' ' ')" = "$(echo $EXPECT | tr ' ' '\n' | sort | tr '\n' ' ')" ] \
  && ok "no signed in user, admin or not, may call a save, a helper, a rule or the live sync; signed out nobody (SEC-6, SEC-7)" || bad "grants: $GRANTS"
[ "$(q "select bool_and(has_function_privilege('service_role', p.oid, 'execute')) from pg_proc p where p.proname like 'zella\\_setup\\_save\\_%' and p.proname not in ('zella_setup_save_authorize','zella_setup_save_done','zella_setup_save_mark')")" = t ] && ok "the nine saves are granted to the server (service role)" || bad "service role grants"
[ "$(q "select bool_and(has_function_privilege('service_role', 'public.zella_setup_live_sync(uuid)', 'execute'))")" = t ] && ok "the live sync runs for the server" || bad "live sync grant"

# ---- people: 1 a Zella Voice owner, 2 a support admin without businesses.manage, 3 business A's owner (a member, not an
# admin), 4 a signed in user who isn't an admin, 5 a read only admin with businesses.view only
U=c7000000-0000-0000-0000-00000000000
q "insert into auth.users (id, email, invited_at) values ('${U}1','admin@saves.test',now()), ('${U}2','support@saves.test',now()),
   ('${U}3','owner@saves.test',now()), ('${U}4','someone@saves.test',now()), ('${U}5','viewer@saves.test',now())" > /dev/null
q "insert into auth.users (id, email, invited_at) values ('${U}6','gone@saves.test',now()), ('${U}7','manager@saves.test',now())" > /dev/null
q "insert into public.platform_admins (user_id, role) values ('${U}1','zella_owner'), ('${U}2','support_admin'), ('${U}5','read_only_admin'), ('${U}6','zella_owner'), ('${U}7','support_admin')" > /dev/null
q "update public.platform_admins set is_active = false where user_id = '${U}6'" > /dev/null   # 6: an admin no longer active
q "insert into public.profiles (id) values ('${U}1') on conflict do nothing" > /dev/null   # every admin has a profile (automations.created_by)
q "delete from public.platform_role_permissions where role in ('support_admin','read_only_admin');
   insert into public.platform_role_permissions (role, permission) values ('support_admin','support.manage'), ('read_only_admin','businesses.view')" > /dev/null
# srv <sql>: runs as the server (the edge function's service key); prints the answer, or the error code
srv() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', '{\"role\":\"service_role\"}', true); set local role service_role; $1; commit;" 2>&1 \
  | grep -v '^{"role"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | head -1; }
# as <user digit> <sql> [aal]: runs as that signed in person; prints the answer, or the error code
as() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '${U}$1', 'role', 'authenticated', 'aal', '${3:-aal2}')::text, true);
  set local role authenticated; $2; commit;" 2>&1 | grep -v '^{"sub"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | head -1; }
CTX="'{\"ip\":\"203.0.113.7\",\"user_agent\":\"setup-saves-test\"}'::jsonb"

# ---- two dental drafts: A (the one being set up) and B (the other tenant), each with a receptionist
DEN=$(q "select id from public.industries where slug='dental'"); SAL=$(q "select id from public.industries where slug='beauty-salon'")
mk() { local b a; b=$(q "insert into public.businesses (name, industry_id, onboarding_status, setup_data, timezone) values ('$1', '$DEN', 'owner_setup', '{}'::jsonb, 'America/New_York') returning id" | head -1)
  a=$(q "insert into public.ai_agents (business_id, name, agent_type, status, is_default) values ('$b', 'Receptionist', 'receptionist', 'paused', true) returning id" | head -1)
  q "insert into public.ai_agent_configs (agent_id, business_id, personality, knowledge_base, escalation_rules, voice_config) values ('$a', '$b', 'friendly', '{\"about\":\"About $1\"}', '{}', '{\"language\":\"en-US\"}')" > /dev/null
  echo "$b"; }
BA=$(mk 'Alpha Dental'); BB=$(mk 'Beta Dental')
q "insert into public.staff_members (business_id, name, email, sort_order) values ('$BB', 'Bea Beta', 'bea@beta.test', 0)" > /dev/null
B_STAFF=$(q "select id from public.staff_members where business_id = '$BB'")
# everything a save can touch, for one business (any change shows)
snap() { q "select md5(concat_ws('|',
  (select to_jsonb(b)::text from public.businesses b where b.id = '$1'),
  (select string_agg(to_jsonb(h)::text, ',' order by h.id) from public.business_hours h where h.business_id = '$1'),
  (select string_agg(to_jsonb(s)::text, ',' order by s.id) from public.staff_members s where s.business_id = '$1'),
  (select string_agg(to_jsonb(i)::text, ',' order by i.id) from public.business_invitations i where i.business_id = '$1'),
  (select string_agg(to_jsonb(a)::text, ',' order by a.id) from public.ai_agents a where a.business_id = '$1'),
  (select string_agg(to_jsonb(c)::text, ',' order by c.id) from public.ai_agent_configs c where c.business_id = '$1'),
  (select string_agg(to_jsonb(l)::text, ',') from public.business_languages l where l.business_id = '$1'),
  (select string_agg(to_jsonb(s)::text, ',') from public.spam_settings s where s.business_id = '$1'),
  (select string_agg(to_jsonb(a)::text, ',' order by a.id) from public.automations a where a.business_id = '$1'),
  (select string_agg(to_jsonb(r)::text, ',' order by r.kind) from public.business_report_schedules r where r.business_id = '$1'),
  (select string_agg(to_jsonb(k)::text, ',' order by k.id) from public.knowledge_items k where k.business_id = '$1'),
  (select count(*) from public.audit_logs l where l.business_id = '$1')))"; }   # every column of every row a save can write (4794949581)
q "insert into public.business_members (business_id, user_id, role, status) values ('$BA', '${U}3', 'owner', 'active')" > /dev/null   # 3 is A's own owner (4794949566)
[ "$(q "select count(*) from public.business_members where business_id = '$BA' and user_id = '${U}3' and role = 'owner' and status = 'active'")" = 1 ] && ok "the fixture's user 3 is business A's active owner" || bad "owner membership fixture"
T0=$(q "select clock_timestamp()")   # rows before this are the fixtures' own (written as postgres, no admin)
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
IN[team]="'{\"team\":[{\"id\":\"\",\"key\":\"c7d00000-0000-4000-8000-0000000000a1\",\"name\":\"Ann Alpha\",\"title\":\"Hygienist\",\"phone\":\"\",\"email\":\"ann@alpha.test\"},{\"id\":\"$B_STAFF\",\"name\":\"Not Bea\",\"title\":\"\",\"phone\":\"\",\"email\":\"\"}],
  \"colors\":[\"#8a5a3c\",\"#3c6e8a\"],\"days\":[\"sun\",\"mon\",\"tue\",\"wed\",\"thu\",\"fri\",\"sat\"]}'::jsonb"
IN[receptionist]="'{\"agent_name\":\"Riley\",\"personality\":\"professional\",\"tone\":\"Warm\",\"capabilities\":[\"take_messages\"],
  \"knowledge\":{\"faqs\":[{\"question\":\"Do you take walk ins?\",\"answer\":\"Yes, in the morning.\"}],\"policies\":{},\"restrictions\":[]},
  \"escalation\":{\"triggers\":[\"upset_customer\"],\"transfer_to\":{\"type\":\"owner\",\"name\":\"\",\"phone\":\"\"}},
  \"appointment\":{\"can_book\":false,\"can_reschedule\":false,\"can_cancel\":false,\"notes\":\"\"},
  \"voice_config\":{\"greeting\":\"Thanks for calling Alpha Dental. You are speaking with the Zella Voice AI receptionist.\",\"language\":\"en-US\",\"voice_id\":null},
  \"language\":null,\"greeting\":null,\"voice\":{\"changed\":false,\"voice_id\":null},\"audit\":{\"personality\":\"professional\"}}'::jsonb"
IN[integrations]="'{\"choices\":{\"phone\":{\"mode\":\"new_number\",\"area_code\":\"512\",\"forward_from\":\"\",\"forward_when\":\"\"},\"transfer_number\":\"\",\"fallback_number\":\"+15555550123\",
  \"calendar\":\"none\",\"email\":\"none\",\"lead_sources\":{\"meta\":false,\"website\":true,\"google\":false}},
  \"spam\":{\"enabled\":true,\"call_screening\":\"screen\",\"ai_spam_handling\":\"end_politely\",\"repeat_call_limit\":6,\"repeat_window_minutes\":60,\"sms_monitoring\":true,
  \"sms_flood_limit\":10,\"email_monitoring\":true,\"email_flood_limit\":10,\"booking_protection\":true,\"booking_daily_limit\":3,\"auto_restrict\":true,\"notify_high_risk\":true}}'::jsonb"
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
# known <business>: today the team save switches off only the members the screen says it loaded (zella_team_save_rules.sql),
# so on production now each team save names the active ones, as the screen does; before that file the key means nothing
known() { zown_now && printf ' || %s' "'{\"known\":$(q "select coalesce(jsonb_agg(id), '[]') from public.staff_members where business_id = '$1' and is_active")}'::jsonb"; }
# call <step> <business> [actor digit]: the save as the edge function makes it, for that admin (1 by default)
call() { local a="'${U}${3:-1}'"; [ "${3:-1}" = none ] && a=null; [ "${3:-1}" = stranger ] && a="'c7eeeeee-0000-4000-8000-000000000000'"
  if [ "$1" = business ]; then echo "select public.zella_setup_save_business($a, '$2', ${IN[business]}, null, $CTX)"; elif [ "$1" = team ]; then echo "select public.zella_setup_save_team($a, '$2', ${IN[team]}$(known "$2"), $CTX)"; else echo "select public.zella_setup_save_$1($a, '$2', ${IN[$1]}, $CTX)"; fi; }

# ---- who may save (TEN-3, TEN-7, SEC-9): every step, every wrong caller refused, nothing changed
BEFORE_A=$(snap "$BA")
for s in $STEPS; do
  R="$(srv "$(call $s "$BA" 2)")/$(srv "$(call $s "$BA" 3)")/$(srv "$(call $s "$BA" 4)")/$(srv "$(call $s "$BA" 5)")/$(srv "$(call $s "$BA" 6)")/$(srv "$(call $s "$BA" none)")/$(srv "$(call $s "$BA" stranger)")"
  [ "$R" = "NOT_ALLOWED/NOT_ALLOWED/NOT_ALLOWED/NOT_ALLOWED/NOT_ALLOWED/NOT_ALLOWED/NOT_ALLOWED" ] \
    && ok "$s: a forged actor is refused (support admin, the business's own owner, a user, a read only admin, an inactive admin, none, a stranger)" || bad "$s refusals: $R"
  [ "$(as 1 "$(call $s "$BA")")" = permission ] && ok "$s: a signed in admin can't call it directly (server only)" || bad "$s direct call: $(as 1 "$(call $s "$BA")")"
done
[ "$(snap "$BA")" = "$BEFORE_A" ] && ok "the refused saves changed nothing" || bad "a refused save wrote"
[ "$(srv "select public.zella_setup_save_spam('${U}1', 'c7ffffff-0000-0000-0000-000000000000', ${IN[spam]}, $CTX)")" = NOT_FOUND ] && ok "an unknown business: NOT_FOUND" || bad "unknown business"

# ---- a failure after the data write leaves nothing saved: the audit row is the last write, made to fail
q "create function public.zt_audit_down() returns trigger language plpgsql as \$\$ begin raise exception 'ZT_AUDIT_DOWN'; end \$\$" > /dev/null
for s in $STEPS; do
  q "create trigger zt_audit_down before insert on public.audit_logs for each row when (new.business_id = '$BA'::uuid and new.action = '${ACT[$s]}') execute function public.zt_audit_down()" > /dev/null
  R=$(srv "$(call $s "$BA")")
  [ "$R" = ZT_AUDIT_DOWN ] && [ "$(snap "$BA")" = "$BEFORE_A" ] && [ "$(marker "$BA" ${MK[$s]})" = - ] \
    && ok "$s: its own audit row failing (the last write) undoes the data and the marker too (nothing saved)" || bad "$s half saved or stopped earlier: $R"
  q "drop trigger zt_audit_down on public.audit_logs" > /dev/null
done
q "drop function public.zt_audit_down()" > /dev/null

# ---- each save: data, marker and audit row, written by one transaction (the same xmin)
BEFORE_B=$(snap "$BB")
for s in $STEPS; do
  R=$(srv "$(call $s "$BA")")
  TX=$(q "select count(distinct x) from (
      select b.xmin::text as x from public.businesses b where b.id = '$BA'
      union all select (select l.xmin::text from public.audit_logs l where l.business_id = '$BA' and l.action = '${ACT[$s]}' order by l.created_at desc limit 1)) t")
  [ "$(marker "$BA" ${MK[$s]})" != - ] && [ "$TX" = 1 ] \
    && [ "$(q "select count(*) from public.audit_logs l where l.business_id = '$BA' and l.action = '${ACT[$s]}' and l.xmin::text = (select b.xmin::text from public.businesses b where b.id = '$BA')")" = 1 ] \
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
[ "$KEYS" = "automations,business,crm,integrations,operations,owner,receptionist,team" ] && ok "the Phone save (with its spam settings) records the Phone marker; terminology records crm" || bad "markers: $KEYS"

# ---- Phone: the marker only when the spam settings are written too (owner decision, 4 Dec 2026)
PH=$(q "insert into public.businesses (name, industry_id, onboarding_status, setup_data) values ('Phone Only', '$DEN', 'owner_setup', '{}') returning id" | head -1)
NOSPAM=$(q "select quote_literal((${IN[integrations]}) - 'spam') || '::jsonb'")
srv "select public.zella_setup_save_integrations('${U}1', '$PH', $NOSPAM, $CTX)" > /dev/null
[ "$(marker "$PH" integrations)" = - ] && [ "$(q "select setup_data ? 'integrations' from public.businesses where id = '$PH'")" = t ] \
  && ok "a Phone save without its spam settings saves the choices but records no Phone marker" || bad "phone without spam: $(marker "$PH" integrations)"
srv "select public.zella_setup_save_spam('${U}1', '$PH', ${IN[spam]}, $CTX)" > /dev/null
[ "$(marker "$PH" integrations)" != - ] && ok "the spam save after it records the Phone marker (both are written now)" || bad "spam after phone"
PH2=$(q "insert into public.businesses (name, industry_id, onboarding_status, setup_data) values ('Spam Only', '$DEN', 'owner_setup', '{}') returning id" | head -1)
srv "select public.zella_setup_save_spam('${U}1', '$PH2', ${IN[spam]}, $CTX)" > /dev/null
[ "$(marker "$PH2" integrations)" = - ] && ok "a spam save before any Phone choices records no Phone marker" || bad "spam alone marked"
PH4=$(q "insert into public.businesses (name, industry_id, onboarding_status, setup_data) values ('Phone With Spam', '$DEN', 'owner_setup', '{}') returning id" | head -1)
srv "select public.zella_setup_save_integrations('${U}1', '$PH4', ${IN[integrations]}, $CTX)" > /dev/null
[ "$(q "select call_screening || '/' || repeat_call_limit from public.spam_settings where business_id = '$PH4'")" = screen/6 ] && [ "$(marker "$PH4" integrations)" != - ] \
  && [ "$(q "select count(distinct xmin::text) || '/' || count(*) from public.audit_logs where business_id = '$PH4' and action in ('spam.settings_updated', 'integrations.preferences_updated')")" = 1/2 ] \
  && ok "one Phone save writes the spam settings with the choices and the marker, and audits both, in one transaction" || bad "phone with spam: $(q "select call_screening || '/' || repeat_call_limit from public.spam_settings where business_id = '$PH4'")"
PH3=$(q "insert into public.businesses (name, industry_id, onboarding_status, setup_data) values ('Phone Fails', '$DEN', 'owner_setup', '{}') returning id" | head -1)
q "create function public.zt_spam_down() returns trigger language plpgsql as \$\$ begin raise exception 'ZT_SPAM_DOWN'; end \$\$;
   create trigger zt_spam_down before insert or update on public.spam_settings for each row when (new.business_id = '$PH3'::uuid) execute function public.zt_spam_down()" > /dev/null
R7=$(srv "select public.zella_setup_save_integrations('${U}1', '$PH3', ${IN[integrations]}, $CTX)")
q "drop trigger zt_spam_down on public.spam_settings; drop function public.zt_spam_down()" > /dev/null
[ "$R7" = ZT_SPAM_DOWN ] && [ "$(q "select coalesce(setup_data::text, '{}') from public.businesses where id = '$PH3'")" = '{}' ] \
  && ok "a spam write that fails leaves the Phone step unsaved (no choices, no marker)" || bad "spam failure: $R7 / $(q "select setup_data from public.businesses where id = '$PH3'")"
[ "$(q "select setup_data ? 'owner' and setup_data ? 'operations' and setup_data ? 'integrations' from public.businesses where id = '$BA'")" = t ] && ok "each save merges only its own setup_data key" || bad "setup_data keys"

# a retried save is safe: the same request again changes the data to the same values and records one more audit row
AGAIN=$(snap "$BA"); srv "$(call team "$BA")" > /dev/null
[ "$(q "select count(*) from public.staff_members where business_id = '$BA' and is_active")" = 2 ] && ok "team: the same request again adds no second member (retry safe)" || bad "team retry"
# an entry without an id never takes a member another entry names by id (4794547293): two people called Alex
ALEX=$(q "insert into public.staff_members (business_id, name, sort_order) values ('$BA', 'Alex', 5) returning id" | head -1)
ANN=$(q "select id from public.staff_members where business_id = '$BA' and is_active and name = 'Ann Alpha'"); NOTB=$(q "select id from public.staff_members where business_id = '$BA' and is_active and name = 'Not Bea'")
TWO_ALEX="'{\"team\":[{\"id\":\"$ANN\",\"name\":\"Ann Alpha\",\"title\":\"Hygienist\",\"phone\":\"\",\"email\":\"ann@alpha.test\"},{\"id\":\"$NOTB\",\"name\":\"Not Bea\",\"title\":\"\",\"phone\":\"\",\"email\":\"\"},{\"id\":\"\",\"name\":\"Alex\",\"title\":\"New\",\"phone\":\"\",\"email\":\"\"},{\"id\":\"$ALEX\",\"name\":\"Alex\",\"title\":\"Old\",\"phone\":\"\",\"email\":\"\"}],\"colors\":[\"#8a5a3c\"],\"days\":[\"sun\",\"mon\",\"tue\",\"wed\",\"thu\",\"fri\",\"sat\"]}'::jsonb"
R6=$(srv "select (r ->> 'team') || '/' || (r ->> 'added') from (select public.zella_setup_save_team('${U}1', '$BA', $TWO_ALEX $(known "$BA"), $CTX) r) x")
[ "$R6" = 4/1 ] && [ "$(q "select string_agg(coalesce(title, '-'), ',' order by title) from public.staff_members where business_id = '$BA' and is_active and name = 'Alex'")" = New,Old ] \
  && [ "$(q "select title from public.staff_members where id = '$ALEX'")" = Old ] \
  && ok "team: a member named by id stays theirs; an entry without an id is a new member" || bad "two Alex: $R6 / $(q "select string_agg(coalesce(title, '-'), ',') from public.staff_members where business_id = '$BA' and is_active and name = 'Alex'")"
srv "$(call team "$BA")" > /dev/null   # back to the fixture's team

# ---- the first save makes the business: one creation key, one business (BIZ-14), its marker and audit with it
KEY=c7aaaaaa-0000-4000-8000-000000000001
NEWB=$(srv "select public.zella_setup_save_business('${U}1', null, ${IN[business]}, '$KEY', $CTX) ->> 'businessId'")
AGAIN=$(srv "select public.zella_setup_save_business('${U}1', null, jsonb_set(${IN[business]}, '{name}', '\"Renamed On Retry\"'), '$KEY', $CTX) ->> 'businessId'")
[ -n "$NEWB" ] && [ "$NEWB" = "$AGAIN" ] && [ "$(marker "$NEWB" business)" != - ] && [ "$(q "select count(*) from public.audit_logs where business_id = '$NEWB' and action = 'business.draft_created'")" = 1 ] \
  && [ "$(q "select coalesce(setup_data ->> 'saved_steps_from', 'none') from public.businesses where id = '$NEWB'")" = none ] \
  && [ "$(q "select name from public.businesses where id = '$NEWB'")" = "Alpha Dental Care" ] \
  && [ "$(srv "select public.zella_setup_save_business('${U}1', null, jsonb_set(${IN[business]}, '{name}', '\"Renamed Again\"'), '$KEY', $CTX) #>> '{values,name}'")" = "Alpha Dental Care" ] \
  && ok "the first save creates the draft with its marker and audit; a retry with the same key returns it as stored, without writing" || bad "create: $NEWB / $AGAIN / $(q "select name from public.businesses where id = '$NEWB'")"
# a first save with no creation key (an older wizard) makes one draft too, through the one argument draft function
NOKEY=$(srv "select public.zella_setup_save_business('${U}1', null, jsonb_set(${IN[business]}, '{name}', '\"No Key Dental\"'), null, $CTX) ->> 'businessId'")
[ -n "$NOKEY" ] && [ "$(q "select count(*) from public.businesses where name = 'No Key Dental'")" = 1 ] && [ "$(marker "$NOKEY" business)" != - ] \
  && ok "a first save without a creation key creates one draft, with its marker" || bad "no key first save: $NOKEY"
# production lets a business go live, and sends its owner's invitation, only with a fallback number saved: numbered gives it one,
# unnumbered takes it away again once the business is back in setup, as the checks after it expect
numbered() { q "update public.ai_agent_configs set escalation_rules = coalesce(escalation_rules, '{}') || '{\"fallback_number\": \"+12125550186\"}' where business_id = '$1'" > /dev/null; }
unnumbered() { q "update public.ai_agent_configs set escalation_rules = escalation_rules - 'fallback_number' where business_id = '$1'" > /dev/null; }
numbered "$BB"
# F5: a creation key of a business past the draft stage is refused, and that business is not touched
USED=c7aaaaaa-0000-4000-8000-0000000000bb
q "update public.businesses set creation_key = '$USED', onboarding_status = 'active', is_active = true where id = '$BB'" > /dev/null
B_ACTIVE=$(snap "$BB")
[ "$(srv "select public.zella_setup_save_business('${U}1', null, ${IN[business]}, '$USED', $CTX)")" = CREATION_KEY_USED ] && [ "$(snap "$BB")" = "$B_ACTIVE" ] \
  && ok "a creation key of a business past the draft stage is refused (CREATION_KEY_USED) and that business is untouched" || bad "creation key reuse"
q "update public.businesses set creation_key = null, onboarding_status = 'owner_setup', is_active = false where id = '$BB'" > /dev/null

# ---- refusals in words, nothing saved
q "update public.businesses set onboarding_status = 'active' where id = '$BB'" > /dev/null
[ "$(srv "select public.zella_setup_save_business('${U}1', '$BB', jsonb_set(${IN[business]}, '{industry_id}', to_jsonb('$SAL'::text)), null, $CTX)")" = INDUSTRY_LOCKED ] && ok "business: the industry can't change after setup is finished (INDUSTRY_LOCKED)" || bad "industry lock"
q "update public.businesses set onboarding_status = 'owner_setup' where id = '$BB'" > /dev/null; unnumbered "$BB"; numbered "$BA"
q "update public.business_invitations set status = 'sent' where business_id = '$BA'" > /dev/null; unnumbered "$BA"
[ "$(srv "select public.zella_setup_save_owner('${U}1', '$BA', '{\"name\":\"Ada\",\"email\":\"other@alpha.test\",\"phone\":\"\"}'::jsonb, $CTX)")" = INVITE_EMAIL_LOCKED ] && ok "owner: a sent invitation's email can't change here (INVITE_EMAIL_LOCKED)" || bad "invite lock"
[ "$(srv "select public.zella_setup_save_owner('${U}1', '$BB', ${IN[owner]}, $CTX)")" = INVITE_ELSEWHERE ] && ok "owner: an email with a pending invitation for another business is refused (INVITE_ELSEWHERE)" || bad "invite elsewhere"
NOREC=$(q "insert into public.businesses (name, industry_id, onboarding_status, setup_data) values ('No Receptionist', '$DEN', 'ai_setup', '{}') returning id" | head -1)
[ "$(srv "$(call receptionist "$NOREC")")/$(srv "$(call operations "$NOREC")")" = "NO_RECEPTIONIST/NO_RECEPTIONIST" ] && ok "receptionist and operations: a business without a receptionist is refused before anything is written" || bad "no receptionist"

# ---- no elevation (F1): two saves in one transaction work, and the request's claims are the same after a save
TWO=$("${P[@]}" -c "begin; select set_config('request.jwt.claims', '{\"role\":\"service_role\"}', true) is null; set local role service_role;
  select current_setting('request.jwt.claims') || '|' || coalesce(current_setting('zella.actor', true), '');
  select public.zella_setup_save_terminology('${U}1', '$BA', ${IN[terminology]}, $CTX) is not null;
  select public.zella_setup_save_spam('${U}1', '$BA', ${IN[spam]}, $CTX) is not null;
  select current_setting('request.jwt.claims') || '|' || coalesce(current_setting('zella.actor', true), '') || '|' || coalesce(auth.uid()::text, 'none'); commit;" 2>&1 | tr '\n' ' ')
[ "$TWO" = 'f {"role":"service_role"}| t t {"role":"service_role"}||none ' ] && ok "two saves in one transaction work, and the claims and the actor are the same after them (no elevation)" || bad "two saves / claims: $TWO"
CL=$(as 1 "select current_setting('request.jwt.claims')::jsonb ->> 'sub'")
[ "$CL" = "${U}1" ] && ok "a signed in admin's own claims are never changed by this file (nothing sets them)" || bad "claims: $CL"

# ---- the inner audit writers name the admin (F2, sql/zella_setup_actor.sql)
q "insert into public.appointments (business_id, staff_id, title, start_time, end_time, status)
   select '$BA', id, 'Visit', now() + interval '2 days', now() + interval '2 days 30 minutes', 'scheduled' from public.staff_members where business_id = '$BA' and name = 'Ann Alpha'" > /dev/null
REPORT=$(echo "${IN[automations]}" | sed 's/"early":false/"daily_report":{"enabled":true,"hour":8,"roles":["owner"],"period":"yesterday"},"early":false/')
R1=$(srv "select public.zella_setup_save_automations('${U}1', '$BA', $REPORT, $CTX) is not null")
[ "$(q "select enabled || '/' || local_hour || '/' || coalesce(updated_by::text, 'none') from public.business_report_schedules where business_id = '$BA' and kind = 'daily_summary'")" = "true/8/${U}1" ] \
  && [ "$(q "select string_agg(distinct coalesce(user_id::text, 'none'), ',') from public.audit_logs where business_id = '$BA' and action = 'report_schedule_changed'")" = "${U}1" ] \
  && ok "daily report on: saved as the server, and the schedule and its audit row name the admin" || bad "daily report: $R1 / $(q "select enabled, updated_by from public.business_report_schedules where business_id = '$BA'")"
TEAM1=$(echo "${IN[team]}" | sed 's/{"id":"","key":"[^"]*","name":"Ann Alpha"[^}]*},//')
R2=$(srv "select public.zella_setup_save_team('${U}1', '$BA', $TEAM1 $(known "$BA"), $CTX) ->> 'removed'")
[ "$R2" -ge 1 ] 2>/dev/null && [ "$(q "select is_active from public.staff_members where business_id = '$BA' and name = 'Ann Alpha'")" = f ] \
  && ok "the team save switches off a member who has a future appointment (the server path of the availability rules)" || bad "staff with appointment: $R2"
srv "$(call operations "$BA")" > /dev/null; srv "$(call receptionist "$BA")" > /dev/null
srv "$(call operations "$BA")" > /dev/null; srv "$(call receptionist "$BA")" > /dev/null
KN=$(q "select count(*) || '/' || count(distinct source_key) || '/' || count(*) filter (where source_key is null) from public.knowledge_items where business_id = '$BA' and status <> 'archived' and source_key is not null")
[ "${KN%%/*}" -ge 1 ] 2>/dev/null && [ "$(echo "$KN" | cut -d/ -f1)" = "$(echo "$KN" | cut -d/ -f2)" ] \
  && ok "setup knowledge keeps its source_key and a second save adds no duplicates ($KN)" || bad "setup knowledge: $KN"
[ "$(q "select string_agg(distinct coalesce(created_by::text, 'none'), ',') from public.knowledge_items where business_id = '$BA' and created_at > '$T0'")" = "${U}1" ] \
  && [ "$(q "select string_agg(distinct coalesce(changed_by::text, 'none'), ',') from public.knowledge_versions where business_id = '$BA' and created_at > '$T0'")" = "${U}1" ] \
  && ok "setup knowledge items and their versions name the admin" || bad "knowledge actor: $(q "select string_agg(distinct coalesce(created_by::text, 'none'), ',') from public.knowledge_items where business_id = '$BA'") / $(q "select string_agg(distinct coalesce(changed_by::text, 'none'), ',') from public.knowledge_versions where business_id = '$BA'")"
PRIV=$(q "select count(*) || '/' || string_agg(distinct coalesce(user_id::text, 'none'), ',') from public.audit_logs where business_id in ('$BA', '$NEWB') and action like 'privileged%' and created_at > '$T0'")
[ "${PRIV%%/*}" -ge 1 ] 2>/dev/null && [ "${PRIV#*/}" = "${U}1" ] \
  && ok "the privileged change audit rows written inside the saves name the admin ($PRIV)" || bad "privileged audit actor: $PRIV"
[ "$(q "select coalesce(user_id::text, 'none') from public.audit_logs where business_id = '$BA' and action = 'terminology.updated' order by created_at desc limit 1")" = "${U}1" ] && ok "each save's own audit row names the admin" || bad "save audit actor"
LANG=$(echo "${IN[receptionist]}" | sed 's/"language":null,"greeting":null/"language":"en-US+es-US","greeting":"Thanks for calling Alpha Dental. You are speaking with the Zella Voice AI receptionist."/')
R5=$(srv "select public.zella_setup_save_receptionist('${U}1', '$BA', $LANG, $CTX) is not null")
[ "$(q "select count(*) || '/' || string_agg(distinct coalesce(user_id::text, 'none'), ',') from public.audit_logs where business_id = '$BA' and action = 'receptionist.languages_changed' and created_at > '$T0'")" = "1/${U}1" ] \
  && ok "a language change made by the receptionist save is audited with the admin's name" || bad "languages_changed actor: $R5 / $(q "select count(*) || '/' || string_agg(distinct coalesce(user_id::text, 'none'), ',') from public.audit_logs where business_id = '$BA' and action = 'receptionist.languages_changed' and created_at > '$T0'")"
# A database-visible barrier for the races (4794912748): a controller session holds an advisory lock; the first save ends
# its transaction by waiting for that lock, so it holds the business row; the second session is then seen waiting for
# the row (a lock wait that is not the advisory one) before the controller lets the first one commit.
hold() { "${P[@]}" -c "select pg_advisory_lock($1); select pg_sleep(120)" > /dev/null 2>&1 & echo $!; }
seen() { local n; for n in $(seq 200); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and pid <> pg_backend_pid() and $1")" -ge 1 ] && return 0; sleep 0.05; done; return 1; }
release() { q "select pg_terminate_backend(pid) from pg_stat_activity where datname = current_database() and query like '%pg_advisory_lock($1)%' and query not like '%pg_terminate_backend%'" > /dev/null; }
# a live sync never puts back a language that a later save chose (4794547277): a receptionist save for Spanish holds the
# business; a sync started meanwhile waits for it and then reads Spanish
SPANISH=$(echo "${IN[receptionist]}" | sed 's/"language":null,"greeting":null/"language":"es-US","greeting":"Gracias por llamar a Alpha Dental. Habla con la recepcionista de IA de Zella Voice."/; s/"language":"en-US","voice_id":null/"language":"es-US","voice_id":null/')
CTL=$(hold 7770); seen "query like '%pg_advisory_lock(7770)%' and state = 'active' and wait_event = 'PgSleep'" || bad "barrier: the controller didn't take its lock"
"${P[@]}" -c "begin; select set_config('request.jwt.claims', '{\"role\":\"service_role\"}', true) is null; set local role service_role;
  select public.zella_setup_save_receptionist('${U}1', '$BA', $SPANISH, $CTX) is not null; select pg_advisory_xact_lock(7770); commit;" > /dev/null 2>&1 &
SAVE=$!; seen "wait_event = 'advisory' and query like '%zella_setup_save_receptionist%'"; AT_BARRIER=$?
"${P[@]}" -c "begin; set local role service_role; select public.zella_setup_live_sync('$BA'); commit;" > /dev/null 2>&1 &
SYNC=$!; seen "wait_event_type = 'Lock' and wait_event <> 'advisory' and query like '%zella_setup_live_sync%'"; BLOCKED=$?
release 7770; wait "$SAVE"; RC1=$?; wait "$SYNC"; RC2=$?; wait "$CTL" 2>/dev/null
[ $AT_BARRIER = 0 ] && [ $BLOCKED = 0 ] && [ $RC1 = 0 ] && [ $RC2 = 0 ] \
  && [ "$(q "select primary_language from public.business_languages where business_id = '$BA'")" = es ] && [ "$(q "select voice_config ->> 'language' from public.ai_agent_configs where business_id = '$BA'")" = es-US ] \
  && ok "a sync running during a newer save is seen waiting for it, then keeps its language (never the older one)" || bad "stale sync: barrier $AT_BARRIER blocked $BLOCKED rc $RC1/$RC2 $(q "select primary_language from public.business_languages where business_id = '$BA'")"
srv "$(call receptionist "$BA")" > /dev/null   # back to English
# two owner saves for different drafts with the same new email at once: one wins, the other is refused (4794547282)
OA=$(q "insert into public.businesses (name, industry_id, onboarding_status, setup_data) values ('Race One', '$DEN', 'owner_setup', '{}') returning id" | head -1)
OB=$(q "insert into public.businesses (name, industry_id, onboarding_status, setup_data) values ('Race Two', '$DEN', 'owner_setup', '{}') returning id" | head -1)
RACE_OWNER="'{\"name\":\"Rae\",\"email\":\"rae@race.test\",\"phone\":\"\"}'::jsonb"
CTL=$(hold 7771); seen "query like '%pg_advisory_lock(7771)%' and state = 'active' and wait_event = 'PgSleep'" || bad "barrier: the controller didn't take its lock"
"${P[@]}" -c "begin; select set_config('request.jwt.claims', '{\"role\":\"service_role\"}', true) is null; set local role service_role;
  select public.zella_setup_save_owner('${U}1', '$OA', $RACE_OWNER, $CTX) is not null; select pg_advisory_xact_lock(7771); commit;" > /dev/null 2>&1 &
FIRST=$!; seen "wait_event = 'advisory' and query like '%zella_setup_save_owner%''$OA''%'"; AT_BARRIER=$?
OUT2=$(mktemp); (srv "select public.zella_setup_save_owner('${U}1', '$OB', $RACE_OWNER, $CTX)" > "$OUT2") &
SECOND_PID=$!; seen "wait_event_type = 'Lock' and query like '%zella_setup_save_owner%''$OB''%'"; BLOCKED=$?   # waits on the email's lock
release 7771; wait "$FIRST"; RC1=$?; wait "$SECOND_PID"; SECOND=$(cat "$OUT2"); rm -f "$OUT2"; wait "$CTL" 2>/dev/null
[ $AT_BARRIER = 0 ] && [ $BLOCKED = 0 ] && [ $RC1 = 0 ] && [ "$SECOND" = INVITE_ELSEWHERE ] && [ "$(q "select count(*) from public.business_invitations where email = 'rae@race.test' and status in ('pending', 'sent')")" = 1 ] \
  && ok "owner: two saves at once can't invite one email to two businesses (the second is seen waiting, then INVITE_ELSEWHERE)" || bad "owner race: barrier $AT_BARRIER blocked $BLOCKED rc $RC1 second $SECOND / $(q "select count(*) from public.business_invitations where email = 'rae@race.test'")"

# ---- the server's input is still checked (F3): the switch is a real boolean; actions carry only a type
AUT_STR=$(echo "${IN[automations]}" | sed 's/"start_on_save":false/"start_on_save":"true"/')
AUT_NONE=$(echo "${IN[automations]}" | sed 's/,"start_on_save":false//')
AUT_ACT=$(echo "${IN[automations]}" | sed 's/\[{"type":"send_sms"}\]/[{"type":"send_sms","to":"+15555550100","body":"hi"}]/')
AUT_TYPE=$(echo "${IN[automations]}" | sed 's/"trigger_type":"appointment_reminder"/"trigger_type":"Any Thing!"/')
R3="$(srv "select public.zella_setup_save_automations('${U}1', '$BA', $AUT_STR, $CTX)")/$(srv "select public.zella_setup_save_automations('${U}1', '$BA', $AUT_NONE, $CTX)")"
[ "$R3" = "INVALID_INPUT/INVALID_INPUT" ] && ok "start_on_save must be sent, as a true or false value (never a string)" || bad "start_on_save checks: $R3"
R4="$(srv "select public.zella_setup_save_automations('${U}1', '$BA', $AUT_ACT, $CTX)")/$(srv "select public.zella_setup_save_automations('${U}1', '$BA', $AUT_TYPE, $CTX)")"
[ "$R4" = "INVALID_INPUT/INVALID_INPUT" ] && [ "$(q "select count(*) from public.automations where business_id = '$BA' and actions::text like '%body%'")" = 0 ] \
  && ok "an action carrying more than its type, or an unknown kind of trigger, is refused and nothing is stored" || bad "actions checks: $R4"

# ---- the audit rows say what was saved (F4), and the request details are marked as reported by the client
srv "select public.zella_setup_save_terminology('${U}1', '$BA', '{\"overrides\":{\"customers\":\"Clients\"},\"requested\":{\"customers\":\"Patients\"}}'::jsonb, '{\"ip\":\"10.9.9.9\",\"user_agent\":\"forged\"}'::jsonb)" > /dev/null
[ "$(q "select new_data -> 'overrides' ->> 'customers' from public.audit_logs where business_id = '$BA' and action = 'terminology.updated' order by created_at desc limit 1")" = "$(q "select terminology_overrides ->> 'customers' from public.businesses where id = '$BA'")" ] \
  && ok "terminology: the audit row says the words that were saved, never the request's own version" || bad "terminology audit"
[ "$(q "select (new_data ->> 'client_reported')::text || '|' || host(ip_address) || '|' || user_agent from public.audit_logs where business_id = '$BA' and action = 'terminology.updated' order by created_at desc limit 1")" = '["ip_address", "user_agent"]|10.9.9.9|forged' ] \
  && ok "the IP and user agent are stored and marked as reported by the client" || bad "client reported: $(q "select new_data from public.audit_logs where business_id = '$BA' and action = 'terminology.updated' order by created_at desc limit 1")"
srv "$(call integrations "$BA")" > /dev/null; srv "$(call automations "$BA")" > /dev/null
[ "$(q "select a.new_data - 'client_reported' = jsonb_build_object('phone_mode', b.setup_data #> '{integrations,phone,mode}', 'calendar', b.setup_data #> '{integrations,calendar}', 'email', b.setup_data #> '{integrations,email}', 'lead_sources', b.setup_data #> '{integrations,lead_sources}')
     from public.audit_logs a, public.businesses b where a.business_id = '$BA' and b.id = '$BA' and a.action = 'integrations.preferences_updated' order by a.created_at desc limit 1")" = t ] \
  && ok "integrations: the audit row is the choices as saved" || bad "integrations audit: $(q "select new_data from public.audit_logs where business_id = '$BA' and action = 'integrations.preferences_updated' order by created_at desc limit 1")"
[ "$(q "select a.new_data -> 'enabled' = (select coalesce(jsonb_agg(t.trigger_type order by t.trigger_type), '[]') from public.automations t where t.business_id = '$BA' and t.status <> 'disabled' and t.trigger_type = 'appointment_reminder')
     from public.audit_logs a where a.business_id = '$BA' and a.action = 'automations.updated' order by a.created_at desc limit 1")" = t ] \
  && ok "automations: the audit row lists what is switched on as saved" || bad "automations audit"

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
# the owner, Phone and receptionist saves mark the live receptionist update as pending until a sync succeeds
srv "$(call owner "$BA")" > /dev/null; srv "$(call integrations "$BA")" > /dev/null; srv "$(call receptionist "$BA")" > /dev/null
[ "$(q "select string_agg(k, ',' order by k) from jsonb_object_keys((select setup_data -> 'live_sync_pending' from public.businesses where id = '$BA')) k")" = "integrations,owner,receptionist" ] \
  && ok "each save that changes what the live receptionist reads leaves it pending (owner, Phone, receptionist)" || bad "pending after saves: $(q "select setup_data -> 'live_sync_pending' from public.businesses where id = '$BA'")"
q "update public.ai_agent_configs set escalation_rules = '{\"transfer_to\":{\"type\":\"owner\"}}' where business_id = '$BA'" > /dev/null
SYNC=$("${P[@]}" -c "begin; set local role service_role; select public.zella_setup_live_sync('$BA'); commit;" 2>&1 | grep '^{')
[ "$(q "select coalesce(setup_data -> 'live_sync_pending', '{}')::text from public.businesses where id = '$BA'")" = '{}' ] \
  && [ "$(q "select escalation_rules ->> 'transfer_number' || '|' || (escalation_rules ->> 'fallback_number') from public.ai_agent_configs where business_id = '$BA'")" = "+15555550111|+15555550123" ] \
  && ok "the live sync puts the owner's phone and the fallback number into the receptionist's rules ($SYNC)" || bad "live sync: $SYNC"
[ "$("${P[@]}" -c "begin; set local role service_role; select jsonb_array_length(public.zella_setup_live_sync('$NOREC') -> 'warnings') > 0; commit;" 2>&1 | grep -E '^(t|f)$')" = t ] && ok "the live sync of a business without a receptionist answers a warning, never an error" || bad "live sync warning"
q "update public.businesses set setup_data = setup_data || '{\"live_sync_pending\":{\"owner\":\"x\"}}' where id = '$NOREC'" > /dev/null
"${P[@]}" -c "begin; set local role service_role; select public.zella_setup_live_sync('$NOREC'); commit;" > /dev/null 2>&1
[ "$(q "select setup_data -> 'live_sync_pending' ->> 'owner' from public.businesses where id = '$NOREC'")" = x ] && ok "a sync with warnings leaves the update pending" || bad "pending cleared on warnings"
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
  select count(*) from off where std is distinct from case when cur = 'active' then 'active' else 'paused' end
     or rule is distinct from case when (select act from b where b.k = off.k) then 'active' else 'paused' end or offed is distinct from 'disabled'")   # a null status counts as a failure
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
  and (coalesce((old_data - 'config_hash')::text, '') || coalesce((new_data - 'config_hash')::text, '')) ~ '[A-Za-z0-9._%+-]{2,}@[A-Za-z0-9.-]+\.[a-z]{2,}|[0-9]{7,}'")   # config_hash (an md5, checked below) is left out by name, so its digits never read as a number and nothing else is blanked
[ -z "$LEAK" ] && ok "no audit row of a save holds a full email or phone number" || bad "audit leaks: $LEAK"
HASHES="select bool_and((old_data ->> 'config_hash' ~ '^[0-9a-f]{32}\$' and new_data ->> 'config_hash' ~ '^[0-9a-f]{32}\$') is true) from public.audit_logs where business_id = '$BA' and action = 'ai_receptionist.updated'"
# a row with no hash at all fails the check too (bool_and skips nulls, so each row is made true or false first; 4794912754)
[ "$(q "begin; insert into public.audit_logs (business_id, action, entity_type, old_data, new_data) values ('$BA', 'ai_receptionist.updated', 'ai_agent', '{}', '{}'); $HASHES; rollback" | grep -E '^(t|f)$')" = f ] \
  && ok "the hash check fails when any receptionist audit row has no hash" || bad "hash check ignores a missing hash"
[ "$(q "$HASHES")" = t ] \
  && [ "$(q "select bool_or(old_data ->> 'config_hash' <> new_data ->> 'config_hash') from public.audit_logs where business_id = '$BA' and action = 'ai_receptionist.updated'")" = t ] \
  && ok "receptionist edits record which configuration calls got before and after (COM-04)" || bad "config hash"
[ "$(q "select (old_data ? 'name') and (old_data ? 'timezone') and not (old_data ? 'email') from public.audit_logs where business_id = '$BA' and action = 'business.updated'")" = t ] \
  && ok "business: the audit keeps the fields that changed, before and after" || bad "business old_data"

# ---- review fixes (#167 6182779115, #182 6182821738)
# a website with credentials in it is saved, and the audit says only that it changed (4794912710, CWE-532)
SECRET_WEB=$(echo "${IN[business]}" | sed 's#"website":""#"website":"https://user:tok3n-abcdef@alpha.test/book?key=s3cr3t"#')
srv "select public.zella_setup_save_business('${U}1', '$BA', $SECRET_WEB, null, $CTX) is not null" > /dev/null
[ "$(q "select website from public.businesses where id = '$BA'")" = "https://user:tok3n-abcdef@alpha.test/book?key=s3cr3t" ] \
  && [ "$(q "select count(*) from public.audit_logs where business_id = '$BA' and (coalesce(old_data::text, '') || new_data::text) like '%tok3n%'")" = 0 ] \
  && [ "$(q "select new_data -> 'contact_fields_changed' ? 'website' from public.audit_logs where business_id = '$BA' and action = 'business.updated' order by created_at desc limit 1")" = t ] \
  && ok "business: a website is saved, and its audit row names only that it changed (no URL, no credentials)" || bad "website audit: $(q "select new_data from public.audit_logs where business_id = '$BA' and action = 'business.updated' order by created_at desc limit 1")"
srv "$(call business "$BA")" > /dev/null
# a revoked owner invitation is left as it is; the save makes a new pending one (4794949526)
RV=$(q "insert into public.businesses (name, industry_id, onboarding_status, setup_data) values ('Revoked Owner', '$DEN', 'owner_setup', '{}') returning id" | head -1)
q "insert into public.business_invitations (business_id, email, owner_name, status, role, invited_by) values ('$RV', 'old@revoked.test', 'Old', 'revoked', 'owner', '${U}1')" > /dev/null || bad "revoked invitation fixture"
REV_ROW=$(q "select to_jsonb(i)::text from public.business_invitations i where business_id = '$RV'")
srv "select public.zella_setup_save_owner('${U}1', '$RV', '{\"name\":\"New Owner\",\"email\":\"new@revoked.test\",\"phone\":\"\"}'::jsonb, $CTX) is not null" > /dev/null
[ "$(q "select to_jsonb(i)::text from public.business_invitations i where business_id = '$RV' and status = 'revoked'")" = "$REV_ROW" ] \
  && [ "$(q "select count(*) || '/' || string_agg(email, ',') from public.business_invitations where business_id = '$RV' and status = 'pending'")" = "1/new@revoked.test" ] \
  && ok "owner: a revoked invitation stays revoked and unchanged; the save makes a new pending one" || bad "revoked invitation: $(q "select string_agg(email || ':' || status, ',') from public.business_invitations where business_id = '$RV'")"
# team ids: compared as UUIDs (any letter case), never repeated, and a new row is known by its client key, never by its
# name and email (4794912719, 4794912724, 4794949531)
TB=$(q "insert into public.businesses (name, industry_id, onboarding_status, setup_data) values ('Team Keys', '$DEN', 'industry_setup', '{}') returning id" | head -1)
OLD_ALEX=$(q "insert into public.staff_members (business_id, name, sort_order) values ('$TB', 'Alex', 0) returning id" | head -1)
UPPER=$(echo "$OLD_ALEX" | tr a-f A-F)
TEAM_J() { echo "'{\"team\":[$1],\"colors\":[\"#8a5a3c\"],\"days\":[\"sun\",\"mon\",\"tue\",\"wed\",\"thu\",\"fri\",\"sat\"]}'::jsonb"; }
R=$(srv "select (r ->> 'team') || '/' || (r ->> 'added') from (select public.zella_setup_save_team('${U}1', '$TB', $(TEAM_J "{\"id\":\"\",\"name\":\"Alex\",\"title\":\"New\"},{\"id\":\"$UPPER\",\"name\":\"Alex\",\"title\":\"Old\"}") $(known "$TB"), $CTX) r) x")
[ "$R" = 2/1 ] && [ "$(q "select title from public.staff_members where id = '$OLD_ALEX' and is_active")" = Old ] \
  && [ "$(q "select count(*) from public.staff_members where business_id = '$TB' and is_active and name = 'Alex'")" = 2 ] \
  && ok "team: an id in upper case is the same member; a new entry never takes that member's row" || bad "upper case id: $R / $(q "select string_agg(id || ':' || coalesce(title, '-') || ':' || is_active, ',') from public.staff_members where business_id = '$TB'")"
TB_BEFORE=$(snap "$TB")
[ "$(srv "select public.zella_setup_save_team('${U}1', '$TB', $(TEAM_J "{\"id\":\"$OLD_ALEX\",\"name\":\"Alex\"},{\"id\":\"$UPPER\",\"name\":\"Alex Two\"}") $(known "$TB"), $CTX)")" = INVALID_INPUT ] && [ "$(snap "$TB")" = "$TB_BEFORE" ] \
  && ok "team: one member's id named twice is refused (INVALID_INPUT) and nothing changes" || bad "repeated id"
# Alex is removed and a different Alex is added in the same save: a new member, and the old one is switched off
R=$(srv "select (r ->> 'added') || '/' || (r ->> 'removed') from (select public.zella_setup_save_team('${U}1', '$TB', $(TEAM_J "{\"id\":\"\",\"name\":\"Alex\",\"title\":\"Replacement\"}") $(known "$TB"), $CTX) r) x")
[ "$R" = 1/2 ] && [ "$(q "select is_active from public.staff_members where id = '$OLD_ALEX'")" = f ] \
  && [ "$(q "select count(*) from public.staff_members where business_id = '$TB' and is_active and name = 'Alex' and title = 'Replacement' and id <> '$OLD_ALEX'")" = 1 ] \
  && ok "team: a new Alex replacing a removed Alex is a new member (never the old one's row, appointments or hours)" || bad "replacement: $R"
# a retry of a new member whose first answer was lost: the same client key, the same member
KIM="{\"id\":\"\",\"key\":\"c7d00000-0000-4000-8000-0000000000b2\",\"name\":\"Kim\",\"title\":\"\"}"
srv "select public.zella_setup_save_team('${U}1', '$TB', $(TEAM_J "$KIM") $(known "$TB"), $CTX) is not null" > /dev/null
srv "select public.zella_setup_save_team('${U}1', '$TB', $(TEAM_J "$KIM") $(known "$TB"), $CTX) is not null" > /dev/null
[ "$(q "select count(*) from public.staff_members where business_id = '$TB' and is_active and name = 'Kim'")" = 1 ] \
  && ok "team: a retried new member with the same client key is the same member" || bad "client key retry: $(q "select count(*) from public.staff_members where business_id = '$TB' and name = 'Kim'")"
[ "$(srv "select public.zella_setup_save_team('${U}1', '$TB', $(TEAM_J "{\"id\":\"\",\"key\":\"not-a-uuid\",\"name\":\"Lee\"}") $(known "$TB"), $CTX)")" = INVALID_INPUT ] \
  && ok "team: a client key that isn't a UUID is refused" || bad "bad key"
# Phone choices without their spam settings: no marker and the ladder stays, so resume never skips the receptionist; the
# spam save then completes Phone, keeping the ladder before it (4794949543)
PH=$(q "insert into public.businesses (name, industry_id, onboarding_status, setup_data) values ('Phone First', '$DEN', 'industry_setup', '{}') returning id" | head -1)
CHOICES=$(q "select (${IN[integrations]} - 'spam')::text" | sed "s/'/''/g"); CHOICES="'$CHOICES'::jsonb"
srv "select public.zella_setup_save_integrations('${U}1', '$PH', $CHOICES, $CTX) is not null" > /dev/null
[ "$(q "select onboarding_status || '/' || coalesce(setup_data -> 'saved_steps' ->> 'integrations', '-') from public.businesses where id = '$PH'")" = "industry_setup/-" ] \
  && ok "Phone choices without spam settings: no marker and the ladder doesn't move" || bad "choices only: $(q "select onboarding_status from public.businesses where id = '$PH'")"
srv "select public.zella_setup_save_spam('${U}1', '$PH', ${IN[spam]}, $CTX) is not null" > /dev/null
[ "$(q "select onboarding_status || '/' || (setup_data -> 'saved_steps' ? 'integrations') || '/' || coalesce(setup_data ->> 'saved_steps_from', '-') from public.businesses where id = '$PH'")" = "communications_setup/true/industry_setup" ] \
  && ok "then the spam save completes Phone, and the ladder before it is the one kept (the receptionist still isn't saved)" || bad "spam after choices: $(q "select onboarding_status || '/' || coalesce(setup_data ->> 'saved_steps_from', '-') from public.businesses where id = '$PH'")"
# a transfer number changed in admin call routing (its source left as setup) is never replaced by a setup save (4794949688)
srv "$(call integrations "$BA")" > /dev/null; "${P[@]}" -c "begin; set local role service_role; select public.zella_setup_live_sync('$BA'); commit;" > /dev/null 2>&1
SETUP_NUM=$(q "select escalation_rules ->> 'transfer_number' from public.ai_agent_configs where business_id = '$BA'")
q "update public.ai_agent_configs set escalation_rules = escalation_rules || '{\"transfer_number\":\"+15555550999\"}' where business_id = '$BA'" > /dev/null   # as zella_admin_ops does
srv "select public.zella_setup_save_owner('${U}1', '$BA', '{\"name\":\"Ada Alpha\",\"email\":\"ada@alpha.test\",\"phone\":\"+15555550112\"}'::jsonb, $CTX) is not null" > /dev/null
"${P[@]}" -c "begin; set local role service_role; select public.zella_setup_live_sync('$BA'); commit;" > /dev/null 2>&1
[ -n "$SETUP_NUM" ] && [ "$(q "select escalation_rules ->> 'transfer_number' from public.ai_agent_configs where business_id = '$BA'")" = "+15555550999" ] \
  && ok "a transfer number changed in admin call routing stays when a later setup save picks another" || bad "admin transfer overwritten: $SETUP_NUM -> $(q "select escalation_rules ->> 'transfer_number' from public.ai_agent_configs where business_id = '$BA'")"
if ! zown_now; then
srv "$(call owner "$BA")" > /dev/null

# ---- drift (DB-3): a changed function makes the apply and the rollback stop, changing nothing
q "create or replace function public.zella_setup_save_spam(p_actor uuid, p_business_id uuid, p_input jsonb, p_context jsonb) returns jsonb language sql as \$\$ select '{}'::jsonb \$\$" > /dev/null
[ "$("${P[@]}" -f "$F" 2>&1 | grep -c VERSION_MISMATCH)" -ge 1 ] && ok "apply refuses a changed save (VERSION_MISMATCH)" || bad "apply drift"
[ "$("${P[@]}" -f "$RB" 2>&1 | grep -c ROLLBACK_DRIFT)" -ge 1 ] && [ "$(fns)" = $ALL_FNS ] && ok "rollback refuses a changed save (ROLLBACK_DRIFT) and changes nothing" || bad "rollback drift: $(fns)"
q "drop function public.zella_setup_save_spam(uuid, uuid, jsonb, jsonb)" > /dev/null
"${P[@]}" -f "$F" > /dev/null && [ "$(fns)" = $ALL_FNS ] && ok "applies again once the changed function is gone" || bad "re-apply after drift"
# a missing prerequisite (here the voice apply, sql/zella_cartesia_voices.sql) stops the apply before anything changes
"${P[@]}" -f "$RB" > /dev/null
q "alter function public.zella_setup_voice_apply(uuid, text, uuid) rename to zt_voice_apply_away" > /dev/null
[ "$("${P[@]}" -f "$F" 2>&1 | grep -c 'VERSION_MISMATCH: a prerequisite')" -ge 1 ] && [ "$(fns)" = 0 ] && ok "apply refuses without a prerequisite (zella_setup_voice_apply) and changes nothing" || bad "prerequisite guard: $(fns)"
q "alter function public.zt_voice_apply_away(uuid, text, uuid) rename to zella_setup_voice_apply" > /dev/null
"${P[@]}" -f "$F" > /dev/null && [ "$(fns)" = $ALL_FNS ] && ok "applies once the prerequisite is back" || bad "apply after prerequisite"
fi
echo "$fails failed"; [ $fails -eq 0 ]
