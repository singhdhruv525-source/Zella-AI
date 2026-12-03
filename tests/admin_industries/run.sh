#!/bin/bash
# The Industries page in the database (sql/zella_admin_industries.sql): the page read, drafts, safety lines (owner only),
# the evaluation gate, publishing (a version plus "update available" records, no business changed), launch state and
# regulated (owner only), and the stable industry key. Isolated server only (tests/lib/build_live.sh); never
# production (QA-1). Fake data only (SEC-4).
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZDB:-zella_indbe}
"$REPO/tests/lib/build_live.sh" $DB || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1"; }
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_admin_industries.sql"; RB="$REPO/sql/rollback/zella_admin_industries_rollback.sql"
q "truncate public.industries cascade" > /dev/null 2>&1
"$REPO/tests/fixtures/load_reference.sh" $DB > /dev/null || { echo "FAIL reference industries"; exit 1; }
"${P[@]}" -f "$REPO/sql/zella_industry_identity.sql" > /dev/null || { echo "FAIL needs zella_industry_identity"; exit 1; }
# production's preset match lists for the industries this test uses (sql/zella_industry_crm.sql); the reference
# fixture carries none
q "insert into public.industry_crm_presets (key, match, config) values ('dental', array['dental','dentist','dentalclinic'], '{}'),
   ('beauty_salon', array['beautysalon','beautyandsalon','salon','beauty'], '{}'), ('other', array['other','general'], '{}'),
   ('healthcare', array['healthcare','medical','clinic'], '{}'), ('legal', array['legal','law','lawfirm'], '{}'),
   ('financial_services', array['financialservices','finance','financial','insurance','accounting'], '{}'),
   ('childcare', array['childcare','daycare','nursery','preschool'], '{}')
   on conflict (key) do update set match = excluded.match" > /dev/null

FN="('zella_industry_live_config','zella_industry_version_baseline','zella_industry_section_valid','zella_industry_config_diff',
  'zella_industry_business_versions','zella_industry_draft_open','zella_industry_key_lock','zella_admin_industries_page',
  'zella_admin_industry_draft_diff','zella_admin_industry_draft_save','zella_admin_industry_safety_lines_save',
  'zella_admin_industry_publish','zella_admin_industry_status_set','zella_industry_draft_eval_record','zella_admin_industry_safety_lines','zella_business_industry_version',
  'zella_industry_effective_config','zella_industry_update_apply','zella_industry_update_undo_apply','zella_business_industry_update_accept',
  'zella_business_industry_update_undo','zella_admin_industry_update_accept','zella_admin_industry_update_undo','zella_business_industry',
  'zella_admin_industry_safety_apply_all','zella_industry_updates_due_batch')"
state() { q "select (select count(*) from pg_proc where proname in $FN) || '/' ||
  (select count(*) from pg_tables where schemaname = 'public' and tablename in ('industry_versions','industry_version_evals','business_industry_updates','business_industry_update_reminders','industry_safety_applications')) || '/' ||
  (select count(*) from information_schema.columns where table_schema = 'public' and table_name = 'industries' and column_name in ('key','launch_state','regulated')) || '/' ||
  md5(pg_get_functiondef('public.zella_industry_key_for(uuid)'::regprocedure))"; }
PROD=dd3926fa5541a9023ba24f9faf58f262
NEWK=$(grep -o "'dd3926fa5541a9023ba24f9faf58f262', '[0-9a-f]*'" "$F" | cut -d"'" -f4)

# ---- apply, again, roll back, again, apply again (DB-2, DB-4)
[ "$(state)" = "0/0/0/$PROD" ] || bad "a clean database to start with: $(state)"
"${P[@]}" -f "$F" > /dev/null && [ "$(state)" = "26/5/3/$NEWK" ] && ok "applies (26 functions, 5 tables, 3 columns, zella_industry_key_for replaced)" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR) $(state)"; echo "$fails failed"; exit 1; }
[ "$(q "select count(*) from public.industry_versions where version_no = 1 and status = 'published'")" = "$(q "select count(*) from public.industries")" ] && ok "every industry gets version 1 (the configuration in force)" || bad "baselines"
"${P[@]}" -f "$F" > /dev/null && [ "$(state)" = "26/5/3/$NEWK" ] && [ "$(q "select count(*) from public.industry_versions")" = 28 ] && ok "applies again, adds nothing" || bad "second apply"
"${P[@]}" -f "$RB" > /dev/null && [ "$(state)" = "0/0/0/$PROD" ] && [ "$(q "select count(*) from cron.job where jobname = 'zella_industry_updates_due'")" = 0 ] && ok "rollback removes all of it (the job too) and restores production's zella_industry_key_for exactly" || bad "rollback: $(state)"
"${P[@]}" -f "$RB" > /dev/null && [ "$(state)" = "0/0/0/$PROD" ] && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null && [ "$(state)" = "26/5/3/$NEWK" ] && ok "applies again after the rollback" || bad "re-apply"
# a launch state or regulated flag set after apply, its audit row gone (retention): the rollback keeps the columns
for change in "launch_state = 'pilot'" "regulated = not regulated"; do
  q "update public.industries set $change where slug = 'fitness'" > /dev/null
  "${P[@]}" -f "$RB" > /dev/null 2>&1
  [ "$(state | cut -d/ -f3)" = 3 ] && [ "$(q "select launch_state || '/' || regulated from public.industries where slug = 'fitness'")" != "not_launched/false" ] \
    && ok "rollback keeps launch_state and regulated when a stored value differs from the backfill, with no audit row ($change)" || bad "rollback status kept ($change): $(state)"
  q "update public.industries set launch_state = 'not_launched', regulated = false where slug = 'fitness'" > /dev/null
  "${P[@]}" -f "$F" > /dev/null && [ "$(state)" = "26/5/3/$NEWK" ] || bad "re-apply after status rollback"
done
q "create or replace function public.zella_admin_industry_publish(p_industry_id uuid, p_expected_revision integer, p_note text) returns jsonb language sql as 'select null::jsonb'" > /dev/null
[ -n "$("${P[@]}" -f "$F" 2>&1 | grep VERSION_MISMATCH)" ] && ok "a different function of the same name stops the file (VERSION_MISMATCH)" || bad "version guard"
[ -n "$("${P[@]}" -f "$RB" 2>&1 | grep ROLLBACK_DRIFT)" ] && [ "$(state | cut -d/ -f1)" = 26 ] && ok "the rollback refuses on drift and changes nothing" || bad "rollback drift"
q "drop function public.zella_admin_industry_publish(uuid, integer, text)" > /dev/null; "${P[@]}" -f "$F" > /dev/null && [ "$(state)" = "26/5/3/$NEWK" ] || bad "restore after drift test"

# ---- people: 1 Zella Voice owner, 2 support admin with businesses.view only, 3 owner of business A (a member, not an
# admin), 4 a signed in user who isn't an admin, 5 platform operations with platform.configure and businesses.view,
# 6 owner of business D (another business)
U=c6000000-0000-0000-0000-00000000000
q "insert into auth.users (id, email, invited_at) values ('${U}1','owner@ind.test',now()), ('${U}2','support@ind.test',now()),
   ('${U}3','bizowner@ind.test',now()), ('${U}4','someone@ind.test',now()), ('${U}5','ops@ind.test',now()), ('${U}6','other@ind.test',now()), ('${U}7','bizadmin@ind.test',now())" > /dev/null
