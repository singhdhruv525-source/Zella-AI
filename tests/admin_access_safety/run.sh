#!/usr/bin/env bash
# sql/zella_admin_access_safety.sql on an ISOLATED copy of production's schema (tests/lib/build_live.sh), never
# production (QA-1). Made up people only (SEC-4). Checks: before, a new admin defaults to Super admin and one owner can
# grant the owner role and change the matrix alone (the gap); applies, again, rolls back, again, applies again; a new
# admin defaults to read only; the API roles can't grant the owner role, Super admin or an approver straight into the
# table, nor change the matrix; zella_admin_access_set (owner only, never their own account, Super admin needs a reason
# that reaches the audit, never the owner role, STALE); requests for a second person: the requester, the person it is
# about and a non approver are refused, an owner or an approving admin applies it in the same transaction, rejecting
# needs a reason, expiry, cancel; grants; the rollback refuses while anything would be lost, then removes it all.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
. "$REPO/tests/lib/own_state.sh" zella_admin_access_safety   # applied (sql/MANIFEST): the state before it, then production now
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zella_fixc_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "${ZPG_HOST:-/var/lib/postgresql/zella-sec}" "${ZPG_PORT:-55433}" "$DB" || exit 1   # its own database: never another server's, never the shared template
# sql/zella_admin_access_safety.sql is applied on production (sql/MANIFEST), and later files changed functions it guards, so a
# build of production now refuses it (VERSION_MISMATCH): it is applied only on the state just before it.
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB with (force)" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
F="$REPO/sql/zella_admin_access_safety.sql"; RB="$REPO/sql/rollback/zella_admin_access_safety_rollback.sql"
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1"; }
# srv <sql>: as the server key (service_role); prints the result, or the error's first word
srv() { "${P[@]}" -c "set client_min_messages = warning" -c "set role service_role" -c "$1" 2>&1 | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | head -1; }
U=c7000000-0000-0000-0000-00000000000
# 1 owner, 2 second owner, 3 support admin, 4 read only admin, 5 new person, 6 approving admin (support admin + can_approve), 7 another new person
q "insert into auth.users (id, email, invited_at) values ('${U}1','owner1@access.test',now()), ('${U}2','owner2@access.test',now()),
   ('${U}3','support@access.test',now()), ('${U}4','readonly@access.test',now()), ('${U}5','new@access.test',now()), ('${U}6','approver@access.test',now()),
   ('${U}7','new2@access.test',now());
   insert into public.platform_admins (user_id, role) values ('${U}1','zella_owner'), ('${U}2','zella_owner'), ('${U}3','support_admin'), ('${U}4','read_only_admin'), ('${U}6','support_admin');
   delete from public.platform_role_permissions where role in ('support_admin', 'read_only_admin');
   insert into public.platform_role_permissions (role, permission) values ('support_admin','security.view'), ('read_only_admin','businesses.view')" > /dev/null || exit 1

if ! zown_now; then
# the gap
[ "$(q "select column_default from information_schema.columns where table_name = 'platform_admins' and column_name = 'role'")" = "'super_admin'::text" ] \
  && ok "before: a new admin defaults to Super admin (the gap)" || bad "before: default"
v=$(srv "begin; insert into public.platform_admins (user_id, role) values ('${U}5', 'zella_owner'); insert into public.platform_role_permissions (role, permission) values ('read_only_admin', 'billing.manage'); select 'alone'; rollback")
[ "$v" = "alone" ] && ok "before: the server key grants the owner role and changes the matrix alone (the gap)" || bad "before: $v"
fi
state() { q "select (select count(*) from pg_proc where proname in ('zella_actor_is_approver','zella_admin_access_guard','zella_role_permissions_guard','zella_admin_access_set',
  'zella_access_request','zella_access_decide','zella_access_cancel','zella_access_requests')) || '/' ||
  (select count(*) from information_schema.columns where table_name = 'platform_admins' and column_name = 'can_approve') || '/' ||
  (select column_default from information_schema.columns where table_name = 'platform_admins' and column_name = 'role')"; }
