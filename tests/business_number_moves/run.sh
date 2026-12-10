#!/bin/bash
# M8 "Stop the move" (owner decision D-93, 4 Dec 2026): an owner OR an admin of the business whose number is moving
# sees the open move and stops it any time until Zella Voice completes it; a new move then needs the business's new
# consent (sql/zella_business_number_moves.sql, on sql/zella_number_moves.sql, AA14).
# Checks: before the file the business has no way to stop a move (the gap); read committed only; apply, again, exact
# rollback, again, apply; who sees and who stops (owner, admin yes; manager, staff, viewer, the receiving business and
# another business no: TEN-3, TEN-7, TEN-8, TEN-9); stop while prepared, during the hold and after it; never once
# completed; stopping twice changes nothing; audited on both businesses without naming the other (DB-13, TEN-8); a
# platform alert; consent from before the stop is refused for a new move; two step sign in once set up (SEC-17); a
# different prepare function stops the file (DB-3); the rollback refuses once a stop is recorded.
# Isolated server only (QA-1); fake businesses, people and numbers (SEC-4).
#   tests/business_number_moves/run.sh       (database ZT_DB and template ZPG_TEMPLATE, both run-unique by default)
set -u
ZSFX="$$_$RANDOM"
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zbnm_tpl_$ZSFX}
. "$(dirname "$0")/../locations/lib.sh"
M=zella_business_number_moves
DB=${ZT_DB:-zbnm_run_$ZSFX}
# Test databases: run-unique names by default, for the database and the template build_live keeps (never the shared
# zlive). The names, the isolation check, the claim held for the whole run, the OIDs and the cleanup are
# tests/lib/name_claim.sh's (#740; this suite's own copy of the claim is gone): a database that already exists is
# refused; a name another run holds is refused, the template's whether or not it exists
# (tests/business_number_moves/claim_test.sh); only what this run made is dropped, by its OID; a template passed in
# ZPG_TEMPLATE that already existed is used, never rebuilt or dropped.
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"   # replaces tests/locations/lib.sh's EXIT trap: zclaim_on_exit removes its logs
zclaim_on_exit() { rm -rf "$ZLOG"; }
zclaim_check   # the claim session still holds the names, right before the build
loc_build "$DB"
zclaim_record
[ -n "$ZCLAIM_DB_OID" ] || { echo "FAIL the database's OID was not recorded; $DB is kept"; exit 1; }
# a build --until an applied file makes no template, so there is none to record
[ "$ZCLAIM_TPL_NEW" = 0 ] || [ -n "$ZCLAIM_TPL_OID" ] || zclaim_absent "$ZPG_TEMPLATE" || { echo "FAIL the template's OID was not recorded (or its lookup failed); $ZPG_TEMPLATE is kept (drop it by hand)"; exit 1; }
loc_people
q "insert into public.platform_role_permissions (role, permission) values ('platform_operations', 'telephony.manage')" > /dev/null
BA=$(mkbiz 'Test Acme Salons' 'America/Chicago'); BB=$(mkbiz 'Birchwood Diner' 'America/Denver'); BC=$(mkbiz 'Test Coast Salon' 'America/Los_Angeles')
member "$BA" "${U}01" owner > /dev/null; member "$BA" "${U}02" admin > /dev/null; member "$BA" "${U}03" manager > /dev/null
member "$BA" "${U}04" staff > /dev/null; member "$BA" "${U}05" viewer > /dev/null
member "$BB" "${U}06" owner > /dev/null; member "$BB" "${U}11" admin > /dev/null
apply zella_number_moves || { bad "needs zella_number_moves: $(apply_err zella_number_moves)"; loc_done; exit 1; }
srv "select public.zella_platform_partner_set('${U}07', '${U}10', 'The owner names the partner')" > /dev/null
num() { q "insert into public.business_phone_numbers (business_id, e164, label, status) values ('$1', '$2', 'Main', 'active') returning id" | head -1; }
NA1=$(num "$BA" +15555550101); NA2=$(num "$BA" +15555550102); NA3=$(num "$BA" +15555550103); NA4=$(num "$BA" +15555550104); NC=$(num "$BC" +15555550105)
prep() { srv "select public.zella_number_move_prepare('${U}09', '$1', '$2', ${3:-'Owner Pat agreed by email, ticket 1001'}, ${4:-now() - interval '1 hour'}, 'Business changed hands') ->> 'id'"; }
approve() { srv "select public.zella_number_move_decide('${U}10', '$1', true, 'Consent checked') ->> 'status'" > /dev/null; }
stop() { as "$1" "select public.zella_business_number_move_stop('$2', ${3:-null}) ->> '${4:-changed}'" "${5:-aal1}"; }
list() { as "$1" "select public.zella_business_number_moves('$2')::text" "${3:-aal1}"; }

