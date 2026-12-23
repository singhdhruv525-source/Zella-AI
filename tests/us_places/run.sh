#!/usr/bin/env bash
# sql/zella_us_places.sql (Create Business step 1, D-298) on an ISOLATED copy of production's structure (never
# production; QA-1). Test data only (SEC-4). Nothing is called and no switch outside this copy is touched.
# Checks:
#   - before the file, a business can be saved in another country, time zone or state (these checks must fail);
#   - after it, Create Business's save refuses a country, time zone or state outside the United States (BIZ-8), with a
#     stable code (DB-12) and nothing saved, for a new business and for a change to one;
#   - a value saved before the rule is kept when it isn't changed (an older business never breaks);
#   - US values save as before, every offered time zone among them;
#   - the list is not callable by signed in people or the public (SEC-6);
#   - applies twice; the rollback restores the save exactly, drops the list, and runs twice.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
ZSFX="$$_$RANDOM"; DB=${DB:-zusp_$ZSFX}
. "$REPO/tests/lib/own_state.sh" zella_us_places   # applied (sql/MANIFEST): the state before it, then production now
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zusp_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
zclaim_build ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build"; ZCLAIM_STATUS=1; exit 1; }
FILE="$REPO/sql/zella_us_places.sql"; RB="$REPO/sql/rollback/zella_us_places_rollback.sql"
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
chk() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (got '$2', want '$3')"; fi; }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1" 2>&1; }
# srv <sql>: as the server (the edge function's service key); prints the answer, or the error code
srv() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', '{\"role\":\"service_role\"}', true); set local role service_role; $1; commit;" 2>&1 \
  | grep -v '^{"role"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | head -1; }
role_can() { q "select has_function_privilege('$1', 'public.zella_launch_place_problem(text, text, text)', 'execute')"; }
save_def() { q "select md5(pg_get_functiondef('public.zella_setup_save_business(uuid, uuid, jsonb, uuid, jsonb)'::regprocedure))"; }

U=e9300000-0000-4000-8000-00000000000
q "insert into auth.users (id, email, invited_at) values ('${U}1', 'ops@usplaces.test', now());
   insert into public.platform_admins (user_id, role) values ('${U}1', 'zella_owner') on conflict do nothing;
   insert into public.profiles (id) values ('${U}1') on conflict do nothing" > /dev/null || { echo "FAIL users"; ZCLAIM_STATUS=1; exit 1; }
DEN=$(q "select id from public.industries where slug = 'plumbing'")
CTX="'{\"ip\":\"203.0.113.7\",\"user_agent\":\"us-places-test\"}'::jsonb"
# values <name> <country> <state> <timezone>: step 1's values as the edge function sends them
values() { echo "'{\"name\":\"$1\",\"legal_name\":\"\",\"industry_id\":\"$DEN\",\"email\":\"\",\"phone\":\"\",\"website\":\"\",\"address_line_1\":\"\",\"address_line_2\":\"\",\"city\":\"Austin\",\"state\":\"$3\",\"postal_code\":\"\",\"country\":\"$2\",\"timezone\":\"$4\"}'::jsonb"; }
create() { srv "select public.zella_setup_save_business('${U}1', null, $(values "$1" "$2" "$3" "$4"), gen_random_uuid(), $CTX) ->> 'businessId'"; }
change() { srv "select public.zella_setup_save_business('${U}1', '$1', $(values "$2" "$3" "$4" "$5"), null, $CTX) ->> 'businessId'"; }
count_named() { q "select count(*) from public.businesses where name = '$1'"; }
place() { q "select concat_ws('|', country, state, timezone) from public.businesses where id = '$1'"; }

# an older draft saved before the rule, with a time zone outside the United States (as one production business has;
# plumbing because dental is not launched, zella_industry_launch_gate; Asia/Kolkata because the test server's
# time zone list lacks the old name Asia/Calcutta)
OLD=$(q "insert into public.businesses (name, industry_id, onboarding_status, country, timezone) values ('Example Older Dental', '$DEN', 'business_info', 'US', 'Asia/Kolkata') returning id" | head -1)
[[ "$OLD" =~ ^[0-9a-f-]{36}$ ]] || { echo "FAIL setup: older business ($OLD)"; ZCLAIM_STATUS=1; exit 1; }
US=$(create "Example Austin Dental" US TX America/Chicago)
[[ "$US" =~ ^[0-9a-f-]{36}$ ]] || { echo "FAIL setup: US business ($US)"; ZCLAIM_STATUS=1; exit 1; }

refusals() {   # each must FAIL before the file and PASS after it
  chk "$1: a new business in Canada is refused" "$(create "Example Toronto Dental" CA ON America/Toronto)" "COUNTRY_NOT_OFFERED"
  chk "$1: nothing was created for it" "$(count_named "Example Toronto Dental")" "0"
  chk "$1: a new business in a time zone outside the US is refused" "$(create "Example London Dental" US TX Europe/London)" "TIMEZONE_NOT_OFFERED"
  chk "$1: a new business with a state that isn't a US state code is refused" "$(create "Example Ontario Dental" US ON America/New_York)" "STATE_NOT_OFFERED"
  chk "$1: a state code in lower case is refused (the screen sends TX)" "$(create "Example Lower Dental" US tx America/Chicago)" "STATE_NOT_OFFERED"
  chk "$1: moving a business to Tokyo time is refused" "$(change "$US" "Example Austin Dental" US TX Asia/Tokyo)" "TIMEZONE_NOT_OFFERED"
  chk "$1: moving a business to Canada is refused" "$(change "$US" "Example Austin Dental" CA TX America/Chicago)" "COUNTRY_NOT_OFFERED"
  chk "$1: the refused changes changed nothing" "$(place "$US")" "US|TX|America/Chicago"
  q "update public.businesses set country = 'US', state = 'TX', timezone = 'America/Chicago' where id = '$US'" > /dev/null
  q "delete from public.businesses where name in ('Example Toronto Dental', 'Example London Dental', 'Example Ontario Dental', 'Example Lower Dental')" > /dev/null
}
keeps() {   # must PASS before and after
  chk "$1: an older business keeps its saved time zone when it isn't changed" "$(change "$OLD" "Example Older Dental Renamed" US "" Asia/Kolkata)" "$OLD"
  chk "$1: and the rest of the save went through" "$(q "select name || '|' || timezone from public.businesses where id = '$OLD'")" "Example Older Dental Renamed|Asia/Kolkata"
  chk "$1: a US business saves as before" "$(change "$US" "Example Austin Dental" US TX America/Chicago)" "$US"
}

before_def=$(save_def)
if ! zown_now; then
echo "-- before the file (each of these must FAIL)"
out=$(refusals before); echo "$out" | sed 's/^/   /'
nb=$(echo "$out" | grep -c '^PASS' || true)
if [ "$nb" = "0" ]; then ok "every refusal check fails before the file"; else bad "$nb refusal checks passed before the file"; fi
keeps before

# a first save made with a creation key before the rule, outside the US (CodeAnt on #831): its retry after the file
# returns the draft it made, as any retry does, instead of being refused as if it were a new business
KEY=e9300000-0000-4000-8000-0000000000aa
retry() { srv "select public.zella_setup_save_business('${U}1', null, $(values "Example Keyed Tokyo Dental" US TX Asia/Tokyo), '$KEY', $CTX) ->> 'businessId'"; }
KEYED=$(retry)
[[ "$KEYED" =~ ^[0-9a-f-]{36}$ ]] || bad "setup: keyed draft before the file ($KEYED)"
"${P[@]}" -f "$FILE" > /dev/null 2>&1 && ok "applies" || bad "applies"
chk "a retry of a first save made before the rule returns its draft" "$(retry)" "$KEYED"
chk "and changed nothing" "$(place "$KEYED") $(count_named "Example Keyed Tokyo Dental")" "US|TX|Asia/Tokyo 1"
"${P[@]}" -f "$FILE" > /dev/null 2>&1 && ok "applies twice" || bad "applies twice"
fi
echo "-- after the file"
refusals after
keeps after
chk "the older business can move to a US time zone" "$(change "$OLD" "Example Older Dental Renamed" US "" America/New_York)" "$OLD"
chk "after moving it can't go back to the old one" "$(change "$OLD" "Example Older Dental Renamed" US "" Asia/Kolkata)" "TIMEZONE_NOT_OFFERED"
for z in America/New_York America/Chicago America/Denver America/Phoenix America/Los_Angeles America/Anchorage America/Adak Pacific/Honolulu; do
  chk "the offered time zone $z saves" "$(change "$US" "Example Austin Dental" US TX "$z")" "$US"
done
chk "Washington DC saves" "$(change "$US" "Example Austin Dental" US DC America/New_York)" "$US"
chk "no state saves (the state is optional)" "$(change "$US" "Example Austin Dental" US "" America/New_York)" "$US"
chk "signed in people can't run the list" "$(role_can authenticated)" "f"
chk "the public can't run the list" "$(role_can anon)" "f"

# CodeAnt on #831: with its archive row gone, a save edited since that still uses the list must not lose it
after_def=$(save_def)
q "create table public._zusp_keep as select * from public.zella_function_archive where migration = 'zella_us_places';
   delete from public.zella_function_archive where migration = 'zella_us_places'" > /dev/null
q "do \$\$ begin execute replace(pg_get_functiondef('public.zella_setup_save_business(uuid, uuid, jsonb, uuid, jsonb)'::regprocedure),
     'the United States only at launch', 'the United States only at launch (edited)'); end \$\$" > /dev/null
