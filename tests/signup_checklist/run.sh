#!/usr/bin/env bash
# Self sign-up part 4, the checklist after payment (sql/zella_signup_checklist.sql; ARCHITECTURE §10.21 step 9, D-320,
# D-321, D-332), on an ISOLATED copy of production's schema (tests/lib/build_live.sh plus the pending files it needs, in
# deploy order), never production (QA-1). Made up people, businesses and numbers only (SEC-4).
# BEFORE=1 runs the same checks against a file that changes nothing, to show they fail without it.
# Checks: the switches (self_signup_live, setup_test_calls_live); only the caller's own PAID application (not before,
# not after submitted); the ID photo (the upload check refuses another tenant's business, the server only record, the
# file path rules, a rejected photo needs a new one); the phone choice (an area code only for a new number, nothing
# bought; the own number stored server only, masked for the applicant, never in the audit); notifications (texts not
# yet, a channel and an event needed); the test call (off: refused; 3 a day); Submit (the required items, then
# submitted and the owners alerted; nothing changes after); isolation (another applicant, anon, the server only
# columns and functions); the rollback is exact, refuses while in use, twice, applies again; drift refused.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zsck_run_$$}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zsck_live_tpl}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists \"$DB\"" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" > /dev/null || { echo "FAIL build"; exit 1; }
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1"; }
for f in zella_renewal_checkout zella_autopay_consent zella_self_signup zella_signup_checkout; do
  "${P[@]}" -f "$REPO/sql/$f.sql" > /dev/null 2>&1 || { echo "FAIL prerequisite $f: $("${P[@]}" -f "$REPO/sql/$f.sql" 2>&1 | grep -m1 ERROR)"; exit 1; }
done
F="$REPO/sql/zella_signup_checklist.sql"; RB="$REPO/sql/rollback/zella_signup_checklist_rollback.sql"
if [ "${BEFORE:-}" = 1 ]; then T=$(mktemp); printf 'begin;\ncommit;\n' > "$T"; F="$T"; RB="$T"; fi
pick() { local o; o=$(cat); if grep -q 'ERROR:' <<< "$o"; then grep -m1 'ERROR:' <<< "$o" | sed -E 's/^.*ERROR: +([A-Z_]+)([: ].*)?$/\1/; s/^.*ERROR: +(.*)$/\1/'; else grep -v '^$' <<< "$o" | tail -1; fi; }
as() { "${P[@]}" -c "set client_min_messages = warning" -c "begin" \
  -c "select set_config('request.jwt.claims', json_build_object('sub', '$1', 'role', 'authenticated')::text, true)" \
  -c "set local role authenticated" -c "$2" -c "commit" 2>&1 | pick; }
anon() { "${P[@]}" -c "begin" -c "set local role anon" -c "$1" -c "commit" 2>&1 | sed -E 's/^.*ERROR: +(.*)/\1/' | tail -1; }
srv() { "${P[@]}" -c "set client_min_messages = warning" -c "$1" 2>&1 | pick; }

U=5d000000-0000-0000-0000-0000000000
A1=${U}a1; A2=${U}a2; A3=${U}a3; B1=5d000000-0000-0000-0000-0000000001b1; B2=5d000000-0000-0000-0000-0000000001b2; B3=5d000000-0000-0000-0000-0000000001b3
IND=$(q "select id from public.industries where slug = 'plumbing'")
q "insert into auth.users (id, email, invited_at) values ('$A1','alex@examplepipe.test',now()), ('$A2','sam@otherpipe.test',now()), ('$A3','kim@thirdpipe.test',now());
   insert into public.businesses (id, name, industry_id, onboarding_status, is_active, timezone, origin)
     values ('$B1', 'Example Pipe Pros', '$IND', 'started', false, 'America/Chicago', 'self_signup'),
            ('$B2', 'Other Pipe Co', '$IND', 'started', false, 'America/Chicago', 'self_signup'),
            ('$B3', 'Third Pipe Co', '$IND', 'started', false, 'America/Chicago', 'self_signup');
   insert into public.signup_applications (user_id, business_id, status) values ('$A1', '$B1', 'paid'), ('$A2', '$B2', 'paid'), ('$A3', '$B3', 'reviewed');
   update public.platform_settings set value = 'false'::jsonb where key in ('self_signup_live', 'setup_test_calls_live', 'number_orders_enabled')" > /dev/null \
  || { echo "FAIL fixtures"; exit 1; }

