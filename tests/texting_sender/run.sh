#!/usr/bin/env bash
# Owner decisions D1 and D8 (docs/admin/TEXTING_SENDER.md) on an ISOLATED copy of production's database
# (tests/lib/build_live.sh). Never production. Test data and fake numbers only; nothing is sent anywhere.
# Files, in order: sql/zella_texting_registration.sql, zella_texting_sender.sql, zella_texting_range_guard.sql,
# zella_texting_inbound.sql (with sql/zella_shared_number_stop.sql, whose rule it calls, applied before them), on top of the messaging safety order (sql/zella_live_switches.sql, then
# sql/zella_contact_window.sql, with what each needs first; docs/admin/DEPLOY_ORDER.md). Checks:
#   order: the sender file refuses on production's zella_prepare_sms (VERSION_MISMATCH naming the files to apply first);
#   before: every customer text gets the shared platform number as its sender (the gap);
#   each file applies, and applies again;
#   registration: admin read (a page, the reason a business can't text), audited admin update with a reason, a
#     rejection needs its reason, a read-only admin can read but not record, a business owner can't use either but reads
#     its own business's row only (row security);
#   sender: a business texts only from its own oldest active number with an approved registration; no own number or
#     no approved registration = refused with that reason, never the shared number; the dispatch boundary refuses a
#     live text from any other number and finishes its claimed task as skipped with the reason; a duplicate is still
#     never sent twice; dry runs log as before; staff alerts unchanged;
#   range guard: 20 live texts to one range in the window go, the 21st is held (its task back to pending with the reason,
#     its attempt given back) with one hold and an urgent alert; other ranges and dry runs go on; an admin read shows
#     what waits; lifting needs comms.manage and a reason, is audited, resolves the alert; then texts go again;
#   inbound: a STOP to a business's own number opts out of that business only; a STOP to the shared number opts out of
#     every business that really texted that person in 90 days (not dry runs, not older, not team alerts) with an
#     alert and no full number in it; an unmatched STOP raises an urgent alert; START to the shared number opts nobody
#     in; a number nobody owns is quarantined; bad input refused;
#   grants: server functions are server only; admin functions need a signed-in admin; new tables have row security;
#   rollbacks: refuse out of order and on drift, run twice, restore the functions exactly as before the four files
#     (contact window's zella_prepare_sms, production's zella_log_outbound_sms), keep recorded rows; everything applies
#     again after them; apply refuses drift (VERSION_MISMATCH).
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# the database: a run-unique name by default (it used to be zella_fixb, a name other work uses). One that already exists
# is refused, never rebuilt (build_live.sh drops its target first); each build takes the name with create database and
# records its OID, and only that very database is dropped, at each rebuild and on exit (the MADE/dropmade pattern of
# tests/security/run.sh; as CodeAnt found on #732)
DB=${DB:-ztsrun_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
PD=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d postgres)
dboid() { "${PD[@]}" -c "select oid from pg_database where datname = '$DB'"; }
MADE=""
dropmade() { local o rec=$MADE; [[ "$rec" =~ ^[0-9]+$ ]] || { MADE=""; return 0; }
  o=$(dboid) || { echo "FAIL cleanup: $DB could not be checked; drop it by this exact name if it is this run's"; return 1; }
  [ "$o" = "$rec" ] || { MADE=""; return 0; }   # gone, or another database of that name since: never dropped
  "${PD[@]}" -c "drop database if exists \"$DB\" with (force)" > /dev/null 2>&1 && [ -z "$(dboid)" ] \
    || { echo "FAIL cleanup: $DB could not be dropped; drop it by this exact name"; return 1; }
  MADE=""; }   # the record goes only once the database is gone, so a failed drop is tried again
trap 'rc=$?; dropmade || rc=1; exit $rc' EXIT
[ -z "$(dboid)" ] || { echo "REFUSED: $DB already exists; this suite uses only a database it creates: set DB to a new name" >&2; exit 1; }
# Since the 9 Dec 2026 deploy production has the messaging safety order under the sender file (texting registration,
# live switches, contact window, the shared number STOP rule, card 08's dispatch destination; sql/MANIFEST), so the
# base is production as it is. "production" (the order check) is production just before sql/zella_live_switches.sql,
# whose zella_prepare_sms the sender file was never written for.
build() {
  dropmade || exit 1
  [ -z "$(dboid)" ] && "${PD[@]}" -c "create database \"$DB\"" > /dev/null 2>&1 \
    || { echo "REFUSED: $DB already exists (or could not be made); this suite uses only a database it creates" >&2; exit 1; }
  MADE=$(dboid)
  if [ "${1:-}" = production ]; then "$REPO/tests/lib/build_live.sh" "$DB" --until zella_live_switches; else "$REPO/tests/lib/build_live.sh" "$DB" --until zella_texting_sender; fi   # applied 12 Dec (sql/MANIFEST): the state just before it
  local rc=$?
  MADE=$(dboid) || { echo "FAIL $DB: its OID could not be read; drop it by this exact name"; exit 1; }
  [ $rc = 0 ] || exit 1
}
build production
out=$("${P[@]}" -f "$REPO/sql/zella_texting_sender.sql" 2>&1)
[[ "$out" == *"VERSION_MISMATCH"*"apply sql/zella_live_switches.sql, then sql/zella_contact_window.sql first"* ]] && [ -z "$("${P[@]}" -c "select to_regprocedure('public.zella_text_sender(uuid)')")" ] \
  && echo "PASS order: the sender file refuses on production's zella_prepare_sms, naming the files to apply first; nothing changed" || { echo "FAIL order: [$out]"; exit 1; }
