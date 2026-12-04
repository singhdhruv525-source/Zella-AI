#!/usr/bin/env bash
# The live switch for team invitation emails (sql/zella_invite_emails_switch.sql; NN-3, ARC-8).
#   auth_invite_emails_live    a platform setting, off unless the Zella Voice owner switches it on
#   zella_invite_email_gate    the edge functions ask it before calling Auth; off records a dry run and answers live false
# Checks: off by default, a value already set is kept, only the platform writes the setting (members, admins and
# signed out callers can't), the gate is server only, its dry run lands on the invitation's own business (never
# another), on answers live true with no row, NOT_FOUND, idempotent apply, rollback, drift.
# Isolated server only (tests/lib/build_live.sh); never production (QA-1). No email is sent. Fake data only (SEC-4).
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zella_invite_switch}
"$REPO/tests/lib/build_live.sh" "$DB" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
q() { "${P[@]}" -c "$1"; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_invite_emails_switch.sql"; RB="$REPO/sql/rollback/zella_invite_emails_switch_rollback.sql"
U=cb000000-0000-0000-0000-00000000000
. "$REPO/tests/lib/admin_as.sh"
srv() { "${P[@]}" -c "set role service_role" -c "$1" 2>&1 | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep . | head -1; }
fn() { q "select count(*) from pg_proc where pronamespace = 'public'::regnamespace and proname = 'zella_invite_email_gate'"; }
setting() { q "select coalesce((select value::text from public.platform_settings where key = 'auth_invite_emails_live'), 'missing')"; }
dry() { q "select count(*) from public.audit_logs where action = 'invitation.email_dry_run' and ${1:-true}"; }

# people: 1 a Zella Voice owner, 2 A's owner, 3 B's owner
q "insert into auth.users (id, email, invited_at) select id::uuid, email, now() from (values ('${U}1','owner@switch.test'), ('${U}2','a-owner@switch.test'),
   ('${U}3','b-owner@switch.test')) v(id, email)" > /dev/null
q "insert into public.platform_admins (user_id, role) values ('${U}1','zella_owner')" > /dev/null
BA=$(q "insert into public.businesses (name) values ('Alpha Switch') returning id" | head -1)
BB=$(q "insert into public.businesses (name) values ('Beta Switch') returning id" | head -1)
q "insert into public.business_members (business_id, user_id, role, status) values ('$BA','${U}2','owner','active'), ('$BB','${U}3','owner','active')" > /dev/null
IA=$(q "insert into public.business_invitations (business_id, email, owner_name, invited_by, role, expires_at) values ('$BA', 'new.staff@switch.test', 'Pat', '${U}2', 'staff', now() + interval '7 days') returning id" | head -1)
IB=$(q "insert into public.business_invitations (business_id, email, owner_name, invited_by, role, expires_at) values ('$BB', 'other.staff@switch.test', 'Sam', '${U}3', 'manager', now() + interval '7 days') returning id" | head -1)

[ "$(fn)/$(setting)" = "0/missing" ] && ok "before: no switch and nothing to ask, so invitation emails go straight to Auth (the gap)" || bad "before: $(fn)/$(setting)"
# the send claim (owner decision 4 Dec 2026) lives on the invitation, added by zella_admin_staff_invite_manage.sql (step 1)
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && [ "$(fn)" = 0 ] && ok "without the send claim columns the migration stops (apply zella_admin_staff_invite_manage.sql first)" || bad "applied without claim columns"
"${P[@]}" -f "$REPO/sql/zella_admin_staff_invite_manage.sql" > /dev/null 2>&1 || bad "step 1 migration"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fn)" = 1 ] && ok "applies (one function, one setting)" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
[ "$(setting)" = false ] && ok "off by default" || bad "default: $(setting)"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fn)" = 1 ] && [ "$(setting)" = false ] && ok "applies again (idempotent)" || bad "second apply"

# off: a dry run on the invitation's own business, and the invitation unchanged
[ "$(srv "select public.zella_invite_email_gate('$IA', '${U}2')::text")" = '{"live": false, "reason": "switch_off"}' ] && ok "off: the gate answers live false, reason switch_off" || bad "off answer: $(srv "select public.zella_invite_email_gate('$IA', '${U}2')::text")"
[ "$(dry "business_id = '$BA' and entity_id = '$IA' and user_id = '${U}2' and new_data ->> 'reason' = 'switch_off' and new_data ->> 'role' = 'staff'")" -ge 1 ] && ok "off: the dry run is recorded on A, by the person, with the reason" || bad "dry run row"
[ "$(dry "business_id = '$BB'")" = 0 ] && ok "cross-business: A's dry run never lands on B" || bad "landed on B"
! q "select new_data::text from public.audit_logs where action = 'invitation.email_dry_run'" | grep -q '@' && ok "the dry run keeps no email address (PRV-7)" || bad "email in audit"
[ "$(q "select status from public.business_invitations where id = '$IA'")" = pending ] && ok "off: the invitation stays pending, never marked sent" || bad "status changed"
srv "select public.zella_invite_email_gate('$IB', '${U}3')" > /dev/null
[ "$(dry "business_id = '$BB' and entity_id = '$IB'")" = 1 ] && [ "$(dry "business_id = '$BA' and entity_id = '$IB'")" = 0 ] && ok "B's invitation is recorded on B only" || bad "B dry run"
[ "$(srv "select public.zella_invite_email_gate(gen_random_uuid(), '${U}2')")" = NOT_FOUND ] && ok "an unknown invitation is NOT_FOUND" || bad "not found"

