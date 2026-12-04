#!/usr/bin/env bash
# Resend and cancel a staff invitation from the admin's business page (owner decision, 3 Dec 2026; PR #169 review),
# sql/zella_admin_staff_invite_manage.sql. A platform admin with businesses.manage could create a staff invitation
# (member_invite) but only a member of the business could resend or cancel it. Now:
#   zella_admin_staff_invite_resend(business, invitation, reason): reopens it like the business app's resend (pending,
#     14 days, RESEND_TOO_SOON 10 minutes after an email went out, the business's shared invitation limits), audited
#     staff_invitation.resend_requested. Nothing is sent here: the edge sends it through the email switch (NN-3).
#   zella_admin_staff_invite_cancel(business, invitation, reason): revoked, audited invitation_revoked.
# Both: businesses.manage and a two step sign in; the invitation must belong to the business named (TEN-3); owner
# invitations use their own flow; closed ones are refused; a reason of 5 to 300 characters.
# Checks: before; applies, twice; wrong roles (support with businesses.view, the business's own owner and admin,
# signed out); two step; cross business; owner invitations; closed; reason; resend and cancel with their audit rows;
# limits; rollback twice keeps every invitation and audit row; drift refused.
# Isolated server only (tests/lib/build_live.sh); never production (QA-1). Nothing is emailed. Fake data (SEC-4).
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-${ZT_DB:-zella_staff_invite_manage}}
"$REPO/tests/lib/build_live.sh" "$DB" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
q() { "${P[@]}" -c "$1"; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_admin_staff_invite_manage.sql"; RB="$REPO/sql/rollback/zella_admin_staff_invite_manage_rollback.sql"
U=c9000000-0000-0000-0000-00000000000
. "$REPO/tests/lib/admin_as.sh"
RS='zella_admin_staff_invite_resend(uuid,uuid,text)'; CN='zella_admin_staff_invite_cancel(uuid,uuid,text)'
fns() { q "select count(*) from pg_proc where oid in (to_regprocedure('public.$RS'), to_regprocedure('public.$CN'))"; }
mds() { q "select md5(pg_get_functiondef('public.$RS'::regprocedure)) || md5(pg_get_functiondef('public.$CN'::regprocedure))"; }
# people: 1 a Zella Voice owner, 2 support (businesses.view), 3 operations (businesses.manage), 4 A's owner, 5 A's admin
q "insert into auth.users (id, email, invited_at) select id::uuid, email, now() from (values ('${U}1','owner@sim.test'), ('${U}2','support@sim.test'),
   ('${U}3','ops@sim.test'), ('${U}4','a-owner@sim.test'), ('${U}5','a-admin@sim.test')) v(id, email)" > /dev/null
q "insert into public.platform_admins (user_id, role) values ('${U}1','zella_owner'), ('${U}2','support_admin'), ('${U}3','platform_operations')" > /dev/null
q "delete from public.platform_role_permissions where role in ('support_admin','platform_operations');
   insert into public.platform_role_permissions (role, permission) values ('support_admin','businesses.view'), ('platform_operations','businesses.view'), ('platform_operations','businesses.manage')" > /dev/null
BA=$(q "insert into public.businesses (name) values ('Alpha Invites') returning id" | head -1)
BB=$(q "insert into public.businesses (name) values ('Beta Invites') returning id" | head -1)
BC=$(q "insert into public.businesses (name, cancelled_at) values ('Gone Invites', now()) returning id" | head -1)
q "insert into public.business_members (business_id, user_id, role, status) values ('$BA','${U}4','owner','active'), ('$BA','${U}5','admin','active')" > /dev/null
inv() { # business email role status [invited minutes ago] -> id
  q "insert into public.business_invitations (business_id, email, owner_name, invited_by, status, role, invited_at, expires_at)
     values ('$1', '$2', 'Test Person', '${U}4', '$4', '$3', now() - interval '${5:-60} minutes', now() + interval '1 day') returning id" | head -1; }
I_FAIL=$(inv "$BA" staff.failed@sim.test staff failed)
I_SENT=$(inv "$BA" staff.sent@sim.test manager sent)
I_JUST=$(inv "$BA" staff.just@sim.test viewer sent 2)
I_EXP=$(inv "$BA" staff.expired@sim.test staff expired)
I_ACC=$(inv "$BA" staff.accepted@sim.test staff accepted)
I_OWN=$(inv "$BA" owner.invite@sim.test owner pending)
I_B=$(inv "$BB" beta.staff@sim.test staff pending)
I_C=$(inv "$BC" gone.staff@sim.test staff pending)
I_OLD=$(inv "$BA" dup.person@sim.test staff expired)   # expired, then invited again (open): resending the old one would make two
I_NEW=$(inv "$BA" Dup.Person@sim.test staff pending)
# before the migration, a second open staff invitation for the same email can be written (the race the index closes)
q "insert into public.business_invitations (business_id, email, owner_name, invited_by, status, role, invited_at, expires_at)
   values ('$BA', 'DUP.person@sim.test', 'Copy', '${U}4', 'pending', 'staff', now(), now() + interval '1 day')" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *OPEN_DUPLICATES* ]] && [ "$(fns)" = 0 ] && ok "the migration stops when open duplicates exist, naming them, and changes nothing" || bad "duplicates not refused"
q "delete from public.business_invitations where owner_name = 'Copy'" > /dev/null
REASON='Owner asked by phone'
resend() { as "$1" "select public.zella_admin_staff_invite_resend('$2', '$3', '${4:-$REASON}') ->> 'status'" "${5:-aal2}"; }
cancel() { as "$1" "select public.zella_admin_staff_invite_cancel('$2', '$3', '${4:-$REASON}') ->> 'status'" "${5:-aal2}"; }
st() { q "select status from public.business_invitations where id = '$1'"; }

[ "$(fns)" = 0 ] && ok "before: a platform admin can't resend or cancel a staff invitation in the database (the gap)" || bad "before: $(fns)"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fns)" = 2 ] && ok "applies (two functions)" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
M1=$(mds)
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(mds)" = "$M1" ] && ok "applies again (idempotent)" || bad "second apply"

