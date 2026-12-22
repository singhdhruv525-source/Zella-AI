#!/usr/bin/env bash
# sql/zella_photo_id_only.sql (owner, 14 Dec 2026, D-296) on an ISOLATED copy of production's structure (never
# production; QA-1). Test data only (SEC-4). Nothing is called and no switch outside this copy is touched.
# Checks:
#   - before the file, the business registration is required (these checks must fail);
#   - the owner's identity needs only the photo ID: verified with no registration, "needed" asks only for the photo ID;
#   - a rejected registration no longer uses up an identity try; a rejected photo ID still does;
#   - finishing Create Business needs no document, and the check says so in words;
#   - Verification's Missing list counts a business as missing only its photo ID;
#   - an owner whose tries were used up by rejected registrations under the old rule is not stuck: tries are recounted
#     from photo ID rejections (and identity provider declines) only, never raised; the rollback puts them back exactly;
#   - applies twice; the rollback restores every changed definition exactly and runs twice.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
ZSFX="$$_$RANDOM"; DB=${DB:-zpid_$ZSFX}
. "$REPO/tests/lib/own_state.sh" zella_photo_id_only   # applied (sql/MANIFEST): the state before it, then production now
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zpid_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
zclaim_build ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build"; ZCLAIM_STATUS=1; exit 1; }
FILE="$REPO/sql/zella_photo_id_only.sql"; RB="$REPO/sql/rollback/zella_photo_id_only_rollback.sql"
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "$1" 2>&1; }
# a signed in platform admin (aal2) reading an expression
as() { q "do \$\$ declare r text; begin perform set_config('request.jwt.claims', json_build_object('sub', '$1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
  perform set_config('request.jwt.claim.sub', '$1', true); set local role authenticated; begin r := $2; exception when others then r := 'ERR:' || sqlerrm; end; reset role;
  raise warning 'R=%', r; end \$\$" 2>&1 | sed -n 's/.*R=//p' | head -1; }
chk() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (got '$2', want '$3')"; fi; }
defs() { q "select md5(string_agg(s || ':' || md5(pg_get_functiondef(to_regprocedure(s))), '|' order by s)) from unnest(array[
  'public.zella_onboarding_identity(uuid)', 'public.zella_onboarding_document_rejected_trg()',
  'public.zella_admin_setup_state(uuid)', 'public.zella_admin_documents_page(jsonb)']) s"; }

ADMIN=e9200000-0000-4000-8000-000000000001
q "insert into auth.users (id, email, invited_at) values ('$ADMIN', 'ops@pid.test', now());
   insert into public.platform_admins (user_id, role) values ('$ADMIN', 'zella_owner') on conflict do nothing" > /dev/null || { echo "FAIL users"; ZCLAIM_STATUS=1; exit 1; }
biz() { local b; b=$(q "insert into public.businesses (name, industry_id, onboarding_status, timezone) values ('$1', (select id from public.industries where slug = 'plumbing'), 'owner_setup', 'America/Chicago') returning id" | head -1)
  [[ "$b" =~ ^[0-9a-f-]{36}$ ]] || { echo "FAIL setup: business $1 ($b)"; ZCLAIM_STATUS=1; exit 1; }; echo "$b"; }