# ---- the gap, before the file: the business has no way to stop a move of its own number
M0=$(prep "$NA1" "$BB")
[ "$(as "${U}01" "select public.zella_number_move_cancel('${U}01', '$M0', 'Stop it')" | grep -c 'permission denied')" = 1 ] && ok "before: the owner can't stop a move of its own number (the gap D-93 closes)" || bad "before"
# the gap the tenant isolation review found (TEN-8): before the file, the losing business's prepare audit row names the
# receiving business by id
[ "$(q "select count(*) from public.audit_logs where action = 'telephony.number_move_prepared' and entity_id = '$M0' and business_id = '$BA' and new_data::text like '%$BB%'")" = 1 ] \
  && ok "before: the losing business's prepare audit row names the receiving business (the gap this file closes)" || bad "before audit"
srv "select public.zella_number_move_cancel('${U}09', '$M0', 'Test set up')" > /dev/null

# ---- M8, the losing business's "move approved" email (sql/zella_email_number_moves.sql, on main, built, not applied):
# its trigger function exactly as main makes it, with stand-ins for the email calls it makes, which record what would
# be queued (nothing is emailed). CodeAnt on #275 (P1): its consent note check must match this file's helper.
q "create table public.zr_m8 (kind text, move text, data jsonb);
   create function public.zella_business_email(p_business uuid, p_kind text, p_key text, p_facts jsonb, p_people jsonb) returns uuid
     language sql as \$\$ insert into public.zr_m8 values ('email', p_key, p_facts) returning null::uuid \$\$;
   create function public.zella_email_people(p_business uuid, p_roles text[], p_location uuid default null) returns jsonb language sql as \$\$ select '[]'::jsonb \$\$;
   create function public.zella_email_failed(p_business uuid, p_kind text) returns void language sql as \$\$ insert into public.zr_m8 values ('failed', p_kind, null) \$\$;
   create function public.zella_location_phone_text(p text) returns text language sql as \$\$ select p \$\$;
   create or replace function public.zella_business_time_text(p_business uuid, p_at timestamptz, p_zone boolean) returns text language sql as \$\$ select p_at::text \$\$" > /dev/null \
  || bad "M8 stand-ins"
sed -n '/^create or replace function public.zella_email_number_move_trg/,/^end \$\$;/p' "$REPO/sql/zella_email_number_moves.sql" | "${P[@]}" -f - > /dev/null \
  && q "create trigger zella_email_number_move after update of status on public.number_moves for each row execute function public.zella_email_number_move_trg()" > /dev/null \
  || bad "M8 trigger as main makes it"
[ "$(q "select md5(pg_get_functiondef('public.zella_email_number_move_trg()'::regprocedure))")" = b44d9626b5121b205e43232d6f5b4a0a ] \
  && ok "M8's trigger function is main's version (b44d9626)" || bad "M8 version"
m8() { q "select count(*) from public.zr_m8 where kind = 'email' and move = '$1'"; }

# ---- read committed only, then the standard cycle
e=$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$REPO/sql/$M.sql" 2>&1 | grep -m1 -o 'ISOLATION_REQUIRED')
[ "$e" = ISOLATION_REQUIRED ] && ok "refuses to run at repeatable read" || bad "isolation: $e"
apply_cycle $M