# wrong roles and callers (TEN-7)
for f in resend cancel; do
  [ "$($f 2 "$BA" "$I_FAIL")" = NOT_ALLOWED ] && ok "$f: support with businesses.view only is refused" || bad "$f: support"
  [ "$($f 4 "$BA" "$I_FAIL")" = NOT_ALLOWED ] && ok "$f: the business's own owner can't use the admin function" || bad "$f: member owner"
  [ "$($f 5 "$BA" "$I_FAIL")" = NOT_ALLOWED ] && ok "$f: the business's own admin can't use the admin function" || bad "$f: member admin"
  [ "$($f 3 "$BA" "$I_FAIL" "$REASON" aal1)" = MFA_REQUIRED ] && ok "$f: needs two step sign in" || bad "$f: aal1"
  [[ "$(anon "select public.zella_admin_staff_invite_$f('$BA', '$I_FAIL', '$REASON')")" == *"permission denied"* ]] && ok "$f: signed out callers can't run it" || bad "$f: anon"
  [ "$($f 3 "$BA" "$I_B")" = NOT_FOUND ] && [ "$(st "$I_B")" = pending ] && ok "$f: B's invitation can't be reached through A (cross business)" || bad "$f: cross business"
  [ "$($f 3 "$BA" "$I_OWN")" = OWNER_INVITE_NOT_HERE ] && ok "$f: an owner invitation uses the owner invitation flow" || bad "$f: owner invite"
  [ "$($f 3 "$BA" "$I_ACC")" = CLOSED ] && ok "$f: an accepted invitation is closed" || bad "$f: accepted"
  [ "$($f 3 "$BA" "$I_FAIL" "no")" = REASON_REQUIRED ] && ok "$f: a reason is required" || bad "$f: reason"
  [ "$($f 3 "$BC" "$I_C")" = BUSINESS_CLOSED ] && ok "$f: a cancelled business's invitation is refused" || bad "$f: closed business"
done
[ "$(q "select count(*) from public.audit_logs where action in ('staff_invitation.resend_requested', 'invitation_revoked')")" = 0 ] \
  && [ "$(st "$I_FAIL")" = failed ] && ok "nothing refused changed or was recorded" || bad "refusal side effects"

# resend
[ "$(resend 3 "$BA" "$I_JUST")" = RESEND_TOO_SOON ] && ok "resend: 10 minutes after an email went out, it waits (as the business app)" || bad "too soon"
# a send in flight (owner decision 4 Dec 2026): the claim the gate takes holds Send again off until it ends or lapses
q "update public.business_invitations set send_claim = gen_random_uuid(), send_claim_until = now() + interval '2 minutes' where id = '$I_FAIL'" > /dev/null
[ "$(resend 3 "$BA" "$I_FAIL")" = SEND_IN_PROGRESS ] && [ "$(st "$I_FAIL")" = failed ] && ok "resend: refused while a send of it is in flight" || bad "in flight resend"
q "update public.business_invitations set send_claim_until = now() - interval '1 second' where id = '$I_FAIL'" > /dev/null
[ "$(resend 3 "$BA" "$I_FAIL")" = pending ] && [ "$(q "select status || '|' || (expires_at > now() + interval '13 days')::text || '|' || coalesce(last_error, '-') from public.business_invitations where id = '$I_FAIL'")" = "pending|true|-" ] \
  && ok "resend: a failed invitation is pending again for 14 days, its error cleared" || bad "resend failed"
