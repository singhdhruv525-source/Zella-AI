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
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "${ZPG_HOST:-/var/lib/postgresql/zella-sec}" "${ZPG_PORT:-55433}" "$DB" || exit 1   # its own database: never another server's, never the shared template
. "$REPO/tests/lib/own_state.sh" zella_transfer_numbers_us   # applied (sql/MANIFEST): the state before it, then production now
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
q() { "${P[@]}" -c "$1" 2>&1 | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\|NOTICE\)' | head -1; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_transfer_numbers_us.sql"; RB="$REPO/sql/rollback/zella_transfer_numbers_us_rollback.sql"
TS="$REPO/web/supabase/functions/owner-provision-business/us_number.ts"
PROD="md5(pg_get_functiondef('public.zella_config_migration_preview(uuid)'::regprocedure)) = 'd26eb557c9c7eba9aad6b88051f0316b' and md5(pg_get_functiondef('public.zella_admin_routing_save(uuid,jsonb,text)'::regprocedure)) = '481212ddb7e82c833347b276ae5110cd' and md5(pg_get_functiondef('public.zella_transfer_destination(text,text,text,text)'::regprocedure)) = 'fdf4a4dabb2e55b1d82237c6be2deb9f' and md5(pg_get_functiondef('public.zella_config_migration_apply(uuid)'::regprocedure)) = '0e3657452f967fca3d57aae6a31043e5'"
# the last part: zella_normalize_e164 (inbound number matching, number registration, on call phones) is production's,
# applied or not; the US only rule is zella_us_e164, for transfer and fallback numbers only
state() { echo "$(q "select count(*) from pg_proc where proname in ('zella_us_destination_problem','zella_agent_routing_guard','zella_us_e164')")/$(q "select count(*) from pg_trigger where tgname = 'zella_agent_routing_guard_trg'")/$(q "select $PROD")/$(q "select md5(pg_get_functiondef('public.zella_normalize_e164(text)'::regprocedure)) = '2eeb6a25cf52c4e5472789792ced71e0'")"; }

# a business with a receptionist, and one whose saved numbers predate the rule (a Jamaica number, a premium number):
# written past the rule's trigger, as production could have held them
B1=$(q "insert into public.businesses (name, onboarding_status) values ('Route Co', 'active') returning id")
A1=$(q "insert into public.ai_agents (business_id, name, agent_type, status, channels, is_default) values ('$B1', 'AI Receptionist', 'receptionist', 'disabled', '{}', true) returning id")
C1=$(q "insert into public.ai_agent_configs (agent_id, escalation_rules) values ('$A1', '{}'::jsonb) returning id")
B2=$(q "insert into public.businesses (name, onboarding_status) values ('Old Route Co', 'active') returning id")
A2=$(q "insert into public.ai_agents (business_id, name, agent_type, status, channels, is_default) values ('$B2', 'AI Receptionist', 'receptionist', 'disabled', '{}', true) returning id")
C2=$(q "insert into public.ai_agent_configs (agent_id, escalation_rules) values ('$A2', '{}'::jsonb) returning id")
q "set session_replication_role = replica; update public.ai_agent_configs set escalation_rules = '{\"transfer_number\":\"+18765550123\",\"fallback_number\":\"+19005550123\"}'::jsonb where id = '$C2'" > /dev/null
# and one that holds its transfer number in the older transfer_to.phone key (a Jamaica number)
B3=$(q "insert into public.businesses (name, onboarding_status) values ('Legacy Route Co', 'active') returning id")
A3=$(q "insert into public.ai_agents (business_id, name, agent_type, status, channels, is_default) values ('$B3', 'AI Receptionist', 'receptionist', 'disabled', '{}', true) returning id")
C3=$(q "insert into public.ai_agent_configs (agent_id, escalation_rules) values ('$A3', '{}'::jsonb) returning id")
q "set session_replication_role = replica; update public.ai_agent_configs set escalation_rules = '{\"transfer_to\":{\"phone\":\"+18765550177\"}}'::jsonb where id = '$C3'" > /dev/null

