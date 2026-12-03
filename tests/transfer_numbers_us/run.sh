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
state() { echo "$(q "select count(*) from pg_proc where proname in ('zella_us_destination_problem','zella_agent_routing_guard')")/$(q "select count(*) from pg_trigger where tgname = 'zella_agent_routing_guard_trg'")/$(q "select md5(pg_get_functiondef('public.zella_normalize_e164(text)'::regprocedure)) = '2eeb6a25cf52c4e5472789792ced71e0' and md5(pg_get_functiondef('public.zella_config_migration_preview(uuid)'::regprocedure)) = 'd26eb557c9c7eba9aad6b88051f0316b' and md5(pg_get_functiondef('public.zella_admin_routing_save(uuid,jsonb,text)'::regprocedure)) = '481212ddb7e82c833347b276ae5110cd'")"; }

# a business with a receptionist, and one whose saved numbers predate the rule (a Jamaica number, a premium number)
B1=$(q "insert into public.businesses (name, onboarding_status) values ('Route Co', 'active') returning id")
A1=$(q "insert into public.ai_agents (business_id, name, agent_type, status, channels, is_default) values ('$B1', 'AI Receptionist', 'receptionist', 'disabled', '{}', true) returning id")
C1=$(q "insert into public.ai_agent_configs (agent_id, escalation_rules) values ('$A1', '{}'::jsonb) returning id")
B2=$(q "insert into public.businesses (name, onboarding_status) values ('Old Route Co', 'active') returning id")
A2=$(q "insert into public.ai_agents (business_id, name, agent_type, status, channels, is_default) values ('$B2', 'AI Receptionist', 'receptionist', 'disabled', '{}', true) returning id")
C2=$(q "insert into public.ai_agent_configs (agent_id, escalation_rules) values ('$A2', '{\"transfer_number\":\"+18765550123\",\"fallback_number\":\"+19005550123\"}'::jsonb) returning id")
# and one that holds its transfer number in the older transfer_to.phone key (a Jamaica number)
B3=$(q "insert into public.businesses (name, onboarding_status) values ('Legacy Route Co', 'active') returning id")
A3=$(q "insert into public.ai_agents (business_id, name, agent_type, status, channels, is_default) values ('$B3', 'AI Receptionist', 'receptionist', 'disabled', '{}', true) returning id")
C3=$(q "insert into public.ai_agent_configs (agent_id, escalation_rules) values ('$A3', '{\"transfer_to\":{\"phone\":\"+18765550177\"}}'::jsonb) returning id")

