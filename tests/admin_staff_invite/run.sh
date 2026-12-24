#!/usr/bin/env bash
# Staff invitations from the admin business page (#169 rebuild R8, docs/admin/PR169_REBUILD_PLAN.md item 7; owner
# decisions D-113, D-115, D-145; TEN-3, TEN-7, TEN-9, SEC-7, SEC-19, DB-8, DB-13, NN-3), sql/zella_admin_staff_invite.sql.
# Checks: before (no functions, no index); refuses repeatable read; stops on open duplicates; applies, twice; who may
# (businesses.manage only; support, read only, a business's own owner, signed in and signed out refused); input (role,
# reason, email); an owner is never invited here (D-115); the business app's limits (14 days, ALREADY_A_MEMBER,
# ALREADY_INVITED, the shared 20 an hour and 60 a day counters, the plan's seats); a closed business; one open staff
# invitation per business and email held by a unique index, for the business app's write too (DB-8); the invitation
# and its audit row (no email address) in one transaction; the finalizer (server only, the admin checked again, only
# an open invitation of the right account, never an owner invitation); rollback exact and twice, keeping every row;
# drift refused. D-173: never an admin from here (ADMIN_OWNER_ONLY).
# Isolated server only (tests/lib/aiphone_fixtures.sh); never production (QA-1). Nothing is emailed. Made up data only.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; DB=${DB:-zr8_staffinvite}
. "$REPO/tests/lib/own_state.sh" zella_admin_staff_invite   # applied: production just before this file, then production now
. "$REPO/tests/lib/aiphone_fixtures.sh"
F="$REPO/sql/zella_admin_staff_invite.sql"; RB="$REPO/sql/rollback/zella_admin_staff_invite_rollback.sql"
SIG_I='zella_admin_staff_invite(uuid,uuid,text,text,text,text)'; SIG_F='zella_admin_staff_invite_finalize(uuid,uuid,uuid,boolean)'
fns() { q "select count(*) from pg_proc where proname in ('zella_admin_staff_invite', 'zella_admin_staff_invite_finalize')"; }
idx() { q "select count(*) from pg_indexes where indexname = 'business_invitations_one_open_staff'"; }
md() { q "select md5(pg_get_functiondef('public.$1'::regprocedure))"; }
O=${U}a; OB=${U}e; NEWU=${U}f
q "insert into auth.users (id, email, invited_at) values ('$O','o@staffinvite.test',now()), ('$OB','ob@staffinvite.test',now()), ('$NEWU','new.person@staffinvite.test',now());
   insert into public.business_members (business_id, user_id, role, status) values ('$A','$O','owner','active'), ('$B','$OB','owner','active')" > /dev/null \
  || { bad "member fixtures"; finish; exit 1; }
REASON='The owner asked us on the phone'
invite() { # actor business email role [reason] [field]
  srv "select public.zella_admin_staff_invite('$1', '$2', '$3', 'Test Person', '$4', '${5:-$REASON}') ->> '${6:-status}'"; }
invs() { q "select count(*) from public.business_invitations where business_id = '${2:-$A}' and lower(email) = '$1'"; }
fin() { srv "select public.zella_admin_staff_invite_finalize('$1', '$2', '$3', false)"; }

if ! zown_now; then   # production now has the file: nothing is applied there
[ "$(fns)/$(idx)" = "0/0" ] && ok "before: an admin can't invite a staff member from the business page" || bad "before"
# D-150: a hard gate, not only a written hold: the file refuses until the failed payment stop check exists (#671)
q "alter function public.zella_payment_stop_note(uuid, text) rename to zr_note_hidden" > /dev/null   # production has it: hidden for this check
[[ "$("${P[@]}" -f "$F" 2>&1)" == *"PAYMENT_STOP_MISSING"* ]] && [ "$(fns)/$(idx)" = "0/0" ] \
  && ok "refuses to apply until the failed payment stop check (zella_payment_stop, #671) exists, changing nothing (D-150)" || bad "payment stop gate"
q "alter function public.zr_note_hidden(uuid, text) rename to zella_payment_stop_note" > /dev/null
fi
"${P[@]}" -f "$REPO/tests/admin_staff_invite/payment_stop_stub.sql" > /dev/null || { bad "payment stop stand-in"; finish; exit 1; }
if ! zown_now; then   # production now has the file: nothing is applied there
[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(fns)" = 0 ] \
  && ok "refuses to run at repeatable read, changing nothing" || bad "isolation"

# open duplicates already there: nothing is guessed, the file stops and says how many
q "insert into public.business_invitations (business_id, email, owner_name, invited_by, status, role, expires_at) values
     ('$C', 'dup@staffinvite.test', 'Dup One', '$O', 'pending', 'staff', now() + interval '14 days'),
     ('$C', 'DUP@staffinvite.test', 'Dup Two', '$O', 'sent', 'viewer', now() + interval '14 days')" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *"OPEN_DUPLICATES: 1 "* ]] && [ "$(fns)/$(idx)" = "0/0" ] && ok "stops on open duplicate staff invitations, changing nothing" || bad "duplicates: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
q "update public.business_invitations set status = 'revoked' where business_id = '$C' and owner_name = 'Dup Two'" > /dev/null
# an index of that name that isn't this file's (not unique, or another rule) is never taken for it (CodeAnt on #705)
q "create index business_invitations_one_open_staff on public.business_invitations (business_id)" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *"INDEX_MISMATCH"* ]] && [ "$(fns)" = 0 ] && ok "stops when an index of that name isn't this file's unique index, changing nothing" || bad "index mismatch: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
q "drop index public.business_invitations_one_open_staff" > /dev/null
# the right definition but not valid or not ready (a failed build): never taken as the guarantee (CodeAnt on #705)
q "create unique index business_invitations_one_open_staff on public.business_invitations (business_id, lower(email)) where status in ('pending', 'sent') and role <> 'owner';
   update pg_index set indisvalid = false where indexrelid = 'public.business_invitations_one_open_staff'::regclass" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *"INDEX_MISMATCH"* ]] && [ "$(fns)" = 0 ] && ok "stops when that index is not valid or not ready, changing nothing" || bad "invalid index: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
