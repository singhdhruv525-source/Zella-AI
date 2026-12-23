#!/usr/bin/env bash
# sql/zella_call_costs.sql (owner, 14 Dec 2026: each business's Cartesia use and cost, through one account; CST-1) on an
# ISOLATED copy of production's structure (never production; QA-1). Test data only; nothing is called. Checks: before,
# nowhere to keep a call's cost; applies twice; the server records a call's cost under the call's own business (never one
# it is given), once (a repeat is 'already'), and an unknown call stores nothing; impossible values are refused; the
# table's business always follows its call (a row naming another business is refused); the owner read needs the owner or
# the partner with a two step sign in and sums per business and per voice provider; signed in people and anonymous can't
# call or read anything; the rollback refuses while costs are recorded, is exact otherwise, runs twice.
# Reconciliation (owner, 15 Dec 2026, option (b)): a call whose end-of-call report was lost and is reconciled from Vapi's
# provider record gets its cost from that record by the same rules (planCallCost's fields and units, the first cost
# kept, an invalid part never stored, nothing when the record has no cost), and the call is reconciled whatever happens
# to its cost. zella_reconcile_call is edited once on the version at this file's place in the deploy order (production's
# plus sql/zella_call_answered.sql), archived and put back byte for byte by the rollback; any other version is refused.
# Built as production plus the pending files before this one (tests/lib/pending_until.sh).
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
ZSFX="$$_$RANDOM"; DB=${DB:-zcco_$ZSFX}
. "$REPO/tests/lib/own_state.sh" zella_call_costs   # applied (sql/MANIFEST): the state before it, then production now
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zcco_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
zclaim_build ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build"; ZCLAIM_STATUS=1; exit 1; }
FILE="$REPO/sql/zella_call_costs.sql"; RB="$REPO/sql/rollback/zella_call_costs_rollback.sql"
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "$1" 2>&1; }
srv() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "set role service_role" -c "$1" 2>&1 | head -1; }
OWNER=e6000000-0000-4000-8000-000000000001; OPS=e6000000-0000-4000-8000-000000000002
A=e6000000-0000-4000-8000-0000000000a1; B=e6000000-0000-4000-8000-0000000000b1; R=e6000000-0000-4000-8000-0000000000d1
CA=e6000000-0000-4000-8000-0000000000c1; CB=e6000000-0000-4000-8000-0000000000c2; CA2=e6000000-0000-4000-8000-0000000000c3
q "insert into auth.users (id, email, invited_at) values ('$OWNER', 'owner@costs.test', now()), ('$OPS', 'ops@costs.test', now());
   insert into public.platform_admins (user_id, role) values ('$OWNER', 'zella_owner'), ('$OPS', 'platform_operations') on conflict do nothing;
   insert into public.businesses (id, name, industry_id, onboarding_status, timezone) values
     ('$A', 'Cost Test Salon', (select id from public.industries where slug = 'beauty-salon'), 'active', 'America/Chicago'),
     ('$B', 'Cost Test Plumbing', (select id from public.industries where slug = 'beauty-salon'), 'active', 'America/Chicago'),
     ('$R', 'Cost Test Reconciled', (select id from public.industries where slug = 'beauty-salon'), 'active', 'America/Chicago');
   insert into public.calls (id, business_id, direction, status, external_call_id, started_at) values
     ('$CA', '$A', 'inbound', 'completed', 'vapi-a1', now()), ('$CA2', '$A', 'inbound', 'completed', 'vapi-a2', now()), ('$CB', '$B', 'inbound', 'completed', 'vapi-b1', now());
   insert into public.calls (business_id, direction, status, external_call_id, started_at)
     select '$R', 'inbound', 'answered', 'vapi-r' || g, now() - interval '5 minutes' from generate_series(1, 6) g" > /dev/null 2>&1 \
  || { echo "FAIL fixtures $(q "select 1")"; ZCLAIM_STATUS=1; exit 1; }

