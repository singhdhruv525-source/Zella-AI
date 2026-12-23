#!/usr/bin/env bash
# sql/zella_test_line.sql (owner, 14 Dec 2026: +1 315 916 1886 is Zella Voice's own setup test line; the dashboard finds it
# in Vapi and learns the saved Telnyx key's id from it) on an ISOLATED copy of production's structure (never production;
# QA-1). Nothing is called. Checks: before, nowhere to record it; applies twice, settings empty; only the owner or the
# partner records it; a business's own number is refused; a bad number or id is refused; recorded and audited; the read
# needs businesses.view; signed in people and anonymous can't call; the rollback removes the settings it made and runs twice.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
ZSFX="$$_$RANDOM"; DB=${DB:-ztln_$ZSFX}
. "$REPO/tests/lib/own_state.sh" zella_test_line   # applied (sql/MANIFEST): the state before it, then production now
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-ztln_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
zclaim_build ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build"; ZCLAIM_STATUS=1; exit 1; }
FILE="$REPO/sql/zella_test_line.sql"; RB="$REPO/sql/rollback/zella_test_line_rollback.sql"
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "$1" 2>&1; }
srv() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "set role service_role" -c "$1" 2>&1 | head -1; }
OWNER=e9000000-0000-4000-8000-000000000001; OPS=e9000000-0000-4000-8000-000000000002; BIZ=e9000000-0000-4000-8000-0000000000b1
q "insert into auth.users (id, email, invited_at) values ('$OWNER', 'owner@line.test', now()), ('$OPS', 'ops@line.test', now());
   insert into public.platform_admins (user_id, role) values ('$OWNER', 'zella_owner'), ('$OPS', 'platform_operations') on conflict do nothing;
   insert into public.platform_role_permissions (role, permission) values ('platform_operations', 'businesses.view'), ('platform_operations', 'telephony.manage') on conflict do nothing;
   insert into public.businesses (id, name, industry_id, onboarding_status, timezone) values ('$BIZ', 'Line Test Salon', (select id from public.industries where slug = 'beauty-salon'), 'active', 'America/Chicago');
   insert into public.business_phone_numbers (business_id, e164, status) values ('$BIZ', '+15550180001', 'active')" > /dev/null 2>&1 || { echo "FAIL fixtures"; ZCLAIM_STATUS=1; exit 1; }

if ! zown_now; then
[ "$(q "select to_regprocedure('public.zella_test_line_record(uuid,text,text,text)') is null")" = t ] && ok "before: nowhere to record the test line (the gap)" || bad "before"
"${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && "${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && ok "applies, and applies again" || bad "apply $("${P[@]}" -d "$DB" -f "$FILE" 2>&1 | grep -m1 ERROR)"
fi
[ "$(q "select string_agg(key || '=' || value::text, ',' order by key) from public.platform_settings where key in ('setup_test_line', 'vapi_telnyx_credential_id')")" = 'setup_test_line=null,vapi_telnyx_credential_id=""' ] && ok "both settings start empty" || bad "settings $(q "select key, value from public.platform_settings where key in ('setup_test_line', 'vapi_telnyx_credential_id')")"
recd() { srv "select public.zella_test_line_record('$1', '$2', '$3', '$4')::text"; }
v=$(recd "$OPS" +13159161886 vapi-pn-1 cred-1); [[ "$v" == *OWNER_REQUIRED* ]] && ok "only the owner or the partner records it" || bad "ops $v"
v=$(recd "$OWNER" +15550180001 vapi-pn-1 cred-1); [[ "$v" == *NUMBER_IN_USE* ]] && ok "a business's own number is refused" || bad "in use $v"
v=$(recd "$OWNER" 3159161886 vapi-pn-1 cred-1); [[ "$v" == *INVALID_NUMBER* ]] && ok "a number not in +1... form is refused" || bad "bad number $v"
v=$(recd "$OWNER" +13159161886 "" cred-1); [[ "$v" == *INVALID_ID* ]] && ok "an empty Vapi id is refused" || bad "bad id $v"
v=$(recd "$OWNER" +13159161886 vapi-pn-1 cred-1); [[ "$v" == *'"e164": "+13159161886"'* ]] && ok "recorded" || bad "record $v"
[ "$(q "select value ->> 'vapi_phone_number_id' from public.platform_settings where key = 'setup_test_line'")|$(q "select value #>> '{}' from public.platform_settings where key = 'vapi_telnyx_credential_id'")" = "vapi-pn-1|cred-1" ] && ok "the line and the key's id are kept" || bad "kept"
[ "$(q "select count(*) from public.audit_logs where action = 'platform.test_line_recorded'")" = 1 ] && ok "audited" || bad "audit"
v=$(srv "select public.zella_test_line_get('$OPS')::text"); [[ "$v" == *'"e164": "+13159161886"'* && "$v" == *'"vapi_linked": true'* && "$v" == *'"credential_known": true'* && "$v" != *cred-1* ]] && ok "the read: the line and whether it's linked, never the ids" || bad "get $v"
for role in authenticated anon; do
  v=$("${P[@]}" -d "$DB" -c "set role $role" -c "select public.zella_test_line_get('$OWNER')" 2>&1 | tail -1)
  [[ "$v" == *"permission denied"* ]] && ok "$role can't call it" || bad "$role $v"
done
if ! zown_now; then
"${P[@]}" -d "$DB" -f "$RB" > /dev/null 2>&1 && "${P[@]}" -d "$DB" -f "$RB" > /dev/null 2>&1 \
  && [ "$(q "select count(*) from public.platform_settings where key in ('setup_test_line', 'vapi_telnyx_credential_id')")|$(q "select to_regprocedure('public.zella_test_line_record(uuid,text,text,text)') is null")" = "0|t" ] && ok "rolls back twice: functions and the settings it made gone" || bad "rollback"
"${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && ok "applies again after the rollback" || bad "reapply"
fi

echo; [ $fails = 0 ] && echo "ALL PASSED" || echo "$fails FAILED"
ZCLAIM_STATUS=$fails; exit $fails
