#!/bin/bash
# The Verification desk's database reads and decisions (sql/zella_admin_documents.sql):
#   zella_admin_documents_page(p jsonb)  one page of verification documents (or businesses missing one), exact totals
#   zella_admin_document_decide(...)     verify or reject one document, against the status the reviewer saw (STALE),
#                                        with the checklist and reason stored and audited in the same transaction
# Isolated server only (tests/lib/build_live.sh); never production (QA-1). Fake data only (SEC-4).
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# run-unique names (the database and build_live.sh's template), claimed for the whole run (tests/lib/name_claim.sh,
# #740): concurrent runs never share or drop each other's database; only what this run made is dropped (CodeAnt on #750)
ZSFX="$$_$RANDOM"; DB=${ZT_DB:-zt_admin_documents_$ZSFX}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zt_admin_documents_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"; zclaim_init "$DB" "$ZPG_TEMPLATE"
# the state just before sql/zella_industry_identity.sql (applied 9 Dec 2026, sql/MANIFEST), which this suite applies itself
zclaim_build --until zella_industry_identity || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1"; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_admin_documents.sql"; RB="$REPO/sql/rollback/zella_admin_documents_rollback.sql"
q "truncate public.industries cascade" > /dev/null 2>&1
"$REPO/tests/fixtures/load_reference.sh" $DB > /dev/null || { echo "FAIL reference industries"; exit 1; }
"${P[@]}" -f "$REPO/sql/zella_industry_identity.sql" > /dev/null || { echo "FAIL needs zella_industry_identity"; exit 1; }
fns() { q "select count(*) from pg_proc where proname in ('zella_admin_documents_page','zella_admin_document_decide')"; }
col() { q "select count(*) from information_schema.columns where table_schema = 'public' and table_name = 'business_verification_documents' and column_name = 'review_checks'"; }
idx() { q "select count(*) from pg_indexes where indexname = 'business_verification_documents_status_idx'"; }
state() { echo "$(fns)/$(col)/$(idx)"; }

# apply, again, roll back, again, apply again
[ "$(state)" = 0/0/0 ] || bad "a clean database to start with: $(state)"
"${P[@]}" -f "$F" > /dev/null && [ "$(state)" = 2/1/1 ] && ok "applies (two functions, one column, one index)" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
"${P[@]}" -f "$F" > /dev/null && [ "$(state)" = 2/1/1 ] && ok "applies again" || bad "second apply"
"${P[@]}" -f "$RB" > /dev/null && [ "$(state)" = 0/0/0 ] && ok "rollback removes all of it" || bad "rollback: $(state)"
"${P[@]}" -f "$RB" > /dev/null && [ "$(state)" = 0/0/0 ] && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null && [ "$(state)" = 2/1/1 ] && ok "applies again after the rollback" || bad "re-apply"

# people: 1 a Zella Voice owner, 2 a support admin with businesses.view only, 3 a business owner (member, not an admin),
# 4 a signed in user who isn't an admin, 5 a second Zella Voice owner (the second reviewer)
U=c5000000-0000-0000-0000-00000000000
q "insert into auth.users (id, email, invited_at) values ('${U}1','admin@docs.test',now()), ('${U}2','support@docs.test',now()),
   ('${U}3','owner@docs.test',now()), ('${U}4','someone@docs.test',now()), ('${U}5','admin2@docs.test',now())" > /dev/null
q "insert into public.platform_admins (user_id, role) values ('${U}1','zella_owner'), ('${U}2','support_admin'), ('${U}5','zella_owner')" > /dev/null
q "delete from public.platform_role_permissions where role = 'support_admin'; insert into public.platform_role_permissions (role, permission) values ('support_admin','businesses.view')" > /dev/null
# as <user digit> <sql> [aal]: runs as that signed in person; prints the first line, or the error code
as() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '${U}$1', 'role', 'authenticated', 'aal', '${3:-aal2}')::text, true);
  set local role authenticated; $2; commit;" 2>&1 | grep -v '^{"sub"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | head -1; }