q "drop index public.business_invitations_one_open_staff" > /dev/null

TRG() { q "select md5(pg_get_functiondef('public.zella_team_capacity_trg()'::regprocedure))"; }
TRG0=$(TRG)   # production's seat check
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fns)/$(idx)" = "2/1" ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
M1=$(md "$SIG_I"); M2=$(md "$SIG_F")
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md "$SIG_I")/$(md "$SIG_F")/$(idx)" = "$M1/$M2/1" ] && ok "applies again with no change" || bad "second apply"
fi
# two invitation inserts for the last seat at the same moment, whoever writes them: the second waits for the first and
# then counts it (the seat check runs after the business row lock, in its own statement, so it sees what the first
# committed; CodeAnt on #705). Only one is saved.
SO1=${U}9
q "insert into auth.users (id, email, invited_at) values ('$SO1','so1@staffinvite.test',now());
   insert into public.business_members (business_id, user_id, role, status) values ('$S','$SO1','owner','active')" > /dev/null
PLS=$(q "insert into public.plans (name, slug, limits) values ('Seats race S', 'seats-race-r8s', '{\"team_members\": 2}') returning id" | head -1)
q "insert into public.subscriptions (business_id, plan_id, status, current_period_start, current_period_end) values ('$S', '$PLS', 'active', now() - interval '1 day', now() + interval '29 days')" > /dev/null
"${P[@]}" -c "begin" -c "insert into public.business_invitations (business_id, email, owner_name, invited_by, status, role, expires_at) values ('$S', 'last1@staffinvite.test', 'Last one', '$SO1', 'pending', 'staff', now() + interval '14 days')" -c "select pg_sleep(3)" -c "commit" > /dev/null 2>&1 &
HOLDER=$!; sleep 1
RACE=$("${P[@]}" -c "insert into public.business_invitations (business_id, email, owner_name, invited_by, status, role, expires_at) values ('$S', 'last2@staffinvite.test', 'Last two', '$SO1', 'pending', 'staff', now() + interval '14 days')" 2>&1)
wait "$HOLDER"
[[ "$RACE" == *TEAM_LIMIT_REACHED* ]] && [ "$(q "select count(*) from public.business_invitations where business_id = '$S' and email like 'last%@staffinvite.test'")" = 1 ] \
  && ok "two invitations racing for the last seat: the second waits, sees the first and is refused; one saved" || bad "insert race: $RACE / $(q "select count(*) from public.business_invitations where business_id = '$S' and email like 'last%'")"
q "update public.business_invitations set status = 'revoked' where business_id = '$S' and email like 'last%@staffinvite.test';
   delete from public.subscriptions where business_id = '$S'; delete from public.business_members where business_id = '$S' and user_id = '$SO1'" > /dev/null
# the same email at the same moment, whoever writes it (CodeAnt nitpick on #705): the business app checks for an open
# invitation and then inserts, so its insert can meet one the admin path committed meanwhile. The seat check holds the
# business row first, so the second insert waits for the first and then refuses ALREADY_INVITED (the business app's
# own code), never a raw uniqueness error; the unique index still backs it (DB-8). Only one is saved.
"${P[@]}" -c "begin" -c "insert into public.business_invitations (business_id, email, owner_name, invited_by, status, role, expires_at) values ('$S', 'same1@staffinvite.test', 'Same one', '$O', 'pending', 'staff', now() + interval '14 days')" -c "select pg_sleep(3)" -c "commit" > /dev/null 2>&1 &
HOLDER=$!; sleep 1
RACE=$("${P[@]}" -c "insert into public.business_invitations (business_id, email, owner_name, invited_by, status, role, expires_at) values ('$S', 'SAME1@staffinvite.test', 'Same two', '$O', 'pending', 'viewer', now() + interval '14 days')" 2>&1)
wait "$HOLDER"
[[ "$RACE" == *ALREADY_INVITED* && "$RACE" != *duplicate\ key* ]] && [ "$(q "select count(*) from public.business_invitations where business_id = '$S' and lower(email) = 'same1@staffinvite.test'")" = 1 ] \
  && ok "two open invitations for one email at the same moment: the second waits and is refused ALREADY_INVITED, never a raw uniqueness error" || bad "same email race: $RACE"
q "update public.business_invitations set status = 'revoked' where business_id = '$S' and lower(email) = 'same1@staffinvite.test'" > /dev/null
BIZ=$S; WHAT="an admin invitation"; CALL="select public.zella_admin_staff_invite('${U}3', '$S', 'lockorder@staffinvite.test', 'Lock order', 'staff', '$REASON')"
# lock order (CodeAnt on #705): the business app counts the shared invitation counters first and then the seat check
# holds the business row, so the admin path does the same: while it waits for a counter another request holds, it
# doesn't hold the business row (no deadlock between the two paths)
"${P[@]}" -c "begin" -c "select public.zella_rate_limit('invite:business:$BIZ:h', 20, 3600)" -c "select pg_sleep(4)" -c "commit" > /dev/null 2>&1 &
CNT=$!; sleep 1
"${P[@]}" -c "set role service_role" -c "$CALL" > /dev/null 2>&1 &
ADM=$!; sleep 1
[[ "$("${P[@]}" -c "select 1 from public.businesses where id = '$BIZ' for update nowait" 2>&1)" != *"could not obtain lock"* ]] \
  && ok "$WHAT waits for a held counter without holding the business row (the business app's lock order)" || bad "lock order: $WHAT holds the business row while waiting for a counter"
wait "$CNT" "$ADM"
q "update public.business_invitations set status = 'revoked' where email = 'lockorder@staffinvite.test'" > /dev/null

