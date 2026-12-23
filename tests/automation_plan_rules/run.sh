#!/usr/bin/env bash
# sql/zella_automation_plan_rules.sql (Create Business, the automations step, D-311) on an ISOLATED copy of production's
# structure (never production; QA-1). Test data only (SEC-4). Nothing is called, sent or switched on.
# Checks:
#   - before the file, a plan's automations aren't checked: Core switches on a Follow-up Plus automation, AI call-back and
#     Win back; any plan switches on an automation in no pack; a business with no plan switches on a paid pack's; the
#     setup save takes a timing that isn't offered (these checks must fail);
#   - after it, each is refused (AUTOMATION_NOT_IN_PLAN with the automation's name, AUTOMATION_SETTING_INVALID with its
#     kind), saving nothing, and so is moving an automation that is on to a business whose plan excludes it; the step's
#     read says what the plan includes;
#   - a business still on an older price list is checked by that list's packs, not the current one's;
#   - Essentials on Core, a pack Nova includes, a paid pack chosen as an add-on on Core, the business's own industry
#     automation on Core, an automation already on, and the usual setup save all still work; the industry automations
#     and the industry defaults on Core add a pack's automation switched off instead of failing;
#   - applies twice; the rollback restores every replaced function exactly, drops the rest and runs twice.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
ZSFX="$$_$RANDOM"; DB=${DB:-zapr_$ZSFX}
. "$REPO/tests/lib/own_state.sh" zella_automation_plan_rules   # applied (sql/MANIFEST): the state before it, then production now
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zapr_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
zclaim_build ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build"; ZCLAIM_STATUS=1; exit 1; }
FILE="$REPO/sql/zella_automation_plan_rules.sql"; RB="$REPO/sql/rollback/zella_automation_plan_rules_rollback.sql"
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
chk() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (got '$2', want '$3')"; fi; }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1" 2>&1; }
code() { sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\|{"role"\)' | grep . | head -1; }
run() { local out; out=$("${P[@]}" -c "$1" 2>&1); if [[ "$out" == *ERROR* ]]; then echo "$out" | code; else echo "written"; fi; }
detail() { "${P[@]}" -c "$1" 2>&1 | sed -n 's/^DETAIL: *//p' | head -1; }
defs() { q "select string_agg(md5(pg_get_functiondef(to_regprocedure(s))), ',' order by s) from unnest(array['public.zella_apply_industry_automations(uuid)', 'public.zella_apply_industry_defaults(uuid)', 'public.zella_setup_save_automations(uuid, uuid, jsonb, jsonb)']) s"; }

U=e9600000-0000-4000-8000-00000000000
q "insert into auth.users (id, email, invited_at) values ('${U}1', 'ops@automationplans.test', now());
   insert into public.platform_admins (user_id, role) values ('${U}1', 'zella_owner') on conflict do nothing;
   insert into public.profiles (id) values ('${U}1') on conflict do nothing" > /dev/null || { echo "FAIL users"; ZCLAIM_STATUS=1; exit 1; }
CTX="'{\"ip\":\"203.0.113.7\",\"user_agent\":\"automation-plans-test\"}'::jsonb"
n=0
biz() {   # name, industry slug, tier or "" for no plan, price list version (v11 when left out)
  local b; n=$((n + 1))
  b=$(q "insert into public.businesses (name, industry_id, onboarding_status, timezone) values ('$1', (select id from public.industries where slug = '$2'), 'business_info', 'America/Chicago') returning id" | head -1)
  [[ "$b" =~ ^[0-9a-f-]{36}$ ]] || { echo "FAIL setup: business $1 ($b)"; ZCLAIM_STATUS=1; exit 1; }
  if [ -n "$3" ]; then
    q "insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, setup_fee_cents, minutes, texts, emails, team_seats, phone_numbers, locations, languages, idempotency_key, values_hash, catalog_version)
       values ('$b', 1, '$3', 'monthly', 23900, 0, 300, 500, 1000, 3, 1, 1, array['en'], 'automation-plan-test-$n', 'x', '${4:-v11}')" > /dev/null || { echo "FAIL setup: plan $1"; ZCLAIM_STATUS=1; exit 1; }
  fi
  echo "$b"
}
CORE=$(biz "Example Core Salon" beauty-salon core) || exit 1
NOVA=$(biz "Example Nova Salon" beauty-salon nova) || exit 1
ADDON=$(biz "Example Core Salon With Pack" beauty-salon core) || exit 1
NOPLAN=$(biz "Example Unplanned Salon" beauty-salon "") || exit 1
HVAC=$(biz "Example Core Heating" hvac core) || exit 1
# CodeAnt on #846 (4942474781): an older price list (test data, never current) where Aftercare check-in is in Essentials,
# for a Core business still on it; v11 puts it in Follow-up Plus, paid on Core (written with triggers off: a price list's
# rows are frozen once it is no longer a draft)
zout=$(q "set session_replication_role = replica;
   insert into public.pricing_catalog_versions (version, is_current, status, based_on, superseded_at, note) values ('v846', false, 'superseded', 'v11', now(), 'automation plan test');
   insert into public.pricing_plans select (jsonb_populate_record(null::public.pricing_plans, to_jsonb(x) || '{\"catalog_version\":\"v846\"}')).* from public.pricing_plans x where catalog_version = 'v11';
   insert into public.pricing_addons select (jsonb_populate_record(null::public.pricing_addons, to_jsonb(x) || '{\"catalog_version\":\"v846\"}')).* from public.pricing_addons x where catalog_version = 'v11';
   insert into public.pricing_automation_packs select (jsonb_populate_record(null::public.pricing_automation_packs, to_jsonb(x) || '{\"catalog_version\":\"v846\"}')).* from public.pricing_automation_packs x where catalog_version = 'v11';
   insert into public.pricing_automation_pack_plans select (jsonb_populate_record(null::public.pricing_automation_pack_plans, to_jsonb(x) || '{\"catalog_version\":\"v846\"}')).* from public.pricing_automation_pack_plans x where catalog_version = 'v11';
   insert into public.pricing_automations select (jsonb_populate_record(null::public.pricing_automations, to_jsonb(x) || jsonb_build_object('catalog_version', 'v846',
     'pack_code', case when lower(replace(x.name, '-', ' ')) = 'aftercare check in' then 'essentials' else x.pack_code end))).* from public.pricing_automations x where catalog_version = 'v11'") \
  || { echo "FAIL setup: older price list: $zout"; ZCLAIM_STATUS=1; exit 1; }
OLDLIST=$(biz "Example Core Salon On An Older List" beauty-salon core v846) || exit 1
# the salon's industry seed rows the isolated copy doesn't carry (production has them: industry_crm_presets, presets)
q "insert into public.industry_crm_presets (key, match, config) values ('beauty_salon', array['beautysalon'], '{}') on conflict do nothing;
   insert into public.industry_automation_presets (industry_key, name, description, trigger_type, trigger_config)
   select 'beauty_salon', 'Long gap check in', 'Check in with customers who have not visited for four months.', 'service_due', '{}'
    where not exists (select 1 from public.industry_automation_presets where industry_key = 'beauty_salon' and name = 'Long gap check in')" > /dev/null \
  || { echo "FAIL setup: industry seed"; ZCLAIM_STATUS=1; exit 1; }
q "insert into public.business_addons (business_id, catalog_version, addon_code, quantity, status) values ('$ADDON', 'v11', 'follow_up_plus_pack', 1, 'chosen')" > /dev/null || { echo "FAIL setup: add-on"; ZCLAIM_STATUS=1; exit 1; }
# an automation switched on before the rule (a Core business with a Follow-up Plus automation already on)
# (written past the rule's trigger, as production could have held it)
OLD=$(q "set session_replication_role = replica; insert into public.automations (business_id, name, trigger_type, status, trigger_config, actions, conditions) values ('$CORE', 'Rebooking reminder', 'service_due', 'active', '{}', '[]', '{}') returning id" | head -1)
on() { run "insert into public.automations (business_id, name, trigger_type, status, trigger_config, actions, conditions) values ('$1', '$2', '$3', 'paused', '{}', '[]', '{}')"; }
clear() { q "delete from public.automations where id <> '$OLD'" > /dev/null; }
std() {   # one standard automation for the setup save: kind, enabled, trigger_config
  echo "{\"trigger_type\":\"$1\",\"name\":\"$1\",\"description\":\"x\",\"enabled\":$2,\"trigger_config\":$3,\"actions\":[{\"type\":\"send_reminder\"}]}"; }
save() { run "begin; select set_config('request.jwt.claims', '{\"role\":\"service_role\"}', true); set local role service_role;
  select public.zella_setup_save_automations('${U}1', '$1', '{\"start_on_save\":false,\"standard\":[$2]}'::jsonb, $CTX); commit;"; }
saved_on() { q "select count(*) from public.automations where business_id = '$1' and status <> 'disabled'"; }
USUAL="$(std appointment_reminder true '{"hours_before":[24,2],"channel":"sms","notify_via":"both"}'),$(std new_lead_callback false '{"minutes_after":5,"notify_via":"both"}')"

refusals() {   # each must FAIL before the file and PASS after it
  chk "$1: Core can't switch on a Follow-up Plus automation" "$(on "$CORE" 'Aftercare check-in' appointment_followup)" "AUTOMATION_NOT_IN_PLAN"
  chk "$1: the refusal names the automation" "$(detail "insert into public.automations (business_id, name, trigger_type, status, trigger_config, actions, conditions) values ('$CORE', 'Aftercare check in', 'appointment_followup', 'paused', '{}', '[]', '{}')")" "Aftercare check in"
  chk "$1: Core can't switch on AI call-back" "$(on "$CORE" 'New lead callback' new_lead_callback)" "AUTOMATION_NOT_IN_PLAN"
  chk "$1: Core can't switch on Win back (its pack is paid on Core)" "$(on "$CORE" 'Lead reactivation' lead_reactivation)" "AUTOMATION_NOT_IN_PLAN"
  chk "$1: no plan switches on an automation in no pack (Nova)" "$(on "$NOVA" 'Quote follow up' quote_follow_up)" "AUTOMATION_NOT_IN_PLAN"
  chk "$1: a business with no plan can't switch on a paid pack's automation" "$(on "$NOPLAN" 'Rebooking reminder' service_due)" "AUTOMATION_NOT_IN_PLAN"
  chk "$1: switching an automation off and on again on Core is refused" \
    "$(run "update public.automations set status = 'disabled' where id = '$OLD'; update public.automations set status = 'active' where id = '$OLD'")" "AUTOMATION_NOT_IN_PLAN"
  q "update public.automations set status = 'active' where id = '$OLD'" > /dev/null 2>&1 || q "set session_replication_role = replica; update public.automations set status = 'active' where id = '$OLD'" > /dev/null
  # CodeAnt on #846: an automation that is on and is retyped into a pack the plan doesn't include is refused
  chk "$1: retyping an automation that is on into AI call-back on Core is refused" \
    "$(run "insert into public.automations (business_id, name, trigger_type, status, trigger_config, actions, conditions) values ('$CORE', 'Appointment reminders', 'appointment_reminder', 'paused', '{}', '[]', '{}'); update public.automations set trigger_type = 'new_lead_callback' where business_id = '$CORE' and trigger_type = 'appointment_reminder'")" "AUTOMATION_NOT_IN_PLAN"
  # CodeAnt on #846 (4942176969): an automation that is on can't be moved to a business whose plan excludes its pack
  chk "$1: moving a Follow-up Plus automation that is on from Nova to Core is refused" \
    "$(run "insert into public.automations (business_id, name, trigger_type, status, trigger_config, actions, conditions) values ('$NOVA', 'Aftercare check-in', 'appointment_followup', 'paused', '{}', '[]', '{}'); update public.automations set business_id = '$CORE' where business_id = '$NOVA' and name = 'Aftercare check-in'")" "AUTOMATION_NOT_IN_PLAN"
  clear
  chk "$1: the setup save refuses AI call-back on Core" "$(save "$CORE" "$(std new_lead_callback true '{"minutes_after":5,"notify_via":"both"}')")" "AUTOMATION_NOT_IN_PLAN"
  chk "$1: and saves nothing" "$(saved_on "$CORE")" "1"
  chk "$1: the setup save refuses a timing that isn't offered" "$(save "$NOVA" "$(std no_show_follow_up true '{"minutes_after":45,"channel":"sms"}')")" "AUTOMATION_SETTING_INVALID"
  chk "$1: the step reads what Core includes" "$(q "select public.zella_setup_automation_plan('${U}1', '$CORE') #>> '{plan,tier}'")" "core"
  clear
}
keeps() {   # must PASS before and after
  chk "$1: Core switches on an Essentials automation" "$(on "$CORE" 'Appointment reminders' appointment_reminder)" "written"
  chk "$1: Nova switches on a Follow-up Plus automation (included)" "$(on "$NOVA" 'Aftercare check-in' appointment_followup)" "written"
  chk "$1: Core with the Follow-up Plus pack chosen switches it on" "$(on "$ADDON" 'Aftercare check-in' appointment_followup)" "written"
  chk "$1: Core switches on the business's own industry automation (in no pack)" "$(on "$HVAC" 'Emergency intake' record_status_action)" "written"
  chk "$1: an automation already on stays on when its settings change" "$(run "update public.automations set trigger_config = '{\"days\":30}' where id = '$OLD'")" "written"
  chk "$1: the usual setup save on Core saves" "$(save "$CORE" "$USUAL")" "written"
  # CodeAnt on #846 (automationPlan.js:79): an automation on before the rule stays on when the setup save sends it on with
  # the wizard's own name (a new name in the same pack is no new pack)
  q "set session_replication_role = replica; insert into public.automations (business_id, name, trigger_type, status, trigger_config, actions, conditions) values ('$CORE', 'Lead reactivation', 'lead_reactivation', 'active', '{}', '[]', '{}')" > /dev/null
  chk "$1: the setup save keeps a Win back automation already on, renamed, on Core" \
    "$(save "$CORE" "$(std lead_reactivation true '{"days_inactive":90,"notify_via":"both"}')")$(q "select status <> 'disabled' from public.automations where business_id = '$CORE' and trigger_type = 'lead_reactivation'")" "writtent"
  # CodeAnt on #846 (4942474781): the pack is read from the price list the business's plan was saved with, not the current one
  chk "$1: Core on an older price list switches on Aftercare check-in, in that list's Essentials" "$(on "$OLDLIST" 'Aftercare check-in' appointment_followup)" "written"
  chk "$1: applying the industry automations on Core works" "$(run "select public.zella_apply_industry_automations('$CORE')")" "written"
  clear
}

before=$(defs)
if ! zown_now; then
echo "-- before the file (each of these must FAIL)"
out=$(refusals before); echo "$out" | sed 's/^/   /'
nb=$(echo "$out" | grep -c '^PASS' || true)
if [ "$nb" = "0" ]; then ok "every refusal check fails before the file"; else bad "$nb refusal checks passed before the file"; fi
keeps before
"${P[@]}" -f "$FILE" > /dev/null 2>&1 && ok "applies" || bad "applies: $("${P[@]}" -f "$FILE" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$FILE" > /dev/null 2>&1 && ok "applies twice" || bad "applies twice"
fi
echo "-- after the file"
refusals after
keeps after
run "select public.zella_apply_industry_automations('$CORE')" > /dev/null
chk "after: the industry defaults add a pack's automation switched off on Core" "$(q "select status from public.automations where business_id = '$CORE' and name = 'Long gap check in' limit 1")" "disabled"
# CodeAnt on #846 (nitpick, run.sh:117): the industry defaults (zella_apply_industry_defaults, replaced too) add a default
# the plan doesn't include switched off, and one it includes paused, on Core
q "insert into public.industry_automation_defaults (industry_id, trigger_type, enabled, config)
   select id, k, true, '{}' from public.industries, unnest(array['appointment_reminder', 'lead_reactivation']) k where slug = 'beauty-salon'
   on conflict (industry_id, trigger_type) do update set enabled = true" > /dev/null
q "delete from public.automations where business_id = '$CORE' and trigger_type in ('appointment_reminder', 'lead_reactivation')" > /dev/null
chk "after: the industry defaults on Core run" "$(run "select public.zella_apply_industry_defaults('$CORE')")" "written"
chk "after: and add Win back switched off and the reminder paused" \
  "$(q "select string_agg(trigger_type || '=' || status, ',' order by trigger_type) from public.automations where business_id = '$CORE' and trigger_type in ('appointment_reminder', 'lead_reactivation')")" "appointment_reminder=paused,lead_reactivation=disabled"
chk "after: the step's read says Core doesn't include Follow-up Plus, at \$19" \
  "$(q "select p ->> 'included' || ',' || (p ->> 'priceCents') from jsonb_array_elements(public.zella_setup_automation_plan('${U}1', '$CORE') -> 'packs') p where p ->> 'code' = 'follow_up_plus'")" "false,1900"
chk "after: and call recordings at \$19 on Core" "$(q "select public.zella_setup_automation_plan('${U}1', '$CORE') #>> '{recordings,priceCents}'")" "1900"
chk "after: the new functions aren't callable by signed in users or the public" \
  "$(q "select bool_or(has_function_privilege(r, f, 'execute'))::text from unnest(array['authenticated', 'anon']) r, unnest(array['public.zella_automation_pack(uuid, text, text)', 'public.zella_plan_includes_pack(uuid, text)', 'public.zella_setup_automation_plan(uuid, uuid)']) f")" "false"
# CodeAnt on #846 (4935710967, 4935403458): with no plan the read still names each automation's pack and lists the packs,
# so the step never offers a paid one; and it says whether recording is on (4935353899)
chk "after: with no plan, the read names Win back's pack" "$(q "select public.zella_setup_automation_plan('${U}1', '$NOPLAN') #>> '{automations,lead_reactivation}'")" "win_back_recall"
chk "after: with no plan, the read lists Essentials included and Follow-up Plus not" \
  "$(q "select string_agg(p ->> 'code' || '=' || (p ->> 'included'), ',' order by p ->> 'code') from jsonb_array_elements(public.zella_setup_automation_plan('${U}1', '$NOPLAN') -> 'packs') p where p ->> 'code' in ('essentials', 'follow_up_plus')")" "essentials=true,follow_up_plus=false"
chk "after: the read says recording is off for Core" "$(q "select public.zella_setup_automation_plan('${U}1', '$CORE') #>> '{recordings,on}'")" "false"
# CodeAnt on #846 (4935463649): a missing or changed plan trigger is drift; the rollback refuses and undoes nothing
q "drop trigger zella_automation_plan_trg on public.automations" > /dev/null
if ! zown_now; then
chk "the rollback refuses a missing plan trigger (ROLLBACK_DRIFT)" "$("${P[@]}" -f "$RB" 2>&1 | grep -o "ERROR: *ROLLBACK_DRIFT" | head -1 | sed "s/ERROR: *//")" "ROLLBACK_DRIFT"
q "create trigger zella_automation_plan_trg before insert on public.automations for each row execute function public.zella_automation_plan_guard()" > /dev/null
chk "the rollback refuses a changed plan trigger (ROLLBACK_DRIFT)" "$("${P[@]}" -f "$RB" 2>&1 | grep -o "ERROR: *ROLLBACK_DRIFT" | head -1 | sed "s/ERROR: *//")" "ROLLBACK_DRIFT"
chk "the refused rollbacks changed nothing" "$(q "select count(*) from pg_proc where proname in ('zella_automation_pack', 'zella_plan_includes_pack', 'zella_automation_plan_guard', 'zella_setup_automation_plan')")" "4"
"${P[@]}" -f "$FILE" > /dev/null 2>&1 && ok "applying again restores the trigger" || bad "applying again restores the trigger"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback runs" || bad "rollback runs: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback runs twice" || bad "rollback runs twice"
chk "rollback restores every replaced function exactly" "$(defs)" "$before"
chk "rollback drops the trigger and the new functions" "$(q "select count(*) from pg_trigger where tgname = 'zella_automation_plan_trg'")$(q "select count(*) from pg_proc where proname in ('zella_automation_pack', 'zella_plan_includes_pack', 'zella_automation_plan_guard', 'zella_setup_automation_plan')")" "00"
fi
echo "automation_plan_rules: $fails failed"
[ "$fails" = 0 ] || ZCLAIM_STATUS=1
exit $ZCLAIM_STATUS