q "insert into public.platform_admins (user_id, role) values ('${U}1','zella_owner'), ('${U}2','support_admin'), ('${U}5','platform_operations')" > /dev/null
q "delete from public.platform_role_permissions where role in ('support_admin','platform_operations');
   insert into public.platform_role_permissions (role, permission) values ('support_admin','businesses.view'),
   ('platform_operations','businesses.view'), ('platform_operations','platform.configure')" > /dev/null
as() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '${U}$1', 'role', 'authenticated', 'aal', '${3:-aal2}')::text, true);
  set local role authenticated; $2; commit;" 2>&1 | grep -v '^{"sub"' | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\|WARNING\)' | grep . | head -1; }
svc() { "${P[@]}" -c "begin; set local role service_role; $1; commit;" 2>&1 | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | grep -v '^\(CONTEXT\|PL/\)' | grep . | head -1; }
page() { as "${2:-1}" "select public.zella_admin_industries_page('$1'::jsonb)"; }
row() { as 1 "select r #>> '{$2}' from jsonb_array_elements(public.zella_admin_industries_page('{\"search\":\"$1\"}'::jsonb)->'rows') r where r->>'slug' = '$1'"; }
diffj() { as 1 "select public.zella_admin_industry_draft_diff('$1') #>> '{$2}'"; }
save() { as "$1" "select public.zella_admin_industry_draft_save('$2', \$j\$$3\$j\$::jsonb, $4)"; }
safety() { as "$1" "select public.zella_admin_industry_safety_lines_save('$2', $3, $4, $5, $6, $7)"; }
lines() { as "${2:-1}" "select public.zella_admin_industry_safety_lines('$1')" "${3:-aal2}"; }
publish() { as "$1" "select public.zella_admin_industry_publish('$2', $3, $4)"; }
evalrec() { svc "select public.zella_industry_draft_eval_record('$1', $2, $3, '{\"cases\":8}'::jsonb)"; }

DEN=$(q "select id from public.industries where slug='dental'"); SAL=$(q "select id from public.industries where slug='beauty-salon'")
mk() { q "insert into public.businesses (name, industry_id, onboarding_status) values ('$1', '$2', '$3') returning id" | head -1; }
BA=$(mk 'Alpha Dental' "$DEN" active); BB=$(mk 'Gone Dental' "$DEN" active); BC=$(mk 'Setup Dental' "$DEN" owner_setup); BD=$(mk 'Delta Salon' "$SAL" active)
q "update public.businesses set cancelled_at = now() where id = '$BB'" > /dev/null
q "insert into public.business_members (business_id, user_id, role, status) values ('$BA','${U}3','owner','active'), ('$BD','${U}6','owner','active'), ('$BA','${U}7','admin','active')" > /dev/null

# ---- the stable industry key (owner controls review M2)
[ "$(q "select key from public.industries where id = '$DEN'")/$(q "select key from public.industries where id = '$SAL'")" = dental/beauty_salon ] && ok "keys backfilled from today's name mapping" || bad "key backfill: $(q "select slug || '=' || coalesce(key,'-') from public.industries where id in ('$DEN','$SAL')")"
[ "$(q "select string_agg(slug, ',' order by slug) from public.industries where regulated")" = "childcare,dental,financial-services,healthcare,insurance,legal" ] && ok "regulated set for the six BIZ-8 industries by stable key (I4), separate from sensitive" || bad "regulated backfill"
[ "$(q "select count(*) from public.industries where launch_state <> 'not_launched'")" = 0 ] && ok "every industry starts not launched" || bad "launch state default"
# a copy of Dental (industry_create with copyFromId carries the key) under a new name keeps drafts-only follow-ups
CPY=$(q "insert into public.industries (name, slug, key) values ('Tooth Studio', 'tooth-studio', 'dental') returning id" | head -1)
BE=$(mk 'Copy Dental' "$CPY" active)
[ "$(q "select public.zella_industry_key_for('$BE')")" = dental ] && [ "$(q "select public.zella_message_policy_for('$BE') ->> 'review_request'")/$(q "select public.zella_message_policy_for('$BE') ->> 'welcome'")" = off/off ] \
  && ok "a copied Dental under another name keeps Dental's message policy (no review requests, no welcome; COM-5)" || bad "copied dental policy: $(q "select public.zella_message_policy_for('$BE')")"
NOKEY=$(q "insert into public.industries (name, slug) values ('Dentist', 'dentist-x') returning id" | head -1); BF=$(mk 'Name Match' "$NOKEY" active)
[ "$(q "select public.zella_industry_key_for('$BF')")" = dental ] && ok "an industry without a key still falls back to the name match" || bad "fallback"
q "update public.industries set name = 'Dental Care' where id = '$DEN'" > /dev/null
[ "$(q "select public.zella_industry_key_for('$BA')")" = dental ] && ok "a renamed industry keeps its key" || bad "rename"
q "update public.industries set name = 'Dental' where id = '$DEN'" > /dev/null
[ "$(q "update public.industries set key = 'other' where id = '$DEN'" 2>&1 | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | head -1)" = KEY_LOCKED ] && ok "a key, once set, can't change (KEY_LOCKED)" || bad "key lock"
q "update public.industries set key = 'dental' where id = '$NOKEY'" > /dev/null && ok "an industry without a key can get one once" || bad "set key once"
q "delete from public.businesses where id in ('$BE','$BF'); delete from public.industries where id in ('$CPY','$NOKEY')" > /dev/null

