#!/usr/bin/env bash
# "Joined your team" goes to the business's active owners when a Zella Voice admin invited the person (#169 rebuild
# R8; owner decision D-151, relayed 5 Dec 2026; TEN-1, TEN-7, NN-1), sql/zella_staff_joined_owners.sql.
# Checks: before (the notice goes to the Zella Voice admin, who is not on the team); refuses repeatable read; applies,
# twice; an admin's invitation: each active owner once, never the admin, never a former owner, never another
# business; the business app's invitation by a team member: that member only, as before; an inviter who has left the
# team: the owners; the old entry point (zella_accept_staff_invitations) the same; the words unchanged; drift refused
# both ways; rollback exact (production's fingerprint), twice, keeping every member.
# Isolated server only (tests/lib/aiphone_fixtures.sh); never production (QA-1). Nothing is emailed. Made up data only.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; DB=${DB:-zr8_staffjoined}
. "$REPO/tests/lib/own_state.sh" zella_staff_joined_owners   # applied: production just before this file, then production now
. "$REPO/tests/lib/aiphone_fixtures.sh"
F="$REPO/sql/zella_staff_joined_owners.sql"; RB="$REPO/sql/rollback/zella_staff_joined_owners_rollback.sql"
LIVE_V2=205dcae8f464882c9d41c3b21ac027aa   # production's zella_accept_staff_invitations_v2 since zella_invitation_keeps_role was applied (23 Dec 2026)
md() { q "select md5(pg_get_functiondef('public.zella_accept_staff_invitations_v2()'::regprocedure))"; }
# people: the one active owner a business can have (ONE_OWNER_ONLY), a manager (O2, never told) and a former owner of A, an owner of B, a team admin of A, and the people invited
O1=${U}a; O2=${U}b; OX=${U}c; OB=${U}d; TA=${U}e
q "insert into auth.users (id, email, invited_at) values ('$O1','o1@joined.test',now()), ('$O2','o2@joined.test',now()), ('$OX','ox@joined.test',now()),
     ('$OB','ob@joined.test',now()), ('$TA','ta@joined.test',now());
   insert into public.business_members (business_id, user_id, role, status) values ('$A','$O1','owner','active'), ('$A','$O2','manager','active'),
     ('$A','$OX','owner','suspended'), ('$B','$OB','owner','active'), ('$A','$TA','admin','active')" > /dev/null \
  || { bad "member fixtures"; finish; exit 1; }
# invite <inviter or null> <role>: a sent invitation to business A for a new person, who proved the email this session
invite() { local n; n=$(q "select count(*) + 1 from auth.users where email like 'p%@joined.test'"); local p="ca000000-0000-0000-0000-0000000f00$(printf '%02d' $n)" e="p$n@joined.test"
  q "insert into auth.users (id, email, invited_at) values ('$p', '$e', now());
     insert into auth.identities (user_id, provider, email, identity_data) values ('$p', 'email', '$e', jsonb_build_object('email', '$e', 'email_verified', true));
     insert into auth.sessions (id, user_id) values ('$p', '$p');
     insert into public.business_invitations (business_id, email, owner_name, invited_by, status, role, auth_user_id, expires_at)
     values ('$A', '$e', 'Pat Person', '$1', 'sent', '$2', '$p', now() + interval '14 days')" > /dev/null
  echo "$p"; }
accept() { # person [function]
  "${P[@]}" -c "set client_min_messages = warning" -c "begin" -c "set local role authenticated" \
    -c "select set_config('request.jwt.claims', '{\"sub\": \"$1\", \"session_id\": \"$1\", \"email\": \"$(q "select email from auth.users where id = '$1'")\", \"role\": \"authenticated\", \"amr\": [{\"method\": \"otp\"}]}', true)" \
    -c "select public.${2:-zella_accept_staff_invitations_v2}()" -c "commit" > /dev/null 2>&1; }
member() { q "select count(*) from public.business_members where business_id = '$A' and user_id = '$1' and status = 'active'"; }
told() { # the staff_joined notices, as "who:count" for each person told, in a fixed order
  q "select coalesce(string_agg(case user_id when '$O1' then 'O1' when '$O2' then 'O2' when '$OX' then 'OX' when '$OB' then 'OB'
                                              when '$TA' then 'TA' when '${U}3' then 'ADMIN' else 'OTHER' end || ':' || c, ',' order by 1), '')
       from (select user_id, count(*) c from public.staff_notifications where kind = 'staff_joined' group by user_id) x"; }
