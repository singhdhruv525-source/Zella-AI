#!/usr/bin/env bash
# sql/zella_call_costs.sql (owner, 14 Dec 2026: each business's Cartesia use and cost, through one account; CST-1) on an
# ISOLATED copy of production's structure (never production; QA-1). Test data only; nothing is called. Checks: before,
# nowhere to keep a call's cost; applies twice; the server records a call's cost under the call's own business (never one
# it is given), once (a repeat is 'already'), and an unknown call stores nothing; impossible values are refused; the
# table's business always follows its call (a row naming another business is refused); the owner read needs the owner or
# the partner with a two step sign in and sums per business and per voice provider; signed in people and anonymous can't
# call or read anything; the rollback refuses while costs are recorded, is exact otherwise, runs twice.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
ZSFX="$$_$RANDOM"; DB=${DB:-zcco_$ZSFX}
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zcco_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
zclaim_build > /dev/null || { echo "FAIL build"; ZCLAIM_STATUS=1; exit 1; }
FILE="$REPO/sql/zella_call_costs.sql"; RB="$REPO/sql/rollback/zella_call_costs_rollback.sql"
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "$1" 2>&1; }
srv() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "set role service_role" -c "$1" 2>&1 | head -1; }
OWNER=e6000000-0000-4000-8000-000000000001; OPS=e6000000-0000-4000-8000-000000000002
A=e6000000-0000-4000-8000-0000000000a1; B=e6000000-0000-4000-8000-0000000000b1
CA=e6000000-0000-4000-8000-0000000000c1; CB=e6000000-0000-4000-8000-0000000000c2; CA2=e6000000-0000-4000-8000-0000000000c3
q "insert into auth.users (id, email, invited_at) values ('$OWNER', 'owner@costs.test', now()), ('$OPS', 'ops@costs.test', now());
   insert into public.platform_admins (user_id, role) values ('$OWNER', 'zella_owner'), ('$OPS', 'platform_operations') on conflict do nothing;
   insert into public.businesses (id, name, industry_id, onboarding_status, timezone) values
     ('$A', 'Cost Test Salon', (select id from public.industries where slug = 'beauty-salon'), 'active', 'America/Chicago'),
     ('$B', 'Cost Test Plumbing', (select id from public.industries where slug = 'beauty-salon'), 'active', 'America/Chicago');
   insert into public.calls (id, business_id, direction, status, external_call_id, started_at) values
     ('$CA', '$A', 'inbound', 'completed', 'vapi-a1', now()), ('$CA2', '$A', 'inbound', 'completed', 'vapi-a2', now()), ('$CB', '$B', 'inbound', 'completed', 'vapi-b1', now())" > /dev/null 2>&1 \
  || { echo "FAIL fixtures $(q "select 1")"; ZCLAIM_STATUS=1; exit 1; }

[ "$(q "select to_regclass('public.call_costs') is null")" = t ] && ok "before: nowhere to keep a call's cost (the gap)" || bad "before"
"${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && "${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && ok "applies, and applies again" || bad "apply $("${P[@]}" -d "$DB" -f "$FILE" 2>&1 | grep -m1 ERROR)"

rec() { srv "select public.zella_record_call_cost('$1', $2, 10000, 20000, 30000, $3, 50000, $4, $5) ->> 'result'"; }
[ "$(rec vapi-a1 123457 41235 "'cartesia'" 812)" = recorded ] && ok "a call's cost is recorded" || bad "record $(rec vapi-a1 1 1 null null)"
[ "$(q "select business_id || '|' || call_id || '|' || total_micros || '|' || voice_provider || '|' || tts_characters from public.call_costs where provider_call_id = 'vapi-a1'")" = "$A|$CA|123457|cartesia|812" ] && ok "under the call's own business and call, in millionths of a dollar" || bad "row"
[ "$(rec vapi-a1 999999 1 "'cartesia'" 1)" = already ] && [ "$(q "select total_micros from public.call_costs where provider_call_id = 'vapi-a1'")" = 123457 ] && ok "a repeated report changes nothing (the first is kept)" || bad "repeat"
[ "$(rec vapi-unknown 1000 1 null null)" = unknown_call ] && [ "$(q "select count(*) from public.call_costs where provider_call_id = 'vapi-unknown'")" = 0 ] && ok "an unknown call stores nothing" || bad "unknown"
v=$(srv "select public.zella_record_call_cost('vapi-a2', -1, null, null, null, null, null, null, null)"); [[ "$v" == *INVALID_COST* ]] && ok "an impossible value is refused" || bad "invalid $v"
[ "$(rec vapi-a2 200000 100000 "'11labs'" 300)" = recorded ] && [ "$(rec vapi-b1 50000 20000 "'cartesia'" 100)" = recorded ] && ok "more calls recorded" || bad "more"
v=$(q "insert into public.call_costs (business_id, call_id, provider_call_id, total_micros) values ('$B', '$CA', 'forged', 1)")
[ "$(q "select business_id from public.call_costs where provider_call_id = 'forged'")" = "$A" ] && ok "a row naming another business takes its call's business (TEN-5)" || bad "forge $v $(q "select business_id from public.call_costs where provider_call_id = 'forged'")"
q "delete from public.call_costs where provider_call_id = 'forged'" > /dev/null

owner() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "begin; set local role authenticated; set local request.jwt.claims = '{\"sub\":\"$1\",\"role\":\"authenticated\",\"aal\":\"$2\"}'; select public.zella_owner_call_costs(now() - interval '1 day', now() + interval '1 day')::text; commit;" 2>&1 | grep -v '^BEGIN\|^COMMIT' | head -1; }
v=$(owner "$OPS" aal2); [[ "$v" == *NOT_ALLOWED* ]] && ok "the costs read is the owner's or the partner's only" || bad "ops read $v"
v=$(owner "$OWNER" aal1); [[ "$v" == *NOT_ALLOWED* ]] && ok "and needs a two step sign in" || bad "aal1 $v"
v=$(owner "$OWNER" aal2)
[[ "$v" == *'"business_name": "Cost Test Salon"'* && "$v" == *'"total_micros": 323457'* && "$v" == *'"cartesia": {"calls": 1, "tts_micros": 41235, "tts_characters": 812}'* && "$v" == *'"11labs": {"calls": 1, "tts_micros": 100000, "tts_characters": 300}'* ]] \
  && ok "sums per business and per voice provider" || bad "owner read $v"