# ---- who may run what (TEN-7, SEC-6, SEC-9)
[ "$(page '{}' 4)" = NOT_ALLOWED ] && [ "$(page '{}' 3)" = NOT_ALLOWED ] && ok "page: a non admin and a business's own owner are refused" || bad "page refusals"
[ "$(as 1 "select public.zella_admin_industries_page('{}'::jsonb)" aal1)" = MFA_REQUIRED ] && ok "page: an admin without two step sign in is refused" || bad "page aal1"
[ "$(as 2 "select public.zella_admin_industries_page('{}'::jsonb) ->> 'total'")" = 28 ] && ok "page: an admin with businesses.view reads it" || bad "page support"
[ "$(as 3 "select public.zella_admin_industry_draft_diff('$DEN')")" = NOT_ALLOWED ] && ok "draft review: a business owner is refused" || bad "diff member"
[ "$(save 2 "$DEN" '{"terminology":{"customer":"Patient"}}' 0)" = NOT_ALLOWED ] && ok "draft save: businesses.view alone is refused" || bad "save support"
[ "$(save 3 "$DEN" '{"terminology":{"customer":"Patient"}}' 0)" = NOT_ALLOWED ] && ok "draft save: a business owner is refused" || bad "save member"
[ "$(as 5 "select public.zella_admin_industry_draft_save('$DEN', '{\"terminology\":{}}'::jsonb, 0)" aal1)" = MFA_REQUIRED ] && ok "draft save: without two step sign in, refused" || bad "save aal1"
PRIV=$(q "select string_agg(has_function_privilege(r, f, 'execute')::text, ',' order by r, f) from unnest(array['anon','public']) r,
  unnest(array['public.zella_admin_industries_page(jsonb)','public.zella_admin_industry_draft_diff(uuid)','public.zella_admin_industry_draft_save(uuid,jsonb,integer)',
   'public.zella_admin_industry_safety_lines_save(uuid,text,integer,integer,text,boolean)','public.zella_admin_industry_safety_lines(uuid)','public.zella_admin_industry_publish(uuid,integer,text)',
   'public.zella_admin_industry_status_set(uuid,text,boolean,text,boolean,text)','public.zella_industry_draft_eval_record(uuid,integer,boolean,jsonb)']) f")
[ "$PRIV" = "$(printf 'false,%.0s' $(seq 1 15))false" ] && ok "signed out callers can run none of them" || bad "anon execute: $PRIV"
[ "$(q "select string_agg(has_function_privilege('authenticated', f, 'execute')::text, ',') from unnest(array['public.zella_industry_draft_eval_record(uuid,integer,boolean,jsonb)',
   'public.zella_industry_draft_open(uuid,integer)','public.zella_industry_live_config(uuid)','public.zella_industry_version_baseline(uuid)']) f")" = false,false,false,false ] \
  && ok "eval recording and the helpers are server only (SEC-7)" || bad "server only"

# ---- the page
[ "$(as 1 "select (public.zella_admin_industries_page('{}'::jsonb)) -> 'totals'")" = '{"all": 28, "pilot": 0, "launched": 0, "not_launched": 28}' ] && ok "exact totals per launch state" || bad "totals: $(as 1 "select (public.zella_admin_industries_page('{}'::jsonb)) -> 'totals'")"
[ "$(row dental businesses)/$(row dental live)/$(row dental current_version)/$(row dental draft_pending)/$(row dental regulated)/$(row dental launch_state)/$(row dental key)" = "2/1/1/false/true/not_launched/dental" ] \
  && ok "a row: businesses (canceled left out), live, version, no draft, regulated, launch state, key" || bad "dental row: $(as 1 "select r from jsonb_array_elements(public.zella_admin_industries_page('{\"search\":\"dental\"}'::jsonb)->'rows') r")"
[ "$(row dental businesses_by_version)" = '[{"version": 1, "businesses": 2}]' ] && ok "businesses per version" || bad "by version: $(row dental businesses_by_version)"
[ -n "$(row dental identity,art)" ] && [ "$(row dental sensitive)" = true ] && ok "a row carries identity and sensitive" || bad "identity"
[ "$(as 1 "select string_agg(r->>'slug', ',') from jsonb_array_elements(public.zella_admin_industries_page('{\"search\":\"DENT\"}'::jsonb)->'rows') r")" = dental ] && ok "search by name, any case" || bad "search"
[ "$(as 1 "select public.zella_admin_industries_page('{\"search\":\"%\"}'::jsonb) ->> 'total'")" = 0 ] && ok "a % in the search is a letter, not a wildcard" || bad "search escape"
[ "$(as 1 "select jsonb_array_length(public.zella_admin_industries_page('{\"size\":25,\"page\":1}'::jsonb)->'rows')")" = 3 ] && [ "$(as 1 "select public.zella_admin_industries_page('{\"page\":9}'::jsonb) ->> 'page'")" = 1 ] && ok "pages of 25; a page past the end is the last page" || bad "paging"
[ "$(page '{"launchState":"live"}')" = INVALID_INPUT ] && [ "$(page "{\"search\":\"$(printf 'x%.0s' $(seq 1 81))\"}")" = INVALID_INPUT ] && ok "an unknown launch state or an 81 character search is refused" || bad "page input"

# ---- drafts (E3): saved in the database, never in the live tables
LIVE() { q "select md5(c.terminology::text || coalesce(c.safety_rules,'') || coalesce(c.automation_defaults::text,'')
  || coalesce((select string_agg(slug || '|' || name || '|' || coalesce(description,'') || '|' || is_active::text, ',' order by slug) from public.industry_modules where industry_id = '$DEN'),'')
  || coalesce(i.booking_model,'') || '|' || coalesce(i.description,'') || '|' || i.name) from public.industry_configurations c join public.industries i on i.id = c.industry_id where c.industry_id = '$DEN'"; }
L0=$(LIVE)
[ -n "$L0" ] && ok "the live industry configuration reads (description, words, automations, modules, safety lines)" || bad "live read"
[ "$(save 5 "$DEN" '{"terminology":{"customer":"Patient"}}' 1)" = STALE ] && ok "no draft yet but the person saw revision 1: STALE" || bad "stale start"
[ "$(save 5 "$DEN" '{"safety_rules":"x"}' 0)" = INVALID_INPUT ] && ok "safety lines can't be saved through the draft save" || bad "safety via save"
[ "$(save 5 "$DEN" '{"terminology":{"customer":5}}' 0)" = INVALID_INPUT ] && [ "$(save 5 "$DEN" '{"details":{"booking_model":"rocket"}}' 0)" = INVALID_INPUT ] \
  && [ "$(save 5 "$DEN" '{"modules":[{"slug":"a","name":"A"},{"slug":"a","name":"B"}]}' 0)" = INVALID_INPUT ] && [ "$(save 5 "$DEN" '{"terminology":{"Bad Key":"x"}}' 0)" = INVALID_INPUT ] \
  && ok "shape checks: words are text, a booking model from the list, module slugs unique, keys lower case" || bad "shape checks"
[ "$(save 5 "$DEN" '{"terminology":{"customer":"Patient"},"details":{"booking_model":"rocket"}}' 0)" = INVALID_INPUT ] && [ "$(q "select count(*) from public.industry_versions where industry_id = '$DEN' and status = 'draft'")" = 0 ] \
  && ok "one bad section refuses the whole save: nothing half applied" || bad "atomic"
TERM=$(q "select (config->'terminology' || '{\"customer\":\"Dental patient\",\"customers\":\"Dental patients\"}')::text from public.industry_versions where industry_id = '$DEN' and version_no = 1")
OUT=$(save 5 "$DEN" "{\"terminology\":$TERM,\"details\":{\"description\":\"  Dentists  \"}}" 0)
[ "$(echo "$OUT" | jq -r '[.revision, .base_version, .created, (.changed|join("+"))] | map(tostring) | join("/")')" = "1/1/true/details+terminology" ] && ok "first save starts a draft at revision 1 from version 1" || bad "first save: $OUT"
[ "$(q "select config->'details'->>'description' from public.industry_versions where industry_id = '$DEN' and status = 'draft'")" = Dentists ] && ok "text is trimmed" || bad "trim"
[ "$(LIVE)" = "$L0" ] && ok "the live industry tables every business reads are unchanged" || bad "live tables changed"
AUD=$(q "select action || '|' || user_id || '|' || (old_data->>'revision') || '|' || (new_data->>'revision') || '|' || (old_data->'sections'->'terminology'->>'customer' is distinct from 'Dental patient') || '|' || (new_data->'sections'->'terminology'->>'customer') from public.audit_logs where entity_id = '$DEN' and action = 'industry.draft_saved'")
[ "$AUD" = "industry.draft_saved|${U}5|0|1|true|Dental patient" ] && ok "one audit row in the same transaction: who, revisions, the sections before and after (DB-13)" || bad "save audit: $AUD"
[ "$(save 5 "$DEN" '{"details":{"description":"Again"}}' 0)" = STALE ] && ok "a second person who saw no draft: STALE" || bad "stale second"
[ "$(save 5 "$DEN" "{\"terminology\":$TERM}" 1)" = NO_CHANGE ] && ok "the same words again: NO_CHANGE" || bad "no change"
MODS=$(q "select (config->'modules')::text from public.industry_versions where industry_id = '$DEN' and status = 'draft'")
[ "$(save 5 "$DEN" "{\"modules\":$(echo "$MODS" | jq -c '.[1:]')}" 1)" = MODULE_REMOVED ] && ok "a published module can't be removed, only switched off (MODULE_REMOVED)" || bad "module removed"
OFF=$(echo "$MODS" | jq -c '.[0].is_active = false | . + [{"slug":"smile-plans","name":"Smile plans"}]'); OFFSLUG=$(echo "$MODS" | jq -r '.[0].slug')
q "insert into public.business_modules (business_id, module_id) select '$BA', id from public.industry_modules where industry_id = '$DEN' and slug = '$OFFSLUG'" > /dev/null
[ "$(save 5 "$DEN" "{\"modules\":$OFF}" 1 | jq -r .revision)" = 2 ] && ok "switch a module off and add one: revision 2" || bad "modules save"

# waits until the named background session is inside pg_sleep (it holds its locks); stops the run if it never gets there
# SQL for a background transaction: after its write it holds its locks until the foreground session (application name
# zv_race_fg) is seen waiting on a lock, so the race is proven, not hoped for; if that never happens it fails and rolls back.
# pg_stat_clear_snapshot: activity is otherwise read once per transaction and the wait would never be seen
HOLD="reset role; do \$\$ declare n int := 0; begin loop n := n + 1; perform pg_stat_clear_snapshot();
  exit when exists (select 1 from pg_stat_activity where application_name = 'zv_race_fg' and wait_event_type = 'Lock');
  if n >= 200 then raise exception 'race fixture: the foreground save never waited'; end if; perform pg_sleep(0.05); end loop; end \$\$;"
sleeping() { for _ in $(seq 1 100); do [ "$(q "select count(*) from pg_stat_activity where application_name = '$1' and wait_event = 'PgSleep'")" = 1 ] && return 0; sleep 0.1; done
  echo "FAIL fixture: background session $1 never reached its sleep"; exit 1; }
# concurrent saves against the same revision: the second waits and is STALE
PGAPPNAME=zv_race_save "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub','${U}5','role','authenticated','aal','aal2')::text, true); set local role authenticated;
  select public.zella_admin_industry_draft_save('$DEN', '{\"details\":{\"booking_model\":\"general\"}}'::jsonb, 2); $HOLD commit;" > /dev/null 2>&1 &
RBG=$!
sleeping zv_race_save
RACE=$(PGAPPNAME=zv_race_fg save 1 "$DEN" '{"details":{"booking_model":"consultation"}}' 2); wait $RBG; BGRC=$?
[ "$BGRC" = 0 ] && [ "$RACE" = STALE ] && [ "$(q "select config->'details'->>'booking_model' || revision from public.industry_versions where industry_id = '$DEN' and status = 'draft'")" = general3 ] && ok "two saves at once: the first wins, the second is STALE" || bad "race: $RACE"

# ---- reading the safety lines before editing them
SAL1=$(q "select config->>'safety_rules' from public.industry_versions where industry_id = '$SAL' and version_no = 1")
[ "$(lines "$SAL" | jq -r '[.current_version, (.current_safety_lines == .live_safety_lines), (.draft == null), .regulated] | map(tostring) | join("/")')" = "1/true/true/false" ] \
  && [ "$(lines "$SAL" | jq -r '.current_safety_lines // ""')" = "$SAL1" ] && ok "safety lines read: version 1's lines, no draft" || bad "lines read: $(lines "$SAL")"
[ "$(lines "$DEN" | jq -r '[.draft.revision, .draft.base_version, .draft.safety_lines == .current_safety_lines] | map(tostring) | join("/")')" = "3/1/true" ] && ok "safety lines read: the draft's revision and lines when a draft exists" || bad "lines with draft: $(lines "$DEN")"
[ "$(lines "$SAL" 2 | jq -r .current_version)" = 1 ] && ok "safety lines read: businesses.view is enough" || bad "lines support"
[ "$(lines "$SAL" 3)" = NOT_ALLOWED ] && [ "$(lines "$DEN" 3)" = NOT_ALLOWED ] && [ "$(lines "$SAL" 6)" = NOT_ALLOWED ] && [ "$(lines "$SAL" 4)" = NOT_ALLOWED ] \
  && ok "safety lines read: business owners (of this industry's business or another's) and non admins are refused" || bad "lines refusals"
[ "$(lines "$SAL" 1 aal1)" = MFA_REQUIRED ] && [ "$(lines c6ffffff-0000-0000-0000-000000000000)" = NOT_FOUND ] && ok "safety lines read: two step sign in needed; unknown industry NOT_FOUND" || bad "lines mfa/not found"
[ "$(safety 1 "$SAL" "'Never comment on allergies or skin conditions.'" 0 2 "'Salon safety wording'" false)" = STALE ] && [ "$(q "select count(*) from public.industry_versions where industry_id = '$SAL' and status = 'draft'")" = 0 ] \
  && ok "a first safety save based on another version than the current one is refused (STALE), nothing written" || bad "safety version stale"
[ "$(safety 1 "$DEN" "'Never give clinical advice.'" 3 2 "'New wording from counsel'" true)" = STALE ] && ok "a safety save on a draft started from another version: STALE" || bad "draft base stale"
[ "$(safety 1 "$DEN" "'Never give clinical advice.'" 3 null "'New wording from counsel'" true)" = INVALID_INPUT ] && ok "the expected version is required" || bad "version required"

# ---- safety lines (E5)
[ "$(safety 5 "$DEN" "'Never give clinical advice.'" 3 1 "'New wording from counsel'" true)" = OWNER_ONLY ] && ok "safety lines: an admin with platform.configure who isn't the owner is refused (OWNER_ONLY)" || bad "safety non owner"
[ "$(safety 1 "$DEN" "'Never give clinical advice.'" 3 1 "'short'" true)" = REASON_REQUIRED ] && ok "safety lines: a reason of 10 to 500 characters" || bad "safety reason"
[ "$(safety 1 "$DEN" "'Never give clinical advice.'" 3 1 "'New wording from counsel'" false)" = LEGAL_REVIEW_REQUIRED ] && ok "safety lines of a regulated industry need the legal review confirmed" || bad "legal review"
[ "$(safety 1 "$DEN" "'$(printf 'x%.0s' $(seq 1 4001))'" 3 1 "'New wording from counsel'" true)" = INVALID_INPUT ] && ok "safety lines over 4,000 characters are refused" || bad "safety length"
[ "$(safety 1 "$DEN" "'Never give clinical advice. Send emergencies to 911.'" 3 1 "'New wording from counsel'" true | jq -r .revision)" = 4 ] && ok "the owner edits safety lines inside the draft: revision 4" || bad "safety save"
SA=$(q "select (old_data->>'safety_rules' is not distinct from (select config->>'safety_rules' from public.industry_versions where industry_id = '$DEN' and version_no = 1)) || '|' || (new_data->>'safety_rules') || '|' || (new_data->>'legal_review_confirmed') || '|' || user_id from public.audit_logs where entity_id = '$DEN' and action = 'industry.safety_lines_edited'")
[ "$SA" = "true|Never give clinical advice. Send emergencies to 911.|true|${U}1" ] && ok "the safety edit is audited with the lines before and after" || bad "safety audit: $SA"
[ "$(LIVE)" = "$L0" ] && ok "the live safety lines are unchanged" || bad "live safety changed"
[ "$(safety 1 "$SAL" "'Never comment on allergies or skin conditions.'" 0 1 "'Salon safety wording'" false | jq -r .revision)" = 1 ] && ok "a non regulated industry needs no legal confirmation" || bad "salon safety"

# ---- the review read
[ "$(diffj "$DEN" changed)/$(diffj "$DEN" safety_lines_changed)/$(diffj "$DEN" publish_needs_owner)/$(diffj "$DEN" can_publish)/$(diffj "$DEN" draft,revision)" = "true/true/true/false/4" ] && ok "review: changed, safety lines changed, needs the owner, can't publish before an evaluation" || bad "diff flags"
[ "$(as 1 "select string_agg(x->>'section', ',') from jsonb_array_elements(public.zella_admin_industry_draft_diff('$DEN')->'sections') x where (x->>'changed')::boolean")" = "details,terminology,modules,safety_rules" ] && ok "review: the changed sections" || bad "sections"
TK=$(as 1 "select (x->'changed_keys') || (x->'added') from jsonb_array_elements(public.zella_admin_industry_draft_diff('$DEN')->'sections') x where x->>'section' = 'terminology'")
echo "$TK" | jq -e 'index("customer") != null and index("customers") != null' > /dev/null && ok "review: the words changed ($TK)" || bad "terminology keys: $TK"
[ "$(as 1 "select (x->'switched_off')::text || (x->'added')::text from jsonb_array_elements(public.zella_admin_industry_draft_diff('$DEN')->'sections') x where x->>'section' = 'modules'")" = "[\"$OFFSLUG\"][\"smile-plans\"]" ] && ok "review: modules switched off and added" || bad "modules diff"
[ "$(diffj "$DEN" module_usage)" = "[{\"slug\": \"$OFFSLUG\", \"businesses\": 1}]" ] && ok "review: businesses using a module switched off" || bad "usage: $(diffj "$DEN" module_usage)"
[ "$(diffj "$DEN" businesses_affected)" = '{"live": 1, "total": 2}' ] && [ "$(diffj "$DEN" businesses_by_version)" = '[{"version": 1, "businesses": 2}]' ] && ok "review: businesses affected and per version" || bad "affected"
[ "$(diffj "$DEN" eval,recorded)" = false ] && ok "review: no evaluation recorded yet" || bad "eval flag"
[ "$(as 2 "select public.zella_admin_industry_draft_diff('$DEN') ->> 'changed'")" = true ] && ok "review: readable with businesses.view" || bad "diff support"
[ "$(as 1 "select public.zella_admin_industry_draft_diff('$(q "select id from public.industries where slug='fitness'")') ->> 'draft'")" = "" ] && ok "review: no draft, nothing to show" || bad "no draft diff"
[ "$(as 1 "select public.zella_admin_industry_draft_diff('c6ffffff-0000-0000-0000-000000000000')")" = NOT_FOUND ] && ok "review: unknown industry NOT_FOUND" || bad "diff not found"

# ---- the evaluation gate and publishing
DRAFT=$(q "select id from public.industry_versions where industry_id = '$DEN' and status = 'draft'")
[ "$(publish 1 "$DEN" 4 null)" = EVAL_REQUIRED ] && ok "publish without an evaluation result: EVAL_REQUIRED" || bad "eval required"
[ "$(evalrec "$DRAFT" 3 true)" = STALE ] && ok "an evaluation for an older revision is refused (STALE)" || bad "eval stale"
[ "$(as 1 "select public.zella_industry_draft_eval_record('$DRAFT', 4, true, null)" | grep -c 'permission denied')" = 1 ] && [ "$(q "select count(*) from public.industry_version_evals")" = 0 ] && ok "a signed in admin, even the owner, can't record an evaluation result" || bad "eval by admin"
[ "$(evalrec "$DRAFT" 4 false | jq -r .passed)" = false ] && [ "$(publish 1 "$DEN" 4 null)" = EVAL_FAILED ] && ok "a failed evaluation: EVAL_FAILED" || bad "eval failed"
[ "$(evalrec "$DRAFT" 4 true | jq -r .passed)" = true ] && [ "$(q "select count(*) from public.audit_logs where action = 'industry.draft_eval_recorded' and entity_id = '$DEN'")" = 2 ] && ok "evaluation results are recorded and audited" || bad "eval record"
[ "$(diffj "$DEN" can_publish)" = true ] && ok "review: can publish once a passing evaluation is recorded" || bad "can publish"
[ "$(publish 5 "$DEN" 4 null)" = OWNER_ONLY ] && ok "a draft that changes safety lines is published only by the owner" || bad "publish non owner"
[ "$(publish 1 "$DEN" 3 null)" = STALE ] && ok "publish against an older revision: STALE" || bad "publish stale"
[ "$(publish 1 "$DEN" 4 "'$(printf 'x%.0s' $(seq 1 501))'")" = INVALID_INPUT ] && ok "a note over 500 characters is refused" || bad "note"
PUB=$(publish 1 "$DEN" 4 "'Patients, smile plans, counsel wording'")
[ "$(echo "$PUB" | jq -r '[.version, .businesses_notified, .live_businesses] | map(tostring) | join("/")')" = 2/2/1 ] && ok "publish: version 2, 2 businesses told, 1 of them live" || bad "publish: $PUB"
[ "$(LIVE)" = "$L0" ] && ok "publishing changes no business: the live tables are as before (E3)" || bad "publish changed live"
[ "$(q "select string_agg(b.name || ':' || u.from_version || '>' || u.to_version || ':' || u.status, ',' order by b.name) from public.business_industry_updates u join public.businesses b on b.id = u.business_id")" = "Alpha Dental:1>2:available,Setup Dental:1>2:available" ] \
  && ok "an update available record per business, canceled businesses left out" || bad "updates: $(q "select count(*) from public.business_industry_updates")"
PA=$(q "select (old_data->>'version') || '|' || (new_data->>'version') || '|' || (new_data->'changed')::text || '|' || (new_data->>'businesses_notified') || '|' || (old_data->'config' ? 'terminology') || '|' || user_id from public.audit_logs where action = 'industry.version_published'")
[ "$PA" = "1|2|[\"details\", \"terminology\", \"modules\", \"safety_rules\"]|2|true|${U}1" ] && ok "the publish is audited with the configuration before and after" || bad "publish audit: $PA"
[ "$(row dental current_version)/$(row dental draft_pending)/$(row dental updates_waiting)/$(row dental last_changed_by,email)" = "2/false/2/owner@ind.test" ] && ok "page: version 2, no draft, 2 updates waiting, last changed by the owner" || bad "page after publish"
[ "$(publish 1 "$DEN" 4 null)" = NO_DRAFT ] && ok "publish with no draft: NO_DRAFT" || bad "no draft"

# ---- tenant isolation of the update records (TEN-7)
[ "$(as 3 "select string_agg(business_id::text, ',') from public.business_industry_updates")" = "$BA" ] && ok "a business owner reads only their own business's update" || bad "member read"
[ "$(as 6 "select count(*) from public.business_industry_updates")" = 0 ] && [ "$(as 4 "select count(*) from public.business_industry_updates")" = 0 ] && ok "another business's owner and a stranger read none" || bad "cross tenant read"
[ "$(as 3 "update public.business_industry_updates set status = 'accepted'" | grep -c 'permission denied')" = 1 ] && [ "$(as 3 "insert into public.business_industry_updates (business_id, industry_id, version_id, from_version, to_version) values ('$BA','$DEN','$DRAFT',1,2)" | grep -c 'permission denied')" = 1 ] \
  && ok "members can't write update records" || bad "member write"
[ "$(as 1 "select count(*) from public.industry_versions" | grep -c 'permission denied')" = 1 ] && ok "versions are read only through the functions" || bad "versions table"

# ---- a second version supersedes the first's waiting records, one waiting per business
[ "$(save 5 "$DEN" '{"details":{"description":"Dental care"}}' 0 | jq -r .base_version)" = 2 ] && ok "the next draft starts from version 2" || bad "next draft"
D2=$(q "select id from public.industry_versions where industry_id = '$DEN' and status = 'draft'"); evalrec "$D2" 1 true > /dev/null
# a failure recorded after the pass by a transaction that started earlier (so its recorded_at is earlier) is the latest
q "insert into public.industry_version_evals (version_id, revision, passed, recorded_at) values ('$D2', 1, false, now() - interval '1 minute')" > /dev/null
[ "$(diffj "$DEN" can_publish)" = false ] && [ "$(publish 5 "$DEN" 1 null)" = EVAL_FAILED ] && ok "the last recorded evaluation decides, whatever its recorded_at (EVAL_FAILED)" || bad "eval order: $(diffj "$DEN" eval)"
evalrec "$D2" 1 true > /dev/null
[ "$(publish 5 "$DEN" 1 null | jq -r .updates_superseded)" = 2 ] && ok "a draft without safety changes is published by platform.configure; the earlier waiting records are superseded" || bad "second publish"
[ "$(q "select string_agg(to_version || ':' || status, ',' order by to_version) from public.business_industry_updates where business_id = '$BA'")" = "2:superseded,3:available" ] && ok "one waiting update per business" || bad "supersede"

[ "$(lines "$DEN" | jq -r '[.current_version, .current_safety_lines, (.draft == null)] | map(tostring) | join("/")')" = "3/Never give clinical advice. Send emergencies to 911./true" ] \
  && [ "$(lines "$DEN" | jq -r .live_safety_lines)" != "Never give clinical advice. Send emergencies to 911." ] && ok "safety lines read after publishing: the current version's lines; the live lines are still version 1's" || bad "lines after publish: $(lines "$DEN")"

# ---- launch state and regulated (owner only, audited)
[ "$(as 5 "select public.zella_admin_industry_status_set('$SAL', 'pilot', false, 'not_launched', false, 'First pilot business signed')")" = OWNER_ONLY ] && ok "launch state: owner only" || bad "status non owner"
[ "$(as 1 "select public.zella_admin_industry_status_set('$SAL', 'pilot', false, 'not_launched', false, 'short')")" = REASON_REQUIRED ] && ok "launch state: a reason is needed" || bad "status reason"
[ "$(as 1 "select public.zella_admin_industry_status_set('$SAL', 'pilot', false, 'launched', false, 'First pilot business signed')")" = STALE ] && ok "launch state: against the value the owner saw (STALE)" || bad "status stale"
[ "$(as 1 "select public.zella_admin_industry_status_set('$SAL', 'live', false, 'not_launched', false, 'First pilot business signed')")" = INVALID_INPUT ] && ok "launch state: unknown state refused" || bad "status input"
[ "$(as 1 "select public.zella_admin_industry_status_set('$SAL', 'pilot', true, 'not_launched', false, 'First pilot business signed') ->> 'launch_state'")" = pilot ] && ok "the owner sets pilot and regulated" || bad "status set"
[ "$(as 1 "select public.zella_admin_industry_status_set('$SAL', 'pilot', true, 'pilot', true, 'First pilot business signed')")" = NO_CHANGE ] && ok "launch state: NO_CHANGE" || bad "status no change"
[ "$(q "select (old_data->>'launch_state') || '>' || (new_data->>'launch_state') || '|' || (new_data->>'regulated') || '|' || user_id from public.audit_logs where action = 'industry.status_changed'")" = "not_launched>pilot|true|${U}1" ] && ok "launch state change audited before and after" || bad "status audit"
[ "$(as 1 "select string_agg(r->>'slug', ',') from jsonb_array_elements(public.zella_admin_industries_page('{\"launchState\":\"pilot\"}'::jsonb)->'rows') r")" = beauty-salon ] && [ "$(row beauty-salon regulated)" = true ] && ok "page: filter by launch state, regulated shown" || bad "pilot filter"

# ---- I1: a business accepts an update; its own changes stay on top; 30 day undo
q "update public.businesses set terminology_overrides = '{\"customer\":\"Client\"}' where id = '$BA'" > /dev/null
bi() { as "${3:-3}" "select public.zella_business_industry('$1') #>> '{$2}'"; }
[ "$(bi "$BA" version)/$(bi "$BA" latest_version)/$(bi "$BA" config,terminology,customer)/$(bi "$BA" customized,terminology)" = '1/3/Client/["customer"]' ] && ok "business read: version 1 of 3, its own word on top, marked customized" || bad "business read: $(as 3 "select public.zella_business_industry('$BA')")"
[ "$(as 3 "select (x->>'status') || (x->>'to_version') from jsonb_array_elements(public.zella_business_industry('$BA')->'updates') x order by x->>'to_version' desc limit 1")" = available3 ] && [ -n "$(bi "$BA" updates,0,due_at)" ] && ok "business read: the waiting update with its due date" || bad "updates list"
[ "$(as 6 "select public.zella_business_industry('$BA')")" = NOT_ALLOWED ] && [ "$(as 4 "select public.zella_business_industry('$BA')")" = NOT_ALLOWED ] && [ "$(bi "$BA" version 2)" = 1 ] \
  && ok "business read: another business's owner and a stranger are refused; businesses.view reads it" || bad "business read access"
UPD=$(q "select id from public.business_industry_updates where business_id = '$BA' and status = 'available'")
acc() { as "$1" "select public.zella_business_industry_update_accept('$UPD', $2)"; }
[ "$(acc 6 1)" = NOT_ALLOWED ] && [ "$(acc 7 1)" = NOT_ALLOWED ] && [ "$(acc 4 1)" = NOT_ALLOWED ] && [ "$(acc 1 1)" = NOT_ALLOWED ] \
  && ok "accept in the business app: another business's owner, a business admin, a stranger and a platform admin are refused (owner only)" || bad "accept roles: $(acc 7 1)"
[ "$(as 2 "select public.zella_admin_industry_update_accept('$UPD', 1, 'The owner asked by phone today')")" = NOT_ALLOWED ] && [ "$(as 5 "select public.zella_admin_industry_update_accept('$UPD', 1, 'The owner asked by phone today')")" = NOT_ALLOWED ] \
  && ok "admin accept needs businesses.manage" || bad "admin accept roles"
[ "$(as 1 "select public.zella_admin_industry_update_accept('$UPD', 1, 'short')")" = REASON_REQUIRED ] && ok "admin accept needs a written reason" || bad "admin reason"
[ "$(acc 3 2)" = STALE ] && ok "accept against another version than the business runs: STALE" || bad "accept stale"
L1=$(LIVE); [ -n "$L1" ] || { echo "FAIL fixture: live read before accept"; exit 1; }
[ "$(acc 3 1 | jq -r '[.version, .before_version, .via] | map(tostring) | join("/")')" = "3/1/owner" ] && ok "the owner accepts version 3" || bad "owner accept"
[ "$(bi "$BA" version)/$(bi "$BA" config,terminology,customer)/$(bi "$BA" config,terminology,customers)/$(bi "$BA" config,safety_rules)/$(bi "$BA" config,details,description)" = "3/Client/Dental patients/Never give clinical advice. Send emergencies to 911./Dental care" ] \
  && ok "after accepting: version 3's words, lines and details, and the business's own word kept (ARC-6)" || bad "effective after: $(as 3 "select public.zella_business_industry('$BA')->'config'")"
L2=$(LIVE); [ -n "$L2" ] && [ "$L2" = "$L1" ] && ok "accepting changes no shared table: other businesses are untouched" || bad "accept changed live"
AA=$(q "select (old_data->>'version') || '>' || (new_data->>'version') || '|' || business_id || '|' || user_id || '|' || (new_data->>'via') || '|' || (old_data->'config'->'terminology'->>'customer') from public.audit_logs where action = 'business.industry_update_accepted'")
[ "$AA" = "1>3|$BA|${U}3|owner|Client" ] && ok "accept audited: who, which business, version and configuration before and after (DB-13)" || bad "accept audit: $AA"
[ "$(acc 3 3)" = STALE ] && ok "accepting twice: STALE" || bad "accept twice"
[ "$(row dental businesses_by_version)" = '[{"version": 1, "businesses": 1}, {"version": 3, "businesses": 1}]' ] && ok "page: businesses per version after accepting" || bad "by version after accept: $(row dental businesses_by_version)"
undo() { as "$1" "select public.zella_business_industry_update_undo('$UPD', $2)"; }
[ "$(undo 6 3)" = NOT_ALLOWED ] && [ "$(undo 7 3)" = NOT_ALLOWED ] && [ "$(undo 3 1)" = STALE ] && ok "undo: owner only, against the version the business runs" || bad "undo checks"
[ "$(undo 3 3 | jq -r '[.version, .status] | map(tostring) | join("/")')" = "1/available" ] && [ "$(bi "$BA" version)" = 1 ] && [ "$(bi "$BA" config,terminology,customer)" = Client ] \
  && ok "undo within 30 days: back on version 1, the update waiting again, own words kept" || bad "undo"
[ "$(q "select count(*) from public.audit_logs where action = 'business.industry_update_undone' and business_id = '$BA' and (old_data->>'version') = '3' and (new_data->>'version') = '1'")" = 1 ] \
  && [ "$(q "select due_at > now() + interval '29 days' from public.business_industry_updates where id = '$UPD'")" = t ] && ok "undo audited; it won't apply on its own for at least 30 days" || bad "undo audit"
[ "$(as 1 "select public.zella_admin_industry_update_accept('$UPD', 1, 'The owner asked by phone today') ->> 'via'")" = admin ] \
  && [ "$(q "select decided_by || '|' || decided_via || '|' || reason from public.business_industry_updates where id = '$UPD'")" = "${U}1|admin|The owner asked by phone today" ] && ok "a Zella Voice admin accepts on the business's behalf, with the reason kept" || bad "admin accept"
q "update public.business_industry_updates set undo_until = now() - interval '1 minute' where id = '$UPD'" > /dev/null
[ "$(as 1 "select public.zella_admin_industry_update_undo('$UPD', 3, 'The owner changed their mind')")" = UNDO_EXPIRED ] && ok "after 30 days there is no undo (UNDO_EXPIRED)" || bad "undo expired"
q "update public.business_industry_updates set undo_until = now() + interval '1 day' where id = '$UPD'" > /dev/null

# ---- I2: safety lines to every business at once (owner only, safety lines only)
APL() { as "$1" "select public.zella_admin_industry_safety_apply_all('$DEN', '$2', $3, '$4', '$5')"; }
WHY='Urgent fix from counsel review'
[ "$(APL 5 safety_rules 3 "$WHY" 'APPLY TO ALL')" = OWNER_ONLY ] && ok "apply to all: owner only" || bad "apply owner"
[ "$(APL 1 terminology 3 "$WHY" 'APPLY TO ALL')" = SAFETY_LINES_ONLY ] && [ "$(APL 1 modules 3 "$WHY" 'APPLY TO ALL')" = SAFETY_LINES_ONLY ] && ok "apply to all: refused for anything but safety lines" || bad "apply sections"
[ "$(APL 1 safety_rules 3 short 'APPLY TO ALL')" = REASON_REQUIRED ] && [ "$(APL 1 safety_rules 3 "$WHY" 'yes')" = CONFIRMATION_REQUIRED ] && ok "apply to all: a reason and the typed second confirmation (SEC-18)" || bad "apply confirm"
[ "$(APL 1 safety_rules 2 "$WHY" 'APPLY TO ALL')" = STALE ] && ok "apply to all: only the current version (STALE)" || bad "apply stale"
[ "$(APL 1 safety_rules 3 "$WHY" 'APPLY TO ALL' | jq -r '[.version, .businesses] | map(tostring) | join("/")')" = 3/2 ] \
  && [ "$(q "select safety_rules from public.industry_configurations where industry_id = '$DEN'")" = "Never give clinical advice. Send emergencies to 911." ] && ok "apply to all: the live lines every business reads are version 3's, at once" || bad "apply all"
[ "$(q "select ((old_data->>'safety_rules') is distinct from (new_data->>'safety_rules'))::text || '|' || (new_data->>'reason') || '|' || user_id from public.audit_logs where action = 'industry.safety_lines_applied_to_all'")" = "true|$WHY|${U}1" ] && ok "apply to all: audited before and after" || bad "apply audit"
[ "$(APL 1 safety_rules 3 "$WHY" 'APPLY TO ALL')" = NO_CHANGE ] && ok "apply to all twice: NO_CHANGE" || bad "apply twice"
[ "$(bi "$BC" version 1)/$(bi "$BC" safety_version 1)/$(bi "$BC" config,safety_rules 1)" = "1/3/Never give clinical advice. Send emergencies to 911." ] && [ "$(bi "$BC" config,terminology,customers 1)" != "Dental patients" ] \
  && ok "a business still on version 1 gets the new safety lines and nothing else" || bad "effective safety: $(as 1 "select public.zella_business_industry('$BC')")"
[ "$(lines "$DEN" | jq -r '.live_safety_lines == .current_safety_lines')" = true ] && ok "safety lines read: live and current agree after applying to all" || bad "lines after apply"

# ---- I3: reminders, then the update applies on its own after 90 days (records only)
q "update public.businesses set terminology_overrides = '{\"staff\":\"Hygienist\"}' where id = '$BC'" > /dev/null
UC=$(q "select id from public.business_industry_updates where business_id = '$BC' and status = 'available'")
[ "$(q "select due_at::date = (created_at + interval '90 days')::date from public.business_industry_updates where id = '$UC'")" = t ] && ok "an update is due 90 days after publishing" || bad "due date"
batch() { svc "select public.zella_industry_updates_due_batch($1)"; }
due() { q "update public.business_industry_updates set due_at = now() + interval '$1' where id = '$UC'" > /dev/null; }
due '40 days'; [ "$(batch 10 | jq -r .reminders)" = 0 ] && ok "no reminder with 40 days left" || bad "early reminder"
due '20 days'; [ "$(batch 10 | jq -r .reminders)" = 1 ] && [ "$(batch 10 | jq -r .reminders)" = 0 ] && ok "one reminder at 30 days left, not twice" || bad "30 day reminder"
due '10 days'; batch 10 > /dev/null; due '2 days'; batch 10 > /dev/null
[ "$(q "select string_agg(days_left::text, ',' order by days_left desc) from public.business_industry_update_reminders where update_id = '$UC'")" = "30,14,3" ] && ok "reminders at 30, 14 and 3 days left" || bad "reminder bands"
[ "$(q "select count(*) from public.platform_emails where created_at > now() - interval '5 minutes'" 2>/dev/null || echo 0)" = 0 ] && ok "reminders are records only, no message is queued (NN-3)" || bad "a message was queued"
[ "$(as 3 "select count(*) from public.business_industry_update_reminders where business_id = '$BC'")" = 0 ] && ok "another business's owner reads none of its reminders" || bad "reminder cross tenant"
[ "$(batch 0 | jq -r .applied)/$(batch null | jq -r .applied)" = 0/0 ] && ok "a batch of 0 or none does nothing" || bad "batch 0"
due '-1 minute'; [ "$(batch 10 | jq -r .applied)" = 1 ] && [ "$(bi "$BC" version 1)/$(bi "$BC" config,terminology,staff 1)/$(bi "$BC" config,terminology,customers 1)" = "3/Hygienist/Dental patients" ] \
  && ok "after 90 days the update applies on its own, keeping the business's own words" || bad "auto apply: $(as 1 "select public.zella_business_industry('$BC')")"
[ "$(q "select (user_id is null) || '|' || (new_data->>'via') from public.audit_logs where action = 'business.industry_update_accepted' and business_id = '$BC'")" = "true|automatic" ] && ok "the automatic apply is audited as automatic" || bad "auto audit"
V3=$(q "select id from public.industry_versions where industry_id = '$DEN' and version_no = 3")
BG=$(mk 'Golf Dental' "$DEN" active); BH=$(mk 'Hotel Dental' "$DEN" active)
q "insert into public.business_industry_updates (business_id, industry_id, version_id, from_version, to_version, due_at) values
   ('$BG','$DEN','$V3',1,3,now() - interval '2 hours'), ('$BH','$DEN','$V3',1,3,now() - interval '1 hour'), ('$BB','$DEN','$V3',1,3,now() - interval '3 hours')" > /dev/null
[ "$(batch 1 | jq -r .applied)" = 1 ] && [ "$(q "select string_agg(b.name, ',') from public.business_industry_updates u join public.businesses b on b.id = u.business_id where u.status = 'accepted' and u.business_id in ('$BG','$BH')")" = "Golf Dental" ] \
  && ok "a batch applies at most its limit, oldest due first (SCL-2)" || bad "batch limit"
[ "$(batch 10 | jq -r .applied)" = 1 ] && [ "$(q "select status from public.business_industry_updates where business_id = '$BB'")" = available ] && ok "a canceled business's update is never applied" || bad "canceled skipped"
[ "$(q "select active::text || '|' || schedule || '|' || command from cron.job where jobname = 'zella_industry_updates_due'")" = "false|23 * * * *|select public.zella_industry_updates_due_batch(200)" ] && ok "the hourly job exists, switched off (needs its own approval)" || bad "cron job: $(q "select * from cron.job where jobname = 'zella_industry_updates_due'")"
PRIV2=$(q "select string_agg(has_function_privilege(r, f, 'execute')::text, ',' order by r, f) from unnest(array['anon','authenticated']) r,
  unnest(array['public.zella_industry_updates_due_batch(integer)','public.zella_industry_update_apply(uuid,integer,uuid,text,text)','public.zella_industry_effective_config(uuid)']) f")
[ "$PRIV2" = "false,false,false,false,false,false" ] && ok "the job and the internal steps are server only (SEC-7)" || bad "job privileges: $PRIV2"

# ---- a status change waiting on the industry: the safety save sees regulated after it commits
FIT=$(q "select id from public.industries where slug = 'fitness'")
PGAPPNAME=zv_race_status "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub','${U}1','role','authenticated','aal','aal2')::text, true); set local role authenticated;
  select public.zella_admin_industry_status_set('$FIT', 'not_launched', true, 'not_launched', false, 'Counsel says regulated'); $HOLD commit;" > /dev/null 2>&1 &
RBG=$!
sleeping zv_race_status
RACE2=$(PGAPPNAME=zv_race_fg safety 1 "$FIT" "'Never give training advice.'" 0 1 "'Fitness safety wording'" false); wait $RBG; BGRC=$?
[ "$BGRC" = 0 ] && [ "$RACE2" = LEGAL_REVIEW_REQUIRED ] && [ "$(q "select count(*) from public.industry_versions where industry_id = '$FIT' and status = 'draft'")" = 0 ] \
  && ok "a safety save waits for a status change and is refused once the industry is regulated (LEGAL_REVIEW_REQUIRED)" || bad "regulated race: $RACE2"

# ---- a business that moved industry while an update waited: publishing its new industry supersedes the old one
BM=$(mk 'Moved Dental' "$DEN" active)
q "insert into public.business_industry_updates (business_id, industry_id, version_id, from_version, to_version) values ('$BM','$DEN','$V3',1,3)" > /dev/null
q "update public.businesses set industry_id = '$FIT' where id = '$BM'" > /dev/null
save 5 "$FIT" '{"details":{"description":"Gyms and trainers"}}' 0 > /dev/null
evalrec "$(q "select id from public.industry_versions where industry_id = '$FIT' and status = 'draft'")" 1 true > /dev/null
MOVED=$(publish 5 "$FIT" 1 null)
[ "$(echo "$MOVED" | jq -r .version 2>/dev/null)" = 2 ] && [ "$(q "select string_agg(i.slug || ':' || u.to_version || ':' || u.status, ',' order by i.slug) from public.business_industry_updates u join public.industries i on i.id = u.industry_id where u.business_id = '$BM'")" = "dental:3:superseded,fitness:2:available" ] \
  && ok "publishing supersedes a moved business's waiting update from its old industry (one waiting per business)" || bad "moved business publish: $MOVED"

# ---- the rollback keeps owner data
"${P[@]}" -f "$RB" > /dev/null 2>&1
[ "$(state)" = "0/5/3/$PROD" ] && [ "$(q "select count(*) from cron.job where jobname = 'zella_industry_updates_due'")" = 0 ] && [ "$(q "select count(*) from public.industry_versions where industry_id = '$DEN'")" = 3 ] && [ "$(q "select count(*) from public.audit_logs where entity_id = '$DEN'")" -ge 6 ] \
  && ok "rollback with drafts and versions: functions and the job go, tables, columns and rows stay (DB-4), key_for restored" || bad "rollback with data: $(state)"
"${P[@]}" -f "$F" > /dev/null && [ "$(state)" = "26/5/3/$NEWK" ] && [ "$(row dental current_version)" = 3 ] && ok "re-apply after that rollback picks the kept versions up" || bad "re-apply with data"

echo "$passes passed, $fails failed"; [ $fails -eq 0 ]
