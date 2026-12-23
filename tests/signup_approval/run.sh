#!/usr/bin/env bash
# Self sign-up part 5, the admin approval (sql/zella_signup_approval.sql; ARCHITECTURE §10.21.13 step 5, D-320, D-323,
# D-336, D-337), on an ISOLATED copy of production's schema (tests/lib/build_live.sh plus the pending files it needs, in
# deploy order), never production (QA-1). Made up people, businesses, numbers and model names only (SEC-4).
# BEFORE=1 runs the same checks against a file that changes nothing, to show they fail without it.
# Checks: who may read (businesses.view) and decide (a Zella Voice owner with a code from the last 5 minutes); the
# queue (keyset pages, strong matches first, contact details masked, counts); the review; approve (the model required,
# on the approved list, with a passing evaluation, or the platform default; one job, every step waiting; recorded);
# changes (1 to 10 items and a message; only the steps asked reopen; sent back through Submit); decline (the reason;
# every payment refunded in full once, the subscription cancelled at once, even on a second click; refunded when
# processed); emails recorded, in-app notices, the alert resolved, every decision audited; the applicant's answer;
# isolation; the rollback is exact, refuses while in use, twice, applies again; drift refused.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zsap_run_$$}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zsap_live_tpl}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists \"$DB\"" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" > /dev/null || { echo "FAIL build"; exit 1; }
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1"; }
for f in zella_renewal_checkout zella_autopay_consent zella_self_signup zella_signup_checkout zella_signup_checklist; do
  "${P[@]}" -f "$REPO/sql/$f.sql" > /dev/null 2>&1 || { echo "FAIL prerequisite $f: $("${P[@]}" -f "$REPO/sql/$f.sql" 2>&1 | grep -m1 ERROR)"; exit 1; }
done
F="$REPO/sql/zella_signup_approval.sql"; RB="$REPO/sql/rollback/zella_signup_approval_rollback.sql"
if [ "${BEFORE:-}" = 1 ]; then T=$(mktemp); printf 'begin;\ncommit;\n' > "$T"; F="$T"; RB="$T"; fi
pick() { local o; o=$(cat); if grep -q 'ERROR:' <<< "$o"; then grep -m1 'ERROR:' <<< "$o" | sed -E 's/^.*ERROR: +([A-Z_]+)([: ].*)?$/\1/; s/^.*ERROR: +(.*)$/\1/'; else grep -v '^$' <<< "$o" | tail -1; fi; }
# claims: plain (aal1), fresh (aal2, an authenticator code now), stale (aal2, the code 10 minutes ago)
claims() { case "$2" in
  fresh) echo "json_build_object('sub', '$1', 'role', 'authenticated', 'aal', 'aal2', 'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint)))::text" ;;
  stale) echo "json_build_object('sub', '$1', 'role', 'authenticated', 'aal', 'aal2', 'amr', json_build_array(json_build_object('method', 'totp', 'timestamp', extract(epoch from now())::bigint - 600)))::text" ;;
  *) echo "json_build_object('sub', '$1', 'role', 'authenticated', 'aal', 'aal1')::text" ;; esac; }
as() { "${P[@]}" -c "set client_min_messages = warning" -c "begin" -c "select set_config('request.jwt.claims', $(claims "$1" "${3:-plain}"), true)" \
  -c "set local role authenticated" -c "$2" -c "commit" 2>&1 | pick; }
fresh() { as "$1" "$2" fresh; }
# a server only function with a person's claims (as the database itself, never the API)
su() { "${P[@]}" -c "set client_min_messages = warning" -c "begin" -c "select set_config('request.jwt.claims', $(claims "$1" plain), true)" -c "$2" -c "commit" 2>&1 | pick; }
anon() { "${P[@]}" -c "begin" -c "set local role anon" -c "$1" -c "commit" 2>&1 | sed -E 's/^.*ERROR: +(.*)/\1/' | tail -1; }

U=5e000000-0000-0000-0000-0000000000; OWNER=${U}0a; OPS=${U}0b; NOBODY=${U}0c
A1=${U}a1; A2=${U}a2; A3=${U}a3; A4=${U}a4; A5=${U}a5; A6=${U}a6; A7=${U}a7; A8=${U}a8
BB=5e000000-0000-0000-0000-0000000001; B1=${BB}b1; B2=${BB}b2; B3=${BB}b3; B4=${BB}b4; B5=${BB}b5; B6=${BB}b6; B7=${BB}b7; B8=${BB}b8
IND=$(q "select id from public.industries where slug = 'plumbing'")
q "insert into auth.users (id, email, invited_at) values ('$OWNER','owner@approval.test',now()), ('$OPS','ops@approval.test',now()), ('$NOBODY','nobody@approval.test',now()),
     ('$A1','alex@examplepipe.test',now()), ('$A2','sam@otherpipe.test',now()), ('$A3','kim@thirdpipe.test',now()), ('$A4','lee@fourthpipe.test',now()),
     ('$A5','pat@fifthpipe.test',now()), ('$A6','jo@sixthpipe.test',now());
   insert into public.platform_admins (user_id, role) values ('$OWNER', 'zella_owner'), ('$OPS', 'platform_operations') on conflict do nothing;
   insert into public.platform_role_permissions (role, permission) values ('platform_operations', 'businesses.view') on conflict do nothing;
   insert into public.businesses (id, name, industry_id, onboarding_status, is_active, timezone, origin, phone)
     select b, n, '$IND', 'started', false, 'America/Chicago', 'self_signup', '(512) 555-0142' from (values
       ('$B1'::uuid, 'Example Pipe Pros'), ('$B2', 'Other Pipe Co'), ('$B3', 'Third Pipe Co'), ('$B4', 'Fourth Pipe Co'), ('$B5', 'Fifth Pipe Co'), ('$B6', 'Sixth Pipe Co')) v(b, n);
   insert into public.signup_applications (user_id, business_id, status, submitted_at, risk_flags, phone_choice, reserved_area_code, draft) values
     ('$A1', '$B1', 'submitted', now() - interval '6 minutes', '{}', 'new', '512', '{\"plan\": {\"tier\": \"nova\", \"interval\": \"monthly\"}}'),
     ('$A2', '$B2', 'submitted', now() - interval '14 minutes', '{\"strong\": true, \"matches\": [{\"level\": \"strong\"}]}', 'new', '512',
        '{\"checklist\": {\"notifications\": {\"email\": true, \"events\": [\"new_call\"]}}}'),
     ('$A3', '$B3', 'submitted', now() - interval '3 minutes', '{\"free_email\": true}', 'new', '512', '{}'),
     ('$A4', '$B4', 'paid', null, '{}', null, null, '{}'),
     ('$A5', '$B5', 'submitted', now() - interval '2 minutes', '{}', 'new', '512', '{}'),
     ('$A6', '$B6', 'submitted', now() - interval '1 minutes', '{}', 'new', '512', '{}');
   insert into public.business_verification_documents (business_id, kind, file_path, file_name, mime_type, size_bytes, uploaded_by, status)
     values ('$B2', 'owner_identity', '$B2/owner_identity/22222222-2222-2222-2222-222222222222.jpg', 'id.jpg', 'image/jpeg', 1000, '$A2', 'pending_review');
   insert into public.payments (id, business_id, amount, currency, status, provider, external_payment_id, amount_minor, payment_method, paid_at) values
     ('5e000000-0000-0000-0000-0000000005a1', '$B5', 499.00, 'usd', 'succeeded', 'stripe', 'pi_test_plan', 49900, 'card ending 4242', now()),
     ('5e000000-0000-0000-0000-0000000005a2', '$B5', 349.00, 'usd', 'succeeded', 'stripe', 'pi_test_setup', 34900, 'card ending 4242', now()),
     ('5e000000-0000-0000-0000-0000000005a3', '$B5', 10.00, 'usd', 'failed', 'stripe', 'pi_test_failed', 1000, null, null);
   insert into public.billing_refunds (business_id, payment_id, kind, amount_minor, status, idempotency_key)
     values ('$B5', '5e000000-0000-0000-0000-0000000005a2', 'error', 1000, 'processed', 'earlier:1');
   insert into public.subscriptions (business_id, status, provider, external_subscription_id, billing_interval) values ('$B5', 'active', 'stripe', 'sub_test_five', 'monthly');
   insert into public.platform_settings (key, value) values ('voice_llm_model', '\"model-default\"') on conflict (key) do update set value = excluded.value;
   insert into public.ai_model_choices (setting_key, value, reason, added_by) values
     ('voice_llm_model', 'model-default', 'Test list', '$OWNER'), ('voice_llm_model', 'model-a', 'Test list', '$OWNER'), ('voice_llm_model', 'model-b', 'Test list', '$OWNER')
     on conflict do nothing;
   update public.platform_settings set value = 'false'::jsonb where key in ('self_signup_live', 'email_live');
   insert into public.platform_alerts (kind, title, detail, severity, business_id, dedupe_key)
     values ('signup_submitted', 'A new sign-up is ready for review', 'Example', 'warning', '$B1', (select id::text from public.signup_applications where user_id = '$A1'))" > /dev/null \
  || { echo "FAIL fixtures: $(q "select 1" 2>&1 | tail -1)"; exit 1; }