if ! zown_now; then
if [ -z "${BEFORE:-}" ]; then
  [ "$(state)" = 0/0/t/t ] || bad "a clean database to start with: $(state)"
  OUT=$("${P[@]}" -f "$F" 2>&1) && [ "$(state)" = 3/1/f/t ] && ok "applies (check function, US normalizer, guard, trigger; zella_normalize_e164 untouched)" || { bad "apply: $(echo "$OUT" | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
  grep -q "receptionists whose saved transfer or fallback number this rule would refuse: 2" <<< "$OUT" && ok "applying reports how many saved numbers the rule would refuse (2: Old Route Co and Legacy Route Co), without the numbers" || bad "notice: $OUT"
  "${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = 3/1/f/t ] && ok "applies twice" || bad "second apply"
  "${P[@]}" -f "$RB" > /dev/null && [ "$(state)" = 0/0/t/t ] && ok "rollback removes all of it and restores the replaced functions exactly" || bad "rollback: $(state)"
  "${P[@]}" -f "$RB" > /dev/null && [ "$(state)" = 0/0/t/t ] && ok "rollback runs twice" || bad "second rollback"
  [ "$(q "select count(*) from pg_proc where proname in ('zella_nanp_digits','zella_nanp_area_not_us','zella_us_e164','zella_us_destination_problem')")" = 0 ] \
    && ok "rollback leaves the grants as before: the helpers it added are gone, with their grants" || bad "rollback helpers left"
  q "create function public.zella_us_destination_problem(p_number text) returns text language sql as \$\$ select null::text \$\$" > /dev/null
  [ "$(q "$(cat "$F")")" = VERSION_MISMATCH ] && ok "refuses when a different zella_us_destination_problem exists" || bad "version guard"
  q "drop function public.zella_us_destination_problem(text)" > /dev/null
  "${P[@]}" -f "$F" > /dev/null 2>&1 || { bad "re-apply"; exit 1; }
fi
fi

# ---- the rule itself
prob() { q "select coalesce(public.zella_us_destination_problem('$1'), 'ok')"; }
for n in "+12125550123" "(212) 555-0123" "+1 (212) 555-0123" "2125550123" "1-212-555-0123" "+18005550123" "+17875550123" "+13405550123" "+16715550123"; do
  [ "$(prob "$n")" = ok ] && ok "allowed: $n (US, toll free, Puerto Rico, US Virgin Islands, Guam)" || bad "should allow $n: $(prob "$n")"
done
for n in "+19005550123:PREMIUM" "+12129765555:PREMIUM" "+19765550123:PREMIUM" "+447911123456:INTERNATIONAL" "+8821234567:INTERNATIONAL" "+525512345678:INTERNATIONAL" \
         "+18765550123:NOT_US" "+18095550123:NOT_US" "+14165550123:NOT_US" "+16045550123:NOT_US" "+12425550123:NOT_US" "+14415550123:NOT_US" \
         "+12115550123:NOT_A_NUMBER" "+11235550123:NOT_A_NUMBER" "(+33) 12345678:NOT_A_NUMBER" "1+212 555 0123:NOT_A_NUMBER" "+1 212+555 0123:NOT_A_NUMBER" "+12120550123:NOT_A_NUMBER" "12345:NOT_A_NUMBER" "call me:NOT_A_NUMBER"; do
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

# ---- L8: zella_us_e164 accepts valid US numbers only; it never turns another country's number into a US one
norm() { q "select coalesce(public.zella_us_e164('$1'), 'refused')"; }
for n in "+33 12345678:refused" "+3312345678:refused" "(+33) 12345678:refused" "+44 (79) 1112 3456:refused" "1+3312345678:refused" "+447911123456:refused" \
         "+14165550123:refused" "+12115550123:refused" "+12120550123:refused" \
         "+1 (212) 555-0123:+12125550123" "(212) 555-0123:+12125550123" "12125550123:+12125550123" "+18005550123:+18005550123" "+19005550123:+19005550123"; do
  [ "$(norm "${n%%:*}")" = "${n#*:}" ] && ok "US normalize: ${n%%:*} -> ${n#*:}" || bad "US normalize ${n%%:*}: $(norm "${n%%:*}"), wanted ${n#*:}"
done
# surrounding whitespace (a pasted tab or newline) never hides a country code
[ "$(q "select coalesce(public.zella_us_destination_problem(E'\\t+33 12345678'), 'ok')")" = INTERNATIONAL ] && [ "$(q "select coalesce(public.zella_us_e164(E'\\t+33 12345678'), 'refused')")" = refused ] \
  && [ "$(q "select coalesce(public.zella_us_e164(E'\\n +33 12345678\\t'), 'refused')")" = refused ] && ok "a leading tab or newline before +33 is still refused (not read as +1 331 234 5678)" || bad "tab +33: $(q "select public.zella_us_e164(E'\\t+33 12345678')")"
[ "$(q "select public.zella_us_e164(E'\\t(212) 555-0123\\n')")" = "+12125550123" ] && [ "$(q "select coalesce(public.zella_us_destination_problem(E'\\t(212) 555-0123'), 'ok')")" = ok ] \
  && ok "a US number with surrounding whitespace is still valid" || bad "tab US"
[ "$(save "$B1" '{"transfer_number":"+33 12345678"}')" = INVALID_TRANSFER_NUMBER ] && [ "$(rules "$C1" transfer_number)" = "+12125550188" ] \
  && ok "routing save: +33 12345678 is refused with a code (it used to be saved as +1 331 234 5678)" || bad "routing +33: $(save "$B1" '{"transfer_number":"+33 12345678"}') $(rules "$C1" transfer_number)"
[ "$(save "$B1" '{"transfer_number":"(+33) 12345678"}')" = INVALID_TRANSFER_NUMBER ] && [ "$(rules "$C1" transfer_number)" = "+12125550188" ] \
  && ok "routing save: (+33) 12345678, a plus sign inside the formatting, is refused (not saved as +1 331 234 5678)" || bad "routing (+33): $(save "$B1" '{"transfer_number":"(+33) 12345678"}') $(rules "$C1" transfer_number)"
[ "$(save "$B1" '{"fallback_number":"+3312345678","transfer_number":"+12125550188"}')" = INVALID_FALLBACK_NUMBER ] && ok "routing save: the fallback too" || bad "routing fallback +33"
[ "$(save "$B1" '{"transfer_number":"+1 (212) 555-0177","fallback_number":"+13125550199"}')" = "$B1" ] && [ "$(rules "$C1" transfer_number)" = "+12125550177" ] \
  && ok "routing save: +1 (212) 555-0177 is saved as +12125550177" || bad "routing +1 (212): $(rules "$C1" transfer_number)"

# ---- only transfer and fallback numbers: inbound number matching, number registration and on call phones keep
# production's zella_normalize_e164 (the review of #175: L8 covered outbound destinations only)
for n in "+33 12345678:+13312345678" "+14165550123:+14165550123" "+15550001000:+15550001000" "(555) 020-0001:+15550200001" "+447911123456:+447911123456"; do
  [ "$(q "select coalesce(public.zella_normalize_e164('${n%%:*}'), 'refused')")" = "${n#*:}" ] && ok "zella_normalize_e164 as in production: ${n%%:*} -> ${n#*:}" || bad "normalize ${n%%:*}: $(q "select public.zella_normalize_e164('${n%%:*}')")"
done
B4=$(q "insert into public.businesses (name, onboarding_status) values ('Inbound Co', 'active') returning id")
q "insert into public.business_phone_numbers (business_id, e164, vapi_phone_number_id) values ('$B4', '+15550001000', null), ('$B4', '+14165550100', null)" > /dev/null
q "insert into public.business_phone_numbers (business_id, e164, vapi_phone_number_id, status) values ('$B4', '+15550001999', null, 'paused')" > /dev/null
[ "$(q "select public.zella_business_for_number('+15550001000', null, null)")" = "$B4" ] && [ "$(q "select public.zella_business_for_number('+14165550100', null, null)")" = "$B4" ] \
  && ok "inbound: registered numbers that matched before (+1 555 000 1000, a Canadian +1 416) still find their business" || bad "inbound match: $(q "select public.zella_business_for_number('+15550001000', null, null)")"
[ "$(q "select coalesce(public.zella_business_for_number('+15550001999', null, '$B1')::text, 'none')")" = none ] \
  && ok "inbound: a paused registered number still blocks the fallback business" || bad "inbound paused fallback: $(q "select public.zella_business_for_number('+15550001999', null, '$B1')")"
RN=$(q "select public.zella_register_phone_number('$B1', '+14165550133', null, null)")
[ "$(q "select e164 from public.business_phone_numbers where id = '$RN'")" = "+14165550133" ] \
  && ok "registering a Zella Voice number works as in production (a Canadian +1 416 number registers)" || bad "register: $RN"
# on call: a closed business (a closure today), a shift for a staff member whose phone production accepts
q "insert into public.business_closures (business_id, starts_on, ends_on, label) values ('$B4', (now() at time zone 'America/New_York')::date, (now() at time zone 'America/New_York')::date, 'Test holiday')" > /dev/null
A4=$(q "insert into public.ai_agents (business_id, name, agent_type, status, channels, is_default) values ('$B4', 'AI Receptionist', 'receptionist', 'disabled', '{}', true) returning id")
q "insert into public.ai_agent_configs (agent_id, escalation_rules) values ('$A4', '{\"transfer_number\":\"+12125550101\"}'::jsonb)" > /dev/null
S4=$(q "set session_replication_role = replica; insert into public.staff_members (business_id, name, phone, is_active) values ('$B4', 'Sam', '(555) 020-0001', true) returning id")
S5=$(q "set session_replication_role = replica; insert into public.staff_members (business_id, name, phone, is_active) values ('$B4', 'Robin', '+14165550144', true) returning id")
q "insert into auth.users (id, email, invited_at) values ('${U}4','owner@inbound.test',now())" > /dev/null
q "insert into public.business_members (business_id, user_id, role, status) values ('$B4', '${U}4', 'owner', 'active')" > /dev/null
q "insert into public.on_call_settings (business_id, enabled, scope) values ('$B4', true, 'after_hours')" > /dev/null
own() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '${U}4', 'role', 'authenticated')::text, true);
  set local role authenticated; $1; commit;" 2>&1 | grep -v '^{"sub"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | head -1; }