# who may
[ "$(invite "${U}4" "$A" a1@staffinvite.test staff)" = NOT_ALLOWED ] && ok "support (no businesses.manage) can't" || bad "support"
[ "$(invite "${U}5" "$A" a1@staffinvite.test staff)" = NOT_ALLOWED ] && ok "a read only admin can't" || bad "read only"
[ "$(invite "$O" "$A" a1@staffinvite.test staff)" = NOT_ALLOWED ] && ok "the business's own owner can't use the admin path (no platform role)" || bad "member"
[ "$(srv "select public.zella_admin_staff_invite(null, '$A', 'a1@staffinvite.test', 'X', 'staff', '$REASON')")" = NOT_ALLOWED ] && ok "no actor is refused (SEC-9)" || bad "null actor"
for r in authenticated anon; do
  [[ "$("${P[@]}" -c "set role $r" -c "select public.zella_admin_staff_invite('${U}3', '$A', 'a1@staffinvite.test', 'X', 'staff', '$REASON')" 2>&1)" == *"permission denied"* ]] \
    && [[ "$("${P[@]}" -c "set role $r" -c "select public.zella_admin_staff_invite_finalize('${U}3', '$A', '$NEWU', false)" 2>&1)" == *"permission denied"* ]] \
    && ok "$r callers can't run either function (server only, SEC-7)" || bad "$r"
done
[ "$(invs a1@staffinvite.test)" = 0 ] && ok "nothing was saved by a refused caller" || bad "refused saved"

# input and the owner rule (D-115)
[ "$(invite "${U}3" "$A" a1@staffinvite.test owner)" = OWNER_NOT_HERE ] && ok "an owner is never invited here (the owner invitation has its own flow, D-115)" || bad "owner"
[ "$(invite "${U}3" "$A" a1@staffinvite.test boss)" = BAD_ROLE ] && ok "an unknown role is refused" || bad "bad role"
[ "$(invite "${U}3" "$A" a1@staffinvite.test staff short)" = REASON_REQUIRED ] && ok "a reason under 10 characters is refused" || bad "short reason"
[ "$(invite "${U}3" "$A" a1@staffinvite.test staff "$(printf 'x%.0s' $(seq 301))")" = REASON_REQUIRED ] && ok "a reason over 300 characters is refused" || bad "long reason"
[ "$(invite "${U}3" "$A" not-an-email staff)" = BAD_EMAIL ] && ok "an address that isn't an email is refused" || bad "bad email"
[ "$(invite "${U}3" "$A" "$(printf 'a%.0s' $(seq 250))@x.test" staff)" = BAD_EMAIL ] && ok "an email over 254 characters is refused" || bad "long email"
[ "$(invite "${U}3" ca000000-0000-0000-0000-0000000000ff a1@staffinvite.test staff)" = NOT_FOUND ] && ok "an unknown business is NOT_FOUND" || bad "unknown business"
q "update public.businesses set cancelled_at = now() where id = '$S'" > /dev/null
[ "$(invite "${U}3" "$S" a1@staffinvite.test staff)" = BUSINESS_CLOSED ] && ok "a closed business can't get new invitations" || bad "closed"
q "update public.businesses set cancelled_at = null where id = '$S'" > /dev/null
# D-150: a business stopped for non-payment gets no new invitation while the stop is enforced; nothing saved, no notice,
# no limit counted. While the stop is a dry run (payment_stop_live off) it is allowed and the check is recorded.
q "insert into public.subscriptions (business_id, status, current_period_start, current_period_end) values ('$C', 'past_due', now() - interval '1 day', now() + interval '29 days');
   insert into public.platform_settings (key, value) values ('payment_stop_live', 'true'::jsonb) on conflict (key) do update set value = 'true'::jsonb" > /dev/null
SN0=$(q "select count(*) from public.staff_notifications where business_id = '$C'")   # what it was told already
[ "$(invite "${U}3" "$C" stop1@staffinvite.test staff)/$(invs stop1@staffinvite.test "$C")/$(q "select count(*) from public.staff_notifications where business_id = '$C'")/$(q "select count(*) from public.rate_limits where key like 'invite:business:$C:%'")" = "PAUSED_FOR_PAYMENT/0/$SN0/0" ] \
  && ok "a business paused for payment can't get an invitation: nothing saved, no notice, no limit counted (D-150)" || bad "paused: $(invite "${U}3" "$C" stop1@staffinvite.test staff)"
q "update public.platform_settings set value = 'false'::jsonb where key = 'payment_stop_live'" > /dev/null
[ "$(invite "${U}3" "$C" stop2@staffinvite.test staff)/$(q "select count(*) from public.zr_test_payment_stop_notes where business_id = '$C' and area = 'writes'")" = "pending/1" ] \
  && ok "while the stop is a dry run the invitation is saved and the check recorded (ARC-8, D-125)" || bad "dry run: $(q "select count(*) from public.zr_test_payment_stop_notes")"
q "update public.business_invitations set status = 'revoked' where business_id = '$C' and email = 'stop2@staffinvite.test';
   delete from public.subscriptions where business_id = '$C'; delete from public.rate_limits where key like 'invite:business:$C:%'; delete from public.staff_notifications where business_id = '$C'" > /dev/null
# a payment stop answer that can't be read refuses (fails closed), nothing saved (CodeAnt on #705, D-150)
for bad_answer in "null::jsonb" "'{}'::jsonb" "'{\"enforced\": \"no\"}'::jsonb"; do
  q "create or replace function public.zella_payment_stop_note(p_business uuid, p_area text) returns jsonb language sql as \$\$ select $bad_answer \$\$" > /dev/null
  [ "$(invite "${U}3" "$C" unknown.stop@staffinvite.test staff)/$(invs unknown.stop@staffinvite.test "$C")" = "PAYMENT_STOP_UNKNOWN/0" ] || bad "unreadable stop $bad_answer: $(invite "${U}3" "$C" unknown.stop@staffinvite.test staff)"