if ! zown_now; then
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = "8/1/'read_only_admin'::text" ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR) $(state)"; exit 1; }
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies again (idempotent)" || bad "second apply"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(state)" = "0/0/'super_admin'::text" ] && ok "rollback removes it and restores the default" || bad "rollback: $(state)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = "8/1/'read_only_admin'::text" ] && ok "applies again after the rollback" || bad "re-apply"
fi
# C2: read only by default
[ "$(srv "begin; insert into public.platform_admins (user_id) values ('${U}5') returning role; rollback")" = "read_only_admin" ] && ok "a new admin defaults to read only" || bad "default insert"
# guards on direct writes from the API roles
[ "$(srv "insert into public.platform_admins (user_id, role) values ('${U}5', 'zella_owner')")" = "SECOND_PERSON_REQUIRED" ] && ok "the server key can't add an owner directly" || bad "direct owner insert"
[ "$(srv "update public.platform_admins set role = 'zella_owner' where user_id = '${U}3'")" = "SECOND_PERSON_REQUIRED" ] && ok "nor make an admin an owner directly" || bad "direct owner update"
[ "$(srv "insert into public.platform_admins (user_id, role) values ('${U}5', 'super_admin')")" = "REASON_REQUIRED" ] && ok "nor add a Super admin without a reason" || bad "direct super"
[ "$(srv "update public.platform_admins set can_approve = true where user_id = '${U}3'")" = "OWNER_FUNCTION_REQUIRED" ] && ok "nor make an approving admin directly" || bad "direct approver"
[ "$(srv "insert into public.platform_role_permissions (role, permission) values ('read_only_admin', 'billing.manage')")" = "SECOND_PERSON_REQUIRED" ] && ok "nor add a permission to a role directly" || bad "direct matrix insert"
[ "$(srv "delete from public.platform_role_permissions where role = 'read_only_admin'")" = "SECOND_PERSON_REQUIRED" ] && ok "nor remove one" || bad "direct matrix delete"
[ "$(srv "begin; update public.platform_admins set role = 'billing_admin' where user_id = '${U}3'; select 'fine'; rollback")" = "fine" ] && ok "other role changes still work for the server (the owner function checks them)" || bad "plain role change"
if ! zown_now; then
[ "$(srv "begin; update public.platform_admins set role = 'support_admin' where user_id = '${U}1'; select 'demoted'; rollback")" = "demoted" ] && ok "removing the owner role isn't blocked by this guard (the last owner rule still applies)" || bad "demote"
else
  v=$(srv "begin; update public.platform_admins set role = 'support_admin' where user_id = '${U}1'; select 'demoted'; rollback")
  [ "$v" = OWNER_CHANGE_NEEDS_REQUEST ] && ok "an owner is never demoted without the other owner (D-80)" || bad "demote: $v"
fi

# zella_admin_access_set
set_() { srv "select public.zella_admin_access_set('$1', '$2', '$3', ${4:-true}, ${5:-null}, ${6:-null}, ${7:-null}, ${8:-null})${9:-}"; }
[ "$(set_ "${U}3" "${U}5" read_only_admin)" = "OWNER_REQUIRED" ] && ok "only an owner adds admins" || bad "non owner set"
[ "$(set_ "${U}1" "${U}1" read_only_admin)" = "OWN_ACCESS" ] && ok "never on their own account" || bad "own access"
[ "$(set_ "${U}1" "${U}5" zella_owner)" = "SECOND_PERSON_REQUIRED" ] && ok "the owner role is never granted alone" || bad "owner alone"
[ "$(set_ "${U}1" "${U}5" super_admin)" = "REASON_REQUIRED" ] && ok "Super admin needs a reason" || bad "super no reason"
[ "$(set_ "${U}1" "${U}5" super_admin true "'ok'")" = "REASON_REQUIRED" ] && ok "a reason of 3 characters at least" || bad "super short reason"
[ "$(set_ "${U}1" "${U}5" no_such_role)" = "INVALID_ADMIN_ROLE" ] && ok "an unknown role is refused" || bad "bad role"
[ "$(set_ "${U}1" "${U}5" read_only_admin true null null null null "->> 'created'")" = "true" ] && ok "an owner adds a read only admin" || bad "add read only"
[ "$(q "select role || '/' || is_active || '/' || can_approve || '/' || created_by from public.platform_admins where user_id = '${U}5'")" = "read_only_admin/true/false/${U}1" ] \
  && ok "stored as read only, active, not an approver, added by the owner" || bad "stored"