"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || bad "applies: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies again" || bad "second apply"

NEW="select public.zella_signup_number_reserve('new', '{\"area_code\": \"512\"}')"
# the switch
r=$(as "$A1" "$NEW"); [ "$r" = "SELF_SIGNUP_OFF" ] && ok "sign-up off: refused" || bad "signup off: $r"
r=$(as "$A1" "select (x ->> 'available') || ':' || (x -> 'application' ->> 'status') from (select public.zella_signup_checklist_status() x) s")
[ "$r" = "false:paid" ] && ok "the checklist answers while the switch is off (not available)" || bad "status off: $r"
q "update public.platform_settings set value = 'true'::jsonb where key = 'self_signup_live'" > /dev/null
r=$(as "$A3" "$NEW"); [ "$r" = "STEP_NOT_READY" ] && ok "not paid yet: refused" || bad "not paid: $r"
r=$(anon "$NEW"); [[ "$r" == *"permission denied"* ]] && ok "anon can't use the checklist" || bad "anon: $r"
r=$(as "$A1" "select (x -> 'items' ->> 'ready') || ':' || (x -> 'items' -> 'id' ->> 'state') || ':' || (x ->> 'number_search_open') || ':' || (x ->> 'test_calls_open') || ':' || (x ->> 'review_minutes') from (select public.zella_signup_checklist_status() x) s")
[ "$r" = "false:todo:false:false:10" ] && ok "a new checklist: nothing done, search and test calls not open, about 10 minutes" || bad "fresh status: $r"

# phone: a new number (the area code only)
r=$(as "$A1" "select public.zella_signup_number_reserve('new', '{\"area_code\": \"123\"}')"); [ "$r" = "BAD_AREA_CODE" ] && ok "a bad area code: refused" || bad "area: $r"
r=$(as "$A1" "select public.zella_signup_number_reserve('maybe', '{}')"); [ "$r" = "BAD_CHOICE" ] && ok "an unknown choice: refused" || bad "choice: $r"
r=$(as "$A1" "select (x -> 'items' -> 'phone' ->> 'state') || ':' || (x -> 'items' -> 'phone' ->> 'area_code') from (select public.zella_signup_number_reserve('new', '{\"area_code\": \"512\"}') x) s")
[ "$r" = "done:512" ] && ok "a new local number: the area code is kept" || bad "new number: $r"
[ "$(q "select count(*) from public.number_orders where business_id = '$B1'")" = "0" ] && ok "nothing is bought (D-320)" || bad "number order made"
# phone: keep my number by forwarding
r=$(as "$A2" "select public.zella_signup_number_reserve('keep', '{\"number\": \"12\"}')"); [ "$r" = "BAD_PHONE" ] && ok "a bad number: refused" || bad "bad phone: $r"
r=$(as "$A2" "select public.zella_signup_number_reserve('keep', '{\"number\": \"(512) 555-0142\", \"carrier\": \"pigeon\"}')"); [ "$r" = "BAD_CARRIER" ] && ok "an unknown phone company: refused" || bad "carrier: $r"
r=$(as "$A2" "select (x -> 'items' -> 'phone' ->> 'number_masked') || ':' || (x -> 'items' -> 'phone' ->> 'carrier') || ':' || (x -> 'items' -> 'phone' ->> 'forward_when') from (select public.zella_signup_number_reserve('keep', '{\"number\": \"(512) 555-0142\", \"carrier\": \"verizon\", \"forward_when\": \"no_answer\"}') x) s")
[ "$r" = "•••0142:verizon:no_answer" ] && ok "keep my number: the applicant sees it masked" || bad "keep: $r"
[ "$(q "select forward_number_e164 from public.signup_applications where user_id = '$A2'")" = "+15125550142" ] && ok "the number is stored in E.164, server only" || bad "stored number"
r=$(as "$A2" "select forward_number_e164 from public.signup_applications"); [[ "$r" == *"permission denied"* ]] && ok "the applicant can't read the stored number column" || bad "column read: $r"
[ "$(q "select count(*) from public.audit_logs where action = 'signup.phone_chosen' and new_data::text like '%5550142%'")" = "0" ] && ok "the audit never holds the number" || bad "number in audit"
# keep my number, changed later: a new phone company or forwarding choice saves without typing the number again (the
# applicant never gets it back); the stored number stays
r=$(as "$A2" "select (x -> 'items' -> 'phone' ->> 'carrier') || ':' || (x -> 'items' -> 'phone' ->> 'forward_when') from (select public.zella_signup_number_reserve('keep', '{\"keep_number\": true, \"carrier\": \"att\", \"forward_when\": \"always\"}') x) s")
[ "$r" = "att:always" ] && [ "$(q "select forward_number_e164 from public.signup_applications where user_id = '$A2'")" = "+15125550142" ] && ok "keep my number: the phone company and forwarding change, the number stays" || bad "keep change: $r"
r=$(as "$A1" "select public.zella_signup_number_reserve('keep', '{\"keep_number\": true, \"carrier\": \"att\"}')"); [ "$r" = "BAD_PHONE" ] && ok "keep_number with no stored number: refused" || bad "keep none: $r"
r=$(as "$A2" "select coalesce(public.zella_signup_number_reserve('new', '{\"area_code\": \"737\"}') -> 'items' -> 'phone' ->> 'number_masked', 'none')")
[ "$r" = "none" ] && [ "$(q "select coalesce(forward_number_e164, 'none') from public.signup_applications where user_id = '$A2'")" = "none" ] && ok "switching to a new number clears the stored number" || bad "switch: $r"

