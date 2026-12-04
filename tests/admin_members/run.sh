#!/usr/bin/env bash
# Users from the admin's business page (sql/zella_admin_members.sql; run a business audit §2 #13).
#   zella_admin_member_set_role         change a member's role (owner > admin > manager > staff > viewer, TEN-9)
#   zella_admin_staff_invite            invite a staff login, bound to the email, expiring like the business app's
#   zella_admin_staff_invite_finalize   mark it sent once the email went out (the staff-invite logic, platform admin mode)
# Checks: wrong roles, two step sign in, cross-business members, the owner rules (only a Zella Voice owner creates or
# removes an owner; never the last one), STALE, the seat limit, audit rows with before and after (SEC-18, DB-13).
# Isolated server only (tests/lib/build_live.sh); never production (QA-1). No email is sent. Fake data only (SEC-4).
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zella_mgbe_members}
"$REPO/tests/lib/build_live.sh" "$DB" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
q() { "${P[@]}" -c "$1"; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_admin_members.sql"; RB="$REPO/sql/rollback/zella_admin_members_rollback.sql"
U=c9000000-0000-0000-0000-00000000000
. "$REPO/tests/lib/admin_as.sh"
fns() { q "select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname in ('zella_admin_member_set_role','zella_admin_staff_invite','zella_admin_staff_invite_finalize')"; }

# people: 1 a Zella Voice owner, 2 support with businesses.view only, 3 operations with businesses.manage,
# 4 A's owner, 5 A's staff member, 6 B's manager, 7 an account that will be invited, 8 A's second owner (later)
q "insert into auth.users (id, email, invited_at) select id::uuid, email, now() from (values ('${U}1','owner@members.test'), ('${U}2','support@members.test'),
   ('${U}3','ops@members.test'), ('${U}4','a-owner@members.test'), ('${U}5','a-staff@members.test'), ('${U}6','b-manager@members.test'),
   ('${U}7','new.person@members.test'), ('${U}8','a-owner2@members.test')) v(id, email)" > /dev/null
q "insert into public.platform_admins (user_id, role) values ('${U}1','zella_owner'), ('${U}2','support_admin'), ('${U}3','platform_operations')" > /dev/null
q "delete from public.platform_role_permissions where role in ('support_admin','platform_operations');
   insert into public.platform_role_permissions (role, permission) values ('support_admin','businesses.view'), ('platform_operations','businesses.view'), ('platform_operations','businesses.manage')" > /dev/null
BA=$(q "insert into public.businesses (name) values ('Alpha Members') returning id" | head -1)
BB=$(q "insert into public.businesses (name) values ('Beta Members') returning id" | head -1)
BC=$(q "insert into public.businesses (name, cancelled_at) values ('Gone Members', now()) returning id" | head -1)
q "insert into public.business_members (business_id, user_id, role, status) values ('$BA','${U}4','owner','active'), ('$BA','${U}5','staff','active'), ('$BB','${U}6','manager','active')" > /dev/null

[ "$(fns)" = 0 ] && ok "before: an admin can't change a member's role or invite staff in the database (the gap)" || bad "before: $(fns)"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fns)" = 3 ] && ok "applies (three functions)" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fns)" = 3 ] && ok "applies again (idempotent)" || bad "second apply"

