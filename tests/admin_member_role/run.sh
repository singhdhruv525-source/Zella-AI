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
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; DB=${DB:-zr7_memberrole}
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

[ "$(fns)" = 0 ] && ok "before: an admin can't change a member's role" || bad "before"
[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(fns)" = 0 ] \
  && ok "refuses to run at repeatable read, changing nothing" || bad "isolation"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fns)" = 1 ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
M1=$(q "select md5(pg_get_functiondef('public.$SIG'::regprocedure))")
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(q "select md5(pg_get_functiondef('public.$SIG'::regprocedure))")" = "$M1" ] && ok "applies again with no change" || bad "second apply"

# who may
[ "$(set_role "${U}4" "$A" "$ST" manager staff)" = NOT_ALLOWED ] && ok "support (no businesses.manage) can't" || bad "support"
[ "$(set_role "${U}5" "$A" "$ST" manager staff)" = NOT_ALLOWED ] && ok "a read only admin can't" || bad "read only"
[ "$(set_role "$O" "$A" "$ST" manager staff)" = NOT_ALLOWED ] && ok "the business's own owner can't use the admin path (no platform role)" || bad "member"
[ "$(srv "select public.zella_admin_member_set_role(null, '$A', '$ST', 'manager', 'staff', 'The owner asked us on the phone')")" = NOT_ALLOWED ] && ok "no actor is refused (SEC-9)" || bad "null actor"
[[ "$("${P[@]}" -c "set role authenticated" -c "select public.zella_admin_member_set_role('${U}3', '$A', '$ST', 'manager', 'staff', 'The owner asked us')" 2>&1)" == *"permission denied"* ]] && ok "a signed in session can't run it (server only, SEC-7)" || bad "authenticated"
[[ "$("${P[@]}" -c "set role anon" -c "select public.zella_admin_member_set_role('${U}3', '$A', '$ST', 'manager', 'staff', 'The owner asked us')" 2>&1)" == *"permission denied"* ]] && ok "signed out callers can't run it" || bad "anon"

# input and the owner rule (D-115)
[ "$(set_role "${U}3" "$A" "$ST" owner staff)" = OWNER_NOT_HERE ] && [ "$(role "$ST")" = staff/active ] && ok "nobody is made an owner here (D-115)" || bad "make owner"
[ "$(set_role "${U}3" "$A" "$O" admin owner)" = OWNER_NOT_HERE ] && [ "$(role "$O")" = owner/active ] && ok "an owner's role is never changed here (D-115)" || bad "change owner"
[ "$(set_role "${U}3" "$A" "$ST" boss staff)" = BAD_ROLE ] && ok "an unknown role is refused" || bad "bad role"
[ "$(set_role "${U}3" "$A" "$ST" manager staff short)" = REASON_REQUIRED ] && ok "a reason under 10 characters is refused" || bad "short reason"
[ "$(set_role "${U}3" "$A" "$ST" manager staff "$(printf 'x%.0s' $(seq 301))")" = REASON_REQUIRED ] && ok "a reason over 300 characters is refused" || bad "long reason"
[ "$(set_role "${U}3" ca000000-0000-0000-0000-0000000000ff "$ST" manager staff)" = NOT_FOUND ] && ok "an unknown business is NOT_FOUND" || bad "unknown business"
[ "$(set_role "${U}3" "$A" "$OB" manager staff)" = NOT_MEMBER ] && [ "$(role "$OB" "$B")" = staff/active ] && ok "another business's member is refused and unchanged (TEN-7)" || bad "cross business"
[ "$(set_role "${U}3" "$A" "$ST" manager admin)" = STALE ] && [ "$(role "$ST")" = staff/active ] && ok "only from the role the page showed (STALE)" || bad "stale"
[ "$(set_role "${U}3" "$A" "$ST" staff staff)" = NO_CHANGE ] && ok "the same role again is NO_CHANGE" || bad "no change"

# the change
[ "$(set_role "${U}3" "$A" "$ST" manager staff)" = manager ] && [ "$(role "$ST")" = manager/active ] && ok "staff becomes manager" || bad "change: $(role "$ST")"
[ "$(q "select count(*) from public.audit_logs where action = 'member.role_changed' and business_id = '$A' and user_id = '${U}3'
       and old_data ->> 'role' = 'staff' and new_data ->> 'role' = 'manager' and new_data ->> 'user_id' = '$ST' and new_data ->> 'reason' = 'The owner asked us on the phone'")" = 1 ] \
  && ok "audited once on that business with the role before and the reason (DB-13)" || bad "audit"
[ "$(set_role "${U}3" "$A" "$AD" viewer admin)" = viewer ] && [ "$(role "$AD")" = viewer/active ] && ok "an admin can be made a viewer" || bad "admin to viewer"
[ "$(set_role "${U}3" "$A" "$SU" admin staff)" = admin ] && [ "$(role "$SU")" = admin/suspended ] && ok "a deactivated member's role changes and they stay deactivated" || bad "suspended"
[ "$(srv "select public.zella_admin_member_set_role('${U}1', '$A', '$AD', 'staff', 'viewer', 'The owner asked us by email') ->> 'before'")" = viewer ] && ok "a Zella Voice owner can too; the answer names the role before" || bad "owner admin"

ROWS=$(q "select count(*) from public.business_members"); AUD=$(q "select count(*) from public.audit_logs where action = 'member.role_changed'")
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fns)" = 0 ] && ok "rollback removes the function" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fns)" = 0 ] && ok "rollback runs twice" || bad "second rollback"
[ "$(q "select count(*) from public.business_members")" = "$ROWS" ] && [ "$(q "select count(*) from public.audit_logs where action = 'member.role_changed'")" = "$AUD" ] && [ "$(role "$ST")" = manager/active ] \
  && ok "rollback keeps every member, role and audit row" || bad "rollback rows"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(q "select md5(pg_get_functiondef('public.$SIG'::regprocedure))")" = "$M1" ] && ok "applies again after the rollback" || bad "re-apply"
q "do \$\$ begin execute replace(pg_get_functiondef('public.$SIG'::regprocedure), 'begin', 'begin  '); end \$\$" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "a changed function stops the migration" || bad "migration drift"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(fns)" = 1 ] && ok "a changed function stops the rollback, changing nothing" || bad "rollback drift"
finish
