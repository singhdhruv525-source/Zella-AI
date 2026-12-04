#!/usr/bin/env bash
# sql/zella_number_moves.sql on an isolated database (tests/lib/aiphone_fixtures.sh), never production. Made up
# numbers and businesses only; nothing calls a provider. Checks: applies, again, rolls back, again, applies again;
# any telephony admin prepares with the losing business's consent; the owner or the partner approve, never the one
# who prepared, never another admin; a 24 hour hold; completing moves the number paused, audited on both businesses;
# stale and duplicate moves refused; cancel; the list masks numbers; no direct writes; grants; rollback refuses while a
# move is open and keeps every row.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; DB=${DB:-zaip_nummoves}
. "$REPO/tests/lib/aiphone_fixtures.sh"
F="$REPO/sql/zella_number_moves.sql"; RB="$REPO/sql/rollback/zella_number_moves_rollback.sql"
state() { q "select (select count(*) from pg_proc where proname like 'zella_number_move%') || '/' || (to_regclass('public.number_moves') is not null)"; }
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = "5/true" ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = "5/true" ] && ok "applies again (idempotent)" || bad "second apply"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(state)" = "0/true" ] && ok "rolls back (keeps the table)" || bad "rollback: $(state)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = "5/true" ] && ok "applies again after the rollback" || bad "re-apply"

G="$REPO/sql/zella_phone_routing_identity.sql"; GRB="$REPO/sql/rollback/zella_phone_routing_identity_rollback.sql"
for migration in "$G" "$G" "$GRB" "$GRB" "$G"; do
  output=$("${P[@]}" -f "$migration" 2>&1) && ok "routing identity migration: $(basename "$migration")" \
    || { bad "$output"; finish; exit 1; }
done

for edit in "e164 = '+15125550999'" "vapi_phone_number_id = null" "vapi_phone_number_id = 'another-id'"; do
  [ "$(srv "update public.business_phone_numbers set $edit where id = '$NA'")" = "PHONE_ROUTING_ID_IMMUTABLE" ] \
    && ok "registered routing identity edit refused: $edit" || bad "routing identity edit: $edit"
done
[ "$(srv "update public.business_phone_numbers set vapi_phone_number_id = 'vapi-test-s', label = 'Linked' where id = '$NS' returning vapi_phone_number_id || '/' || label")" = "vapi-test-s/Linked" ] \
  && ok "first provider link and label edit succeed" || bad "first provider link"
[ "$(srv "select public.zella_business_for_number('+15125550201', 'vapi-test-a', null)")" = "$A" ] \
  && ok "rejected identity edits leave inbound routing with the original business" || bad "inbound routing changed"

prep() { srv "select public.zella_number_move_prepare('$1', '$2', '$3', ${4:-'Owner Pat agreed by email, ticket 1001'}, ${5:-now() - interval '1 hour'}, ${6:-'Business changed hands'})${7:-->> 'id'}"; }
dec() { srv "select public.zella_number_move_decide('$1', '$2', $3, ${4:-'Consent checked'})${5:-->> 'status'}"; }
[ "$(prep "${U}5" "$NA" "$B")" = "NOT_ALLOWED" ] && ok "a read only admin can't prepare a move" || bad "read only"
[ "$(prep "${U}4" "$NA" "$B")" = "NOT_ALLOWED" ] && ok "support can't either" || bad "support"
[ "$(prep "${U}3" "$NA" "$B" "''")" = "CONSENT_REQUIRED" ] && ok "the losing business's consent is required" || bad "consent"
[ "$(prep "${U}3" "$NA" "$B" "'Pat agreed'" "now() + interval '1 day'")" = "CONSENT_IN_FUTURE" ] && ok "consent can't be dated in the future" || bad "consent future"
[ "$(prep "${U}3" "$NA" "$B" null null "' '")" = "REASON_REQUIRED" ] && ok "a reason is required" || bad "reason"
[ "$(prep "${U}3" "$NA" "$A")" = "SAME_BUSINESS" ] && ok "moving to the same business is refused" || bad "same"
[ "$(prep "${U}3" "ca000000-0000-0000-0000-0000000001ff" "$B")" = "NUMBER_NOT_FOUND" ] && ok "an unknown number is refused" || bad "unknown number"
M1=$(prep "${U}3" "$NA" "$B")
[[ "$M1" =~ ^[0-9a-f-]{36}$ ]] && ok "platform operations prepares a move from Maple to Birch" || bad "prepare: $M1"
[ "$(q "select business_id from public.business_phone_numbers where id = '$NA'")" = "$A" ] && ok "preparing changes nothing yet" || bad "prepared moved"
[ "$(prep "${U}3" "$NA" "$C")" = "MOVE_OPEN" ] && ok "one open move per number" || bad "open"
[ "$(q "select count(distinct business_id) from public.audit_logs where action = 'telephony.number_move_prepared' and entity_id = '$M1'")" = "2" ] && ok "audited on both businesses" || bad "audit prepare"
[ "$(dec "${U}3" "$M1" true)" = "APPROVER_REQUIRED" ] && ok "the admin who prepared it can't approve" || bad "preparer"
[ "$(dec "${U}7" "$M1" true)" = "APPROVER_REQUIRED" ] && ok "billing can't approve" || bad "billing"
[ "$(dec "${U}2" "$M1" true "''")" = "REASON_REQUIRED" ] && ok "approving needs a reason" || bad "decide reason"
[ "$(dec "${U}2" "$M1" true)" = "approved" ] && ok "the partner approves (AA14)" || bad "partner approves"
[ "$(q "select round(extract(epoch from hold_until - decided_at) / 3600) from public.number_moves where id = '$M1'")" = "24" ] && ok "a 24 hour hold starts" || bad "hold"
[ "$(srv "select public.zella_number_move_complete('${U}1', '$M1')")" = "ON_HOLD" ] && ok "nobody completes it during the hold, not even the owner" || bad "on hold"
[ "$(srv "select public.zella_number_move_complete('${U}3', '$M1')")" = "APPROVER_REQUIRED" ] && ok "another admin can't complete it" || bad "complete other"
q "update public.number_moves set hold_until = now() - interval '1 minute' where id = '$M1'" > /dev/null
[ "$(srv "select public.zella_number_move_complete('${U}1', '$M1') ->> 'number_status'")" = "paused" ] && ok "after the hold the owner completes it" || bad "complete"
[ "$(q "select business_id || '/' || status from public.business_phone_numbers where id = '$NA'")" = "$B/paused" ] && ok "the number now belongs to Birch, paused until it is linked" || bad "moved"
[ "$(q "select e164 || '/' || vapi_phone_number_id from public.business_phone_numbers where id = '$NA'")" = "+15125550201/vapi-test-a" ] \
  && ok "approved move keeps both routing identities" || bad "move changed routing identities"