done
[ "$(invs unknown.stop@staffinvite.test "$C")" = 0 ] && ok "a payment stop answer that can't be read refuses the invitation; nothing saved" || bad "unreadable stop saved"
"${P[@]}" -f "$REPO/tests/admin_staff_invite/payment_stop_stub.sql" > /dev/null; q "delete from public.rate_limits where key like 'invite:business:$C:%'" > /dev/null
# D-150 once more after the locks (CodeAnt on #705): a payment stop that begins while the admin invite waits for the business row
# is honored under the lock; nothing is saved or counted
q "insert into public.subscriptions (business_id, status, current_period_start, current_period_end) values ('$C', 'active', now() - interval '1 day', now() + interval '29 days')" > /dev/null
"${P[@]}" -c "begin" -c "select 1 from public.businesses where id = '$C' for update" \
  -c "update public.subscriptions set status = 'past_due' where business_id = '$C'" \
  -c "insert into public.platform_settings (key, value) values ('payment_stop_live', 'true'::jsonb) on conflict (key) do update set value = 'true'::jsonb" \
  -c "select pg_sleep(3)" -c "commit" > /dev/null 2>&1 &
HOLDER=$!; sleep 1
PI=$(invite "${U}3" "$C" paused.wait@staffinvite.test staff); wait "$HOLDER"
[ "$PI/$(invs paused.wait@staffinvite.test "$C")" = "PAUSED_FOR_PAYMENT/0" ] && ok "a payment stop that begins while the admin invite waits is refused under the lock; nothing saved" || bad "invite stop during wait: $PI"
q "update public.platform_settings set value = 'false'::jsonb where key = 'payment_stop_live'; delete from public.subscriptions where business_id = '$C';
   delete from public.rate_limits where key like 'invite:business:$C:%'" > /dev/null
# membership checked again under the business lock (CodeAnt on #705): someone who becomes a member, or an owner or Admin,
# while the admin invite waits is refused under the lock; nothing saved, no notice
for case in "staff active ALREADY_A_MEMBER 70" "admin suspended MEMBER_ROLE_PROTECTED 71"; do
  set -- $case; MU=ca000000-0000-0000-0000-0000000007$4; ME="becomes.$1@staffinvite.test"
  q "insert into auth.users (id, email, invited_at) values ('$MU', '$ME', now())" > /dev/null
  "${P[@]}" -c "begin" -c "select 1 from public.businesses where id = '$C' for update" \
    -c "insert into public.business_members (business_id, user_id, role, status) values ('$C', '$MU', '$1', '$2')" -c "select pg_sleep(3)" -c "commit" > /dev/null 2>&1 &
  HOLDER=$!; sleep 1
  MR=$(invite "${U}3" "$C" "$ME" staff); wait "$HOLDER"
  [ "$MR/$(invs "$ME" "$C")/$(q "select count(*) from public.staff_notifications where business_id = '$C' and kind = 'staff_invited_by_zella_voice'")" = "$3/0/0" ] \
    && ok "someone who becomes $1 ($2) while the admin invite waits is refused under the lock ($3); nothing saved" || bad "membership during wait $1: $MR"
done
q "delete from public.rate_limits where key like 'invite:business:$C:%'" > /dev/null

# the invitation
ID=$(invite "${U}3" "$A" "  New.Person@StaffInvite.test " manager "$REASON" id)
[ "$(q "select lower(email) || '/' || role || '/' || status || '/' || invited_by || '/' || (expires_at between now() + interval '14 days' - interval '1 minute' and now() + interval '14 days')
        from public.business_invitations where id = '$ID'")" = "new.person@staffinvite.test/manager/pending/${U}3/true" ] \
  && ok "saved for that email in lower case, the role, pending, by the admin, for 14 days (the business app's rules)" || bad "row: $ID"
[ "$(q "select count(*) from public.audit_logs where action = 'staff_invited' and business_id = '$A' and entity_id = '$ID' and user_id = '${U}3'
        and new_data ->> 'role' = 'manager' and new_data ->> 'reason_given' = 'true' and not (new_data ? 'reason') and new_data ->> 'by' = 'platform_admin'")" = 1 ] \
  && ok "audited once on that business with the role, reason_given and by platform_admin; the reason text isn't in it (DB-13, TEN-9)" || bad "audit"
# the reason text goes where only Zella Voice staff with audit.view read it (CodeAnt on #705; as #287 does)
[ "$(q "select count(*) from public.staff_invitation_admin_reasons r join public.audit_logs a on a.id = r.audit_log_id
        where r.invitation_id = '$ID' and r.business_id = '$A' and r.action = 'staff_invited' and r.reason = '$REASON' and r.actor = '${U}3' and a.entity_id = '$ID'")" = 1 ] \
  && ok "the reason is kept beside its audit row, in a table only Zella Voice staff read" || bad "reason row"
VW=ca000000-0000-0000-0000-0000000007a1
q "insert into auth.users (id, email, invited_at) values ('$VW', 'viewer.a@staffinvite.test', now());
   insert into public.business_members (business_id, user_id, role, status) values ('$A', '$VW', 'viewer', 'active')" > /dev/null
member_sql() { "${P[@]}" -c "set client_min_messages = warning" -c "begin" -c "set local role authenticated" \
  -c "select set_config('request.jwt.claims', '{\"sub\": \"$VW\", \"role\": \"authenticated\", \"aal\": \"aal2\", \"amr\": [{\"method\": \"totp\"}]}', true)" -c "$1" -c "commit" 2>&1; }
[ "$(member_sql "select count(*) || '/' || count(*) filter (where new_data::text like '%$REASON%') from public.audit_logs where entity_id = '$ID'" | grep -E '^[0-9]+/[0-9]+$')" = "1/0" ] \
  && ok "a viewer of the business reads the audit row but not the reason (TEN-9)" || bad "viewer audit: $(member_sql "select count(*) from public.audit_logs where entity_id = '$ID'")"
[[ "$(member_sql "select count(*) from public.staff_invitation_admin_reasons")" == *"permission denied"* ]] \
  && ok "a business member can't read the reasons table at all" || bad "viewer reasons table"
