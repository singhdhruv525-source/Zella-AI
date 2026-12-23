#!/usr/bin/env bash
# sql/zella_owner_save_rules.sql (Create Business step 2, D-299) on an ISOLATED copy of production's structure (never
# production; QA-1). Test data only (SEC-4). Nothing is called, no invitation is sent and no switch is touched.
# Checks:
#   - before the file, step 2 saves an owner email that isn't an email address, and an owner phone outside the US
#     (these checks must fail);
#   - after it, the save refuses them with a stable code (DB-12) and saves nothing: no invitation, no phone;
#   - a US phone and an empty phone save; a phone saved before the rule is kept while it isn't changed;
#   - applies twice; the rollback restores the save exactly and runs twice.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
ZSFX="$$_$RANDOM"; DB=${DB:-zosr_$ZSFX}
. "$REPO/tests/lib/own_state.sh" zella_owner_save_rules   # applied (sql/MANIFEST): the state before it, then production now
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zosr_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
zclaim_build ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build"; ZCLAIM_STATUS=1; exit 1; }
FILE="$REPO/sql/zella_owner_save_rules.sql"; RB="$REPO/sql/rollback/zella_owner_save_rules_rollback.sql"
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
chk() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (got '$2', want '$3')"; fi; }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1" 2>&1; }
srv() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', '{\"role\":\"service_role\"}', true); set local role service_role; $1; commit;" 2>&1 \
  | grep -v '^{"role"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | head -1; }
save_def() { q "select md5(pg_get_functiondef('public.zella_setup_save_owner(uuid, uuid, jsonb, jsonb)'::regprocedure))"; }

U=e9400000-0000-4000-8000-00000000000
q "insert into auth.users (id, email, invited_at) values ('${U}1', 'ops@ownerrules.test', now());
   insert into public.platform_admins (user_id, role) values ('${U}1', 'zella_owner') on conflict do nothing;
   insert into public.profiles (id) values ('${U}1') on conflict do nothing" > /dev/null || { echo "FAIL users"; ZCLAIM_STATUS=1; exit 1; }
CTX="'{\"ip\":\"203.0.113.7\",\"user_agent\":\"owner-rules-test\"}'::jsonb"
biz() { local b; b=$(q "insert into public.businesses (name, industry_id, onboarding_status, timezone, setup_data) values ('$1', (select id from public.industries where slug = 'plumbing'), 'business_info', 'America/Chicago', '$2'::jsonb) returning id" | head -1)
  [[ "$b" =~ ^[0-9a-f-]{36}$ ]] || { echo "FAIL setup: business $1 ($b)"; ZCLAIM_STATUS=1; exit 1; }; echo "$b"; }
own() { srv "select public.zella_setup_save_owner('${U}1', '$1', '{\"name\":\"Example Owner\",\"email\":\"$2\",\"phone\":\"$3\"}'::jsonb, $CTX) ->> 'businessId'"; }
invites() { q "select count(*) from public.business_invitations where business_id = '$1'"; }
phone() { q "select coalesce(setup_data #>> '{owner,phone}', '') from public.businesses where id = '$1'"; }

A=$(biz "Example Owner Rules Plumbing" '{}') || exit 1
OLD=$(biz "Example Older Owner Plumbing" '{"owner":{"phone":"+442071234567"}}') || exit 1

refusals() {   # each must FAIL before the file and PASS after it
  chk "$1: an owner email that isn't an email address is refused" "$(own "$A" "not-an-email" "")" "OWNER_EMAIL_INVALID"
  chk "$1: no invitation was made for it" "$(invites "$A")" "0"
  chk "$1: an owner phone outside the US is refused" "$(own "$A" "owner@ownerrules.test" "+442071234567")" "OWNER_PHONE_NOT_US"
  chk "$1: a phone that isn't a whole number is refused" "$(own "$A" "owner@ownerrules.test" "?555")" "OWNER_PHONE_NOT_US"
  # the one US number rule (zella_us_destination_problem): +1 isn't always the US (parent, ARC-7)
  chk "$1: a Canadian +1 owner phone is refused" "$(own "$A" "owner@ownerrules.test" "+14165550100")" "OWNER_PHONE_NOT_US"
  chk "$1: a premium 900 owner phone is refused" "$(own "$A" "owner@ownerrules.test" "+19005550100")" "OWNER_PHONE_NOT_US"
  chk "$1: the refused phone wasn't saved" "$(phone "$A")" ""
  q "delete from public.business_invitations where business_id = '$A'; update public.businesses set setup_data = '{}' where id = '$A'" > /dev/null
}
keeps() {   # must PASS before and after
  chk "$1: a US owner phone saves" "$(own "$A" "owner@ownerrules.test" "+15555550141")" "$A"
  chk "$1: and is kept" "$(phone "$A")" "+15555550141"
  chk "$1: no phone saves" "$(own "$A" "owner@ownerrules.test" "")" "$A"
  chk "$1: an older business keeps its saved phone when it isn't changed" "$(own "$OLD" "older@ownerrules.test" "+442071234567")" "$OLD"
  q "delete from public.business_invitations where business_id in ('$A', '$OLD')" > /dev/null
}

before_def=$(save_def)
if ! zown_now; then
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
chk "the older business can't change to another phone outside the US" "$(own "$OLD" "older@ownerrules.test" "+33142000000")" "OWNER_PHONE_NOT_US"
# CodeAnt on #833: a domain with an empty part (a trailing, leading or double dot) isn't an email address
for e in "a@b.c." "a@.b.com" "a@b..com" "..@example.com" ".a@example.com" "a.@example.com" "a..b@example.com"; do chk "the owner email $e is refused" "$(own "$A" "$e" "")" "OWNER_EMAIL_INVALID"; done
# CodeAnt on #835: the domain follows the screen's checkEmail too: letters, digits and inner hyphens in each part, an
# ending of at least two characters that isn't all digits; the part before the @ uses only the characters the screen allows
for e in "owner@-example.com" "owner@example-.com" "owner@exa_mple.com" "owner@example.c" "owner@example.123" "ow(ner@example.com"; do chk "the owner email $e is refused" "$(own "$A" "$e" "")" "OWNER_EMAIL_INVALID"; done
chk "an owner email with a hyphen inside the domain and a plus before the @ saves" "$(own "$A" "owner+x@my-shop.example.com" "")" "$A"
chk "an email in capitals with spaces is saved trimmed and lower case" "$(own "$A" "  Owner@OwnerRules.TEST " "") / $(q "select email from public.business_invitations where business_id = '$A' and status <> 'revoked'")" "$A / owner@ownerrules.test"

# CodeAnt on #833: the rollback stops when what it would restore isn't there or isn't what was archived
after_def=$(save_def)
q "create table public._zosr_keep as select * from public.zella_function_archive where migration = 'zella_owner_save_rules';
   delete from public.zella_function_archive where migration = 'zella_owner_save_rules'" > /dev/null
if ! zown_now; then
out=$("${P[@]}" -f "$RB" 2>&1)
case "$out" in *ROLLBACK_ARCHIVE_MISSING*) ok "rollback stops when the archived save is missing";; *) bad "rollback stops when the archived save is missing (got: ${out:0:160})";; esac
chk "nothing undone without the archive" "$(save_def)" "$after_def"
q "insert into public.zella_function_archive select * from public._zosr_keep;
   update public.zella_function_archive set definition = definition || E'\n-- changed' where migration = 'zella_owner_save_rules'" > /dev/null
