#!/usr/bin/env bash
# sql/zella_texting_details.sql (Create Business step 3, Texting registration; D-303) on an ISOLATED copy of production's
# structure (never production; QA-1). Test data only (SEC-4). Nothing is sent to Telnyx or anyone; no switch is touched.
# Checks:
#   - the details table is private: row security on, nothing granted to signed in people or the public (TEN-2, SEC-8);
#   - the save refuses a business type or text the screen never offers, a bad tax ID, offers and promotions (off at
#     launch), and a sample text without the business's name or STOP; nothing is saved on a refusal;
#   - asking to submit needs every detail; then the details are locked until a decision;
#   - a second Zella Voice owner decides, never the one who asked; a decline needs a reason; another business is untouched;
#   - every change leaves an audit row that never holds the tax ID (DB-13, PRV-2);
#   - applies twice; the rollback drops what it added (refusing while details are kept) and runs twice.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
ZSFX="$$_$RANDOM"; DB=${DB:-ztxd_$ZSFX}
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-ztxd_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
zclaim_build > /dev/null || { echo "FAIL build"; ZCLAIM_STATUS=1; exit 1; }
FILE="$REPO/sql/zella_texting_details.sql"; RB="$REPO/sql/rollback/zella_texting_details_rollback.sql"
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
chk() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (got '$2', want '$3')"; fi; }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1" 2>&1; }
srv() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', '{\"role\":\"service_role\"}', true); set local role service_role; $1; commit;" 2>&1 \
  | grep -v '^{"role"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | head -1; }
U=e9800000-0000-4000-8000-00000000000
as() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '${U}$1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
  set local role authenticated; $2; commit;" 2>&1 | grep -v '^{"sub"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | head -1; }

q "insert into auth.users (id, email, invited_at) values ('${U}1', 'asker@texting.test', now()), ('${U}2', 'approver@texting.test', now()), ('${U}3', 'viewer@texting.test', now());
   insert into public.platform_admins (user_id, role) values ('${U}1', 'zella_owner'), ('${U}2', 'zella_owner'), ('${U}3', 'read_only_admin') on conflict do nothing;
   insert into public.profiles (id) values ('${U}1'), ('${U}2') on conflict do nothing" > /dev/null || { echo "FAIL users"; ZCLAIM_STATUS=1; exit 1; }
CTX="'{\"ip\":\"203.0.113.7\",\"user_agent\":\"texting-details-test\"}'::jsonb"
mk() { q "insert into public.businesses (name, legal_name, industry_id, onboarding_status, timezone, address_line_1, city, state, postal_code, setup_data)
  values ('$1', '$1 LLC', (select id from public.industries where slug = 'plumbing'), 'owner_setup', 'America/Chicago', '100 Example Street', 'Brooklyn', 'NY', '11201', '{}'::jsonb) returning id" | head -1; }
A=$(mk "Example Texting Plumbing"); B=$(mk "Example Other Plumbing")
[[ "$A" =~ ^[0-9a-f-]{36}$ && "$B" =~ ^[0-9a-f-]{36}$ ]] || { echo "FAIL setup ($A $B)"; ZCLAIM_STATUS=1; exit 1; }
SAMPLE="Example Texting Plumbing: your appointment is tomorrow at 9 AM. Reply C to confirm or STOP to opt out."
OPTIN="Customers call or text Example Texting Plumbing, or book online and tick the text box."
# input <type> <tax id> <use cases json> <sample> <ask true|false>
# (a tax ID typed here is confirmed as the business's EIN, ein_confirmed, as the screen's tick sends it: D-304)
input() { echo "'{\"business_type\":\"$1\",\"tax_id\":\"$2\",\"ein_confirmed\":true,\"use_cases\":$3,\"opt_in\":\"$OPTIN\",\"sample_text\":\"$4\",\"ask_to_submit\":$5}'::jsonb"; }
save() { local b=$1; shift; srv "select public.zella_setup_save_texting('${U}1', '$b', $(input "$@"), $CTX) ->> 'requestStatus'"; }
st() { q "select coalesce((select request_status from public.texting_registration_details where business_id = '$1'), 'none')"; }
decide() { as "$1" "select public.zella_admin_texting_request_decide('$2', $3, '$4') ->> 'requestStatus'"; }

[ -f "$FILE" ] && [ -f "$RB" ] && ok "the file and its rollback exist" || bad "the file and its rollback exist"
"${P[@]}" -f "$FILE" > /dev/null 2>&1 && ok "applies" || bad "applies"
"${P[@]}" -f "$FILE" > /dev/null 2>&1 && ok "applies twice" || bad "applies twice"

chk "the details table has row security on" "$(q "select relrowsecurity from pg_class where oid = to_regclass('public.texting_registration_details')")" "t"
chk "signed in people can't read it" "$(q "select has_table_privilege('authenticated', 'public.texting_registration_details', 'select')")" "f"
chk "the public can't read it" "$(q "select has_table_privilege('anon', 'public.texting_registration_details', 'select')")" "f"
chk "signed in people can't run the save" "$(q "select has_function_privilege('authenticated', 'public.zella_setup_save_texting(uuid, uuid, jsonb, jsonb)', 'execute')")" "f"

chk "a business type the screen never offers is refused" "$(save "$A" partnershipish 12-3456789 '["appointments"]' "$SAMPLE" false)" "TEXTING_DETAILS_INVALID"
chk "a tax ID that isn't 9 digits is refused" "$(save "$A" llc 12-345 '["appointments"]' "$SAMPLE" false)" "TAX_ID_INVALID"
chk "offers and promotions are refused at launch" "$(save "$A" llc 12-3456789 '["appointments","marketing"]' "$SAMPLE" false)" "MARKETING_NOT_AVAILABLE"
chk "a kind of text the screen never offers is refused" "$(save "$A" llc 12-3456789 '["surveys"]' "$SAMPLE" false)" "TEXTING_DETAILS_INVALID"
chk "a sample text without STOP is refused" "$(save "$A" llc 12-3456789 '["appointments"]' "Example Texting Plumbing: see you tomorrow." false)" "SAMPLE_TEXT_INVALID"
chk "a sample text without the business's name is refused" "$(save "$A" llc 12-3456789 '["appointments"]' "See you tomorrow. Reply STOP to opt out." false)" "SAMPLE_TEXT_INVALID"
chk "nothing was saved by the refused saves" "$(st "$A")" "none"
chk "a draft saves with gaps" "$(save "$A" llc '' '["appointments"]' '' false)" "draft"
chk "asking to submit with gaps is refused" "$(save "$A" llc '' '["appointments"]' "$SAMPLE" true)" "TEXTING_DETAILS_INCOMPLETE"
chk "a tax ID typed as 9 digits is kept as NN-NNNNNNN" "$(save "$A" llc 123456789 '["appointments","replies"]' "$SAMPLE" false) $(q "select tax_id from public.texting_registration_details where business_id = '$A'")" "draft 12-3456789"
# the saved tax ID is kept in the same locked save (no read and send back by the edge, so no replace can be undone):
# no tax_id key, or keep_tax_id true, keeps it; an explicit empty tax_id clears it
raw() { srv "select public.zella_setup_save_texting('${U}1', '$1', '$2'::jsonb, $CTX) ->> 'requestStatus'"; }
taxa() { q "select coalesce(tax_id, 'none') from public.texting_registration_details where business_id = '$A'"; }
chk "a save without a tax_id keeps the saved one" "$(raw "$A" '{"business_type":"llc","use_cases":["appointments"]}') $(taxa)" "draft 12-3456789"
chk "keep_tax_id keeps the saved one whatever tax_id says" "$(raw "$A" '{"business_type":"llc","tax_id":"","keep_tax_id":true,"use_cases":["appointments"]}') $(taxa)" "draft 12-3456789"
chk "keep_tax_id must be a yes or no" "$(raw "$A" '{"business_type":"llc","keep_tax_id":"yes","use_cases":["appointments"]}')" "INVALID_INPUT"
chk "an empty tax_id still clears it" "$(raw "$A" '{"business_type":"llc","tax_id":"","use_cases":["appointments"]}') $(taxa)" "draft none"
chk "a kept tax ID counts when asking to submit" "$(save "$A" llc 123456789 '["appointments","replies"]' "$SAMPLE" false) $(raw "$A" "{\"business_type\":\"llc\",\"keep_tax_id\":true,\"use_cases\":[\"appointments\"],\"opt_in\":\"$OPTIN\",\"sample_text\":\"$SAMPLE\",\"ask_to_submit\":true}") $(taxa)" "draft waiting_approval 12-3456789"
q "update public.texting_registration_details set request_status = 'draft', requested_by = null, requested_at = null where business_id = '$A'" > /dev/null
# owner, 15 Dec 2026 (D-304): a new tax ID is an EIN the IRS could have issued (its first two digits in
# irs_ein_prefixes) and is confirmed as the business's own; a kept one keeps its confirmation; a sole proprietor gives none
chk "the EIN prefixes are the IRS's list (83 of them)" "$(q "select count(*) || ':' || min(prefix) || ':' || max(prefix) from public.irs_ein_prefixes")" "83:01:99"
chk "nobody signed in can read the prefixes" "$(q "select relrowsecurity::text || has_table_privilege('authenticated', 'public.irs_ein_prefixes', 'select')::text || has_table_privilege('anon', 'public.irs_ein_prefixes', 'select')::text from pg_class where oid = to_regclass('public.irs_ein_prefixes')")" "truefalsefalse"
chk "a tax ID with a prefix the IRS never issues is refused" "$(raw "$A" '{"business_type":"llc","tax_id":"07-1234567","ein_confirmed":true,"keep_tax_id":false,"use_cases":["appointments"]}')" "TAX_ID_INVALID"
chk "a new tax ID needs the confirmation" "$(raw "$A" '{"business_type":"llc","tax_id":"98-7654321","keep_tax_id":false,"use_cases":["appointments"]}')" "TAX_ID_CONFIRMATION_REQUIRED"
chk "only a JSON true confirms it" "$(raw "$A" '{"business_type":"llc","tax_id":"98-7654321","ein_confirmed":"true","keep_tax_id":false,"use_cases":["appointments"]}')" "TAX_ID_CONFIRMATION_REQUIRED"
chk "nothing was saved by those" "$(taxa)" "12-3456789"
conf() { q "select coalesce(ein_confirmed_by::text, 'none') || ':' || (ein_confirmed_at is not null)::text from public.texting_registration_details where business_id = '$A'"; }
chk "a confirmed tax ID is saved with who confirmed it and when" "$(raw "$A" '{"business_type":"llc","tax_id":"98-7654321","ein_confirmed":true,"keep_tax_id":false,"use_cases":["appointments"]}') $(taxa) $(conf)" "draft 98-7654321 ${U}1:true"
at1=$(q "select ein_confirmed_at from public.texting_registration_details where business_id = '$A'")
chk "a kept tax ID keeps its confirmation" "$(raw "$A" '{"business_type":"llc","keep_tax_id":true,"use_cases":["appointments"]}') $(taxa) $(q "select ein_confirmed_at from public.texting_registration_details where business_id = '$A'")" "draft 98-7654321 $at1"
chk "a sole proprietor's tax ID is refused" "$(raw "$A" '{"business_type":"sole_proprietor","tax_id":"98-7654321","ein_confirmed":true,"keep_tax_id":false,"use_cases":["appointments"]}')" "TAX_ID_NOT_FOR_SOLE_PROPRIETOR"
chk "and so is keeping one for a sole proprietor" "$(raw "$A" '{"business_type":"sole_proprietor","keep_tax_id":true,"use_cases":["appointments"]}')" "TAX_ID_NOT_FOR_SOLE_PROPRIETOR"
chk "a sole proprietor's save without a tax ID clears the saved one and its confirmation" "$(raw "$A" '{"business_type":"sole_proprietor","keep_tax_id":false,"use_cases":["appointments"]}') $(taxa) $(conf)" "draft none none:false"
q "update public.texting_registration_details set business_type = 'llc' where business_id = '$A'" > /dev/null
chk "a tax ID typed again is saved and confirmed again" "$(save "$A" llc 123456789 '["appointments","replies"]' "$SAMPLE" false) $(taxa)" "draft 12-3456789"
chk "a sole proprietor can ask without a tax ID" "$(save "$B" sole_proprietor '' '["missed_calls"]' "${SAMPLE/Example Texting Plumbing/Example Other Plumbing}" true)" "waiting_approval"
q "update public.businesses set setup_data = jsonb_set(setup_data, '{integrations}', '{\"texts_customers\":false}') where id = '$A'" > /dev/null
chk "a business that won't text customers can't ask to submit" "$(save "$A" llc 12-3456789 '["appointments","replies"]' "$SAMPLE" true)" "TEXTING_NOT_CHOSEN"
q "update public.businesses set setup_data = jsonb_set(setup_data, '{integrations}', '{\"texts_customers\":true}') where id = '$A'" > /dev/null
chk "complete details can be asked to submit" "$(save "$A" llc 12-3456789 '["appointments","replies"]' "$SAMPLE" true)" "waiting_approval"
chk "while asked, the details are locked" "$(save "$A" corporation 12-3456789 '["appointments"]' "$SAMPLE" false)" "TEXTING_REQUEST_OPEN"
chk "the one who asked can't approve it" "$(decide 1 "$A" true '')" "SECOND_PERSON_REQUIRED"
chk "an admin who may not approve can't" "$(decide 3 "$A" true '')" "NOT_ALLOWED"
chk "a decline needs a reason" "$(decide 2 "$A" false '')" "REASON_REQUIRED"
chk "a second Zella Voice owner approves" "$(decide 2 "$A" true '')" "approved_to_submit"
chk "approving one business doesn't touch another" "$(st "$B")" "waiting_approval"
chk "nothing left to decide is refused" "$(decide 2 "$A" true '')" "NOTHING_TO_DECIDE"
chk "a declined request opens the details again" "$(decide 2 "$B" false 'The sample text needs the hours') / $(save "$B" sole_proprietor '' '["missed_calls"]' "${SAMPLE/Example Texting Plumbing/Example Other Plumbing}" false)" "declined / draft"
chk "the audit never holds the tax ID" "$(q "select count(*) from public.audit_logs where business_id in ('$A', '$B') and (coalesce(old_data::text, '') || new_data::text) like '%3456789%'")" "0"
chk "the audit names each change" "$(q "select count(*) > 3 from public.audit_logs where business_id = '$A' and action like 'texting.%'")" "t"

chk "the rollback refuses while a confirmed tax ID is kept" "$("${P[@]}" -f "$RB" 2>&1 | grep -c 'EIN_CONFIRMATION_KEPT')" "1"
q "update public.texting_registration_details set ein_confirmed_at = null, ein_confirmed_by = null" > /dev/null
chk "the rollback refuses while details are kept" "$("${P[@]}" -f "$RB" 2>&1 | grep -c 'DETAILS_KEPT')" "1"
q "delete from public.texting_registration_details" > /dev/null
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback runs" || bad "rollback runs"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback runs twice" || bad "rollback runs twice"
chk "rollback drops what it added" "$(q "select (to_regclass('public.texting_registration_details') is null) and (to_regclass('public.irs_ein_prefixes') is null) and (to_regprocedure('public.zella_setup_save_texting(uuid, uuid, jsonb, jsonb)') is null) and (to_regprocedure('public.zella_admin_texting_request_decide(uuid, boolean, text)') is null)")" "t"

echo "texting_details: $fails failed"
[ "$fails" = 0 ] || ZCLAIM_STATUS=1
exit $ZCLAIM_STATUS
