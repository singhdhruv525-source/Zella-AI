#!/usr/bin/env bash
# sql/zella_hours_ranges.sql (Create Business step 5, opening hours with breaks; D-306) on an ISOLATED copy of
# production's structure (never production; QA-1). Test data only (SEC-4).
# Checks:
#   - before the file, a day with more than 3 opening ranges, or two ranges that overlap, is saved (these must fail);
#   - after it, each is refused with a stable code (DB-12) and the hours saved before are kept;
#   - a day with a break (two ranges) and a day with three ranges save; one range per day saves as before;
#   - applies twice; the rollback restores the function exactly and runs twice.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
ZSFX="$$_$RANDOM"; DB=${DB:-zhrr_$ZSFX}
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zhrr_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
# applied since (batch 4, 16 Dec 2026): production as it was just before it
zclaim_build --until zella_hours_ranges > /dev/null || { echo "FAIL build"; ZCLAIM_STATUS=1; exit 1; }
FILE="$REPO/sql/zella_hours_ranges.sql"; RB="$REPO/sql/rollback/zella_hours_ranges_rollback.sql"
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
chk() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (got '$2', want '$3')"; fi; }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1" 2>&1; }
srv() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', '{\"role\":\"service_role\"}', true); set local role service_role; $1; commit;" 2>&1 \
  | grep -v '^{"role"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | head -1; }
def() { q "select md5(pg_get_functiondef('public.zella_replace_business_hours(uuid, jsonb)'::regprocedure))"; }
A=$(q "insert into public.businesses (name, industry_id, onboarding_status, timezone) values ('Example Hours Plumbing', (select id from public.industries where slug = 'plumbing'), 'owner_setup', 'America/Chicago') returning id" | head -1)
[[ "$A" =~ ^[0-9a-f-]{36}$ ]] || { echo "FAIL setup ($A)"; ZCLAIM_STATUS=1; exit 1; }
put() { srv "select public.zella_replace_business_hours('$A', '$1'::jsonb); select 'saved'"; }
rows() { q "select count(*) from public.business_hours where business_id = '$A'"; }
ONE='[{"weekday":1,"opens":"09:00","closes":"17:00"}]'
BREAK='[{"weekday":1,"opens":"08:00","closes":"12:00"},{"weekday":1,"opens":"13:00","closes":"17:00"}]'
THREE='[{"weekday":2,"opens":"07:00","closes":"09:00"},{"weekday":2,"opens":"10:00","closes":"12:00"},{"weekday":2,"opens":"13:00","closes":"17:00"}]'
FOUR='[{"weekday":3,"opens":"07:00","closes":"08:00"},{"weekday":3,"opens":"09:00","closes":"10:00"},{"weekday":3,"opens":"11:00","closes":"12:00"},{"weekday":3,"opens":"13:00","closes":"14:00"}]'
OVERLAP='[{"weekday":4,"opens":"08:00","closes":"12:00"},{"weekday":4,"opens":"11:00","closes":"17:00"}]'

refusals() {   # each must FAIL before the file and PASS after it
  put "$ONE" > /dev/null
  chk "$1: more than 3 opening ranges in a day is refused" "$(put "$FOUR")" "HOURS_TOO_MANY"
  chk "$1: two ranges that overlap are refused" "$(put "$OVERLAP")" "HOURS_OVERLAP"
  chk "$1: the hours saved before are kept" "$(rows)" "1"
}
keeps() {
  chk "$1: one range a day saves" "$(put "$ONE")" "saved"
  chk "$1: a day with a break saves" "$(put "$BREAK") $(rows)" "saved 2"
  chk "$1: a day with three ranges saves" "$(put "$THREE") $(rows)" "saved 3"
  chk "$1: ranges that touch (one ends as the next begins) save" "$(put '[{"weekday":5,"opens":"08:00","closes":"12:00"},{"weekday":5,"opens":"12:00","closes":"17:00"}]')" "saved"
}

before=$(def)
echo "-- before the file (each of these must FAIL)"
out=$(refusals before); echo "$out" | sed 's/^/   /'
nb=$(echo "$out" | grep -c '^PASS' || true)
if [ "$nb" = "0" ]; then ok "every refusal check fails before the file"; else bad "$nb refusal checks passed before the file"; fi
keeps before
"${P[@]}" -f "$FILE" > /dev/null 2>&1 && ok "applies" || bad "applies"
"${P[@]}" -f "$FILE" > /dev/null 2>&1 && ok "applies twice" || bad "applies twice"
echo "-- after the file"
refusals after
keeps after
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback runs" || bad "rollback runs"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback runs twice" || bad "rollback runs twice"
chk "rollback restores the function exactly" "$(def)" "$before"
echo "hours_ranges: $fails failed"
[ "$fails" = 0 ] || ZCLAIM_STATUS=1
exit $ZCLAIM_STATUS
