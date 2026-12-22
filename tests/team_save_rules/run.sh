#!/usr/bin/env bash
# sql/zella_team_save_rules.sql (Create Business, the team step, D-308) on an ISOLATED copy of production's structure
# (never production; QA-1). Test data only (SEC-4). Nothing is called, sent or switched on.
# Checks:
#   - before the file, a person with a name over 120 characters, a role over 80, a phone that isn't a US number (Canada,
#     typed with spaces) or an email that isn't one is saved, by the team save and by a direct write to the table
#     (these checks must fail);
#   - after it, each is refused with a stable code (DB-12), saving nothing, and the team save names the refused entry's
#     place in the list (the error's detail);
#   - the save switches off only members the screen knew about ("known"): one added in the CRM after the screen loaded
#     stays on, absent or empty known switches nobody off, a known entry that isn't a UUID is INVALID_INPUT (these must
#     fail before the file), and a known member left off the list is switched off;
#   - a good team saves; empty role, phone and email save; a value saved before the rule stays while it isn't changed;
#     switching a person off still works; the rule's function isn't callable by signed in users or the public;
#   - applies twice; the rollback restores the save exactly, drops the rule and runs twice.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
ZSFX="$$_$RANDOM"; DB=${DB:-ztsr_$ZSFX}
. "$REPO/tests/lib/own_state.sh" zella_team_save_rules   # applied (sql/MANIFEST): the state before it, then production now
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-ztsr_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
zclaim_build ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build"; ZCLAIM_STATUS=1; exit 1; }
FILE="$REPO/sql/zella_team_save_rules.sql"; RB="$REPO/sql/rollback/zella_team_save_rules_rollback.sql"
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
chk() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (got '$2', want '$3')"; fi; }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1" 2>&1; }
code() { sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\|{"role"\)' | grep . | head -1; }
srv() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', '{\"role\":\"service_role\"}', true); set local role service_role; $1; commit;" 2>&1; }
save_def() { q "select md5(pg_get_functiondef('public.zella_setup_save_team(uuid, uuid, jsonb, jsonb)'::regprocedure))"; }

U=e9500000-0000-4000-8000-00000000000
q "insert into auth.users (id, email, invited_at) values ('${U}1', 'ops@teamrules.test', now());
   insert into public.platform_admins (user_id, role) values ('${U}1', 'zella_owner') on conflict do nothing;
   insert into public.profiles (id) values ('${U}1') on conflict do nothing" > /dev/null || { echo "FAIL users"; ZCLAIM_STATUS=1; exit 1; }
CTX="'{\"ip\":\"203.0.113.7\",\"user_agent\":\"team-rules-test\"}'::jsonb"
A=$(q "insert into public.businesses (name, industry_id, onboarding_status, timezone) values ('Example Team Rules Salon', (select id from public.industries where slug = 'plumbing'), 'business_info', 'America/Chicago') returning id" | head -1)
[[ "$A" =~ ^[0-9a-f-]{36}$ ]] || { echo "FAIL setup ($A)"; ZCLAIM_STATUS=1; exit 1; }
DAYS='["sunday","monday","tuesday","wednesday","thursday","friday","saturday"]'
# team: a JSON list of people, and optionally "known" (the ids of the active members the screen loaded; absent when not
# given); answers the save's code (or "saved"), and with "detail" the refusal's detail line
team() { local k=""; [ -n "${2:-}" ] && k=", 'known', '$2'::jsonb"
  srv "select public.zella_setup_save_team('${U}1', '$A', jsonb_build_object('team', '$1'::jsonb, 'colors', '[\"#3c6e8a\"]'::jsonb, 'days', '$DAYS'::jsonb$k), $CTX) ->> 'team'"; }
saved() { local out; out=$(team "$1" "${2:-}"); if echo "$out" | grep -q '^ERROR'; then echo "$out" | code; else echo saved; fi; }
detail() { team "$1" "${2:-}" | sed -n 's/^DETAIL: *//p' | head -1; }
is_on() { q "select is_active from public.staff_members where id = '$1'"; }
active() { q "select count(*) from public.staff_members where business_id = '$A' and is_active"; }
direct() { local out; out=$("${P[@]}" -c "$1" 2>&1); if [[ "$out" == *ERROR* ]]; then echo "$out" | code; else echo "written"; fi; }
LONG=$(printf 'n%.0s' $(seq 1 121)); ROLE=$(printf 'r%.0s' $(seq 1 81))
GOOD='{"name":"Maria Lopez","title":"Senior stylist","phone":"+15125550142","email":"maria@example.com"}'
# a person written before the rule, with a phone the rule refuses (production has none: read only, 15 Dec 2026): straight
# into the table, past the rule, as such a row would be there
old_row() { "${P[@]}" -c "set client_min_messages = warning" -c "set session_replication_role = replica" -c "$1" 2>&1; }
OLD=$(old_row "insert into public.staff_members (business_id, name, phone, is_active) values ('$A', 'Example Older Person', '+442071234567', true) returning id" | head -1)

refusals() {   # each must FAIL before the file and PASS after it
  local n; n=$(active)
  chk "$1: a name over 120 characters is refused" "$(saved "[{\"name\":\"$LONG\"}]")" "STAFF_NAME_TOO_LONG"
  chk "$1: a role over 80 characters is refused" "$(saved "[{\"name\":\"Jordan Lee\",\"title\":\"$ROLE\"}]")" "STAFF_ROLE_TOO_LONG"
  chk "$1: a Canadian phone is refused" "$(saved '[{"name":"Sam Patel","phone":"+14165550199"}]')" "STAFF_PHONE_NOT_US"
  chk "$1: a phone typed with spaces is refused (it is saved as +1 and ten digits)" "$(saved '[{"name":"Sam Patel","phone":"(512) 555 0147"}]')" "STAFF_PHONE_NOT_US"
  chk "$1: a premium 900 phone is refused" "$(saved '[{"name":"Sam Patel","phone":"+19005550100"}]')" "STAFF_PHONE_NOT_US"
  chk "$1: an email that isn't one is refused" "$(saved '[{"name":"Sam Patel","email":"not-an-email"}]')" "STAFF_EMAIL_INVALID"
  chk "$1: the refusal names the second person (place 1)" "$(detail "[$GOOD,{\"name\":\"Sam Patel\",\"phone\":\"+14165550199\"}]")" "1"
  chk "$1: a refused save saved nobody" "$(active)" "$n"
  chk "$1: a direct write to the table follows the rule too (the CRM)" "$(direct "insert into public.staff_members (business_id, name, email) values ('$A', 'Direct Person', 'nope')")" "STAFF_EMAIL_INVALID"
  # only tabs and new lines is no name either (CodeAnt on #840: btrim alone trims spaces only)
  chk "$1: a name of only tabs and new lines is refused (a direct write too)" "$(direct "insert into public.staff_members (business_id, name) values ('$A', E'\\t\\n')")" "STAFF_NAME_REQUIRED"
  chk "$1: a direct change to a refused phone is refused" "$(direct "update public.staff_members set phone = '+14165550199' where id = '$OLD'")" "STAFF_PHONE_NOT_US"
  # PostgreSQL reads E'\v' as a plain v, so the trim set must name the vertical tab as E'\x0b' (CodeAnt on #840,
  # 4935352186): a name of only vertical tabs is no name, and trailing v letters count towards the 120
  chk "$1: a name of only vertical tabs is refused (a direct write)" "$(direct "insert into public.staff_members (business_id, name) values ('$A', E'\\x0b\\x0b')")" "STAFF_NAME_REQUIRED"
  chk "$1: a name over 120 characters that ends in v is refused" "$(saved "[{\"name\":\"${LONG:0:118}vvv\"}]")" "STAFF_NAME_TOO_LONG"
  q "delete from public.staff_members where business_id = '$A' and id <> '$OLD'" > /dev/null; old_row "update public.staff_members set is_active = true, phone = '+442071234567' where id = '$OLD'" > /dev/null
}
keeps() {   # must PASS before and after
  chk "$1: a good team saves" "$(saved "[$GOOD,{\"name\":\"Jordan Lee\",\"title\":\"Colorist\",\"email\":\"jordan@example.com\"}]" "[\"$OLD\"]")" "saved"
  chk "$1: with two people (the older one, known to the screen and left off the list, switched off)" "$(active)" "2"
  chk "$1: an empty role, phone and email save" "$(saved '[{"name":"Sam Patel","title":"","phone":"","email":""}]')" "saved"
  # a member the screen loaded and left off the list is switched off (CodeAnt on #840, 4934469599)
  q "update public.staff_members set is_active = true where id = '$OLD'" > /dev/null
  chk "$1: a member in known but left off the team is switched off" "$(saved '[]' "[\"$OLD\"]")$(is_on "$OLD")" "savedf"
  q "update public.staff_members set is_active = true where id = '$OLD'" > /dev/null
  chk "$1: a phone saved before the rule stays while only the name changes" "$(direct "update public.staff_members set name = 'Example Older Person Two' where id = '$OLD'")" "written"
  chk "$1: and when the save keeps it unchanged" "$(saved "[{\"id\":\"$OLD\",\"name\":\"Example Older Person\",\"phone\":\"+442071234567\"}]")" "saved"
  # a person named v (or Bev) is a name, never trimmed away (CodeAnt on #840, 4935352186: E'\v' is a plain v)
  q "update public.staff_members set is_active = true where id = '$OLD'" > /dev/null
  chk "$1: a person named v is saved by the team save" "$(saved '[{"name":"v"}]')$(q "select count(*) from public.staff_members where business_id = '$A' and is_active and name = 'v'")" "saved1"
  chk "$1: and by a direct write" "$(direct "insert into public.staff_members (business_id, name) values ('$A', 'v')")" "written"
  chk "$1: switching a person off still works" "$(direct "update public.staff_members set is_active = false where id = '$OLD'")" "written"
  q "delete from public.staff_members where business_id = '$A' and id <> '$OLD'" > /dev/null; old_row "update public.staff_members set is_active = true, phone = '+442071234567' where id = '$OLD'" > /dev/null
}
# CodeAnt on #840 (4934469599): the save switches off only members the screen knew about ("known"); a member added in
# the CRM after the screen loaded its list stays on. Each must FAIL before the file and PASS after it.
knowns() {
  local crm
  crm=$(q "insert into public.staff_members (business_id, name, is_active) values ('$A', 'Example CRM Person', true) returning id" | head -1)
  chk "$1: a member added in the CRM after the screen loaded stays on" "$(saved "[{\"id\":\"$OLD\",\"name\":\"Example Older Person\",\"phone\":\"+442071234567\"}]" "[\"$OLD\"]")$(is_on "$crm")$(is_on "$OLD")" "savedtt"
  chk "$1: with no known list, nobody is switched off" "$(saved '[]')$(is_on "$crm")$(is_on "$OLD")" "savedtt"
  chk "$1: with an empty known list, nobody is switched off" "$(saved '[]' '[]')$(is_on "$crm")$(is_on "$OLD")" "savedtt"
  chk "$1: a known entry that isn't a UUID is refused" "$(saved '[]' '["nope"]')" "INVALID_INPUT"
  chk "$1: and the refusal says why" "$(detail '[]' '["nope"]')" "a known member is not a UUID"
  chk "$1: a known list that isn't a list is refused" "$(saved '[]' "\"$OLD\"")" "INVALID_INPUT"
  chk "$1: a refused save switched nobody off" "$(is_on "$crm")$(is_on "$OLD")" "tt"
  # CodeAnt on #840 (teamStep.js knownIds): the screen loads every active member, so known covers more than 50; a
  # member past the 50th that the admin removed is switched off, and one added in the CRM since stays on
  local many keep far
  many=$(q "insert into public.staff_members (business_id, name, sort_order, is_active)
            select '$A', 'Example Member ' || lpad(i::text, 2, '0'), i, true from generate_series(1, 60) i returning id" | paste -sd, -)
  keep=$(q "select jsonb_agg(jsonb_build_object('id', id, 'name', name) order by sort_order) from public.staff_members
            where business_id = '$A' and name like 'Example Member %' and sort_order <= 50")
  far=$(q "select id from public.staff_members where business_id = '$A' and name = 'Example Member 55'")
  chk "$1: with 60 loaded, a member past the 50th left off the list is switched off, a CRM one stays on" \
    "$(saved "$keep" "[\"$OLD\",\"${many//,/\",\"}\"]")$(is_on "$far")$(is_on "$crm")$(active)" "savedft51"
  chk "$1: a known list over 1000 is refused" "$(saved '[]' "$(q "select jsonb_agg('$OLD'::text) from generate_series(1, 1001)")")" "INVALID_INPUT"
  q "delete from public.staff_members where business_id = '$A' and id <> '$OLD'" > /dev/null; old_row "update public.staff_members set is_active = true, phone = '+442071234567' where id = '$OLD'" > /dev/null
}

before=$(save_def)
if ! zown_now; then
echo "-- before the file (each of these must FAIL)"
out=$(refusals before); echo "$out" | sed 's/^/   /'
nb=$(echo "$out" | grep -c '^PASS' || true)
if [ "$nb" = "0" ]; then ok "every refusal check fails before the file"; else bad "$nb refusal checks passed before the file"; fi
out=$(knowns before); echo "$out" | sed 's/^/   /'
nb=$(echo "$out" | grep -c '^PASS' || true)
if [ "$nb" = "0" ]; then ok "every known check fails before the file"; else bad "$nb known checks passed before the file"; fi
keeps before
"${P[@]}" -f "$FILE" > /dev/null 2>&1 && ok "applies" || bad "applies"
"${P[@]}" -f "$FILE" > /dev/null 2>&1 && ok "applies twice" || bad "applies twice"
fi
echo "-- after the file"
refusals after
knowns after
keeps after
chk "the rule's function isn't callable by signed in users or the public" \
  "$(q "select has_function_privilege('authenticated', 'public.zella_staff_member_problem(text, text, text, text)', 'execute')::text || has_function_privilege('anon', 'public.zella_staff_member_problem(text, text, text, text)', 'execute')::text")" "falsefalse"
# a half installed rule (one of its functions missing while the save is this file's) is drift: the rollback refuses
# and changes nothing (CodeAnt on #840); the function is renamed away and back, so nothing else is touched
q "alter function public.zella_staff_member_problem(text, text, text, text) rename to zz_tsr_away" > /dev/null
if ! zown_now; then
chk "the rollback refuses a half installed rule (ROLLBACK_DRIFT)" "$("${P[@]}" -f "$RB" 2>&1 | grep -o "ERROR: *ROLLBACK_DRIFT" | head -1 | sed "s/ERROR: *//")" "ROLLBACK_DRIFT"
chk "the refused rollback changed nothing" "$(save_def)$(q "select count(*) from pg_trigger where tgname = 'zella_staff_member_rules_trg'")" "91d190239facda7a514730d38f41f12e1"
q "alter function public.zz_tsr_away(text, text, text, text) rename to zella_staff_member_problem" > /dev/null
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback runs" || bad "rollback runs"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback runs twice" || bad "rollback runs twice"
chk "rollback restores the save exactly" "$(save_def)" "$before"
chk "rollback drops the rule" "$(q "select count(*) from pg_trigger where tgname = 'zella_staff_member_rules_trg'")$(q "select count(*) from pg_proc where proname in ('zella_staff_member_problem', 'zella_staff_member_rules')")" "00"
fi
echo "team_save_rules: $fails failed"
[ "$fails" = 0 ] || ZCLAIM_STATUS=1
exit $ZCLAIM_STATUS