page() { as 1 "select public.zella_admin_documents_page('$1'::jsonb)"; }
j() { as 1 "select (public.zella_admin_documents_page('$1'::jsonb)) #>> '{$2}'"; }
files() { as 1 "select string_agg(r->>'file_name', ',' order by o) from jsonb_array_elements(public.zella_admin_documents_page('$1'::jsonb)->'rows') with ordinality x(r, o)"; }
# decide <user> <doc> <decision> <reason or null> <checks json or null> <expected>
decide() { local r="null" c="null"; [ "$4" != null ] && r="'$4'"; [ "$5" != null ] && c="'$5'::jsonb"
  as "$1" "select public.zella_admin_document_decide('$2', '$3', $r, $c, '$6')" "${7:-aal2}"; }
ALL='{"name_matches":true,"current":true,"readable":true}'

# businesses: A and D dental, B beauty salon, C dental and cancelled
DEN=$(q "select id from public.industries where slug='dental'"); SAL=$(q "select id from public.industries where slug='beauty-salon'")
mk() { q "insert into public.businesses (name, industry_id, onboarding_status, created_at) values ('$1', '$2', '$3', now() - interval '$4 days') returning id" | head -1; }
BA=$(mk 'Alpha Dental' "$DEN" owner_setup 10); BB=$(mk 'Beta Salon' "$SAL" active 9); BC=$(mk 'Gone Dental' "$DEN" active 8); BD=$(mk 'Delta Dental' "$DEN" business_info 7)
q "update public.businesses set cancelled_at = now() where id = '$BC'" > /dev/null
q "insert into public.business_members (business_id, user_id, role, status) values ('$BA','${U}3','owner','active')" > /dev/null
doc() { q "insert into public.business_verification_documents (business_id, kind, file_path, file_name, mime_type, size_bytes, status, created_at)
  values ('$1', '$2', '$1/documents/$3', '$3', 'application/pdf', $4, '$5', now() - interval '$6 hours') returning id" | head -1; }
A_REG=$(doc "$BA" business_registration a-reg.pdf 1000 pending_review 72)
A_ID=$(doc "$BA" owner_identity a-id.pdf 2000 pending_review 24)
B_REG=$(doc "$BB" business_registration b-reg.pdf 3000 verified 100)
B_OLD=$(doc "$BB" owner_identity b-id-old.pdf 4000 replaced 90)
B_ID=$(doc "$BB" owner_identity b-id.pdf 5000 rejected 80)
B_TAX=$(doc "$BB" tax_registration b-tax.pdf 6000 pending_review 48)
q "update public.business_verification_documents set review_note = 'The photo is too dark to read', reviewed_at = now() - interval '1 hour' where id = '$B_ID'" > /dev/null
q "insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, created_at) values ('$BD', '${U}1', 'business.documents_requested', 'business', '$BD', now() - interval '2 hours')" > /dev/null

# ---- who may run them (TEN-7, SEC-6, SEC-9)
[ "$(as 4 "select public.zella_admin_documents_page('{}'::jsonb)")" = NOT_ALLOWED ] && ok "page: a signed in user who isn't an admin is refused" || bad "page non admin"
[ "$(as 3 "select public.zella_admin_documents_page('{}'::jsonb)")" = NOT_ALLOWED ] && ok "page: a business's own owner is refused" || bad "page business owner"
[ "$(as 2 "select public.zella_admin_documents_page('{}'::jsonb)")" = NOT_ALLOWED ] && ok "page: an admin role without businesses.manage is refused" || bad "page view-only admin: $(as 2 "select public.zella_admin_documents_page('{}'::jsonb)")"
[ "$(as 1 "select public.zella_admin_documents_page('{}'::jsonb)" aal1)" = MFA_REQUIRED ] && ok "page: an admin without two step sign in is refused" || bad "page aal1: $(as 1 "select public.zella_admin_documents_page('{}'::jsonb)" aal1)"
[ "$(decide 4 "$A_REG" verify null "$ALL" pending_review)" = NOT_ALLOWED ] && ok "decide: a signed in user who isn't an admin is refused" || bad "decide non admin"
[ "$(decide 3 "$A_REG" verify null "$ALL" pending_review)" = NOT_ALLOWED ] && ok "decide: a business's own owner is refused" || bad "decide business owner"
[ "$(decide 2 "$A_REG" verify null "$ALL" pending_review)" = NOT_ALLOWED ] && ok "decide: an admin role without businesses.manage is refused" || bad "decide view-only admin"
[ "$(decide 1 "$A_REG" verify null "$ALL" pending_review aal1)" = MFA_REQUIRED ] && ok "decide: an admin without two step sign in is refused" || bad "decide aal1"
PRIV=$(q "select string_agg(has_function_privilege(r, f, 'execute')::text, ',' order by r, f) from unnest(array['anon','public']) r,
  unnest(array['public.zella_admin_documents_page(jsonb)','public.zella_admin_document_decide(uuid,text,text,jsonb,text)']) f")
[ "$PRIV" = "false,false,false,false" ] && ok "signed out callers can run neither" || bad "anon/public execute: $PRIV"
[ "$(q "select status from public.business_verification_documents where id = '$A_REG'")" = pending_review ] && ok "refusals changed nothing" || bad "refusal changed the row"

# ---- the page: totals, filters, order, row fields
[ "$(j '{}' totals,pending_review)/$(j '{}' totals,verified)/$(j '{}' totals,rejected)/$(j '{}' totals,all)/$(j '{}' totals,missing)" = "3/1/1/5/2" ] \
  && ok "exact totals: 3 waiting, 1 verified, 1 rejected, 5 in all (replaced left out), 2 businesses missing a document (canceled left out)" \
  || bad "totals: $(j '{}' totals)"
[ "$(j '{}' status)" = pending_review ] && [ "$(j '{}' size)" = 25 ] && [ "$(j '{}' page)" = 0 ] && ok "defaults: waiting, 25 a page, page 0" || bad "defaults"
[ "$(files '{}')" = "a-reg.pdf,b-tax.pdf,a-id.pdf" ] && ok "waiting: oldest first" || bad "pending order: $(files '{}')"
[ "$(files '{"status":"all"}')" = "a-id.pdf,b-tax.pdf,a-reg.pdf,b-id.pdf,b-reg.pdf" ] && ok "all: newest upload first, replaced left out" || bad "all order: $(files '{"status":"all"}')"
[ "$(files '{"status":"rejected"}')" = "b-id.pdf" ] && [ "$(files '{"status":"verified"}')" = "b-reg.pdf" ] && ok "rejected and verified filters" || bad "rejected/verified"
[ "$(files "{\"businessId\":\"$BA\"}")" = "a-reg.pdf,a-id.pdf" ] && [ "$(j "{\"businessId\":\"$BA\"}" totals,all)/$(j "{\"businessId\":\"$BA\"}" totals,missing)" = 2/0 ] \
  && ok "one business: its rows and its totals only" || bad "business filter: $(j "{\"businessId\":\"$BA\"}" totals)"
[ "$(j '{}' oldestPendingAt | cut -c1-10)" = "$(q "select to_char((now() - interval '72 hours') at time zone 'UTC', 'YYYY-MM-DD')")" ] && ok "the oldest waiting upload's time" || bad "oldestPendingAt: $(j '{}' oldestPendingAt)"
R0='rows,0'
[ "$(j '{}' $R0,business_name)|$(j '{}' $R0,industry_name)|$(j '{}' $R0,kind)|$(j '{}' $R0,size_bytes)|$(j '{}' $R0,status)|$(j '{}' $R0,business_id)" = "Alpha Dental|$(q "select name from public.industries where id = '$DEN'")|business_registration|1000|pending_review|$BA" ] \
  && ok "a row: business, industry, kind, size, status" || bad "row: $(j '{}' rows,0)"
[ -n "$(j '{}' $R0,identity,art)" ] && [ "$(j '{}' $R0,identity,art)" = "$(q "select identity->>'art' from public.industries where id = '$DEN'")" ] && ok "a row carries its industry's identity" || bad "identity: $(j '{}' $R0,identity)"
AGE=$(j '{}' $R0,age_seconds); [ -n "$AGE" ] && [ "$AGE" -ge 259190 ] && [ "$AGE" -le 259300 ] && ok "age in seconds since upload ($AGE)" || bad "age: $AGE"
[ "$(q "select '$(j '{}' $R0,created_at)'::timestamptz = created_at from public.business_verification_documents where id = '$A_REG'")" = t ] && ok "uploaded time" || bad "created_at"
[ "$(as 1 "select count(*) from jsonb_array_elements(public.zella_admin_documents_page('{\"status\":\"all\"}'::jsonb)->'rows') r where r ? 'file_path' or r::text like '%/documents/%' or r ? 'url' or r ? 'signed_url'")" = 0 ] \
  && ok "no file path, file contents or link in any row" || bad "a row leaks a path"
[ "$(as 1 "select r->>'review_note' from jsonb_array_elements(public.zella_admin_documents_page('{\"status\":\"rejected\"}'::jsonb)->'rows') r")" = "The photo is too dark to read" ] && ok "a rejected row carries its reason" || bad "rejected reason"
# missing: businesses (not documents), oldest business first, with what is missing and the last request
MS=$(as 1 "select string_agg((r->>'business_name') || '=' || (r->'missing')::text, ';' order by o) from jsonb_array_elements(public.zella_admin_documents_page('{\"status\":\"missing\"}'::jsonb)->'rows') with ordinality x(r, o)")
[ "$MS" = 'Beta Salon=["owner_identity"];Delta Dental=["business_registration", "owner_identity"]' ] && ok "missing: one row per business, a rejected required document counts as missing, canceled left out" || bad "missing: $MS"
[ -n "$(as 1 "select r->>'last_requested_at' from jsonb_array_elements(public.zella_admin_documents_page('{\"status\":\"missing\"}'::jsonb)->'rows') r where r->>'business_name' = 'Delta Dental'")" ] \
  && [ -z "$(as 1 "select r->>'last_requested_at' from jsonb_array_elements(public.zella_admin_documents_page('{\"status\":\"missing\"}'::jsonb)->'rows') r where r->>'business_name' = 'Beta Salon'")" ] \
  && ok "missing: the last documents request, or none" || bad "last_requested_at"
[ "$(j '{"status":"missing"}' total)" = 2 ] && [ "$(j '{"status":"missing"}' rows,0,industry_name)" = "$(q "select name from public.industries where id = '$SAL'")" ] && [ -n "$(j '{"status":"missing"}' rows,0,identity,art)" ] && ok "missing rows carry the industry" || bad "missing industry"
# input checks (SEC-13)
[ "$(page '{"status":"replaced"}')" = INVALID_INPUT ] && [ "$(page '{"status":"anything"}')" = INVALID_INPUT ] && ok "an unknown status filter is refused" || bad "unknown status: $(page '{"status":"replaced"}')"
[ "$(page '{"businessId":"not-a-uuid"}')" = INVALID_INPUT ] && ok "a malformed business id is refused, never widened to every business" || bad "bad business id"
[ "$(j '{"size":7}' size)" = 25 ] && [ "$(j '{"size":50}' size)" = 50 ] && [ "$(j '{"size":"100"}' size)" = 100 ] && ok "page size 25, 50 or 100" || bad "size"

# ---- decisions: input checks
[ "$(decide 1 "$A_REG" approve null "$ALL" pending_review)" = INVALID_INPUT ] && ok "an unknown decision is refused" || bad "unknown decision"
[ "$(decide 1 "$A_REG" verify null "$ALL" replaced)" = INVALID_INPUT ] && ok "an unknown expected status is refused" || bad "unknown expected"
[ "$(decide 1 "$A_REG" verify null null pending_review)" = CHECKS_INCOMPLETE ] && ok "verify without a checklist: CHECKS_INCOMPLETE" || bad "no checks"
[ "$(decide 1 "$A_REG" verify null '{"name_matches":true,"current":true}' pending_review)" = CHECKS_INCOMPLETE ] && ok "verify with a check missing: CHECKS_INCOMPLETE" || bad "missing check"
[ "$(decide 1 "$A_REG" verify null '{"name_matches":true,"current":false,"readable":true}' pending_review)" = CHECKS_INCOMPLETE ] && ok "verify with a check false: CHECKS_INCOMPLETE" || bad "false check"
[ "$(decide 1 "$A_REG" verify null '{"name_matches":"true","current":true,"readable":true}' pending_review)" = CHECKS_INCOMPLETE ] && ok "a check given as text isn't true" || bad "text check"
[ "$(decide 1 "$A_REG" verify null '{"name_matches":true,"current":true,"readable":true,"looks_fine":true}' pending_review)" = INVALID_INPUT ] && ok "an unknown checklist key is refused" || bad "unknown key"
[ "$(decide 1 "$A_REG" reject null null pending_review)" = REASON_REQUIRED ] && ok "reject without a reason: REASON_REQUIRED" || bad "no reason"
[ "$(decide 1 "$A_REG" reject 'Too dark   ' null pending_review)" = REASON_REQUIRED ] && ok "a reason under 10 characters once trimmed: REASON_REQUIRED" || bad "short reason"
LONG=$(printf 'x%.0s' $(seq 1 501))
[ "$(decide 1 "$A_REG" reject "$LONG" null pending_review)" = REASON_REQUIRED ] && ok "a reason over 500 characters: REASON_REQUIRED" || bad "long reason"
[ "$(decide 1 "$A_REG" verify "$LONG" "$ALL" pending_review)" = INVALID_INPUT ] && ok "a note on verify over 500 characters is refused" || bad "long verify note"
[ "$(decide 1 c5ffffff-0000-0000-0000-000000000000 verify null "$ALL" pending_review)" = NOT_FOUND ] && ok "an unknown document: NOT_FOUND" || bad "not found"
[ "$(decide 1 "$B_OLD" verify null "$ALL" pending_review)" = REPLACED ] && ok "a replaced copy: REPLACED" || bad "replaced"
[ "$(decide 1 "$A_REG" verify null "$ALL" rejected)" = STALE ] && ok "an expected status that isn't the document's: STALE" || bad "stale"
[ "$(q "select count(*) from public.audit_logs where entity_id = '$A_REG'")" = 0 ] && [ "$(q "select status from public.business_verification_documents where id = '$A_REG'")" = pending_review ] && ok "refused decisions change and record nothing" || bad "a refusal wrote"

# ---- verify, then a second reviewer who saw the old status
OUT=$(decide 1 "$A_REG" verify null "$ALL" pending_review)
[ "$(echo "$OUT" | jq -r '.status + "/" + .before + "/" + .id')" = "verified/pending_review/$A_REG" ] && ok "verify answers the new status and the one before" || bad "verify answer: $OUT"
ROW=$(q "select status || '|' || review_checks::text || '|' || reviewed_by || '|' || (reviewed_at > now() - interval '1 minute') || '|' || coalesce(review_note, '-') from public.business_verification_documents where id = '$A_REG'")
[ "$ROW" = "verified|{\"current\": true, \"readable\": true, \"name_matches\": true}|${U}1|true|-" ] && ok "verify stores the checklist, the reviewer and the time" || bad "verify row: $ROW"
AUD=$(q "select action || '|' || business_id || '|' || user_id || '|' || entity_type || '|' || (old_data->>'status') || '|' || (new_data->>'status') || '|' || (new_data->'checks')::text from public.audit_logs where entity_id = '$A_REG'")
[ "$AUD" = "business.document_verified|$BA|${U}1|verification_document|pending_review|verified|{\"current\": true, \"readable\": true, \"name_matches\": true}" ] && ok "one audit row: who, which business, before and after, the checklist" || bad "audit: $AUD"
[ "$(q "select count(*) from public.audit_logs where entity_id = '$A_REG' and (old_data::text || new_data::text) like '%/documents/%'")" = 0 ] && ok "the audit row holds no file path" || bad "audit leaks a path"
[ "$(decide 5 "$A_REG" reject 'The address does not match' null pending_review)" = STALE ] && ok "a second reviewer who saw 'waiting' can't overwrite: STALE" || bad "second reviewer"
[ "$(decide 1 "$A_REG" verify null "$ALL" verified)" = NO_CHANGE ] && ok "verifying a verified document again: NO_CHANGE" || bad "no change"
[ "$(q "select status from public.business_verification_documents where id = '$A_REG'")/$(q "select count(*) from public.audit_logs where entity_id = '$A_REG'")" = verified/1 ] && ok "the first decision stands, recorded once" || bad "first decision"

# Overlapping sessions, lock-synchronized, never by sleeps (CodeAnt on #750): hold_begin runs a statement in its own
# session (run-unique application_name, fed through a fifo) and returns once that session holds what it took (idle in its
# open transaction); until_waits returns once the named session waits on a lock (pg_locks after
# pg_stat_clear_snapshot()); hold_end commits it. Every job is waited for by its own pid: a bare wait would also wait
# for the claim session (tests/lib/name_claim.sh).
seen() { q "select pg_stat_clear_snapshot(); $1" | tail -1; }
hold_begin() {
  HAPP="zad_hold_$$_$RANDOM"; HDIR=$(mktemp -d); mkfifo "$HDIR/in"
  PGAPPNAME=$HAPP "${P[@]}" < "$HDIR/in" > /dev/null 2>&1 & HPID=$!
  exec {HIN}> "$HDIR/in"; ( printf 'begin;\n%s;\n' "$1" >&"$HIN" ) 2> /dev/null
  local i; for i in $(seq 1 600); do [ "$(seen "select count(*) from pg_stat_activity where application_name = '$HAPP' and state = 'idle in transaction'")" = 1 ] && return 0; sleep 0.05; done
  return 1; }
hold_end() { ( printf 'commit;\n\\q\n' >&"$HIN" ) 2> /dev/null; exec {HIN}>&-; wait "$HPID"; rm -rf "$HDIR"; HPID=""; HDIR=""; }
# a run that stops between hold_begin and hold_end still ends the holding session and removes its fifo (CodeAnt on #750)
HPID=""; HDIR=""
zclaim_on_exit() { [ -z "$HPID" ] || kill "$HPID" 2> /dev/null; [ -z "$HDIR" ] || rm -rf "$HDIR"; }
until_waits() { local i; for i in $(seq 1 600); do
  [ "$(seen "select count(*) from pg_locks l join pg_stat_activity a using (pid) where a.application_name = '$1' and not l.granted")" -ge 1 ] && return 0
  kill -0 "$2" 2> /dev/null || return 1; sleep 0.05; done; return 1; }

# ---- two reviewers at the same moment: the second waits for the first and is refused
hold_begin "select set_config('request.jwt.claims', json_build_object('sub','${U}1','role','authenticated','aal','aal2')::text, true); set local role authenticated;
  select public.zella_admin_document_decide('$B_TAX', 'verify', null, '$ALL'::jsonb, 'pending_review')" || bad "the first reviewer's decision never held its row"
RAPP="zad_second_$$_$RANDOM"; ROUT=$(mktemp)
( export PGAPPNAME=$RAPP; decide 5 "$B_TAX" reject 'Not the right document' null pending_review > "$ROUT" ) & RPID=$!
until_waits "$RAPP" "$RPID"; w=$?; hold_end; wait "$RPID"; RACE=$(cat "$ROUT"); rm -f "$ROUT"
[ $w = 0 ] && [ "$RACE" = STALE ] && [ "$(q "select status from public.business_verification_documents where id = '$B_TAX'")" = verified ] && ok "concurrent decisions: the first wins, the second is STALE" || bad "race: $RACE / $(q "select status from public.business_verification_documents where id = '$B_TAX'")"

# ---- reject: the reason is stored, the owner's identity step counts it (the existing trigger)
q "insert into public.owner_onboarding (business_id, current_step) values ('$BA', 'identity')" > /dev/null
OUT=$(decide 1 "$A_ID" reject '  The name on the ID does not match  ' '{"name_matches":false,"readable":true}' pending_review)
[ "$(echo "$OUT" | jq -r '.status + "/" + .review_note')" = "rejected/The name on the ID does not match" ] && ok "reject answers the trimmed reason" || bad "reject answer: $OUT"
ROW=$(q "select status || '|' || review_note || '|' || review_checks::text from public.business_verification_documents where id = '$A_ID'")
[ "$ROW" = 'rejected|The name on the ID does not match|{"readable": true, "name_matches": false}' ] && ok "reject stores the reason and the checks given" || bad "reject row: $ROW"
[ "$(q "select action || '|' || (new_data->>'reason') from public.audit_logs where entity_id = '$A_ID'")" = "business.document_rejected|The name on the ID does not match" ] && ok "reject is audited with its reason" || bad "reject audit"
[ "$(q "select identity_attempts from public.owner_onboarding where business_id = '$BA'")" = 1 ] && ok "the existing rejection trigger still counts a failed identity check" || bad "trigger: $(q "select identity_attempts from public.owner_onboarding where business_id = '$BA'")"
# overturning: a rejected document verified later, against 'rejected'
OUT=$(decide 5 "$B_ID" verify null "$ALL" rejected)
[ "$(echo "$OUT" | jq -r '.status + "/" + .before')" = verified/rejected ] && [ "$(q "select reviewed_by from public.business_verification_documents where id = '$B_ID'")" = "${U}5" ] && ok "a rejected document can be verified later, by the reviewer who saw 'rejected'" || bad "overturn: $OUT"
[ "$(q "select coalesce(review_note, '-') from public.business_verification_documents where id = '$B_ID'")" = "-" ] && ok "verifying clears the earlier rejection reason" || bad "old note kept"
[ "$(q "select old_data->>'review_note' from public.audit_logs where entity_id = '$B_ID'")" = "The photo is too dark to read" ] && ok "the audit row keeps the reason it replaced" || bad "old reason in audit"
[ "$(j '{}' totals,pending_review)/$(j '{}' totals,verified)/$(j '{}' totals,rejected)/$(j '{}' totals,missing)" = "0/4/1/2" ] && ok "totals follow the decisions" || bad "totals after: $(j '{}' totals)"

# ---- more than 200 (and 1,000) rows: exact totals and paging
q "insert into public.businesses (name, industry_id, onboarding_status, created_at) select 'Many ' || lpad(g::text, 4, '0'), '$DEN', 'owner_setup', now() - interval '30 days' from generate_series(1, 1100) g" > /dev/null
q "insert into public.business_verification_documents (business_id, kind, file_path, file_name, mime_type, size_bytes, created_at)
   select b.id, 'business_registration', b.id || '/documents/reg.pdf', 'many-' || substr(b.name, 6) || '.pdf', 'application/pdf', 100, now() - interval '20 days' + substr(b.name, 6)::int * interval '1 minute'
     from public.businesses b where b.name like 'Many %'" > /dev/null
[ "$(j '{}' totals,pending_review)" = 1100 ] && [ "$(j '{}' total)" = 1100 ] && ok "1,100 waiting counted exactly (no 200 or 1,000 cap)" || bad "big total: $(j '{}' totals,pending_review)"
[ "$(j '{"status":"missing"}' totals,missing)" = 1102 ] && ok "1,102 businesses missing a document counted exactly" || bad "big missing: $(j '{}' totals,missing)"
N=$(as 1 "select jsonb_array_length(public.zella_admin_documents_page('{\"size\":100,\"page\":10}'::jsonb)->'rows')")
[ "$N" = 100 ] && [ "$(j '{"size":100,"page":10}' rows,0,file_name)" = many-1001.pdf ] && ok "page 11 of 100: rows 1,001 to 1,100, oldest first" || bad "paging: $N $(j '{"size":100,"page":10}' rows,0,file_name)"
[ "$(j '{"size":100,"page":999}' page)" = 10 ] && ok "a page past the end is the last page" || bad "page clamp: $(j '{"size":100,"page":999}' page)"
[ "$(j '{"size":25,"page":1}' rows,0,file_name)" = many-0026.pdf ] && ok "pages don't overlap or skip" || bad "page 2: $(j '{"size":25,"page":1}' rows,0,file_name)"

# ---- a decision whose audit write fails is undone with it, so the same request can simply be sent again (PR #167)
R_DOC=$(doc "$BD" owner_identity d-id.pdf 100 pending_review 1)
q "update public.business_verification_documents set review_checks = '{\"readable\":false}' where id = '$R_DOC'" > /dev/null
q "create function public.zt_audit_fails() returns trigger language plpgsql as \$\$ begin raise exception 'zt audit down'; end \$\$;
   create trigger zt_audit_fails before insert on public.audit_logs for each row when (new.entity_id::text = '$R_DOC') execute function public.zt_audit_fails()" > /dev/null
FIRST=$(decide 1 "$R_DOC" verify null "$ALL" pending_review)
ROW=$(q "select status || '|' || coalesce(reviewed_by::text, '-') || '|' || review_checks::text from public.business_verification_documents where id = '$R_DOC'")
[ "$ROW" = 'pending_review|-|{"readable": false}' ] && [ "$(q "select count(*) from public.audit_logs where entity_id = '$R_DOC'")" = 0 ] \
  && ok "an audit write that fails undoes the decision: status, reviewer and checklist unchanged ($FIRST)" || bad "half written decision: $ROW / $FIRST"
q "drop trigger zt_audit_fails on public.audit_logs; drop function public.zt_audit_fails()" > /dev/null
AGAIN=$(decide 1 "$R_DOC" verify null "$ALL" pending_review)
ROW=$(q "select status || '|' || reviewed_by::text || '|' || review_checks::text from public.business_verification_documents where id = '$R_DOC'")
[ "$(echo "$AGAIN" | jq -r .status 2>/dev/null)" = verified ] && [ "$ROW" = "verified|${U}1|$(q "select '$ALL'::jsonb::text")" ] \
  && [ "$(q "select count(*) from public.audit_logs where entity_id = '$R_DOC' and action = 'business.document_verified'")" = 1 ] \
  && ok "the same request sent again decides once, with its checklist and one audit row" || bad "retry: $AGAIN / $ROW"
OUT=$(decide 1 "$R_DOC" reject 'The photo is too dark to read' null verified)
[ "$(q "select coalesce(review_checks::text, 'null') from public.business_verification_documents where id = '$R_DOC'")" = null ] \
  && ok "every decision replaces the checklist: a reject with none clears the earlier one" || bad "stale checklist kept: $OUT"

# ---- drift
q "create or replace function public.zella_admin_documents_page(p jsonb default '{}'::jsonb) returns jsonb language sql as \$\$ select '{}'::jsonb \$\$" > /dev/null
[ "$("${P[@]}" -f "$F" 2>&1 | grep -c VERSION_MISMATCH)" -ge 1 ] && ok "apply refuses a changed function (VERSION_MISMATCH)" || bad "apply drift"
[ "$("${P[@]}" -f "$RB" 2>&1 | grep -c ROLLBACK_DRIFT)" -ge 1 ] && [ "$(state)" = 2/1/1 ] && ok "rollback refuses a changed function (ROLLBACK_DRIFT) and changes nothing" || bad "rollback drift: $(state)"
# put the real one back, then a rollback with stored checklists keeps the column (DB-4: never deletes data)
q "drop function public.zella_admin_documents_page(jsonb)" > /dev/null; "${P[@]}" -f "$F" > /dev/null
"${P[@]}" -f "$RB" > /dev/null 2>&1; [ "$(state)" = 0/1/0 ] && [ "$(q "select count(*) from public.business_verification_documents where review_checks is not null")" = 4 ] \
  && ok "rollback with stored checklists keeps the column and its values, removes the rest" || bad "rollback keeps data: $(state)"
"${P[@]}" -f "$F" > /dev/null && [ "$(state)" = 2/1/1 ] && ok "applies over a kept column" || bad "apply over kept column"
# a checklist that commits while the rollback runs is never dropped with the column: the rollback locks the table before
# it looks (the index is dropped first here, so dropping it can't be what waits for the decision)
q "create table public.zt_kept_checks as select id, review_checks from public.business_verification_documents where review_checks is not null;
   update public.business_verification_documents set review_checks = null where review_checks is not null;
   drop index public.business_verification_documents_status_idx" > /dev/null
RACE=$(q "select id from public.zt_kept_checks order by id limit 1")
hold_begin "update public.business_verification_documents d set review_checks = k.review_checks from public.zt_kept_checks k
  where d.id = k.id and k.id = '$RACE'" || bad "the checklist save never held its row"
RAPP="zad_rb_$$_$RANDOM"
( PGAPPNAME=$RAPP "${P[@]}" -f "$RB" > /dev/null 2>&1 ) & RPID=$!
until_waits "$RAPP" "$RPID"; w=$?; hold_end; wait "$RPID"
[ $w = 0 ] && [ "$(col)" = 1 ] && [ "$(q "select count(*) from public.business_verification_documents where review_checks is not null")" = 1 ] \
  && ok "a checklist stored while the rollback runs is kept with its column" || bad "rollback race: column $(col), the checklist stored during the rollback was lost"
[ "$(col)" = 1 ] || q "alter table public.business_verification_documents add column review_checks jsonb" > /dev/null
q "update public.business_verification_documents d set review_checks = k.review_checks from public.zt_kept_checks k where d.id = k.id;
   drop table public.zt_kept_checks" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = 2/1/1 ] && ok "applies again after the race check" || bad "apply after race: $(state)"
echo "$fails failed"; ZCLAIM_STATUS=$fails; [ $fails -eq 0 ]