out=$("${P[@]}" -f "$RB" 2>&1)
case "$out" in *ROLLBACK_ARCHIVE_CHANGED*) ok "rollback stops when the archived save was changed";; *) bad "rollback stops when the archived save was changed (got: ${out:0:160})";; esac
chk "nothing undone from a changed archive" "$(save_def)" "$after_def"
q "delete from public.zella_function_archive where migration = 'zella_owner_save_rules';
   insert into public.zella_function_archive select * from public._zosr_keep; drop table public._zosr_keep" > /dev/null
# and with the archive table itself gone (CodeAnt 4921304038)
. "$REPO/tests/lib/rollback_archive_missing.sh"
rollback_archive_missing_checks "$RB" zella_owner_save_rules 'public.zella_setup_save_owner(uuid,uuid,jsonb,jsonb)'
rollback_drift_without_archive_check "$RB" zella_owner_save_rules 'public.zella_setup_save_owner(uuid, uuid, jsonb, jsonb)'
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback runs" || bad "rollback runs"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback runs twice" || bad "rollback runs twice"
chk "rollback restores the save exactly" "$(save_def)" "$before_def"
fi

echo "owner_save_rules: $fails failed"
[ "$fails" = 0 ] || ZCLAIM_STATUS=1
exit $ZCLAIM_STATUS