[ "$(srv "select public.zella_admin_staff_invitation_reasons('${U}1', '$A', '$ID') -> 0 ->> 'reason'")/$(srv "select public.zella_admin_staff_invitation_reasons('${U}3', '$A', '$ID')")/$(srv "select jsonb_array_length(public.zella_admin_staff_invitation_reasons('${U}1', '$B', '$ID'))")" = "$REASON/NOT_ALLOWED/0" ] \
  && ok "Zella Voice staff with audit.view read it through the server; without audit.view, or for another business, they don't" || bad "reasons reader: $(srv "select public.zella_admin_staff_invitation_reasons('${U}3', '$A', '$ID')")"
[[ "$("${P[@]}" -c "set role authenticated" -c "select public.zella_admin_staff_invitation_reasons('${U}1', '$A', '$ID')" 2>&1)" == *"permission denied"* ]] \
  && ok "the reasons reader is server only (SEC-7)" || bad "reader grant"
[ "$(q "select count(*) from public.audit_logs where entity_id = '$ID' and (new_data::text ilike '%staffinvite.test%' or coalesce(old_data::text, '') ilike '%staffinvite.test%')")" = 0 ] \
  && ok "the audit row keeps no email address (PRV-1, PRV-7)" || bad "email in audit"
[ "$(q "select count(*) || '/' || min(user_id::text) || '/' || min(severity) || '/' || min(entity_id::text) from public.staff_notifications where business_id = '$A' and kind = 'staff_invited_by_zella_voice'")" = "1/$O/info/$ID" ] \
  && ok "the business's owner is told in the app, once (D-151)" || bad "owner notice: $(q "select count(*) from public.staff_notifications where kind = 'staff_invited_by_zella_voice'")"
[ "$(q "select count(*) from public.staff_notifications where kind = 'staff_invited_by_zella_voice' and (title || coalesce(body, '')) ~* '(staffinvite|@|new person)'")" = 0 ] \
  && ok "the notice names no person and no email address (UX-24)" || bad "notice personal data"
[ "$(q "select body from public.staff_notifications where business_id = '$A' and kind = 'staff_invited_by_zella_voice'")" = "A Zella Voice admin invited a new manager. Open Team access to see who." ] \
  && ok "the notice says what happened in the business's words, never \"why\" (owners can't read the reason, R8 words K)" || bad "notice words: $(q "select body from public.staff_notifications where business_id = '$A' and kind = 'staff_invited_by_zella_voice'")"
[ "$(invite "${U}3" "$A" new.person@staffinvite.test staff)" = ALREADY_INVITED ] && ok "one open invitation per email (ALREADY_INVITED)" || bad "already invited"
[ "$(invite "${U}3" "$A" o@staffinvite.test staff)" = ALREADY_A_MEMBER ] && ok "an active member isn't invited again (ALREADY_A_MEMBER)" || bad "already member"
# D-115, D-173: a suspended or removed owner or Admin of this business is never invited here, since accepting would give
# them the invitation's role (CodeAnt on #705, P1)
SO=${U}c; SA=${U}d
q "insert into auth.users (id, email, invited_at) values ('$SO','so@staffinvite.test',now()), ('$SA','sa@staffinvite.test',now());
   insert into public.business_members (business_id, user_id, role, status) values ('$A','$SO','owner','suspended'), ('$A','$SA','admin','invited')" > /dev/null
[ "$(invite "${U}3" "$A" SO@staffinvite.test staff)/$(invite "${U}3" "$A" sa@staffinvite.test manager)/$(invs so@staffinvite.test)/$(invs sa@staffinvite.test)" = "MEMBER_ROLE_PROTECTED/MEMBER_ROLE_PROTECTED/0/0" ] \
  && ok "a suspended owner or an Admin not yet active isn't invited from the admin path, nothing saved (D-115, D-173)" || bad "protected: $(invite "${U}3" "$A" so@staffinvite.test staff)"
[ "$(invite "${U}3" "$B" new.person@staffinvite.test viewer)" = pending ] && ok "the same email may be invited to another business" || bad "other business"
# D-173: Zella Voice staff invite up to Manager only; only the business owner makes someone an Admin
[ "$(invite "${U}3" "$A" admin.person@staffinvite.test admin)/$(invite "${U}1" "$A" admin.person@staffinvite.test admin)/$(invs admin.person@staffinvite.test)" = "ADMIN_OWNER_ONLY/ADMIN_OWNER_ONLY/0" ] \
  && ok "no Zella Voice admin, a Zella Voice owner included, invites someone as an Admin; nothing is saved (D-173)" || bad "admin role: $(invite "${U}1" "$A" admin.person@staffinvite.test admin)"
[ "$(invite "${U}1" "$A" admin.person@staffinvite.test manager)" = pending ] && ok "a Zella Voice owner can invite, up to Manager" || bad "owner manager"
[ "$(q "select count(*) from public.staff_notifications where business_id = '$B' and kind = 'staff_invited_by_zella_voice' and user_id = '$OB'")/$(q "select count(*) from public.staff_notifications where business_id = '$C' and kind = 'staff_invited_by_zella_voice'")" = "1/0" ] \
  && ok "each business's own owner is told about its own invitations only (TEN-1)" || bad "notice per business"

# the unique index: one open staff invitation per business and email, for the business app's own write too (DB-8)
# the seat check refuses it first with the business app's own code (CodeAnt nitpick on #705); with the triggers off the
# index alone still refuses it, so the guarantee never rests on the trigger (DB-8)
[[ "$(q "insert into public.business_invitations (business_id, email, owner_name, invited_by, status, role) values ('$A', 'NEW.PERSON@staffinvite.test', 'Again', '$O', 'sent', 'staff')" 2>&1)" == *ALREADY_INVITED* ]] \
  && [[ "$("${P[@]}" -c "begin" -c "set local session_replication_role = replica" -c "insert into public.business_invitations (business_id, email, owner_name, invited_by, status, role) values ('$A', 'NEW.PERSON@staffinvite.test', 'Again', '$O', 'sent', 'staff')" -c "rollback" 2>&1)" == *business_invitations_one_open_staff* ]] \
  && ok "a second open staff invitation for that email is impossible, whoever writes it (ALREADY_INVITED; the unique index behind it)" || bad "index"
