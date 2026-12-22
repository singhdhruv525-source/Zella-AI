#!/usr/bin/env bash
# sql/zella_operations_save_rules.sql (Create Business, Hours and services) on an ISOLATED copy of production's structure
# (never production; QA-1). Test data only (SEC-4). Nothing is called, sent or switched on.
# Checks:
#   - before the file, a service with no name, a name over 120 characters, a long description, two services with the
#     same name, over 100 services, a range that closes before it opens, a description over 3000 characters and a
#     booking choice the step doesn't offer are all saved (these checks must fail);
#   - after it, each is refused with a stable code (DB-12), saving nothing, and a refused service or day is named in
#     the error's detail (its place in the list, from 0; the weekday, 0 Sunday);
#   - good hours, services and booking save; empty description, price and usual length save; no booking saves; the
#     rule's function isn't callable by signed in users or the public;
#   - applies twice; the rollback restores the save exactly, drops the rule and runs twice; a half installed rule is drift.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
ZSFX="$$_$RANDOM"; DB=${DB:-ztosr_$ZSFX}
. "$REPO/tests/lib/own_state.sh" zella_operations_save_rules   # applied (sql/MANIFEST): the state before it, then production now
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-ztosr_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
zclaim_build ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build"; ZCLAIM_STATUS=1; exit 1; }
# the waiting files before this one (zella_hours_ranges is among them), in the deploy order
FILE="$REPO/sql/zella_operations_save_rules.sql"; RB="$REPO/sql/rollback/zella_operations_save_rules_rollback.sql"
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
chk() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (got '$2', want '$3')"; fi; }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1" 2>&1; }
code() { sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\|{"role"\)' | grep . | head -1; }
srv() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', '{\"role\":\"service_role\"}', true); set local role service_role; $1; commit;" 2>&1; }
save_def() { q "select md5(pg_get_functiondef('public.zella_setup_save_operations(uuid, uuid, jsonb, jsonb)'::regprocedure))"; }

U=e9600000-0000-4000-8000-00000000000
q "insert into auth.users (id, email, invited_at) values ('${U}1', 'ops@opsrules.test', now());
   insert into public.platform_admins (user_id, role) values ('${U}1', 'zella_owner') on conflict do nothing;
   insert into public.profiles (id) values ('${U}1') on conflict do nothing" > /dev/null || { echo "FAIL users"; ZCLAIM_STATUS=1; exit 1; }
CTX="'{\"ip\":\"203.0.113.7\",\"user_agent\":\"ops-rules-test\"}'::jsonb"
A=$(q "insert into public.businesses (name, industry_id, onboarding_status, timezone) values ('Example Hours Rules Salon', (select id from public.industries where slug = 'plumbing'), 'business_info', 'America/Chicago') returning id" | head -1)
[[ "$A" =~ ^[0-9a-f-]{36}$ ]] || { echo "FAIL setup ($A)"; ZCLAIM_STATUS=1; exit 1; }
q "insert into public.ai_agents (business_id, name, agent_type, is_default) values ('$A', 'Ava', 'receptionist', true)" > /dev/null || { echo "FAIL agent"; ZCLAIM_STATUS=1; exit 1; }
HOURS='[{"weekday":1,"opens":"09:00","closes":"13:00"},{"weekday":1,"opens":"14:00","closes":"18:00"},{"weekday":2,"opens":"09:00","closes":"18:00"}]'
BOOK='{"default_minutes":60,"buffer_minutes":10,"min_notice_hours":2,"max_days_ahead":60,"arrival_window_minutes":0}'
SVC='{"name":"Women'"'"'s haircut","duration":"60 minutes","price":"$65","description":"Wash, cut and blow dry."}'
# ops <hours> <services> [about] [booking]: the save's answer, "saved" or its code; with "detail", the refusal's detail
ops() { local about="${3:-A family salon.}" book="${4:-$BOOK}"
  srv "select public.zella_setup_save_operations('${U}1', '$A', jsonb_build_object('hours', \$j\$$1\$j\$::jsonb, 'about', \$a\$$about\$a\$,
    'setup', '{}'::jsonb, 'knowledge', jsonb_build_object('services', \$j\$$2\$j\$::jsonb), 'booking', $book), $CTX) ->> 'services'"; }
