#!/usr/bin/env bash
# sql/zella_automation_plan_rules.sql (Create Business, the automations step, D-311) on an ISOLATED copy of production's
# structure (never production; QA-1). Test data only (SEC-4). Nothing is called, sent or switched on.
# Checks:
#   - before the file, a plan's automations aren't checked: Core switches on a Follow-up Plus automation, AI call-back and
#     Win back; any plan switches on an automation in no pack; a business with no plan switches on a paid pack's; the
#     setup save takes a timing that isn't offered (these checks must fail);
#   - after it, each is refused (AUTOMATION_NOT_IN_PLAN with the automation's name, AUTOMATION_SETTING_INVALID with its
#     kind), saving nothing; the step's read says what the plan includes;
#   - Essentials on Core, a pack Nova includes, a paid pack chosen as an add-on on Core, the business's own industry
#     automation on Core, an automation already on, and the usual setup save all still work; the industry defaults on
#     Core add a pack's automation switched off instead of failing;
#   - applies twice; the rollback restores every replaced function exactly, drops the rest and runs twice.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
ZSFX="$$_$RANDOM"; DB=${DB:-zapr_$ZSFX}
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zapr_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
zclaim_build > /dev/null || { echo "FAIL build"; ZCLAIM_STATUS=1; exit 1; }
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
biz() {   # name, industry slug, tier or "" for no plan
  local b; n=$((n + 1))
  b=$(q "insert into public.businesses (name, industry_id, onboarding_status, timezone) values ('$1', (select id from public.industries where slug = '$2'), 'business_info', 'America/Chicago') returning id" | head -1)
  [[ "$b" =~ ^[0-9a-f-]{36}$ ]] || { echo "FAIL setup: business $1 ($b)"; ZCLAIM_STATUS=1; exit 1; }
  if [ -n "$3" ]; then
    q "insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, setup_fee_cents, minutes, texts, emails, team_seats, phone_numbers, locations, languages, idempotency_key, values_hash, catalog_version)
       values ('$b', 1, '$3', 'monthly', 23900, 0, 300, 500, 1000, 3, 1, 1, array['en'], 'automation-plan-test-$n', 'x', 'v11')" > /dev/null || { echo "FAIL setup: plan $1"; ZCLAIM_STATUS=1; exit 1; }
  fi
  echo "$b"
}
CORE=$(biz "Example Core Salon" beauty-salon core) || exit 1
NOVA=$(biz "Example Nova Salon" beauty-salon nova) || exit 1
ADDON=$(biz "Example Core Salon With Pack" beauty-salon core) || exit 1
NOPLAN=$(biz "Example Unplanned Salon" beauty-salon "") || exit 1
HVAC=$(biz "Example Core Heating" hvac core) || exit 1
# the salon's industry seed rows the isolated copy doesn't carry (production has them: industry_crm_presets, presets)
q "insert into public.industry_crm_presets (key, match, config) values ('beauty_salon', array['beautysalon'], '{}') on conflict do nothing;
   insert into public.industry_automation_presets (industry_key, name, description, trigger_type, trigger_config)
   select 'beauty_salon', 'Long gap check in', 'Check in with customers who have not visited for four months.', 'service_due', '{}'
    where not exists (select 1 from public.industry_automation_presets where industry_key = 'beauty_salon' and name = 'Long gap check in')" > /dev/null \
  || { echo "FAIL setup: industry seed"; ZCLAIM_STATUS=1; exit 1; }
q "insert into public.business_addons (business_id, catalog_version, addon_code, quantity, status) values ('$ADDON', 'v11', 'follow_up_plus_pack', 1, 'chosen')" > /dev/null || { echo "FAIL setup: add-on"; ZCLAIM_STATUS=1; exit 1; }
# an automation switched on before the rule (a Core business with a Follow-up Plus automation already on)
OLD=$(q "insert into public.automations (business_id, name, trigger_type, status, trigger_config, actions, conditions) values ('$CORE', 'Rebooking reminder', 'service_due', 'active', '{}', '[]', '{}') returning id" | head -1)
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
  chk "$1: applying the industry automations on Core works" "$(run "select public.zella_apply_industry_automations('$CORE')")" "written"
  clear
}

before=$(defs)
echo "-- before the file (each of these must FAIL)"
out=$(refusals before); echo "$out" | sed 's/^/   /'
nb=$(echo "$out" | grep -c '^PASS' || true)
if [ "$nb" = "0" ]; then ok "every refusal check fails before the file"; else bad "$nb refusal checks passed before the file"; fi
keeps before
"${P[@]}" -f "$FILE" > /dev/null 2>&1 && ok "applies" || bad "applies: $("${P[@]}" -f "$FILE" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$FILE" > /dev/null 2>&1 && ok "applies twice" || bad "applies twice"
echo "-- after the file"
refusals after
keeps after
run "select public.zella_apply_industry_automations('$CORE')" > /dev/null
chk "after: the industry defaults add a pack's automation switched off on Core" "$(q "select status from public.automations where business_id = '$CORE' and name = 'Long gap check in' limit 1")" "disabled"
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
chk "the rollback refuses a missing plan trigger (ROLLBACK_DRIFT)" "$("${P[@]}" -f "$RB" 2>&1 | grep -o "ERROR: *ROLLBACK_DRIFT" | head -1 | sed "s/ERROR: *//")" "ROLLBACK_DRIFT"
q "create trigger zella_automation_plan_trg before insert on public.automations for each row execute function public.zella_automation_plan_guard()" > /dev/null
chk "the rollback refuses a changed plan trigger (ROLLBACK_DRIFT)" "$("${P[@]}" -f "$RB" 2>&1 | grep -o "ERROR: *ROLLBACK_DRIFT" | head -1 | sed "s/ERROR: *//")" "ROLLBACK_DRIFT"
chk "the refused rollbacks changed nothing" "$(q "select count(*) from pg_proc where proname in ('zella_automation_pack', 'zella_plan_includes_pack', 'zella_automation_plan_guard', 'zella_setup_automation_plan')")" "4"
"${P[@]}" -f "$FILE" > /dev/null 2>&1 && ok "applying again restores the trigger" || bad "applying again restores the trigger"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback runs" || bad "rollback runs: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback runs twice" || bad "rollback runs twice"
chk "rollback restores every replaced function exactly" "$(defs)" "$before"
chk "rollback drops the trigger and the new functions" "$(q "select count(*) from pg_trigger where tgname = 'zella_automation_plan_trg'")$(q "select count(*) from pg_proc where proname in ('zella_automation_pack', 'zella_plan_includes_pack', 'zella_automation_plan_guard', 'zella_setup_automation_plan')")" "00"
echo "automation_plan_rules: $fails failed"
[ "$fails" = 0 ] || ZCLAIM_STATUS=1
exit $ZCLAIM_STATUS