q "insert into public.business_invitations (business_id, email, owner_name, invited_by, status, role) values ('$A', 'new.person@staffinvite.test', 'Owner kind', '$O', 'pending', 'owner')" > /dev/null 2>&1 \
  && ok "owner invitations aren't covered (they have their own rules)" || bad "owner index"
q "delete from public.business_invitations where owner_name = 'Owner kind'" > /dev/null

# the business app's limits: 20 an hour and 60 a day per business, one shared counter
W=$(q "select to_timestamp(floor(extract(epoch from now()) / 3600) * 3600)")
q "insert into public.rate_limits (key, window_start, hits) values ('invite:business:$C:h', '$W', 20)" > /dev/null
[ "$(invite "${U}3" "$C" c1@staffinvite.test staff)" = TOO_MANY_INVITES ] && [ "$(invs c1@staffinvite.test "$C")" = 0 ] && ok "the business's 20 an hour, shared with the business app, refuses and saves nothing" || bad "hour limit"
q "delete from public.rate_limits where key like 'invite:business:$C:%'" > /dev/null
# the day counter is the business app's own (zella_rate_limit_day, on the business's day; sql/zella_date_cosmetics.sql)
q "select count(public.zella_rate_limit_day('invite:business:$C:d', 1000, '$C')) from generate_series(1, 60)" > /dev/null
[ "$(invite "${U}3" "$C" c1@staffinvite.test staff)" = TOO_MANY_INVITES ] && ok "the business's 60 a day, shared with the business app, refuses" || bad "day limit"
q "delete from public.rate_limits where key like 'invite:business:$C:%'" > /dev/null

# the plan's seats (zella_team_capacity_trg)
PL=$(q "insert into public.plans (name, slug, limits) values ('Seats test', 'seats-test-r8', '{\"team_members\": 1}') returning id" | head -1)
q "insert into public.subscriptions (business_id, plan_id, status, current_period_start, current_period_end) values ('$B', '$PL', 'active', now() - interval '1 day', now() + interval '29 days')" > /dev/null
[ "$(invite "${U}3" "$B" b2@staffinvite.test staff)" = TEAM_LIMIT_REACHED ] && [ "$(invs b2@staffinvite.test "$B")" = 0 ] && ok "a business with every seat taken can't get another invitation (TEAM_LIMIT_REACHED)" || bad "seats: $(invite "${U}3" "$B" b2@staffinvite.test staff)"