# ---- role change: setrole <admin> <business> <user digit> <role> <expected> [reason] [aal]
setrole() { as "$1" "select public.zella_admin_member_set_role('$2', '${U}$3', '$4', '$5', '${6:-Owner asked by email}') ->> 'role'" "${7:-aal2}"; }
role() { q "select role from public.business_members where business_id = '$1' and user_id = '${U}$2'"; }
[ "$(setrole 2 $BA 5 manager staff)" = NOT_ALLOWED ] && ok "businesses.view can't change a role" || bad "view changed"
[ "$(setrole 4 $BA 5 manager staff)" = NOT_ALLOWED ] && ok "the business's own owner can't use the admin function" || bad "member changed"
[ "$(setrole 3 $BA 5 manager staff 'Owner asked by email' aal1)" = MFA_REQUIRED ] && ok "a role change needs two step sign in" || bad "aal1"
[[ "$(anon "select public.zella_admin_member_set_role('$BA', '${U}5', 'manager', 'staff', 'Owner asked by email')")" == *"permission denied"* ]] && ok "signed out callers can't run it" || bad "anon"
[ "$(setrole 3 $BA 5 boss staff)" = INVALID_ROLE ] && ok "an unknown role is refused" || bad "bad role"
[ "$(setrole 3 $BA 5 manager staff no)" = REASON_REQUIRED ] && ok "a reason is required" || bad "no reason"
[ "$(setrole 3 $BA 6 staff manager)" = NOT_FOUND ] && ok "B's manager can't be changed through A (cross-business)" || bad "cross business"
[ "$(setrole 3 $BA 5 manager admin)" = STALE ] && ok "a role that isn't the one the page showed is refused (STALE)" || bad "stale"
[ "$(setrole 3 $BA 5 staff staff)" = NO_CHANGE ] && ok "the same role is no change" || bad "no change"
[ "$(q "select count(*) from public.audit_logs where action = 'member.role_changed'")" = 0 ] && ok "nothing refused was recorded" || bad "audit after refusals"
[ "$(setrole 3 $BA 5 manager staff)" = manager ] && [ "$(role $BA 5)" = manager ] && ok "operations makes A's staff a manager" || bad "promote"
[ "$(q "select count(*) from public.audit_logs where action = 'member.role_changed' and business_id = '$BA' and user_id = '${U}3'
       and old_data ->> 'role' = 'staff' and new_data ->> 'role' = 'manager' and new_data ->> 'reason' = 'Owner asked by email' and new_data ->> 'member' = '${U}5'")" = 1 ] \
  && ok "the change is audited with before, after, the member and the reason" || bad "role audit"
[ "$(role $BB 6)" = manager ] && ok "B's member is untouched" || bad "B changed"
[ "$(setrole 3 $BA 5 owner manager)" = OWNER_CHANGE_NOT_ALLOWED ] && ok "operations can't make an owner" || bad "ops made owner"
[ "$(setrole 3 $BA 4 admin owner)" = OWNER_CHANGE_NOT_ALLOWED ] && ok "operations can't remove an owner" || bad "ops removed owner"
[ "$(setrole 1 $BA 4 admin owner)" = LAST_OWNER ] && ok "even a Zella Voice owner can't remove the last owner" || bad "last owner"
q "insert into public.business_members (business_id, user_id, role, status) values ('$BA','${U}8','owner','suspended')" > /dev/null
[ "$(setrole 1 $BA 4 admin owner)" = LAST_OWNER ] && ok "a suspended second owner doesn't count" || bad "suspended owner counted"
[ "$(setrole 1 $BA 8 admin owner)" = NOT_ACTIVE ] && ok "a suspended member's role isn't changed here" || bad "suspended changed"
[ "$(setrole 1 $BA 5 owner manager)" = owner ] && ok "a Zella Voice owner makes a second owner" || bad "zella owner promote"
[ "$(setrole 1 $BA 4 admin owner)" = admin ] && [ "$(role $BA 4)" = admin ] && ok "with another active owner, a Zella Voice owner moves the first to admin" || bad "demote owner"
[ "$(setrole 3 $BA 4 viewer admin)" = viewer ] && ok "operations moves an admin to viewer" || bad "admin to viewer"

# ---- invite: invite <admin> <business> <email> <role> [reason] [aal]
invite() { as "$1" "select public.zella_admin_staff_invite('$2', '$3', 'New Person', '$4', '${5:-Owner asked by phone}')::text" "${6:-aal2}"; }
[ "$(invite 2 $BA new.person@members.test staff)" = NOT_ALLOWED ] && ok "businesses.view can't invite" || bad "view invited"
[ "$(invite 6 $BA new.person@members.test staff)" = NOT_ALLOWED ] && ok "another business's member can't use it" || bad "member invited"
[ "$(invite 3 $BA new.person@members.test staff 'Owner asked by phone' aal1)" = MFA_REQUIRED ] && ok "inviting needs two step sign in" || bad "invite aal1"
[ "$(invite 3 $BA new.person@members.test owner)" = OWNER_INVITE_NOT_HERE ] && ok "an owner isn't invited here (the owner invitation does that)" || bad "owner invite"
[ "$(invite 3 $BA new.person@members.test chief)" = INVALID_ROLE ] && ok "an unknown role is refused" || bad "bad role"
[ "$(invite 3 $BA not-an-email staff)" = BAD_EMAIL ] && ok "a malformed email is refused" || bad "bad email"
[ "$(invite 3 $BA a-staff@members.test staff)" = ALREADY_A_MEMBER ] && ok "someone already on the team is refused" || bad "already member"
[ "$(invite 3 $BC new.person@members.test staff)" = BUSINESS_CLOSED ] && ok "a cancelled business is refused" || bad "cancelled"
[ "$(invite 3 $BA new.person@members.test staff x)" = REASON_REQUIRED ] && ok "a reason is required" || bad "invite reason"
I=$(invite 3 $BA " New.Person@Members.test " staff)
IID=$(echo "$I" | jq -r .id)
[ "$(echo "$I" | jq -r .email)" = new.person@members.test ] && [ "$(echo "$I" | jq -r .status)" = pending ] && ok "operations invites a staff login, bound to the email (lower case)" || bad "invite: $I"
[ "$(q "select (expires_at - created_at) = interval '14 days' and invited_by = '${U}3' and role = 'staff' from public.business_invitations where id = '$IID'")" = t ] \
  && ok "it expires in 14 days, like the business app's invitation" || bad "expiry"
