#!/usr/bin/env bash
# Sign-up drafts in the admin dashboard (D-348; sql/zella_signup_drafts.sql; ARCHITECTURE §10.21.16), on an ISOLATED
# copy of production's schema (tests/lib/build_live.sh plus every pending file before this one, in deploy order), never
# production (QA-1). Made up people only (SEC-4); nothing reaches Stripe or an email service.
# Checks: apply, apply again, the rollback exact (and twice), apply again; drift refused both ways; the rollback refused
# while unconfirmed team steps exist. Permissions (support.manage; signed out; a business person). The list: drafts
# only, no phone numbers, the email masked, open chats first, the filters. A draft's steps and who did each. The
# contact details only on request, audited. Team saves through the business's own step functions: business details
# (fields left out keep their values), Teach Ava, voice, plan, phone, notifications; the business's own rules apply;
# the business-only steps refused; every save audited with the staff member's name; the steps marked until the
# business confirms; Submit refused while marks are left. The version: a stale save refused (by the business, by a
# teammate), and a save racing the business refused under the business's own lock. The finish link (no email while
# email_live is off). Removing: a reason needed, a hold released first, a paid draft refused. The timer: reminders on
# day 1 and day 3 (none for held drafts), removal after 30 days, and any change starts the 30 days again.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zsdraft_run_$$}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zsdraft_live_tpl}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists \"$DB\"" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" > /dev/null || { echo "FAIL build"; exit 1; }
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1"; }
for f in $(cd "$REPO" && node scripts/deploy_order.mjs 2>/dev/null | grep -v ' skip:' | sed -n '/^zella_signup_drafts$/q;p'); do
  "${P[@]}" -f "$REPO/sql/$f.sql" > /dev/null 2>&1 || { echo "FAIL prerequisite $f: $("${P[@]}" -f "$REPO/sql/$f.sql" 2>&1 | grep -m1 ERROR)"; exit 1; }
done
F="$REPO/sql/zella_signup_drafts.sql"; RB="$REPO/sql/rollback/zella_signup_drafts_rollback.sql"
pick() { local o; o=$(cat); if grep -q 'ERROR:' <<< "$o"; then grep -m1 'ERROR:' <<< "$o" | sed -E 's/^.*ERROR: +([A-Z_]+)([: ].*)?$/\1/; s/^.*ERROR: +(.*)$/\1/'; else grep -v '^$' <<< "$o" | tail -1; fi; }
as() { "${P[@]}" -c "set client_min_messages = warning" -c "begin" \
  -c "select set_config('request.jwt.claims', json_build_object('sub', '$1', 'role', 'authenticated')::text, true)" \
  -c "set local role authenticated" -c "$2" -c "commit" 2>&1 | pick; }
anon() { "${P[@]}" -c "set client_min_messages = warning" -c "begin" -c "set local role anon" -c "$1" -c "commit" 2>&1 | pick; }
SNAP="select md5(string_agg(x, E'\n' order by x)) from (
 select 'f ' || p.oid::regprocedure || ' ' || md5(pg_get_functiondef(p.oid)) x from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.prokind in ('f', 'p')
 union all select 'c ' || table_name || '.' || column_name || ' ' || data_type || ' ' || is_nullable || ' ' || coalesce(column_default, '') from information_schema.columns where table_schema = 'public'
 union all select 'k ' || conrelid::regclass || ' ' || conname || ' ' || pg_get_constraintdef(oid) from pg_constraint where connamespace = 'public'::regnamespace
 union all select 'i ' || indexname || ' ' || indexdef from pg_indexes where schemaname = 'public'
 union all select 't ' || tgrelid::regclass || ' ' || tgname from pg_trigger where not tgisinternal
 union all select 'r ' || grantee || ' ' || specific_name || ' ' || privilege_type from information_schema.routine_privileges where routine_schema = 'public'
 union all select 'a ' || migration || ' ' || signature from public.zella_function_archive) t"