# the finalizer: server only, the admin checked again, then only an open invitation of the right account
[ "$(fin "${U}4" "$ID" "$NEWU")" = NOT_ALLOWED ] && ok "finalizer: an admin without businesses.manage is refused" || bad "fin support"
[ "$(fin "$O" "$ID" "$NEWU")" = NOT_ALLOWED ] && ok "finalizer: a business member is refused (the business app has its own)" || bad "fin member"
[ "$(fin "${U}3" ca000000-0000-0000-0000-0000000009ff "$NEWU")" = NOT_FOUND ] && ok "finalizer: an unknown invitation" || bad "fin unknown"
[ "$(fin "${U}3" "$ID" "$O")" = EMAIL_MISMATCH ] && [ "$(q "select status from public.business_invitations where id = '$ID'")" = pending ] && ok "finalizer: another account's id is EMAIL_MISMATCH, nothing changes (SEC-19)" || bad "fin mismatch"
OWNINV=$(q "insert into public.business_invitations (business_id, email, owner_name, invited_by, status, role) values ('$C', 'owner.c@staffinvite.test', 'Owner C', '$O', 'pending', 'owner') returning id" | head -1)
[ "$(fin "${U}3" "$OWNINV" "$NEWU")" = NOT_ALLOWED ] && ok "finalizer: never an owner invitation" || bad "fin owner"
# D-173, TEN-9: an Admin invitation the business app made can't be finalized as sent from the admin path either
# (CodeAnt review on #705)
ADMU=${U}b
ADMINV=$(q "insert into auth.users (id, email, invited_at) values ('$ADMU', 'admin.a@staffinvite.test', now());
  insert into public.business_invitations (business_id, email, owner_name, invited_by, status, role, expires_at) values ('$A', 'admin.a@staffinvite.test', 'Admin A', '$O', 'pending', 'admin', now() + interval '14 days') returning id" | tail -1)
[ "$(fin "${U}3" "$ADMINV" "$ADMU")" = NOT_ALLOWED ] && [ "$(q "select status || '/' || coalesce(auth_user_id::text, '-') from public.business_invitations where id = '$ADMINV'")" = "pending/-" ] \
  && [ "$(q "select count(*) from public.audit_logs where action = 'staff_invitation.sent' and entity_id = '$ADMINV'")" = 0 ] \
  && ok "finalizer: never an Admin invitation (D-173), nothing changes" || bad "fin admin: $(q "select status from public.business_invitations where id = '$ADMINV'")"
q "delete from public.business_invitations where id = '$ADMINV'; delete from auth.users where id = '$ADMU'" > /dev/null
# the finalizer checks again: an invitation saved before that person became (or while they were) a suspended owner or
# Admin of this business is never marked sent
PROT=$(q "insert into public.business_invitations (business_id, email, owner_name, invited_by, status, role, expires_at) values ('$A', 'sa@staffinvite.test', 'SA', '$O', 'pending', 'staff', now() + interval '14 days') returning id" | head -1)
[ "$(fin "${U}3" "$PROT" "$SA")" = MEMBER_ROLE_PROTECTED ] && [ "$(q "select status || '/' || coalesce(auth_user_id::text, '-') from public.business_invitations where id = '$PROT'")" = "pending/-" ] \
  && ok "finalizer: never for someone who is an owner or Admin of this business, whatever their status; nothing changes" || bad "fin protected: $(fin "${U}3" "$PROT" "$SA")"
q "update public.business_invitations set status = 'revoked' where id = '$PROT'" > /dev/null
# only an invitation made on the admin business page (its staff_invited audit row, by platform_admin) is finalized
# here: a business app invitation in the same state is refused and nothing changes (CodeAnt on #705)
APPU=${U}8
APPINV=$(q "insert into auth.users (id, email, invited_at) values ('$APPU', 'app.made@staffinvite.test', now());
  insert into public.business_invitations (business_id, email, owner_name, invited_by, status, role, expires_at) values ('$A', 'app.made@staffinvite.test', 'App made', '$O', 'pending', 'staff', now() + interval '14 days') returning id" | tail -1)
[ "$(fin "${U}3" "$APPINV" "$APPU")/$(q "select status || '/' || coalesce(auth_user_id::text, '-') from public.business_invitations where id = '$APPINV'")" = "NOT_ADMIN_INVITATION/pending/-" ] \
  && ok "finalizer: a business app invitation isn't finalized as an admin send; nothing changes" || bad "fin app made: $(fin "${U}3" "$APPINV" "$APPU")"
q "update public.business_invitations set status = 'revoked' where id = '$APPINV'" > /dev/null
# the email time is when it went out, not when the invitation was made (CodeAnt on #705): an invitation held for a while
# (invitation emails off) and emailed later starts the 10 minute Send again wait then
q "update public.business_invitations set invited_at = now() - interval '30 minutes' where id = '$ID'" > /dev/null
[ "$(fin "${U}3" "$ID" "$NEWU")" = sent ] && [ "$(q "select status || '/' || auth_user_id from public.business_invitations where id = '$ID'")" = "sent/$NEWU" ] \
  && ok "finalizer: sent, tied to the account of that email" || bad "fin sent"
[ "$(q "select invited_at > now() - interval '1 minute' from public.business_invitations where id = '$ID'")" = t ] \
  && ok "finalizer: the email time is set when the email went out, so an immediate Send again waits its 10 minutes" || bad "fin invited_at: $(q "select invited_at from public.business_invitations where id = '$ID'")"
[ "$(q "select count(*) from public.audit_logs where action = 'staff_invitation.sent' and entity_id = '$ID' and user_id = '${U}3' and business_id = '$A' and new_data ->> 'by' = 'platform_admin'
        and new_data::text not ilike '%staffinvite.test%'")" = 1 ] && ok "finalizer: audited once, by the admin, no email address" || bad "fin audit"
q "update public.business_invitations set status = 'revoked' where id = '$ID'" > /dev/null
[ "$(fin "${U}3" "$ID" "$NEWU")" = CLOSED ] && ok "finalizer: a cancelled invitation is CLOSED, never reopened" || bad "fin closed"
EXP=$(q "insert into public.business_invitations (business_id, email, owner_name, invited_by, status, role, expires_at) values ('$A', 'new.person@staffinvite.test', 'Late', '$O', 'pending', 'staff', now() - interval '1 minute') returning id" | head -1)
[ "$(fin "${U}3" "$EXP" "$NEWU")" = EXPIRED ] && ok "finalizer: an expired invitation is EXPIRED" || bad "fin expired"
q "insert into public.business_members (business_id, user_id, role, status) values ('$A','$NEWU','staff','active'); update public.business_invitations set expires_at = now() + interval '1 day' where id = '$EXP'" > /dev/null
[ "$(fin "${U}3" "$EXP" "$NEWU")" = ALREADY_MEMBER ] && ok "finalizer: someone already a member is ALREADY_MEMBER" || bad "fin member already"

# the payment stop switch turned on, and the business stopped, by a transaction holding the switch's own lock (as the
# switch change takes it): a check made meanwhile must wait for it and see the stop (CodeAnt P1 on #705)
stop_race() {   # business, then the call to make while it is held
  local prior; prior=$(q "select status from public.subscriptions where business_id = '$1'")
  # the business is behind on payment already (a dry run while the switch is off); only the switch changes under its lock
  q "do \$\$ begin if exists (select 1 from public.subscriptions where business_id = '$1') then update public.subscriptions set status = 'past_due' where business_id = '$1';
       else insert into public.subscriptions (business_id, status, current_period_start, current_period_end) values ('$1', 'past_due', now() - interval '1 day', now() + interval '29 days'); end if; end \$\$" > /dev/null
  "${P[@]}" -c "begin" -c "select pg_advisory_xact_lock(hashtextextended('zella_live_switch:payment_stop_live:', 0))" \
    -c "insert into public.platform_settings (key, value) values ('payment_stop_live', 'true'::jsonb) on conflict (key) do update set value = 'true'::jsonb" \
    -c "select pg_sleep(3)" -c "commit" > /dev/null 2>&1 &
  local holder=$!; sleep 1
  RACE=$(eval "$2")
  wait "$holder"
  q "update public.platform_settings set value = 'false'::jsonb where key = 'payment_stop_live'" > /dev/null
  if [ -z "$prior" ]; then q "delete from public.subscriptions where business_id = '$1'" > /dev/null
  else q "update public.subscriptions set status = '$prior' where business_id = '$1'" > /dev/null; fi
}
stop_race "$A" 'invite "${U}3" "$A" race.stop@staffinvite.test staff'
[ "$RACE/$(q "select count(*) from public.business_invitations where lower(email) = 'race.stop@staffinvite.test'")" = "PAUSED_FOR_PAYMENT/0" ] \
  && ok "the payment stop switched on while an admin invitation is checked: it waits, then nothing is saved" || bad "invite stop race: $RACE"
. "$REPO/tests/admin_staff_invite/sub_race.sh"
sub_races "$A" "admin invite" 'invite "${U}3" "$A" race.sub@staffinvite.test staff' "q \"select count(*) from public.business_invitations where lower(email) = 'race.sub@staffinvite.test'\""

# the admin first send's server step (CodeAnt on #705): its email limits counted all or nothing, with the switch and the
# payment stop read again inside it, under the business app's lock order (the invitation, the switch, the counters)
q "insert into public.platform_settings (key, value) values ('auth_invite_emails_live', 'true'::jsonb) on conflict (key) do update set value = 'true'::jsonb" > /dev/null
STI=$(invite "${U}3" "$A" step.one@staffinvite.test staff "$REASON" id)
sstep() { srv "select public.zella_admin_staff_invite_send_step('$1', '$2', '$3'::jsonb)"; }
hits() { q "select coalesce(sum(hits), 0) from public.rate_limits where key = '$1'"; }
[ "$(sstep "${U}3" "$STI" '[["zt:a:60", 5, 60], ["zt:b:60", 5, 60]]')/$(hits zt:a:60)/$(hits zt:b:60)" = "ok/1/1" ] && ok "send step: ok, every email limit counted" || bad "send step ok: $(sstep "${U}3" "$STI" '[]')"
stop_race "$A" 'sstep "${U}3" "$STI" "[[\"zt:r:60\", 5, 60]]"'
[ "$RACE/$(hits zt:r:60)" = "PAUSED_FOR_PAYMENT/0" ] && ok "send step: the payment stop switched on meanwhile waits and is refused, nothing counted" || bad "send step stop race: $RACE"
sub_races "$A" "send step" 'sstep "${U}3" "$STI" "[[\"zt:s:60\", 50, 60]]"' "hits zt:s:60"
q "select public.zella_rate_limit('zt:d:60', 1, 60)" > /dev/null
[ "$(sstep "${U}3" "$STI" '[["zt:c:60", 5, 60], ["zt:d:60", 1, 60]]')/$(hits zt:c:60)" = "TOO_MANY_EMAILS/0" ] \
  && ok "send step: a later limit reached refuses and the earlier one isn't counted either (all or nothing)" || bad "send step atomic: $(hits zt:c:60)"
q "insert into public.subscriptions (business_id, status, current_period_start, current_period_end) values ('$A', 'past_due', now() - interval '1 day', now() + interval '29 days');
   insert into public.platform_settings (key, value) values ('payment_stop_live', 'true'::jsonb) on conflict (key) do update set value = 'true'::jsonb" > /dev/null
[ "$(sstep "${U}3" "$STI" '[["zt:e:60", 5, 60]]')/$(hits zt:e:60)" = "PAUSED_FOR_PAYMENT/0" ] && ok "send step: a business paused for payment is refused, nothing counted (D-150)" || bad "send step paused"
q "update public.platform_settings set value = 'false'::jsonb where key = 'payment_stop_live'; delete from public.subscriptions where business_id = '$A'" > /dev/null
q "update public.platform_settings set value = 'false'::jsonb where key = 'auth_invite_emails_live'" > /dev/null
[ "$(sstep "${U}3" "$STI" '[["zt:f:60", 5, 60]]')/$(hits zt:f:60)" = "INVITE_EMAILS_OFF/0" ] && ok "send step: emails off, nothing counted (D-187)" || bad "send step off"
q "update public.platform_settings set value = 'true'::jsonb where key = 'auth_invite_emails_live'" > /dev/null
[ "$(sstep "${U}4" "$STI" '[]')/$(sstep "${U}3" ca000000-0000-0000-0000-0000000009ff '[]')" = "NOT_ALLOWED/NOT_FOUND" ] && ok "send step: businesses.manage needed; an unknown invitation is NOT_FOUND" || bad "send step who"
# a business cancelled after the invitation was saved gets no email, as the admin invite and resend refuse it (specialist on #705)
q "update public.businesses set cancelled_at = now() where id = '$A'" > /dev/null
[ "$(sstep "${U}3" "$STI" '[["zt:g:60", 5, 60]]')/$(hits zt:g:60)" = "BUSINESS_CLOSED/0" ] && ok "send step: a cancelled business is refused, nothing counted" || bad "send step cancelled: $(sstep "${U}3" "$STI" '[]')"
q "update public.businesses set cancelled_at = null where id = '$A'" > /dev/null
q "update public.business_invitations set status = 'revoked' where id = '$STI'" > /dev/null
[ "$(sstep "${U}3" "$STI" '[]')" = CLOSED ] && ok "send step: only a pending invitation" || bad "send step closed"
[[ "$("${P[@]}" -c "set role authenticated" -c "select public.zella_admin_staff_invite_send_step('${U}3', '$STI', '[]'::jsonb)" 2>&1)" == *"permission denied"* ]] && ok "send step: server only (SEC-7)" || bad "send step grant"
if ! zown_now; then   # production now has the file: nothing is applied there
ROWS=$(q "select count(*) from public.business_invitations"); AUD=$(q "select count(*) from public.audit_logs where action in ('staff_invited', 'staff_invitation.sent')")
# the rollback drops only the index this file made: one of that name that isn't it stops the rollback (CodeAnt on #705)
q "drop index public.business_invitations_one_open_staff; create index business_invitations_one_open_staff on public.business_invitations (business_id)" > /dev/null
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(fns)/$(idx)" = "2/1" ] && ok "rollback refuses an index of that name it didn't make, changing nothing" || bad "rollback index drift: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
q "drop index public.business_invitations_one_open_staff" > /dev/null; "${P[@]}" -f "$F" > /dev/null 2>&1
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fns)/$(idx)/$(TRG)" = "0/0/$TRG0" ] && ok "rollback removes both functions and the index, and puts production's seat check back exactly" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
[ "$(q "select count(*) from pg_proc where proname = 'zella_admin_staff_invite_send_step'")" = 0 ] && ok "rollback removes the send step" || bad "rollback send step"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fns)/$(idx)" = "0/0" ] && ok "rollback runs twice" || bad "second rollback"
[ "$(q "select count(*) from public.business_invitations")" = "$ROWS" ] && [ "$(q "select count(*) from public.audit_logs where action in ('staff_invited', 'staff_invitation.sent')")" = "$AUD" ] \
  && ok "rollback keeps every invitation and audit row" || bad "rollback rows"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md "$SIG_I")/$(md "$SIG_F")/$(idx)" = "$M1/$M2/1" ] && ok "applies again after the rollback" || bad "re-apply"
q "do \$\$ begin execute replace(pg_get_functiondef('public.$SIG_F'::regprocedure), 'begin', 'begin  '); end \$\$" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "a changed function stops the migration" || bad "migration drift"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(fns)/$(idx)" = "2/1" ] && ok "a changed function stops the rollback, changing nothing" || bad "rollback drift"
fi
finish