# ---- who sees the move (D-93, §27), and that the receiving business is never named (TEN-8)
M1=$(prep "$NA1" "$BB")
L=$(list "${U}01" "$BA")
[ "$(jq -r 'length' <<< "$L")/$(jq -r '.[0].status' <<< "$L")/$(jq -r '.[0].number' <<< "$L")" = "1/prepared/+15555550101" ] && ok "the owner sees the open move of its own number" || bad "owner list $L"
! grep -q "$BB" <<< "$L" && ! grep -qi "birchwood" <<< "$L" && ok "the list never names the receiving business, by name or id" || bad "leak $L"
[ "$(list "${U}02" "$BA" | jq -r 'length')" = 1 ] && ok "an admin sees it too" || bad "admin list"
r="$(list "${U}03" "$BA")/$(list "${U}04" "$BA")/$(list "${U}05" "$BA")/$(list "${U}06" "$BA")/$(list "${U}11" "$BA")"
[ "$r" = "NOT_ALLOWED/NOT_ALLOWED/NOT_ALLOWED/NOT_ALLOWED/NOT_ALLOWED" ] && ok "manager, staff, viewer and the other business's owner and admin can't list A's moves" || bad "list refusals $r"
[ "$(list "${U}06" "$BB" | jq -r 'length')" = 0 ] && ok "the receiving business sees nothing of the move" || bad "receiver list"
M2=$(prep "$NA2" "$BB" "'Approved by Birchwood Diner on a call'")
[ "$(list "${U}01" "$BA" | jq -r --arg m "$M2" '.[] | select(.id == $m) | .consent_note')" = null ] && ok "a consent note that names the receiving business is held back" || bad "note held"
[ "$(list "${U}01" "$BA" | jq -r --arg m "$M1" '.[] | select(.id == $m) | .consent_note')" = "Owner Pat agreed by email, ticket 1001" ] && ok "a consent note that doesn't is shown as recorded" || bad "note shown"
# the prepare audit rows on each business name no other business, and carry a consent note or reason only once the
# note check clears it; the full record is a platform audit row with no business (TEN-8, SEC-14, DB-13)
pa() { q "select coalesce(string_agg(new_data::text, ' '), '') from public.audit_logs where action = 'telephony.number_move_prepared' and entity_id = '$1' and business_id ${2}"; }
A1=$(pa "$M1" "= '$BA'"); A2=$(pa "$M2" "= '$BA'"); R1=$(pa "$M1" "= '$BB'")
[ -n "$A1" ] && [ -n "$A2" ] && ! grep -q "$BB" <<< "$A1$A2" && ! grep -qi birchwood <<< "$A1$A2" \
  && ok "the losing business's prepare audit rows never name the receiving business, by id or in the note" || bad "losing audit row: $A1 / $A2"
[ "$(jq -r '.consent' <<< "$A1")/$(jq -r '.consent' <<< "$A2")" = "Owner Pat agreed by email, ticket 1001/null" ] \
  && ok "the losing business's row keeps a consent note only when it doesn't name the receiver" || bad "losing consent: $A1 / $A2"
[ -n "$R1" ] && ! grep -q "$BA" <<< "$R1" && ! grep -q "Owner Pat" <<< "$R1" \
  && ok "the receiving business's prepare audit row names no other business and no consent note" || bad "receiving audit row: $R1"
PL=$(pa "$M2" "is null")
[ "$(jq -r '[.from_business, .to_business, .consent] | join("/")' <<< "$PL")" = "$BA/$BB/Approved by Birchwood Diner on a call" ] \
  && ok "a platform audit row with no business keeps the full record: both businesses and the whole note" || bad "platform audit row: $PL"
