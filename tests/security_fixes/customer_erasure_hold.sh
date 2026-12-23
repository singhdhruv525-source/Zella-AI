#!/usr/bin/env bash
# Run on the isolated database reconstructed from the checked-in production manifest.
set -euo pipefail
. "$(dirname "$0")/lib.sh"
. "$REPO/tests/lib/own_state.sh" zella_customer_erasure_hold zella_erase_customer_resolution_note   # applied (sql/MANIFEST): the state before it, then production now
DB=zsec_fix_customer_erasure_hold_$$
zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
trap '"${P[@]}" -d postgres -c "drop database if exists $DB" > /dev/null 2>&1' EXIT
M="$REPO/sql/zella_customer_erasure_hold.sql"
R="$REPO/sql/rollback/zella_customer_erasure_hold_rollback.sql"
# the state before sql/zella_erase_customer_resolution_note.sql, which was applied just before this file (sql/MANIFEST):
# the checks run on the version from before that note first, then on top of it (at the end)
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"}

expect() {
  if [[ "$1" != "$2" ]]; then echo "FAIL $3: expected $2, got $1" >&2; exit 1; fi
  echo "PASS $3"
}
fingerprint() {
  q "select md5(pg_get_functiondef(oid)), proacl from pg_proc where oid = 'public.zella_erase_customer(uuid,uuid)'::regprocedure"
}
migration_round_trip() {
  local before after out
  before=$(fingerprint)
  apply "$M"
  after=$(fingerprint)
  [[ "$after" != "$before" ]]
  apply "$M"
  expect "$(fingerprint)" "$after" "second apply preserves definition and grants"
  apply "$R"
  apply "$R"
  expect "$(fingerprint)" "$before" "rollback twice restores definition and grants"
  q "alter function public.zella_erase_customer(uuid,uuid) set statement_timeout = '2s'"
  if out=$(apply "$M"); then echo "FAIL apply accepted drift" >&2; exit 1; fi
  [[ "$out" == *VERSION_MISMATCH* ]]
  q "alter function public.zella_erase_customer(uuid,uuid) reset statement_timeout"
  apply "$M"
  q "alter function public.zella_erase_customer(uuid,uuid) set statement_timeout = '2s'"
  if out=$(apply "$R"); then echo "FAIL rollback accepted drift" >&2; exit 1; fi
  [[ "$out" == *ROLLBACK_DRIFT* ]]
  q "alter function public.zella_erase_customer(uuid,uuid) reset statement_timeout"
  expect "$(fingerprint)" "$after" "drift rejected and patched definition restored"
}

zown_now || migration_round_trip
OWNER=06000000-0000-0000-0000-000000000001
ADMIN=06000000-0000-0000-0000-000000000002
PLATFORM=06000000-0000-0000-0000-000000000003
BIZ=06000000-0000-0000-0000-000000000004
C=06000000-0000-0000-0000-000000000005
REQUEST=06000000-0000-0000-0000-000000000006
q "insert into auth.users (id, email, email_confirmed_at) values
     ('$OWNER', 'owner@hold.test', now()), ('$ADMIN', 'admin@hold.test', now()), ('$PLATFORM', 'platform@hold.test', now());
   update auth.users set invited_at = now() where id = '$PLATFORM';"
verified 'platform@hold.test'
q "insert into public.platform_admins (user_id, role) values ('$PLATFORM', 'zella_owner');
   insert into public.businesses (id, name) values ('$BIZ', 'Hold test');
   insert into public.business_members (business_id, user_id, role, status) values
     ('$BIZ', '$OWNER', 'owner', 'active'), ('$BIZ', '$ADMIN', 'admin', 'active');
   insert into public.customers (id, business_id, first_name, phone, email) values ('$C', '$BIZ', 'Pat', '+15125550144', 'pat@hold.test');
   insert into public.sms_messages (business_id, customer_id, direction, to_number, message_body) values ('$BIZ', '$C', 'outbound', '+15125550144', 'SMS');
   insert into public.email_messages (business_id, customer_id, direction, to_email, body_text) values ('$BIZ', '$C', 'outbound', 'pat@hold.test', 'Email');
   $(zown_now && echo 'set session_replication_role = replica;')   -- kept while recording was on: now nothing is stored while it is off
   insert into public.calls (business_id, customer_id, direction, status, external_call_id, recording_url, transcript)
     values ('$BIZ', '$C', 'inbound', 'completed', 'vapi-held-test', 'https://recording.test/call', 'Transcript');
   set session_replication_role = origin;
   insert into public.data_rights_requests (id, business_id, customer_id, kind) values ('$REQUEST', '$BIZ', '$C', 'erase');
   insert into public.sensitive_approvals (business_id, action, entity_id, requested_by, decided_by, decided_at, status)
     values ('$BIZ', 'erase_customer', '$C', '$ADMIN', '$OWNER', now(), 'approved');"