SH=$(own "select public.zella_on_call_save('$B4', jsonb_build_object('staff_id', '$S4', 'kind', 'cover', 'starts_at', now() - interval '1 hour', 'ends_at', now() + interval '1 hour'))")
[[ "$SH" =~ ^[0-9a-f-]{36}$ ]] && [ "$(own "select public.zella_on_call_save('$B4', jsonb_build_object('id', '$SH', 'staff_id', '$S4', 'kind', 'cover', 'starts_at', now() - interval '1 hour', 'ends_at', now() + interval '2 hour'))")" = "$SH" ] \
  && ok "on call: a shift for a staff phone production accepts ((555) 020-0001) saves, and saves again unchanged" || bad "on call save: $SH"
TD=$(q "select public.zella_transfer_destination(null, '+15550001000', null, null)::text")
[ "$(q "select ('$TD'::jsonb ->> 'number') || '/' || ('$TD'::jsonb ->> 'on_call')")" = "+15550200001/true" ] \
  && ok "on call: after hours the call is handed to the on call phone, as before" || bad "on call hand off: $TD"
[ "$(own "select public.zella_on_call_save('$B4', jsonb_build_object('id', '$SH', 'staff_id', '$S5', 'kind', 'cover', 'starts_at', now() - interval '1 hour', 'ends_at', now() + interval '2 hour'))")" = "$SH" ] \
  && [ "$(q "select public.zella_transfer_destination(null, '+15550001000', null, null) ->> 'number'")" = "+14165550144" ] \
  && ok "on call: a Canadian on call phone saves and is handed the call, as before (on call policy is the owner's follow up)" || bad "on call canadian: $(q "select public.zella_transfer_destination(null, '+15550001000', null, null)")"