NA7=$(num "$BA" +15555550108)
M8=$(srv "select public.zella_number_move_prepare('${U}09', '$NA7', '$BB', 'Owner Pat agreed', now() - interval '1 hour', 'Test Acme Salons sold this line to Birchwood Diner') ->> 'id'")
[ "$(jq -r '.reason' <<< "$(pa "$M8" "= '$BA'")")/$(jq -r '.reason' <<< "$(pa "$M8" "= '$BB'")")" = "null/null" ] \
  && ok "a reason that names the other business is left out of both businesses' rows" || bad "reason: $(pa "$M8" "is not null")"
srv "select public.zella_number_move_cancel('${U}09', '$M8', 'Test set up')" > /dev/null
# the other business's id in a note or a reason is held back like its name, written with or without dashes and in any
# case (CodeAnt, PR #275; TEN-8)
NA8=$(num "$BA" +15555550109); BBX=$(tr -d '-' <<< "$BB" | tr 'a-f' 'A-F')
M9=$(srv "select public.zella_number_move_prepare('${U}09', '$NA8', '$BB', 'Agreed for business $BB', now() - interval '1 hour', 'Moving to $BBX, from $BA') ->> 'id'")
[ "$(jq -r '.consent' <<< "$(pa "$M9" "= '$BA'")")/$(jq -r '.reason' <<< "$(pa "$M9" "= '$BA'")")/$(jq -r '.reason' <<< "$(pa "$M9" "= '$BB'")")" = "null/null/null" ] \
  && [ "$(list "${U}01" "$BA" | jq -r --arg m "$M9" '.[] | select(.id == $m) | .consent_note')" = null ] \
  && ok "a note or reason with the other business's id, with or without dashes, is held back from both businesses" \
  || bad "id in a note: $(pa "$M9" "is not null") / $(list "${U}01" "$BA" | jq -c --arg m "$M9" '.[] | select(.id == $m)')"
srv "select public.zella_number_move_cancel('${U}09', '$M9', 'Test set up')" > /dev/null
# the name written another way (CodeAnt, PR #275): "&" as "and", other spacing, case and punctuation still name it
BD=$(mkbiz 'Test Hart & Bloom' 'America/Chicago'); NA5=$(num "$BA" +15555550106); NA6=$(num "$BA" +15555550107)
M6=$(prep "$NA5" "$BD" "'Test Hart and Bloom agreed on a call'"); M7=$(prep "$NA6" "$BB" "'Approved by BIRCHWOOD  DINER.'")
[ "$(list "${U}01" "$BA" | jq -r --arg a "$M6" --arg b "$M7" '[.[] | select(.id == $a or .id == $b) | .consent_note] | map(tostring) | join("/")')" = "null/null" ] \
  && ok "a note naming the receiver with \"and\" for \"&\", or other spacing and case, is held back too" || bad "note spelled another way: $(list "${U}01" "$BA" | jq -c '[.[] | .consent_note]')"
# CodeAnt on #275 (P1): the M8 email uses the same rule, so neither move's note is emailed to the losing business's
# owners (the email is held and a person is alerted); a note that doesn't name the receiver is queued as before
approve "$M6"; approve "$M7"
[ "$(m8 "$M6")/$(m8 "$M7")" = "0/0" ] && [ "$(q "select count(*) from public.zr_m8 where data::text ilike '%hart%' or data::text ilike '%birchwood%'")" = 0 ] \
  && ok "M8: a consent note naming the receiver another way (\"and\" for \"&\", spacing, case) is never emailed (TEN-8)" || bad "M8 held: $(m8 "$M6")/$(m8 "$M7")"

# ---- every open move is listed (CodeAnt, PR #275): one open move per number, so the list is bounded by the business's
# numbers and none is cut off; the server says whether the 24 hour hold is still on (never the device's clock)
for i in $(seq 10 34); do
  n=$(num "$BA" "+155555502$i"); mv=$(prep "$n" "$BC")
  [ "$i" = 10 ] && { approve "$mv"; HELD=$mv; }
  [ "$i" = 11 ] && { approve "$mv"; q "update public.number_moves set hold_until = now() - interval '1 minute' where id = '$mv'" > /dev/null; FREE=$mv; }