clear() { q "delete from public.staff_notifications where kind = 'staff_joined'" > /dev/null; }
leak() { q "select count(*) from public.staff_notifications where kind = 'staff_joined' and business_id <> '$A'"; }

if ! zown_now; then   # production now has the file: nothing is applied there
[ "$(md)" = "$LIVE_V2" ] && ok "before: production's acceptance function" || bad "before: not production's version ($(md))"
p=$(invite "${U}3" staff); accept "$p"
[ "$(member "$p")/$(told)" = "1/ADMIN:1" ] && ok "before: an admin's invitation tells the Zella Voice admin, not the owners (the defect)" || bad "before: $(member "$p")/$(told)"
clear

[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(md)" = "$LIVE_V2" ] \
  && ok "refuses to run at repeatable read, changing nothing" || bad "isolation"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md)" != "$LIVE_V2" ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
NEW=$(md)
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md)" = "$NEW" ] && ok "applies again with no change" || bad "second apply"
fi

p=$(invite "${U}3" staff); accept "$p"
[ "$(member "$p")/$(told)/$(leak)" = "1/O1:1/0" ] \
  && ok "an admin's invitation: each active owner told once; not the admin, not a former owner, not another business" || bad "admin invite: $(member "$p")/$(told)/$(leak)"
clear
p=$(invite "$TA" viewer); accept "$p"
[ "$(member "$p")/$(told)" = "1/TA:1" ] && ok "the business app's invitation by a team member tells that member only, as before" || bad "member invite: $(told)"
clear
# a Zella Voice admin who is also on this business's team: the invitation's origin is what its audit row recorded
# (staff_invited by platform_admin, sql/zella_admin_staff_invite.sql), never guessed from who is a member (CodeAnt on #705)
q "insert into public.business_members (business_id, user_id, role, status) values ('$A','${U}3','staff','active')" > /dev/null
p=$(invite "${U}3" staff)
q "insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
   select '$A', '${U}3', 'staff_invited', 'business_invitation', id, '{\"role\": \"staff\", \"by\": \"platform_admin\"}'::jsonb
     from public.business_invitations where auth_user_id = '$p'" > /dev/null
accept "$p"
[ "$(member "$p")/$(told)" = "1/O1:1" ] && ok "an admin page invitation by a Zella Voice admin who is also a team member: the owners are told, not the admin" || bad "admin also member: $(told)"
clear
p=$(invite "${U}3" viewer); accept "$p"
[ "$(told)" = "ADMIN:1" ] && ok "the same person's own business app invitation (no admin page audit row) tells them, as before" || bad "member own invite: $(told)"
clear
# only an audit row of the invitation's own business decides (tenant isolation review): one written under another
# business, even for this invitation's id, changes nothing
p=$(invite "${U}3" viewer)
q "insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
   select '$B', '${U}3', 'staff_invited', 'business_invitation', id, '{\"role\": \"viewer\", \"by\": \"platform_admin\"}'::jsonb
     from public.business_invitations where auth_user_id = '$p'" > /dev/null
accept "$p"
[ "$(told)" = "ADMIN:1" ] && ok "an admin page audit row under another business doesn't decide who is told (TEN-1)" || bad "other business audit row: $(told)"
q "delete from public.business_members where business_id = '$A' and user_id = '${U}3'" > /dev/null; clear
# D-115, D-173: an admin page invitation never brings back a suspended owner or Admin with another role (CodeAnt on #705, P1)
for r in owner admin; do
  p=$(invite "${U}3" staff)
  q "insert into public.business_members (business_id, user_id, role, status) values ('$A', '$p', '$r', 'suspended');
     insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
     select '$A', '${U}3', 'staff_invited', 'business_invitation', id, '{\"role\": \"staff\", \"by\": \"platform_admin\"}'::jsonb
       from public.business_invitations where auth_user_id = '$p'" > /dev/null
  accept "$p"
  [ "$(q "select role || '/' || status from public.business_members where business_id = '$A' and user_id = '$p'")/$(q "select status from public.business_invitations where auth_user_id = '$p'")/$(told)" = "$r/suspended/sent/" ] \
    && ok "an admin page invitation leaves a suspended $r as they were: no new role, not reactivated, no notice" || bad "protected $r: $(q "select role || '/' || status from public.business_members where business_id = '$A' and user_id = '$p'")"
  clear