[ "$(set_ "${U}1" "${U}5" super_admin true "'Runs the billing launch'" null "'support_admin'" true)" = "STALE" ] && ok "STALE when the admin isn't the one the owner saw" || bad "stale"
v=$(set_ "${U}1" "${U}5" super_admin true "'Runs the billing launch'" null "'read_only_admin'" true "->> 'reason'")
[ "$v" = "Runs the billing launch" ] && ok "Super admin with a typed reason" || bad "super with reason: $v"
[ "$(q "select new_data ->> 'reason' from public.audit_logs where action = 'admin.super_admin_granted' and entity_id = '${U}5' and user_id = '${U}1'")" = "Runs the billing launch" ] \
  && ok "the reason is in the audit (admin.super_admin_granted, by the owner)" || bad "super audit"
[ "$(set_ "${U}1" "${U}5" super_admin true null null "'super_admin'" true "->> 'reason'")" = "" ] && ok "keeping an existing Super admin needs no new reason" || bad "super keep"
if ! zown_now; then
[ "$(set_ "${U}1" "${U}6" support_admin true null true null null "-> 'after' ->> 'can_approve'")" = "true" ] && ok "an owner makes an approving admin" || bad "approver set"
else
  # since sql/zella_platform_approvers.sql only the two owners approve: no admin is made an approver (AA1)
  [ "$(set_ "${U}1" "${U}6" support_admin true null true)" = PARTNER_FUNCTION_REQUIRED ] && ok "an owner can't make an approving admin any more: only the two owners approve" || bad "approver set"
fi
if ! zown_now; then
[ "$(q "select new_data ->> 'can_approve' from public.audit_logs where action = 'admin.approver_changed' and entity_id = '${U}6'")" = "true" ] && ok "audited (admin.approver_changed)" || bad "approver audit"
else
  [ "$(q "select count(*) from public.audit_logs where action = 'admin.approver_changed'")/$(q "select count(*) from public.platform_admins where can_approve")" = 0/0 ] && ok "the refusal changed nothing" || bad "approver audit"
fi

# requests for a second person
req() { srv "select public.zella_access_request('$1', '$2', ${3:-null}, ${4:-null}, ${5:-null}, ${6:-null})"; }
dec() { srv "select public.zella_access_decide('$1', '$2', $3, ${4:-null})${5:-}"; }
[ "$(req "${U}3" owner_role "'${U}4'" null null "'Second owner for holidays'")" = "OWNER_REQUIRED" ] && ok "only an owner asks" || bad "non owner request"
[ "$(req "${U}1" owner_role "'${U}4'")" = "REASON_REQUIRED" ] && ok "a request needs a reason" || bad "request reason"
[ "$(req "${U}1" owner_role "'${U}2'" null null "'Already an owner'")" = "ALREADY_OWNER" ] && ok "an owner can't be asked for again" || bad "already owner"
R1=$(req "${U}1" owner_role "'${U}4'" null null "'Second owner for holidays'")
[[ "$R1" =~ ^[0-9a-f-]{36}$ ]] && ok "an owner asks to make an admin an owner" || bad "owner request: $R1"
[ "$(req "${U}1" owner_role "'${U}4'" null null "'Again'")" = "REQUEST_OPEN" ] && ok "one open request per person" || bad "open twice"
[ "$(q "select role from public.platform_admins where user_id = '${U}4'")" = "read_only_admin" ] && ok "asking changes nothing yet" || bad "request applied early"
[ "$(dec "${U}1" "$R1" true)" = "OWN_REQUEST" ] && ok "the requester can't approve it" || bad "own approve"
[ "$(dec "${U}3" "$R1" true)" = "APPROVER_REQUIRED" ] && ok "an admin who isn't an approver can't" || bad "non approver"
[ "$(dec "${U}2" "$R1" false)" = "REASON_REQUIRED" ] && ok "rejecting needs a reason" || bad "reject reason"
[ "$(dec "${U}2" "$R1" true "'Agreed on the call'" "->> 'status'")" = "applied" ] && ok "a second owner approves it" || bad "approve"
[ "$(q "select role from public.platform_admins where user_id = '${U}4'")" = "zella_owner" ] && ok "and it is applied in the same step" || bad "not applied"
[ "$(q "select new_data ->> 'requested_by' from public.audit_logs where action = 'admin.access_approved' and entity_id = '${U}4' and user_id = '${U}2'")" = "${U}1" ] \
  && ok "audited with both people (admin.access_approved)" || bad "approve audit"
