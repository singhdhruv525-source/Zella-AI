#!/usr/bin/env bash
# sql/zella_phone_save_rules.sql (Create Business step 3, D-300) on an ISOLATED copy of production's structure (never
# production; QA-1). Test data only (SEC-4). Nothing is called, no number is ordered and no switch is touched.
# Checks:
#   - before the file, step 3 saves a phone choice the screen never offers, a bad area code, forwarding with no or a
#     foreign number, a foreign fallback or transfer number, a fallback that is the forwarded line, an unknown calendar
#     (these checks must fail);
#   - after it, each is refused with a stable code (DB-12) and nothing is saved;
#   - the choices the screen sends save as before, for a new number and for call forwarding;
#   - applies twice; the rollback restores the save exactly and runs twice.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
ZSFX="$$_$RANDOM"; DB=${DB:-zpsr_$ZSFX}
. "$REPO/tests/lib/own_state.sh" zella_phone_save_rules   # applied (sql/MANIFEST): the state before it, then production now
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zpsr_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
zclaim_build ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build"; ZCLAIM_STATUS=1; exit 1; }
FILE="$REPO/sql/zella_phone_save_rules.sql"; RB="$REPO/sql/rollback/zella_phone_save_rules_rollback.sql"
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
chk() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (got '$2', want '$3')"; fi; }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1" 2>&1; }
srv() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', '{\"role\":\"service_role\"}', true); set local role service_role; $1; commit;" 2>&1 \
  | grep -v '^{"role"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | head -1; }
save_def() { q "select md5(pg_get_functiondef('public.zella_setup_save_integrations(uuid, uuid, jsonb, jsonb)'::regprocedure))"; }

U=e9500000-0000-4000-8000-00000000000
q "insert into auth.users (id, email, invited_at) values ('${U}1', 'ops@phonerules.test', now());
   insert into public.platform_admins (user_id, role) values ('${U}1', 'zella_owner') on conflict do nothing;
   insert into public.profiles (id) values ('${U}1') on conflict do nothing" > /dev/null || { echo "FAIL users"; ZCLAIM_STATUS=1; exit 1; }
CTX="'{\"ip\":\"203.0.113.7\",\"user_agent\":\"phone-rules-test\"}'::jsonb"
A=$(q "insert into public.businesses (name, industry_id, onboarding_status, timezone, setup_data) values ('Example Phone Rules Plumbing', (select id from public.industries where slug = 'plumbing'), 'owner_setup', 'America/Chicago', '{}'::jsonb) returning id" | head -1)
[[ "$A" =~ ^[0-9a-f-]{36}$ ]] || { echo "FAIL setup: business ($A)"; ZCLAIM_STATUS=1; exit 1; }
# choices <mode> <area> <forward_from> <forward_when> <transfer> <fallback> <calendar>: as the edge function sends them
choices() { echo "'{\"choices\":{\"phone\":{\"mode\":\"$1\",\"area_code\":\"$2\",\"forward_from\":\"$3\",\"forward_when\":\"$4\"},\"transfer_number\":\"$5\",\"fallback_number\":\"$6\",\"calendar\":\"$7\",\"email\":\"none\",\"lead_sources\":{\"meta\":false,\"website\":true,\"google\":false}}}'::jsonb"; }
save() { srv "select public.zella_setup_save_integrations('${U}1', '$A', $(choices "$@"), $CTX) ->> 'businessId'"; }
saved() { q "select coalesce(setup_data #>> '{integrations,phone,mode}', '') from public.businesses where id = '$A'"; }
GOOD=+15555550150; FWD=+15555550160

refusals() {   # each must FAIL before the file and PASS after it
  chk "$1: a phone choice the screen never offers is refused" "$(save port 512 '' '' '' $GOOD none)" "PHONE_CHOICE_INVALID"
  chk "$1: an area code that isn't 3 digits is refused" "$(save new_number 12 '' '' '' $GOOD none)" "AREA_CODE_INVALID"
  chk "$1: call forwarding with no business number is refused" "$(save call_forwarding '' '' always '' $GOOD none)" "FORWARD_NUMBER_REQUIRED"
  chk "$1: call forwarding from a number outside the US is refused" "$(save call_forwarding '' +442071234567 always '' $GOOD none)" "FORWARD_NUMBER_NOT_US"
  chk "$1: a forwarding rule the screen never offers is refused" "$(save call_forwarding '' $FWD sometimes '' $GOOD none)" "PHONE_CHOICE_INVALID"
  chk "$1: a fallback number outside the US is refused" "$(save new_number 512 '' '' '' +442071234567 none)" "FALLBACK_NOT_US"
  chk "$1: a fallback that is the forwarded line is refused (calls would loop)" "$(save call_forwarding '' $FWD always '' $FWD none)" "FALLBACK_SAME_LINE"
  chk "$1: a transfer number outside the US is refused" "$(save new_number 512 '' '' +33142000000 $GOOD none)" "TRANSFER_NOT_US"
  # the one US number rule (zella_us_destination_problem): +1 isn't always the US (parent, ARC-7)
  chk "$1: call forwarding from a Canadian +1 number is refused" "$(save call_forwarding '' +14165550100 always '' $GOOD none)" "FORWARD_NUMBER_NOT_US"
  chk "$1: a premium 900 fallback number is refused" "$(save new_number 512 '' '' '' +19005550100 none)" "FALLBACK_NOT_US"
  chk "$1: a Canadian +1 transfer number is refused" "$(save new_number 512 '' '' +14165550100 $GOOD none)" "TRANSFER_NOT_US"
  chk "$1: a calendar the screen never offers is refused" "$(save new_number 512 '' '' '' $GOOD yahoo)" "INVALID_INPUT"
  chk "$1: nothing was saved by the refused saves" "$(saved)" ""
  q "update public.businesses set setup_data = '{}' where id = '$A'" > /dev/null
}
keeps() {   # must PASS before and after
  chk "$1: a new number with a fallback saves" "$(save new_number 512 '' '' '' $GOOD google)" "$A"
  chk "$1: call forwarding with its number, a transfer number and a fallback saves" "$(save call_forwarding '' $FWD busy_or_no_answer +15555550170 $GOOD none)" "$A"
  chk "$1: no fallback yet saves (it is required to finish, not to save)" "$(save new_number '' '' '' '' '' none)" "$A"
  q "update public.businesses set setup_data = '{}' where id = '$A'" > /dev/null
}

before_def=$(save_def)
if ! zown_now; then
echo "-- before the file (each of these must FAIL)"
out=$(refusals before); echo "$out" | sed 's/^/   /'
nb=$(echo "$out" | grep -c '^PASS' || true)
if [ "$nb" = "0" ]; then ok "every refusal check fails before the file"; else bad "$nb refusal checks passed before the file"; fi
keeps before

"${P[@]}" -f "$FILE" > /dev/null 2>&1 && ok "applies" || bad "applies"
"${P[@]}" -f "$FILE" > /dev/null 2>&1 && ok "applies twice" || bad "applies twice"
fi
echo "-- after the file"
refusals after
keeps after

# CodeAnt on #834: the deploy steps' read only count (step 1) finds every saved choice a rule would refuse; the query is
# read from the deploy steps themselves, so the two can't drift apart
PRE=$(grep -o '`select count(\*) from public.businesses b cross join lateral.*;`' "$REPO/docs/admin/deploy-steps/202612142000-phone-save-rules.md" | tr -d '`')
[ -n "$PRE" ] || bad "the deploy steps have the read only count"
seed() { q "insert into public.businesses (name, industry_id, onboarding_status, timezone, setup_data) values ('Example Seed $1 Plumbing', (select id from public.industries where slug = 'plumbing'), 'owner_setup', 'America/Chicago', jsonb_build_object('integrations', '$2'::jsonb))" > /dev/null || bad "seed $1"; }
n0=$(q "$PRE")
OKI='{"phone":{"mode":"new_number","area_code":"415"},"transfer_number":"","fallback_number":"+15555550150","calendar":"none","email":"none","lead_sources":{"meta":false}}'
seed good "$OKI"
seed mode "$(echo "$OKI" | sed 's/"new_number"/"port_in"/')"
seed area "$(echo "$OKI" | sed 's/"415"/"015"/')"
seed fwdnone '{"phone":{"mode":"call_forwarding","area_code":"","forward_from":"","forward_when":"always"},"calendar":"none","email":"none","lead_sources":{}}'
seed fwdforeign '{"phone":{"mode":"call_forwarding","area_code":"","forward_from":"+442071234567","forward_when":"always"},"calendar":"none","email":"none","lead_sources":{}}'
seed fwdwhen '{"phone":{"mode":"call_forwarding","area_code":"","forward_from":"+15555550160","forward_when":"sometimes"},"calendar":"none","email":"none","lead_sources":{}}'
seed newfwd '{"phone":{"mode":"new_number","area_code":"","forward_from":"+15555550160"},"calendar":"none","email":"none","lead_sources":{}}'
seed fallback "$(echo "$OKI" | sed 's/"+15555550150"/"+442071234567"/')"
seed sameline '{"phone":{"mode":"call_forwarding","area_code":"","forward_from":"+15555550160","forward_when":"always"},"fallback_number":"+15555550160","calendar":"none","email":"none","lead_sources":{}}'
seed transfer "$(echo "$OKI" | sed 's/"transfer_number":""/"transfer_number":"+33142000000"/')"
seed calendar "$(echo "$OKI" | sed 's/"calendar":"none"/"calendar":"icloud"/')"
seed email "$(echo "$OKI" | sed 's/"email":"none"/"email":"yahoo"/')"
seed leadkey "$(echo "$OKI" | sed 's/"meta":false/"tiktok":true/')"
seed canada "$(echo "$OKI" | sed 's/"+15555550150"/"+14165550100"/')"
seed leadtype "$(echo "$OKI" | sed 's/"meta":false/"meta":"yes"/')"
chk "the read only count finds each kind of saved choice a rule refuses, and not a good one" "$(( $(q "$PRE") - n0 ))" "14"
q "delete from public.businesses where name like 'Example Seed %'" > /dev/null
# the archive gone while the file's zella_setup_save_integrations is still in place: the rollback refuses, never looks done
. "$REPO/tests/lib/rollback_archive_missing.sh"
if ! zown_now; then
rollback_archive_missing_checks "$RB" zella_phone_save_rules 'public.zella_setup_save_integrations(uuid, uuid, jsonb, jsonb)'
rollback_archive_changed_check "$RB" zella_phone_save_rules 'public.zella_setup_save_integrations(uuid, uuid, jsonb, jsonb)'
rollback_drift_without_archive_check "$RB" zella_phone_save_rules 'public.zella_setup_save_integrations(uuid, uuid, jsonb, jsonb)'
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback runs" || bad "rollback runs"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback runs twice" || bad "rollback runs twice"
chk "rollback restores the save exactly" "$(save_def)" "$before_def"
fi

echo "phone_save_rules: $fails failed"
[ "$fails" = 0 ] || ZCLAIM_STATUS=1
exit $ZCLAIM_STATUS
