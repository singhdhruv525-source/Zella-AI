#!/bin/bash
# Transfer and fallback numbers are US numbers only at launch (sql/zella_transfer_numbers_us.sql; ADMIN_GAPS #7,
# gaps-B AI-4, owner decision D3; AI-14, BIZ-8): no international number, no other North American country, no
# premium rate (900 area code, 976 exchange). Every writer is covered (admin call routing, the setup wizard's sync,
# any service role write); numbers already saved are left as they are (DB-5) and counted for the owner.
#   BEFORE=1 tests/transfer_numbers_us/run.sh   the behavior checks on today's state (they fail)
# Isolated server only (tests/lib/build_live.sh); never production (QA-1). Fake data only (SEC-4).
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZT_DB:-zt_transfer_numbers_us}
"$REPO/tests/lib/build_live.sh" "$DB" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
q() { "${P[@]}" -c "$1" 2>&1 | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\|NOTICE\)' | head -1; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_transfer_numbers_us.sql"; RB="$REPO/sql/rollback/zella_transfer_numbers_us_rollback.sql"
TS="$REPO/web/supabase/functions/owner-provision-business/us_number.ts"
state() { echo "$(q "select count(*) from pg_proc where proname in ('zella_us_destination_problem','zella_agent_routing_guard')")/$(q "select count(*) from pg_trigger where tgname = 'zella_agent_routing_guard_trg'")"; }

# a business with a receptionist, and one whose saved numbers predate the rule (a Jamaica number, a premium number)
B1=$(q "insert into public.businesses (name, onboarding_status) values ('Route Co', 'active') returning id")
A1=$(q "insert into public.ai_agents (business_id, name, agent_type, status, channels, is_default) values ('$B1', 'AI Receptionist', 'receptionist', 'disabled', '{}', true) returning id")
C1=$(q "insert into public.ai_agent_configs (agent_id, escalation_rules) values ('$A1', '{}'::jsonb) returning id")
B2=$(q "insert into public.businesses (name, onboarding_status) values ('Old Route Co', 'active') returning id")
A2=$(q "insert into public.ai_agents (business_id, name, agent_type, status, channels, is_default) values ('$B2', 'AI Receptionist', 'receptionist', 'disabled', '{}', true) returning id")
C2=$(q "insert into public.ai_agent_configs (agent_id, escalation_rules) values ('$A2', '{\"transfer_number\":\"+18765550123\",\"fallback_number\":\"+19005550123\"}'::jsonb) returning id")