if ! zown_now; then
out=$("${P[@]}" -f "$RB" 2>&1)
case "$out" in *ROLLBACK_DRIFT*) ok "rollback stops when an edited save still uses the list";; *) bad "rollback stops when an edited save still uses the list (got: ${out:0:160})";; esac
chk "the list is kept for it" "$(q "select to_regprocedure('public.zella_launch_place_problem(text, text, text)') is not null")" "t"
q "do \$\$ begin execute replace(pg_get_functiondef('public.zella_setup_save_business(uuid, uuid, jsonb, uuid, jsonb)'::regprocedure),
     'the United States only at launch (edited)', 'the United States only at launch'); end \$\$;
   insert into public.zella_function_archive select * from public._zusp_keep; drop table public._zusp_keep" > /dev/null
chk "the test put the save back" "$(save_def)" "$after_def"
# an archived definition changed since: refused, never executed (CodeAnt 4921390861)
. "$REPO/tests/lib/rollback_archive_missing.sh"
rollback_archive_changed_check "$RB" zella_us_places 'public.zella_setup_save_business(uuid, uuid, jsonb, uuid, jsonb)'
rollback_drift_without_archive_check "$RB" zella_us_places 'public.zella_setup_save_business(uuid, uuid, jsonb, uuid, jsonb)'
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback runs" || bad "rollback runs"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback runs twice" || bad "rollback runs twice"
chk "rollback restores the save exactly" "$(save_def)" "$before_def"
chk "rollback drops the list" "$(q "select to_regprocedure('public.zella_launch_place_problem(text, text, text)') is null")" "t"
fi

echo "us_places: $fails failed"
[ "$fails" = 0 ] || ZCLAIM_STATUS=1
exit $ZCLAIM_STATUS