done
L=$(list "${U}01" "$BA")
[ "$(m8 "$HELD")" = 1 ] && ok "M8: a note that doesn't name the receiver is queued once, as before" || bad "M8 queued: $(m8 "$HELD")"
[ "$(jq -r 'length' <<< "$L")" = "$(q "select count(*) from public.number_moves where from_business = '$BA' and status in ('prepared', 'approved')")" ] \
  && [ "$(jq -r 'length' <<< "$L")" -gt 20 ] && ok "every open move is listed, more than 20 too ($(jq -r 'length' <<< "$L"))" || bad "open moves cut off: $(jq -r 'length' <<< "$L")"
[ "$(jq -r --arg m "$HELD" '.[] | select(.id == $m) | .on_hold' <<< "$L")/$(jq -r --arg m "$FREE" '.[] | select(.id == $m) | .on_hold' <<< "$L")/$(jq -r --arg m "$M1" '.[] | select(.id == $m) | .on_hold' <<< "$L")" = "true/false/false" ] \
  && ok "the server says whether the hold is still on: held, ended, not approved" || bad "on_hold $(jq -c '[.[] | {status, on_hold}] | unique' <<< "$L")"
q "update public.number_moves set status = 'cancelled', hold_until = null, decided_at = coalesce(decided_at, now()) where to_business = '$BC' and from_business = '$BA'" > /dev/null

# ---- who may stop it
r="$(stop "${U}03" "$M1")/$(stop "${U}04" "$M1")/$(stop "${U}05" "$M1")/$(stop "${U}06" "$M1")/$(stop "${U}11" "$M1")"
[ "$r" = "NOT_ALLOWED/NOT_ALLOWED/NOT_ALLOWED/NOT_ALLOWED/NOT_ALLOWED" ] && ok "manager, staff, viewer and the receiving business's owner and admin can't stop it" || bad "stop refusals $r"
[ "$(q "select status from public.number_moves where id = '$M1'")" = prepared ] && ok "a refusal changes nothing" || bad "refusal wrote"
[ "$(stop "${U}02" "$M1" "'We never agreed'")/$(stop "${U}02" "$M1")" = "true/false" ] && ok "an admin stops a move before it is approved; again changes nothing" || bad "admin stop"
[ "$(q "select status || '/' || (stopped_at is not null) || '/' || stopped_by from public.number_moves where id = '$M1'")" = "cancelled/true/${U}02" ] && ok "the move is cancelled, with when and who stopped it" || bad "row"
[ "$(q "select count(*) from public.audit_logs where action = 'telephony.number_move_stopped' and entity_id = '$M1' and business_id = '$BA' and user_id = '${U}02' and new_data ->> 'by' = 'admin'")/$(q "select count(*) from public.audit_logs where action = 'telephony.number_move_stopped' and entity_id = '$M1' and business_id = '$BB' and user_id is null")" = "1/1" ] \
  && ok "audited once on each business; the receiving business's row names no person (DB-13, TEN-8)" || bad "audit"
# the row is read first, so a failed query never passes as "no leak" (CodeAnt nitpick, PR #275)
AB=$(q "select new_data::text from public.audit_logs where action = 'telephony.number_move_stopped' and business_id = '$BB' and entity_id = '$M1'")
[ -n "$AB" ] && ! grep -q -e "$BA" -e "${U}02" -e "We never agreed" <<< "$AB" && ok "the receiving business's audit row doesn't carry the other business, the person or the reason" || bad "audit leak or unread: $AB"
[ "$(q "select count(*) from public.platform_alerts where kind = 'number_move_stopped' and business_id = '$BA' and dedupe_key = 'number_move_stopped:$M1'")" = 1 ] && ok "a platform alert asks Zella Voice to follow up" || bad "alert"
[ "$(list "${U}01" "$BA" | jq -r --arg m "$M1" '[.[] | select(.id == $m)] | length')" = 0 ] && ok "a stopped move leaves the list" || bad "list after"