# past 500 businesses with costs: the 500 costliest are kept, and the answer says the list was cut (CodeAnt on #824)
q "insert into public.businesses (id, name, industry_id, onboarding_status, timezone)
     select ('e7000000-0000-4000-8000-' || lpad(g::text, 12, '0'))::uuid, 'Many ' || g, (select id from public.industries where slug = 'beauty-salon'), 'active', 'America/Chicago' from generate_series(1, 501) g;
   insert into public.calls (id, business_id, direction, status, external_call_id, started_at)
     select ('e8000000-0000-4000-8000-' || lpad(g::text, 12, '0'))::uuid, ('e7000000-0000-4000-8000-' || lpad(g::text, 12, '0'))::uuid, 'inbound', 'completed', 'many-' || g, now() from generate_series(1, 501) g;
   insert into public.call_costs (business_id, call_id, provider_call_id, total_micros)
     select ('e7000000-0000-4000-8000-' || lpad(g::text, 12, '0'))::uuid, ('e8000000-0000-4000-8000-' || lpad(g::text, 12, '0'))::uuid, 'many-' || g, 1 from generate_series(1, 501) g" > /dev/null
v=$(owner "$OWNER" aal2)
[[ "$v" == *'"business_name": "Cost Test Salon"'* && "$v" == *'"more": true'* ]] && ok "past 500 businesses the costliest are kept and the cut is said" || bad "top 500 $(echo "$v" | head -c 200)"
q "delete from public.call_costs where provider_call_id like 'many-%'; delete from public.calls where external_call_id like 'many-%'; delete from public.businesses where name like 'Many %'" > /dev/null
for role in authenticated anon; do
  v=$("${P[@]}" -d "$DB" -c "set role $role" -c "select count(*) from public.call_costs" 2>&1 | tail -1)
  w=$("${P[@]}" -d "$DB" -c "set role $role" -c "select public.zella_record_call_cost('vapi-b1', 1, null, null, null, null, null, null, null)" 2>&1 | tail -1)
  [[ "$v" == *"permission denied"* && "$w" == *"permission denied"* ]] && ok "$role can't read the table or record a cost" || bad "$role $v $w"
done
[ "$(q "select relrowsecurity from pg_class where oid = 'public.call_costs'::regclass")" = t ] && ok "row security on (TEN-2)" || bad "rls"

v=$("${P[@]}" -d "$DB" -f "$RB" 2>&1); [[ "$v" == *COSTS_RECORDED* ]] && ok "the rollback refuses while costs are recorded (DB-4)" || bad "rb refuse $v"
q "delete from public.call_costs" > /dev/null
"${P[@]}" -d "$DB" -f "$RB" > /dev/null 2>&1 && "${P[@]}" -d "$DB" -f "$RB" > /dev/null 2>&1 \
  && [ "$(q "select to_regclass('public.call_costs') is null and to_regprocedure('public.zella_owner_call_costs(timestamptz,timestamptz)') is null")" = t ] && ok "rolls back twice, exactly" || bad "rollback"
"${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && ok "applies again after the rollback" || bad "reapply"

echo; [ $fails = 0 ] && echo "ALL PASSED" || echo "$fails FAILED"
ZCLAIM_STATUS=$fails; exit $fails