# notifications
r=$(as "$A1" "select public.zella_signup_notifications_save('{\"email\": true, \"texts\": true, \"events\": [\"new_call\"]}')"); [ "$r" = "TEXTS_NOT_AVAILABLE" ] && ok "texts: not yet" || bad "texts: $r"
r=$(as "$A1" "select public.zella_signup_notifications_save('{\"events\": [\"new_call\"]}')"); [ "$r" = "CHANNEL_REQUIRED" ] && ok "no channel: refused" || bad "channel: $r"
r=$(as "$A1" "select public.zella_signup_notifications_save('{\"email\": true, \"events\": [\"everything\"]}')"); [ "$r" = "BAD_EVENT" ] && ok "an unknown event: refused" || bad "event: $r"
r=$(as "$A1" "select public.zella_signup_notifications_save('{\"email\": true, \"events\": []}')"); [ "$r" = "EVENTS_REQUIRED" ] && ok "no event: refused" || bad "no events: $r"
r=$(as "$A1" "select (x -> 'items' -> 'notifications' ->> 'state') || ':' || (x ->> 'status') from (select public.zella_signup_notifications_save('{\"email\": true, \"app\": true, \"events\": [\"new_call\", \"urgent_call\", \"new_call\"]}') x) s")
[ "$r" = "done:paid" ] && ok "notifications saved; still paid (the ID photo is missing)" || bad "notify: $r"

# Submit before the ID photo
r=$(as "$A1" "select public.zella_signup_submit()"); [ "$r" = "CHECKLIST_INCOMPLETE" ] && ok "Submit before the ID photo: refused" || bad "early submit: $r"

# the ID photo
r=$(as "$A1" "select public.zella_signup_identity_upload_check('$B2', 'owner_identity')"); [ "$r" = "NOT_ALLOWED" ] && ok "another tenant's business: refused" || bad "cross upload: $r"
r=$(as "$A1" "select public.zella_signup_identity_upload_check('$B1', 'business_registration')"); [ "$r" = "INVALID_INPUT" ] && ok "only the ID photo kind" || bad "kind: $r"
r=$(as "$A1" "select public.zella_signup_identity_upload_check('$B1', 'owner_identity') ->> 'user_id'"); [ "$r" = "$A1" ] && ok "the upload check answers the applicant" || bad "upcheck: $r"
r=$(as "$A1" "select public.zella_signup_identity_document_add('$B1', '$A1', 'owner_identity', '$B1/owner_identity/11111111-1111-1111-1111-111111111111.jpg', 'id.jpg', 'image/jpeg', 1000)")
[[ "$r" == *"permission denied"* ]] && ok "the applicant can't record a document directly (server only)" || bad "direct add: $r"
DOC="'$B1', '$A1', 'owner_identity', '$B1/owner_identity/11111111-1111-1111-1111-111111111111.jpg', 'id.jpg', 'image/jpeg', 1000"
r=$(srv "select public.zella_signup_identity_document_add('$B1', '$A2', 'owner_identity', '$B1/owner_identity/11111111-1111-1111-1111-111111111111.jpg', 'id.jpg', 'image/jpeg', 1000)")
[ "$r" = "NOT_ALLOWED" ] && ok "a document for someone else's application: refused" || bad "wrong user: $r"
r=$(srv "select public.zella_signup_identity_document_add('$B1', '$A1', 'owner_identity', '$B2/owner_identity/11111111-1111-1111-1111-111111111111.jpg', 'id.jpg', 'image/jpeg', 1000)")
[ "$r" = "INVALID_INPUT" ] && ok "a path outside the business: refused" || bad "path: $r"
r=$(srv "select (x -> 'items' -> 'id' ->> 'state') || ':' || (x ->> 'status') from (select public.zella_signup_identity_document_add($DOC) x) s")
[ "$r" = "in_review:checklist_done" ] && ok "the ID photo: in review, and the checklist is done" || bad "doc add: $r"
[ "$(q "select status from public.business_verification_documents where business_id = '$B1' and kind = 'owner_identity'")" = "pending_review" ] && ok "it waits on the Verification desk" || bad "doc row"