[ "$(dec "${U}2" "$R1" true)" = "NOT_REQUESTED" ] && ok "a decided request can't be decided again" || bad "decide twice"
# the person a request is about can't approve it, even when they are an approver
R2=$(req "${U}1" owner_role "'${U}6'" null null "'Approver becomes owner'")
if ! zown_now; then
[ "$(dec "${U}6" "$R2" true)" = "OWN_REQUEST" ] && ok "the person it's about can't approve their own promotion" || bad "self promotion"
else
  [ "$(dec "${U}6" "$R2" true)" = APPROVER_REQUIRED ] && ok "the person it's about can't approve their own promotion" || bad "self promotion"
fi
[ "$(dec "${U}2" "$R2" false "'Not this quarter'" "->> 'status'")" = "rejected" ] && ok "another owner rejects it with a reason" || bad "reject"
[ "$(q "select role from public.platform_admins where user_id = '${U}6'")" = "support_admin" ] && ok "a rejected request changes nothing" || bad "rejected applied"
# the permission matrix
[ "$(req "${U}1" role_permissions null "'read_only_admin'" "array['businesses.view','admins.manage']" "'Try'")" = "INVALID_PERMISSION" ] && ok "an owner only permission can't be given to a role" || bad "owner perm"
[ "$(req "${U}1" role_permissions null "'read_only_admin'" "array['Bad Perm']" "'Try'")" = "INVALID_PERMISSION" ] && ok "a malformed permission is refused" || bad "bad perm"
[ "$(req "${U}1" role_permissions null "'zella_owner'" "array['businesses.view']" "'Try'")" = "INVALID_ROLE" ] && ok "only restricted roles have a matrix" || bad "fixed role"
[ "$(req "${U}1" role_permissions null "'read_only_admin'" "array['businesses.view']" "'Same'")" = "UNCHANGED" ] && ok "a request that changes nothing is refused" || bad "unchanged"
R3=$(req "${U}1" role_permissions null "'read_only_admin'" "array['businesses.view','audit.view','audit.view']" "'Auditors read the log'")
if ! zown_now; then
[ "$(dec "${U}6" "$R3" true "'Fine'" "->> 'status'")" = "applied" ] && ok "an approving admin approves a matrix change (R1)" || bad "matrix approve"
else
  [ "$(dec "${U}6" "$R3" true "'Fine'")" = APPROVER_REQUIRED ] && [ "$(dec "${U}2" "$R3" true "'Fine'" "->> 'status'")" = applied ] && ok "a matrix change is approved by the other owner, not by an admin" || bad "matrix approve"
fi
[ "$(q "select string_agg(permission, ',' order by permission) from public.platform_role_permissions where role = 'read_only_admin'")" = "audit.view,businesses.view" ] \
  && ok "the role now has exactly the requested permissions" || bad "matrix applied"
[ "$(q "select (old_data -> 'permissions')::text || ' ' || (new_data -> 'permissions')::text from public.audit_logs where action = 'admin.access_approved' and entity_type = 'platform_role'")" = '["businesses.view"] ["audit.view", "businesses.view"]' ] \
  && ok "before and after are in the audit" || bad "matrix audit"