doc() { # business, kind, status
  q "insert into public.business_verification_documents (business_id, kind, file_path, file_name, mime_type, size_bytes, status)
     values ('$1', '$2', '$1/$2/test.pdf', 'test.pdf', 'application/pdf', 1000, '$3') returning id" | head -1; }
onb() { q "insert into public.owner_onboarding (business_id, current_step) values ('$1', 'identity')" > /dev/null || bad "onboarding $1"; }
ident() { q "select public.zella_onboarding_identity('$1') ->> '$2'"; }
attempts() { q "select identity_attempts from public.owner_onboarding where business_id = '$1'"; }
docs_ok() { as "$ADMIN" "(select c ->> 'ok' from jsonb_array_elements(public.zella_admin_setup_state('$1') #> '{goLive,checks}') c where c ->> 'key' = 'documents')"; }
missing_ids() { as "$ADMIN" "(select coalesce(string_agg(x ->> 'business_id', ',' order by x ->> 'business_id'), '') from jsonb_array_elements(public.zella_admin_documents_page(jsonb_build_object('status', 'missing', 'businessId', '$1')) -> 'rows') x)"; }

# ID: only a verified photo ID. NOID: nothing. REJ: for the try counting.
ID=$(biz "Example Photo Id Plumbing") || exit 1; onb "$ID"; doc "$ID" owner_identity verified > /dev/null
NOID=$(biz "Example No Documents Plumbing") || exit 1; onb "$NOID"
REJ=$(biz "Example Rejected Plumbing") || exit 1; onb "$REJ"
REG=$(doc "$REJ" business_registration pending_review); PHOTO=$(doc "$REJ" owner_identity pending_review)

# tries used up under the old rule (owner, 14 Dec 2026): STUCK by two rejected registrations, MIXED by one rejected
# registration and one rejected photo ID (since replaced, known from the audit log), PHOTO2 by two rejected photo IDs
tries() { q "update public.owner_onboarding set identity_attempts = $2 where business_id = '$1'" > /dev/null; }
STUCK=$(biz "Example Stuck Plumbing") || exit 1; onb "$STUCK"; doc "$STUCK" business_registration replaced > /dev/null; doc "$STUCK" business_registration rejected > /dev/null; tries "$STUCK" 2
MIXED=$(biz "Example Mixed Plumbing") || exit 1; onb "$MIXED"; doc "$MIXED" business_registration rejected > /dev/null; tries "$MIXED" 2
OLDID=$(doc "$MIXED" owner_identity replaced)
q "insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
   values ('$MIXED', '$ADMIN', 'business.document_rejected', 'verification_document', '$OLDID', jsonb_build_object('status', 'rejected', 'kind', 'owner_identity'))" > /dev/null || bad "audit row"
PHOTO2=$(biz "Example Two Photo Ids Plumbing") || exit 1; onb "$PHOTO2"
doc "$PHOTO2" owner_identity rejected > /dev/null; doc "$PHOTO2" owner_identity replaced > /dev/null
q "insert into public.identity_verification_events (provider, event_id, scope, business_id, outcome, subject, result)
   values ('persona', 'evt-test-1', 'business', '$PHOTO2', 'declined', 'inq-test-1', 'applied')" > /dev/null || bad "provider event"
tries "$PHOTO2" 2
chk "before the file: an owner whose tries went on registrations is stuck in review (the gap)" "$(ident "$STUCK" status)" "in_review"

before=$(defs)
# before the file: the registration is required (these must fail before, pass after)
check_all() {
  chk "$1: a verified photo ID alone verifies the owner" "$(ident "$ID" status)" "verified"
  chk "$1: nothing uploaded asks only for the photo ID" "$(ident "$NOID" upload_kinds)" '["owner_identity"]'
  # the registration really is rejected, or the zero tries below would prove nothing (a setup failure fails the suite,
  # before the file too: see SETUP below)
  [ "$(q "update public.business_verification_documents set status = 'rejected', review_note = 'Test', reviewed_by = '$ADMIN' where id = '$REG' returning status")" = "rejected" ] \
    || bad "SETUP $1: the registration could not be rejected"
  chk "$1: a rejected registration doesn't use up a try" "$(attempts "$REJ")" "0"
  [ "$(q "update public.business_verification_documents set status = 'pending_review', review_note = null where id = '$REG' returning status;
          update public.owner_onboarding set identity_attempts = 0 where business_id = '$REJ' returning identity_attempts")" = "$(printf 'pending_review\n0')" ] \
    || bad "SETUP $1: the registration could not be put back to waiting"
  chk "$1: finishing Create Business needs no document" "$(docs_ok "$NOID")" "true"
  chk "$1: Missing lists a business without its photo ID only" "$(missing_ids "$ID")" ""
}
if ! zown_now; then
echo "-- before the file (each of these must FAIL)"
out=$(check_all before); echo "$out" | sed 's/^/   /'
nb=$(echo "$out" | grep -c '^PASS' || true)
if [ "$nb" = "0" ]; then ok "every check fails before the file"; else bad "$nb checks passed before the file"; fi
if echo "$out" | grep -q '^FAIL SETUP'; then bad "a setup step failed before the file"; fi

# a photo ID rejected while the file runs (CodeAnt 4921741308): RACE's tries were used up by two rejected registrations;
# session B rejects its photo ID (the trigger adds a try) and holds its transaction open while the file starts. The
# recount must include B's rejection once B commits, never write a count read before it
RACE=$(biz "Example Race Plumbing") || exit 1; onb "$RACE"
doc "$RACE" business_registration rejected > /dev/null; doc "$RACE" business_registration replaced > /dev/null; tries "$RACE" 2
RPHOTO=$(doc "$RACE" owner_identity pending_review)
( "${P[@]}" -d "$DB" -c "begin" -c "update public.business_verification_documents set status = 'rejected', review_note = 'Test', reviewed_by = '$ADMIN' where id = '$RPHOTO'" \
    -c "select pg_sleep(2)" -c "commit" > /dev/null 2>&1 ) &
held=$!; sleep 0.7
"${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && ok "applies" || bad "applies"
wait "$held"
chk "a photo ID rejected while the file ran still counts (the recount sees it)" "$(attempts "$RACE")" "1"
"${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && ok "applies twice" || bad "applies twice"
fi
echo "-- after the file"
check_all after
chk "the check says no document is needed now" "$(as "$ADMIN" "(select c ->> 'detail' from jsonb_array_elements(public.zella_admin_setup_state('$NOID') #> '{goLive,checks}') c where c ->> 'key' = 'documents')")" \
  "No documents needed now: the owner verifies their photo ID after the invitation"
chk "a business with no photo ID is still missing it" "$(missing_ids "$NOID")" "$NOID"
[ "$(q "update public.business_verification_documents set status = 'rejected', review_note = 'Test', reviewed_by = '$ADMIN' where id = '$PHOTO' returning status")" = "rejected" ] \
  || bad "SETUP: the photo ID could not be rejected"
chk "a rejected photo ID still uses up a try" "$(attempts "$REJ")" "1"
chk "with no photo ID the owner is asked to try again" "$(ident "$REJ" status)" "try_again"
chk "a registration upload is kept (still listed)" "$(q "select count(*) from jsonb_array_elements(public.zella_onboarding_identity('$REJ') -> 'documents') d where d ->> 'kind' = 'business_registration'")" "1"

# tries recounted from photo IDs only (owner, 14 Dec 2026)
if ! zown_now; then   # recounted once, when the file was applied
chk "tries used by rejected registrations are given back" "$(attempts "$STUCK")" "0"
chk "that owner is asked for the photo ID again, not stuck in review" "$(ident "$STUCK" status) $(ident "$STUCK" upload_kinds)" 'needed ["owner_identity"]'
chk "a rejected photo ID (since replaced) still counts; the registration doesn't" "$(attempts "$MIXED")" "1"
fi
chk "a rejected photo ID and a provider decline both still count" "$(attempts "$PHOTO2")" "2"
chk "the owner with two failed photo ID tries stays in review" "$(ident "$PHOTO2" status)" "in_review"

# the rollback refuses anything but read committed: at repeatable read its snapshot predates the lock wait, so it could
# see no archive rows and undo nothing (CodeAnt on #828)
after=$(defs)
if ! zown_now; then
out=$("${P[@]}" -d "$DB" -c "set default_transaction_isolation = 'repeatable read'" -f "$RB" 2>&1)
case "$out" in *ISOLATION_REQUIRED*) ok "rollback refuses repeatable read";; *) bad "rollback refuses repeatable read (got: ${out:0:160})";; esac
chk "nothing undone at repeatable read" "$(defs)" "$after"
# a replaced function dropped after the file: the rollback stops (ROLLBACK_DRIFT) and recreates nothing (CodeAnt on #828)
saved=$(mktemp); "${P[@]}" -d "$DB" -c "select pg_get_functiondef('public.zella_admin_documents_page(jsonb)'::regprocedure)" > "$saved"
grant=$(q "select count(*) from information_schema.routine_privileges where routine_name = 'zella_admin_documents_page' and grantee = 'authenticated'")
q "drop function public.zella_admin_documents_page(jsonb)" > /dev/null
out=$("${P[@]}" -d "$DB" -f "$RB" 2>&1)
case "$out" in *ROLLBACK_DRIFT*) ok "rollback stops on a dropped function";; *) bad "rollback stops on a dropped function (got: ${out:0:160})";; esac
chk "the dropped function is not recreated" "$(q "select to_regprocedure('public.zella_admin_documents_page(jsonb)') is null")" "t"
# put it back as the file left it, for the exact rollback below
"${P[@]}" -d "$DB" -f "$saved" > /dev/null 2>&1; rm -f "$saved"
q "revoke all on function public.zella_admin_documents_page(jsonb) from public, anon" > /dev/null
[ "$grant" != "0" ] && q "grant execute on function public.zella_admin_documents_page(jsonb) to authenticated" > /dev/null
chk "the test put the function back" "$(defs)" "$after"
# the archive gone while the file's zella_onboarding_identity is still in place: the rollback refuses, never looks done
. "$REPO/tests/lib/rollback_archive_missing.sh"
rollback_archive_missing_checks "$RB" zella_photo_id_only 'public.zella_onboarding_identity(uuid)'
rollback_archive_changed_check "$RB" zella_photo_id_only 'public.zella_onboarding_identity(uuid)'
rollback_drift_without_archive_check "$RB" zella_photo_id_only 'public.zella_admin_documents_page(jsonb)'
rollback_archive_row_missing_check "$RB" zella_photo_id_only 'public.zella_admin_documents_page(jsonb)' 'public.zella_onboarding_identity(uuid)'
"${P[@]}" -d "$DB" -f "$RB" > /dev/null 2>&1 && ok "rollback runs" || bad "rollback runs"
"${P[@]}" -d "$DB" -f "$RB" > /dev/null 2>&1 && ok "rollback runs twice" || bad "rollback runs twice"
chk "rollback restores every definition exactly" "$(defs)" "$before"
chk "rollback puts the recounted tries back exactly" "$(attempts "$STUCK") $(attempts "$MIXED") $(attempts "$PHOTO2")" "2 2 2"
chk "rollback leaves no saved values behind" "$(q "select count(*) from public.zella_migration_values where migration = 'zella_photo_id_only'")" "0"
fi

echo "photo_id_only: $fails failed"
[ "$fails" = 0 ] || ZCLAIM_STATUS=1
exit $ZCLAIM_STATUS