if [ -z "${BEFORE:-}" ]; then
  [ "$(state)" = 0/0 ] || bad "a clean database to start with: $(state)"
  OUT=$("${P[@]}" -f "$F" 2>&1) && [ "$(state)" = 2/1 ] && ok "applies (check function, guard, trigger)" || { bad "apply: $(echo "$OUT" | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
  echo "$OUT" | grep -q "receptionists whose saved transfer or fallback number this rule would refuse: 1" && ok "applying reports how many saved numbers the rule would refuse (1), without the numbers" || bad "notice: $OUT"
  "${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = 2/1 ] && ok "applies twice" || bad "second apply"
  "${P[@]}" -f "$RB" > /dev/null && [ "$(state)" = 0/0 ] && ok "rollback removes all of it" || bad "rollback: $(state)"
  "${P[@]}" -f "$RB" > /dev/null && [ "$(state)" = 0/0 ] && ok "rollback runs twice" || bad "second rollback"
  q "create function public.zella_us_destination_problem(p_number text) returns text language sql as \$\$ select null::text \$\$" > /dev/null
  [ "$(q "$(cat "$F")")" = VERSION_MISMATCH ] && ok "refuses when a different zella_us_destination_problem exists" || bad "version guard"
  q "drop function public.zella_us_destination_problem(text)" > /dev/null
  "${P[@]}" -f "$F" > /dev/null 2>&1 || { bad "re-apply"; exit 1; }
fi

# ---- the rule itself
prob() { q "select coalesce(public.zella_us_destination_problem('$1'), 'ok')"; }
for n in "+12125550123" "(212) 555-0123" "2125550123" "1-212-555-0123" "+18005550123" "+17875550123" "+13405550123" "+16715550123"; do
  [ "$(prob "$n")" = ok ] && ok "allowed: $n (US, toll free, Puerto Rico, US Virgin Islands, Guam)" || bad "should allow $n: $(prob "$n")"
done
for n in "+19005550123:PREMIUM" "+12129765555:PREMIUM" "+19765550123:PREMIUM" "+447911123456:INTERNATIONAL" "+8821234567:INTERNATIONAL" "+525512345678:INTERNATIONAL" \
         "+18765550123:NOT_US" "+18095550123:NOT_US" "+14165550123:NOT_US" "+16045550123:NOT_US" "+12425550123:NOT_US" "+14415550123:NOT_US" \
         "+12115550123:NOT_A_NUMBER" "+11235550123:NOT_A_NUMBER" "+12120550123:NOT_A_NUMBER" "12345:NOT_A_NUMBER" "call me:NOT_A_NUMBER"; do
  [ "$(prob "${n%%:*}")" = "${n##*:}" ] && ok "refused: ${n%%:*} (${n##*:})" || bad "${n%%:*}: $(prob "${n%%:*}"), wanted ${n##*:}"
done

# ---- the database function that saves them (admin call routing) and any direct write
U=c8000000-0000-0000-0000-00000000000
q "insert into auth.users (id, email, invited_at) values ('${U}1','admin@route.test',now())" > /dev/null
q "insert into public.platform_admins (user_id, role) values ('${U}1','zella_owner')" > /dev/null
as() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '${U}1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
  set local role authenticated; $1; commit;" 2>&1 | grep -v '^{"sub"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | head -1; }
save() { as "select public.zella_admin_routing_save('$1', '$2'::jsonb, 'Owner asked by phone') ->> 'business_id'"; }
rules() { q "select escalation_rules ->> '$2' from public.ai_agent_configs where id = '$1'"; }
[ "$(save "$B1" '{"transfer_number":"+447911123456","fallback_number":"+12125550188"}')" = TRANSFER_NUMBER_NOT_ALLOWED ] && [ -z "$(rules "$C1" transfer_number)" ] \
  && ok "routing save: an international transfer number is refused, nothing saved" || bad "routing intl: $(save "$B1" '{"transfer_number":"+447911123456"}')"
[ "$(save "$B1" '{"transfer_number":"+12125550188","fallback_number":"+19005550123"}')" = FALLBACK_NUMBER_NOT_ALLOWED ] && ok "routing save: a premium fallback number is refused" || bad "routing premium fallback"
[ "$(save "$B1" '{"transfer_number":"+18765550123"}')" = TRANSFER_NUMBER_NOT_ALLOWED ] && ok "routing save: a Jamaica (+1 876) number is refused" || bad "routing 876"
R=$(save "$B1" '{"transfer_number":"(212) 555-0188","fallback_number":"+13125550199"}'); [ "$(rules "$C1" transfer_number)/$(rules "$C1" fallback_number)" = "+12125550188/+13125550199" ] \
  && ok "routing save: US numbers are saved" || bad "routing US: $R"
dw() { q "update public.ai_agent_configs set escalation_rules = escalation_rules || '$2'::jsonb where id = '$1' returning id"; }
[ "$(dw "$C1" '{"transfer_number":"+8821234567"}')" = TRANSFER_NUMBER_NOT_ALLOWED ] && ok "a direct write (the setup wizard's service role sync) is refused too" || bad "direct write"
[ "$(dw "$C1" '{"transfer_to":{"phone":"+19005550000"}}')" = TRANSFER_NUMBER_NOT_ALLOWED ] && ok "the older transfer_to.phone key is checked too" || bad "transfer_to"
[ "$(q "insert into public.ai_agent_configs (agent_id, escalation_rules) values ('$A1', '{\"fallback_number\":\"+447911123456\"}'::jsonb) returning id")" = FALLBACK_NUMBER_NOT_ALLOWED ] && ok "a new receptionist can't start with one" || bad "insert"
# ---- existing rows are untouched (DB-5) and keep working until a person changes them
[ "$(rules "$C2" transfer_number)/$(rules "$C2" fallback_number)" = "+18765550123/+19005550123" ] && ok "saved numbers that predate the rule are not changed" || bad "existing changed"
[ "$(dw "$C2" '{"transfer_open_hours_only":false}')" = "$C2" ] && ok "other routing changes on that receptionist still save (its numbers unchanged)" || bad "existing other edit"
[ "$(dw "$C2" '{"transfer_number":"+12125550111"}')" = "$C2" ] && [ "$(dw "$C2" '{"transfer_number":"+18765550123"}')" = TRANSFER_NUMBER_NOT_ALLOWED ] \
  && ok "once changed to a US number, the old one can't be put back" || bad "existing replaced"
[ "$(q "select prosecdef::text || array_to_string(proconfig, ',') from pg_proc where proname = 'zella_agent_routing_guard'")" = "truesearch_path=public" ] && ok "the guard pins its search path" || bad "guard definition"

# ---- the edge function's check (us_number.ts) gives the same answer as the database for every area code
if command -v deno > /dev/null && [ -f "$TS" ]; then
  EDGE=$(deno eval "import { usDestinationProblem } from 'file://$TS'; const out = []; for (let a = 100; a <= 999; a++) out.push(a + ':' + (usDestinationProblem('+1' + a + '5550123') ?? 'ok')); out.push('976:' + (usDestinationProblem('+12129765555') ?? 'ok')); out.push('intl:' + (usDestinationProblem('+447911123456') ?? 'ok')); console.log(out.join(','))" 2>&1)
  DBS=$(q "select string_agg(a || ':' || coalesce(public.zella_us_destination_problem('+1' || a || '5550123'), 'ok'), ',' order by a) || ',976:' || coalesce(public.zella_us_destination_problem('+12129765555'), 'ok') || ',intl:' || coalesce(public.zella_us_destination_problem('+447911123456'), 'ok') from generate_series(100, 999) a")
  [ "$EDGE" = "$DBS" ] && ok "the edge check and the database agree on all 900 area codes, the 976 exchange and an international number" || bad "edge and database disagree: $(diff <(echo "$EDGE" | tr ',' '\n') <(echo "$DBS" | tr ',' '\n') | head -5)"
else bad "deno or $TS missing"; fi

echo "$fails failed"; [ $fails -eq 0 ]