# cancel and expiry
R4=$(req "${U}1" role_permissions null "'support_admin'" "array['security.view','support.manage']" "'Support answers tickets'")
[ "$(srv "select public.zella_access_cancel('${U}3', '$R4')")" = "NOT_ALLOWED" ] && ok "someone else's request can't be cancelled by a non owner" || bad "cancel other"
[ "$(srv "select public.zella_access_cancel(null, '$R4')")" = "NOT_ALLOWED" ] && ok "no actor can't cancel it either (fails closed)" || bad "cancel null actor"
[ "$(srv "select public.zella_access_cancel('${U}1', '$R4')")" = "cancelled" ] && ok "the requester cancels it" || bad "cancel"
R5=$(req "${U}1" role_permissions null "'support_admin'" "array['security.view','support.manage']" "'Again'")
q "update public.platform_access_requests set expires_at = now() - interval '1 minute' where id = '$R5'" > /dev/null
[ "$(dec "${U}2" "$R5" true "'Late'" "->> 'status'")" = "expired" ] && ok "after 7 days a request expires instead of applying" || bad "expiry"
[ "$(q "select count(*) from public.platform_role_permissions where role = 'support_admin' and permission = 'support.manage'")" = "0" ] && ok "an expired request changed nothing" || bad "expired applied"
# a request nobody decided in 7 days never blocks a new one (it is closed as expired first)
RX=$(req "${U}1" role_permissions null "'read_only_admin'" "array['businesses.view','calls.view']" "'Read calls too'")
q "update public.platform_access_requests set expires_at = now() - interval '1 minute' where id = '$RX'" > /dev/null
RY=$(req "${U}1" role_permissions null "'read_only_admin'" "array['businesses.view','calls.view']" "'Read calls too, again'")
[[ "$RY" =~ ^[0-9a-f-]{36}$ ]] && [ "$(q "select status from public.platform_access_requests where id = '$RX'")" = "expired" ] \
  && ok "an expired request is closed and a new one for the same role can be made" || bad "replace expired role request: $RY"
srv "select public.zella_access_cancel('${U}1', '$RY')" > /dev/null
RX=$(req "${U}1" owner_role "'${U}3'" null null "'Holiday cover'")
q "update public.platform_access_requests set expires_at = now() - interval '1 minute' where id = '$RX'" > /dev/null
RY=$(req "${U}1" owner_role "'${U}3'" null null "'Holiday cover, again'")
[[ "$RY" =~ ^[0-9a-f-]{36}$ ]] && [ "$(q "select status from public.platform_access_requests where id = '$RX'")" = "expired" ] \
  && ok "and the same for a new owner" || bad "replace expired owner request: $RY"
srv "select public.zella_access_cancel('${U}1', '$RY')" > /dev/null
v=$(srv "select (j ->> 'approver') || '/' || jsonb_array_length(j -> 'requests') || '/' || (select count(*) from jsonb_array_elements(j -> 'requests') e where e ? 'target_email' and not e ? 'requested_by') from public.zella_access_requests('${U}2') j")
[ "$v" = "true/9/9" ] && ok "the list has every request, for an approver, with emails and no ids for people" || bad "list: $v"
[ "$(srv "select (public.zella_access_requests('${U}7'))")" = "NOT_ALLOWED" ] && ok "someone who isn't an admin can't read the list" || bad "list access"
# an approver whose role lacks security.view still lists what they may decide
q "insert into public.platform_admins (user_id, role, can_approve) values ('${U}7', 'read_only_admin', true)" > /dev/null
if ! zown_now; then
[ "$(srv "select public.zella_access_requests('${U}7') ->> 'approver'")" = "true" ] && ok "an approver without security.view reads the list they decide" || bad "list approver"
else
  [ "$(srv "select public.zella_access_requests('${U}7')")" = NOT_ALLOWED ] && ok "a left over can_approve mark gives nothing: neither the list nor an approval" || bad "list approver"