[ "$(q "select count(*) from public.audit_logs where action = 'staff_invited' and entity_id = '$IID' and business_id = '$BA' and user_id = '${U}3'
       and new_data ->> 'role' = 'staff' and new_data ->> 'reason' = 'Owner asked by phone' and new_data ->> 'by' = 'platform_admin'")" = 1 ] && ok "the invitation is audited with the reason" || bad "invite audit"
[ "$(invite 3 $BA new.person@members.test staff)" = ALREADY_INVITED ] && ok "a second open invitation for the same email is refused" || bad "already invited"
B1=$(invite 3 $BB new.person@members.test viewer | jq -r .id); [[ "$B1" =~ ^[0-9a-f-]{36}$ ]] && ok "the same email may be invited to another business" || bad "cross invite: $B1"
# seats: B's plan allows 2; B has its manager and one open invitation
q "insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, minutes, texts, emails, team_seats, phone_numbers, locations, languages, idempotency_key, values_hash)
   values ('$BB', 1, 'base', 'monthly', 9900, 100, 100, 100, 2, 1, 1, array['en'], 'k-$BB', 'h-$BB');
   insert into public.subscriptions (business_id, status, billing_interval, provider, current_period_start, current_period_end)
   values ('$BB', 'active', 'monthly', 'manual', now() - interval '3 days', now() + interval '27 days')" > /dev/null
[ "$(invite 3 $BB third@members.test staff)" = TEAM_LIMIT_REACHED ] && ok "an invitation over the plan's seats is refused" || bad "seats"

# ---- finalize (after the email went out). Owner decision of 3 Dec 2026 (PR #169 review): server only. The edge calls
# it with the service key right after the gated sender sent the email, naming the admin it acts for (p_actor), which is
# checked again here by user id (the zella_setup_save_authorize pattern of PR #167). A signed in session can't call it.
# fin <actor digit> <invitation> <auth user digit>
srv() { "${P[@]}" -c "set role service_role" -c "$1" 2>&1 | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep . | head -1; }
fin() { srv "select public.zella_admin_staff_invite_finalize('${U}$1', '$2', '${U}$3', false)"; }
[[ "$(as 3 "select public.zella_admin_staff_invite_finalize('${U}3', '$IID', '${U}7', false)")" == permission* ]] \
  && [ "$(q "select status from public.business_invitations where id = '$IID'")" = pending ] && ok "a signed in admin can't mark an invitation sent (server only)" || bad "session finalize"
[[ "$(as 1 "select public.zella_admin_staff_invite_finalize('${U}1', '$IID', '${U}7', false)")" == permission* ]] && ok "not even a Zella Voice owner's session" || bad "owner session finalize"
[[ "$(anon "select public.zella_admin_staff_invite_finalize('${U}3', '$IID', '${U}7', false)")" == *"permission denied"* ]] && ok "signed out callers can't call it" || bad "anon finalize"
[ "$(q "select count(*) from pg_proc where proname = 'zella_admin_staff_invite_finalize' and pronamespace = 'public'::regnamespace")" = 1 ] \
  && [ "$(q "select has_function_privilege('authenticated', 'public.zella_admin_staff_invite_finalize(uuid,uuid,uuid,boolean)', 'execute')")" = f ] \
  && ok "one finalizer, not executable by signed in users" || bad "grants"