build
q() { "${P[@]}" -c "$1"; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
as() { printf '%s\n' "begin; set local role authenticated;" \
    "select set_config('request.jwt.claims', '{\"sub\": \"$1\", \"role\": \"authenticated\", \"aal\": \"aal2\"}', true) \\g /dev/null" \
    "$2;" "commit;" | "${P[@]}" 2>&1; }
F1="$REPO/sql/zella_texting_registration.sql"; F2="$REPO/sql/zella_texting_sender.sql"; F3="$REPO/sql/zella_texting_range_guard.sql"; F4="$REPO/sql/zella_texting_inbound.sql"
R1="$REPO/sql/rollback/zella_texting_registration_rollback.sql"; R2="$REPO/sql/rollback/zella_texting_sender_rollback.sql"
R3="$REPO/sql/rollback/zella_texting_range_guard_rollback.sql"; R4="$REPO/sql/rollback/zella_texting_inbound_rollback.sql"
rb() { "$REPO/sql/rollback/run.sh" "$1" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1; }
fp() { q "select md5(string_agg(p.oid::regprocedure::text || pg_get_functiondef(p.oid) || coalesce(array_to_string(p.proacl, ','), ''), '|' order by p.oid::regprocedure::text))
          from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('zella_prepare_sms', 'zella_log_outbound_sms', 'zella_claim_staff_sms', 'zella_handle_inbound_sms_keyword')"; }
# the functions the three pending files add (texting registration's two are production's since 9 Dec 2026, and stay)
newfns() { q "select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in (
          'zella_text_sender', 'zella_text_item_finish', 'zella_sms_range', 'zella_sms_range_check', 'zella_admin_sms_range_holds', 'zella_admin_lift_sms_range_hold', 'zella_receive_inbound_sms')"; }
before=$(fp)
staffmd5() { q "select md5(pg_get_functiondef('public.zella_claim_staff_sms(integer)'::regprocedure)) || md5(pg_get_functiondef('public.zella_handle_inbound_sms_keyword(uuid,text,text)'::regprocedure))"; }
staff_before=$(staffmd5)

# ---- test data (fake numbers +1555...) ----
OWN=f7000000-0000-0000-0000-000000000001; RO=f7000000-0000-0000-0000-000000000002; BO=f7000000-0000-0000-0000-000000000003; BO2=f7000000-0000-0000-0000-000000000004
A=f7100000-0000-0000-0000-00000000000a; B=f7100000-0000-0000-0000-00000000000b; C=f7100000-0000-0000-0000-00000000000c; D=f7100000-0000-0000-0000-00000000000d
SHARED=+15555550199
q "insert into auth.users (id, email, invited_at) values ('$OWN', 'owner@zella.test', now()), ('$RO', 'readonly@zella.test', now()), ('$BO', 'owner@a.test', now()), ('$BO2', 'owner@b.test', now());
   insert into public.platform_admins (user_id, role, is_active) values ('$OWN', 'zella_owner', true), ('$RO', 'read_only_admin', true);
   insert into public.platform_role_permissions (role, permission) values ('read_only_admin', 'businesses.view') on conflict do nothing;
   insert into public.businesses (id, name, timezone) values ('$A', 'A Test Salon', 'America/New_York'), ('$B', 'B Test Plumbing', 'America/New_York'),
     ('$C', 'C Test Dental', 'America/New_York'), ('$D', 'D Test Gym', 'America/New_York');
   insert into public.business_members (business_id, user_id, role, status) values ('$A', '$BO', 'owner', 'active'), ('$B', '$BO2', 'owner', 'active');
   insert into public.business_phone_numbers (business_id, e164, status, created_at) values ('$A', '+15555550101', 'active', now() - interval '2 days'),
     ('$A', '+15555550103', 'active', now() - interval '1 day'), ('$B', '+15555550102', 'active', now()), ('$D', '+15555550104', 'active', now());
   insert into public.message_templates (key, channel, purpose, locale, body) values ('no_show_follow_up', 'sms', 'transactional', 'en-US', 'Hi {{first_name}}, {{business}} missed you. Reply STOP to opt out.');
   insert into public.platform_settings (key, value) values ('sms_from_number', '\"$SHARED\"') on conflict (key) do update set value = excluded.value" > /dev/null || { echo "setup failed"; exit 1; }
cust() { q "insert into public.customers (business_id, first_name, phone) values ('$1', 'Casey', '$2') returning id" | head -1; }
CA=$(cust "$A" '+15555550110'); CB=$(cust "$B" '+15555550111'); CC=$(cust "$C" '+15555550112')
prep() { q "select public.zella_prepare_sms('$1', '$2', 'no_show_follow_up', '{}'::jsonb, 'transactional') ->> '$3'"; }

# ---- before: the gap ----
[ "$(prep "$A" "$CA" from)" = "$SHARED" ] && [ "$(prep "$C" "$CC" from)" = "$SHARED" ] && ok "before: every business's customer texts get the shared platform number as sender (the gap)" || bad "before: $(prep "$A" "$CA" from)"

# ---- apply ----
for f in "$F1" "$F2" "$F3" "$F4"; do
  out=$("${P[@]}" -f "$f" 2>&1) || { bad "apply $(basename "$f"): $(echo "$out" | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
  out=$("${P[@]}" -f "$f" 2>&1) && ok "$(basename "$f") applies, and applies again" || bad "second apply $(basename "$f"): $(echo "$out" | grep -m1 ERROR)"
done
applied=$(fp)

# ---- registration ----
r=$(as $OWN "select public.zella_admin_texting_registrations(null, null, 10, 0)")
j() { q "select '$r'::jsonb $1"; }
[ "$(j "->> 'total'")" = 4 ] && [ "$(q "select string_agg((i ->> 'business_name') || ':' || (i ->> 'status') || ':' || coalesce(i ->> 'blocked_reason', '-'), ',') from jsonb_array_elements('$r'::jsonb -> 'items') i")" \
  = "A Test Salon:not_started:texting_registration_not_approved,B Test Plumbing:not_started:texting_registration_not_approved,C Test Dental:not_started:no_own_number,D Test Gym:not_started:texting_registration_not_approved" ] \
  && [ "$(j "-> 'items' -> 0 ->> 'own_number'")" = "+15555550101" ] && ok "admin read: every business not started, why it can't text, its oldest own number" || bad "read: $r"
r=$(as $OWN "select public.zella_admin_texting_registrations(null, null, 2, 2)"); [ "$(q "select jsonb_array_length('$r'::jsonb -> 'items')")" = 2 ] && [ "$(j "-> 'items' -> 0 ->> 'business_name'")" = "C Test Dental" ] && ok "admin read pages (limit, offset)" || bad "paging: $r"
r=$(as $RO "select public.zella_admin_texting_registrations('approved', null, 10, 0)"); [ "$(j "->> 'total'")" = 0 ] && ok "a read-only admin can read (businesses.view)" || bad "ro read: $r"
out=$(as $RO "select public.zella_admin_set_texting_registration('$A', 'approved', 'Carrier approved it')"); [[ "$out" == *NOT_ALLOWED* ]] && ok "a read-only admin can't record a step" || bad "ro set: $out"
for who in $BO; do
  out=$(as $who "select public.zella_admin_texting_registrations(null, null, 10, 0)"); o2=$(as $who "select public.zella_admin_set_texting_registration('$A', 'approved', 'I say so')")
  [[ "$out" == *NOT_ALLOWED* && "$o2" == *NOT_ALLOWED* ]] && ok "a business owner can't use the admin read or update" || bad "owner: $out $o2"
done
out=$(as $OWN "select public.zella_admin_set_texting_registration('$A', 'submitted', '')"); [[ "$out" == *REASON_REQUIRED* ]] || bad "no reason: $out"
out=$(as $OWN "select public.zella_admin_set_texting_registration('$B', 'rejected', 'Carrier said no')"); [[ "$out" == *REJECTION_REASON_REQUIRED* ]] || bad "no rejection reason: $out"
out=$(as $OWN "select public.zella_admin_set_texting_registration('$A', 'maybe', 'Carrier said no')"); [[ "$out" == *INVALID_STATUS* ]] && ok "a reason, a rejection reason and a known status are required" || bad "bad status: $out"
as $OWN "select public.zella_admin_set_texting_registration('$A', 'submitted', 'Sent to carrier', 'BRAND-TEST-1')" > /dev/null
as $OWN "select public.zella_admin_set_texting_registration('$A', 'approved', 'Carrier approved campaign')" > /dev/null
as $OWN "select public.zella_admin_set_texting_registration('$D', 'approved', 'Carrier approved campaign')" > /dev/null
as $OWN "select public.zella_admin_set_texting_registration('$B', 'rejected', 'Carrier said no', null, 'Brand name mismatch')" > /dev/null
[ "$(q "select status || ',' || provider_reference || ',' || (submitted_at is not null) || ',' || (approved_at is not null) from public.texting_registrations where business_id = '$A'")" = "approved,BRAND-TEST-1,true,true" ] \
  && [ "$(q "select status || ',' || rejection_reason || ',' || (rejected_at is not null) || ',' || (approved_at is null) from public.texting_registrations where business_id = '$B'")" = "rejected,Brand name mismatch,true,true" ] \
  && ok "steps are recorded with their dates, the reference and the rejection reason" || bad "rows: $(q "select * from public.texting_registrations")"
[ "$(q "select (submitted_at is null) || ',' || (approved_at is not null) from public.texting_registrations where business_id = '$D'")" = "true,true" ] \
  && [ "$(q "select (submitted_at is null) from public.texting_registrations where business_id = '$B'")" = t ] \
  && ok "an approval or rejection recorded without a submission records no submission date" || bad "submitted_at: $(q "select business_id, submitted_at from public.texting_registrations")"
[ "$(q "select count(*) from public.audit_logs where action = 'comms.texting_registration' and user_id = '$OWN' and new_data ->> 'reason' is not null")" = 4 ] \
  && [ "$(q "select old_data ->> 'status' || '>' || (new_data ->> 'status') from public.audit_logs where action = 'comms.texting_registration' and business_id = '$A' order by created_at desc limit 1")" = "submitted>approved" ] \
  && ok "every step is audited with before, after and the reason" || bad "audit"
out=$(as $BO "select string_agg(business_id::text, ',') from public.texting_registrations"); o2=$(as $BO2 "select string_agg(business_id::text, ',') from public.texting_registrations")
[ "$out" = "$A" ] && [ "$o2" = "$B" ] && ok "row security: each business owner reads only its own business's registration" || bad "rls: $out $o2"

# ---- sender ----
[ "$(prep "$A" "$CA" allowed)" = true ] && [ "$(prep "$A" "$CA" from)" = "+15555550101" ] && [ "$(prep "$A" "$CA" sender)" = business_number ] && ok "a registered business texts from its own oldest active number" || bad "A: $(q "select public.zella_prepare_sms('$A', '$CA', 'no_show_follow_up')")"
[ "$(prep "$B" "$CB" allowed)" = false ] && [ "$(prep "$B" "$CB" reason)" = texting_registration_not_approved ] && [ -z "$(prep "$B" "$CB" from)" ] && ok "own number but registration not approved: refused with that reason, no sender" || bad "B"
[ "$(prep "$C" "$CC" allowed)" = false ] && [ "$(prep "$C" "$CC" reason)" = no_own_number ] && ok "no own number: refused with that reason" || bad "C"
q "update public.business_phone_numbers set status = 'paused' where business_id = '$A' and e164 = '+15555550101'" > /dev/null
[ "$(prep "$A" "$CA" from)" = "+15555550103" ] && ok "only an active number is used (the next one)" || bad "paused: $(prep "$A" "$CA" from)"
q "update public.business_phone_numbers set status = 'paused' where business_id = '$A'" > /dev/null
[ "$(prep "$A" "$CA" reason)" = no_own_number ] && ok "all its numbers paused: no own number" || bad "all paused"
q "update public.business_phone_numbers set status = 'active' where business_id = '$A'" > /dev/null
[ "$(q "select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname = 'zella_prepare_sms' and pg_get_functiondef(oid) like '%sms_from_number%'")" = 0 ] && ok "the shared number is no longer read anywhere in prepare" || bad "prepare still reads sms_from_number"

task() { q "insert into public.followup_tasks (business_id, customer_id, kind, channel, due_at, status, attempts, max_attempts, claimed_at) values ('$1', '$2', 'no_show_follow_up', 'sms', now(), 'in_progress', 1, 3, now()) returning id" | head -1; }
# log a text for business $1 to $2 from $3, key $4, status $5, meta $6, to customer $7 (none when empty): a worker sends
# its item's customer, which the range guard's finish checks against the item (tenant hardening, review of #736)
# an outgoing text goes only to the customer it names or an active member (sql/zella_dispatch_destination.sql, applied 8 Dec
# 2026): cid gives business $1's customer with number $2, made when there is none, and logq sends to it when no customer is named
cid() { q "with f as (select id from public.customers where business_id = '$1' and public.zella_sms_destination(phone) = public.zella_sms_destination('$2') order by created_at limit 1),
  i as (insert into public.customers (business_id, first_name, phone) select '$1', 'Casey', '$2' where not exists (select 1 from f) returning id)
  select id from f union all select id from i" | head -1; }
# a customer text carries the exact stop line (sql/zella_sms_stop_line.sql, applied 7 Dec 2026: SMS_NEEDS_STOP without it)
logq() { local c; c="'${7:-$(cid "$1" "$2")}'"; q "select public.zella_log_outbound_sms('$1', $c, '$2', '$3', 'Hi. Reply STOP to opt out.', '$4', '$5', '$6'::jsonb)"; }
TB=$(task "$B" "$CB"); r=$(logq "$B" '+15555550111' "$SHARED" "task:$TB" queued "{\"task_id\": \"$TB\"}" "$CB")
[ "$(j "->> 'status'")" = blocked ] && [ "$(j "->> 'duplicate'")" = true ] && [ "$(j "->> 'reason'")" = texting_registration_not_approved ] \
  && [ "$(q "select status || ',' || outcome from public.followup_tasks where id = '$TB'")" = "skipped,texting_registration_not_approved" ] \
  && [ "$(q "select count(*) from public.sms_messages where business_id = '$B'")" = 0 ] && ok "dispatch boundary: an unregistered business's live text is not logged or sent; its task is skipped with the reason" || bad "boundary B: $r"
TA=$(task "$A" "$CA"); r=$(logq "$A" '+15555550110' "$SHARED" "task:$TA" queued "{\"task_id\": \"$TA\"}" "$CA")
[ "$(j "->> 'reason'")" = sender_not_business_number ] && [ "$(q "select status from public.followup_tasks where id = '$TA'")" = skipped ] && ok "dispatch boundary: a live text from the shared number is refused even for a registered business" || bad "boundary A shared: $r"
TA=$(task "$A" "$CA"); r=$(logq "$A" '+15555550110' '+15555550101' "task:$TA" queued "{\"task_id\": \"$TA\"}")
[ "$(j "->> 'status'")" = queued ] && [ "$(j "->> 'duplicate'")" = false ] && [ "$(q "select from_number from public.sms_messages where id = '$(j "->> 'id'")'")" = "+15555550101" ] && ok "a live text from the business's own number is logged to go" || bad "A ok: $r"
r=$(logq "$A" '+15555550110' '+15555550101' "task:$TA" queued "{\"task_id\": \"$TA\"}"); [ "$(j "->> 'duplicate'")" = true ] && [ "$(j "->> 'status'")" = queued ] && ok "the same text again is a duplicate, never a second send" || bad "dup: $r"
TB2=$(task "$B" "$CB"); r=$(logq "$C" '+15555550112' '+15555550101' "task:x-$TB2" queued "{\"task_id\": \"$TB2\"}")
[ "$(j "->> 'reason'")" = no_own_number ] && [ "$(q "select status from public.followup_tasks where id = '$TB2'")" = in_progress ] && ok "cross-business: a refusal for one business never finishes another business's task named in its meta" || bad "cross: $r"
q "update public.followup_tasks set status = 'done' where id = '$TB2'" > /dev/null
r=$(logq "$C" '+15555550112' '' "dry:test-c-1" dry_run '{}'); [ "$(j "->> 'status'")" = dry_run ] && ok "dry runs are logged as before" || bad "dry: $r"
q "insert into public.sms_messages (business_id, customer_id, direction, status, from_number, to_number, message_body, metadata) values ('$A', '$CA', 'outbound', 'failed', '+15555550103', '+15555550110', 'Hi. Reply STOP to opt out.', '{\"dedupe_key\": \"requeue:test-1\"}')" > /dev/null
r=$(logq "$A" '+15555550110' '+15555550101' "requeue:test-1" queued '{}')
[ "$(j "->> 'status'")" = queued ] && [ "$(j "->> 'duplicate'")" = false ] && [ "$(q "select status || ',' || from_number from public.sms_messages where business_id = '$A' and metadata ->> 'dedupe_key' = 'requeue:test-1'")" = "queued,+15555550101" ] \
  && ok "a failed text sent again is requeued with the sender it now goes from" || bad "requeue: $r $(q "select status, from_number from public.sms_messages where metadata ->> 'dedupe_key' = 'requeue:test-1'")"
# waits until the session named $1 (pid $2 in the background) sleeps inside its transaction, that is after its writes;
# fails when it never gets there (no fixed sleep: CodeAnt on #769 and #776)
sleeping() { local _; for _ in $(seq 1 200); do
    [ "$(q "select count(*) from pg_stat_activity where application_name = '$1' and wait_event = 'PgSleep'")" = 1 ] && return 0
    kill -0 "$2" 2> /dev/null || return 1; sleep 0.05
  done; return 1; }
# a failure and a withdrawn registration commit while a retry of the same text is on its way: the retry checks the sender again
q "update public.sms_messages set status = 'queued' where business_id = '$A' and metadata ->> 'dedupe_key' = 'requeue:test-1'" > /dev/null
RETRY_APP="zts_retry_$$_$RANDOM"
PGAPPNAME=$RETRY_APP "${P[@]}" -c "begin; update public.sms_messages set status = 'failed' where business_id = '$A' and metadata ->> 'dedupe_key' = 'requeue:test-1';
  update public.texting_registrations set status = 'rejected', rejected_at = now(), rejection_reason = 'test' where business_id = '$A'; select pg_sleep(1.5); commit;" > /dev/null 2>&1 & RETRY_PID=$!
sleeping "$RETRY_APP" "$RETRY_PID" || bad "retry race: the failing transaction never reached its writes"
r=$(q "select public.zella_log_outbound_sms('$A', '$CA', '+15555550110', '+15555550101', 'Hi. Reply STOP to opt out.', 'requeue:test-1', 'queued', '{}'::jsonb)" | tail -1); wait "$RETRY_PID"
[ "$(j "->> 'status'")" = blocked ] && [ "$(j "->> 'reason'")" = texting_registration_not_approved ] && [ "$(q "select status from public.sms_messages where business_id = '$A' and metadata ->> 'dedupe_key' = 'requeue:test-1'")" = failed ] \
  && ok "a retry that meets a failure committed meanwhile checks the sender again before requeueing" || bad "retry race: $r"
q "update public.texting_registrations set status = 'approved', approved_at = now(), rejected_at = null, rejection_reason = null where business_id = '$A'" > /dev/null
[ "$(staffmd5)" = "$staff_before" ] && [ "$(q "select pg_get_functiondef('public.zella_claim_staff_sms(integer)'::regprocedure) like '%sms_from_number%'")" = t ] && ok "texts to a business's own team (staff alerts) still use the platform number; per-business STOP handling unchanged" || bad "staff"

# ---- range guard ----
q "update public.followup_tasks set status = 'done' where status = 'in_progress'" > /dev/null
for i in $(seq -w 1 20); do r=$(logq "$A" "+155577700$i" '+15555550101' "burst:test-$i" queued '{}'); [ "$(j "->> 'status'")" = queued ] || bad "burst text $i: $r"; done
CR=$(cust "$A" '+15557770099'); TR=$(task "$A" "$CR")
r=$(logq "$A" '+15557770099' '+15555550101' "task:$TR" queued "{\"task_id\": \"$TR\"}" "$CR")
[ "$(j "->> 'status'")" = held ] && [ "$(j "->> 'duplicate'")" = true ] && [ "$(j "->> 'reason'")" = texting_range_paused ] \
  && [ "$(q "select status || ',' || outcome || ',' || attempts || ',' || (due_at > now() + interval '14 minutes') from public.followup_tasks where id = '$TR'")" = "pending,held: texting_range_paused,0,true" ] \
  && ok "20 texts to one range go; the 21st is held: its task back to pending in 15 minutes, its attempt given back, the reason kept" || bad "21st: $r $(q "select status, outcome, attempts from public.followup_tasks where id = '$TR'")"
[ "$(q "select count(*) from public.sms_messages where to_number like '+1555777%'")" = 20 ] && [ "$(q "select count(*) || ',' || min(range_prefix) || ',' || min(texts_in_window) from public.sms_range_holds where status = 'held'")" = "1,+1555777,20" ] \
  && [ "$(q "select severity || ',' || status from public.platform_alerts where kind = 'sms_range_paused' and dedupe_key = '+1555777'")" = "urgent,open" ] && ok "one hold for the range, an urgent alert, nothing logged for the held text" || bad "hold: $(q "select * from public.sms_range_holds")"
r=$(logq "$A" '+15557770050' '+15555550101' "burst:test-22" queued '{}'); [ "$(j "->> 'status'")" = held ] && [ "$(q "select count(*) from public.sms_range_holds")" = 1 ] && ok "later texts to the range are held too, still one hold" || bad "22nd: $r"
r=$(logq "$A" '+15558880001' '+15555550101' "other:test-1" queued '{}'); [ "$(j "->> 'status'")" = queued ] && ok "another range is not affected" || bad "other range: $r"
r=$(logq "$A" '+15557770051' '' "dryburst:test-1" dry_run '{}'); [ "$(j "->> 'status'")" = dry_run ] && ok "dry runs are never held or counted" || bad "dry held: $r"
r=$(as $RO "select public.zella_admin_sms_range_holds('held', 10, 0)"); [ "$(j "-> 'items' -> 0 ->> 'range'")" = "+1555777" ] && [ "$(j "-> 'items' -> 0 ->> 'waiting'")" = 1 ] && ok "admin read: the held range and the 1 text waiting on it" || bad "holds read: $r"
HID=$(q "select id from public.sms_range_holds where status = 'held'")
out=$(as $RO "select public.zella_admin_lift_sms_range_hold('$HID', 'Looks fine')"); o2=$(as $BO "select public.zella_admin_lift_sms_range_hold('$HID', 'Looks fine')"); o3=$(as $OWN "select public.zella_admin_lift_sms_range_hold('$HID', ' ')")
[[ "$out" == *NOT_ALLOWED* && "$o2" == *NOT_ALLOWED* && "$o3" == *REASON_REQUIRED* ]] && ok "lifting needs comms.manage and a reason" || bad "lift refusals: $out $o2 $o3"
as $OWN "select public.zella_admin_lift_sms_range_hold('$HID', 'Checked: a real appointment rush')" > /dev/null
[ "$(q "select status || ',' || lifted_by || ',' || lift_reason from public.sms_range_holds where id = '$HID'")" = "lifted,$OWN,Checked: a real appointment rush" ] \
  && [ "$(q "select count(*) from public.audit_logs where action = 'comms.sms_range_lifted' and entity_id = '$HID'")" = 1 ] \
  && [ "$(q "select status from public.platform_alerts where kind = 'sms_range_paused' and dedupe_key = '+1555777'")" = resolved ] && ok "a person lifts it: recorded, audited, the alert resolved" || bad "lift"
out=$(as $OWN "select public.zella_admin_lift_sms_range_hold('$HID', 'again')"); [[ "$out" == *NOT_HELD* ]] && ok "a lifted hold can't be lifted again" || bad "relift: $out"
q "update public.followup_tasks set status = 'in_progress', due_at = now() where id = '$TR'" > /dev/null
r=$(logq "$A" '+15557770099' '+15555550101' "task:$TR" queued "{\"task_id\": \"$TR\"}" "$CR"); [ "$(j "->> 'status'")" = queued ] && ok "after the lift the held text goes (only texts after the lift count)" || bad "after lift: $r"
out=$(as $OWN "select public.zella_sms_range_check('+15557770001')"); [[ "$out" == *"permission denied"* ]] && ok "the range check is server only" || bad "check grant: $out"
for i in $(seq -w 2 20); do r=$(logq "$A" "+155577701$i" '+15555550101' "postlift:test-$i" queued '{}'); [ "$(j "->> 'status'")" = queued ] || bad "post-lift text $i: $r"; done
r=$(logq "$A" '+15557770150' '+15555550101' "postlift:test-21" queued '{}')
[ "$(j "->> 'status'")" = held ] && [ "$(q "select count(*) from public.sms_range_holds where range_prefix = '+1555777' and status = 'held'")" = 1 ] \
  && ok "texts in the same minute as the lift count: the 21st after the lift is held again" || bad "post-lift burst: $r"
C4=$(cid "$A" '+15554440001'); C3=$(cid "$A" '+15553330001')
# one statement string is one transaction, so now() is the same for the old bucket and the dispatch
r=$(q "insert into public.sms_range_counters (range_prefix, bucket, texts) values ('+1555444', date_trunc('minute', now() - interval '10 minutes'), 20); select public.zella_log_outbound_sms('$A', '$C4', '+15554440001', '+15555550101', 'Hi. Reply STOP to opt out.', 'window:test-1', 'queued', '{}'::jsonb)" | tail -1); [ "$(j "->> 'status'")" = held ] && ok "the oldest minute of the window counts in full" || bad "window floor: $r"
# the same new text from two workers at once is counted once, never a hold for a text that was not new
# the first worker logs the text and then sleeps in its open transaction; the second starts only once that sleep is
# seen (pg_stat_activity, by a run-unique application_name), so the first row is surely in (CodeAnt on #769: a fixed
# pg_sleep(0.5) did not prove it)
RACE_APP="zts_race_$$_$RANDOM"
PGAPPNAME=$RACE_APP "${P[@]}" -c "begin; select public.zella_log_outbound_sms('$A', '$C3', '+15553330001', '+15555550101', 'Hi. Reply STOP to opt out.', 'race:test-1', 'queued', '{}'::jsonb); select pg_sleep(3); commit;" > /dev/null 2>&1 & RACE_PID=$!
sleeping "$RACE_APP" "$RACE_PID" || bad "dedupe race: the first worker never reached its sleep, so the race was not tested"
r=$(q "select public.zella_log_outbound_sms('$A', '$C3', '+15553330001', '+15555550101', 'Hi. Reply STOP to opt out.', 'race:test-1', 'queued', '{}'::jsonb)" | tail -1); wait "$RACE_PID"
[ "$(j "->> 'duplicate'")" = true ] && [ "$(q "select coalesce(sum(texts), 0) from public.sms_range_counters where range_prefix = '+1555333'")" = 1 ] \
  && ok "two workers with the same new text: the second waits, is a duplicate and is not counted" || bad "dedupe race: $r $(q "select sum(texts) from public.sms_range_counters where range_prefix = '+1555333'")"

# ---- inbound ----
inb() { q "select public.zella_receive_inbound_sms('$1', '$2', '$3', 'test-msg')"; }
r=$(inb '+15555550101' '+15555550110' 'STOP'); [ "$(j "->> 'action'")" = opted_out ] && [ "$(j "->> 'business_id'")" = "$A" ] \
  && [ "$(q "select count(*) from public.contact_consents where phone_digits = '5555550110' and status = 'opted_out' and business_id = '$A'")" = 2 ] \
  && [ "$(q "select count(*) from public.contact_consents where phone_digits = '5555550110' and business_id <> '$A'")" = 0 ] && ok "a STOP to a business's own number opts out of that business only" || bad "own stop: $r"
PH='+15556660123'
# each text to its business's own customer with that number; the team alert to D's active member with that number
DM=d1000000-0000-0000-0000-0000000000d9
q "insert into auth.users (id, email, invited_at) values ('$DM', 'member@d.test', now());
   insert into public.profiles (id, phone) values ('$DM', '$PH') on conflict (id) do update set phone = excluded.phone;
   insert into public.business_members (business_id, user_id, role, status) values ('$D', '$DM', 'staff', 'active')" > /dev/null
SPA=$(cid "$A" "$PH"); SPB=$(cid "$B" "$PH"); SPC=$(cid "$C" "$PH"); SPD=$(cid "$D" "$PH")
q "insert into public.sms_messages (business_id, customer_id, direction, status, from_number, to_number, message_body, created_at) values
     ('$A', '$SPA', 'outbound', 'sent', '$SHARED', '$PH', 'x', now() - interval '10 days'), ('$B', '$SPB', 'outbound', 'delivered', '$SHARED', '$PH', 'x', now() - interval '89 days'),
     ('$C', '$SPC', 'outbound', 'dry_run', null, '$PH', 'x', now() - interval '1 day'), ('$D', '$SPD', 'outbound', 'sent', '$SHARED', '$PH', 'x', now() - interval '100 days');
   insert into public.sms_messages (business_id, direction, status, from_number, to_number, message_body, metadata) values ('$D', 'outbound', 'sent', '$SHARED', '$PH', 'x', '{\"staff_alert\": \"true\"}')" > /dev/null
r=$(inb "$SHARED" "$PH" 'Stop'); [ "$(j "->> 'businesses'")" = 2 ] \
  && [ "$(q "select string_agg(distinct business_id::text, ',' order by business_id::text) || ':' || count(*) from public.contact_consents where phone_digits = '5556660123' and status = 'opted_out'")" = "$A,$B:4" ] \
  && ok "a STOP to the shared number opts out of the 2 businesses that really texted that person in 90 days (not a dry run, an older text or a team alert)" || bad "shared stop: $r $(q "select business_id, purpose from public.contact_consents where phone_digits = '5556660123'")"
al=$(q "select severity || '|' || detail || '|' || meta::text from public.platform_alerts where kind = 'inbound_stop_shared_number' order by first_seen_at desc limit 1")
ids=$(q "select string_agg(x, ',' order by x) from platform_alerts a, jsonb_array_elements_text(a.meta -> 'business_ids') x where a.kind = 'inbound_stop_shared_number' and a.dedupe_key = 'stop:' || md5('$PH')")
[[ "$al" == warning* && "$al" == *"…0123"* && "$al" != *5556660123* ]] && [ "$ids" = "$(printf '%s\n' "$A" "$B" | sort | paste -sd,)" ] && ok "with an alert naming exactly the 2 businesses and only the last 4 digits" || bad "alert: $al ids=$ids"
r=$(inb "$SHARED" '+15556660999' 'STOP'); [ "$(j "->> 'businesses'")" = 0 ] && [ "$(q "select severity from public.platform_alerts where kind = 'inbound_stop_shared_number' and dedupe_key = 'stop:' || md5('+15556660999')")" = urgent ] && ok "a STOP no business can be tied to raises an urgent alert" || bad "unmatched: $r"
r=$(inb "$SHARED" '+445556660123' 'STOP'); [ "$(j "->> 'businesses'")" = 0 ] && [ "$(q "select count(*) from public.contact_consents where phone_digits = '5556660123'")" = 4 ] \
  && [ "$(q "select severity from public.platform_alerts where kind = 'inbound_stop_shared_number' and dedupe_key = 'stop:' || md5('+445556660123')")" = urgent ] \
  && ok "a STOP from another country's number with the same last 10 digits opts nobody out (only the full number matches)" || bad "other country: $r $(q "select business_id, purpose from public.contact_consents where phone_digits = '5556660123'")"
P4=$(cid "$B" '+15556660124')
q "insert into public.sms_messages (business_id, customer_id, direction, status, from_number, to_number, message_body, created_at) values ('$B', '$P4', 'outbound', 'sent', '$SHARED', '(555) 666-0124', 'x', now() - interval '5 days')" > /dev/null
r=$(inb "$SHARED" '+15556660124' 'STOP'); [ "$(j "->> 'businesses'")" = 1 ] && [ "$(q "select string_agg(distinct business_id::text, ',') from public.contact_consents where phone_digits = '5556660124' and status = 'opted_out'")" = "$B" ] \
  && ok "a text logged to the same number in another format still matches its STOP" || bad "format: $r"
r=$(inb "$SHARED" "$PH" 'START'); [ "$(j "->> 'action'")" = quarantined ] && [ "$(q "select count(*) from public.contact_consents where phone_digits = '5556660123' and status = 'opted_in'")" = 0 ] && ok "START to the shared number opts nobody back in; quarantined with an alert" || bad "start: $r"
r=$(inb '+15559990000' '+15555550110' 'STOP'); [ "$(j "->> 'reason'")" = unknown_number ] && [ "$(q "select count(*) from public.platform_alerts where kind = 'inbound_text_unmapped'")" = 1 ] && ok "a text to a number nobody owns is quarantined with an alert" || bad "unmapped: $r"
out=$("${P[@]}" -c "select public.zella_receive_inbound_sms('abc', '+15555550110', 'STOP')" 2>&1); o2=$("${P[@]}" -c "select public.zella_receive_inbound_sms('+15555550101', '+15555550110', ' ')" 2>&1)
[[ "$out" == *INVALID_INPUT* && "$o2" == *INVALID_INPUT* ]] && ok "bad input is refused" || bad "invalid: $out $o2"

# ---- grants and row security ----
pq=0; srv=$(q "select string_agg(p.proname, ',' order by p.proname) from pg_proc p where p.pronamespace = 'public'::regnamespace
          and p.proname in ('zella_text_sender', 'zella_prepare_sms', 'zella_log_outbound_sms', 'zella_sms_range', 'zella_sms_range_check', 'zella_receive_inbound_sms')
          and (has_function_privilege('authenticated', p.oid, 'execute') or has_function_privilege('anon', p.oid, 'execute') or not has_function_privilege('service_role', p.oid, 'execute'))") || pq=1
# zella_text_item_finish: only the log calls it; the range guard takes it from the service role too (owner ruling on #736)
fin=$(q "select has_function_privilege('authenticated', p, 'execute') or has_function_privilege('anon', p, 'execute') or has_function_privilege('service_role', p, 'execute')
          from (select 'public.zella_text_item_finish(uuid,jsonb,boolean,text)'::regprocedure p) x") || pq=1
[ "$fin" = f ] || srv="$srv zella_text_item_finish($fin)"
adm=$(q "select string_agg(p.proname, ',') from pg_proc p where p.pronamespace = 'public'::regnamespace and p.proname in ('zella_admin_texting_registrations', 'zella_admin_set_texting_registration', 'zella_admin_sms_range_holds', 'zella_admin_lift_sms_range_hold')
          and (has_function_privilege('anon', p.oid, 'execute') or not has_function_privilege('authenticated', p.oid, 'execute'))") || pq=1
rls=$(q "select string_agg(relname || ':' || relrowsecurity, ',' order by relname) from pg_class where oid in ('public.texting_registrations'::regclass, 'public.sms_range_counters'::regclass, 'public.sms_range_holds'::regclass)")
tg=$(q "select count(*) from information_schema.role_table_grants where table_schema = 'public' and table_name in ('sms_range_counters', 'sms_range_holds') and grantee in ('anon', 'authenticated')") || pq=1
[ "$pq" = 0 ] && [ -z "$srv" ] && [ -z "$adm" ] && [ "$rls" = "sms_range_counters:true,sms_range_holds:true,texting_registrations:true" ] && [ "$tg" = 0 ] && ok "server functions server only, admin functions for signed-in admins, row security on all three tables" || bad "grants: query failed=$pq srv=$srv adm=$adm rls=$rls tg=$tg"
# the two step sign in rule on the range guard's new tables, as on every other table with row security (TEN-2, SEC-17)
mfa=$(q "select string_agg(t, ',' order by t) from unnest(array['sms_range_counters', 'sms_range_holds']) t
  where exists (select 1 from pg_policies p where p.schemaname = 'public' and p.tablename = t and p.policyname = 'zella_mfa_required' and p.permissive = 'RESTRICTIVE')")
[ "$mfa" = "sms_range_counters,sms_range_holds" ] && ok "the range guard's new tables carry the two step sign in rule" || bad "two step sign in rule on: ${mfa:-none}"

# ---- rollbacks ----
out=$(rb "$R2"); [[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$(fp)" = "$applied" ] && ok "the sender rollback refuses while the range guard is applied (order)" || bad "order: $out"
out=$(rb "$R1"); [[ "$out" == *ROLLBACK_DRIFT* ]] && ok "the registration rollback refuses while the sender is applied" || bad "order 1: $out"
q "update public.zella_function_archive set migration = 'test_hidden' where migration = 'zella_texting_range_guard'" > /dev/null
out=$(rb "$R4"); out=$(rb "$R3"); [[ "$out" == *ROLLBACK_DRIFT* ]] && [ -n "$(q "select to_regprocedure('public.zella_sms_range_check(text)')")" ] \
  && ok "the range guard rollback refuses when its archived logger is missing, nothing dropped" || bad "range archive missing: $out"
q "update public.zella_function_archive set migration = 'zella_texting_range_guard' where migration = 'test_hidden'" > /dev/null
out=$(rb "$R3") || bad "rollback range guard: $out"
[ "$(q "select count(*) from public.platform_alerts where kind = 'sms_range_paused' and status <> 'resolved'")" = 0 ] \
  && [ "$(q "select count(*) from public.platform_alerts where kind = 'sms_range_paused' and resolution_note like 'Rolled back%'")" = 2 ] \
  && [ "$(q "select count(*) from public.sms_range_holds where status = 'held'")" = 2 ] && ok "the range rollback resolves the open pause alerts and records no lift" || bad "rollback alerts: $(q "select dedupe_key, status, resolution_note from public.platform_alerts where kind = 'sms_range_paused'")"
q "update public.zella_function_archive set migration = 'test_hidden' where migration = 'zella_texting_sender' and signature like '%zella_prepare_sms%'" > /dev/null
out=$(rb "$R2"); [[ "$out" == *ROLLBACK_DRIFT* ]] && [ -n "$(q "select to_regprocedure('public.zella_text_sender(uuid)')")" ] \
  && ok "the sender rollback refuses when an archived original is missing, nothing dropped" || bad "sender archive missing: $out"
q "update public.zella_function_archive set migration = 'zella_texting_sender' where migration = 'test_hidden'" > /dev/null
# texting registration (F1) is production's since the 9 Dec deploy: only the three pending files are rolled back
out=$(rb "$R2") || bad "rollback $(basename "$R2"): $out"
for f in "$R4" "$R3" "$R2"; do out=$(rb "$f") || bad "second rollback $(basename "$f"): $out"; done
[ "$(fp)" = "$before" ] && [ "$(newfns)" = 0 ] && [ -z "$(q "select to_regclass('public.sms_range_counters')")" ] && ok "rollbacks (twice, newest first) restore production's functions exactly and remove the new ones" || bad "rollback state: $(newfns)"
[ -n "$(q "select to_regclass('public.texting_registrations')")" ] && [ "$(q "select count(*) from public.texting_registrations")" = 3 ] && [ "$(q "select count(*) from public.sms_range_holds")" = 3 ] \
  && [ "$(q "select count(*) from public.contact_consents where phone_digits = '5556660123' and status = 'opted_out'")" = 4 ] && ok "recorded rows are kept: registrations, the hold history and every opt-out" || bad "kept rows"
[ "$(prep "$C" "$CC" from)" = "$SHARED" ] && ok "after the rollback the previous behavior is back (shared sender)" || bad "old behavior"
for f in "$F1" "$F2" "$F3" "$F4"; do out=$("${P[@]}" -f "$f" 2>&1) || bad "re-apply $(basename "$f"): $(echo "$out" | grep -m1 ERROR)"; done
CA2=$(cust "$A" '+15555550113')
[ "$(fp)" = "$applied" ] && [ "$(newfns)" = 7 ] && [ "$(prep "$A" "$CA2" from)" = "+15555550101" ] && ok "everything applies again after the rollbacks, the kept rows in use" || bad "re-apply: $(newfns) $(prep "$A" "$CA2" reason)"
q "delete from public.sms_range_holds" > /dev/null
for f in "$R4" "$R3" "$R2"; do out=$(rb "$f") || bad "empty rollback $(basename "$f"): $out"; done
for f in "$R4" "$R3" "$R2"; do out=$(rb "$f") || bad "second empty rollback $(basename "$f"): $out"; done
[ -n "$(q "select to_regclass('public.texting_registrations')")" ] && [ -z "$(q "select to_regclass('public.sms_range_holds')")" ] && [ "$(fp)" = "$before" ] && ok "with no recorded rows the rollbacks remove the range guard tables too (texting registrations, production's, stays), and run again after" || bad "empty rollback"
for f in "$F1" "$F2" "$F3" "$F4"; do "${P[@]}" -f "$f" > /dev/null 2>&1 || bad "apply after empty rollback $(basename "$f")"; done

# ---- drift ----
q "create or replace function public.zella_receive_inbound_sms(p_to text, p_from text, p_body text, p_provider_message_id text default null) returns jsonb language sql as \$x\$ select '{}'::jsonb \$x\$" > /dev/null
out=$("${P[@]}" -f "$F4" 2>&1); o2=$(rb "$R4"); [[ "$out" == *VERSION_MISMATCH* && "$o2" == *ROLLBACK_DRIFT* ]] && ok "a changed inbound function stops the file and its rollback" || bad "drift 4: $out $o2"
q "create or replace function public.zella_sms_range(p_phone text) returns text language sql immutable as \$x\$ select null::text \$x\$" > /dev/null
out=$("${P[@]}" -f "$F3" 2>&1); o2=$(rb "$R3"); [[ "$out" == *VERSION_MISMATCH* && "$o2" == *ROLLBACK_DRIFT* ]] && ok "a changed range function stops the file and its rollback" || bad "drift 3: $out $o2"
out=$("${P[@]}" -f "$F2" 2>&1); [[ "$out" == *VERSION_MISMATCH* ]] && ok "the sender file refuses to run over the range guard's version (apply in order)" || bad "drift 2: $out"
q "create or replace function public.zella_admin_texting_registrations(p_status text default null, p_business uuid default null, p_limit integer default 50, p_offset integer default 0) returns jsonb language sql as \$x\$ select '{}'::jsonb \$x\$" > /dev/null
out=$("${P[@]}" -f "$F1" 2>&1); [[ "$out" == *VERSION_MISMATCH* ]] && ok "a changed registration read stops the file" || bad "drift 1: $out"
# contact window's prepare changed by someone else: the sender file refuses on a fresh copy
build
q "create or replace function public.zella_prepare_sms(p_business_id uuid, p_customer_id uuid, p_template_key text, p_vars jsonb default '{}'::jsonb, p_purpose text default 'transactional') returns jsonb language sql stable as \$x\$ select '{}'::jsonb \$x\$" > /dev/null || bad "prepare drift setup: the changed prepare is not in place"
out=$("${P[@]}" -f "$F2" 2>&1); [[ "$out" == *VERSION_MISMATCH*zella_prepare_sms* ]] && [ -z "$(q "select to_regprocedure('public.zella_text_sender(uuid)')")" ] && ok "a changed prepare (not contact window's version) stops the sender file, nothing changed" || bad "drift prepare: $out"

echo "$fails failed"; [ $fails -eq 0 ]