approve "$M2"
[ "$(stop "${U}01" "$M2")" = true ] && [ "$(srv "select public.zella_number_move_complete('${U}07', '$M2')")" = NOT_APPROVED ] && ok "the owner stops it during the 24 hour hold, and it can't be completed" || bad "hold stop"
M3=$(prep "$NA3" "$BB"); approve "$M3"; q "update public.number_moves set hold_until = now() - interval '1 minute' where id = '$M3'" > /dev/null
[ "$(stop "${U}02" "$M3")" = true ] && ok "after the hold, until Zella Voice completes it, it can still be stopped (D-93)" || bad "after hold"
M4=$(prep "$NA4" "$BB"); approve "$M4"; q "update public.number_moves set hold_until = now() - interval '1 minute' where id = '$M4'" > /dev/null
srv "select public.zella_number_move_complete('${U}07', '$M4')" > /dev/null
[ "$(stop "${U}01" "$M4")" = NOT_STOPPABLE ] && ok "a completed move can't be stopped" || bad "completed"
[ "$(stop "${U}06" "$M4")" = NOT_ALLOWED ] && ok "nor by the business that now holds the number" || bad "new holder"
# an unknown move answers like another business's move, so the answer never tells whether a move exists (TEN-3, SEC-14)
[ "$(as "${U}01" "select public.zella_business_number_move_stop(gen_random_uuid(), null)")/$(stop "${U}06" "$M3")" = NOT_ALLOWED/NOT_ALLOWED ] \
  && ok "an unknown move answers NOT_ALLOWED, the same as another business's move" || bad "unknown: $(as "${U}01" "select public.zella_business_number_move_stop(gen_random_uuid(), null)")"

# ---- a new move needs the business's new consent (D-93)
[ "$(prep "$NA3" "$BB" "'Pat agreed'" "now() - interval '1 hour'")" = CONSENT_BEFORE_STOP ] && ok "consent from before the stop is refused for a new move" || bad "old consent"
# right after a stop, a consent time ahead of now is refused (backend review of #273): "the next minute" typed at once
# would pass D-234 with no new consent. Only a number its business has stopped a move of; 5 minutes ahead stays
# allowed for any other number (clock drift on the admin's device)
[ "$(prep "$NA3" "$BB" "'Pat agreed again'" "date_trunc('minute', now()) + interval '1 minute'")" = CONSENT_IN_FUTURE ] \
  && ok "right after a stop, consent typed for the next minute (ahead of now) is refused (CONSENT_IN_FUTURE)" || bad "future consent after a stop: $(prep "$NA3" "$BB" "'x'" "date_trunc('minute', now()) + interval '1 minute'")"
