#!/bin/bash
# A verification document is decided by someone other than the person who uploaded it, and a regulated industry's
# document needs two different reviewers to be verified (sql/zella_document_second_person.sql; ADMIN_GAPS #3, gaps-A
# V-1, owner decision B3; SEC-18).
#   BEFORE=1 tests/document_second_person/run.sh   the behavior checks on the state before this file (they fail)
# Isolated server only (tests/lib/build_live.sh); never production (QA-1). Fake data only (SEC-4).
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# run-unique names (the database and build_live.sh's template), claimed for the whole run (tests/lib/name_claim.sh,
# #740): concurrent runs never share or drop each other's database; only what this run made is dropped (CodeAnt on #750)
ZSFX="$$_$RANDOM"; DB=${ZT_DB:-zt_document_second_person_$ZSFX}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zt_docsecond_tpl_$ZSFX}
. "$REPO/tests/lib/own_state.sh" zella_document_second_person   # applied (sql/MANIFEST): the state before it, then production now
. "$REPO/tests/lib/name_claim.sh"; zclaim_init "$DB" "$ZPG_TEMPLATE"
# the base is production as it was just before this file (tests/lib/state_before.sh: the file is applied, so sql/MANIFEST
# up to it, rebuilt; deploy queue repair, 15 Dec 2026): zella_industry_identity, zella_admin_documents and
# zella_industry_launch_gate come before it
zclaim_build ${zown_until:+--until "$zown_until"} || exit 1
. "$REPO/tests/lib/now_helpers.sh"; zella_launch_industries   # the fixtures use a regulated industry
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
q() { "${P[@]}" -c "$1" 2>&1 | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\|NOTICE\)' | head -1; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_document_second_person.sql"; RB="$REPO/sql/rollback/zella_document_second_person_rollback.sql"
# the copy holds production's industries (beauty-salon and dental among them; the old reference load would now
# duplicate them), and sql/zella_industry_launch_gate.sql, applied before this file, marks dental regulated
prereq() {
  "$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} || { echo "FAIL the state before sql/zella_document_second_person.sql"; exit 1; }
}
prereq
fn() { q "select md5(pg_get_functiondef('public.zella_admin_document_decide(uuid,text,text,jsonb,text)'::regprocedure))"; }
state() { echo "$(q "select count(*) from information_schema.columns where table_name = 'business_verification_documents' and column_name in ('first_verified_by','first_verified_at')")/$(q "select count(*) from pg_trigger where tgname = 'zella_document_review_guard_trg'")"; }
LIVE=$(fn)