if ! zown_now; then
[ "$(q "select to_regclass('public.call_costs') is null")" = t ] && ok "before: nowhere to keep a call's cost (the gap)" || bad "before"
fi
RCSIG="public.zella_reconcile_call(text,integer,jsonb)"; RC_BEFORE=8c7d4a8a469f4964d0fea9ca6b8a080a; RC_AFTER=640e83020f7a5f2799aa7860917ef605
md() { q "select md5(pg_get_functiondef(to_regprocedure('$1')))"; }
if ! zown_now; then
[ "$(md "$RCSIG")" = $RC_BEFORE ] && ok "before: zella_reconcile_call is the version at this file's place (production's plus zella_call_answered)" || bad "before: reconcile $(md "$RCSIG")"
"${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && "${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && ok "applies, and applies again" || bad "apply $("${P[@]}" -d "$DB" -f "$FILE" 2>&1 | grep -m1 ERROR)"
fi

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

# reconciliation: a call whose report was lost gets its cost from Vapi's provider record (owner, 15 Dec 2026)
[ "$(md "$RCSIG")" = "$RC_AFTER" ] && ok "zella_reconcile_call is this file's version$(zown_now || echo " after two applies")" || bad "reconcile after apply $(md "$RCSIG")"
END='"status": "ended", "startedAt": "2026-12-15T10:00:00Z", "endedAt": "2026-12-15T10:03:00Z", "endedReason": "customer-ended-call"'
rc() { srv "select public.zella_reconcile_call('$1', 200, '{\"id\": \"$1\", $END, $2}'::jsonb)"; }
row() { q "select coalesce(total_micros::text, '-') || '|' || coalesce(transport_micros::text, '-') || '|' || coalesce(stt_micros::text, '-') || '|' || coalesce(llm_micros::text, '-') || '|' || coalesce(tts_micros::text, '-') || '|' || coalesce(vapi_micros::text, '-') || '|' || coalesce(voice_provider, '-') || '|' || coalesce(tts_characters::text, '-') || '|' || (business_id = '$R') from public.call_costs where provider_call_id = '$1'"; }
reconciled() { q "select metadata ->> 'reconcile_status' || '|' || coalesce(metadata ->> 'reconcile_cost', '-') || '|' || (outcome_at is not null) from public.calls where external_call_id = '$1'"; }
COSTS='"cost": 0.123457, "costBreakdown": {"transport": 0.01, "stt": 0.02, "llm": 0.03, "tts": 0.041235, "vapi": 0.05, "total": 0.123457, "ttsCharacters": 900}, "costs": [{"type": "model", "cost": 0.03}, {"type": "voice", "voice": {"provider": "Cartesia"}, "characters": 812, "cost": 0.041235}]'
v=$(rc vapi-r1 "$COSTS")
[ "$(reconciled vapi-r1)" = "reconciled|recorded|true" ] && [ "$(row vapi-r1)" = "123457|10000|20000|30000|41235|50000|cartesia|812|true" ] \
  && ok "(a) a lost report reconciled from the provider record records the call's cost, every part, under the call's business" || bad "(a) $v $(reconciled vapi-r1) $(row vapi-r1)"
v=$(rc vapi-r1 '"cost": 9.99, "costBreakdown": {"total": 9.99, "tts": 9}'); w=$(rec vapi-r1 777777 1 "'11labs'" 5)
[ "$v" = already_final ] && [ "$w" = already ] && [ "$(row vapi-r1)" = "123457|10000|20000|30000|41235|50000|cartesia|812|true" ] \
  && ok "(b) a second reconciliation and a later report keep the first cost" || bad "(b) $v $w $(row vapi-r1)"
w=$(rec vapi-r2 55555 2 "'cartesia'" 10); v=$(rc vapi-r2 "$COSTS")
[ "$w" = recorded ] && [ "$(reconciled vapi-r2)" = "reconciled|already|true" ] && [ "$(row vapi-r2)" = "55555|10000|20000|30000|2|50000|cartesia|10|true" ] \
  && ok "(b) a cost the live report recorded first is kept when the call is reconciled" || bad "(b2) $w $v $(reconciled vapi-r2) $(row vapi-r2)"
v=$(rc vapi-r3 '"costBreakdown": {}, "costs": []')
[ "$(reconciled vapi-r3)" = "reconciled|none|true" ] && [ "$(q "select count(*) from public.call_costs where provider_call_id = 'vapi-r3'")" = 0 ] \
  && ok "(c) a provider record without costs is reconciled and stores no cost" || bad "(c) $v $(reconciled vapi-r3)"
v=$(rc vapi-r4 '"cost": -1, "costBreakdown": {"transport": "0.01", "stt": 1e9, "llm": 0.03, "tts": -0.5, "vapi": null, "total": 0.5, "ttsCharacters": -3}, "costs": [{"type": "voice", "voice": {"provider": "Bad Provider!"}, "characters": "many"}]')
[ "$(reconciled vapi-r4)" = "reconciled|recorded|true" ] && [ "$(row vapi-r4)" = "-|-|-|30000|-|-|-|-|true" ] \
  && ok "(d) invalid parts are never stored (the live report's rules), the valid part is, and the call is reconciled" || bad "(d) $v $(reconciled vapi-r4) $(row vapi-r4)"
v=$(rc vapi-r5 '"cost": "free", "costBreakdown": {"tts": -1, "total": 1e12}, "costs": "none"')
[ "$(reconciled vapi-r5)" = "reconciled|none|true" ] && [ "$(q "select count(*) from public.call_costs where provider_call_id = 'vapi-r5'")" = 0 ] \
  && ok "(d) a record whose every cost is invalid stores none and the call is reconciled" || bad "(d2) $v $(reconciled vapi-r5)"
q "alter table public.call_costs add constraint zz_test_refuse check (provider_call_id <> 'vapi-r6')" > /dev/null
v=$(rc vapi-r6 "$COSTS")
q "alter table public.call_costs drop constraint zz_test_refuse" > /dev/null
[ "$(reconciled vapi-r6)" = "reconciled|failed|true" ] && [ "$(q "select count(*) from public.call_costs where provider_call_id = 'vapi-r6'")" = 0 ] \
  && ok "(d) a cost the database refuses never stops the call's reconciliation (said in the call's reconcile notes)" || bad "(d3) $v $(reconciled vapi-r6)"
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

if ! zown_now; then
v=$("${P[@]}" -d "$DB" -f "$RB" 2>&1); [[ "$v" == *COSTS_RECORDED* ]] && ok "the rollback refuses while costs are recorded (DB-4)" || bad "rb refuse $v"
q "delete from public.call_costs" > /dev/null
# a cost written while the rollback runs (CodeAnt on #824): the rollback locks the table before it looks, so a write
# not yet committed is waited for and then seen (COSTS_RECORDED, or the lock wait refused); never dropped with the table
("${P[@]}" -d "$DB" -c "begin; select public.zella_record_call_cost('vapi-a1', 123457, null, null, null, null, null, null, null); select pg_sleep(2); commit;" > /dev/null 2>&1) &
writer=$!; sleep 0.5
v=$("${P[@]}" -d "$DB" -f "$RB" 2>&1); wait $writer
[[ "$v" == *COSTS_RECORDED* || "$v" == *"lock timeout"* ]] && [ "$(q "select count(*) from public.call_costs")" = 1 ] \
  && ok "a cost written while the rollback runs is never dropped: the rollback refuses and the cost stays" || bad "race: $(echo "$v" | grep -m1 ERROR) costs=$(q "select count(*) from public.call_costs" 2>&1)"
q "delete from public.call_costs" > /dev/null
"${P[@]}" -d "$DB" -f "$RB" > /dev/null 2>&1 && "${P[@]}" -d "$DB" -f "$RB" > /dev/null 2>&1 \
  && [ "$(q "select to_regclass('public.call_costs') is null and to_regprocedure('public.zella_owner_call_costs(timestamptz,timestamptz)') is null")" = t ] && ok "rolls back twice, exactly" || bad "rollback"
[ "$(md "$RCSIG")" = $RC_BEFORE ] && [ "$(q "select to_regprocedure('public.zella_call_cost_reconcile(text,jsonb)') is null and not exists (select 1 from public.zella_function_archive where migration = 'zella_call_costs')")" = t ] \
  && ok "(e) the rollback puts zella_reconcile_call back byte for byte (md5) and leaves no archive row" || bad "(e) $(md "$RCSIG")"
# (f) another version of zella_reconcile_call: refused, nothing changed
ORIG=$(q "select pg_get_functiondef(to_regprocedure('$RCSIG'))")
"${P[@]}" -d "$DB" -c "$(printf '%s' "$ORIG" | sed 's/  return v_res;/  return v_res;   -- another version/')" > /dev/null 2>&1
OTHER=$(md "$RCSIG")
v=$("${P[@]}" -d "$DB" -f "$FILE" 2>&1)
[[ "$v" == *VERSION_MISMATCH* ]] && [ "$OTHER" != $RC_BEFORE ] && [ "$(md "$RCSIG")" = "$OTHER" ] \
  && [ "$(q "select to_regclass('public.call_costs') is null and to_regprocedure('public.zella_record_call_cost(text,bigint,bigint,bigint,bigint,bigint,bigint,text,integer)') is null")" = t ] \
  && ok "(f) another version of zella_reconcile_call is refused (VERSION_MISMATCH) and nothing changes" || bad "(f) $(echo "$v" | grep -m1 ERROR) $OTHER"
"${P[@]}" -d "$DB" -c "$ORIG" > /dev/null 2>&1; [ "$(md "$RCSIG")" = $RC_BEFORE ] || bad "(f) could not put the tested version back"
"${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && [ "$(md "$RCSIG")" = "$RC_AFTER" ] && ok "applies again after the rollback" || bad "reapply"
fi

echo; [ $fails = 0 ] && echo "ALL PASSED" || echo "$fails FAILED"
ZCLAIM_STATUS=$fails; exit $fails