# L8 still holds at call time for a saved transfer number: Legacy Route Co's Jamaica number is not dialed
q "insert into public.business_phone_numbers (business_id, e164) values ('$B3', '+12125550900')" > /dev/null
[ "$(q "select public.zella_transfer_destination(null, '+12125550900', null, null) ->> 'reason'")" = no_valid_number ] \
  && ok "call time: a saved non-US transfer number is not dialed (no_valid_number, L8)" || bad "call time L8: $(q "select public.zella_transfer_destination(null, '+12125550900', null, null)")"
[ "$(q "select position('zella_us_e164' in pg_get_functiondef('public.zella_config_migration_apply(uuid)'::regprocedure)) > 0")" = t ] \
  && ok "the setup migration applies a setup transfer number through the US check" || bad "apply uses zella_us_e164"
[ "$(q "select position('not a valid US phone number' in pg_get_functiondef('public.zella_config_migration_preview(uuid)'::regprocedure)) > 0")" = t ] \
  && ok "the setup migration preview says the number isn't a valid US phone number" || bad "preview words"
[ "$(rules "$C2" fallback_number)" = "+19005550123" ] && ok "L8 leaves saved numbers as they are" || bad "L8 changed rows"

# ---- SEC-6: the helpers are not callable by anyone signed in or signed out; the security definer callers (routing
# save, the routing guard, the setup migration, zella_transfer_destination) run as their owner and need no grant
for f in "zella_nanp_digits(text)" "zella_nanp_area_not_us(text)" "zella_us_e164(text)" "zella_us_destination_problem(text)"; do
  [ "$(q "select has_function_privilege('anon', 'public.$f', 'execute')::text || has_function_privilege('authenticated', 'public.$f', 'execute')::text || has_function_privilege('service_role', 'public.$f', 'execute')::text || coalesce((select bool_or(a.grantee = 0) from pg_proc p, aclexplode(p.proacl) a where p.oid = 'public.$f'::regprocedure and a.privilege_type = 'EXECUTE'), false)::text")" = falsefalsetruefalse ] \
    && ok "SEC-6: $f is not executable by public, anon or authenticated (service_role only)" || bad "grants on $f: $(q "select proacl from pg_proc where oid = 'public.$f'::regprocedure")"