[ "$(srv "select public.zella_business_for_number('+15125550201', 'vapi-test-a', '$A') is null")" = "t" ] \
  && ok "paused moved number does not use the old business fallback" || bad "paused routing"
[ "$(q "select count(distinct business_id) from public.audit_logs where action = 'telephony.number_move_completed' and entity_id = '$M1'")" = "2" ] && ok "completion audited on both businesses" || bad "audit complete"
# owner prepares; owner can't approve own; reject; cancel
M2=$(prep "${U}1" "$NB" "$C")
[ "$(dec "${U}1" "$M2" true)" = "OWN_REQUEST" ] && ok "the owner can't approve a move they prepared" || bad "own"
[ "$(dec "${U}2" "$M2" false "'Consent unclear'")" = "rejected" ] && ok "the partner rejects it" || bad "reject"
M3=$(prep "${U}3" "$NB" "$C")
[ "$(srv "select public.zella_number_move_cancel('${U}4', '$M3', 'Not mine')")" = "NOT_ALLOWED" ] && ok "someone else can't cancel a move" || bad "cancel other"
[ "$(srv "select public.zella_number_move_cancel(null, '$M3', 'No actor')")" = "NOT_ALLOWED" ] && ok "with no actor nobody can cancel a move (fails closed)" || bad "cancel null actor"
mc() { srv "select m ->> 'can_cancel' from jsonb_array_elements(public.zella_number_moves('$1', 50)) m where m ->> 'id' = '$2'"; }
[ "$(mc "${U}3" "$M3")/$(mc "${U}2" "$M3")/$(mc "${U}4" "$M3")/$(mc "${U}1" "$M1")" = "true/true/false/false" ] \
  && ok "the list says who may cancel: the preparer and the partner on an open move, not support, nobody on a completed one" || bad "can_cancel"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && bad "rollback with an open move" || ok "rollback refuses while a move is open"
[ "$(srv "select public.zella_number_move_cancel('${U}3', '$M3', 'Business changed its mind') ->> 'status'")" = "cancelled" ] && ok "the admin who prepared it cancels it" || bad "cancel"
M4=$(prep "${U}3" "$NB" "$C"); dec "${U}1" "$M4" true > /dev/null
q "update public.business_phone_numbers set business_id = '$A' where id = '$NB'" > /dev/null
q "update public.number_moves set hold_until = now() - interval '1 minute' where id = '$M4'" > /dev/null
[ "$(srv "select public.zella_number_move_complete('${U}2', '$M4')")" = "STALE" ] && [ "$(q "select business_id from public.business_phone_numbers where id = '$NB'")" = "$A" ] \
  && ok "if the number changed business since, completing is refused (STALE)" || bad "stale"
srv "select public.zella_number_move_cancel('${U}1', '$M4', 'Stale move')" > /dev/null
v=$(srv "select (m ->> 'number') || '/' || (m ->> 'from_business_name') || '/' || (m ->> 'to_business_name') from jsonb_array_elements(public.zella_number_moves('${U}5', 50)) m where m ->> 'id' = '$M1'")
[ "$v" = "…0201/Maple Test Salon/Birch Test Salon" ] && ok "the list shows the last 4 digits and both businesses" || bad "list: $v"
[ "$(q "select count(*) from public.audit_logs where action like 'telephony.number_move%' and new_data::text like '%5125550201%'")" = "0" ] && ok "no audit row holds the full number (PRV-7)" || bad "audit number"
[ "$(srv "insert into public.number_moves (phone_number_id, e164, from_business, to_business, reason, consent_note, consent_at, prepared_by) values ('$NB', '+15125550202', '$A', '$C', 'sneak', 'sneak', now(), '${U}3')" | grep -c 'permission denied')" = "1" ] \
  && ok "the server key can't write moves directly" || bad "direct"
for fn in "zella_number_move_prepare(uuid,uuid,uuid,text,timestamptz,text)" "zella_number_move_decide(uuid,uuid,boolean,text)" "zella_number_move_complete(uuid,uuid)" "zella_number_moves(uuid,integer)"; do
  [ "$(q "select has_function_privilege('authenticated', 'public.$fn', 'execute')::text || has_function_privilege('service_role', 'public.$fn', 'execute')::text")" = "falsetrue" ] && ok "only the server calls $fn" || bad "grant $fn"
done
n=$(q "select count(*) from public.number_moves")
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(state)" = "0/true" ] && [ "$(q "select count(*) from public.number_moves")" = "$n" ] && ok "rollback keeps all $n moves" || bad "final rollback"
finish