if ! zown_now; then
if [ -z "${BEFORE:-}" ]; then
  [ "$(state)" = 0/0 ] || bad "a clean database to start with: $(state)"
  "${P[@]}" -f "$F" > /dev/null && [ "$(state)" = 2/1 ] && ok "applies (two columns, one trigger, decide replaced)" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
  AFTER=$(fn)
  "${P[@]}" -f "$F" > /dev/null && [ "$(state)" = 2/1 ] && [ "$(fn)" = "$AFTER" ] && ok "applies twice, same result" || bad "second apply"
  "${P[@]}" -f "$RB" > /dev/null && [ "$(state)" = 0/0 ] && [ "$(fn)" = "$LIVE" ] && ok "rollback restores zella_admin_document_decide exactly and removes the guard and columns" || bad "rollback: $(state)"
  "${P[@]}" -f "$RB" > /dev/null && [ "$(state)" = 0/0 ] && ok "rollback runs twice" || bad "second rollback"
  q "create or replace function public.zella_admin_document_decide(p_document_id uuid, p_decision text, p_reason text, p_checks jsonb, p_expected_status text) returns jsonb language sql as \$\$ select '{}'::jsonb \$\$" > /dev/null
  # the file now takes the schema change lock first (deploy queue repair), whose select prints an empty line before the
  # error, so the refusal is read from the file's own output rather than its first line
  [[ "$("${P[@]}" -f "$F" 2>&1)" == *"ERROR:  VERSION_MISMATCH: zella_admin_document_decide "* ]] && [ "$(state)" = 0/0 ] && ok "refuses a zella_admin_document_decide it wasn't written for, changing nothing" || bad "version guard"
  # and, since the same change, it refuses to run at repeatable read (ISOLATION_REQUIRED), changing nothing
  [[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(state)" = 0/0 ] \
    && ok "refuses to run at repeatable read, changing nothing" || bad "isolation"
  zclaim_build || exit 1; prereq
  "${P[@]}" -f "$F" > /dev/null || { bad "apply on a fresh copy"; exit 1; }
fi
fi

# people: 1, 5 and 6 Zella Voice owners; 2 an admin role with businesses.manage
U=c7000000-0000-0000-0000-00000000000
q "insert into auth.users (id, email, invited_at) values ('${U}1','one@docs2.test',now()), ('${U}2','manager@docs2.test',now()), ('${U}5','five@docs2.test',now()), ('${U}6','six@docs2.test',now())" > /dev/null
q "insert into public.platform_admins (user_id, role) values ('${U}1','zella_owner'), ('${U}2','support_admin'), ('${U}5','zella_owner'), ('${U}6','zella_owner')" > /dev/null
q "delete from public.platform_role_permissions where role = 'support_admin'; insert into public.platform_role_permissions (role, permission) values ('support_admin','businesses.manage')" > /dev/null
as() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '${U}$1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
  set local role authenticated; $2; commit;" 2>&1 | grep -v '^{"sub"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | head -1; }
ALL='{"name_matches":true,"current":true,"readable":true}'
# decide <user> <doc> <verify|reject> <expected status> [field]: the answer's field (status by default), or the error code
decide() { local r="null"; [ "$3" = reject ] && r="'The photo is too dark to read'"
  as "$1" "select public.zella_admin_document_decide('$2', '$3', $r, '$ALL'::jsonb, '$4') ->> '${5:-status}'"; }
status() { q "select status from public.business_verification_documents where id = '$1'"; }

# businesses (the industry gate is on: insert with it off, these are existing businesses)
SAL=$(q "select id from public.industries where slug = 'beauty-salon'"); DEN=$(q "select id from public.industries where slug = 'dental'")
q "alter table public.businesses disable trigger zella_business_industry_gate_trg" > /dev/null
BS=$(q "insert into public.businesses (name, industry_id, onboarding_status) values ('Glow Salon', '$SAL', 'owner_setup') returning id")
BD=$(q "insert into public.businesses (name, industry_id, onboarding_status) values ('Smile Dental', '$DEN', 'owner_setup') returning id")
q "alter table public.businesses enable trigger zella_business_industry_gate_trg" > /dev/null
[ "$(q "select regulated from public.industries where id = '$DEN'")/$(q "select regulated from public.industries where id = '$SAL'")" = t/f ] || bad "fixture: dental regulated, salon not"
doc() { q "insert into public.business_verification_documents (business_id, kind, file_path, file_name, mime_type, size_bytes, status, uploaded_by)
  values ('$1', '$2', '$1/documents/$3', '$3', 'application/pdf', 1000, 'pending_review', $4) returning id"; }
S1=$(doc "$BS" owner_identity s1.pdf "'${U}1'"); S2=$(doc "$BS" business_registration s2.pdf "'${U}1'"); S3=$(doc "$BS" tax_registration s3.pdf null)
D1=$(doc "$BD" owner_identity d1.pdf "'${U}1'"); D2=$(doc "$BD" business_registration d2.pdf null); D3=$(doc "$BD" tax_registration d3.pdf null)

# ---- the uploader can't decide their own upload (V-1, SEC-18)
[ "$(decide 1 "$S1" verify pending_review)" = SECOND_PERSON_REQUIRED ] && [ "$(status "$S1")" = pending_review ] && ok "the admin who uploaded it can't verify it; nothing changed" || bad "self verify: $(status "$S1")"
[ "$(decide 1 "$S2" reject pending_review)" = SECOND_PERSON_REQUIRED ] && [ "$(status "$S2")" = pending_review ] && ok "nor reject it" || bad "self reject"
[ "$(q "select count(*) from public.audit_logs where entity_id in ('$S1','$S2')")" = 0 ] && ok "a refused decision writes no audit row" || bad "audit on refusal"
[ "$(decide 5 "$S1" verify pending_review)" = verified ] && ok "another admin verifies it (an unregulated industry needs one reviewer)" || bad "other admin verify"
[ "$(decide 2 "$S3" verify pending_review)" = verified ] && ok "a document uploaded by the owner (no admin uploader) is verified by one admin" || bad "owner upload"

# ---- the old document_review path writes the row directly (service role): the database refuses it too
upd() { q "update public.business_verification_documents set status = '$2', reviewed_by = '${U}$3', reviewed_at = now() where id = '$1' returning status"; }
[ "$(upd "$S2" verified 1)" = SECOND_PERSON_REQUIRED ] && ok "old path: the uploader's own verify is refused by the database" || bad "old path self verify"
[ "$(upd "$S2" rejected 1)" = SECOND_PERSON_REQUIRED ] && ok "old path: the uploader's own reject is refused" || bad "old path self reject"
[ "$(upd "$S2" verified 5)" = verified ] && ok "old path: another admin may still decide an unregulated document" || bad "old path other admin"
[ "$(q "update public.business_verification_documents set status = 'rejected', reviewed_by = null, review_note = 'x' where id = '$S3' returning status")" = REVIEWER_REQUIRED ] && ok "a decision with no reviewer recorded is refused" || bad "no reviewer"

# ---- a regulated industry: two different reviewers, neither the uploader (B3)
[ "$(decide 1 "$D1" verify pending_review)" = SECOND_PERSON_REQUIRED ] && ok "regulated: the uploader can't be either reviewer" || bad "regulated uploader"
[ "$(decide 5 "$D1" verify pending_review)" = pending_review ] && [ "$(decide 5 "$D2" verify pending_review awaiting_second_review)" = true ] \
  && [ "$(status "$D1")" = pending_review ] && ok "regulated: the first verify is recorded as a first approval; the document still waits" || bad "first approval: $(status "$D1")"
[ "$(q "select first_verified_by from public.business_verification_documents where id = '$D1'")" = "${U}5" ] && ok "regulated: the first approver is stored on the document" || bad "first_verified_by"
[ "$(q "select count(*) from public.audit_logs where entity_id = '$D1' and action = 'business.document_first_approved' and user_id = '${U}5'")" = 1 ] && ok "regulated: the first approval is audited" || bad "first approval audit"
[ "$(decide 5 "$D1" verify pending_review)" = SECOND_REVIEWER_REQUIRED ] && [ "$(status "$D1")" = pending_review ] && ok "regulated: the first approver can't give the second approval" || bad "same reviewer twice"
[ "$(upd "$D1" verified 5)" = SECOND_REVIEWER_REQUIRED ] && ok "regulated, old path: one person can't verify by writing the row" || bad "old path regulated same"
[ "$(upd "$D3" verified 5)" = SECOND_REVIEWER_REQUIRED ] && ok "regulated, old path: a verify without a first approval is refused" || bad "old path regulated no first"
[ "$(decide 6 "$D1" verify pending_review)" = verified ] && ok "regulated: a second, different admin verifies it" || bad "second reviewer"
[ "$(q "select (new_data ->> 'first_verified_by') || '/' || user_id from public.audit_logs where entity_id = '$D1' and action = 'business.document_verified'")" = "${U}5/${U}6" ] \
  && ok "regulated: the verified audit row names both reviewers" || bad "verified audit"
# a rejection needs one person (the safe direction) and clears a first approval
[ "$(decide 6 "$D2" reject pending_review)" = rejected ] && [ "$(q "select coalesce(first_verified_by::text, 'none') from public.business_verification_documents where id = '$D2'")" = none ] \
  && ok "regulated: one admin may reject, which clears the first approval" || bad "reject clears"
[ "$(decide 5 "$D2" verify rejected)" = rejected ] && [ "$(decide 6 "$D2" verify rejected)" = verified ] && ok "regulated: after a rejection, verifying needs two reviewers again" || bad "re-verify after reject"
# every rejection path clears a first approval: the old edge action writes the row directly
D4=$(doc "$BD" owner_identity d4.pdf null)
[ "$(decide 5 "$D4" verify pending_review)" = pending_review ] && [ "$(upd "$D4" rejected 6)" = rejected ] \
  && [ "$(q "select coalesce(first_verified_by::text, 'none') || '/' || coalesce(first_verified_at::text, 'none') from public.business_verification_documents where id = '$D4'")" = none/none ] \
  && ok "regulated, old path: a rejection clears the first approval too" || bad "old path reject clears: $(q "select first_verified_by from public.business_verification_documents where id = '$D4'")"
[ "$(decide 2 "$D4" verify rejected)" = rejected ] && [ "$(decide 2 "$D4" verify rejected)" = SECOND_REVIEWER_REQUIRED ] && [ "$(decide 1 "$D4" verify rejected)" = verified ] \
  && ok "regulated, old path: after that rejection, verifying needs two new reviewers" || bad "old path re-verify: $(status "$D4")"
# a rejection of a rejected document that holds a first approval clears it; without one it is NO_CHANGE
D5=$(doc "$BD" owner_identity d5.pdf null)
[ "$(decide 6 "$D5" reject pending_review)" = rejected ] && [ "$(decide 6 "$D5" reject rejected)" = NO_CHANGE ] && ok "rejecting a rejected document with no first approval is NO_CHANGE" || bad "duplicate reject"
[ "$(decide 5 "$D5" verify rejected)" = rejected ] && [ "$(decide 6 "$D5" reject rejected)" = rejected ] \
  && [ "$(q "select coalesce(first_verified_by::text, 'none') from public.business_verification_documents where id = '$D5'")" = none ] \
  && ok "regulated: rejecting a rejected document clears its first approval" || bad "reject clears on rejected: $(q "select first_verified_by from public.business_verification_documents where id = '$D5'")"
[ "$(decide 6 "$D5" verify rejected)" = rejected ] && [ "$(q "select first_verified_by from public.business_verification_documents where id = '$D5'")" = "${U}6" ] \
  && ok "regulated: the next verify is a new first approval, not a final one" || bad "after reject of rejected: $(status "$D5")"
# the old edge action rejecting a document that is already rejected but holds a new first approval clears it too
D6=$(doc "$BD" owner_identity d6.pdf null)
[ "$(decide 6 "$D6" reject pending_review)" = rejected ] && [ "$(decide 5 "$D6" verify rejected)" = rejected ] \
  && [ "$(upd "$D6" rejected 2)" = rejected ] \
  && [ "$(q "select coalesce(first_verified_by::text, 'none') || '/' || coalesce(first_verified_at::text, 'none') from public.business_verification_documents where id = '$D6'")" = none/none ] \
  && ok "regulated, old path: rejecting a rejected document again clears its first approval" || bad "old path re-reject: $(q "select first_verified_by from public.business_verification_documents where id = '$D6'")"
[ "$(decide 6 "$D6" verify rejected)" = rejected ] && [ "$(q "select first_verified_by from public.business_verification_documents where id = '$D6'")" = "${U}6" ] \
  && ok "regulated, old path: after that, the next verify is a new first approval, not a final one" || bad "old path re-reject then verify: $(status "$D6")"
# a same-status decision is still a decision: the uploader can't make it on any path (SEC-18). A rejected regulated
# document holding a new first approval can't have it cleared by the uploader's re-rejection
D7=$(doc "$BD" owner_identity d7.pdf "'${U}1'")
[ "$(decide 6 "$D7" reject pending_review)" = rejected ] && [ "$(decide 5 "$D7" verify rejected)" = rejected ] \
  && [ "$(upd "$D7" rejected 1)" = SECOND_PERSON_REQUIRED ] \
  && [ "$(q "select first_verified_by || '/' || reviewed_by from public.business_verification_documents where id = '$D7'")" = "${U}5/${U}6" ] \
  && ok "old path: the uploader can't re-reject their own rejected document (its first approval stays)" || bad "same-status self reject: $(q "select coalesce(first_verified_by::text, 'none') || '/' || reviewed_by from public.business_verification_documents where id = '$D7'")"
[ "$(upd "$S1" verified 1)" = SECOND_PERSON_REQUIRED ] && [ "$(q "select reviewed_by from public.business_verification_documents where id = '$S1'")" = "${U}5" ] \
  && ok "old path: the uploader can't re-verify their own verified document either" || bad "same-status self verify"
[ "$(q "update public.business_verification_documents set status = 'rejected', reviewed_by = null where id = '$D7' returning status")" = REVIEWER_REQUIRED ] \
  && ok "a same-status decision with no reviewer recorded is refused" || bad "same-status no reviewer"
[ "$(upd "$D7" rejected 2)" = rejected ] && [ "$(q "select coalesce(first_verified_by::text, 'none') from public.business_verification_documents where id = '$D7'")" = none ] \
  && ok "old path: another admin's re-rejection still clears the first approval" || bad "same-status other reject"
# a first approval keeps its exception: a row decided before this rule by its uploader can still get a first approval
D8=$(doc "$BD" owner_identity d8.pdf "'${U}1'")
q "alter table public.business_verification_documents disable trigger zella_document_review_guard_trg; update public.business_verification_documents set status = 'rejected', reviewed_by = '${U}1', reviewed_at = now() where id = '$D8'; alter table public.business_verification_documents enable trigger zella_document_review_guard_trg" > /dev/null
[ "$(decide 5 "$D8" verify rejected)" = rejected ] && [ "$(q "select first_verified_by from public.business_verification_documents where id = '$D8'")" = "${U}5" ] \
  && ok "a first approval on a rejected document is not refused for the earlier reviewer" || bad "first approval exception: $(decide 5 "$D8" verify rejected)"
# the rejection trigger and every existing refusal still work
[ "$(decide 6 "$D1" verify pending_review)" = STALE ] && ok "the existing STALE check still runs first" || bad "stale"

# ---- rollback with first approvals held: the restored writers don't clear them, so the rollback does (audited), and
# applying again starts every regulated document over with two fresh approvals
if ! zown_now; then
if [ -z "${BEFORE:-}" ]; then
  HELD=$(q "select count(*) from public.business_verification_documents where first_verified_by is not null")
  [ "$HELD" -ge 1 ] || bad "fixture: a first approval is held ($HELD)"
  BEFORE_ROWS=$(q "select count(*) || '/' || string_agg(status, ',' order by id) from public.business_verification_documents")
  "${P[@]}" -f "$RB" > /dev/null && [ "$(state)" = 0/0 ] && ok "rollback with first approvals held removes the columns" || bad "rollback held: $(state)"
  [ "$(q "select count(*) || '/' || string_agg(status, ',' order by id) from public.business_verification_documents")" = "$BEFORE_ROWS" ] && ok "rollback keeps every document and its status" || bad "rollback rows"
  [ "$(q "select count(*) from public.audit_logs where action = 'business.document_first_approval_cleared' and old_data ? 'first_verified_by' and new_data ->> 'reason' = 'rollback'")" = "$HELD" ] \
    && ok "rollback writes an audit row for each first approval it clears ($HELD)" || bad "rollback audit: $(q "select count(*) from public.audit_logs where action = 'business.document_first_approval_cleared'")"
  "${P[@]}" -f "$F" > /dev/null && [ "$(decide 6 "$D7" verify rejected)" = rejected ] && [ "$(q "select first_verified_by from public.business_verification_documents where id = '$D7'")" = "${U}6" ] \
    && ok "applied again, the next verify is a new first approval" || bad "reapply after rollback: $(status "$D7")"
fi
fi

echo "$fails failed"; ZCLAIM_STATUS=$fails; [ $fails -eq 0 ]
