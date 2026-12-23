#!/bin/bash
# Honest numbers on the admin's Voice page (sql/zella_honest_numbers.sql; ADMIN_GAPS #10, gaps-B AI-15 and AI-16;
# NN-11, UX-1): no answer rate without a completed inbound call, and Missing routing says how many receptionists it
# checked, so "every receptionist has a transfer number" is never claimed when there are none.
# (Messaging's "Sent" and the bell's count are fixed in the web app's reads: web/tests/honestNumbers.test.mjs.)
#   BEFORE=1 tests/honest_numbers/run.sh   the behavior checks on today's state (they fail)
# Isolated server only (tests/lib/build_live.sh); never production (QA-1). Fake data only (SEC-4).
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZT_DB:-zt_honest_numbers}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "${ZPG_HOST:-/var/lib/postgresql/zella-sec}" "${ZPG_PORT:-55433}" "$DB" || exit 1   # its own database: never another server's, never the shared template
. "$REPO/tests/lib/own_state.sh" zella_honest_numbers   # applied (sql/MANIFEST): the state before it, then production now
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
q() { "${P[@]}" -c "$1" 2>&1 | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\|NOTICE\)' | head -1; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_honest_numbers.sql"; RB="$REPO/sql/rollback/zella_honest_numbers_rollback.sql"
md5s() { q "select md5(pg_get_functiondef('public.zella_admin_voice_overview(timestamptz,timestamptz)'::regprocedure)) || '/' || md5(pg_get_functiondef('public.zella_admin_routing_missing(integer,integer)'::regprocedure))"; }
LIVE=$(md5s)

if ! zown_now; then
if [ -z "${BEFORE:-}" ]; then
  "${P[@]}" -f "$F" > /dev/null && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
  AFTER=$(md5s)
  "${P[@]}" -f "$F" > /dev/null && [ "$(md5s)" = "$AFTER" ] && ok "applies twice, same result" || bad "second apply"
  "${P[@]}" -f "$RB" > /dev/null && [ "$(md5s)" = "$LIVE" ] && ok "rollback restores both functions exactly" || bad "rollback: $(md5s)"
  "${P[@]}" -f "$RB" > /dev/null && [ "$(md5s)" = "$LIVE" ] && ok "rollback runs twice" || bad "second rollback"
  q "create or replace function public.zella_admin_routing_missing(p_limit integer default 25, p_offset integer default 0) returns jsonb language sql as \$\$ select '{}'::jsonb \$\$" > /dev/null
  [ "$(q "$(cat "$F")")" = VERSION_MISMATCH ] && [ "$(q "select md5(pg_get_functiondef('public.zella_admin_voice_overview(timestamptz,timestamptz)'::regprocedure))")" = "${LIVE%%/*}" ] \
    && ok "refuses a function it wasn't written for, changing nothing" || bad "version guard"
  "$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} || exit 1
  "${P[@]}" -f "$F" > /dev/null || { bad "apply on a fresh copy"; exit 1; }
fi
fi

U=c9000000-0000-0000-0000-00000000000
q "insert into auth.users (id, email, invited_at) values ('${U}1','admin@numbers.test',now()), ('${U}2','someone@numbers.test',now())" > /dev/null
q "insert into public.platform_admins (user_id, role) values ('${U}1','zella_owner')" > /dev/null
as() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '${U}$1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
  set local role authenticated; $2; commit;" 2>&1 | grep -v '^{"sub"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | head -1; }
voice() { as 1 "select coalesce(public.zella_admin_voice_overview(null, null) ->> '$1', 'null')"; }
missing() { as 1 "select coalesce(public.zella_admin_routing_missing(25, 0) ->> '$1', 'null')"; }

# ---- Missing routing with no receptionist at all
[ "$(missing total)/$(missing receptionists)" = "0/0" ] && ok "Missing routing with no receptionist: 0 missing out of 0 checked (the screen can say there are none)" || bad "no receptionists: $(missing total)/$(missing receptionists)"

# ---- calls: 3 inbound that were answered (answered_at set) but none completed
B=$(q "insert into public.businesses (name, onboarding_status) values ('Calls Co', 'active') returning id")
for i in 1 2 3; do q "insert into public.calls (business_id, direction, status, answered_at, created_at) values ('$B', 'inbound', 'answered', now(), now() - interval '1 hour')" > /dev/null; done
[ "$(voice inbound)/$(voice answer_rate)/$(voice answer_rate_reason)" = "3/null/not_enough_calls" ] \
  && ok "3 inbound calls, 0 completed: no answer rate, the reason is not_enough_calls (never 100%)" || bad "0 completed: $(voice inbound)/$(voice answer_rate)/$(voice answer_rate_reason)"
q "insert into public.calls (business_id, direction, status, answered_at, created_at, ended_at, duration_seconds, ai_handled) values ('$B', 'inbound', 'completed', now(), now() - interval '1 hour', now(), 60, true), ('$B', 'inbound', 'failed', null, now() - interval '1 hour', now(), 0, false)" > /dev/null
# today only calls that ended count, and one is answered when the receptionist really took it (zella_call_answered.sql): 1 of 2
RATE=80.0
if zown_now; then RATE=50.0; q "update public.calls set caller_spoke = true where status = 'completed'" > /dev/null; fi
[ "$(voice answer_rate)/$(voice answer_rate_reason)" = "$RATE/null" ] && ok "once an inbound call completed there is a rate: $RATE%" || bad "rate: $(voice answer_rate)/$(voice answer_rate_reason)"
q "delete from public.calls" > /dev/null
[ "$(voice answer_rate)/$(voice answer_rate_reason)" = "null/no_calls" ] && ok "no inbound calls: no answer rate, the reason is no_calls" || bad "no calls: $(voice answer_rate)/$(voice answer_rate_reason)"

# ---- Missing routing: one receptionist with numbers, one without
A=$(q "insert into public.ai_agents (business_id, name, agent_type, status, channels, is_default) values ('$B', 'AI Receptionist', 'receptionist', 'disabled', '{}', true) returning id")
q "insert into public.ai_agent_configs (agent_id, escalation_rules) values ('$A', '{\"transfer_number\":\"+12125550101\",\"fallback_number\":\"+12125550102\"}'::jsonb)" > /dev/null
[ "$(missing total)/$(missing receptionists)" = "0/1" ] && ok "one receptionist, fully routed: 0 missing out of 1" || bad "1 routed: $(missing total)/$(missing receptionists)"
B2=$(q "insert into public.businesses (name, onboarding_status) values ('Bare Co', 'active') returning id")
q "insert into public.ai_agents (business_id, name, agent_type, status, channels, is_default) values ('$B2', 'AI Receptionist', 'receptionist', 'disabled', '{}', true)" > /dev/null
[ "$(missing total)/$(missing receptionists)" = "1/2" ] && ok "a receptionist without numbers is listed: 1 missing out of 2" || bad "1 missing: $(missing total)/$(missing receptionists)"
q "update public.businesses set cancelled_at = now() where id = '$B2'" > /dev/null
[ "$(missing total)/$(missing receptionists)" = "0/1" ] && ok "cancelled businesses are left out of both counts" || bad "cancelled: $(missing total)/$(missing receptionists)"

# ---- still admins only
[ "$(as 2 "select public.zella_admin_voice_overview(null, null)")" = NOT_ALLOWED ] && [ "$(as 2 "select public.zella_admin_routing_missing(25, 0)")" = NOT_ALLOWED ] \
  && ok "a signed in user who isn't an admin is refused both" || bad "non admin"

echo "$fails failed"; [ $fails -eq 0 ]
