#!/usr/bin/env bash
# Changing a member's role from the admin business page (#169 rebuild R7, docs/admin/PR169_REBUILD_PLAN.md item 6;
# owner decision D-115; TEN-9, TEN-7, SEC-7, SEC-18, DB-13), sql/zella_admin_member_role.sql.
# Checks: before (no function); refuses repeatable read; applies, twice; who may (businesses.manage only; support, read
# only, a business's own owner, signed in and signed out refused); input (a role outside admin, manager, staff and
# viewer, owner included, refused; a reason of 10 to 300 characters); an owner is never changed here (D-115); only from
# the role the page showed (STALE); NO_CHANGE; unknown business or member; another business's member refused (TEN-7);
# the change and its audit row in one transaction, with the role before and the reason; a suspended member keeps their
# status; rollback exact and twice, keeping every row; drift refused.
# Isolated server only (tests/lib/aiphone_fixtures.sh); never production (QA-1). Made up data only (SEC-4).
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; DB=${DB:-zr7_memberrole_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "${ZPG_HOST:-/var/lib/postgresql/zella-sec}" "${ZPG_PORT:-55433}" "$DB" || exit 1   # its own database: never another server's, never the shared template
. "$REPO/tests/lib/own_state.sh" zella_admin_member_role   # applied (sql/MANIFEST): the state before it, then production now
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB with (force)" > /dev/null 2>&1' EXIT
# the file is applied on production (8 Dec 2026, sql/MANIFEST): the base is production just before it
. "$REPO/tests/lib/aiphone_fixtures.sh"
F="$REPO/sql/zella_admin_member_role.sql"; RB="$REPO/sql/rollback/zella_admin_member_role_rollback.sql"
SIG='zella_admin_member_set_role(uuid,uuid,uuid,text,text,text)'
fns() { q "select count(*) from pg_proc where proname = 'zella_admin_member_set_role'"; }
O=${U}a; AD=${U}b; ST=${U}c; SU=${U}d; OB=${U}e
q "insert into auth.users (id, email, invited_at) values ('$O','o@members.test',now()), ('$AD','a@members.test',now()), ('$ST','s@members.test',now()),
     ('$SU','su@members.test',now()), ('$OB','ob@members.test',now());
   insert into public.business_members (business_id, user_id, role, status) values ('$A','$O','owner','active'), ('$A','$AD','admin','active'),
     ('$A','$ST','staff','active'), ('$A','$SU','staff','suspended'), ('$B','$OB','staff','active')" > /dev/null || { bad "member fixtures"; finish; exit 1; }
role() { q "select role || '/' || status from public.business_members where business_id = '${2:-$A}' and user_id = '$1'"; }
set_role() { # actor business user role expected [reason]
  srv "select public.zella_admin_member_set_role('$1', '$2', '$3', '$4', '$5', '${6:-The owner asked us on the phone}') ->> 'role'"; }

if ! zown_now; then
[ "$(fns)" = 0 ] && ok "before: an admin can't change a member's role" || bad "before"
[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(fns)" = 0 ] \
  && ok "refuses to run at repeatable read, changing nothing" || bad "isolation"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fns)" = 1 ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
M1=$(q "select md5(pg_get_functiondef('public.$SIG'::regprocedure))")
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(q "select md5(pg_get_functiondef('public.$SIG'::regprocedure))")" = "$M1" ] && ok "applies again with no change" || bad "second apply"
fi
# who may
[ "$(set_role "${U}4" "$A" "$ST" manager staff)" = NOT_ALLOWED ] && ok "support (no businesses.manage) can't" || bad "support"
[ "$(set_role "${U}5" "$A" "$ST" manager staff)" = NOT_ALLOWED ] && ok "a read only admin can't" || bad "read only"
[ "$(set_role "$O" "$A" "$ST" manager staff)" = NOT_ALLOWED ] && ok "the business's own owner can't use the admin path (no platform role)" || bad "member"
[ "$(srv "select public.zella_admin_member_set_role(null, '$A', '$ST', 'manager', 'staff', 'The owner asked us on the phone')")" = NOT_ALLOWED ] && ok "no actor is refused (SEC-9)" || bad "null actor"
[[ "$("${P[@]}" -c "set role authenticated" -c "select public.zella_admin_member_set_role('${U}3', '$A', '$ST', 'manager', 'staff', 'The owner asked us')" 2>&1)" == *"permission denied"* ]] && ok "a signed in session can't run it (server only, SEC-7)" || bad "authenticated"
[[ "$("${P[@]}" -c "set role anon" -c "select public.zella_admin_member_set_role('${U}3', '$A', '$ST', 'manager', 'staff', 'The owner asked us')" 2>&1)" == *"permission denied"* ]] && ok "signed out callers can't run it" || bad "anon"

# input and the owner rule (D-115)
[ "$(set_role "${U}3" "$A" "$ST" owner staff)" = OWNER_NOT_HERE ] && [ "$(role "$ST")" = staff/active ] && ok "nobody is made an owner here (D-115)" || bad "make owner"
[ "$(set_role "${U}3" "$A" "$O" manager owner)" = OWNER_NOT_HERE ] && [ "$(role "$O")" = owner/active ] && ok "an owner's role is never changed here (D-115)" || bad "change owner"
# L2 (owner, 5 Dec 2026): only the business owner makes someone an Admin (REQ-LC-06); from here at most Manager
[ "$(set_role "${U}3" "$A" "$ST" admin staff)" = ADMIN_OWNER_ONLY ] && [ "$(role "$ST")" = staff/active ] && ok "nobody is made an Admin from the admin path (REQ-LC-06, L2)" || bad "make admin"
[ "$(srv "select public.zella_admin_member_set_role('${U}1', '$A', '$ST', 'admin', 'staff', 'The owner asked us on the phone')")" = ADMIN_OWNER_ONLY ] && ok "not even by a Zella Voice owner" || bad "owner make admin"
[ "$(set_role "${U}3" "$A" "$ST" boss staff)" = BAD_ROLE ] && ok "an unknown role is refused" || bad "bad role"
[ "$(set_role "${U}3" "$A" "$ST" manager staff short)" = REASON_REQUIRED ] && ok "a reason under 10 characters is refused" || bad "short reason"
[ "$(set_role "${U}3" "$A" "$ST" manager staff "$(printf 'x%.0s' $(seq 301))")" = REASON_REQUIRED ] && ok "a reason over 300 characters is refused" || bad "long reason"
[ "$(set_role "${U}3" ca000000-0000-0000-0000-0000000000ff "$ST" manager staff)" = NOT_FOUND ] && ok "an unknown business is NOT_FOUND" || bad "unknown business"
[ "$(set_role "${U}3" "$A" "$OB" manager staff)" = NOT_MEMBER ] && [ "$(role "$OB" "$B")" = staff/active ] && ok "another business's member is refused and unchanged (TEN-7)" || bad "cross business"
[ "$(set_role "${U}3" "$A" "$ST" manager admin)" = STALE ] && [ "$(role "$ST")" = staff/active ] && ok "only from the role the page showed (STALE)" || bad "stale"
[ "$(set_role "${U}3" "$A" "$ST" staff staff)" = NO_CHANGE ] && ok "the same role again is NO_CHANGE" || bad "no change"

[ "$(q "select count(*) from public.staff_notifications where kind = 'member_role_changed_by_zella_voice'")" = 0 ] && ok "a refused change tells nobody" || bad "notice on refusal"

# CodeAnt (#697): a member who isn't active with an open invitation to the same business would get the invitation's
# role back when they accept it (the accept upsert), silently undoing the change, so the change is refused until the
# invitation is closed. An active member's or a closed or expired invitation doesn't block it.
OI=${U}f
q "insert into auth.users (id, email, invited_at) values ('$OI','oi@members.test',now());
   insert into public.business_members (business_id, user_id, role, status) values ('$A','$OI','staff','suspended');
   insert into public.business_invitations (business_id, email, owner_name, invited_by, status, auth_user_id, role, expires_at)
     values ('$A','oi@members.test','Oi Test','${U}1','sent','$OI','staff', now() + interval '7 days')" > /dev/null || bad "open invitation fixture"
[ "$(set_role "${U}3" "$A" "$OI" manager staff)" = OPEN_INVITATION ] && [ "$(role "$OI")" = staff/suspended ] \
  && [ "$(q "select count(*) from public.audit_logs where action = 'member.role_changed' and new_data ->> 'user_id' = '$OI'")" = 0 ] \
  && ok "an open invitation to a member who isn't active blocks the change (it would undo it), nothing written" || bad "open invitation: $(role "$OI")"
# CodeAnt on #697 (round 15:50) said accepting never overwrites the role (ON CONFLICT DO NOTHING in
# zella_staff_invite_binding.sql). Production's acceptance is zella_accept_staff_invitations_v2
# (zella_invitation_hardening.sql, applied; the app calls it at sign in), which brings a member who isn't active back
# with the invitation's role. Proved here on another member, so the guard above is needed:
OJ=${U}9
q "insert into auth.users (id, email, invited_at) values ('$OJ','oj@members.test',now());
   insert into public.business_members (business_id, user_id, role, status) values ('$A','$OJ','viewer','suspended');
   insert into public.business_invitations (business_id, email, owner_name, invited_by, status, auth_user_id, role, expires_at)
     values ('$A','oj@members.test','Oj Test','${U}1','sent','$OJ','manager', now() + interval '7 days');
   insert into auth.identities (user_id, provider, email, identity_data) values ('$OJ', 'email', 'oj@members.test', '{\"email\":\"oj@members.test\",\"email_verified\":true}');
   insert into auth.sessions (id, user_id) values ('${U}8', '$OJ')" > /dev/null || bad "acceptance fixture"
# a session that signed in by an emailed code (zella_session_proved_email)
"${P[@]}" -c "select set_config('request.jwt.claims', '{\"sub\":\"$OJ\",\"role\":\"authenticated\",\"email\":\"oj@members.test\",\"session_id\":\"${U}8\",\"amr\":[{\"method\":\"otp\"}]}', false)" \
  -c "set role authenticated" -c "select public.zella_accept_staff_invitations_v2()" > /dev/null 2>&1
[ "$(role "$OJ")" = manager/active ] && ok "accepting an open invitation gives a member who isn't active the invitation's role (why the guard is needed)" \
  || bad "acceptance overwrite: $(role "$OJ")"
q "update public.business_invitations set expires_at = now() - interval '1 minute' where auth_user_id = '$OI'" > /dev/null
[ "$(set_role "${U}3" "$A" "$OI" viewer staff)" = viewer ] && ok "an expired invitation doesn't block it" || bad "expired invitation"
q "update public.business_invitations set expires_at = now() + interval '7 days', status = 'revoked' where auth_user_id = '$OI'" > /dev/null
[ "$(set_role "${U}3" "$A" "$OI" staff viewer)" = staff ] && ok "a canceled invitation doesn't block it" || bad "revoked invitation"
q "update public.business_invitations set status = 'sent' where auth_user_id = '$OI'; update public.business_members set status = 'active' where user_id = '$OI'" > /dev/null
[ "$(set_role "${U}3" "$A" "$OI" manager staff)" = manager ] && ok "an active member's open invitation doesn't block it (accepting never changes an active member)" || bad "active open invitation"

# the change
[ "$(set_role "${U}3" "$A" "$ST" manager staff)" = manager ] && [ "$(role "$ST")" = manager/active ] && ok "staff becomes manager" || bad "change: $(role "$ST")"
[ "$(q "select count(*) from public.audit_logs where action = 'member.role_changed' and business_id = '$A' and user_id = '${U}3'
       and old_data ->> 'role' = 'staff' and new_data ->> 'role' = 'manager' and new_data ->> 'user_id' = '$ST' and new_data ->> 'reason' = 'The owner asked us on the phone'")" = 1 ] \
  && ok "audited once on that business with the role before and the reason (DB-13)" || bad "audit"
# L1 (owner, 5 Dec 2026): the business's owners are always told, in the app, one notification each (as D-151), naming
# no person and no email address (UX-24); a refused change tells nobody
[ "$(q "select count(*) || '/' || min(user_id::text) || '/' || min(severity) || '/' || min(entity_id::text) from public.staff_notifications where business_id = '$A' and kind = 'member_role_changed_by_zella_voice' and entity_id = '$ST'")" = "1/$O/info/$ST" ] \
  && ok "the business's owner is told in the app, once (L1)" || bad "owner notice: $(q "select count(*) from public.staff_notifications where kind = 'member_role_changed_by_zella_voice'")"
[ "$(q "select title || ' | ' || body from public.staff_notifications where business_id = '$A' and kind = 'member_role_changed_by_zella_voice' and entity_id = '$ST'")" = "Zella Voice changed a role on your team | A Zella Voice admin changed a team member's role from Staff to Manager. Open Team access to see who." ] \
  && ok "the notice says what changed in plain words, with no name or email address (UX-24)" || bad "notice words: $(q "select body from public.staff_notifications where kind = 'member_role_changed_by_zella_voice'")"
[ "$(q "select count(*) from public.staff_notifications where business_id <> '$A' and kind = 'member_role_changed_by_zella_voice'")" = 0 ] \
  && ok "only that business's owners are told (TEN-1)" || bad "notice other business"
# owner, 5 Dec 2026: only the business owner changes an Admin's role, down included
[ "$(set_role "${U}3" "$A" "$AD" viewer admin)" = ADMIN_OWNER_ONLY ] && [ "$(role "$AD")" = admin/active ] && ok "an Admin is never moved down from here (only the business owner changes an Admin)" || bad "admin to viewer"
[ "$(srv "select public.zella_admin_member_set_role('${U}1', '$A', '$AD', 'manager', 'admin', 'The owner asked us on the phone')")" = ADMIN_OWNER_ONLY ] && [ "$(role "$AD")" = admin/active ] && ok "not even by a Zella Voice owner" || bad "owner lowers admin"
[ "$(q "select count(*) from public.staff_notifications where kind = 'member_role_changed_by_zella_voice' and entity_id = '$AD'")" = 0 ] && ok "a refused Admin change tells nobody" || bad "admin notice"
[ "$(set_role "${U}3" "$A" "$SU" manager staff)" = manager ] && [ "$(role "$SU")" = manager/suspended ] && ok "a deactivated member's role changes and they stay deactivated" || bad "suspended"
[ "$(srv "select public.zella_admin_member_set_role('${U}1', '$A', '$ST', 'viewer', 'manager', 'The owner asked us by email') ->> 'before'")" = manager ] && ok "a Zella Voice owner can too; the answer names the role before" || bad "owner admin"

ROWS=$(q "select count(*) from public.business_members"); AUD=$(q "select count(*) from public.audit_logs where action = 'member.role_changed'")
if ! zown_now; then
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fns)" = 0 ] && ok "rollback removes the function" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fns)" = 0 ] && ok "rollback runs twice" || bad "second rollback"
[ "$(q "select count(*) from public.business_members")" = "$ROWS" ] && [ "$(q "select count(*) from public.audit_logs where action = 'member.role_changed'")" = "$AUD" ] && [ "$(role "$ST")" = viewer/active ] \
  && ok "rollback keeps every member, role and audit row" || bad "rollback rows"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(q "select md5(pg_get_functiondef('public.$SIG'::regprocedure))")" = "$M1" ] && ok "applies again after the rollback" || bad "re-apply"
q "do \$\$ begin execute replace(pg_get_functiondef('public.$SIG'::regprocedure), 'begin', 'begin  '); end \$\$" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "a changed function stops the migration" || bad "migration drift"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(fns)" = 1 ] && ok "a changed function stops the rollback, changing nothing" || bad "rollback drift"
fi
finish