for e in "model-default:true" "model-a:true" "model-b:false"; do IFS=: read -r v p <<< "$e"
  q "select public.zella_ai_model_eval_record('voice_llm_model', '$v', $p, 10, case when $p then 0 else 2 end, 'test run')" > /dev/null || bad "eval $v"; done
APP() { q "select id from public.signup_applications where user_id = '$1'"; }
I1=$(APP "$A1"); I2=$(APP "$A2"); I3=$(APP "$A3"); I4=$(APP "$A4"); I5=$(APP "$A5"); I6=$(APP "$A6")

"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || bad "applies: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies again" || bad "second apply"

LIST="select public.zella_admin_signup_list('waiting', null, 25)"
# who may read
r=$(as "$NOBODY" "$LIST"); [ "$r" = "NOT_ALLOWED" ] && ok "a person without businesses.view can't read the queue" || bad "nobody list: $r"
r=$(as "$A1" "$LIST"); [ "$r" = "NOT_ALLOWED" ] && ok "an applicant can't read the queue" || bad "applicant list: $r"
r=$(anon "$LIST"); [[ "$r" == *"permission denied"* ]] && ok "anon can't read the queue" || bad "anon list: $r"
r=$(as "$OPS" "select (x -> 'counts' ->> 'waiting') || ':' || jsonb_array_length(x -> 'rows') || ':' || (x ->> 'can_decide') from (select public.zella_admin_signup_list('waiting', null, 25) x) s")
[ "$r" = "5:5:false" ] && ok "businesses.view reads the queue (5 waiting) and can't decide" || bad "ops list: $r"
r=$(as "$OPS" "select string_agg(e ->> 'business_name', ',' order by o) from (select public.zella_admin_signup_list('waiting', null, 25) x) s, jsonb_array_elements(x -> 'rows') with ordinality t(e, o)")
[ "$r" = "Other Pipe Co,Example Pipe Pros,Third Pipe Co,Fifth Pipe Co,Sixth Pipe Co" ] && ok "strong matches first, then the longest waiting" || bad "order: $r"
r=$(as "$OPS" "select (e ->> 'email_masked') || ':' || (e ->> 'phone_masked') || ':' || (e ->> 'waiting_minutes') || ':' || (e -> 'plan' ->> 'tier') from (select public.zella_admin_signup_list('waiting', null, 25) x) s, jsonb_array_elements(x -> 'rows') e where e ->> 'business_name' = 'Example Pipe Pros'")
[ "$r" = "a•••@examplepipe.test:•••0142:6:nova" ] && ok "a row: email and phone masked, waiting minutes, the plan" || bad "row: $r"
r=$(as "$OPS" "select ($LIST)::text ~ '(alex@|5550142|555-0142)'"); [ "$r" = "f" ] && ok "the queue never holds a full email or phone number" || bad "unmasked: $r"
r=$(as "$OPS" "select e -> 'risk' from (select public.zella_admin_signup_list('waiting', null, 25) x) s, jsonb_array_elements(x -> 'rows') e where e ->> 'business_name' = 'Other Pipe Co'")
[ "$r" = '["Looks like an existing business"]' ] && ok "risk flags in words" || bad "risk: $r"
NEXT=$(as "$OPS" "select public.zella_admin_signup_list('waiting', null, 2) ->> 'next'")
r=$(as "$OPS" "select string_agg(e ->> 'business_name', ',') || ':' || coalesce(x ->> 'next', 'end') from (select public.zella_admin_signup_list('waiting', '$NEXT', 2) x) s, jsonb_array_elements(x -> 'rows') e group by x")
[[ "$r" == "Third Pipe Co,Fifth Pipe Co:"* ]] && [ "${r##*:}" != "end" ] && ok "keyset pages: the next page starts after the last row" || bad "page 2: $r ($NEXT)"
NEXT2=${r#*:}; r=$(as "$OPS" "select string_agg(e ->> 'business_name', ',') || ':' || coalesce(x ->> 'next', 'end') from (select public.zella_admin_signup_list('waiting', '${NEXT2}', 2) x) s, jsonb_array_elements(x -> 'rows') e group by x")
[ "$r" = "Sixth Pipe Co:end" ] && ok "the last page has no next" || bad "page 3: $r"
r=$(as "$OPS" "select public.zella_admin_signup_list('waiting', 'nonsense', 2)"); [ "$r" = "INVALID_INPUT" ] && ok "a bad cursor: refused" || bad "cursor: $r"
r=$(as "$OPS" "select public.zella_admin_signup_list('everything', null, 2)"); [ "$r" = "INVALID_INPUT" ] && ok "an unknown filter: refused" || bad "filter: $r"

# the review
r=$(as "$OPS" "select (x -> 'id_document' ->> 'status') || ':' || (x -> 'owner' ->> 'email_masked') || ':' || jsonb_array_length(x -> 'models' -> 'choices') || ':' || (x ->> 'can_decide') from (select public.zella_admin_signup_get('$I2') x) s")
[ "$r" = "pending_review:s•••@otherpipe.test:3:false" ] && ok "the review: the ID photo's record, masked email, the models, read only for businesses.view" || bad "get: $r"
r=$(as "$OPS" "select public.zella_admin_signup_get('$I2')::text ~ '(sam@|file_path|owner_identity/)'"); [ "$r" = "f" ] && ok "the review holds no full email and no file path (the picture opens through the desk's one minute link)" || bad "get leak: $r"
r=$(as "$OWNER" "select public.zella_admin_signup_get('$I2') ->> 'can_decide'"); [ "$r" = "true" ] && ok "a Zella Voice owner can decide" || bad "owner can_decide: $r"
r=$(as "$OPS" "select public.zella_admin_signup_get('$I2') ->> 'can_open_id'") ; r2=$(as "$OWNER" "select public.zella_admin_signup_get('$I2') ->> 'can_open_id'")
[ "$r:$r2" = "false:true" ] && ok "the photo opens only with businesses.manage, as on the Verification desk" || bad "can_open_id: $r:$r2"
r=$(as "$OPS" "select public.zella_admin_signup_get('$I4')"); [ "$r" = "NOT_FOUND" ] && ok "a sign-up not sent for review is not shown" || bad "get unsubmitted: $r"
r=$(as "$NOBODY" "select public.zella_admin_signup_get('$I2')"); [ "$r" = "NOT_ALLOWED" ] && ok "without businesses.view: no review" || bad "get nobody: $r"

# who may decide
AP="select public.zella_admin_signup_decide('$I1', 'approve', null, null, 'model-a') ->> 'status'"
r=$(fresh "$NOBODY" "$AP"); [ "$r" = "NOT_ALLOWED" ] && ok "a person without businesses.view can't decide" || bad "nobody decide: $r"
r=$(fresh "$OPS" "$AP"); [ "$r" = "OWNER_REQUIRED" ] && ok "businesses.view alone can't decide (a Zella Voice owner decides)" || bad "ops decide: $r"
r=$(as "$OWNER" "$AP"); [ "$r" = "FRESH_CODE_REQUIRED" ] && ok "without two step sign in: refused" || bad "aal1: $r"
r=$(as "$OWNER" "$AP" stale); [ "$r" = "FRESH_CODE_REQUIRED" ] && ok "a code older than 5 minutes: refused" || bad "stale: $r"
r=$(anon "$AP"); [[ "$r" == *"permission denied"* ]] && ok "anon can't decide" || bad "anon decide: $r"
r=$(fresh "$A1" "$AP"); [ "$r" = "NOT_ALLOWED" ] && ok "the applicant can't decide their own sign-up" || bad "applicant decide: $r"
r=$(fresh "$OWNER" "select public.zella_admin_signup_decide('$I1', 'maybe', null, null, null)"); [ "$r" = "INVALID_INPUT" ] && ok "an unknown decision: refused" || bad "bad decision: $r"
r=$(fresh "$OWNER" "select public.zella_admin_signup_decide('$I4', 'approve', null, null, 'model-a')"); [ "$r" = "NOT_FOUND" ] && ok "a sign-up not sent for review can't be decided" || bad "decide unsubmitted: $r"

# approve: the model
r=$(fresh "$OWNER" "select public.zella_admin_signup_decide('$I1', 'approve', null, null, null)"); [ "$r" = "MODEL_REQUIRED" ] && ok "approve without a model: refused (D-337)" || bad "no model: $r"
r=$(fresh "$OWNER" "select public.zella_admin_signup_decide('$I1', 'approve', null, null, 'model-x')"); [ "$r" = "NOT_IN_ALLOWED_LIST" ] && ok "a model not on the approved list: refused" || bad "model-x: $r"
r=$(fresh "$OWNER" "select public.zella_admin_signup_decide('$I1', 'approve', null, null, 'model-b')"); [ "$r" = "NEEDS_PASSING_EVAL" ] && ok "a model whose test calls failed: refused" || bad "model-b: $r"
[ "$(q "select status from public.signup_applications where id = '$I1'")" = "submitted" ] && ok "a refused approval changes nothing" || bad "refused changed"
r=$(fresh "$OWNER" "select (x ->> 'status') || ':' || (x ->> 'changed') from (select public.zella_admin_signup_decide('$I1', 'approve', 'Looks good', null, 'model-a') x) s")
[ "$r" = "approved:true" ] && ok "approve: approved" || bad "approve: $r"
r=$(q "select status || ':' || jsonb_array_length(steps) || ':' || (select count(*) from jsonb_array_elements(steps) e where e ->> 'state' = 'waiting') || ':' || ai_model from public.signup_provision_jobs where application_id = '$I1'")
[ "$r" = "waiting:10:9:model-a" ] && ok "one provisioning job, every step waiting (two step sign in optional), the model recorded" || bad "job: $r"
[ "$(q "select model from public.business_ai_models where business_id = '$B1'")" = "model-a" ] && ok "the business's model is recorded" || bad "model row"
[ "$(q "select count(*) from public.number_orders where business_id = '$B1'")" = "0" ] && ok "nothing is bought here (the runner is step 6)" || bad "bought"
[ "$(q "select is_active::text || onboarding_status from public.businesses where id = '$B1'")" = "falsestarted" ] && ok "the business is not live yet" || bad "live"
r=$(fresh "$OWNER" "select public.zella_admin_signup_decide('$I1', 'approve', null, null, 'model-a') ->> 'changed'"); [ "$r" = "false" ] && ok "approve twice: nothing changes" || bad "approve twice: $r"
[ "$(q "select count(*) from public.signup_provision_jobs where application_id = '$I1'")" = "1" ] && [ "$(q "select count(*) from public.platform_emails where business_id = '$B1' and code = 'J1'")" = "1" ] && ok "still one job and one email" || bad "dupes"
r=$(fresh "$OWNER" "select public.zella_admin_signup_decide('$I1', 'decline', null, '{\"reason\": \"identity\"}', null)"); [ "$r" = "ALREADY_DECIDED" ] && ok "a decline after approval: refused" || bad "decline approved: $r"
r=$(q "select status || ':' || to_email || ':' || mandatory from public.platform_emails where business_id = '$B1' and code = 'J1'")
[ "$r" = "queued:alex@examplepipe.test:true" ] && ok "the approved email is recorded (sent only while email_live is on)" || bad "email: $r"
[ "$(q "select count(*) from public.notifications where user_id = '$A1' and type = 'signup_decision'")" = "1" ] && ok "the applicant gets the in-app notice" || bad "notice"
[ "$(q "select count(*) from public.platform_alerts where kind = 'signup_submitted' and business_id = '$B1' and resolved_at is null")" = "0" ] && ok "the new sign-up alert is resolved" || bad "alert"
r=$(q "select (new_data ->> 'ai_model') || ':' || (new_data ->> 'fresh_code') || ':' || user_id from public.audit_logs where action = 'signup.approved' and entity_id = '$I1'")
[ "$r" = "model-a:true:$OWNER" ] && ok "the approval is audited with who, the model and the fresh code" || bad "audit: $r"
r=$(fresh "$OWNER" "select public.zella_admin_signup_decide('$I3', 'approve', null, null, 'default') ->> 'status'"); [ "$r" = "approved" ] && ok "approve with the platform default" || bad "default: $r"
r=$(q "select coalesce(ai_model, 'default') || ':' || (select count(*) from public.business_ai_models where business_id = '$B3') from public.signup_provision_jobs where application_id = '$I3'")
[ "$r" = "default:0" ] && ok "the platform default stores no model of its own" || bad "default job: $r"
r=$(as "$A1" "select (public.zella_signup_checklist_status() -> 'decided' ->> 'status')"); [ "$r" = "approved" ] && ok "the applicant sees approved" || bad "applicant approved: $r"

# changes
# the reasons are picked from the server's list (D-338, owner 21 Dec 2026), never typed
r=$(as "$OPS" "select jsonb_array_length(x -> 'reasons' -> 'changes') || ':' || jsonb_array_length(x -> 'reasons' -> 'decline') || ':' || (x -> 'reasons' ->> 'note_max') from (select public.zella_admin_signup_get('$I2') x) s")
[ "$r" = "8:6:500" ] && ok "the review carries the server's lists: 8 changes, 6 decline reasons, notes up to 500" || bad "reasons: $r"
CH="select public.zella_admin_signup_decide('$I2', 'changes_requested'"
r=$(fresh "$OWNER" "$CH, null, '[]', null)"); [ "$r" = "CHANGES_REQUIRED" ] && ok "changes without an item: refused" || bad "no items: $r"
r=$(fresh "$OWNER" "$CH, null, '[\"plan\"]', null)"); [ "$r" = "INVALID_INPUT" ] && ok "a change not on the server's list: refused" || bad "bad code: $r"
r=$(fresh "$OWNER" "$CH, null, '[{\"area\": \"id\"}]', null)"); [ "$r" = "INVALID_INPUT" ] && ok "typed items are refused: only codes from the list" || bad "object item: $r"
r=$(fresh "$OWNER" "$CH, null, '[\"id_photo\", \"id_photo\"]', null)"); [ "$r" = "INVALID_INPUT" ] && ok "the same change twice: refused" || bad "dupe code: $r"
r=$(fresh "$OWNER" "$CH, repeat('x', 501), '[\"id_photo\"]', null)"); [ "$r" = "NOTE_TOO_LONG" ] && ok "a note over 500 characters: refused" || bad "long note: $r"
r=$(fresh "$OWNER" "$CH, 'Your trading name is on the website.', '[\"business_name\", \"id_photo\"]', null) ->> 'status'"); [ "$r" = "changes_requested" ] && ok "ask for changes: picked from the list, with a note" || bad "changes: $r"
r=$(fresh "$OWNER" "$CH, 'Your trading name is on the website.', '[\"business_name\", \"id_photo\"]', null) ->> 'changed'"); [ "$r" = "false" ] && ok "asked twice: nothing changes" || bad "changes twice: $r"
r=$(q "select new_data -> 'codes' from public.audit_logs where action = 'signup.changes_requested' and entity_id = '$I2'"); [ "$r" = '["business_name", "id_photo"]' ] && ok "the audit records the codes" || bad "audit codes: $r"
r=$(q "select text_body ~ 'Your website or business name needs checking' and text_body ~ 'Your ID photo is hard to read' and text_body !~ 'business_name' from public.platform_emails where business_id = '$B2' and code = 'J2'")
[ "$r" = "t" ] && ok "the email says the words, never the codes" || bad "J2 words: $r"
[ "$(q "select count(*) from public.platform_emails where business_id = '$B2' and code = 'J2'")" = "1" ] && ok "one changes email recorded" || bad "J2"
r=$(fresh "$OWNER" "select public.zella_admin_signup_decide('$I2', 'approve', null, null, 'model-a')"); [ "$r" = "WAITING_FOR_CHANGES" ] && ok "approve while waiting for changes: refused" || bad "approve during changes: $r"
q "update public.platform_settings set value = 'true'::jsonb where key = 'self_signup_live'" > /dev/null
r=$(as "$A2" "select (x -> 'changes' -> 'items' -> 0 ->> 'area') || ':' || (x -> 'changes' -> 'items' -> 0 ->> 'words') || ':' || (x -> 'changes' ->> 'message') from (select public.zella_signup_checklist_status() x) s")
[ "$r" = "id:Your ID photo is hard to read:Your trading name is on the website." ] && ok "the applicant sees the words picked, in the list's order, and the note" || bad "applicant changes: $r"
r=$(su "$A2" "select (public.zella_signup_gate('business', 2)).status"); [ "$r" = "changes_requested" ] && ok "the business step reopens (asked)" || bad "gate business: $r"
r=$(su "$A2" "select (public.zella_signup_gate('teach', 3)).status"); [ "$r" = "STEP_CLOSED" ] && ok "Teach Ava stays closed (not asked)" || bad "gate teach: $r"
r=$(su "$A2" "select (public.zella_signup_gate('plan', 5)).status"); [ "$r" = "STEP_CLOSED" ] && ok "the plan stays closed" || bad "gate plan: $r"
# the checklist rows follow the same rule (#928 review): only the rows asked reopen
r=$(su "$A2" "select (public.zella_signup_checklist_gate('identity_upload')).status"); [ "$r" = "changes_requested" ] && ok "the ID photo reopens (asked)" || bad "checklist id asked: $r"
r=$(su "$A2" "select (public.zella_signup_checklist_gate('number')).status"); [ "$r" = "STEP_CLOSED" ] && ok "the phone row stays closed (not asked)" || bad "checklist phone: $r"
r=$(su "$A2" "select (public.zella_signup_checklist_gate('notifications')).status"); [ "$r" = "STEP_CLOSED" ] && ok "notifications stay closed (never a reason)" || bad "checklist notifications: $r"
r=$(su "$A2" "select (public.zella_signup_checklist_gate('test_call')).status"); [ "$r" = "STEP_CLOSED" ] && ok "the test call stays closed (Teach Ava and the receptionist not asked)" || bad "checklist test call: $r"
r=$(su "$A2" "select (public.zella_signup_checklist_gate('submit')).status"); [ "$r" = "changes_requested" ] && ok "Submit stays open to send it back" || bad "checklist submit: $r"
r=$(su "$A2" "select (public.zella_signup_checklist_gate('anything')).status"); [ "$r" = "STEP_CLOSED" ] && ok "an unknown checklist action is closed" || bad "checklist unknown: $r"
# a business only request: the ID photo and the phone can't be replaced
q "insert into auth.users (id, email, invited_at) values ('$A7','ro@seventhpipe.test',now()), ('$A8','max@eighthpipe.test',now());
   insert into public.businesses (id, name, industry_id, onboarding_status, is_active, timezone, origin, phone)
     select b, n, '$IND', 'started', false, 'America/Chicago', 'self_signup', '(512) 555-0142' from (values ('$B7'::uuid, 'Seventh Pipe Co'), ('$B8', 'Eighth Pipe Co')) v(b, n);
   insert into public.signup_applications (user_id, business_id, status, submitted_at, risk_flags, phone_choice, reserved_area_code, draft) values
     ('$A7', '$B7', 'submitted', now(), '{}', 'new', '512', '{}'), ('$A8', '$B8', 'submitted', now(), '{}', 'new', '512', '{}')" > /dev/null || bad "fixtures 7 and 8"
I7=$(APP "$A7"); I8=$(APP "$A8")
fresh "$OWNER" "select public.zella_admin_signup_decide('$I7', 'changes_requested', null, '[\"business_details\"]', null)" > /dev/null
r=$(su "$A7" "select (public.zella_signup_checklist_gate('identity_upload')).status"); [ "$r" = "STEP_CLOSED" ] && ok "business only: the ID photo can't be replaced" || bad "business only id: $r"
r=$(su "$A7" "select (public.zella_signup_checklist_gate('number')).status"); [ "$r" = "STEP_CLOSED" ] && ok "business only: the phone can't be changed" || bad "business only phone: $r"
r=$(as "$A7" "select public.zella_signup_identity_upload_check('$B7', 'owner_identity')"); [ "$r" = "STEP_CLOSED" ] && ok "business only: the upload itself is refused" || bad "business only upload: $r"
# a phone request reopens the phone row and the test call follows a receptionist request
fresh "$OWNER" "select public.zella_admin_signup_decide('$I8', 'changes_requested', null, '[\"phone\", \"greeting\"]', null)" > /dev/null
r=$(su "$A8" "select (public.zella_signup_checklist_gate('number')).status"); [ "$r" = "changes_requested" ] && ok "a phone request reopens the phone row" || bad "phone asked: $r"
r=$(su "$A8" "select (public.zella_signup_checklist_gate('test_call')).status"); [ "$r" = "changes_requested" ] && ok "a receptionist request reopens the test call" || bad "test call asked: $r"
r=$(su "$A8" "select (public.zella_signup_checklist_gate('identity_upload')).status"); [ "$r" = "STEP_CLOSED" ] && ok "a phone request leaves the ID photo closed" || bad "phone asked id: $r"
q "delete from public.signup_applications where id in ('$I7', '$I8')" > /dev/null   # out of the later counts
r=$(su "$A1" "select (public.zella_signup_gate('business', 2)).status"); [ "$r" = "NO_APPLICATION" ] && ok "an approved applicant has nothing open" || bad "gate approved: $r"
r=$(su "$A4" "select (public.zella_signup_gate('teach', 3)).status"); [ "$r" = "paid" ] && ok "paid, not submitted: the earlier steps still open (D-339)" || bad "gate paid: $r"
r=$(su "$A4" "select (public.zella_signup_gate('plan', 5)).status"); [ "$r" = "STEP_CLOSED" ] && ok "paid: the plan stays closed (D-339)" || bad "gate paid plan: $r"
r=$(su "$A3" "select (public.zella_signup_gate('business', 2)).status"); [ "$r" = "NO_APPLICATION" ] && ok "approved: nothing open" || bad "gate approved 3: $r"
r=$(as "$A2" "select public.zella_signup_submit() ->> 'status'"); [ "$r" = "submitted" ] && ok "sent back for review through Submit" || bad "resubmit: $r"
r=$(su "$A2" "select (public.zella_signup_gate('business', 2)).status"); [ "$r" = "UNDER_REVIEW" ] && ok "sent back: under review, nothing changes (D-339)" || bad "gate submitted: $r"
r=$(fresh "$OWNER" "select public.zella_admin_signup_decide('$I2', 'approve', null, null, 'model-default') ->> 'status'"); [ "$r" = "approved" ] && ok "approved after the changes (the default model chosen by name)" || bad "approve after changes: $r"
[ "$(q "select model from public.business_ai_models where business_id = '$B2'")" = "model-default" ] && ok "a model chosen by name is kept even when it is the default" || bad "named default"

# decline: the full refund, once
r=$(fresh "$OWNER" "select public.zella_admin_signup_decide('$I5', 'decline', 'We could not confirm the photo ID.', null, null)"); [ "$r" = "REASON_REQUIRED" ] && ok "decline without a reason picked (a typed one alone): refused" || bad "no reason: $r"
r=$(fresh "$OWNER" "select public.zella_admin_signup_decide('$I5', 'decline', null, '{\"reason\": \"bad_vibes\"}', null)"); [ "$r" = "REASON_REQUIRED" ] && ok "a reason not on the list: refused" || bad "bad reason: $r"
r=$(fresh "$OWNER" "select public.zella_admin_signup_decide('$I5', 'decline', null, '{\"reason\": \"other\"}', null)"); [ "$r" = "NOTE_REQUIRED" ] && ok "Other needs a note" || bad "other no note: $r"
DEC="select (x ->> 'status') || ':' || (x -> 'refund' ->> 'state') || ':' || (x -> 'refund' ->> 'amount_minor') from (select public.zella_admin_signup_decide('$I5', 'decline', 'The name on the ID is not the owner''s.', '{\"reason\": \"identity\"}', null) x) s"
r=$(fresh "$OWNER" "$DEC"); [ "$r" = "declined:sending:83800" ] && ok "decline: declined, refund of everything still paid started (plan and setup fee, less an earlier refund)" || bad "decline: $r"
r=$(q "select string_agg(amount_minor || ':' || kind || ':' || status, ',' order by amount_minor) from public.billing_refunds where business_id = '$B5' and idempotency_key like 'signup_decline:%'")
[ "$r" = "33900:error:sending,49900:error:sending" ] && ok "one refund per payment, the failed payment left out" || bad "refunds: $r"
r=$(q "select string_agg(kind || ':' || method || ':' || path, ',' order by kind, path) from public.billing_outbox where business_id = '$B5'")
[ "$r" = "cancel:DELETE:/v1/subscriptions/sub_test_five,refund:POST:/v1/refunds,refund:POST:/v1/refunds" ] && ok "the refunds and the subscription's cancel go through the billing outbox" || bad "outbox: $r"
r=$(fresh "$OWNER" "$DEC"); [ "$r" = "declined:sending:83800" ] && ok "decline twice: the same answer" || bad "decline twice: $r"
r=$(q "select (select count(*) from public.billing_refunds where business_id = '$B5' and idempotency_key like 'signup_decline:%') || ':' || (select count(*) from public.billing_outbox where business_id = '$B5') || ':' || (select count(*) from public.platform_emails where business_id = '$B5' and code = 'J3')")
[ "$r" = "2:3:1" ] && ok "never a second refund, cancel or email" || bad "decline dupes: $r"
r=$(q "select text_body ~ 'full refund of \\\$838.00' from public.platform_emails where business_id = '$B5' and code = 'J3'"); [ "$r" = "t" ] && ok "the email gives the reason and the refund" || bad "J3 words: $r"
r=$(fresh "$OWNER" "select public.zella_admin_signup_decide('$I5', 'approve', null, null, 'model-a')"); [ "$r" = "ALREADY_DECIDED" ] && ok "approve after decline: refused" || bad "approve declined: $r"
r=$(as "$A5" "select (x -> 'decided' ->> 'status') || ':' || replace(x -> 'decided' ->> 'reason', E'\\n', '/') || ':' || (x -> 'decided' -> 'refund' ->> 'state') from (select public.zella_signup_checklist_status() x) s")
[ "$r" = "declined:We couldn't verify your identity//The name on the ID is not the owner's.:sending" ] && ok "the applicant sees the reason's words, the note and the refund on its way" || bad "applicant declined: $r"
q "update public.billing_refunds set status = 'processed' where business_id = '$B5' and amount_minor = 49900" > /dev/null
[ "$(q "select status from public.signup_applications where id = '$I5'")" = "declined" ] && ok "one refund processed: still declined" || bad "half refunded"
q "update public.billing_refunds set status = 'processed' where business_id = '$B5' and idempotency_key like 'signup_decline:%'" > /dev/null
[ "$(q "select status from public.signup_applications where id = '$I5'")" = "refunded" ] && ok "every refund processed: refunded" || bad "refunded"
r=$(as "$A5" "select (x -> 'decided' ->> 'status') || ':' || (x -> 'decided' -> 'refund' ->> 'state') from (select public.zella_signup_checklist_status() x) s")
[ "$r" = "refunded:processed" ] && ok "the applicant sees the refund done" || bad "applicant refunded: $r"
# decline after asking for changes, with nothing paid
fresh "$OWNER" "select public.zella_admin_signup_decide('$I6', 'changes_requested', null, '[\"id_photo\"]', null)" > /dev/null
r=$(fresh "$OWNER" "select (x ->> 'status') || ':' || (x -> 'refund' ->> 'state') from (select public.zella_admin_signup_decide('$I6', 'decline', 'No answer after our request for changes.', '{\"reason\": \"other\"}', null) x) s")
[ "$r" = "declined:none" ] && ok "decline while waiting for changes; nothing paid, nothing to refund" || bad "decline changes: $r"

# isolation
r=$(as "$A1" "select count(*) from public.signup_provision_jobs"); [[ "$r" == *"permission denied"* ]] && ok "applicants can't read the provisioning jobs" || bad "jobs read: $r"
r=$(as "$OPS" "select count(*) from public.signup_provision_jobs"); [[ "$r" == *"permission denied"* ]] && ok "admins read the jobs only through the review" || bad "jobs admin read: $r"
r=$(as "$A2" "select public.zella_signup_checklist_status() ->> 'decided'"); [[ "$r" != *"photo ID matches"* ]] && ok "another applicant never sees someone else's decision" || bad "cross decided: $r"
r=$(as "$A1" "select public.zella_admin_signup_get('$I5')"); [ "$r" = "NOT_ALLOWED" ] && ok "an applicant can't open another sign-up's review" || bad "cross get: $r"
r=$(as "$OPS" "select public.zella_signup_refund_state('$I5')"); [[ "$r" == *"permission denied"* ]] && ok "the helpers are server only" || bad "helper: $r"
r=$(q "select count(*) from public.audit_logs where entity_type = 'signup_application' and action in ('signup.approved', 'signup.changes_requested', 'signup.declined')")
[ "$r" = "9" ] && ok "every decision audited once (4 approvals, 4 changes, 2 declines less the repeats: 9)" || bad "audit count: $r"

# decline when earlier refunds already cover some or all of what was paid (#928 review): nothing left to refund still
# settles the application. Fully refunded and processed: refunded at once, no new refund. Fully reserved by a refund
# still on its way: declined until it is processed, then refunded. A mix: one refund for what is left, refunded once
# it is processed.
B9=${BB}c1; BA=${BB}c2; BC=${BB}c3; A9=${U}c1; AA=${U}c2; AC=${U}c3
q "insert into auth.users (id, email, invited_at) values ('$A9','ni@ninthpipe.test',now()), ('$AA','te@tenthpipe.test',now()), ('$AC','el@eleventhpipe.test',now());
   insert into public.businesses (id, name, industry_id, onboarding_status, is_active, timezone, origin)
     select b, n, '$IND', 'started', false, 'America/Chicago', 'self_signup' from (values
       ('$B9'::uuid, 'Ninth Pipe Co'), ('$BA', 'Tenth Pipe Co'), ('$BC', 'Eleventh Pipe Co')) v(b, n);
   insert into public.signup_applications (user_id, business_id, status, submitted_at, risk_flags, phone_choice, reserved_area_code, draft) values
     ('$A9', '$B9', 'submitted', now(), '{}', 'new', '512', '{}'), ('$AA', '$BA', 'submitted', now(), '{}', 'new', '512', '{}'),
     ('$AC', '$BC', 'submitted', now(), '{}', 'new', '512', '{}');
   insert into public.payments (id, business_id, amount, currency, status, provider, external_payment_id, amount_minor, paid_at) values
     ('5e000000-0000-0000-0000-0000000009a1', '$B9', 200.00, 'usd', 'succeeded', 'stripe', 'pi_test_nine', 20000, now()),
     ('5e000000-0000-0000-0000-000000000aa1', '$BA', 200.00, 'usd', 'succeeded', 'stripe', 'pi_test_ten', 20000, now()),
     ('5e000000-0000-0000-0000-000000000ca1', '$BC', 100.00, 'usd', 'succeeded', 'stripe', 'pi_test_el_a', 10000, now()),
     ('5e000000-0000-0000-0000-000000000ca2', '$BC', 150.00, 'usd', 'succeeded', 'stripe', 'pi_test_el_b', 15000, now());
   insert into public.billing_refunds (business_id, payment_id, kind, amount_minor, status, idempotency_key) values
     ('$B9', '5e000000-0000-0000-0000-0000000009a1', 'error', 20000, 'processed', 'earlier:9'),
     ('$BA', '5e000000-0000-0000-0000-000000000aa1', 'error', 20000, 'sending', 'earlier:10'),
     ('$BC', '5e000000-0000-0000-0000-000000000ca1', 'error', 10000, 'processed', 'earlier:11')" > /dev/null || bad "refund fixtures"
I9=$(APP "$A9"); IA=$(APP "$AA"); IC=$(APP "$AC")
DECL() { fresh "$OWNER" "select (x ->> 'status') || ':' || (x -> 'refund' ->> 'state') || ':' || (x -> 'refund' ->> 'amount_minor') from (select public.zella_admin_signup_decide('$1', 'decline', 'The name on the ID is not the owner''s.', '{\"reason\": \"identity\"}', null) x) s"; }
NDEC() { q "select count(*) from public.billing_refunds where business_id = '$1' and idempotency_key like 'signup_decline:%'"; }
r=$(DECL "$I9"); [ "$r" = "refunded:processed:20000" ] && ok "decline, everything already refunded: refunded at once, the refund shown as done" || bad "fully refunded decline: $r"
[ "$(NDEC "$B9")" = "0" ] && ok "no second refund when nothing is left" || bad "fully refunded new refunds: $(NDEC "$B9")"
r=$(as "$A9" "select (x -> 'decided' ->> 'status') || ':' || (x -> 'decided' -> 'refund' ->> 'state') from (select public.zella_signup_checklist_status() x) s")
[ "$r" = "refunded:processed" ] && ok "the applicant sees the refund done, not nothing" || bad "applicant fully refunded: $r"
r=$(q "select (text_body ~ 'started a full refund')::text || ':' || (text_body ~ 'already refunded in full')::text from public.platform_emails where business_id = '$B9' and code = 'J3'")
[ "$r" = "false:true" ] && ok "the email says the payments were already refunded, not that a refund started" || bad "J3 fully refunded: $r"
r=$(DECL "$IA"); [ "$r" = "declined:sending:20000" ] && ok "decline, an earlier refund still on its way: declined, the refund on its way" || bad "reserved decline: $r"
[ "$(NDEC "$BA")" = "0" ] && ok "no new refund for a payment already reserved" || bad "reserved new refunds: $(NDEC "$BA")"
q "update public.billing_refunds set status = 'processed' where business_id = '$BA'" > /dev/null
[ "$(q "select status from public.signup_applications where id = '$IA'")" = "refunded" ] && ok "the earlier refund processed: refunded" || bad "reserved settle"
r=$(DECL "$IC"); [ "$r" = "declined:sending:15000" ] && ok "decline, one payment refunded and one not: one refund for what is left" || bad "mix decline: $r"
[ "$(NDEC "$BC")" = "1" ] && ok "exactly one new refund in the mix" || bad "mix new refunds: $(NDEC "$BC")"
q "update public.billing_refunds set status = 'processed' where business_id = '$BC' and idempotency_key like 'signup_decline:%'" > /dev/null
[ "$(q "select status from public.signup_applications where id = '$IC'")" = "refunded" ] && ok "the mix: refunded once its refund is processed" || bad "mix settle"
r=$(DECL "$I9"); [ "$r" = "refunded:processed:20000" ] && ok "a second decline click changes nothing" || bad "repeat: $r"

# an earlier refund that later fails or is rejected (#928 review): the decline skipped what it reserved, so the freed
# amount gets its own decline refund (one per failed refund, never two, even under two workers), and the application is
# refunded only once processed refunds cover everything paid. A decline refund that fails is never retried on its own:
# the Zella Voice owners get an urgent alert (the cap; no loop) and the application stays declined.
RF() { q "select string_agg(amount_minor || ':' || status, ',' order by amount_minor, status) from public.billing_refunds where business_id = '$1' and idempotency_key like 'signup_decline:%'"; }
ST() { q "select status from public.signup_applications where business_id = '$1'"; }
FAIL1() { q "update public.billing_refunds set status = '$2', settled_at = now() where business_id = '$1' and idempotency_key = '$3' and status not in ('processed', 'failed', 'rejected')" > /dev/null; }
mk() { # business, user, payment id, amount, earlier refunds "amount:status:key ..."
  q "insert into auth.users (id, email, invited_at) values ('$2', 'x' || substr('$2', 30) || '@refundpipe.test', now());
     insert into public.businesses (id, name, industry_id, onboarding_status, is_active, timezone, origin) values ('$1', 'Refund Pipe ' || substr('$1', 31), '$IND', 'started', false, 'America/Chicago', 'self_signup');
     insert into public.signup_applications (user_id, business_id, status, submitted_at, risk_flags, phone_choice, reserved_area_code, draft) values ('$2', '$1', 'submitted', now(), '{}', 'new', '512', '{}');
     insert into public.payments (id, business_id, amount, currency, status, provider, external_payment_id, amount_minor, paid_at) values ('$3', '$1', $4 / 100.0, 'usd', 'succeeded', 'stripe', 'pi_' || substr('$3', 25), $4, now())" > /dev/null || bad "fixture $1"
  local e a s k; for e in $5; do IFS=: read -r a s k <<< "$e"
    q "insert into public.billing_refunds (business_id, payment_id, kind, amount_minor, status, idempotency_key) values ('$1', '$3', 'error', $a, '$s', '$k')" > /dev/null || bad "refund fixture $1 $k"; done; }
BD=${BB}d1; AD=${U}d1; PD=5e000000-0000-0000-0000-000000000dd1
mk "$BD" "$AD" "$PD" 20000 "20000:sending:earlier:20"
r=$(DECL "$(APP "$AD")"); [ "$r" = "declined:sending:20000" ] && ok "failed earlier refund: decline first reserves nothing new" || bad "fe decline: $r"
FAIL1 "$BD" failed earlier:20
[ "$(RF "$BD")" = "20000:sending" ] && ok "an earlier refund fails after the decline: one decline refund for the freed amount" || bad "fe replacement: $(RF "$BD")"
r=$(q "select count(*) from public.billing_outbox o join public.billing_refunds r on o.local_id = r.id where r.business_id = '$BD' and r.idempotency_key like 'signup_decline:%' and o.kind = 'refund'")
[ "$r" = "1" ] && ok "the replacement goes to Stripe through the billing outbox" || bad "fe outbox: $r"
[ "$(ST "$BD")" = "declined" ] && ok "still declined while the replacement is on its way" || bad "fe early settle: $(ST "$BD")"
q "update public.billing_refunds set status = 'failed' where business_id = '$BD' and idempotency_key = 'earlier:20'" > /dev/null
q "update public.billing_refunds set status = 'rejected' where business_id = '$BD' and idempotency_key = 'earlier:20'" > /dev/null
[ "$(RF "$BD")" = "20000:sending" ] && ok "the same failure seen again (failed again, then rejected): no second replacement" || bad "fe dupe: $(RF "$BD")"
q "update public.billing_refunds set status = 'processed' where business_id = '$BD' and idempotency_key like 'signup_decline:%'" > /dev/null
[ "$(ST "$BD")" = "refunded" ] && ok "the replacement processed: refunded in full" || bad "fe settle: $(ST "$BD")"

BE=${BB}e1; AE=${U}e1; PE=5e000000-0000-0000-0000-000000000ee1
mk "$BE" "$AE" "$PE" 20000 "20000:sending:earlier:21"
DECL "$(APP "$AE")" > /dev/null; FAIL1 "$BE" failed earlier:21
q "update public.billing_refunds set status = 'failed', settled_at = now() where business_id = '$BE' and idempotency_key like 'signup_decline:%'" > /dev/null
[ "$(RF "$BE")" = "20000:failed" ] && ok "a decline refund that fails is not retried on its own (no loop)" || bad "rf retry: $(RF "$BE")"
r=$(q "select count(*) || ':' || min(severity) from public.platform_alerts where kind = 'signup_refund_failed' and business_id = '$BE'")
[ "$r" = "1:urgent" ] && ok "the owners get one urgent alert instead" || bad "rf alert: $r"
r=$(q "select (public.zella_signup_refund_state(id) ->> 'state') || ':' || status from public.signup_applications where business_id = '$BE'")
[ "$r" = "failed:declined" ] && ok "the applicant's refund shows failed; still declined, never refunded on paper" || bad "rf state: $r"
q "insert into public.billing_refunds (business_id, payment_id, kind, amount_minor, status, idempotency_key) values ('$BE', '$PE', 'error', 20000, 'sending', 'owner_fix:21')" > /dev/null
q "update public.billing_refunds set status = 'processed' where business_id = '$BE' and idempotency_key = 'owner_fix:21'" > /dev/null
[ "$(ST "$BE")" = "refunded" ] && ok "an owner's own refund covering it, processed: refunded" || bad "rf owner fix: $(ST "$BE")"

BF=${BB}f1; AF=${U}f1; PF=5e000000-0000-0000-0000-000000000ff1
mk "$BF" "$AF" "$PF" 20000 "20000:sending:earlier:22"
DECL "$(APP "$AF")" > /dev/null
for i in 1 2; do "${P[@]}" -c "set client_min_messages = warning" -c "begin" -c "update public.billing_refunds set status = 'failed', settled_at = now() where business_id = '$BF' and idempotency_key = 'earlier:22' and status not in ('processed', 'failed', 'rejected')" -c "select pg_sleep(0.6)" -c "commit" > /dev/null 2>&1 & done; wait
[ "$(RF "$BF")" = "20000:sending" ] && ok "two workers report the same failure at once: one replacement" || bad "race same: $(RF "$BF")"

BG=${BB}f2; AG=${U}f2; PG=5e000000-0000-0000-0000-000000000ff2
mk "$BG" "$AG" "$PG" 20000 "8000:sending:earlier:23 12000:sending:earlier:24"
DECL "$(APP "$AG")" > /dev/null
for k in earlier:23 earlier:24; do "${P[@]}" -c "set client_min_messages = warning" -c "begin" -c "update public.billing_refunds set status = 'failed', settled_at = now() where business_id = '$BG' and idempotency_key = '$k'" -c "select pg_sleep(0.6)" -c "commit" > /dev/null 2>&1 & done; wait
r=$(q "select count(*) || ':' || sum(amount_minor) || ':' || public.zella_refund_reserved('$PG') from public.billing_refunds where business_id = '$BG' and idempotency_key like 'signup_decline:%'")
[ "$r" = "2:20000:20000" ] && ok "two earlier refunds fail at once: their replacements add up to what was paid, never more" || bad "race two: $r"

BH=${BB}f3; AH=${U}f3; PH=5e000000-0000-0000-0000-000000000ff3
mk "$BH" "$AH" "$PH" 30000 "10000:sending:earlier:25"
r=$(DECL "$(APP "$AH")"); [ "$r" = "declined:sending:20000" ] && ok "partly reserved: the decline refunds what is free" || bad "part decline: $r"
FAIL1 "$BH" failed earlier:25
[ "$(RF "$BH")" = "10000:sending,20000:sending" ] && ok "partly reserved: the freed part gets its own refund" || bad "part replacement: $(RF "$BH")"
q "update public.billing_refunds set status = 'processed' where business_id = '$BH' and idempotency_key = 'signup_decline:$PH'" > /dev/null
[ "$(ST "$BH")" = "declined" ] && ok "partly reserved: not refunded while the freed part is still on its way" || bad "part early: $(ST "$BH")"
q "update public.billing_refunds set status = 'processed' where business_id = '$BH' and idempotency_key like 'signup_decline:%'" > /dev/null
[ "$(ST "$BH")" = "refunded" ] && ok "partly reserved: refunded once everything paid is covered" || bad "part settle: $(ST "$BH")"

BI=${BB}f4; AI=${U}f4; PI=5e000000-0000-0000-0000-000000000ff4
mk "$BI" "$AI" "$PI" 20000 "20000:requested:earlier:26"
DECL "$(APP "$AI")" > /dev/null
[ "$(RF "$BI")" = "" ] && ok "a refund waiting for approval reserves its amount at the decline" || bad "rej before: $(RF "$BI")"
FAIL1 "$BI" rejected earlier:26
[ "$(RF "$BI")" = "20000:sending" ] && ok "that refund rejected: the freed amount gets a decline refund" || bad "rej replacement: $(RF "$BI")"

BJ=${BB}f5; AJ=${U}f5; PJ=5e000000-0000-0000-0000-000000000ff5
mk "$BJ" "$AJ" "$PJ" 20000 "20000:sending:earlier:27"
FAIL1 "$BJ" failed earlier:27
[ "$(RF "$BJ")" = "" ] && ok "a failed refund of a sign-up not declined: nothing is created" || bad "not declined: $(RF "$BJ")"

# rollback
r=$("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR | sed -E 's/^.*ERROR: +([A-Z_]+).*/\1/'); [ "$r" = "ROLLBACK_IN_USE" ] && ok "the rollback refuses while sign-up is on" || bad "rollback on: $r"
q "update public.platform_settings set value = 'false'::jsonb where key = 'self_signup_live'" > /dev/null
r=$("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR | sed -E 's/^.*ERROR: +([A-Z_]+).*/\1/'); [ "$r" = "ROLLBACK_IN_USE" ] && ok "the rollback refuses while a provisioning job exists" || bad "rollback jobs: $r"
q "delete from public.signup_provision_jobs" > /dev/null
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "the rollback runs" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
r=$(q "select coalesce(to_regprocedure('public.zella_admin_signup_decide(uuid,text,text,jsonb,text)')::text, 'gone') || ':' || coalesce(to_regclass('public.signup_provision_jobs')::text, 'gone')
         || ':' || md5(pg_get_functiondef('public.zella_signup_checklist_status()'::regprocedure)) || ':' || md5(pg_get_functiondef('public.zella_signup_gate(text,integer)'::regprocedure))
         || ':' || md5(pg_get_functiondef('public.zella_signup_checklist_gate(text)'::regprocedure))
         || ':' || (select count(*) from pg_trigger where tgname = 'zella_signup_refund_settled') || ':' || (select count(*) from public.zella_function_archive where migration = 'zella_signup_approval')")
[ "$r" = "gone:gone:266e39bdea3fe54e5f9d3ba008fbdb1b:2c8d42ada78cc2955a78d48db2d6c756:76a3dec751fb1bf0bba5fc362f79922a:0:0" ] && ok "the rollback is exact (the replaced functions back as they were)" || bad "rollback state: $r"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "the rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies again after the rollback" || bad "reapply"
q "create or replace function public.zella_signup_html(p text) returns text language sql as \$\$ select p \$\$" > /dev/null
r=$("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR | sed -E 's/^.*ERROR: +([A-Z_]+).*/\1/'); [ "$r" = "VERSION_MISMATCH" ] && ok "a drifted function is refused" || bad "drift: $r"
r=$("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR | sed -E 's/^.*ERROR: +([A-Z_]+).*/\1/'); [ "$r" = "ROLLBACK_DRIFT" ] && ok "the rollback refuses a drifted function" || bad "rollback drift: $r"

# the sign-up email codes never reuse a code of the business or billing email catalogues (one code, one email: a
# notification preference for one never applies to another; #928 review)
codes=$(grep -oE "v_code := '[A-Z][0-9]+'" "$REPO/sql/zella_signup_approval.sql" | grep -oE "[A-Z][0-9]+" | sort -u | tr '\n' ' ')
clash=""; for c in $codes; do grep -qE "^\| *$c *\|" "$REPO/docs/BUSINESS_EMAILS.md" "$REPO/docs/BILLING_EMAILS.md" && clash="$clash $c"; done
[ "$codes" = "J1 J2 J3 " ] && [ -z "$clash" ] && ok "the sign-up emails J1 to J3 reuse no business or billing email code" || bad "email codes: $codes clash:$clash"
echo "signup_approval: $passes passed, $fails failed"
[ "$fails" = 0 ]