# the test call (recommended)
r=$(as "$A1" "select public.zella_signup_test_call_request()"); [ "$r" = "TEST_CALLS_OFF" ] && ok "test calls off: refused, never faked" || bad "test off: $r"
q "update public.platform_settings set value = 'true'::jsonb where key = 'setup_test_calls_live'" > /dev/null
# the owner calls Ava from their own phone: the request takes no number and stores none
r=$(q "select pronargs from pg_proc where proname = 'zella_signup_test_call_request'"); [ "$r" = "0" ] && ok "the test call asks for no phone number" || bad "test args: $r"
r=$(as "$A1" "select public.zella_signup_test_call_request() -> 'items' -> 'test_call' ->> 'state'"); [ "$r" = "requested" ] && ok "a test call request is recorded" || bad "test: $r"
as "$A1" "select public.zella_signup_test_call_request()" > /dev/null; as "$A1" "select public.zella_signup_test_call_request()" > /dev/null
r=$(as "$A1" "select public.zella_signup_test_call_request()"); [ "$r" = "TEST_CALL_LIMIT" ] && ok "at most 3 test calls a day" || bad "test limit: $r"
q "update public.platform_settings set value = 'false'::jsonb where key = 'setup_test_calls_live'" > /dev/null

# Submit
r=$(as "$A1" "select public.zella_signup_submit() ->> 'status'"); [ "$r" = "submitted" ] && ok "Submit: submitted" || bad "submit: $r"
[ "$(q "select count(*) from public.platform_alerts where kind = 'signup_submitted' and business_id = '$B1'")" = "1" ] && ok "the Zella Voice owners are alerted at once" || bad "alert"
r=$(as "$A1" "select public.zella_signup_submit()"); [ "$r" = "ALREADY_SUBMITTED" ] && ok "Submit twice: refused" || bad "resubmit: $r"
r=$(as "$A1" "$NEW"); [ "$r" = "ALREADY_SUBMITTED" ] && ok "no changes after Submit" || bad "edit after submit: $r"
r=$(as "$A1" "select (x -> 'application' ->> 'status') || ':' || (x -> 'items' ->> 'ready') from (select public.zella_signup_checklist_status() x) s")
[ "$r" = "submitted:true" ] && ok "status: submitted" || bad "status submitted: $r"

# isolation: another applicant
r=$(as "$A2" "select count(*) from public.signup_applications where user_id = '$A1'"); [ "$r" = "0" ] && ok "another applicant sees nothing of the first" || bad "cross read: $r"
r=$(as "$A2" "select public.zella_signup_checklist_status() -> 'application' ->> 'business_id'"); [ "$r" = "$B2" ] && ok "each applicant's checklist is their own" || bad "own status: $r"
# a rejected photo needs a new one
q "insert into public.business_verification_documents (business_id, kind, file_path, file_name, mime_type, size_bytes, uploaded_by, status, review_note)
   values ('$B2', 'owner_identity', '$B2/owner_identity/22222222-2222-2222-2222-222222222222.jpg', 'id.jpg', 'image/jpeg', 1000, '$A2', 'rejected', 'The photo is blurry')" > /dev/null
r=$(as "$A2" "select (x -> 'items' -> 'id' ->> 'state') || ':' || (x -> 'items' -> 'id' ->> 'note') from (select public.zella_signup_checklist_status() x) s")
[ "$r" = "needs_new:The photo is blurry" ] && ok "a rejected photo: needs a new one, with the reason" || bad "rejected: $r"