# --- apply, again, rollback exact, twice, apply again; drift
BEFORE_SNAP=$(q "$SNAP")
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || { bad "applies: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "passed $passes, failed $fails"; exit 1; }
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies again" || bad "second apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rolls back" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
[ "$(q "$SNAP")" = "$BEFORE_SNAP" ] && ok "the rollback is exact (functions, columns, constraints, indexes, triggers, grants, archive)" || bad "rollback not exact"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rolls back twice" || bad "second rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies again after the rollback" || bad "re-apply"
q "create or replace function public.zella_signup_draft_step(a public.signup_applications) returns jsonb language sql stable set search_path = public as \$\$ select '{}'::jsonb \$\$" > /dev/null
r=$("${P[@]}" -f "$F" 2>&1 | pick); [ "$r" = "VERSION_MISMATCH" ] && ok "drift: apply refused" || bad "drift apply: $r"
r=$("${P[@]}" -f "$RB" 2>&1 | pick); [ "$r" = "ROLLBACK_DRIFT" ] && ok "drift: rollback refused" || bad "drift rollback: $r"
q "drop function public.zella_signup_draft_step(public.signup_applications) cascade" > /dev/null 2>&1
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies after the drift is removed" || bad "apply after drift: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"

# --- fixtures: made up people and businesses
U=5e000000-0000-0000-0000-0000000000; OWNER=${U}0a; SUP=${U}0b; BILL=${U}0c
A1=${U}a1; A2=${U}a2; A3=${U}a3; A4=${U}a4; A5=${U}a5; A6=${U}a6; A7=${U}a7; A8=${U}a8; A9=${U}a9
BB=5e000000-0000-0000-0000-0000000001; B1=${BB}b1; B2=${BB}b2; B3=${BB}b3; B4=${BB}b4; B5=${BB}b5; B6=${BB}b6; B7=${BB}b7; B9=${BB}b9
IND=$(q "select id from public.industries where slug = 'plumbing'")
VOICE=$(q "select public.zella_voice_choices() -> 0 ->> 'id'")
q "update public.industries set is_active = true, launch_state = 'launched', regulated = false where id = '$IND';
   insert into auth.users (id, email, invited_at) values ('$OWNER','owner@drafts.test',now()), ('$SUP','priya@drafts.test',now()), ('$BILL','bill@drafts.test',now()),
     ('$A1','alex@examplepipe.test',now()), ('$A2','sam@otherpipe.test',now()), ('$A3','kim@thirdpipe.test',now()), ('$A4','lee@fourthpipe.test',now()),
     ('$A5','pat@fifthpipe.test',now()), ('$A6','jo@sixthpipe.test',now()), ('$A7','ru@seventhpipe.test',now()), ('$A8','vi@eighthpipe.test',now()),
     ('$A9','ash@ninthpipe.test',now());
   insert into public.platform_admins (user_id, role) values ('$OWNER', 'zella_owner'), ('$SUP', 'support_admin'), ('$BILL', 'billing_admin') on conflict do nothing;
   insert into public.platform_role_permissions (role, permission) values ('support_admin', 'businesses.view'), ('support_admin', 'support.manage'),
     ('billing_admin', 'businesses.view'), ('billing_admin', 'billing.view') on conflict do nothing;
   insert into public.businesses (id, name, industry_id, onboarding_status, is_active, timezone, origin, phone, address_line_1, city, state, postal_code)
     select b, n, '$IND', 'started', false, 'America/Chicago', 'self_signup', '+15125550123', '1 Main St', 'Austin', 'TX', '78701'
       from (values ('$B1'::uuid, 'Example Pipe Pros'), ('$B2', 'Other Pipe Co'), ('$B3', 'Third Pipe Co'), ('$B4', 'Fourth Pipe Co'),
                    ('$B5', 'Fifth Pipe Co'), ('$B6', 'Sixth Pipe Co'), ('$B7', 'Seventh Pipe Co'), ('$B9', 'Ninth Pipe Co')) v(b, n);
   insert into public.signup_applications (user_id, business_id, status, business_key, consents, draft) values
     ('$A1', '$B1', 'business_saved', gen_random_uuid(), '{\"terms\": {}, \"privacy\": {}, \"calls\": {}}', '{\"locations\": \"one\"}'),
     ('$A2', '$B2', 'receptionist_saved', gen_random_uuid(), '{\"terms\": {}, \"privacy\": {}, \"calls\": {}}', '{}'),
     ('$A3', '$B3', 'held', gen_random_uuid(), '{\"terms\": {}, \"privacy\": {}, \"calls\": {}}', '{}'),
     ('$A4', '$B4', 'business_saved', gen_random_uuid(), '{}', '{}'),
     ('$A5', '$B5', 'teach_saved', gen_random_uuid(), '{}', '{}'),
     ('$A6', '$B6', 'held', gen_random_uuid(), '{}', '{}'),
     ('$A7', '$B7', 'submitted', gen_random_uuid(), '{}', '{}'),
     ('$A8', null, 'consented', null, '{}', '{}'),
     ('$A9', '$B9', 'paid', gen_random_uuid(), '{}', '{}');
   update public.signup_applications set hold_payment_intent = 'pi_draft' || right(user_id::text, 2), hold_amount_minor = 50000, held_at = now(),
          hold_deadline = now() + interval '5 days' where user_id in ('$A3', '$A6');
   update public.signup_applications set submitted_at = now() where user_id = '$A7';
   insert into public.platform_settings (key, value) values ('app_base_url', '\"https://app.zellavoice.test\"'::jsonb) on conflict (key) do update set value = excluded.value;
   update public.platform_settings set value = 'true'::jsonb where key in ('self_signup_live', 'payments_live');
   insert into public.platform_settings (key, value) values ('email_live', 'false'::jsonb) on conflict (key) do update set value = excluded.value" > /dev/null || { echo "FAIL fixtures"; exit 1; }
APP() { q "select id from public.signup_applications where user_id = '$1'"; }
VER() { q "select to_json(active_at) #>> '{}' from public.signup_applications where user_id = '$1'"; }
AP1=$(APP "$A1"); AP2=$(APP "$A2"); AP3=$(APP "$A3"); AP4=$(APP "$A4"); AP5=$(APP "$A5"); AP6=$(APP "$A6"); AP7=$(APP "$A7"); AP8=$(APP "$A8"); AP9=$(APP "$A9")
q "insert into public.support_chats (user_id, application_id, status, escalation_reason, escalated_at) values ('$A5', '$AP5', 'waiting', 'asked_for_person', now() - interval '6 minutes')" > /dev/null

# --- who may see it
r=$(as "$BILL" "select public.zella_admin_signup_drafts()"); [ "$r" = "NOT_ALLOWED" ] && ok "no support.manage: no drafts" || bad "bill list: $r"
r=$(as "$A1" "select public.zella_admin_signup_drafts()"); [ "$r" = "NOT_ALLOWED" ] && ok "a business person: no drafts" || bad "person list: $r"
r=$(anon "select public.zella_admin_signup_drafts()"); [[ "$r" == *"permission denied"* ]] && ok "signed out: no drafts" || bad "anon list: $r"
r=$(as "$A1" "select public.zella_admin_signup_draft_get('$AP1')"); [ "$r" = "NOT_ALLOWED" ] && ok "a business person can't open a draft" || bad "person get: $r"
r=$(as "$A1" "select public.zella_admin_signup_draft_save('$AP2', 'teach', '{}', now())"); [ "$r" = "NOT_ALLOWED" ] && ok "a business person can't save another's draft" || bad "person save: $r"
r=$(anon "select public.zella_signup_draft_sweep()"); [[ "$r" == *"permission denied"* ]] && ok "the timer is server only" || bad "anon sweep: $r"
r=$(as "$SUP" "select public.zella_signup_draft_purge('$AP1', 'spam', null)"); [[ "$r" == *"permission denied"* ]] && ok "removing goes through the admin function only" || bad "purge direct: $r"

# --- the list
L=$(as "$SUP" "select public.zella_admin_signup_drafts()")
r=$(echo "$L" | python3 -c "import json,sys; d=json.load(sys.stdin); print(len(d['rows']), d['rows'][0]['business_name'], d['rows'][0]['chat']['status'], d['rows'][0]['chat']['waiting_minutes'])")
[ "$r" = "8 Fifth Pipe Co waiting 6" ] && ok "the list: 8 drafts (not the one sent for review), the waiting chat first with its wait" || bad "list: $r"
echo "$L" | grep -qE "0123|5550|512555" && bad "a phone number in the list" || ok "no phone number anywhere in the list"
r=$(echo "$L" | python3 -c "import json,sys; d=json.load(sys.stdin); r=[x for x in d['rows'] if x['id']=='$AP1'][0]; print(r['email_masked'] != 'alex@examplepipe.test' and '@' in r['email_masked'], r['step']['n'], r['step']['key'], r['not_paid'])")
[ "$r" = "True 4 teach False" ] || [ "$r" = "True 4 teach True" ] && ok "a row: the email masked, the step reached" || bad "row: $r"
r=$(as "$SUP" "select (x -> 'counts') from public.zella_admin_signup_drafts('held') x" | python3 -c "import json,sys; d=json.load(sys.stdin); print(d['all'], d['chat'], d['held'])")
[ "$r" = "8 1 2" ] && ok "counts: all, with a chat, card held" || bad "counts: $r"
r=$(as "$SUP" "select jsonb_array_length(x -> 'rows') from public.zella_admin_signup_drafts('held') x"); [ "$r" = "2" ] && ok "filter: card held" || bad "held filter: $r"
r=$(as "$SUP" "select jsonb_array_length(x -> 'rows') from public.zella_admin_signup_drafts('chat') x"); [ "$r" = "1" ] && ok "filter: open chat" || bad "chat filter: $r"
r=$(as "$SUP" "select x -> 'rows' -> 0 ->> 'business_name' from public.zella_admin_signup_drafts('all', 'third') x"); [ "$r" = "Third Pipe Co" ] && ok "search by business name" || bad "search: $r"
r=$(as "$SUP" "select public.zella_admin_signup_drafts('everything')"); [ "$r" = "INVALID_INPUT" ] && ok "an unknown filter is refused" || bad "filter: $r"
r=$(as "$SUP" "select jsonb_array_length(x -> 'rows') || ':' || (x ->> 'more') from public.zella_admin_signup_drafts('all', null, 3) x"); [ "$r" = "3:true" ] && ok "a page of 3, with more" || bad "page: $r"

# --- one draft
G=$(as "$SUP" "select public.zella_admin_signup_draft_get('$AP1')")
r=$(echo "$G" | python3 -c "import json,sys; d=json.load(sys.stdin); s={x['key']:x for x in d['steps']}; print(s['consent']['by'], s['consent']['business_only'], s['business']['by'], s['voice']['by'], s['payment']['business_only'], d['business']['phone_masked'])")
[ "$r" = "business True business None True •••0123" ] && ok "a draft: each step done and by whom; business-only steps; the phone masked" || bad "get: $r"
echo "$G" | grep -qE "5125550123|5550123" && bad "the full phone number in the draft" || ok "no full phone number in the draft"
r=$(as "$SUP" "select (x ->> 'can_edit') || '|' || (x -> 'row' ->> 'bucket') from public.zella_admin_signup_draft_get('$AP7') x"); [ "$r" = "false|waiting" ] && ok "a signup sent for review opens too, read only (its Signup tab)" || bad "submitted get: $r"

# --- the contact details, on request
r=$(as "$SUP" "select (x ->> 'email') || '|' || (x ->> 'phone') from public.zella_admin_signup_draft_contact('$AP1') x"); [ "$r" = "alex@examplepipe.test|+15125550123" ] && ok "contact details shown on request" || bad "contact: $r"
[ "$(q "select count(*) from public.audit_logs where action = 'signup_draft.contact_revealed' and entity_id = '$AP1' and user_id = '$SUP' and new_data ->> 'staff_name' is not null")" = "1" ] && ok "revealing them is audited with the staff member's name" || bad "contact audit"
r=$(as "$BILL" "select public.zella_admin_signup_draft_contact('$AP1')"); [ "$r" = "NOT_ALLOWED" ] && ok "no support.manage: no contact details" || bad "bill contact: $r"

# --- team saves, as the business
V1=$(VER "$A1")
r=$(as "$SUP" "select x ->> 'saved' from public.zella_admin_signup_draft_save('$AP1', 'business', '{\"name\": \"Example Pipe Pros LLC\"}', '$V1') x"); [ "$r" = "true" ] && ok "the team saves the business details" || bad "business save: $r"
r=$(q "select b.name || '|' || b.phone || '|' || b.city || '|' || a.last_edit_by || '|' || (a.staff_marks ? 'business') from public.businesses b join public.signup_applications a on a.business_id = b.id where b.id = '$B1'")
[ "$r" = "Example Pipe Pros LLC|+15125550123|Austin|zella_voice|true" ] && ok "the new name saved, fields left out kept (phone, city), marked as the team's" || bad "business after save: $r"
[ "$(q "select count(*) from public.audit_logs where action = 'signup.business' and entity_id = '$AP1' and user_id = '$A1'")" = "1" ] && ok "the business's own step function ran (its audit)" || bad "own audit"
[ "$(q "select count(*) from public.audit_logs where action = 'signup_draft.saved' and entity_id = '$AP1' and user_id = '$SUP' and new_data ->> 'step' = 'business' and new_data ->> 'staff_name' is not null")" = "1" ] \
  && ok "the save is audited with the staff member's name" || bad "staff audit"
r=$(as "$SUP" "select public.zella_admin_signup_draft_save('$AP1', 'business', '{\"name\": \"Example Pipe Pros\"}', '$V1')"); [ "$r" = "CHANGED_BY_TEAM" ] && ok "a stale save after a teammate: refused" || bad "stale team: $r"
V1=$(VER "$A1")
r=$(as "$SUP" "select public.zella_admin_signup_draft_save('$AP1', 'business', '{\"name\": \"x\"}', '$V1')"); [ "$r" = "NAME_REQUIRED" ] && ok "the business's own rules apply (name too short)" || bad "rule: $r"
r=$(as "$SUP" "select x ->> 'step' from public.zella_admin_signup_draft_save('$AP1', 'teach', '{\"section\": \"hours\", \"content\": {\"items\": [\"Mon to Fri 8 AM to 6 PM\"]}}', '$V1') x"); [ "$r" = "teach.hours" ] && ok "the team saves the hours (Teach Ava)" || bad "hours: $r"
V1=$(VER "$A1")
r=$(as "$SUP" "select public.zella_admin_signup_draft_save('$AP1', 'teach', '{\"section\": \"services\", \"content\": {\"items\": []}}', '$V1')"); [ "$r" = "SERVICES_REQUIRED" ] && ok "services need at least one (the business's rule)" || bad "services: $r"
as "$A1" "select public.zella_signup_teach_save('questions', '{\"items\": [\"Do you fix leaks?\"]}', true)" > /dev/null
r=$(as "$SUP" "select public.zella_admin_signup_draft_save('$AP1', 'teach', '{\"section\": \"services\", \"content\": {\"items\": [\"Leaks\"]}}', '$V1')"); [ "$r" = "CHANGED_BY_BUSINESS" ] && ok "a stale save after the business changed it: refused" || bad "stale business: $r"
for s in consent review payment id test_call submit; do
  r=$(as "$SUP" "select public.zella_admin_signup_draft_save('$AP1', '$s', '{}', '$(VER "$A1")')"); [ "$r" = "BUSINESS_ONLY" ] || { bad "business only $s: $r"; continue; }
done
ok "Terms and consent, review, payment, ID photo, test call and Submit: the business's only"
r=$(as "$SUP" "select public.zella_admin_signup_draft_save('$AP1', 'teach', '{}', null)"); [ "$r" = "VERSION_REQUIRED" ] && ok "a save names its version" || bad "no version: $r"
r=$(as "$SUP" "select public.zella_admin_signup_draft_save('$AP7', 'teach', '{}', now())"); [ "$r" = "NOT_FOUND" ] && ok "no team saves while a signup is in review" || bad "submitted save: $r"
V2=$(VER "$A2")
r=$(as "$SUP" "select x ->> 'step' from public.zella_admin_signup_draft_save('$AP2', 'voice', '{\"voice_id\": \"$VOICE\", \"languages\": [\"en\"], \"name\": \"Ava\", \"greeting\": \"Thanks for calling.\"}', '$V2') x"); [ "$r" = "voice" ] && ok "the team saves the voice" || bad "voice: $r"
V2=$(VER "$A2")
r=$(as "$SUP" "select x ->> 'status' from public.zella_admin_signup_draft_save('$AP2', 'plan', '{\"tier\": \"nova\", \"interval\": \"monthly\"}', '$V2') x"); [ "$r" = "plan_chosen" ] && ok "the team suggests the plan before payment" || bad "plan: $r"
# add-ons the business chose survive a team plan change (CodeAnt on PR 935): a save without add-ons keeps the stored ones,
# and an add-on the new plan doesn't offer is refused by name, never dropped silently
CV=$(q "select version from public.pricing_catalog_versions where is_current")
NOVA_ADDON=$(q "select ap.addon_code from public.pricing_addon_plans ap join public.pricing_addons ad on ad.catalog_version = ap.catalog_version and ad.addon_code = ap.addon_code join public.pricing_plans pp on pp.catalog_version = ap.catalog_version and pp.plan_code = ap.plan_code where ap.catalog_version = '$CV' and pp.tier = 'nova' and not pp.priced_per_business and ap.availability = 'price' and ad.kind in ('service','automation') order by ap.addon_code limit 1")
NOT_CORE=$(q "select ap.addon_code from public.pricing_addon_plans ap join public.pricing_addons ad on ad.catalog_version = ap.catalog_version and ad.addon_code = ap.addon_code join public.pricing_plans pp on pp.catalog_version = ap.catalog_version and pp.plan_code = ap.plan_code where ap.catalog_version = '$CV' and pp.tier = 'nova' and not pp.priced_per_business and ap.availability = 'price' and ad.kind in ('service','automation') and not exists (select 1 from public.pricing_addon_plans c join public.pricing_plans cp on cp.catalog_version = c.catalog_version and cp.plan_code = c.plan_code where c.catalog_version = '$CV' and cp.tier = 'core' and not cp.priced_per_business and c.addon_code = ap.addon_code and c.availability = 'price') order by ap.addon_code limit 1")
if [ -n "$NOVA_ADDON" ]; then
  as "$A2" "select public.zella_signup_plan_choose('nova', 'monthly', array['$NOVA_ADDON'])" > /dev/null
  V2=$(VER "$A2")
  r=$(as "$SUP" "select x ->> 'status' from public.zella_admin_signup_draft_save('$AP2', 'plan', '{\"tier\": \"nova\", \"interval\": \"yearly\"}', '$V2') x"); [ "$r" = "plan_chosen" ] || bad "plan interval change: $r"
  [ "$(q "select draft #>> '{plan,addons}' from public.signup_applications where id = '$AP2'")" = "[\"$NOVA_ADDON\"]" ] && ok "a team interval change keeps the business's add-ons" || bad "add-ons wiped: $(q "select draft #>> '{plan,addons}' from public.signup_applications where id = '$AP2'")"
  if [ -n "$NOT_CORE" ]; then
    as "$A2" "select public.zella_signup_plan_choose('nova', 'monthly', array['$NOT_CORE'])" > /dev/null
    V2=$(VER "$A2")
    r=$(as "$SUP" "select public.zella_admin_signup_draft_save('$AP2', 'plan', '{\"tier\": \"core\", \"interval\": \"monthly\"}', '$V2')")
    [ "$r" = "ADDON_NOT_OFFERED" ] && ok "an add-on the new plan doesn't offer is refused (named in the error), not dropped" || bad "tier change with an add-on: $r"
    [ "$(q "select draft #>> '{plan,tier}' from public.signup_applications where id = '$AP2'")" = "nova" ] && ok "the refused change left the plan as it was" || bad "plan changed after refusal"
    [ -n "$(as "$SUP" "select x #>> '{addon_names,$NOT_CORE}' from public.zella_admin_signup_draft_get('$AP2') x")" ] && ok "the draft names its add-ons for the team (no codes on screen)" || bad "add-on names"
    as "$A2" "select public.zella_signup_plan_choose('nova', 'monthly', '{}')" > /dev/null
  else ok "no nova-only add-on in this catalogue (tier check skipped)"; fi
  V2=$(VER "$A2")
else ok "no add-on offered on nova in this catalogue (add-on checks skipped)"; fi
V3=$(VER "$A3")
r=$(as "$SUP" "select public.zella_admin_signup_draft_save('$AP3', 'plan', '{\"tier\": \"core\", \"interval\": \"monthly\"}', '$V3')"); [ "$r" = "STEP_CLOSED" ] && ok "after the hold the plan stays closed (the business's rule)" || bad "plan after hold: $r"
r=$(as "$SUP" "select x ->> 'step' from public.zella_admin_signup_draft_save('$AP3', 'phone', '{\"choice\": \"new\", \"area_code\": \"512\"}', '$V3') x"); [ "$r" = "phone" ] && ok "the team picks a new local number's area code (nothing bought)" || bad "phone: $r"
[ "$(q "select phone_choice || reserved_area_code from public.signup_applications where id = '$AP3'")" = "new512" ] && ok "the phone choice saved" || bad "phone saved"
V3=$(VER "$A3")
r=$(as "$SUP" "select x ->> 'step' from public.zella_admin_signup_draft_save('$AP3', 'notifications', '{\"email\": true, \"app\": false, \"events\": [\"missed_call\"]}', '$V3') x"); [ "$r" = "notifications" ] && ok "the team sets the notifications" || bad "notifications: $r"
[ "$(q "select count(*) from public.billing_outbox where local_id = '$AP3'")" = "0" ] && ok "no Stripe command from team saves" || bad "outbox"

# --- the business confirms the team's steps; Submit waits for it
r=$(as "$A3" "select public.zella_signup_draft_marks() -> 'marks'" | python3 -c "import json,sys; print(sorted(json.load(sys.stdin).keys()))"); [ "$r" = "['notifications', 'phone']" ] && ok "the business sees which steps the team filled in" || bad "marks: $r"
as "$A3" "select public.zella_signup_draft_marks()" | grep -q "by_name" && bad "staff names reach the business" || ok "the business sees no staff names"
r=$(q "update public.signup_applications set status = 'submitted', submitted_at = now() where id = '$AP3'" 2>&1 | pick); [ "$r" = "CONFIRM_ZELLA_VOICE_STEPS" ] && ok "Submit is refused while team steps are unconfirmed" || bad "submit guard: $r"
r=$(as "$A3" "select public.zella_signup_draft_confirm('hours')"); [ "$r" = "NOT_MARKED" ] && ok "confirming a step the team didn't fill: refused" || bad "confirm unknown: $r"
r=$(as "$A3" "select public.zella_signup_draft_confirm('phone') -> 'marks'"); [ "$r" = '{"notifications": {"at": '"$(q "select to_json(staff_marks #>> '{notifications,at}') from public.signup_applications where id = '$AP3'")"'}}' ] && ok "the business confirms one step" || bad "confirm one: $r"
r=$(as "$A3" "select public.zella_signup_draft_confirm('all') -> 'marks'"); [ "$r" = "{}" ] && ok "the business confirms the rest" || bad "confirm all: $r"
[ "$(q "select count(*) from public.audit_logs where action = 'signup.team_steps_confirmed' and entity_id = '$AP3'")" = "2" ] && ok "confirming is audited" || bad "confirm audit"
r=$(q "begin; update public.signup_applications set status = 'submitted', submitted_at = now() where id = '$AP3'; rollback" 2>&1 | pick); [ "$r" != "CONFIRM_ZELLA_VOICE_STEPS" ] && ok "with every step confirmed, Submit may go" || bad "submit after confirm: $r"

# --- a team save racing the business: refused under the business's own lock
V4=$(VER "$A4")
( "${P[@]}" -c "begin" -c "select set_config('request.jwt.claims', json_build_object('sub', '$A4', 'role', 'authenticated')::text, true)" -c "set local role authenticated" \
    -c "select public.zella_signup_teach_save('hours', '{\"items\": [\"Mon\"]}', true)" -c "select pg_sleep(2)" -c "commit" > /dev/null 2>&1 ) &
sleep 0.7
r=$(as "$SUP" "select public.zella_admin_signup_draft_save('$AP4', 'teach', '{\"section\": \"services\", \"content\": {\"items\": [\"Drains\"]}}', '$V4')"); wait
[ "$r" = "CHANGED_BY_BUSINESS" ] && ok "a save racing the business: refused once the business's change lands" || bad "race: $r"
[ "$(q "select coalesce(draft #>> '{teach,services,content,items,0}', 'none') from public.signup_applications where id = '$AP4'")" = "none" ] && ok "nothing of the refused save is kept" || bad "race kept"

# --- the finish link
r=$(as "$SUP" "select (x ->> 'email_sent') || '|' || (x ->> 'words') from public.zella_admin_signup_draft_finish_link('$AP1') x")
[ "$r" = "false|Saved. No email was sent because emails are off. The business sees it when they sign in." ] && ok "finish link while emails are off: says no email was sent" || bad "link: $r"
[ "$(q "select count(*) from public.notifications where user_id = '$A1' and type = 'signup_draft' and metadata ->> 'code' = 'W3'")" = "1" ] && ok "the business gets it in the app" || bad "link notice"
[ "$(q "select count(*) from public.platform_emails where code like 'W%'")" = "0" ] && ok "no email queued while emails are off" || bad "email while off"
r=$(as "$SUP" "select public.zella_admin_signup_draft_finish_link('$AP1')"); [ "$r" = "SENT_RECENTLY" ] && ok "not twice within 10 minutes" || bad "link twice: $r"
r=$(as "$SUP" "select public.zella_admin_signup_draft_finish_link('$AP8')"); [ "$r" = "NO_BUSINESS_YET" ] && ok "no finish link before the Business step" || bad "no business link: $r"

# --- staff notes on a signup (owner, 21 Dec 2026: "finish this"): never the business's, append only, cards masked, keys refused
r=$(as "$SUP" "select x ->> 'body' from public.zella_admin_signup_note_add('$AP1', '  Called the owner, will finish Teach Ava tomorrow  ') x"); [ "$r" = "Called the owner, will finish Teach Ava tomorrow" ] && ok "notes: a team member adds a note (trimmed)" || bad "note add: $r"
r=$(as "$SUP" "select x ->> 'body' from public.zella_admin_signup_note_add('$AP5', 'Asked for a call back') x"); [ "$r" = "Asked for a call back" ] && ok "notes: a note on another signup" || bad "note add 5: $r"
r=$(as "$SUP" "select (x ->> 'masked') || '|' || (x ->> 'body' like '%4242 4242 4242 4242%') from public.zella_admin_signup_note_add('$AP1', 'Card 4242 4242 4242 4242 was read out') x"); [ "$r" = "true|false" ] && ok "notes: a card number is masked (D-347)" || bad "note card: $r"
r=$(as "$SUP" "select public.zella_admin_signup_note_add('$AP1', 'key sk_live_abcdef123456')"); [ "$r" = "NO_KEYS" ] && ok "notes: a key is refused" || bad "note key: $r"
r=$(as "$SUP" "select public.zella_admin_signup_note_add('$AP1', '   ')"); [ "$r" = "INVALID_INPUT" ] && ok "notes: an empty note is refused" || bad "note empty: $r"
r=$(as "$SUP" "select public.zella_admin_signup_note_add('$AP1', repeat('x', 2001))"); [ "$r" = "INVALID_INPUT" ] && ok "notes: more than 2000 characters refused" || bad "note long: $r"
r=$(as "$BILL" "select public.zella_admin_signup_note_add('$AP1', 'from billing')"); [ "$r" = "NOT_ALLOWED" ] && ok "notes: adding needs support.manage" || bad "bill note add: $r"
r=$(as "$BILL" "select jsonb_array_length(x -> 'notes') from public.zella_admin_signup_notes('$AP1') x"); [ "$r" = "2" ] && ok "notes: reading needs businesses.view only" || bad "bill note list: $r"
r=$(as "$SUP" "select (x -> 'notes' -> 0 ->> 'author') || '|' || (x -> 'notes' -> 0 ? 'created_at') || '|' || (x ->> 'can_add') from public.zella_admin_signup_notes('$AP1') x"); [[ "$r" == *"|true|true" ]] && [[ "$r" != "|"* ]] && ok "notes: newest first, with the author's name and the time" || bad "note list: $r"
r=$(as "$A1" "select public.zella_admin_signup_notes('$AP1')"); [ "$r" = "NOT_ALLOWED" ] && ok "notes: the business can't read them through the function" || bad "person notes: $r"
r=$(as "$A1" "select count(*) from public.signup_staff_notes"); [[ "$r" == *"permission denied"* || "$r" = "0" ]] && ok "notes: the business can't read the table" || bad "person table: $r"
r=$(anon "select public.zella_admin_signup_notes('$AP1')"); [[ "$r" == *"permission denied"* ]] && ok "notes: signed out, nothing" || bad "anon notes: $r"
r=$(q "update public.signup_staff_notes set body = 'changed' where application_id = '$AP1'" 2>&1 | pick); [ "$r" = "APPEND_ONLY" ] && ok "notes: append only, no edits" || bad "note update: $r"
r=$(q "delete from public.signup_staff_notes where application_id = '$AP1'" 2>&1 | pick); [ "$r" = "APPEND_ONLY" ] && ok "notes: append only, no deletes" || bad "note delete: $r"
[ "$(q "select count(*) from public.audit_logs where action = 'signup_note.added' and entity_id = '$AP1' and user_id = '$SUP' and not (new_data ? 'body')")" = "2" ] && ok "notes: each one audited, without its words" || bad "note audit"

# --- removing a draft
V6=$(VER "$A6")
r=$(as "$SUP" "select public.zella_admin_signup_draft_remove('$AP6', null, '$V6')"); [ "$r" = "REASON_REQUIRED" ] && ok "removing needs a reason" || bad "no reason: $r"
r=$(as "$SUP" "select public.zella_admin_signup_draft_remove('$AP6', 'bored', '$V6')"); [ "$r" = "REASON_REQUIRED" ] && ok "only the listed reasons" || bad "bad reason: $r"
r=$(as "$SUP" "select public.zella_admin_signup_draft_remove('$AP6', 'spam', now() - interval '1 day')"); [ "$r" = "CHANGED_BY_BUSINESS" ] && ok "removing checks the version too" || bad "remove version: $r"
r=$(as "$BILL" "select public.zella_admin_signup_draft_remove('$AP6', 'spam', '$V6')"); [ "$r" = "NOT_ALLOWED" ] && ok "no support.manage: can't remove" || bad "bill remove: $r"
r=$(as "$SUP" "select x ->> 'result' from public.zella_admin_signup_draft_remove('$AP6', 'duplicate', '$V6') x"); [ "$r" = "removed_hold_released" ] && ok "a held draft: the hold released first, then removed" || bad "remove held: $r"
r=$(q "select a.status || '|' || a.removed_reason || '|' || a.hold_release_reason || '|' || (a.draft = '{}') || '|' || (select count(*) from public.billing_outbox o where o.kind = 'signup_release' and o.local_id = a.id)
        from public.signup_applications a where a.id = '$AP6'")
[ "$r" = "abandoned|duplicate|duplicate|true|1" ] && ok "abandoned, its answers cleared, one release sent to Stripe through the outbox" || bad "after remove: $r"
r=$(as "$SUP" "select public.zella_admin_signup_draft_remove('$AP9', 'spam', '$(VER "$A9")')"); [ "$r" = "DRAFT_PAID" ] && ok "a draft that was charged can't be removed" || bad "paid remove: $r"
r=$(as "$SUP" "select public.zella_admin_signup_draft_remove('$AP7', 'spam', now())"); [ "$r" = "NOT_FOUND" ] && ok "a signup in review can't be removed here" || bad "submitted remove: $r"
[ "$(q "select count(*) from public.audit_logs where action = 'signup_draft.removed' and entity_id = '$AP6' and user_id = '$SUP' and new_data ->> 'reason' = 'duplicate'")" = "1" ] && ok "removing is audited" || bad "remove audit"

# --- the timer
q "update public.signup_applications set active_at = now() - interval '25 hours' where id = '$AP4';
   update public.signup_applications set active_at = now() - interval '31 days' where id = '$AP5';
   update public.signup_applications set active_at = now() - interval '31 days' where id = '$AP3'" > /dev/null
r=$(q "select public.zella_signup_draft_sweep()"); [ "$r" = '{"removed": 1, "reminded_day_1": 1, "reminded_day_3": 0}' ] && ok "the timer: a day 1 reminder and a removal; a held draft untouched" || bad "sweep: $r"
[ "$(q "select count(*) from public.notifications where user_id = '$A4' and metadata ->> 'code' = 'W1'")" = "1" ] && ok "day 1 reminder in the app" || bad "W1"
r=$(q "select a.status || '|' || a.removed_reason || '|' || (select c.status from public.support_chats c where c.application_id = a.id) from public.signup_applications a where a.id = '$AP5'")
[ "$r" = "abandoned|inactive|closed" ] && ok "30 days without a change: removed, its chat closed" || bad "removed: $r"
[ "$(q "select count(*) from public.signup_staff_notes where application_id = '$AP5'")" = "0" ] && ok "notes: removed with the signup's data" || bad "notes kept after removal"
[ "$(q "select status from public.signup_applications where id = '$AP3'")" = "held" ] && ok "a draft with a card hold is the hold's job, not the timer's" || bad "held swept"
r=$(q "select public.zella_signup_draft_sweep()"); [ "$r" = '{"removed": 0, "reminded_day_1": 0, "reminded_day_3": 0}' ] && ok "each reminder once" || bad "sweep again: $r"
q "update public.signup_applications set active_at = now() - interval '4 days' where id = '$AP4'" > /dev/null
q "insert into public.platform_settings (key, value) values ('email_live', 'true'::jsonb) on conflict (key) do update set value = excluded.value" > /dev/null
r=$(q "select public.zella_signup_draft_sweep() ->> 'reminded_day_3'"); [ "$r" = "1" ] && ok "day 3 reminder" || bad "W2: $r"
[ "$(q "select count(*) from public.platform_emails where code = 'W2' and to_email = 'lee@fourthpipe.test'")" = "1" ] && ok "while emails are on, the reminder is emailed" || bad "W2 email"
V4=$(VER "$A4")
as "$SUP" "select public.zella_admin_signup_draft_save('$AP4', 'teach', '{\"section\": \"services\", \"content\": {\"items\": [\"Drains\"]}}', '$V4')" > /dev/null
r=$(q "select (active_at > now() - interval '1 minute') || '|' || coalesce(draft_reminded_1_at::text, 'none') || '|' || coalesce(draft_reminded_2_at::text, 'none') from public.signup_applications where id = '$AP4'")
[ "$r" = "true|none|none" ] && ok "a team change starts the 30 days again, and the reminders with them" || bad "reset by team: $r"
q "update public.signup_applications set active_at = now() - interval '29 days' where id = '$AP4'" > /dev/null
as "$A4" "select public.zella_signup_teach_save('hours', '{\"items\": [\"Tue\"]}', true)" > /dev/null
r=$(q "select active_at > now() - interval '1 minute' from public.signup_applications where id = '$AP4'"); [ "$r" = "t" ] && ok "a business change starts the 30 days again" || bad "reset by business: $r"
r=$(q "select x -> 'rows' -> 0 ->> 'removal_at' is not null from public.zella_admin_signup_drafts('all', 'fourth') x" 2>/dev/null)
r=$(as "$SUP" "select (x -> 'rows' -> 0 ->> 'removal_at')::timestamptz > now() + interval '29 days' from public.zella_admin_signup_drafts('all', 'fourth') x"); [ "$r" = "t" ] && ok "the list shows when an unpaid draft would be removed" || bad "removal_at: $r"

# --- Businesses, Signups: one list of everyone who started, in every state (D-348 layout, owner 21 Dec 2026)
A10=${U}b0; A11=${U}b1; A12=${U}b2; A13=${U}b3; A14=${U}b4; B10=${BB}c0; B11=${BB}c1; B12=${BB}c2; B13=${BB}c3; B14=${BB}c4
q "insert into auth.users (id, email, invited_at) values ('$A10','tenth@approvedpipe.test',now()), ('$A11','eleventh@livepipe.test',now()),
     ('$A12','twelfth@declinedpipe.test',now()), ('$A13','thirteenth@changespipe.test',now()), ('$A14','fourteenth@refundedpipe.test',now());
   insert into public.businesses (id, name, industry_id, onboarding_status, is_active, timezone, origin, phone)
     select b, n, '$IND', 'started', false, 'America/Chicago', 'self_signup', '+15125550199'
       from (values ('$B10'::uuid, 'Tenth Approved Pipe'), ('$B11', 'Eleventh Live Pipe'), ('$B12', 'Twelfth Declined Pipe'),
                    ('$B13', 'Thirteenth Changes Pipe'), ('$B14', 'Fourteenth Refunded Pipe')) v(b, n);
   insert into public.signup_applications (user_id, business_id, status, business_key, submitted_at, decided_at, decided_by, decision, decision_source) values
     ('$A10', '$B10', 'approved', gen_random_uuid(), now() - interval '2 hours', now() - interval '1 hour', '$OWNER', 'approved', 'person'),
     ('$A11', '$B11', 'live', gen_random_uuid(), now() - interval '3 days', now() - interval '3 days', null, 'approved', 'auto'),
     ('$A12', '$B12', 'declined', gen_random_uuid(), now() - interval '2 days', now() - interval '2 days', '$OWNER', 'declined', 'person'),
     ('$A13', '$B13', 'changes_requested', gen_random_uuid(), now() - interval '1 day', now() - interval '20 hours', '$OWNER', 'changes_requested', 'person'),
     ('$A14', '$B14', 'refunded', gen_random_uuid(), now() - interval '5 days', now() - interval '5 days', '$OWNER', 'declined', 'person');
   update public.businesses set onboarding_status = 'active', is_active = true where id = '$B11'" > /dev/null || bad "signups fixtures"
r=$(as "$A1" "select public.zella_admin_signups()"); [ "$r" = "NOT_ALLOWED" ] && ok "Signups: a business person can't read it" || bad "signups person: $r"
r=$(anon "select public.zella_admin_signups()"); [[ "$r" == *"permission denied"* ]] && ok "Signups: signed out can't read it" || bad "signups anon: $r"
r=$(as "$BILL" "select x ->> 'status' from public.zella_admin_signups() x"); [ "$r" = "all" ] && ok "Signups: businesses.view reads it (it is part of Businesses)" || bad "signups bill: $r"
r=$(as "$SUP" "select public.zella_admin_signups('everything')"); [ "$r" = "INVALID_INPUT" ] && ok "Signups: an unknown status is refused" || bad "signups filter: $r"
S=$(as "$SUP" "select public.zella_admin_signups('all', null, 100)")
WANT=$(q "select jsonb_build_object('progress', count(*) filter (where status in ('started','consented','business_saved','teach_saved','receptionist_saved','plan_chosen','reviewed','held','hold_released','paid','checklist_done')),
            'waiting', count(*) filter (where status = 'submitted'), 'changes', count(*) filter (where status = 'changes_requested'),
            'approved', count(*) filter (where status in ('approved','live')), 'declined', count(*) filter (where status in ('declined','refunded')),
            'removed', count(*) filter (where status = 'abandoned'), 'all', count(*)) from public.signup_applications")
r=$(python3 -c "import json,sys; a=json.loads(sys.argv[1])['counts']; b=json.loads(sys.argv[2]); print(a==b, a)" "$S" "$WANT")
[[ "$r" == True* ]] && ok "Signups: a count for every status tab, and All" || bad "signups counts: $r"
r=$(echo "$S" | python3 -c "import json,sys; d=json.load(sys.stdin); print(len(d['rows']), d['rows'][0]['bucket'], d['rows'][0]['business_name'])")
[ "$r" = "$(q "select count(*) from public.signup_applications") waiting Seventh Pipe Co" ] && ok "Signups: All lists everyone, waiting for review first" || bad "signups all: $r"
echo "$S" | grep -qE "0123|0199|5550|512555" && bad "Signups: a phone number in the list" || ok "Signups: no phone number anywhere in the list"
echo "$S" | grep -q "tenth@approvedpipe.test" && bad "Signups: a full email in the list" || ok "Signups: emails masked"
r=$(echo "$S" | python3 -c "import json,sys; d=json.load(sys.stdin); r={x['business_name']:x for x in d['rows']}; a=r['Tenth Approved Pipe']; l=r['Eleventh Live Pipe']; print(a['bucket'], a['business_id'], a['stage'], a['decided_by_name'] is not None, l['stage'], l['automatic'], r['Thirteenth Changes Pipe']['bucket'], r['Fourteenth Refunded Pipe']['bucket'])")
[ "$r" = "approved $B10 setting_up True live True changes declined" ] && ok "Signups: approved rows link to the business with its stage (setting up, live), who approved or automatically" || bad "signups approved rows: $r"
r=$(as "$SUP" "select string_agg(e ->> 'business_name', ',' order by e ->> 'business_name') from public.zella_admin_signups('approved') x, jsonb_array_elements(x -> 'rows') e"); [ "$r" = "Eleventh Live Pipe,Tenth Approved Pipe" ] && ok "Signups: the Approved tab (approved and live)" || bad "approved tab: $r"
r=$(as "$SUP" "select string_agg(e ->> 'business_name', ',' order by e ->> 'business_name') from public.zella_admin_signups('declined') x, jsonb_array_elements(x -> 'rows') e"); [ "$r" = "Fourteenth Refunded Pipe,Twelfth Declined Pipe" ] && ok "Signups: the Declined tab (declined and refunded)" || bad "declined tab: $r"
r=$(as "$SUP" "select string_agg((e ->> 'bucket') || ':' || coalesce(e ->> 'removed_reason', 'none'), ',') from public.zella_admin_signups('removed') x, jsonb_array_elements(x -> 'rows') e")
[[ "$r" =~ ^(removed:(duplicate|inactive),?)+$ ]] && ok "Signups: the Removed tab, each with its reason" || bad "removed tab: $r"
r=$(as "$SUP" "select jsonb_array_length(x -> 'rows') || ':' || (x -> 'rows' -> 0 ->> 'business_name') from public.zella_admin_signups('changes') x"); [ "$r" = "1:Thirteenth Changes Pipe" ] && ok "Signups: the Changes asked tab" || bad "changes tab: $r"
r=$(as "$SUP" "select string_agg(e ->> 'bucket', ',') from public.zella_admin_signups('progress') x, jsonb_array_elements(x -> 'rows') e"); [[ "$r" =~ ^(progress,?)+$ ]] && ok "Signups: the In progress tab holds drafts only" || bad "progress tab: $r"
r=$(as "$SUP" "select x -> 'rows' -> 0 ->> 'business_name' from public.zella_admin_signups('all', 'tenth@approved') x"); [ "$r" = "Tenth Approved Pipe" ] && ok "Signups: search by email" || bad "search email: $r"
r=$(as "$SUP" "select x -> 'rows' -> 0 ->> 'business_name' from public.zella_admin_signups('all', 'eleventh live') x"); [ "$r" = "Eleventh Live Pipe" ] && ok "Signups: search by business name" || bad "search name: $r"
r=$(as "$SUP" "select jsonb_array_length(x -> 'rows') from public.zella_admin_signups('all', '%') x"); [ "$r" = "$(q "select count(*) from public.signup_applications")" ] && ok "Signups: a wildcard in the search is plain text" || bad "search wildcard: $r"
r=$(as "$SUP" "select jsonb_array_length(x -> 'rows') || ':' || (x ->> 'more') || ':' || (x -> 'rows' -> 0 ->> 'id' <> (select y -> 'rows' -> 0 ->> 'id' from public.zella_admin_signups('all', null, 3, 0) y)) from public.zella_admin_signups('all', null, 3, 3) x"); [ "$r" = "3:true:true" ] && ok "Signups: pages of 3 (the second page starts after the first)" || bad "signups page: $r"
r=$(as "$SUP" "select public.zella_admin_signups('all', repeat('x', 81))"); [ "$r" = "INVALID_INPUT" ] && ok "Signups: a search longer than 80 is refused" || bad "long search: $r"

# --- the rollback waits for unconfirmed team steps
r=$("${P[@]}" -f "$RB" 2>&1 | pick); [ "$r" = "ROLLBACK_IN_USE" ] && ok "rollback refused while team steps are unconfirmed" || bad "rollback in use: $r"

echo "passed $passes, failed $fails"
[ "$fails" = 0 ]