[ "$(prep "$NA3" "$BB" "'Pat agreed again'" "now() + interval '4 minutes'")" = CONSENT_IN_FUTURE ] && ok "and so is consent 4 minutes ahead" || bad "4 minutes ahead after a stop"
NA9=$(num "$BA" +15555550110)
[[ "$(prep "$NA9" "$BB" "'Pat agreed'" "now() + interval '2 minutes'")" =~ ^[0-9a-f-]{36}$ ]] && ok "a number with no stop still takes consent up to 5 minutes ahead, as before" || bad "no stop, 2 minutes ahead"
srv "select public.zella_number_move_cancel('${U}09', id, 'Test clean up') from public.number_moves where phone_number_id = '$NA9' and status = 'prepared'" > /dev/null
# consent recorded for the minute after the stop's minute (D-234), once that minute has come: the stops are moved two
# minutes back, as if the business's new consent came later
q "update public.number_moves set stopped_at = stopped_at - interval '2 minutes' where phone_number_id = '$NA3' and stopped_at is not null" > /dev/null
[[ "$(prep "$NA3" "$BB" "'Pat agreed again'" "(select date_trunc('minute', max(stopped_at)) + interval '1 minute' from public.number_moves where phone_number_id = '$NA3')")" =~ ^[0-9a-f-]{36}$ ]] && ok "new consent after the stop is accepted" || bad "new consent"
[[ "$(prep "$NC" "$BB")" =~ ^[0-9a-f-]{36}$ ]] && ok "another business's number is not affected by A's stops" || bad "other number"
# the admin form records consent to the minute (datetime-local), so consent typed for the stop's own minute may predate
# the stop (stopped 10:30:55, consent 10:30:01): it counts only from the minute after the stop's minute (D-234, CodeAnt
# on #273); a minute earlier is from before it too (CodeAnt, PR #275)
[ "$(stop "${U}01" "$M6")" = true ] || bad "stop M6"
q "update public.number_moves set stopped_at = date_trunc('minute', now()) - interval '2 minutes' + interval '30 seconds' where id = '$M6'" > /dev/null
SM="(select date_trunc('minute', stopped_at) from public.number_moves where id = '$M6')"
[ "$(prep "$NA5" "$BD" "'Pat agreed'" "$SM - interval '1 minute'")" = CONSENT_BEFORE_STOP ] && ok "consent recorded a minute before the stop's minute is refused" || bad "minute before"
[ "$(prep "$NA5" "$BD" "'Pat agreed'" "$SM")" = CONSENT_BEFORE_STOP ] && ok "consent recorded for the stop's own minute (it may predate the stop) is refused (D-234)" || bad "same minute: $(prep "$NA5" "$BD" "'x'" "$SM")"
[ "$(prep "$NA5" "$BD" "'Pat agreed'" "$SM + interval '59 seconds'")" = CONSENT_BEFORE_STOP ] && ok "consent at the last second of the stop's minute is refused too" || bad "same minute, last second"
[[ "$(prep "$NA5" "$BD" "'Pat agreed after the stop'" "$SM + interval '1 minute'")" =~ ^[0-9a-f-]{36}$ ]] && ok "consent recorded for the minute after the stop's minute is accepted (D-234)" || bad "next minute: $(prep "$NA5" "$BD" "'x'" "$SM + interval '1 minute'")"

# ---- two step sign in; anonymous
M5=$(q "select id from public.number_moves where phone_number_id = '$NA3' and status = 'prepared'")
q "insert into auth.mfa_factors (id, user_id, factor_type, status) values (gen_random_uuid(), '${U}01', 'totp', 'verified')" > /dev/null
[ "$(stop "${U}01" "$M5" null changed aal1)/$(list "${U}01" "$BA" aal1)/$(stop "${U}01" "$M5" null changed aal2)" = "MFA_REQUIRED/MFA_REQUIRED/true" ] && ok "an owner with two step sign in set up must use it (SEC-17)" || bad "mfa"
[ "$("${P[@]}" -c "set role anon" -c "select public.zella_business_number_moves('$BA')" 2>&1 | grep -c 'permission denied')" = 1 ] && ok "anonymous callers can't run it" || bad "anon"

# M8's own file can't be applied after this one (it would bring back the narrower note check): it refuses, nothing changes
q "alter function public.zella_email_number_move_trg() rename to zr_m8_hidden" > /dev/null
OUT=$("${P[@]}" -f "$REPO/sql/zella_email_number_moves.sql" 2>&1)
q "alter function public.zr_m8_hidden() rename to zella_email_number_move_trg" > /dev/null
[[ "$OUT" == *"apply this file before sql/zella_business_number_moves.sql"* ]] && ok "M8's file applied after this one refuses (it would undo the wider note rule)" || bad "M8 order: $OUT"

