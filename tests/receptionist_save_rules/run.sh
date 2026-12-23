#!/usr/bin/env bash
# sql/zella_receptionist_save_rules.sql (Create Business step 4, D-301) on an ISOLATED copy of production's structure
# (never production; QA-1). Test data only (SEC-4). Nothing is called and no switch is touched.
# Checks:
#   - before the file, step 4 saves a tone, an ability or a hand over reason the screen never offers, "Reply to text
#     messages" (coming later), and an empty or very long name (these must fail); a transfer number outside the US
#     was already refused (TRANSFER_NUMBER_NOT_ALLOWED) and still is;
#   - after it, each is refused with a stable code (DB-12) and nothing is saved;
#   - the choices the screen sends save as before; "Reply to text messages" saved before is kept while it stays on;
#   - applies twice; the rollback restores the save exactly and runs twice.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
ZSFX="$$_$RANDOM"; DB=${DB:-zrsr_$ZSFX}
. "$REPO/tests/lib/own_state.sh" zella_receptionist_save_rules   # applied (sql/MANIFEST): the state before it, then production now
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zrsr_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
zclaim_build ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build"; ZCLAIM_STATUS=1; exit 1; }
FILE="$REPO/sql/zella_receptionist_save_rules.sql"; RB="$REPO/sql/rollback/zella_receptionist_save_rules_rollback.sql"
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
chk() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (got '$2', want '$3')"; fi; }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1" 2>&1; }
srv() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', '{\"role\":\"service_role\"}', true); set local role service_role; $1; commit;" 2>&1 \
  | grep -v '^{"role"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | head -1; }
save_def() { q "select md5(pg_get_functiondef('public.zella_setup_save_receptionist(uuid, uuid, jsonb, jsonb)'::regprocedure))"; }

U=e9600000-0000-4000-8000-00000000000
q "insert into auth.users (id, email, invited_at) values ('${U}1', 'ops@receptionistrules.test', now());
   insert into public.platform_admins (user_id, role) values ('${U}1', 'zella_owner') on conflict do nothing;
   insert into public.profiles (id) values ('${U}1') on conflict do nothing" > /dev/null || { echo "FAIL users"; ZCLAIM_STATUS=1; exit 1; }
CTX="'{\"ip\":\"203.0.113.7\",\"user_agent\":\"receptionist-rules-test\"}'::jsonb"
mk() { local b a; b=$(q "insert into public.businesses (name, industry_id, onboarding_status, timezone, setup_data) values ('$1', (select id from public.industries where slug = 'plumbing'), 'owner_setup', 'America/Chicago', '{}'::jsonb) returning id" | head -1)
  a=$(q "insert into public.ai_agents (business_id, name, agent_type, status, is_default) values ('$b', 'Receptionist', 'receptionist', 'paused', true) returning id" | head -1)
  q "insert into public.ai_agent_configs (agent_id, business_id, personality, knowledge_base, escalation_rules, voice_config, capabilities) values ('$a', '$b', 'friendly', '{}', '{}', '{\"language\":\"en-US\"}', '$2'::jsonb)" > /dev/null
  echo "$b"; }
A=$(mk "Example Receptionist Rules Plumbing" '[]'); OLD=$(mk "Example Older Texting Plumbing" '["answer_calls","handle_sms"]')
[[ "$A" =~ ^[0-9a-f-]{36}$ && "$OLD" =~ ^[0-9a-f-]{36}$ ]] || { echo "FAIL setup ($A $OLD)"; ZCLAIM_STATUS=1; exit 1; }
# input <name> <personality> <capabilities json> <triggers json> <transfer phone>: as the edge function sends it
input() { echo "'{\"agent_name\":\"$1\",\"personality\":\"$2\",\"tone\":\"\",\"capabilities\":$3,\"knowledge\":{\"faqs\":[],\"policies\":{},\"restrictions\":[]},\"escalation\":{\"triggers\":$4,\"transfer_to\":{\"type\":\"owner\",\"name\":\"\",\"phone\":\"$5\"}},\"appointment\":{\"can_book\":true},\"voice_config\":{\"greeting\":\"\"}}'::jsonb"; }
save() { local b=$1; shift; srv "select public.zella_setup_save_receptionist('${U}1', '$b', $(input "$@"), $CTX) ->> 'businessId'"; }
pers() { q "select personality from public.ai_agent_configs where business_id = '$1'"; }
LONG=$(printf 'A%.0s' $(seq 1 81))

refusals() {   # each must FAIL before the file and PASS after it
  chk "$1: a tone the screen never offers is refused" "$(save "$A" Ava pirate '["answer_calls"]' '[]' '')" "INVALID_INPUT"
  chk "$1: an ability the screen never offers is refused" "$(save "$A" Ava warm '["sell_upgrades"]' '[]' '')" "INVALID_INPUT"
  chk "$1: Reply to text messages can't be newly turned on (coming later)" "$(save "$A" Ava warm '["handle_sms"]' '[]' '')" "CAPABILITY_NOT_AVAILABLE"
  chk "$1: a hand over reason the screen never offers is refused" "$(save "$A" Ava warm '[]' '["bored"]' '')" "INVALID_INPUT"
  chk "$1: an empty name is refused" "$(save "$A" '' warm '[]' '[]' '')" "RECEPTIONIST_NAME_INVALID"
  chk "$1: a name over 80 characters is refused" "$(save "$A" "$LONG" warm '[]' '[]' '')" "RECEPTIONIST_NAME_INVALID"
  chk "$1: nothing was saved by the refused saves" "$(pers "$A")" "friendly"
  q "update public.ai_agent_configs set personality = 'friendly' where business_id = '$A'" > /dev/null
}
keeps() {   # must PASS before and after
  chk "$1: the choices the screen sends save" "$(save "$A" Ava warm '["answer_calls","book_appointments","take_messages"]' '["customer_requests_human","emergency"]' '+15555550170')" "$A"
  chk "$1: and are kept" "$(pers "$A")" "warm"
  chk "$1: a transfer number outside the US is refused, as it already was" "$(save "$A" Ava warm '[]' '[]' '+442071234567')" "TRANSFER_NUMBER_NOT_ALLOWED"
  chk "$1: Reply to text messages saved before is kept while it stays on" "$(save "$OLD" Ava professional '["answer_calls","handle_sms"]' '[]' '')" "$OLD"
  q "update public.ai_agent_configs set personality = 'friendly' where business_id = '$A'" > /dev/null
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
chk "once turned off, Reply to text messages can't be turned on again" "$(save "$OLD" Ava professional '["answer_calls"]' '[]' '') / $(save "$OLD" Ava professional '["answer_calls","handle_sms"]' '[]' '')" "$OLD / CAPABILITY_NOT_AVAILABLE"

# the archive gone while the file's zella_setup_save_receptionist is still in place: the rollback refuses, never looks done
. "$REPO/tests/lib/rollback_archive_missing.sh"
if ! zown_now; then
rollback_archive_missing_checks "$RB" zella_receptionist_save_rules 'public.zella_setup_save_receptionist(uuid, uuid, jsonb, jsonb)'
rollback_archive_changed_check "$RB" zella_receptionist_save_rules 'public.zella_setup_save_receptionist(uuid, uuid, jsonb, jsonb)'
rollback_drift_without_archive_check "$RB" zella_receptionist_save_rules 'public.zella_setup_save_receptionist(uuid, uuid, jsonb, jsonb)'
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback runs" || bad "rollback runs"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback runs twice" || bad "rollback runs twice"
chk "rollback restores the save exactly" "$(save_def)" "$before_def"
fi

echo "receptionist_save_rules: $fails failed"
[ "$fails" = 0 ] || ZCLAIM_STATUS=1
exit $ZCLAIM_STATUS