[ "$(resend 1 "$BA" "$I_EXP")" = pending ] && ok "resend: a Zella Voice owner reopens an expired invitation" || bad "resend expired"
[ "$(q "select count(*) from public.audit_logs where action = 'staff_invitation.resend_requested' and business_id = '$BA' and entity_id = '$I_FAIL' and user_id = '${U}3'
       and new_data ->> 'reason' = '$REASON' and new_data ->> 'by' = 'platform_admin' and old_data ->> 'status' = 'failed' and new_data ->> 'status' = 'pending'")" = 1 ] \
  && ok "resend: audited with the status before, the reason and who" || bad "resend audit"
[ "$(q "select count(*) from public.audit_logs where action = 'staff_invitation.resend_requested' and business_id = '$BB'")" = 0 ] && ok "resend: nothing shows on B's activity" || bad "B audit"
# fill this hour's shared counter (zella_rate_limit: rate_limits, one row per key and window)
q "insert into public.rate_limits (key, window_start, hits) values ('invite:business:$BA:h', to_timestamp(floor(extract(epoch from now()) / 3600) * 3600), 20)
   on conflict (key, window_start) do update set hits = 20" > /dev/null
[ "$(resend 3 "$BA" "$I_SENT")" = TOO_MANY_INVITES ] && ok "resend: the business's shared invitation limit applies" || bad "limit: $(resend 3 "$BA" "$I_SENT")"

# an expired invitation next to a newer open one for the same email (any case) is not reopened
[ "$(resend 3 "$BA" "$I_OLD")" = ALREADY_INVITED ] && [ "$(st "$I_OLD")" = expired ] && ok "resend: an expired invitation isn't reopened next to a newer open one" || bad "duplicate resend"
[[ "$(q "insert into public.business_invitations (business_id, email, owner_name, invited_by, status, role, invited_at, expires_at)
       values ('$BA', 'dup.PERSON@sim.test', 'Race', '${U}4', 'pending', 'staff', now(), now() + interval '1 day')" 2>&1)" == *business_invitations_one_open_staff* ]] \
  && ok "a second open staff invitation for one email can't be written at all (unique index, any case)" || bad "index missing"

# cancel
[ "$(cancel 3 "$BA" "$I_SENT")" = revoked ] && [ "$(st "$I_SENT")" = revoked ] && ok "cancel: a sent invitation is revoked" || bad "cancel"
[ "$(q "select count(*) from public.audit_logs where action = 'invitation_revoked' and business_id = '$BA' and entity_id = '$I_SENT' and user_id = '${U}3'
       and new_data ->> 'reason' = '$REASON' and new_data ->> 'by' = 'platform_admin' and old_data ->> 'status' = 'sent'")" = 1 ] && ok "cancel: audited with the status before, the reason and who" || bad "cancel audit"
[ "$(cancel 3 "$BA" "$I_SENT")" = CLOSED ] && [ "$(resend 3 "$BA" "$I_SENT")" = CLOSED ] && ok "a revoked invitation can't be canceled or resent again" || bad "after revoke"
[ "$(st "$I_B")$(st "$I_C")" = pendingpending ] && ok "other businesses' invitations are untouched" || bad "others changed"

# rollback, twice
ROWS=$(q "select count(*) || '/' || count(*) filter (where status = 'revoked') from public.business_invitations")
AUD=$(q "select count(*) from public.audit_logs where action in ('staff_invitation.resend_requested', 'invitation_revoked')")
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fns)" = 0 ] && [ "$(q "select count(*) from pg_indexes where indexname = 'business_invitations_one_open_staff'")" = 0 ] && ok "rollback removes both functions and the index" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fns)" = 0 ] && ok "rollback runs twice" || bad "second rollback"
[ "$(q "select count(*) || '/' || count(*) filter (where status = 'revoked') from public.business_invitations")" = "$ROWS" ] \
  && [ "$(q "select count(*) from public.audit_logs where action in ('staff_invitation.resend_requested', 'invitation_revoked')")" = "$AUD" ] && ok "rollback keeps every invitation and audit row" || bad "rollback rows"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(mds)" = "$M1" ] && ok "applies again after the rollback" || bad "re-apply"
q "do \$\$ begin execute replace(pg_get_functiondef('public.$CN'::regprocedure), 'begin', 'begin  '); end \$\$" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "a changed function stops the migration" || bad "migration drift"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && ok "a changed function stops the rollback" || bad "rollback drift"
echo "$fails failed"; [ "$fails" = 0 ]