fi
q "delete from public.platform_admins where user_id = '${U}7'" > /dev/null
# an active restricted admin with neither security.view nor approval rights (${U}4 was made an owner above, so a new one;
# review 6182355085: exactly NOT_ALLOWED, no owner alternative)
q "insert into public.platform_admins (user_id, role, can_approve) values ('${U}7', 'read_only_admin', false)" > /dev/null
[ "$(srv "select (public.zella_access_requests('${U}7'))")" = "NOT_ALLOWED" ] && ok "an admin who is neither an approver nor has security.view can't" || bad "list read only"
q "delete from public.platform_admins where user_id = '${U}7'" > /dev/null
[ "$(srv "select public.zella_access_requests('${U}3') ->> 'approver'")" = "false" ] && ok "a support admin with security.view reads it, not as an approver" || bad "list support"
# grants
for fn in "zella_admin_access_set(uuid,uuid,text,boolean,text,boolean,text,boolean)" "zella_access_request(uuid,text,uuid,text,text[],text)" "zella_access_decide(uuid,uuid,boolean,text)" "zella_access_requests(uuid)"; do
  v=$(q "select has_function_privilege('authenticated', 'public.$fn', 'execute')::text || has_function_privilege('anon', 'public.$fn', 'execute')::text || has_function_privilege('service_role', 'public.$fn', 'execute')::text")
  [ "$v" = "falsefalsetrue" ] && ok "only the server calls $fn" || bad "grant $fn: $v"
done
[ "$(srv "insert into public.platform_access_requests (kind, target_user, reason, requested_by) values ('owner_role', '${U}3', 'sneak', '${U}1')")" = "permission" ] \
  || [ "$(srv "insert into public.platform_access_requests (kind, target_user, reason, requested_by) values ('owner_role', '${U}3', 'sneak', '${U}1')" | grep -c 'permission denied')" = "1" ] \
  && ok "the server key can't write requests directly" || bad "request table write"

if ! zown_now; then
# rollback refuses while something would be lost; drift
[ "$(q "select count(*) from public.platform_admins where can_approve")" -ge 1 ] && [ "$("${P[@]}" -f "$RB" 2>&1 | grep -c 'ROLLBACK_DRIFT: an approving admin exists')" = "1" ] \
  && [ "$(state)" = "8/1/'read_only_admin'::text" ] && ok "rollback refuses while an approving admin exists" || bad "rollback with an approving admin"
q "update public.platform_admins set can_approve = false" > /dev/null
R6=$(req "${U}1" role_permissions null "'support_admin'" "array['security.view','support.manage']" "'Open one'")
[ "$(q "select status from public.platform_access_requests where id = '$R6'")" = "requested" ] && [ "$("${P[@]}" -f "$RB" 2>&1 | grep -c 'ROLLBACK_DRIFT: a request is waiting')" = "1" ] \
  && [ "$(state)" = "8/1/'read_only_admin'::text" ] && ok "rollback refuses while a request is waiting" || bad "rollback with an open request"
srv "select public.zella_access_cancel('${U}1', '$R6')" > /dev/null
q "create or replace function public.zella_access_cancel(p_actor uuid, p_id uuid) returns text language sql as \$\$ select 'changed' \$\$" > /dev/null
[ "$("${P[@]}" -f "$F" 2>&1 | grep -c VERSION_MISMATCH)" -ge 1 ] && ok "apply refuses a changed function (VERSION_MISMATCH)" || bad "apply drift"
[ "$("${P[@]}" -f "$RB" 2>&1 | grep -c ROLLBACK_DRIFT)" -ge 1 ] && [ "$(state)" = "8/1/'read_only_admin'::text" ] && ok "rollback refuses a changed function and changes nothing" || bad "rollback drift"
q "drop function public.zella_access_cancel(uuid, uuid)" > /dev/null; "${P[@]}" -f "$F" > /dev/null 2>&1 || bad "re-apply after drift"
n=$(q "select count(*) from public.platform_access_requests")
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(state)" = "0/0/'super_admin'::text" ] && [ "$(q "select count(*) from public.platform_access_requests")" = "$n" ] \
  && ok "rollback removes it and keeps all $n requests" || bad "final rollback: $(state)"
fi

echo "$fails failed"; [ "$fails" = 0 ]
