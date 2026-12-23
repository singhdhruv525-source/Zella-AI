#!/usr/bin/env bash
# sql/zella_setup_parts.sql (Create Business step 3 in parts, D-302; owner, 14 Dec 2026: "Divide step three in parts ...
# Like 4") on an ISOLATED copy of production's structure (never production; QA-1). Test data only (SEC-4).
# Checks:
#   - before the file, saving the Phone number part alone marks nothing, and Connections has no mark of its own (these
#     must fail);
#   - after it, the Phone number part marks "integrations" and Connections marks "connections"; Connections needs its
#     spam settings; an unknown part is refused; the Phone number part needs the yes or no on texting (texts_customers),
#     and a save without it (Connections, or an older screen) keeps the saved answer; a save with no part works as before;
#   - the file needs sql/zella_phone_save_rules.sql (VERSION_MISMATCH without it); applies twice; the rollback restores
#     the save exactly and runs twice.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
ZSFX="$$_$RANDOM"; DB=${DB:-zstp_$ZSFX}
. "$REPO/tests/lib/own_state.sh" zella_setup_parts zella_phone_save_rules   # applied (sql/MANIFEST): the state before it, then production now
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zstp_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
zclaim_build ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build"; ZCLAIM_STATUS=1; exit 1; }
PRE="$REPO/sql/zella_phone_save_rules.sql"; FILE="$REPO/sql/zella_setup_parts.sql"; RB="$REPO/sql/rollback/zella_setup_parts_rollback.sql"
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
chk() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (got '$2', want '$3')"; fi; }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1" 2>&1; }
srv() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', '{\"role\":\"service_role\"}', true); set local role service_role; $1; commit;" 2>&1 \
  | grep -v '^{"role"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | head -1; }
save_def() { q "select md5(pg_get_functiondef('public.zella_setup_save_integrations(uuid, uuid, jsonb, jsonb)'::regprocedure))"; }

if ! zown_now; then
chk "the file refuses to apply before the phone rules" "$("${P[@]}" -f "$FILE" 2>&1 | grep -c 'VERSION_MISMATCH')" "1"
"${P[@]}" -f "$PRE" > /dev/null 2>&1 || { echo "FAIL the phone rules apply"; ZCLAIM_STATUS=1; exit 1; }
fi

U=e9700000-0000-4000-8000-00000000000
q "insert into auth.users (id, email, invited_at) values ('${U}1', 'ops@setupparts.test', now());
   insert into public.platform_admins (user_id, role) values ('${U}1', 'zella_owner') on conflict do nothing;
   insert into public.profiles (id) values ('${U}1') on conflict do nothing" > /dev/null || { echo "FAIL users"; ZCLAIM_STATUS=1; exit 1; }
CTX="'{\"ip\":\"203.0.113.7\",\"user_agent\":\"setup-parts-test\"}'::jsonb"
A=$(q "insert into public.businesses (name, industry_id, onboarding_status, timezone, setup_data) values ('Example Parts Plumbing', (select id from public.industries where slug = 'plumbing'), 'owner_setup', 'America/Chicago', '{}'::jsonb) returning id" | head -1)
[[ "$A" =~ ^[0-9a-f-]{36}$ ]] || { echo "FAIL setup: business ($A)"; ZCLAIM_STATUS=1; exit 1; }
# CHN: the choices without the answer to "Will this business text its customers?"; CH: with it (the screen always sends it)
CHN='"choices":{"phone":{"mode":"new_number","area_code":"512","forward_from":"","forward_when":""},"transfer_number":"","fallback_number":"+12125550150","calendar":"google","email":"none","lead_sources":{"meta":false,"website":true,"google":false}}'
CH="${CHN/\"lead_sources\"/\"texts_customers\":true,\"lead_sources\"}"
SPAM='"spam":{"enabled":true,"call_screening":"flag","ai_spam_handling":"end_politely","repeat_call_limit":6,"repeat_window_minutes":60,"sms_monitoring":true,"sms_flood_limit":10,"email_monitoring":true,"email_flood_limit":10,"booking_protection":true,"booking_daily_limit":3,"auto_restrict":true,"notify_high_risk":true}'
save() { srv "select public.zella_setup_save_integrations('${U}1', '$A', '{$1}'::jsonb, $CTX) ->> 'businessId'"; }
marks() { q "select coalesce(string_agg(k, ',' order by k), '') from public.businesses b, jsonb_object_keys(coalesce(b.setup_data -> 'saved_steps', '{}'::jsonb)) k where b.id = '$A' and k in ('integrations', 'connections')"; }
tc() { q "select coalesce(setup_data #>> '{integrations,texts_customers}', 'none') from public.businesses where id = '$A'"; }
reset() { q "update public.businesses set setup_data = '{}' where id = '$A'" > /dev/null; }

parts() {   # each must FAIL before the file and PASS after it
  reset; save "\"part\":\"phone\",$CH" > /dev/null
  chk "$1: the Phone number part alone marks it saved" "$(marks)" "integrations"
  reset; save "\"part\":\"connections\",$CH,$SPAM" > /dev/null
  chk "$1: Connections marks its own part saved, not the Phone number" "$(marks)" "connections"
  chk "$1: Connections needs its spam settings" "$(save "\"part\":\"connections\",$CH")" "INVALID_INPUT"
  chk "$1: an unknown part is refused" "$(save "\"part\":\"texting\",$CH")" "INVALID_INPUT"
  chk "$1: whether it texts customers is a yes or no" "$(save "\"part\":\"phone\",${CHN/\"lead_sources\"/\"texts_customers\":\"maybe\",\"lead_sources\"}")" "INVALID_INPUT"
  chk "$1: the Phone number part needs the yes or no on texting" "$(save "\"part\":\"phone\",$CHN")" "INVALID_INPUT"
  reset; save "\"part\":\"phone\",${CHN/\"lead_sources\"/\"texts_customers\":false,\"lead_sources\"}" > /dev/null
  save "\"part\":\"connections\",$CHN,$SPAM" > /dev/null
  chk "$1: Connections without the answer keeps a saved No" "$(tc)" "false"
  save "$CHN,$SPAM" > /dev/null
  chk "$1: an older screen's save keeps a saved No" "$(tc)" "false"
}