if [ -z "${BEFORE:-}" ]; then
  [ "$(state)" = 0/0/t ] || bad "a clean database to start with: $(state)"
  OUT=$("${P[@]}" -f "$F" 2>&1) && [ "$(state)" = 2/1/f ] && ok "applies (check function, guard, trigger)" || { bad "apply: $(echo "$OUT" | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
  echo "$OUT" | grep -q "receptionists whose saved transfer or fallback number this rule would refuse: 2" && ok "applying reports how many saved numbers the rule would refuse (2: Old Route Co and Legacy Route Co), without the numbers" || bad "notice: $OUT"
  "${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = 2/1/f ] && ok "applies twice" || bad "second apply"
  "${P[@]}" -f "$RB" > /dev/null && [ "$(state)" = 0/0/t ] && ok "rollback removes all of it" || bad "rollback: $(state)"
  "${P[@]}" -f "$RB" > /dev/null && [ "$(state)" = 0/0/t ] && ok "rollback runs twice" || bad "second rollback"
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
[ "$(save "$B1" '{"transfer_number":"+447911123456","fallback_number":"+12125550188"}')" = INVALID_TRANSFER_NUMBER ] && [ -z "$(rules "$C1" transfer_number)" ] \
  && ok "routing save: an international transfer number is refused (INVALID_TRANSFER_NUMBER: not a US number, L8), nothing saved" || bad "routing intl: $(save "$B1" '{"transfer_number":"+447911123456"}')"
[ "$(save "$B1" '{"transfer_number":"+12125550188","fallback_number":"+19005550123"}')" = FALLBACK_NUMBER_NOT_ALLOWED ] && ok "routing save: a premium fallback number is refused" || bad "routing premium fallback"
[ "$(save "$B1" '{"transfer_number":"+18765550123"}')" = INVALID_TRANSFER_NUMBER ] && ok "routing save: a Jamaica (+1 876) number is refused (not a US number, L8)" || bad "routing 876"
R=$(save "$B1" '{"transfer_number":"(212) 555-0188","fallback_number":"+13125550199"}'); [ "$(rules "$C1" transfer_number)/$(rules "$C1" fallback_number)" = "+12125550188/+13125550199" ] \
  && ok "routing save: US numbers are saved" || bad "routing US: $R"
dw() { q "update public.ai_agent_configs set escalation_rules = escalation_rules || '$2'::jsonb where id = '$1' returning id"; }
[ "$(dw "$C1" '{"transfer_number":"+8821234567"}')" = TRANSFER_NUMBER_NOT_ALLOWED ] && ok "a direct write (the setup wizard's service role sync) is refused too" || bad "direct write"
[ "$(dw "$C1" '{"transfer_to":{"phone":"+19005550000"}}')" = TRANSFER_NUMBER_NOT_ALLOWED ] && ok "the older transfer_to.phone key is checked too" || bad "transfer_to"
[ "$(q "insert into public.ai_agent_configs (agent_id, escalation_rules) values ('$A1', '{\"fallback_number\":\"+447911123456\"}'::jsonb) returning id")" = FALLBACK_NUMBER_NOT_ALLOWED ] && ok "a new receptionist can't start with one" || bad "insert"
# ---- existing rows are untouched (DB-5) and keep working until a person changes them
[ "$(rules "$C2" transfer_number)/$(rules "$C2" fallback_number)" = "+18765550123/+19005550123" ] && ok "saved numbers that predate the rule are not changed" || bad "existing changed"
[ "$(dw "$C2" '{"transfer_open_hours_only":false}')" = "$C2" ] && ok "other routing changes on that receptionist still save (its numbers unchanged)" || bad "existing other edit"
# the admin's Call routing resubmits the saved numbers with every edit: unchanged ones still save, changed ones are checked
[ "$(save "$B2" '{"transfer_number":"+18765550123","fallback_number":"+19005550123","transfer_open_hours_only":true}')" = "$B2" ] \
  && [ "$(rules "$C2" transfer_number)/$(rules "$C2" fallback_number)/$(rules "$C2" transfer_open_hours_only)" = "+18765550123/+19005550123/true" ] \
  && ok "routing save: an unrelated edit saves while an unchanged saved Caribbean number is resubmitted (kept as it is)" || bad "routing unchanged: $(save "$B2" '{"transfer_number":"+18765550123","fallback_number":"+19005550123"}')"
[ "$(save "$B2" '{"transfer_number":"+18095550123","fallback_number":"+19005550123"}')" = INVALID_TRANSFER_NUMBER ] && [ "$(rules "$C2" transfer_number)" = "+18765550123" ] \
  && ok "routing save: a changed number is still checked (another Caribbean number refused, nothing saved)" || bad "routing changed caribbean"
# the older transfer_to.phone: zella_admin_routing_get shows it as the transfer number, and the form sends it back
[ "$(as "select public.zella_admin_routing_get('$B3') ->> 'transfer_number'")" = "+18765550177" ] || bad "fixture: routing_get shows the legacy phone"
[ "$(save "$B3" '{"transfer_number":"+18765550177","transfer_open_hours_only":false}')" = "$B3" ] \
  && [ "$(q "select coalesce(nullif(escalation_rules ->> 'transfer_number', ''), 'none') || '/' || (escalation_rules #>> '{transfer_to,phone}') || '/' || (escalation_rules ->> 'transfer_open_hours_only') from public.ai_agent_configs where id = '$C3'")" = "none/+18765550177/false" ] \
  && ok "routing save: an unchanged legacy transfer_to.phone saves other edits and stays where it is (not copied into transfer_number)" \
  || bad "routing legacy unchanged: $(save "$B3" '{"transfer_number":"+18765550177"}') $(q "select escalation_rules from public.ai_agent_configs where id = '$C3'")"
[ "$(save "$B3" '{"transfer_number":"+18765550199"}')" = INVALID_TRANSFER_NUMBER ] && ok "routing save: a changed number next to a legacy phone is still checked" || bad "routing legacy changed"
[ "$(save "$B2" '{"transfer_number":"+18765550123","fallback_number":"+447911123456"}')" = INVALID_FALLBACK_NUMBER ] && ok "routing save: a changed fallback next to an unchanged transfer number is checked" || bad "routing changed fallback"
[ "$(dw "$C2" '{"transfer_number":"+12125550111"}')" = "$C2" ] && [ "$(dw "$C2" '{"transfer_number":"+18765550123"}')" = TRANSFER_NUMBER_NOT_ALLOWED ] \
  && ok "once changed to a US number, the old one can't be put back" || bad "existing replaced"
[ "$(q "select prosecdef::text || array_to_string(proconfig, ',') from pg_proc where proname = 'zella_agent_routing_guard'")" = "truesearch_path=public" ] && ok "the guard pins its search path" || bad "guard definition"

# ---- L8: zella_normalize_e164 accepts valid US numbers only; it never turns another country's number into a US one
norm() { q "select coalesce(public.zella_normalize_e164('$1'), 'refused')"; }
for n in "+33 12345678:refused" "+3312345678:refused" "+447911123456:refused" "+14165550123:refused" "+12115550123:refused" "+12120550123:refused" \
         "+1 (212) 555-0123:+12125550123" "(212) 555-0123:+12125550123" "12125550123:+12125550123" "+18005550123:+18005550123" "+19005550123:+19005550123"; do
  [ "$(norm "${n%%:*}")" = "${n#*:}" ] && ok "normalize: ${n%%:*} -> ${n#*:}" || bad "normalize ${n%%:*}: $(norm "${n%%:*}"), wanted ${n#*:}"
done
# surrounding whitespace (a pasted tab or newline) never hides a country code
[ "$(q "select coalesce(public.zella_us_destination_problem(E'\\t+33 12345678'), 'ok')")" = INTERNATIONAL ] && [ "$(q "select coalesce(public.zella_normalize_e164(E'\\t+33 12345678'), 'refused')")" = refused ] \
  && [ "$(q "select coalesce(public.zella_normalize_e164(E'\\n +33 12345678\\t'), 'refused')")" = refused ] && ok "a leading tab or newline before +33 is still refused (not read as +1 331 234 5678)" || bad "tab +33: $(q "select public.zella_normalize_e164(E'\\t+33 12345678')")"
[ "$(q "select public.zella_normalize_e164(E'\\t(212) 555-0123\\n')")" = "+12125550123" ] && [ "$(q "select coalesce(public.zella_us_destination_problem(E'\\t(212) 555-0123'), 'ok')")" = ok ] \
  && ok "a US number with surrounding whitespace is still valid" || bad "tab US"
[ "$(save "$B1" '{"transfer_number":"+33 12345678"}')" = INVALID_TRANSFER_NUMBER ] && [ "$(rules "$C1" transfer_number)" = "+12125550188" ] \
  && ok "routing save: +33 12345678 is refused with a code (it used to be saved as +1 331 234 5678)" || bad "routing +33: $(save "$B1" '{"transfer_number":"+33 12345678"}') $(rules "$C1" transfer_number)"
[ "$(save "$B1" '{"fallback_number":"+3312345678","transfer_number":"+12125550188"}')" = INVALID_FALLBACK_NUMBER ] && ok "routing save: the fallback too" || bad "routing fallback +33"
[ "$(q "select public.zella_register_phone_number('$B1', '+33 12345678', null, null)")" = INVALID_NUMBER ] && ok "registering a Zella Voice number: refused with INVALID_NUMBER" || bad "register: $(q "select public.zella_register_phone_number('$B1', '+33 12345678', null, null)")"
[ "$(q "select position('not a valid US phone number' in pg_get_functiondef('public.zella_config_migration_preview(uuid)'::regprocedure)) > 0")" = t ] \
  && ok "the setup migration preview says the number isn't a valid US phone number" || bad "preview words"
[ "$(rules "$C2" fallback_number)" = "+19005550123" ] && ok "L8 leaves saved numbers as they are" || bad "L8 changed rows"

# ---- the edge function's check (us_number.ts) gives the same answer as the database for every area code
if command -v deno > /dev/null && [ -f "$TS" ]; then
  EDGE=$(deno eval "import { usDestinationProblem } from 'file://$TS'; const out = []; for (let a = 100; a <= 999; a++) out.push(a + ':' + (usDestinationProblem('+1' + a + '5550123') ?? 'ok')); out.push('976:' + (usDestinationProblem('+12129765555') ?? 'ok')); out.push('intl:' + (usDestinationProblem('+447911123456') ?? 'ok')); console.log(out.join(','))" 2>&1)
  DBS=$(q "select string_agg(a || ':' || coalesce(public.zella_us_destination_problem('+1' || a || '5550123'), 'ok'), ',' order by a) || ',976:' || coalesce(public.zella_us_destination_problem('+12129765555'), 'ok') || ',intl:' || coalesce(public.zella_us_destination_problem('+447911123456'), 'ok') from generate_series(100, 999) a")
  [ "$EDGE" = "$DBS" ] && ok "the edge check and the database agree on all 900 area codes, the 976 exchange and an international number" || bad "edge and database disagree: $(diff <(echo "$EDGE" | tr ',' '\n') <(echo "$DBS" | tr ',' '\n') | head -5)"
else bad "deno or $TS missing"; fi

echo "$fails failed"; [ $fails -eq 0 ]