# only the platform changes the switch, and only the server asks the gate
for who in 2 3 1; do
  [ "$(as $who "update public.platform_settings set value = 'true'::jsonb where key = 'auth_invite_emails_live' returning 'changed'")" != changed ] && [ "$(setting)" = false ] && ok "person $who (signed in) can't switch it on" || bad "person $who switched it"
  [ "$(as $who "insert into public.platform_settings (key, value) values ('auth_invite_emails_live', 'true'::jsonb) on conflict (key) do update set value = excluded.value returning 'changed'")" != changed ] && [ "$(setting)" = false ] && ok "person $who can't write it by insert either" || bad "person $who inserted"
done
[[ "$(anon "update public.platform_settings set value = 'true'::jsonb where key = 'auth_invite_emails_live'")" == *"permission denied"* ]] && [ "$(setting)" = false ] && ok "signed out callers can't switch it on" || bad "anon switched"
[[ "$(as 2 "select public.zella_invite_email_gate('$IA', '${U}2')")" == permission* ]] && ok "A's owner can't call the gate (server only)" || bad "member gate: $(as 2 "select public.zella_invite_email_gate('$IA', '${U}2')")"
[[ "$(as 3 "select public.zella_invite_email_gate('$IA', '${U}3')")" == permission* ]] && [ "$(dry "user_id = '${U}3' and business_id = '$BA'")" = 0 ] && ok "B's owner can't write a dry run onto A's invitation" || bad "cross gate"
[[ "$(anon "select public.zella_invite_email_gate('$IA', '${U}2')")" == *"permission denied"* ]] && ok "signed out callers can't call the gate" || bad "anon gate"

# on (the platform, as the owner would at go live): live true, nothing recorded
before=$(dry)
srv "update public.platform_settings set value = 'true'::jsonb where key = 'auth_invite_emails_live'" > /dev/null
G1=$(srv "select public.zella_invite_email_gate('$IA', '${U}2')::text")
C1=$(echo "$G1" | jq -r .claim)
[ "$(echo "$G1" | jq -r .live)" = true ] && [[ "$C1" =~ ^[0-9a-f-]{36}$ ]] && [ "$(dry)" = "$before" ] && ok "on: live true with a send claim, and no dry run" || bad "on: $G1"
# a second send of the same invitation while the first is in flight finds it busy and sends nothing
[ "$(srv "select public.zella_invite_email_gate('$IA', '${U}1')::text")" = '{"busy": true, "live": true}' ] && ok "a second send while one is in flight is busy (no claim)" || bad "busy: $(srv "select public.zella_invite_email_gate('$IA', '${U}1')::text")"
[ "$(srv "select public.zella_invite_send_release('$IA', gen_random_uuid())")" = f ] && [ "$(q "select send_claim::text from public.business_invitations where id = '$IA'")" = "$C1" ] && ok "another claim's token can't release it" || bad "wrong release"
[ "$(srv "select public.zella_invite_send_release('$IA', '$C1')")" = t ] && [ "$(q "select coalesce(send_claim::text, 'none') from public.business_invitations where id = '$IA'")" = none ] && ok "the sender releases its own claim" || bad "release"
C2=$(srv "select public.zella_invite_email_gate('$IA', '${U}2') ->> 'claim'"); q "update public.business_invitations set send_claim_until = now() - interval '1 second' where id = '$IA'" > /dev/null
C3=$(srv "select public.zella_invite_email_gate('$IA', '${U}2') ->> 'claim'")
[[ "$C3" =~ ^[0-9a-f-]{36}$ ]] && [ "$C3" != "$C2" ] && ok "a claim lapses after its 2 minutes, so a lost sender never blocks the invitation for good" || bad "lapse: $C2 $C3"
[[ "$(as 2 "select public.zella_invite_send_release('$IA', '$C3')")" == permission* ]] && ok "only the server releases a claim" || bad "member release"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(setting)" = true ] && ok "applying again never switches it back off" || bad "reapply reset the owner's value"

# rollback
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fn)" = 0 ] && [ "$(setting)" = true ] && [ "$(dry)" -ge 2 ] && ok "rollback drops the gate, keeps the setting and every audit row" || bad "rollback: $(fn) $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fn)" = 0 ] && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fn)" = 1 ] && ok "applies again after the rollback" || bad "re-apply"
q "create or replace function public.zella_invite_email_gate(p_invitation_id uuid, p_actor uuid) returns jsonb language sql as \$\$ select '{\"live\": true}'::jsonb \$\$" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "a changed function stops the migration" || bad "migration drift"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(fn)" = 1 ] && ok "a changed function stops the rollback" || bad "rollback drift"
echo "$fails failed"; [ "$fails" = 0 ]