if ! zown_now; then
before_def=$(save_def)
echo "-- before the file (each of these must FAIL)"
out=$(parts before); echo "$out" | sed 's/^/   /'
nb=$(echo "$out" | grep -c '^PASS' || true)
if [ "$nb" = "0" ]; then ok "every part check fails before the file"; else bad "$nb part checks passed before the file"; fi

"${P[@]}" -f "$FILE" > /dev/null 2>&1 && ok "applies" || bad "applies"
"${P[@]}" -f "$FILE" > /dev/null 2>&1 && ok "applies twice" || bad "applies twice"
fi
echo "-- after the file"
parts after
reset; save "$CHN,$SPAM" > /dev/null
chk "a save with no part (an older screen) marks the Phone number saved with its spam, as before" "$(marks)" "integrations"
reset; save "\"part\":\"phone\",${CHN/\"lead_sources\"/\"texts_customers\":false,\"lead_sources\"}" > /dev/null
chk "the answer No is saved with the phone choices" "$(q "select setup_data #>> '{integrations,texts_customers}' from public.businesses where id = '$A'")" "false"
# a stale save of one part (another admin's open tab) never overwrites the other part's newer settings (CodeAnt 4922148316)
ip() { q "select setup_data #>> '{integrations,$1}' from public.businesses where id = '$A'"; }
reset; [ "$(save "\"part\":\"phone\",${CH/+12125550150/+12125550177}")" = "$A" ] || bad "the first Phone number save (setup)"
[ "$(save "\"part\":\"connections\",${CH/\"calendar\":\"google\"/\"calendar\":\"outlook\"},$SPAM")" = "$A" ] || bad "the Connections save (setup)"
chk "a Connections save with stale phone choices keeps the saved fallback number" "$(ip fallback_number)" "+12125550177"
chk "and saves its own calendar" "$(ip calendar)" "outlook"
[ "$(save "\"part\":\"phone\",${CH/\"area_code\":\"512\"/\"area_code\":\"737\"}")" = "$A" ] || bad "the Phone number save (setup)"
chk "a Phone number save with stale connections keeps the saved calendar" "$(ip calendar)" "outlook"
chk "and saves its own choices" "$(ip phone,area_code) $(ip fallback_number)" "737 +12125550150"
reset; chk "the phone rules still apply to either part" "$(save "\"part\":\"phone\",${CH/+12125550150/+442071234567}")" "FALLBACK_NOT_US"

# the archive gone while the file's zella_setup_save_integrations is still in place: the rollback refuses, never looks done
. "$REPO/tests/lib/rollback_archive_missing.sh"
if ! zown_now; then
rollback_archive_missing_checks "$RB" zella_setup_parts 'public.zella_setup_save_integrations(uuid, uuid, jsonb, jsonb)'
rollback_archive_changed_check "$RB" zella_setup_parts 'public.zella_setup_save_integrations(uuid, uuid, jsonb, jsonb)'
rollback_drift_without_archive_check "$RB" zella_setup_parts 'public.zella_setup_save_integrations(uuid, uuid, jsonb, jsonb)'
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback runs" || bad "rollback runs"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback runs twice" || bad "rollback runs twice"
chk "rollback restores the save exactly" "$(save_def)" "$before_def"
fi

echo "setup_parts: $fails failed"
[ "$fails" = 0 ] || ZCLAIM_STATUS=1
exit $ZCLAIM_STATUS