[ "$(fin 2 $IID 7)" = NOT_ALLOWED ] && ok "acting for businesses.view only is refused" || bad "view finalize"
[ "$(fin 4 $IID 7)" = NOT_ALLOWED ] && ok "acting for a business member (no platform role) is refused" || bad "member finalize"
[ "$(srv "select public.zella_admin_staff_invite_finalize(null, '$IID', '${U}7', false)")" = NOT_ALLOWED ] && ok "no actor is refused (fails closed)" || bad "null actor"
# "sent" only after a real send: while invitation emails are off the gated sender sends nothing, so nothing is sent
[ "$(fin 3 $IID 7)" = SWITCH_OFF ] && [ "$(q "select status from public.business_invitations where id = '$IID'")" = pending ] \
  && [ "$(q "select count(*) from public.audit_logs where action = 'staff_invitation.sent' and entity_id = '$IID'")" = 0 ] \
  && ok "while invitation emails are off (or the switch isn't there), nothing can be marked sent" || bad "switch off finalize"
q "insert into public.platform_settings (key, value) values ('auth_invite_emails_live', 'false') on conflict (key) do update set value = 'false'" > /dev/null
[ "$(fin 3 $IID 7)" = SWITCH_OFF ] && ok "with the switch off, still refused" || bad "switch false finalize"
q "update public.platform_settings set value = 'true' where key = 'auth_invite_emails_live'" > /dev/null
[ "$(fin 3 $IID 6)" = EMAIL_MISMATCH ] && ok "an account with another email can't take the invitation" || bad "email mismatch"
q "update public.business_invitations set invited_at = now() - interval '1 hour' where id = '$IID'" > /dev/null   # asked an hour ago, sent now
[ "$(fin 3 $IID 7)" = sent ] && [ "$(q "select status || ' ' || auth_user_id from public.business_invitations where id = '$IID'")" = "sent ${U}7" ] && ok "the invitation is sent and tied to the account that owns the email" || bad "finalize"
[ "$(q "select invited_at > now() - interval '1 minute' from public.business_invitations where id = '$IID'")" = t ] && ok "invited_at is the send time, so the 10 minute resend wait counts from the email (PR #169 review)" || bad "invited_at not reset"
[ "$(q "select count(*) from public.audit_logs where action = 'staff_invitation.sent' and entity_id = '$IID' and user_id = '${U}3'")" = 1 ] && ok "sending is audited, by the admin it acted for" || bad "sent audit"
OWN=$(q "insert into public.business_invitations (business_id, email, owner_name, invited_by, role, expires_at) values ('$BA', 'boss@members.test', 'Boss', '${U}1', 'owner', now() + interval '7 days') returning id" | head -1)
[ "$(fin 1 $OWN 7)" = NOT_ALLOWED ] && ok "an owner invitation isn't finished here" || bad "owner finalize"
q "update public.business_invitations set expires_at = now() - interval '1 minute' where id = '$B1'" > /dev/null
[ "$(fin 1 $B1 7)" = EXPIRED ] && ok "an expired invitation is refused" || bad "expired"
q "update public.business_invitations set status = 'revoked' where id = '$B1'" > /dev/null
[ "$(fin 1 $B1 7)" = CLOSED ] && ok "a closed invitation is refused" || bad "closed"
[ "$(fin 1 c9000000-0000-0000-0000-0000000000ff 7)" = NOT_FOUND ] && ok "an unknown invitation is not found" || bad "unknown invitation"

# rollback
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fns)" = 0 ] && ok "rollback drops the three functions" || bad "rollback: $(fns) $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
[ "$(q "select count(*) from public.business_invitations where business_id in ('$BA','$BB')")" = 3 ] && [ "$(role $BA 5)" = owner ] && ok "rollback keeps every member and invitation as they are" || bad "rollback changed data"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fns)" = 0 ] && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fns)" = 3 ] && ok "applies again after the rollback" || bad "re-apply"
q "create or replace function public.zella_admin_staff_invite_finalize(p_actor uuid, p_invitation_id uuid, p_auth_user_id uuid, p_existing_account boolean) returns text language sql as \$\$ select 'x' \$\$" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "a changed function stops the migration" || bad "migration drift"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(fns)" = 3 ] && ok "a changed function stops the rollback, nothing dropped" || bad "rollback drift"

echo "$fails failed"; [ "$fails" = 0 ]