done
# and an active owner or Admin too: the invitation stays open and no one is told they joined (CodeAnt on #705)
p=$(invite "${U}3" staff)
q "insert into public.business_members (business_id, user_id, role, status) values ('$A', '$p', 'admin', 'active');
   insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
   select '$A', '${U}3', 'staff_invited', 'business_invitation', id, '{\"role\": \"staff\", \"by\": \"platform_admin\"}'::jsonb
     from public.business_invitations where auth_user_id = '$p'" > /dev/null
accept "$p"
[ "$(q "select role || '/' || status from public.business_members where business_id = '$A' and user_id = '$p'")/$(q "select status from public.business_invitations where auth_user_id = '$p'")/$(told)" = "admin/active/sent/" ] \
  && ok "an admin page invitation to an active Admin isn't accepted: their role stays, no one is told they joined" || bad "active admin: $(q "select status from public.business_invitations where auth_user_id = '$p'")/$(told)"
clear
# made an Admin while the acceptance runs (CodeAnt on #705): checked again after the membership write, which waits for
# the other change; the invitation stays open and no one is told
p=$(invite "${U}3" staff)
q "insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
   select '$A', '${U}3', 'staff_invited', 'business_invitation', id, '{\"role\": \"staff\", \"by\": \"platform_admin\"}'::jsonb
     from public.business_invitations where auth_user_id = '$p'" > /dev/null
"${P[@]}" -c "begin" -c "insert into public.business_members (business_id, user_id, role, status) values ('$A', '$p', 'admin', 'active')" -c "select pg_sleep(3)" -c "commit" > /dev/null 2>&1 &
HOLDER=$!; sleep 1
accept "$p"; wait "$HOLDER"
[ "$(q "select role || '/' || status from public.business_members where business_id = '$A' and user_id = '$p'")/$(q "select status from public.business_invitations where auth_user_id = '$p'")/$(told)" = "admin/active/sent/" ] \
  && ok "someone made an Admin while the acceptance runs: the invitation stays open and no one is told" || bad "accept race: $(q "select status from public.business_invitations where auth_user_id = '$p'")/$(told)"
q "delete from public.business_members where business_id = '$A' and user_id = '$p'" > /dev/null; clear
q "update public.business_members set status = 'suspended' where business_id = '$A' and user_id = '$TA'" > /dev/null
p=$(invite "$TA" staff); accept "$p"
[ "$(told)" = "O1:1" ] && ok "an inviter who has left the team: the owners are told instead" || bad "left inviter: $(told)"
q "update public.business_members set status = 'active' where business_id = '$A' and user_id = '$TA'" > /dev/null; clear
p=$(invite "${U}3" manager); accept "$p" zella_accept_staff_invitations
[ "$(member "$p")/$(told)" = "1/O1:1" ] && ok "the old entry point (zella_accept_staff_invitations) tells the owners the same way" || bad "v1: $(member "$p")/$(told)"
clear
p=$(invite "${U}3" staff); accept "$p"
[ "$(q "select string_agg(distinct title || ' | ' || body, ';') from public.staff_notifications where kind = 'staff_joined'")" = "Pat Person joined your team | They signed in as staff." ] \
  && ok "the words are unchanged" || bad "words"
clear

if ! zown_now; then   # production now has the file: nothing is applied there
# drift: a different acceptance function stops the file and the rollback, changing nothing
q "alter function public.zella_accept_staff_invitations_v2() set work_mem = '64kB'" > /dev/null; D=$(md)
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(md)" = "$D" ] && ok "rollback refuses a function it didn't install" || bad "rollback drift"
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && [ "$(md)" = "$D" ] && ok "the file refuses a function it wasn't written against" || bad "apply drift"
q "alter function public.zella_accept_staff_invitations_v2() reset work_mem" > /dev/null

K=$(q "select count(*) from public.business_members where business_id = '$A' and status = 'active'")
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(md)" = "$LIVE_V2" ] && ok "rollback restores production's function exactly" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(md)" = "$LIVE_V2" ] && ok "rollback again changes nothing" || bad "second rollback"
[ "$(q "select count(*) from public.business_members where business_id = '$A' and status = 'active'")" = "$K" ] && ok "rollback keeps every member" || bad "members kept"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md)" = "$NEW" ] && ok "applies again after the rollback" || bad "reapply"
fi

finish
r=$?; "${P[@]}" -d postgres -c "drop database if exists \"$DB\"" > /dev/null 2>&1; exit $r
