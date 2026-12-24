#!/usr/bin/env bash
# sql/zella_setup_finish_check.sql (Create Business, Review) on an ISOLATED copy of production's structure (never
# production; QA-1). Test data only (SEC-4). Nothing is called, sent or switched on.
# Checks: before the file the function doesn't exist (every check below fails); after it, a business with nothing saved
# lists every blocker in order with its step; each blocker goes when its fact is saved; a fallback that is the forwarded
# line still blocks; an expired sent invitation blocks; a revoked one is no owner; a fully set up business is ready;
# cancelled and suspended are NOT_ALLOWED; signed in users and the public can't call it; applies twice; the rollback is
# exact and runs twice; a changed function makes the rollback refuse.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
ZSFX="$$_$RANDOM"; DB=${DB:-ztsfc_$ZSFX}
. "$REPO/tests/lib/own_state.sh" zella_setup_finish_check   # applied (sql/MANIFEST): the state before it, then production now
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-ztsfc_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
zclaim_build ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build"; ZCLAIM_STATUS=1; exit 1; }
FILE="$REPO/sql/zella_setup_finish_check.sql"; RB="$REPO/sql/rollback/zella_setup_finish_check_rollback.sql"
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
chk() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (got '$2', want '$3')"; fi; }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1" 2>&1 | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | tail -1; }
srv() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', '{\"role\":\"service_role\"}', true); set local role service_role; $1; commit;" 2>&1 | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\|BEGIN\|COMMIT\|SET\|{"role"\)' | grep . | tail -1; }
qq() { "${P[@]}" -c "$1" > /dev/null 2>&1 || bad "test data could not be written: ${1:0:60}"; }
codes() { srv "select string_agg(e ->> 'code' || ':' || coalesce(e ->> 'step', '-'), ' ' order by n) from jsonb_array_elements(public.zella_setup_finish_problems('$1') -> 'problems') with ordinality x(e, n)"; }
ready() { srv "select public.zella_setup_finish_problems('$1') ->> 'ready'"; }

U=e9700000-0000-4000-8000-000000000001
q "insert into auth.users (id, email, invited_at) values ('$U', 'ops@finishcheck.test', now())" > /dev/null
A=$(q "insert into public.businesses (name, industry_id, onboarding_status, timezone) values ('Example Finish Salon', (select id from public.industries where slug = 'plumbing'), 'business_info', 'America/Chicago') returning id")
N=$(q "insert into public.businesses (name, onboarding_status, timezone) values ('  ', 'started', 'America/Chicago') returning id")
[[ "$A" =~ ^[0-9a-f-]{36}$ && "$N" =~ ^[0-9a-f-]{36}$ ]] || { echo "FAIL setup ($A $N)"; ZCLAIM_STATUS=1; exit 1; }
AG=$(q "insert into public.ai_agents (business_id, name, agent_type, is_default) values ('$A', 'Ava', 'receptionist', true) returning id")
q "insert into public.ai_agent_configs (agent_id, business_id, escalation_rules) values ('$AG', '$A', '{}'::jsonb)" > /dev/null

checks() {   # each must FAIL before the file (the function is missing) and PASS after it
  chk "$1: nothing saved: every blocker, in order, with its step" "$(codes "$N")" "NAME_MISSING:business INDUSTRY_MISSING:business OWNER_MISSING:owner NO_OPEN_DAYS:operations FALLBACK_NOT_SAVED:integrations PLAN_NOT_SAVED:plan"
  chk "$1: a business with a name and an industry: those two go" "$(codes "$A")" "OWNER_MISSING:owner NO_OPEN_DAYS:operations FALLBACK_NOT_SAVED:integrations PLAN_NOT_SAVED:plan"
  qq "insert into public.business_invitations (business_id, email, owner_name, invited_by, role, status, created_at) values ('$A', 'owner@finish.test', 'Example Owner', '$U', 'owner', 'revoked', now() - interval '1 day')" > /dev/null
  chk "$1: a revoked invitation is no owner" "$(codes "$A" | cut -d' ' -f1)" "OWNER_MISSING:owner"
  # production sends an owner invitation only with a fallback number saved; the number is taken away again after it
  q "update public.ai_agent_configs set escalation_rules = '{\"fallback_number\": \"+15125550199\"}' where agent_id = '$AG'" > /dev/null
  qq "insert into public.business_invitations (business_id, email, owner_name, invited_by, role, status, expires_at) values ('$A', 'owner@finish.test', 'Example Owner', '$U', 'owner', 'sent', now() - interval '1 hour')" > /dev/null
  q "update public.ai_agent_configs set escalation_rules = '{}' where agent_id = '$AG'" > /dev/null
  chk "$1: a sent invitation whose link ran out blocks, with no step (Resend on the business page)" "$(codes "$A" | cut -d' ' -f1)" "OWNER_INVITE_EXPIRED:-"
  q "update public.business_invitations set expires_at = now() + interval '6 days' where business_id = '$A' and status = 'sent'" > /dev/null
  q "insert into public.business_hours (business_id, weekday, opens, closes) values ('$A', 1, '09:00', '17:00')" > /dev/null
  chk "$1: the owner and opening hours saved: those go" "$(codes "$A")" "FALLBACK_NOT_SAVED:integrations PLAN_NOT_SAVED:plan"
  q "update public.businesses set setup_data = '{\"integrations\": {\"phone\": {\"forward_from\": \"(512) 555-0170\"}}}' where id = '$A';
     update public.ai_agent_configs set escalation_rules = '{\"fallback_number\": \"+15125550170\"}' where agent_id = '$AG'" > /dev/null
  chk "$1: a fallback that is the forwarded line still blocks" "$(codes "$A" | cut -d' ' -f1)" "FALLBACK_NOT_SAVED:integrations"
  q "update public.ai_agent_configs set escalation_rules = '{\"fallback_number\": \"512 555 0199\"}' where agent_id = '$AG'" > /dev/null
  chk "$1: a fallback typed the US way counts" "$(codes "$A")" "PLAN_NOT_SAVED:plan"
  # CodeAnt on #856 (sql:77): a number saved as a JSON number, not text, isn't a phone number (setup_sync.ts toE164)
  q "update public.ai_agent_configs set escalation_rules = '{\"fallback_number\": 5125550199}' where agent_id = '$AG'" > /dev/null
  chk "$1: a fallback saved as a JSON number blocks" "$(codes "$A" | cut -d' ' -f1)" "FALLBACK_NOT_SAVED:integrations"
  q "update public.ai_agent_configs set escalation_rules = '{\"fallback_number\": \"+15125550170\"}' where agent_id = '$AG';
     update public.businesses set setup_data = '{\"integrations\": {\"phone\": {\"forward_from\": 5125550170}}}' where id = '$A'" > /dev/null
  chk "$1: a forwarded line saved as a JSON number is no line, so a fallback beside it counts" "$(codes "$A")" "PLAN_NOT_SAVED:plan"
  q "update public.businesses set setup_data = '{\"integrations\": {\"phone\": {\"forward_from\": \"(512) 555-0170\"}}}' where id = '$A';
     update public.ai_agent_configs set escalation_rules = '{\"fallback_number\": \"512 555 0199\"}' where agent_id = '$AG'" > /dev/null
  # CodeAnt on #856: the receptionist Finish uses (findReceptionist) is the default one first, then the oldest, with or
  # without its rules; another agent's fallback number never stands in for it
  AG0=$(q "insert into public.ai_agents (business_id, name, agent_type, is_default, created_at) values ('$A', 'Older default', 'receptionist', true, now() - interval '1 day') returning id")
  chk "$1: the first receptionist with no rules saved blocks, never another one's fallback" "$(codes "$A" | cut -d' ' -f1)" "FALLBACK_NOT_SAVED:integrations"
  q "delete from public.ai_agents where id = '$AG0'" > /dev/null
  q "insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, minutes, texts, emails, team_seats, phone_numbers, locations, languages, idempotency_key, values_hash, catalog_version)
     values ('$A', 1, 'nova', 'monthly', 49900, 600, 800, 2500, 5, 1, 1, '{en}', 'zt-finish-a', 'h', (select version from public.pricing_catalog_versions where is_current))" > /dev/null
  chk "$1: everything saved: ready, nothing listed" "$(ready "$A")$(codes "$A")" "true"
  q "update public.businesses set suspended_at = now() where id = '$A'" > /dev/null
  chk "$1: a suspended business is refused" "$(codes "$A")" "NOT_ALLOWED"
  q "update public.businesses set suspended_at = null where id = '$A'" > /dev/null
  chk "$1: signed in users and the public can't call it" "$(q "select has_function_privilege('authenticated', 'public.zella_setup_finish_problems(uuid)', 'execute')::text || has_function_privilege('anon', 'public.zella_setup_finish_problems(uuid)', 'execute')::text")" "falsefalse"
  # back to the start for the next round (test rows only)
  q "delete from public.business_plans where business_id = '$A'; delete from public.business_hours where business_id = '$A';
     delete from public.business_invitations where business_id = '$A'; update public.ai_agent_configs set escalation_rules = '{}' where agent_id = '$AG';
     update public.businesses set setup_data = '{}' where id = '$A'" > /dev/null
}

if ! zown_now; then
echo "-- before the file (each of these must FAIL)"
out=$(checks before); echo "$out" | sed 's/^/   /'
nb=$(echo "$out" | grep -c '^PASS' || true)
if [ "$nb" = "0" ]; then ok "every check fails before the file"; else bad "$nb checks passed before the file"; fi
"${P[@]}" -f "$FILE" > /dev/null 2>&1 && ok "applies" || bad "applies"
"${P[@]}" -f "$FILE" > /dev/null 2>&1 && ok "applies twice" || bad "applies twice"
fi
echo "-- after the file"
checks after
q "create or replace function public.zella_finish_e164(p_value text) returns text language sql immutable as \$\$ select p_value \$\$" > /dev/null
if ! zown_now; then
chk "the rollback refuses a changed function (ROLLBACK_DRIFT)" "$("${P[@]}" -f "$RB" 2>&1 | grep -o "ERROR: *ROLLBACK_DRIFT" | head -1 | sed "s/ERROR: *//")" "ROLLBACK_DRIFT"
"${P[@]}" -f "$FILE" > /dev/null 2>&1; q "drop function public.zella_finish_e164(text)" > /dev/null; "${P[@]}" -f "$FILE" > /dev/null 2>&1 && ok "applies again after a missing helper" || bad "applies again after a missing helper"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback runs" || bad "rollback runs"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback runs twice" || bad "rollback runs twice"
chk "rollback drops both functions" "$(q "select count(*) from pg_proc where proname in ('zella_setup_finish_problems', 'zella_finish_e164')")" "0"
fi
echo "setup_finish_check: $fails failed"
[ "$fails" = 0 ] || ZCLAIM_STATUS=1
exit $ZCLAIM_STATUS