book() { [ "$1" = null ] && echo "null::jsonb" || echo "'$1'::jsonb"; }
saved() { local out; out=$(ops "$1" "$2" "${3:-A family salon.}" "$(book "${4:-$BOOK}")"); if echo "$out" | grep -q '^ERROR'; then echo "$out" | code; else echo saved; fi; }
detail() { ops "$1" "$2" "A family salon." "$(book "$BOOK")" | sed -n 's/^DETAIL: *//p' | head -1; }
services() { q "select coalesce(jsonb_array_length(knowledge_base -> 'services'), 0) from public.ai_agent_configs where business_id = '$A'"; }
hours() { q "select count(*) from public.business_hours where business_id = '$A'"; }
LONG=$(printf 'n%.0s' $(seq 1 121)); DESC=$(printf 'd%.0s' $(seq 1 601)); ABOUT=$(printf 'a%.0s' $(seq 1 3001))
MANY=$(q "select jsonb_agg(jsonb_build_object('name', 'Service ' || i)) from generate_series(1, 101) i")

refusals() {   # each must FAIL before the file and PASS after it
  local s h; s=$(services); h=$(hours)
  chk "$1: a service with no name is refused" "$(saved "$HOURS" '[{"name":"  ","price":"$20"}]')" "SERVICE_NAME_REQUIRED"
  chk "$1: a service named only with tabs and new lines is refused" "$(saved "$HOURS" '[{"name":"\t\n"}]')" "SERVICE_NAME_REQUIRED"
  chk "$1: a service name over 120 characters is refused" "$(saved "$HOURS" "[{\"name\":\"$LONG\"}]")" "SERVICE_NAME_TOO_LONG"
  chk "$1: a description over 600 characters is refused" "$(saved "$HOURS" "[{\"name\":\"Cut\",\"description\":\"$DESC\"}]")" "SERVICE_DETAIL_TOO_LONG"
  chk "$1: two services with the same name are refused" "$(saved "$HOURS" "[$SVC,{\"name\":\" women's HAIRCUT \"}]")" "SERVICE_DUPLICATE"
  chk "$1: the refusal names the second service (place 1)" "$(detail "$HOURS" "[$SVC,{\"name\":\"\"}]")" "1"
  chk "$1: over 100 services are refused" "$(saved "$HOURS" "$MANY")" "SERVICES_TOO_MANY"
  chk "$1: a range that closes before it opens is refused" "$(saved '[{"weekday":5,"opens":"18:00","closes":"09:00"}]' '[]')" "HOURS_CLOSE_BEFORE_OPEN"
  chk "$1: a range that closes as it opens is refused" "$(saved '[{"weekday":5,"opens":"09:00","closes":"09:00"}]' '[]')" "HOURS_CLOSE_BEFORE_OPEN"
  chk "$1: the refusal names the day (5, Friday)" "$(detail '[{"weekday":5,"opens":"18:00","closes":"09:00"}]' '[]')" "5"
  chk "$1: a weekday outside 0 to 6 is refused" "$(saved '[{"weekday":7,"opens":"09:00","closes":"17:00"}]' '[]')" "INVALID_INPUT"
  # CodeAnt on #852 (sql:86): a missing time was read as unknown, not refused
  chk "$1: a range with no opening time is refused" "$(saved '[{"weekday":5,"closes":"17:00"}]' '[]')" "INVALID_INPUT"
  chk "$1: a range with no closing time is refused" "$(saved '[{"weekday":5,"opens":"09:00"}]' '[]')" "INVALID_INPUT"
  # CodeAnt on #852 (sql:87): a time shaped right but not a time of day is refused in the step's words, not a raw error
  chk "$1: an opening time of 99:99 is refused" "$(saved '[{"weekday":5,"opens":"99:99","closes":"17:00"}]' '[]')" "INVALID_INPUT"
  chk "$1: a closing time of 24:30 is refused" "$(saved '[{"weekday":5,"opens":"09:00","closes":"24:30"}]' '[]')" "INVALID_INPUT"
  chk "$1: a range with null times is refused" "$(saved '[{"weekday":5,"opens":null,"closes":null}]' '[]')" "INVALID_INPUT"
  chk "$1: a description of the business over 3000 characters is refused" "$(saved "$HOURS" '[]' "$ABOUT")" "ABOUT_TOO_LONG"
  chk "$1: a usual length the step doesn't offer is refused" "$(saved "$HOURS" '[]' "A family salon." '{"default_minutes":1000,"buffer_minutes":0,"min_notice_hours":2,"max_days_ahead":60}')" "BOOKING_INVALID"
  chk "$1: a usual length inside the old range but not offered (17 minutes) is refused" "$(saved "$HOURS" '[]' "A family salon." '{"default_minutes":17,"buffer_minutes":0,"min_notice_hours":2,"max_days_ahead":60}')" "BOOKING_INVALID"
  chk "$1: a usual length of 10 minutes (not offered) is refused" "$(saved "$HOURS" '[]' "A family salon." '{"default_minutes":10,"buffer_minutes":0,"min_notice_hours":2,"max_days_ahead":60}')" "BOOKING_INVALID"
  chk "$1: a gap the step doesn't offer (20 minutes) is refused" "$(saved "$HOURS" '[]' "A family salon." '{"default_minutes":60,"buffer_minutes":20,"min_notice_hours":2,"max_days_ahead":60}')" "BOOKING_INVALID"
  chk "$1: a shortest notice the step doesn't offer (3 hours) is refused" "$(saved "$HOURS" '[]' "A family salon." '{"default_minutes":60,"buffer_minutes":0,"min_notice_hours":3,"max_days_ahead":60}')" "BOOKING_INVALID"
  chk "$1: a book up to the step doesn't offer (365 days) is refused" "$(saved "$HOURS" '[]' "A family salon." '{"default_minutes":60,"buffer_minutes":0,"min_notice_hours":2,"max_days_ahead":365}')" "BOOKING_INVALID"
  chk "$1: an arrival window the step doesn't offer is refused" "$(saved "$HOURS" '[]' "A family salon." '{"default_minutes":60,"buffer_minutes":0,"min_notice_hours":2,"max_days_ahead":60,"arrival_window_minutes":45}')" "BOOKING_INVALID"
  # booking sent as anything but an object (or null: no bookings) is bad input, never "doesn't take bookings" (CodeAnt, #852)
  # CodeAnt on #852 (sql:110): a missing booking choice was read as unknown, not refused
  chk "$1: a booking without its usual length is refused" "$(saved "$HOURS" '[]' "A family salon." '{"buffer_minutes":0,"min_notice_hours":2,"max_days_ahead":60}')" "BOOKING_INVALID"
  chk "$1: a booking with a null shortest notice is refused" "$(saved "$HOURS" '[]' "A family salon." '{"default_minutes":60,"buffer_minutes":0,"min_notice_hours":null,"max_days_ahead":60}')" "BOOKING_INVALID"
  chk "$1: an empty booking is refused" "$(saved "$HOURS" '[]' "A family salon." '{}')" "BOOKING_INVALID"
  chk "$1: a booking sent as words is refused" "$(saved "$HOURS" '[]' "A family salon." '"yes"')" "BOOKING_INVALID"
  chk "$1: a booking sent as a list is refused" "$(saved "$HOURS" '[]' "A family salon." '[60]')" "BOOKING_INVALID"
  chk "$1: a booking sent as a number is refused" "$(saved "$HOURS" '[]' "A family salon." '60')" "BOOKING_INVALID"
  chk "$1: a refused save saved nothing" "$(services)$(hours)" "$s$h"
}
keeps() {   # must PASS before and after
  chk "$1: good hours, services and booking save" "$(saved "$HOURS" "[$SVC,{\"name\":\"Men's haircut\",\"duration\":\"30 minutes\",\"price\":\"\$35\"}]")" "saved"
  chk "$1: with two services and three time ranges" "$(services)$(hours)" "23"
  chk "$1: empty description, price and usual length save" "$(saved "$HOURS" '[{"name":"Full color","description":"","price":"","duration":""}]')" "saved"
  chk "$1: no services save" "$(saved "$HOURS" '[]')" "saved"
  chk "$1: every choice the step offers saves" "$(for b in '{"default_minutes":15,"buffer_minutes":0,"min_notice_hours":0,"max_days_ahead":7,"arrival_window_minutes":0}' '{"default_minutes":30,"buffer_minutes":5,"min_notice_hours":1,"max_days_ahead":14,"arrival_window_minutes":60}' '{"default_minutes":45,"buffer_minutes":10,"min_notice_hours":2,"max_days_ahead":30,"arrival_window_minutes":120}' '{"default_minutes":90,"buffer_minutes":15,"min_notice_hours":4,"max_days_ahead":90,"arrival_window_minutes":180}' '{"default_minutes":120,"buffer_minutes":30,"min_notice_hours":24,"max_days_ahead":180,"arrival_window_minutes":240}' '{"default_minutes":60,"buffer_minutes":0,"min_notice_hours":48,"max_days_ahead":60}'; do saved "$HOURS" '[]' "A family salon." "$b"; done | sort -u)" "saved"
  chk "$1: a business that doesn't take bookings saves" "$(saved "$HOURS" '[]' "A family salon." null)" "saved"
  chk "$1: a range that ends as the next begins saves" "$(saved '[{"weekday":4,"opens":"09:00","closes":"13:00"},{"weekday":4,"opens":"13:00","closes":"18:00"}]' '[]')" "saved"
  chk "$1: the hours' own rules still refuse a fourth range" "$(saved '[{"weekday":3,"opens":"08:00","closes":"09:00"},{"weekday":3,"opens":"10:00","closes":"11:00"},{"weekday":3,"opens":"12:00","closes":"13:00"},{"weekday":3,"opens":"14:00","closes":"15:00"}]' '[]')" "HOURS_TOO_MANY"
}

before=$(save_def)
if ! zown_now; then
chk "the save is the version the file was written against" "$before" "e45c1bba3ccbbe1776b94e8d72c39a92"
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
chk "the rule's function isn't callable by signed in users or the public" \
  "$(q "select has_function_privilege('authenticated', 'public.zella_service_problem(jsonb)', 'execute')::text || has_function_privilege('anon', 'public.zella_service_problem(jsonb)', 'execute')::text")" "falsefalse"
chk "the save is still server only" "$(q "select has_function_privilege('authenticated', 'public.zella_setup_save_operations(uuid, uuid, jsonb, jsonb)', 'execute')::text")" "false"
# a half installed rule (the rule function missing while the save is this file's) is drift: the rollback refuses
q "alter function public.zella_service_problem(jsonb) rename to zz_osr_away" > /dev/null
if ! zown_now; then
chk "the rollback refuses a half installed rule (ROLLBACK_DRIFT)" "$("${P[@]}" -f "$RB" 2>&1 | grep -o "ERROR: *ROLLBACK_DRIFT" | head -1 | sed "s/ERROR: *//")" "ROLLBACK_DRIFT"
chk "the refused rollback changed nothing" "$(save_def)" "8190a660a6b95b4ec9f16a13afd08384"
q "alter function public.zz_osr_away(jsonb) rename to zella_service_problem" > /dev/null
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback runs" || bad "rollback runs"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback runs twice" || bad "rollback runs twice"
chk "rollback restores the save exactly" "$(save_def)" "$before"
chk "rollback drops the rule" "$(q "select count(*) from pg_proc where proname = 'zella_service_problem'")" "0"
fi
echo "operations_save_rules: $fails failed"
[ "$fails" = 0 ] || ZCLAIM_STATUS=1
exit $ZCLAIM_STATUS