# Start placement in another transaction. Wait until it holds the advisory lock before calling erasure.
q "begin; select public.zella_legal_hold_place('$PLATFORM', '$BIZ', 'Test preservation'); select pg_sleep(3); commit" >/dev/null &
placer=$!
for _ in {1..100}; do
  locked=$(q "select not pg_try_advisory_xact_lock(hashtextextended('zella_legal_holds', 0))")
  [[ "$locked" == t ]] && break
  sleep 0.03
done
expect "$locked" t "hold placement acquired the shared lock"
expect "$(as_user "$ADMIN" aal2 "raise notice 'R=%', public.zella_erase_customer('$BIZ', '$C');")" \
  ERR:LEGAL_HOLD "direct erasure sees the hold committed by the concurrent transaction"
wait "$placer"
expect "$(as_user "$OWNER" aal2 "raise notice 'R=%', public.zella_fulfil_data_rights_request('$REQUEST');")" \
  ERR:LEGAL_HOLD "fulfilling an erase request respects the same hold"
expect "$(q "select c.first_name, s.message_body, e.body_text, v.transcript, v.recording_url, a.used_at is null, r.status
   from public.customers c
   join public.sms_messages s on s.customer_id = c.id
   join public.email_messages e on e.customer_id = c.id
   join public.calls v on v.customer_id = c.id
   join public.sensitive_approvals a on a.entity_id = c.id
   join public.data_rights_requests r on r.customer_id = c.id where c.id = '$C'")" \
  'Pat|SMS|Email|Transcript|https://recording.test/call|t|open' "held records, approval and request stay intact"
expect "$(q "select count(*) from public.provider_deletions where external_id = 'vapi-held-test'")" \
  0 "held call is not queued for provider deletion"
# Another business (TEN-7): a hold on this business never blocks another business's approved erasure.
OWNER2=06000000-0000-0000-0000-000000000007; BIZ2=06000000-0000-0000-0000-000000000008; C2=06000000-0000-0000-0000-000000000009
q "alter table public.customers alter column qualification drop not null"
q "insert into auth.users (id, email, email_confirmed_at) values ('$OWNER2', 'owner2@example.com', now());
   insert into public.businesses (id, name) values ('$BIZ2', 'No hold test');
   insert into public.business_members (business_id, user_id, role, status) values ('$BIZ2', '$OWNER2', 'owner', 'active');
   insert into public.customers (id, business_id, first_name) values ('$C2', '$BIZ2', 'Sam');
   insert into public.sensitive_approvals (business_id, action, entity_id, requested_by, decided_by, decided_at, status)
     values ('$BIZ2', 'erase_customer', '$C2', '$OWNER2', '$OWNER2', now(), 'approved');"
expect "$(as_user "$OWNER2" aal2 "raise notice 'R=%', public.zella_erase_customer('$BIZ2', '$C2');")" erased "another business's erasure is not blocked by this business's hold"
expect "$(as_user "$OWNER2" aal2 "raise notice 'R=%', public.zella_erase_customer('$BIZ', '$C');")" ERR:NOT_ALLOWED "another business's owner can't erase this business's customer"
q "select public.zella_legal_hold_release('$PLATFORM', id, 'Test release') from public.legal_holds where business_id = '$BIZ'" >/dev/null
# Match the existing privacy_retention.sh fixture for the success case:
# the manifest copy has NOT NULL on qualification, which the original erasure clears.
q "alter table public.customers alter column qualification drop not null"
expect "$(as_user "$OWNER" aal2 "raise notice 'R=%', public.zella_fulfil_data_rights_request('$REQUEST');")" \
  '{}' "platform release permits normal approved erasure"
expect "$(q "select first_name, (select status from public.data_rights_requests where id = '$REQUEST'),
    (select reason from public.provider_deletions where external_id = 'vapi-held-test'),
    (select used_at is not null from public.sensitive_approvals where entity_id = '$C')
    from public.customers where id = '$C'")" \
  'Deleted|done|customer_erasure|t' "normal erasure consumes approval and queues the provider copy"

if ! zown_now; then
# On top of sql/zella_erase_customer_resolution_note.sql (PR #215, applied first), once that file is in the repo.
if [ -f "$REPO/sql/zella_erase_customer_resolution_note.sql" ]; then
  apply "$R"
  expect "$(q "select md5(pg_get_functiondef('public.zella_erase_customer(uuid,uuid)'::regprocedure))")" cb3dea72734a983fefb44551d09f95fe "rollback gives production's version back"
  apply "$REPO/sql/zella_erase_customer_resolution_note.sql"
  migration_round_trip
  expect "$(q "select md5(pg_get_functiondef('public.zella_erase_customer(uuid,uuid)'::regprocedure))")" 7c5d2561f8db45f9f7adcee5d1d054c6 "the hold on top of the resolution note version"
  apply "$R"
  apply "$REPO/sql/rollback/zella_erase_customer_resolution_note_rollback.sql"
fi

# Also verify install and rollback on the known erasure version before provider queueing was added.
apply "$R"
apply "$REPO/tests/security_fixes/prod_erase_customer.sql"
zown_now || migration_round_trip
fi
echo "ALL PASSED"