# ---- the rollback keeps the record; a different prepare stops the file
rollback $M; [ "$(rollback_err $M)" = ROLLBACK_BLOCKED ] && ok "the rollback refuses once a stop is recorded (roll forward)" || bad "rollback blocked: $(rollback_err $M)"
q "update public.number_moves set stopped_at = null, stopped_by = null" > /dev/null
# the archived M8 function is run only when it is the pair this file made, whole: its stored md5 and the md5 of its
# text both sql/zella_email_number_moves.sql's b44d9626 (the rollback hardening, as #291's and #740's); a missing
# archive row is ROLLBACK_ARCHIVE_MISSING; a re-run of the file checks the same pairing. Nothing changes.
AW="where migration = '$M' and signature = 'public.zella_email_number_move_trg()'"
TRG="select md5(pg_get_functiondef('public.zella_email_number_move_trg()'::regprocedure))"
[ "$(q "select count(*) from public.zella_function_archive $AW and definition_md5 = 'b44d9626b5121b205e43232d6f5b4a0a' and md5(definition) = definition_md5")/$(q "$TRG")" = "1/15bad7b4802312397485e53d1ae23b36" ] \
  && ok "M8's original is archived whole, and M8's function is this file's version" || bad "archive pair: $(q "select definition_md5 from public.zella_function_archive $AW")/$(q "$TRG")"
q "update public.zella_function_archive set definition_md5 = md5('x') $AW" > /dev/null; S1=$(snapshot)
[ "$(rollback_try $M)" = ROLLBACK_DRIFT ] && [ "$(snapshot)" = "$S1" ] && ok "rollback refuses an archive row whose stored md5 isn't M8's original, nothing changed" || bad "archive md5: $(rollback_err $M)"
apply $M; grep -q VERSION_MISMATCH "$ZLOG/apply_$M" && [ "$(snapshot)" = "$S1" ] && ok "a re-run refuses it too, nothing changed" || bad "re-run archive md5: $(apply_err $M)"
q "update public.zella_function_archive set definition_md5 = 'b44d9626b5121b205e43232d6f5b4a0a', definition = definition || ' ' $AW" > /dev/null; S1=$(snapshot)
[ "$(rollback_try $M)" = ROLLBACK_DRIFT ] && [ "$(snapshot)" = "$S1" ] && ok "rollback refuses an archived text that isn't M8's original, nothing changed" || bad "archive text: $(rollback_err $M)"
apply $M; grep -q VERSION_MISMATCH "$ZLOG/apply_$M" && [ "$(snapshot)" = "$S1" ] && ok "a re-run refuses it too, nothing changed" || bad "re-run archive text: $(apply_err $M)"
q "update public.zella_function_archive set definition = left(definition, length(definition) - 1) $AW" > /dev/null
q "create table public.zr_arch as select * from public.zella_function_archive $AW; delete from public.zella_function_archive $AW" > /dev/null; S1=$(snapshot)
[ "$(rollback_try $M)" = ROLLBACK_ARCHIVE_MISSING ] && [ "$(snapshot)" = "$S1" ] && ok "rollback with no archive row: ROLLBACK_ARCHIVE_MISSING, nothing changed" || bad "archive missing: $(rollback_err $M)"
apply $M; grep -q VERSION_MISMATCH "$ZLOG/apply_$M" && [ "$(snapshot)" = "$S1" ] && ok "a re-run with no archive row refuses, nothing changed" || bad "re-run archive missing: $(apply_err $M)"
q "insert into public.zella_function_archive select * from public.zr_arch; drop table public.zr_arch" > /dev/null
rollback $M && [ "$(q "$TRG")" = b44d9626b5121b205e43232d6f5b4a0a ] && [ "$(q "select count(*) from public.zella_function_archive $AW")" = 0 ] \
  && ok "the paired archive rolls back: M8's original is back, its archive row gone" || bad "paired rollback: $(rollback_err $M)"
q "create or replace function public.zella_number_move_prepare(p_actor uuid, p_number uuid, p_to uuid, p_consent_note text, p_consent_at timestamptz, p_reason text) returns jsonb language sql as \$\$ select '{}'::jsonb \$\$" > /dev/null
S0=$(snapshot); apply $M
grep -q VERSION_MISMATCH "$ZLOG/apply_$M" && [ "$(snapshot)" = "$S0" ] && ok "a prepare function it wasn't written for: VERSION_MISMATCH, nothing changes" || bad "guard: $(apply_err $M)"
loc_done