# the decision reaches the Waiting screen: status only, never the details
q "update public.signup_applications set status = 'approved', updated_at = now() where user_id = '$A1'" > /dev/null
r=$(as "$A1" "select coalesce(x ->> 'application', 'none') || ':' || (x -> 'decided' ->> 'status') || ':' || (select count(*) from jsonb_object_keys(x -> 'decided')) from (select public.zella_signup_checklist_status() x) s")
[ "$r" = "none:approved:1" ] && ok "approved: the Waiting screen sees the decision, its status only" || bad "decided: $r"
q "update public.signup_applications set updated_at = now() - interval '40 days' where user_id = '$A1'" > /dev/null
r=$(as "$A1" "select coalesce(public.zella_signup_checklist_status() ->> 'decided', 'none')"); [ "$r" = "none" ] && ok "an old decision is not shown" || bad "old decided: $r"
q "update public.signup_applications set status = 'submitted', updated_at = now() where user_id = '$A1'" > /dev/null

# changes requested: the owner sees what to change on the checklist and Waiting screens, and sends it back for review
r=$(as "$A1" "select coalesce(public.zella_signup_checklist_status() -> 'application' ->> 'changes_requested', 'none')"); [ "$r" = "none" ] && ok "no changes asked: none shown" || bad "no changes: $r"
q "update public.signup_applications set status = 'changes_requested', changes_requested = '[\"Add your Saturday hours\"]', decision_reason = 'Please add your weekend hours.', updated_at = now() where user_id = '$A1'" > /dev/null
r=$(as "$A1" "select (x -> 'application' -> 'changes_requested' ->> 0) || '|' || (x -> 'application' ->> 'changes_message') || '|' || (x -> 'application' ->> 'status') from (select public.zella_signup_checklist_status() x) s")
[ "$r" = "Add your Saturday hours|Please add your weekend hours.|changes_requested" ] && ok "changes requested: the list and the message reach the owner" || bad "changes: $r"
r=$(as "$A2" "select coalesce(public.zella_signup_checklist_status() -> 'application' ->> 'changes_message', 'none')"); [ "$r" = "none" ] && ok "another applicant never sees them" || bad "changes cross: $r"
r=$(as "$A1" "select public.zella_signup_submit() ->> 'status'"); [ "$r" = "submitted" ] && ok "Send back for review: submitted again" || bad "resubmit after changes: $r"

# rollback
r=$("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR | sed -E 's/^.*ERROR: +([A-Z_]+).*/\1/'); [ "$r" = "ROLLBACK_IN_USE" ] && ok "the rollback refuses while sign-up is on" || bad "rollback on: $r"
q "update public.platform_settings set value = 'false'::jsonb where key = 'self_signup_live'" > /dev/null
r=$("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR | sed -E 's/^.*ERROR: +([A-Z_]+).*/\1/'); [ "$r" = "ROLLBACK_IN_USE" ] && ok "the rollback refuses while a phone choice is stored" || bad "rollback data: $r"
q "update public.signup_applications set reserved_area_code = null, forward_number_e164 = null, forward_carrier = null" > /dev/null
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "the rollback runs" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
r=$(q "select coalesce(to_regprocedure('public.zella_signup_submit()')::text, 'gone') || ':' || coalesce(to_regprocedure('public.zella_signup_checklist_gate(text)')::text, 'gone')
         || ':' || (select count(*) from information_schema.columns where table_name = 'signup_applications' and column_name in ('reserved_area_code', 'forward_number_e164', 'forward_carrier'))")
[ "$r" = "gone:gone:0" ] && ok "the rollback is exact" || bad "rollback state: $r"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "the rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies again after the rollback" || bad "reapply"
q "create or replace function public.zella_signup_submit() returns jsonb language sql as \$\$ select '{}'::jsonb \$\$" > /dev/null
r=$("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR | sed -E 's/^.*ERROR: +([A-Z_]+).*/\1/'); [ "$r" = "VERSION_MISMATCH" ] && ok "a drifted function is refused" || bad "drift: $r"
r=$("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR | sed -E 's/^.*ERROR: +([A-Z_]+).*/\1/'); [ "$r" = "ROLLBACK_DRIFT" ] && ok "the rollback refuses a drifted function" || bad "rollback drift: $r"

echo "signup_checklist: $passes passed, $fails failed"
[ "$fails" = 0 ]