done
[ "$("${P[@]}" -c "set role anon; select public.zella_nanp_digits('2125550123')" 2>&1 | grep -o 'permission denied' | head -1)" = "permission denied" ] \
  && [ "$("${P[@]}" -c "set role anon; select public.zella_nanp_area_not_us('416')" 2>&1 | grep -o 'permission denied' | head -1)" = "permission denied" ] \
  && ok "SEC-6: anon calling either helper is refused (permission denied)" || bad "anon can call a helper"
# the paths that use them still work for a signed in admin and at call time, through their security definer callers
[ "$(save "$B1" '{"transfer_number":"(212) 555-0166","fallback_number":"+13125550199"}')" = "$B1" ] && [ "$(rules "$C1" transfer_number)" = "+12125550166" ] \
  && [ "$(save "$B1" '{"transfer_number":"+14165550123"}')" = INVALID_TRANSFER_NUMBER ] \
  && ok "after the revoke: a signed in admin's routing save still normalizes a US number and refuses a Canadian one" || bad "routing after revoke: $(save "$B1" '{"transfer_number":"(212) 555-0166"}')"
SR=$("${P[@]}" -c "set role service_role; update public.ai_agent_configs set escalation_rules = escalation_rules || '{\"transfer_number\":\"+447911123456\"}'::jsonb where id = '$C1' returning id" 2>&1 | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | head -1)
[ "$SR" = TRANSFER_NUMBER_NOT_ALLOWED ] && ok "after the revoke: the routing guard still runs for a service role writer (the setup wizard's sync)" || bad "guard as service_role: $SR"
q "insert into public.business_phone_numbers (business_id, e164) values ('$B1', '+12125550901')" > /dev/null
TD1=$("${P[@]}" -c "set role service_role; select public.zella_transfer_destination(null, '+12125550901', null, null)::text" 2>&1 | head -1)
[ "$(q "select ('$TD1'::jsonb ->> 'ok') || '/' || ('$TD1'::jsonb ->> 'number')")" = "true/+12125550166" ] \
  && ok "after the revoke: zella_transfer_destination, called as service_role (the voice edge function), still returns the US transfer number" || bad "transfer as service_role: $TD1"

# ---- the edge function's check (us_number.ts) gives the same answer as the database for every area code
if command -v deno > /dev/null && [ -f "$TS" ]; then
  EDGE=$(deno eval "import { usDestinationProblem } from 'file://$TS'; const out = []; for (let a = 100; a <= 999; a++) out.push(a + ':' + (usDestinationProblem('+1' + a + '5550123') ?? 'ok')); out.push('976:' + (usDestinationProblem('+12129765555') ?? 'ok')); out.push('intl:' + (usDestinationProblem('+447911123456') ?? 'ok')); console.log(out.join(','))" 2>&1)
  DBS=$(q "select string_agg(a || ':' || coalesce(public.zella_us_destination_problem('+1' || a || '5550123'), 'ok'), ',' order by a) || ',976:' || coalesce(public.zella_us_destination_problem('+12129765555'), 'ok') || ',intl:' || coalesce(public.zella_us_destination_problem('+447911123456'), 'ok') from generate_series(100, 999) a")
  [ "$EDGE" = "$DBS" ] && ok "the edge check and the database agree on all 900 area codes, the 976 exchange and an international number" || bad "edge and database disagree: $(diff <(echo "$EDGE" | tr ',' '\n') <(echo "$DBS" | tr ',' '\n') | head -5)"
else bad "deno or $TS missing"; fi

echo "$fails failed"; [ $fails -eq 0 ]
