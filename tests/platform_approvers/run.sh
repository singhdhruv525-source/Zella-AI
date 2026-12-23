#!/usr/bin/env bash
# sql/zella_platform_approvers.sql on an ISOLATED copy of production's schema (tests/lib/build_live.sh) with
# sql/zella_admin_access_safety.sql and sql/zella_live_switches.sql, never production (QA-1). Made up people, businesses
# and settings only (SEC-4); no switch outside this copy is touched (NN-3). Checks: before, an admin with can_approve
# approves alone (the gap); applies, again, rolls back exactly, again, applies again; the owner alone names the
# partner (reason, audited, not themselves, not an owner, not someone inactive); can_approve no longer approves and
# can't be set; switching off: only the owner or the partner; other admins ask to stop (an urgent alert, one open ask,
# closed by switching off or dismissed by an approver); switching on: the owner and the partner both, half approved
# until both, nobody approves their own request or twice, a former partner's yes no longer counts, nothing without a
# partner; a yes counts only for the role held when it was given and still held (asker, promotion, named again), a
# partner made an owner is an owner only; a decision waits for a partner change, an ask to stop for a switch off and
# for the rollback; business full service the same; access requests follow the same rule; grants; rollback refuses while a
# request waits or an ask is open, refuses drift, then restores the six functions exactly.
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
. "$REPO/tests/lib/own_state.sh" zella_platform_approvers zella_message_caller_match   # applied (sql/MANIFEST): the state before it, then production now
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zaip_approvers_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "${ZPG_HOST:-/var/lib/postgresql/zella-sec}" "${ZPG_PORT:-55433}" "$DB" || exit 1   # its own database: never another server's, never the shared template
# never the shared template: build_live.sh would hand it back as it is, and this suite would change it
if [ "$DB" = "${ZPG_TEMPLATE:-zlive}" ]; then echo "run.sh: DB must differ from ZPG_TEMPLATE" >&2; exit 1; fi
# #729: the base is production just before #678 (--until), the state this suite was written for, now that sql/MANIFEST lists #678, #725 and #727 as applied (7 Dec 2026)
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB with (force)" > /dev/null 2>&1; [ -z "${TMPD:-}" ] || rm -rf "$TMPD"' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
F="$REPO/sql/zella_platform_approvers.sql"; RB="$REPO/sql/rollback/zella_platform_approvers_rollback.sql"
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1"; }
srv() { "${P[@]}" -c "set client_min_messages = warning" -c "set role service_role" -c "$1" 2>&1 | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | head -1; }
# zella_rollback_approvals: the rollback of this file undoes a security rule, so it needs a Zella Voice owner's approval
# (owner decision D-119; replaces CodeRabbit PR #242)
zown_now || for f in zella_admin_access_safety zella_live_switches zella_rollback_approvals; do
  "${P[@]}" -f "$REPO/sql/$f.sql" > /dev/null 2>&1 || { bad "needs $f"; exit 1; }
done
U=c9000000-0000-0000-0000-00000000000
A=c9000000-0000-0000-0000-0000000000a1; B=c9000000-0000-0000-0000-0000000000b1
# 1 owner, 2 partner to be (security admin), 3 platform operations (platform.configure), 4 support on call
# (platform.on_call), 5 read only, 6 second owner account, 7 admin marked can_approve under R1, 8 next partner, 9 inactive
q "insert into auth.users (id, email, invited_at) values ('${U}1','owner@approvers.test',now()), ('${U}2','partner@approvers.test',now()),
     ('${U}3','ops@approvers.test',now()), ('${U}4','oncall@approvers.test',now()), ('${U}5','readonly@approvers.test',now()),
     ('${U}6','owner2@approvers.test',now()), ('${U}7','legacy@approvers.test',now()), ('${U}8','partner2@approvers.test',now()), ('${U}9','gone@approvers.test',now());
   insert into public.platform_admins (user_id, role, is_active) values ('${U}1','zella_owner',true), ('${U}2','security_admin',true), ('${U}3','platform_operations',true),
     ('${U}4','support_admin',true), ('${U}5','read_only_admin',true), ('${U}6','zella_owner',true), ('${U}7','security_admin',true), ('${U}8','billing_admin',true),
     ('${U}9','support_admin',false);
   update public.platform_admins set can_approve = true where user_id = '${U}7';
   delete from public.platform_role_permissions where role in ('platform_operations','support_admin','read_only_admin','security_admin','billing_admin');
   insert into public.platform_role_permissions (role, permission) values ('platform_operations','platform.configure'), ('platform_operations','businesses.view'),
     ('support_admin','platform.on_call'), ('support_admin','businesses.view'), ('read_only_admin','businesses.view'), ('security_admin','businesses.view'),
     ('security_admin','security.view'), ('billing_admin','businesses.view');
   insert into public.platform_settings (key, value) values ('sms_live', 'true'), ('email_live', 'false'), ('calls_live', 'false')
     on conflict (key) do update set value = excluded.value;
   insert into public.businesses (id, name) values ('$A', 'Approver Test Salon'), ('$B', 'Other Approver Salon')" > /dev/null || exit 1

off() { srv "select public.zella_live_switch_off('$1', '$2', ${3:-null}, ${4:-null}, ${5:-null})${6:-}"; }
req() { srv "select public.zella_live_switch_request_on('$1', '$2', ${3:-null}, ${4:-null})"; }
dec() { srv "select public.zella_live_switch_decide('$1', '$2', $3, ${4:-null}, ${5:-null})${6:-}"; }
ask() { srv "select public.zella_live_switch_ask_stop('$1', '$2', ${3:-null}, ${4:-null})${5:-}"; }
pset() { srv "select public.zella_platform_partner_set('$1', ${2:-null}, ${3:-null})${4:-}"; }
# D-80, two equal owners (sql/zella_partner_equal_owner.sql): on production now the partner is an owner too, so clearing or
# replacing them needs an owner_change request that another owner confirms; the direct way must be refused
pask() { srv "select public.zella_access_request('${U}1', 'owner_change', '$1', '$2', null, 'Owner change in the test')"; }
pyes() { srv "select public.zella_access_decide('${U}6', '$1', true, 'Confirmed') ->> 'status'"; }
# pswap <new partner|''> <reason>: the partner changes, by the way the rules of that day allow; prints true when it did
pswap() {
  local to=null cur v; [ -n "$1" ] && to="'$1'"
  if zown_now; then
    cur=$(q "select user_id from public.platform_partner")
    if [ -n "$cur" ]; then
      v=$(pset "${U}1" "$to" "'$2'"); [ "$v" = OWNER_CHANGE_NEEDS_REQUEST ] || { echo "direct: $v"; return; }
      v=$(pyes "$(pask "$cur" clear_partner)"); [ "$v" = applied ] || { echo "request: $v"; return; }
    fi
    [ -n "$1" ] || { q "select (count(*) = 0)::text from public.platform_partner"; return; }
  fi
  pset "${U}1" "$to" "'$2'" "->> 'changed'"
}
val() { q "select value from public.platform_settings where key = '$1'"; }
# an owner approves this rollback (D-119): one approval, used by the next rollback that has something to undo
approve() { q "select public.zella_rollback_approve('${U}1', 'zella_platform_approvers', 'Test rollback')" > /dev/null; }

if ! zown_now; then
# the gap
[ "$(srv "select public.zella_actor_is_approver('${U}7')")" = "t" ] && ok "before: an admin marked can_approve is an approver (R1, the gap)" || bad "before: legacy approver"
R0=$(req "${U}3" email_live null "'Gap check'")
[ "$(dec "${U}7" "$R0" true "'ON'" null "->> 'status'")" = "applied" ] && [ "$(val email_live)" = "true" ] && ok "before: one approving admin switches email on alone (the gap)" || bad "before: one approval"
q "update public.platform_settings set value = 'false' where key = 'email_live'" > /dev/null

SIX="'zella_actor_is_approver','zella_admin_access_set','zella_live_switch_off','zella_live_switch_request_on','zella_live_switch_decide','zella_live_switches'"
fp() { q "select md5(string_agg(md5(pg_get_functiondef(p.oid)), ',' order by p.proname)) from pg_proc p where proname in ($SIX)"; }
state() { q "select (select count(*) from pg_proc where proname in ('zella_platform_approver_kind','zella_platform_is_approver','zella_platform_partner_set',
  'zella_platform_approvers','zella_live_switch_ask_stop','zella_live_switch_stop_dismiss','zella_platform_vote_counts','zella_platform_partner_named')) || '/' || (to_regclass('public.platform_partner') is not null) || '/' ||
  (select count(*) from pg_proc where prosrc like '%zella_platform_%' and proname in ($SIX))"; }
orig=$(fp)
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = "8/true/6" ] && ok "applies (eight new functions; the six replaced ones follow the one rule)" \
  || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR) $(state)"; exit 1; }
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = "8/true/6" ] && ok "applies again (idempotent)" || bad "second apply"
[ "$(val sms_live)/$(val email_live)" = "true/false" ] && ok "applying changes no switch" || bad "apply changed a switch"
# D-119: without a Zella Voice owner's approval the rollback refuses and changes nothing; an admin who isn't an owner
# can't approve it
out=$("${P[@]}" -f "$RB" 2>&1); [[ "$out" == *ROLLBACK_NOT_APPROVED* ]] && [ "$(state)" = "8/true/6" ] \
  && ok "without an owner's approval the rollback refuses (ROLLBACK_NOT_APPROVED) and changes nothing" || bad "rollback without approval: $(state) $(echo "$out" | grep -m1 ERROR)"
[ "$(srv "select public.zella_rollback_approve('${U}3', 'zella_platform_approvers', 'Test rollback')")" = OWNER_REQUIRED ] \
  && ok "an admin who isn't an owner can't approve this rollback (OWNER_REQUIRED)" || bad "non-owner approval"
# any work left to undo needs the approval, not just one function: with zella_platform_approver_kind gone, the six
# replaced functions and the rest are still there, so the rollback still refuses without an approval (CodeAnt, PR #491)
q "drop function public.zella_platform_approver_kind(uuid)" > /dev/null
out=$("${P[@]}" -f "$RB" 2>&1); [[ "$out" == *ROLLBACK_NOT_APPROVED* ]] && [ "$(state)" = "7/true/6" ] \
  && ok "a partial install (one function gone) still needs an owner's approval (ROLLBACK_NOT_APPROVED), nothing changes" || bad "partial install without approval: $(state) $(echo "$out" | grep -m1 ERROR)"
"${P[@]}" -f "$F" > /dev/null 2>&1; [ "$(state)" = "8/true/6" ] || bad "re-apply after the partial install case: $(state)"
# a replaced approval check (same name, does nothing) never lets the rollback run
saved=$(q "select pg_get_functiondef('public.zella_rollback_approval_use(text)'::regprocedure)")
q "create or replace function public.zella_rollback_approval_use(p_migration text) returns uuid language sql as \$\$ select null::uuid \$\$" > /dev/null
out=$("${P[@]}" -f "$RB" 2>&1); [[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$(state)" = "8/true/6" ] \
  && ok "a replaced approval check stops the rollback (ROLLBACK_DRIFT), nothing changes" || bad "replaced approval check: $(state) $(echo "$out" | grep -m1 ERROR)"
"${P[@]}" -c "$saved" > /dev/null
approve
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(state)" = "0/true/0" ] && [ "$(fp)" = "$orig" ] && ok "rollback restores the six functions exactly and keeps the tables" || bad "rollback: $(state)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fp)" = "$orig" ] && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = "8/true/6" ] && ok "applies again after the rollback" || bad "re-apply"
fi
[ "$(q "select count(*) from public.platform_partner")" = "0" ] && ok "no partner is seeded: nobody is the partner until the owner names one" || bad "seeded partner"

# the one rule
[ "$(srv "select public.zella_actor_is_approver('${U}7')::text || public.zella_platform_is_approver('${U}7')::text")" = "falsefalse" ] && ok "can_approve no longer makes an approver (AA1 replaces R1)" || bad "legacy approver"
v=$(srv "select public.zella_admin_access_set('${U}1', '${U}5', 'read_only_admin', true, null, true, 'read_only_admin', true)")
[ "$v" = "PARTNER_FUNCTION_REQUIRED" ] && ok "can_approve can't be set any more" || bad "can_approve set: $v"
[ "$(srv "select public.zella_admin_access_set('${U}1', '${U}5', 'read_only_admin', true, null, false, 'read_only_admin', true) -> 'after' ->> 'role'")" = "read_only_admin" ] \
  && ok "other access changes still work" || bad "access set"
[ "$(srv "select public.zella_platform_is_approver('${U}1')::text || public.zella_platform_is_approver('${U}6')::text || public.zella_platform_is_approver('${U}3')::text || public.zella_platform_is_approver(null)::text")" = "truetruefalsefalse" ] \
  && ok "owners are approvers; other admins and nobody are not" || bad "is_approver"

# naming the partner
[ "$(pset "${U}3" "'${U}2'" "'My partner'")" = "OWNER_REQUIRED" ] && ok "an admin can't name the partner" || bad "partner by admin"
[ "$(pset "${U}7" "'${U}2'" "'My partner'")" = "OWNER_REQUIRED" ] && ok "nor can a former approving admin" || bad "partner by legacy"
[ "$(pset "${U}1" "'${U}2'")" = "REASON_REQUIRED" ] && ok "naming the partner needs a reason" || bad "partner reason"
[ "$(pset "${U}1" "'${U}1'" "'Myself'")" = "OWN_ACCESS" ] && ok "the owner can't name themselves" || bad "partner self"
[ "$(pset "${U}1" "'${U}6'" "'Owner account'")" = "PARTNER_IS_OWNER" ] && ok "a Zella Voice owner account can't be the partner (two different people)" || bad "partner owner"
[ "$(pset "${U}1" "'${U}9'" "'Inactive'")" = "NOT_FOUND" ] && ok "nor an inactive admin" || bad "partner inactive"
[ "$(pset "${U}1" "'${U}2'" "'Business partner'" "->> 'changed'")" = "true" ] && ok "the owner names the partner" || bad "partner set"
[ "$(q "select (new_data ->> 'partner') || '/' || (new_data ->> 'reason') from public.audit_logs where action = 'admin.partner_set' and user_id = '${U}1'")" = "${U}2/Business partner" ] \
  && ok "audited with the reason (admin.partner_set)" || bad "partner audit"
[ "$(srv "select public.zella_platform_approver_kind('${U}2') || '/' || public.zella_platform_approver_kind('${U}1') || '/' || public.zella_platform_is_approver('${U}2')")" = "partner/owner/true" ] \
  && ok "the partner is an approver, kind partner" || bad "partner kind"
[ "$(pset "${U}1" "'${U}2'" "'Again'" "->> 'changed'")" = "false" ] && ok "naming the same partner again changes nothing" || bad "partner twice"
if zown_now; then
  [ "$(pset "${U}2" "'${U}8'" "'Swap'")" = "OWNER_CHANGE_NEEDS_REQUEST" ] && ok "the partner can't replace themselves directly (needs both owners)" || bad "partner by partner"
  [ "$(pset "${U}1" "'${U}8'" "'Swap'")" = "OWNER_CHANGE_NEEDS_REQUEST" ] && [ "$(pset "${U}1" null "'Clear'")" = "OWNER_CHANGE_NEEDS_REQUEST" ] \
    && ok "nor can the owner alone replace or clear the partner" || bad "partner by owner alone"
  PR=$(pask "${U}2" clear_partner)
  [ "$(srv "select public.zella_access_decide('${U}1', '$PR', true, 'Myself')")" = OWN_REQUEST ] && [ "$(q "select user_id from public.platform_partner")" = "${U}2" ] \
    && ok "the owner who asked can't confirm it alone; the partner stays" || bad "owner change alone"
  srv "select public.zella_access_cancel('${U}1', '$PR')" > /dev/null
else
[ "$(pset "${U}2" "'${U}8'" "'Swap'")" = "OWNER_REQUIRED" ] && ok "the partner can't change the partner" || bad "partner by partner"
fi
[ "$(srv "insert into public.platform_partner (user_id, reason, set_by) values ('${U}3', 'sneak', '${U}3')" | grep -c 'permission denied')" = "1" ] && ok "the server key can't write the partner directly" || bad "partner direct"
v=$(srv "select (j ->> 'me') || '/' || (j -> 'partner' ->> 'email') || '/' || jsonb_array_length(j -> 'owners') from public.zella_platform_approvers('${U}1') j")
[ "$v" = "owner/partner@approvers.test/2" ] && ok "the approvers read names the owners and the partner" || bad "approvers read: $v"
[ "$(srv "select public.zella_platform_approvers('${U}3')")" = "NOT_ALLOWED" ] && ok "an admin without security.view can't read it" || bad "approvers read ops"

# switching off: only the owner or the partner (AA12)
[ "$(off "${U}3" sms_live null "'OFF'" "'Wrong texts'")" = "APPROVER_REQUIRED" ] && ok "platform operations can't switch off" || bad "ops off"
[ "$(off "${U}4" sms_live null "'OFF'" "'Wrong texts'")" = "APPROVER_REQUIRED" ] && ok "on call can't switch off" || bad "on call off"
[ "$(off "${U}7" sms_live null "'OFF'" "'Wrong texts'")" = "APPROVER_REQUIRED" ] && ok "a former approving admin can't switch off" || bad "legacy off"
[ "$(val sms_live)" = "true" ] && ok "texts are still on" || bad "sms changed"
# asking to stop
[ "$(ask "${U}5" sms_live null "'Wrong texts'")" = "NOT_ALLOWED" ] && ok "a read only admin can't ask to stop" || bad "read only ask"
[ "$(ask "${U}4" sms_live)" = "REASON_REQUIRED" ] && ok "asking to stop needs a reason" || bad "ask reason"
[ "$(ask "${U}4" email_live null "'Not on'")" = "ALREADY_OFF" ] && ok "asking to stop a switch that is off is refused" || bad "ask off"
[ "$(ask "${U}4" payments_live null "'Not listed'")" = "UNKNOWN_SWITCH" ] && ok "an unlisted switch is refused" || bad "ask unknown"
S1=$(ask "${U}4" sms_live null "'Wrong texts going out'" "->> 'id'")
[[ "$S1" =~ ^[0-9a-f-]{36}$ ]] && [ "$(val sms_live)" = "true" ] && ok "on call asks to stop texts; nothing switches yet" || bad "ask: $S1"
[ "$(q "select severity || '/' || status || '/' || (meta ->> 'for') from public.platform_alerts where kind = 'live_switch_stop_asked' and dedupe_key = 'sms_live'")" = "urgent/open/owner_and_partner" ] \
  && ok "an urgent alert for the owner and the partner" || bad "ask alert"
[ "$(ask "${U}3" sms_live null "'Me too'" "->> 'repeated'")" = "true" ] && [ "$(q "select count(*) from public.live_switch_stop_asks where status = 'open'")" = "1" ] \
  && [ "$(q "select occurrences from public.platform_alerts where kind = 'live_switch_stop_asked' and dedupe_key = 'sms_live'")" = "2" ] && ok "a second ask joins the open one and raises the alert again" || bad "ask twice"
[ "$(q "select count(*) from public.audit_logs where action = 'platform.live_switch_stop_asked'")" = "2" ] && ok "each ask is audited" || bad "ask audit"
[ "$(srv "select public.zella_live_switches('${U}4') ->> 'can_turn_off'")/$(srv "select public.zella_live_switches('${U}4') ->> 'can_ask_stop'")" = "false/true" ] \
  && ok "the page read: on call asks, doesn't switch off" || bad "read on call"
[ "$(off "${U}2" sms_live null "'off please'" "'Wrong texts'")" = "CONFIRM_MISMATCH" ] && ok "switching off needs the word OFF" || bad "off word"
[ "$(off "${U}2" sms_live null "'OFF'" "'Wrong texts confirmed'" "->> 'changed'")" = "true" ] && [ "$(val sms_live)" = "false" ] && ok "the partner switches texts off alone" || bad "partner off"
[ "$(q "select status || '/' || closed_by from public.live_switch_stop_asks where id = '$S1'")" = "switched_off/${U}2" ] \
  && [ "$(q "select status from public.platform_alerts where kind = 'live_switch_stop_asked' and dedupe_key = 'sms_live'")" = "resolved" ] && ok "switching off closes the ask and its alert" || bad "ask closed"
q "update public.platform_settings set value = 'true' where key = 'calls_live'" > /dev/null
S2=$(ask "${U}3" calls_live null "'Calls look wrong'" "->> 'id'")
[ "$(srv "select public.zella_live_switch_stop_dismiss('${U}3', '$S2', 'No')")" = "APPROVER_REQUIRED" ] && ok "the asker can't dismiss an ask" || bad "dismiss by ops"
[ "$(srv "select public.zella_live_switch_stop_dismiss('${U}1', '$S2', null)")" = "REASON_REQUIRED" ] && ok "dismissing needs a reason" || bad "dismiss reason"
[ "$(srv "select public.zella_live_switch_stop_dismiss('${U}1', '$S2', 'Checked, calls are fine')")" = "dismissed" ] && [ "$(val calls_live)" = "true" ] \
  && ok "the owner dismisses it with a reason; calls stay on" || bad "dismiss"
[ "$(off "${U}1" calls_live null "'OFF'" "'Back to off for the test'" "->> 'changed'")" = "true" ] && ok "the owner switches off alone" || bad "owner off"

# switching on: the owner and the partner both (AA2, AA13)
R1=$(req "${U}1" sms_live null "'Template fixed'")
[[ "$R1" =~ ^[0-9a-f-]{36}$ ]] && ok "the owner asks to switch texts on" || bad "owner request: $R1"
[ "$(dec "${U}1" "$R1" true "'ON'")" = "OWN_REQUEST" ] && ok "the owner can't approve their own request" || bad "own"
[ "$(dec "${U}7" "$R1" true "'ON'")" = "APPROVER_REQUIRED" ] && ok "a former approving admin can't approve" || bad "legacy approve"
[ "$(dec "${U}3" "$R1" true "'ON'")" = "APPROVER_REQUIRED" ] && ok "platform operations can't approve" || bad "ops approve"
v=$(dec "${U}6" "$R1" true "'ON'" null "::text")
[ "$(echo "$v" | sed -E 's/.*"status": "([a-z]+)".*/\1/')/$(echo "$v" | sed -E 's/.*"waiting_for": "([a-z_]+)".*/\1/')" = "waiting/partner" ] && [ "$(val sms_live)" = "false" ] \
  && ok "a second owner account's yes is not the partner's: half approved, waiting for the partner, still off" || bad "two owners: $v"
[ "$(dec "${U}6" "$R1" true "'ON'")" = "ALREADY_APPROVED" ] && ok "nobody approves twice" || bad "approve twice"
v=$(srv "select r ->> 'waiting_for' from jsonb_array_elements(public.zella_live_switches('${U}1') -> 'requests') r where r ->> 'id' = '$R1'")
[ "$v" = "partner" ] && ok "the page shows it waiting for the partner" || bad "read waiting: $v"
[ "$(dec "${U}2" "$R1" true "'yes'")" = "CONFIRM_MISMATCH" ] && ok "approving needs the word ON" || bad "on word"
[ "$(dec "${U}2" "$R1" true "'ON'" "'Checked'" "->> 'status'")" = "applied" ] && [ "$(val sms_live)" = "true" ] && ok "the partner approves; texts are on" || bad "partner approves"
[ "$(q "select (new_data ->> 'requested_by') || '/' || user_id || '/' || (new_data -> 'approved_by' = jsonb_build_array('${U}1', '${U}6', '${U}2')) from public.audit_logs where action = 'platform.live_switch_on' and new_data ->> 'request' = '$R1'")" = "${U}1/${U}2/true" ] \
  && ok "audited with who asked and every yes that counted (the asker's, the second owner account's, the partner's)" || bad "on audit"
R2=$(req "${U}2" email_live null "'Email provider verified'")
[ "$(dec "${U}2" "$R2" true "'ON'")" = "OWN_REQUEST" ] && ok "the partner can't approve their own request" || bad "partner own"
[ "$(dec "${U}1" "$R2" true "'ON'" null "->> 'status'")" = "applied" ] && [ "$(val email_live)" = "true" ] && ok "the partner asks, the owner approves: on" || bad "partner asks"
# another admin asks: both approve
R3=$(req "${U}3" calls_live null "'Calls ready'")
[ "$(req "${U}4" calls_live null "'On call asks'")" = "NOT_ALLOWED" ] && ok "on call can't ask to switch on" || bad "on call request"
[ "$(dec "${U}3" "$R3" true "'ON'")" = "APPROVER_REQUIRED" ] && ok "the admin who asked can't approve" || bad "ops own"
[ "$(dec "${U}1" "$R3" true "'ON'" null "->> 'status'")" = "waiting" ] && [ "$(val calls_live)" = "false" ] && ok "another admin asked: the owner's yes alone leaves it off (half approved)" || bad "half"
[ "$(srv "select r ->> 'can_decide' from jsonb_array_elements(public.zella_live_switches('${U}1') -> 'requests') r where r ->> 'id' = '$R3'")" = "false" ] \
  && [ "$(srv "select r ->> 'can_decide' from jsonb_array_elements(public.zella_live_switches('${U}2') -> 'requests') r where r ->> 'id' = '$R3'")" = "true" ] \
  && ok "the page lets only the partner decide it now" || bad "read can_decide"
[ "$(q "select count(*) from public.audit_logs where action = 'platform.live_switch_on_approved_once' and entity_id = '$R3'")" = "1" ] && ok "the first yes is audited" || bad "once audit"
[ "$(dec "${U}2" "$R3" true "'ON'" null "->> 'status'")" = "applied" ] && [ "$(val calls_live)" = "true" ] && ok "the partner's yes completes it: on" || bad "both"
# a rejection by either ends it
off "${U}1" calls_live null "'OFF'" "'Again'" > /dev/null
R4=$(req "${U}3" calls_live null "'Again'")
[ "$(dec "${U}1" "$R4" false null "'Not today'" "->> 'status'")" = "rejected" ] && [ "$(val calls_live)" = "false" ] && ok "either can reject; nothing changes" || bad "reject"
# a former partner's yes no longer counts
R5=$(req "${U}3" calls_live null "'Calls ready again'")
[ "$(dec "${U}2" "$R5" true "'ON'" null "->> 'waiting_for'")" = "owner" ] && ok "the partner says yes first; waiting for the owner" || bad "partner first"
v=$(pswap "${U}8" "Partner changed"); [ "$v" = true ] || bad "partner to 8: $v"
[ "$(dec "${U}1" "$R5" true "'ON'" null "->> 'waiting_for'")" = "partner" ] && [ "$(val calls_live)" = "false" ] && ok "after the partner changes, the former partner's yes doesn't count" || bad "former partner"
[ "$(dec "${U}8" "$R5" true "'ON'" null "->> 'status'")" = "applied" ] && ok "the new partner's yes completes it" || bad "new partner"
# nothing without a partner
off "${U}1" calls_live null "'OFF'" "'Again'" > /dev/null
[ "$(pswap "" "No partner for now")" = "true" ] && [ "$(if zown_now; then q "select count(*) from public.audit_logs where action = 'admin.owner_changed' and new_data ->> 'change' = 'clear_partner' and entity_id::text = '${U}8'"
    else q "select count(*) from public.audit_logs where action = 'admin.partner_cleared'"; fi)" = "1" ] \
  && ok "the owner clears the partner (audited)" || bad "clear"
R6=$(req "${U}1" calls_live null "'No partner'")
[ "$(dec "${U}6" "$R6" true "'ON'")" = "PARTNER_NOT_SET" ] && [ "$(val calls_live)" = "false" ] && ok "without a partner nothing can be switched on" || bad "no partner"
[ "$(off "${U}8" email_live null "'OFF'" "'Former partner'")" = "APPROVER_REQUIRED" ] && ok "a former partner can't switch off" || bad "former off"
srv "select public.zella_live_switch_cancel('${U}1', '$R6')" > /dev/null
v=$(pswap "${U}2" "Partner back"); [ "$v" = true ] || bad "partner to 2: $v"

# a business's full service, the same way
[ "$(off "${U}4" full_service "'$A'" "'OFF'" "'Wrong bookings'")" = "APPROVER_REQUIRED" ] && ok "on call can't put a business in message only" || bad "mo on call"
S3=$(ask "${U}4" full_service "'$A'" "'Owner reports wrong bookings'" "->> 'id'")
[ "$(q "select business_id || '/' || severity from public.platform_alerts where kind = 'live_switch_stop_asked' and status = 'open'")" = "$A/urgent" ] && ok "on call asks; the alert names the business" || bad "mo ask"
[ "$(off "${U}2" full_service "'$A'" "'OFF'" "'Confirmed wrong bookings'" "->> 'changed'")" = "true" ] && [ "$(srv "select public.zella_message_only('$A')::text || public.zella_message_only('$B')::text")" = "truefalse" ] \
  && [ "$(q "select status from public.live_switch_stop_asks where id = '$S3'")" = "switched_off" ] && ok "the partner puts that business (only) in message only; the ask closes" || bad "mo partner"
[ "$(ask "${U}4" full_service "'$A'" "'Again'")" = "ALREADY_OFF" ] && ok "asking again for a business in message only is refused" || bad "mo ask again"
R7=$(req "${U}3" full_service "'$A'" "'Bookings fixed'")
[ "$(dec "${U}2" "$R7" true "'ON'" null "->> 'status'")" = "waiting" ] && [ "$(srv "select public.zella_message_only('$A')")" = "t" ] && ok "back to full service: one yes is not enough" || bad "full half"
[ "$(dec "${U}1" "$R7" true "'ON'" null "->> 'status'")" = "applied" ] && [ "$(srv "select public.zella_message_only('$A')")" = "f" ] && ok "both yeses: full service again" || bad "full both"

# a yes counts only for the role its giver held when giving it and still holds (AA2, AA13)
cancel() { srv "select public.zella_live_switch_cancel('${U}1', '$1')" > /dev/null; }
R9=$(req "${U}3" calls_live null "'Ops asks first'")
v=$(pswap "${U}3" "Ops lead is the partner now"); [ "$v" = true ] || bad "partner to 3: $v"
v=$(dec "${U}1" "$R9" true "'ON'" null "->> 'waiting_for'")
[ "$v" = "partner" ] && [ "$(val calls_live)" = "false" ] && ok "a request made before its asker became the partner is not the partner's yes" || bad "requester kind at request: $v"
[ "$(dec "${U}3" "$R9" true "'ON'")" = "OWN_REQUEST" ] && ok "and the asker still can't approve it (cancel and ask again)" || bad "requester partner own"
cancel "$R9"; v=$(pswap "${U}2" "Partner back"); [ "$v" = true ] || bad "partner to 2: $v"
R10=$(req "${U}3" calls_live null "'Calls ready'")
[ "$(dec "${U}2" "$R10" true "'ON'" null "->> 'waiting_for'")" = "owner" ] || bad "partner yes first"
# an overlap made before zella_platform_partner_guard existed (or with triggers off): the vote rule still holds
q "set session_replication_role = replica; update public.platform_admins set role = 'zella_owner' where user_id = '${U}2'" > /dev/null
v=$(pswap "${U}8" "New partner after a promotion"); [ "$v" = true ] || bad "partner to 8: $v"
v=$(dec "${U}8" "$R10" true "'ON'" null "->> 'waiting_for'")
[ "$v" = "owner" ] && [ "$(val calls_live)" = "false" ] && ok "a former partner's yes is not reused as an owner's yes after a promotion" || bad "partner vote as owner: $v"
[ "$(dec "${U}2" "$R10" true "'ON'" null "->> 'status'")" = "applied" ] && [ "$(val calls_live)" = "true" ] && ok "the newly made owner may say yes again, as the owner: on" || bad "re-vote as owner"
off "${U}1" calls_live null "'OFF'" "'Again'" > /dev/null
q "update public.platform_admins set role = 'security_admin' where user_id = '${U}2'" > /dev/null; v=$(pswap "${U}2" "Partner back"); [ "$v" = true ] || bad "partner to 2: $v"
R11=$(req "${U}3" calls_live null "'Calls ready'")
dec "${U}2" "$R11" true "'ON'" > /dev/null
v=$(pswap "${U}8" "Swap"); [ "$v" = true ] || bad "partner to 8: $v"; v=$(pswap "${U}2" "Swap back"); [ "$v" = true ] || bad "partner to 2: $v"
v=$(dec "${U}1" "$R11" true "'ON'" null "->> 'waiting_for'")
[ "$v" = "partner" ] && [ "$(val calls_live)" = "false" ] && ok "a yes from an earlier appointment as partner doesn't count after being named again" || bad "reappointed partner: $v"
v=$(srv "select (r ->> 'waiting_for') || '/' || (r ->> 'can_decide') from jsonb_array_elements(public.zella_live_switches('${U}2') -> 'requests') r where r ->> 'id' = '$R11'")
[ "$v" = "partner/true" ] && ok "the page shows it waiting for the partner, who may say yes again" || bad "read reappointed: $v"
[ "$(dec "${U}2" "$R11" true "'ON'" null "->> 'status'")" = "applied" ] && ok "the partner's yes in the current appointment completes it" || bad "re-vote partner"
off "${U}1" calls_live null "'OFF'" "'Again'" > /dev/null
q "set session_replication_role = replica; update public.platform_admins set role = 'zella_owner' where user_id = '${U}2'" > /dev/null
R12=$(req "${U}3" calls_live null "'Calls ready'")
v=$(dec "${U}1" "$R12" true "'ON'")
[ "$v" = "PARTNER_NOT_SET" ] && [ "$(srv "select public.zella_platform_approver_kind('${U}2')")" = "owner" ] && [ "$(val calls_live)" = "false" ] \
  && ok "a partner later made an owner counts as an owner: two owner accounts never fill both places" || bad "promoted partner: $v"
q "update public.platform_admins set role = 'security_admin' where user_id = '${U}2'" > /dev/null; cancel "$R12"
# a decision waits for a partner change in progress, and then sees it
R13=$(req "${U}3" calls_live null "'Calls ready'")
dec "${U}1" "$R13" true "'ON'" > /dev/null
CLR="public.zella_platform_partner_set('${U}1', null, 'Clearing the partner')"
zown_now && CLR="public.zella_access_decide('${U}6', '$(pask "${U}2" clear_partner)', true, 'Confirmed')"
"${P[@]}" -c "set role service_role; begin; select $CLR; select pg_sleep(2); commit;" > /dev/null 2>&1 &
sleep 0.5; v=$(dec "${U}2" "$R13" true "'ON'"); wait
[ "$v" = "APPROVER_REQUIRED" ] && [ "$(val calls_live)" = "false" ] && ok "a yes given while the partner is being removed waits and then doesn't count" || bad "partner lock: $v"
v=$(pswap "${U}2" "Partner back"); [ "$v" = true ] || bad "partner to 2: $v"; cancel "$R13"
# an ask to stop waits for a switch off in progress, so it never stays open for a switch that is off
"${P[@]}" -c "set role service_role; begin; select public.zella_live_switch_off('${U}1', 'sms_live', null, 'OFF', 'Switching off now'); select pg_sleep(2); commit;" > /dev/null 2>&1 &
sleep 0.5; v=$(ask "${U}4" sms_live null "'Wrong texts'"); wait
[ "$v" = "ALREADY_OFF" ] && [ "$(q "select count(*) from public.live_switch_stop_asks where switch_key = 'sms_live' and status = 'open'")" = "0" ] \
  && ok "asking to stop a switch being switched off waits and is refused (no open ask left)" || bad "ask during off: $v"
"${P[@]}" -c "set role service_role; begin; select public.zella_live_switch_off('${U}1', 'full_service', '$B', 'OFF', 'Message only now'); select pg_sleep(2); commit;" > /dev/null 2>&1 &
sleep 0.5; v=$(ask "${U}4" full_service "'$B'" "'Wrong bookings'"); wait
[ "$v" = "ALREADY_OFF" ] && [ "$(q "select count(*) from public.live_switch_stop_asks where business_id = '$B' and status = 'open'")" = "0" ] \
  && ok "the same for a business going into message only" || bad "ask during message only: $v"
q "update public.platform_settings set value = 'true' where key = 'sms_live'; update public.live_switch_stop_asks set status = 'dismissed', closed_at = now() where status = 'open';
   delete from public.business_message_only where business_id = '$B'" > /dev/null

# access requests follow the same rule
AR=$(srv "select public.zella_access_request('${U}1', 'owner_role', '${U}5', null, null, 'Second owner account')")
[ "$(srv "select public.zella_access_decide('${U}7', '$AR', true, null)")" = "APPROVER_REQUIRED" ] && ok "a former approving admin can't decide an access request" || bad "access legacy"
[ "$(srv "select public.zella_access_decide('${U}2', '$AR', false, 'Not needed') ->> 'status'")" = "rejected" ] && ok "the partner decides it" || bad "access partner"
# the partner is never made an owner while still the partner: one account never holds both places
AR2=$(srv "select public.zella_access_request('${U}1', 'owner_role', '${U}2', null, null, 'Partner becomes an owner')")
v=$(srv "select public.zella_access_decide('${U}6', '$AR2', true, 'Yes')")
[ "$v" = "PARTNER_IS_OWNER" ] && [ "$(q "select role from public.platform_admins where user_id = '${U}2'")" = "security_admin" ] \
  && [ "$(q "select status from public.platform_access_requests where id = '$AR2'")" = "requested" ] && ok "approving the partner as an owner is refused and changes nothing" || bad "promote partner: $v"
[ "$(q "update public.platform_admins set role = 'zella_owner' where user_id = '${U}2'" 2>&1 | grep -c PARTNER_IS_OWNER)" = "1" ] && ok "also when written directly" || bad "promote partner direct"
srv "select public.zella_access_cancel('${U}1', '$AR2')" > /dev/null
# switching off something already off still cancels a waiting request to switch it on
RQ=$(req "${U}3" calls_live null "'Calls ready'")
[ "$(off "${U}1" calls_live null "'OFF'" "'Not yet'" "->> 'requests_cancelled'")" = "1" ] && [ "$(q "select status from public.live_switch_requests where id = '$RQ'")" = "cancelled" ] \
  && [ "$(val calls_live)" = "false" ] && ok "switching off a switch that is already off cancels its waiting request" || bad "off cancels request"
q "insert into public.business_message_only (business_id, reason, set_by) values ('$B', 'Test', '${U}1')" > /dev/null
RQ=$(req "${U}3" full_service "'$B'" "'Bookings fixed'")
[ "$(off "${U}2" full_service "'$B'" "'OFF'" "'Not yet'" "->> 'changed'")" = "false" ] && [ "$(q "select status from public.live_switch_requests where id = '$RQ'")" = "cancelled" ] \
  && ok "the same for a business already in message only" || bad "mo off cancels request"
q "delete from public.business_message_only where business_id = '$B'" > /dev/null

# ---- review 6182355085
# a 300 character reason never stops a switch off ("Switched off: " is cut to the column's 300)
LONG=$(printf 'r%.0s' $(seq 300))
RL=$(req "${U}3" calls_live null "'Calls ready again'")
[ "$(off "${U}1" calls_live null "'OFF'" "'$LONG'" "->> 'requests_cancelled'")" = "1" ] && [ "$(q "select status || '/' || length(decision_reason) from public.live_switch_requests where id = '$RL'")" = "cancelled/300" ] \
  && ok "a switch off with a 300 character reason cancels the waiting request; the decision reason is cut to 300" || bad "long reason off"
q "insert into public.business_message_only (business_id, reason, set_by) values ('$B', 'Test', '${U}1')" > /dev/null
RL=$(req "${U}3" full_service "'$B'" "'Bookings fixed again'")
[ "$(off "${U}2" full_service "'$B'" "'OFF'" "'$LONG'" "->> 'requests_cancelled'")" = "1" ] && ok "the same for message only with a 300 character reason" || bad "long reason message only"
q "delete from public.business_message_only where business_id = '$B'" > /dev/null
# switch off and the final approval take one lock for the switch, also with no setting row: the off waits, then turns it off
q "delete from public.platform_settings where key = 'calls_live'" > /dev/null
RA=$(req "${U}3" calls_live null "'Calls ready'")
dec "${U}1" "$RA" true "'ON'" "'Owner agrees'" > /dev/null
TMPD=$(mktemp -d)
( PGAPPNAME=zap1 "${P[@]}" -c "set client_min_messages = warning" -c "begin" -c "set local role service_role" \
    -c "select public.zella_live_switch_decide('${U}2', '$RA', true, 'ON', 'Partner agrees') ->> 'status'" -c "reset role" -c "select pg_sleep(3)" -c "commit" > "$TMPD/a1" 2>&1 ) &
UP=no; for i in $(seq 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zap1' and query like 'select pg_sleep%'")" = 1 ] && { UP=yes; break; }; sleep 0.1; done
( PGAPPNAME=zof1 "${P[@]}" -c "set client_min_messages = warning" -c "set role service_role" -c "select public.zella_live_switch_off('${U}1', 'calls_live', null, 'OFF', 'Stop calls') ->> 'changed'" > "$TMPD/o1" 2>&1 ) &
OW=no; for i in $(seq 25); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zof1' and wait_event_type = 'Lock'")" = 1 ] && { OW=yes; break; }; sleep 0.1; done
wait
[ "$UP/$OW" = yes/yes ] && grep -q applied "$TMPD/a1" && grep -qx true "$TMPD/o1" && [ "$(val calls_live)" = "false" ] \
  && ok "the final approval of a switch with no setting row and a switch off at once: the off waits, then turns it off" || bad "approval and off: $UP/$OW off=$(cat "$TMPD/o1") value=$(val calls_live)"
rm -rf "$TMPD"
# a decision that waits past the request's deadline is expired, never applied
RE=$(req "${U}3" calls_live null "'Calls ready once more'")
q "update public.live_switch_requests set expires_at = clock_timestamp() + interval '1500 milliseconds' where id = '$RE'" > /dev/null
TMPD=$(mktemp -d)
( PGAPPNAME=zpp1 "${P[@]}" -c "begin" -c "lock table public.platform_partner in exclusive mode" -c "select pg_sleep(3)" -c "commit" > /dev/null 2>&1 ) &
UP=no; for i in $(seq 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zpp1' and query like 'select pg_sleep%'")" = 1 ] && { UP=yes; break; }; sleep 0.1; done
v=$(dec "${U}1" "$RE" true "'ON'" "'Owner agrees'" "->> 'status'"); wait; rm -rf "$TMPD"
[ "$UP/$v/$(q "select status from public.live_switch_requests where id = '$RE'")" = "yes/expired/expired" ] && ok "a decision that waited past the deadline is expired (the time after the locks)" || bad "late decision: $UP $v"
# Review 6195833250: the partner's decision waits for their own deactivation in flight without holding the switch's
# lock, so the other owner's switch off (INC-1) goes straight through; the decision is then refused
RD=$(req "${U}3" calls_live null "'Calls ready a third time'")
dec "${U}1" "$RD" true "'ON'" "'Owner agrees'" > /dev/null
TMPD=$(mktemp -d)
DEACT="public.zella_admin_access_set('${U}1', '${U}2', 'security_admin', false, null, null, 'security_admin', true) -> 'after' ->> 'is_active'"
if zown_now; then
  [ "$(srv "select $DEACT")" = OWNER_CHANGE_NEEDS_REQUEST ] && [ "$(q "select is_active from public.platform_admins where user_id = '${U}2'")" = t ] \
    && ok "one owner alone can't deactivate the partner" || bad "partner deactivated by one owner"
  DEACT="(public.zella_access_decide('${U}6', '$(pask "${U}2" deactivate)', true, 'Confirmed') ->> 'status' <> 'applied')::text"
fi
( PGAPPNAME=zdeact "${P[@]}" -c "set client_min_messages = warning" -c "begin" -c "set local role service_role" \
    -c "select $DEACT" \
    -c "reset role" -c "select pg_sleep(3)" -c "commit" > "$TMPD/deact" 2>&1 ) &
UP=no; for i in $(seq 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zdeact' and query like 'select pg_sleep%'")" = 1 ] && { UP=yes; break; }; sleep 0.1; done
( PGAPPNAME=zpdec "${P[@]}" -c "set client_min_messages = warning" -c "set role service_role" \
    -c "select public.zella_live_switch_decide('${U}2', '$RD', true, 'ON', 'Partner agrees') ->> 'status'" > "$TMPD/dec" 2>&1 ) &
AW=no; for i in $(seq 25); do [ "$(q "select count(*) from pg_stat_activity a join pg_stat_activity b on b.pid = any(pg_blocking_pids(a.pid)) where a.datname = current_database() and a.application_name = 'zpdec' and b.application_name = 'zdeact'")" = 1 ] && { AW=yes; break; }; sleep 0.1; done
OFFV=$("${P[@]}" -c "set client_min_messages = warning" -c "set statement_timeout = '1500ms'" -c "set role service_role" \
    -c "select public.zella_live_switch_off('${U}6', 'calls_live', null, 'OFF', 'Stop calls now') ->> 'requests_cancelled'" 2>&1 | head -1)
STILL=$([ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zdeact'")" = 1 ] && echo yes || echo no)
wait
[ "$UP/$AW/$STILL" = yes/yes/yes ] && [ "$OFFV" = 1 ] && grep -qx false "$TMPD/deact" && grep -q 'ERROR:  APPROVER_REQUIRED' "$TMPD/dec" \
  && [ "$(val calls_live)" = "false" ] && [ "$(q "select status from public.live_switch_requests where id = '$RD'")" = cancelled ] \
  && ok "a switch off isn't held up by the partner's decision waiting for their deactivation; the decision is then refused" \
  || bad "off during a deactivation wait: $UP/$AW/$STILL off=$OFFV $(cat "$TMPD/deact" "$TMPD/dec")"
q "update public.platform_admins set is_active = true where user_id = '${U}2'" > /dev/null
srv "select public.zella_live_switch_cancel('${U}3', '$RD')" > /dev/null   # only if the check above failed
rm -rf "$TMPD"
# a direct write that switches a listed switch off closes its open asks to stop and their alert; one that leaves it on doesn't
q "update public.platform_settings set value = 'true' where key = 'email_live'" > /dev/null
SD=$(ask "${U}4" email_live null "'Wrong emails'" "->> 'id'")
srv "update public.platform_settings set updated_at = now() where key = 'email_live'" > /dev/null
[ "$(q "select status from public.live_switch_stop_asks where id = '$SD'")/$(q "select count(*) from public.platform_alerts where kind = 'live_switch_stop_asked' and dedupe_key = 'email_live' and status <> 'resolved'")" = "open/1" ] \
  && ok "a direct write that leaves the switch on keeps the ask and its alert open" || bad "direct write on"
srv "update public.platform_settings set value = 'false' where key = 'email_live'" > /dev/null
[ "$(q "select status from public.live_switch_stop_asks where id = '$SD'")/$(q "select count(*) from public.platform_alerts where kind = 'live_switch_stop_asked' and dedupe_key = 'email_live' and status <> 'resolved'")" = "switched_off/0" ] \
  && ok "a direct write that switches it off closes the ask and resolves its alert" || bad "direct write off: $(q "select status from public.live_switch_stop_asks where id = '$SD'")"

# grants
for fn in "zella_platform_is_approver(uuid)" "zella_platform_approver_kind(uuid)" "zella_platform_vote_counts(uuid,text,timestamptz)" "zella_platform_partner_named()" "zella_platform_partner_set(uuid,uuid,text)" "zella_platform_approvers(uuid)" \
          "zella_live_switch_ask_stop(uuid,text,uuid,text)" "zella_live_switch_stop_dismiss(uuid,uuid,text)" "zella_live_switch_decide(uuid,uuid,boolean,text,text)"; do
  v=$(q "select has_function_privilege('authenticated', 'public.$fn', 'execute')::text || has_function_privilege('anon', 'public.$fn', 'execute')::text || has_function_privilege('service_role', 'public.$fn', 'execute')::text")
  [ "$v" = "falsefalsetrue" ] && ok "only the server calls $fn" || bad "grant $fn: $v"
done
for t in platform_partner live_switch_approvals live_switch_stop_asks; do
  v=$(q "select c.relrowsecurity::text || has_table_privilege('authenticated', 'public.$t', 'select')::text || has_table_privilege('service_role', 'public.$t', 'insert')::text from pg_class c where c.oid = 'public.$t'::regclass")
  [ "$v" = "truefalsefalse" ] && ok "$t: row security on, nobody signed in reads it, the server key can't write it" || bad "table $t: $v"
done

if ! zown_now; then
# rollback guards
R8=$(req "${U}3" email_live null "'Waiting'")
[ "$R8" = "ALREADY_ON" ] && off "${U}1" email_live null "'OFF'" "'For rollback test'" > /dev/null && R8=$(req "${U}3" email_live null "'Waiting'")
[ "$(q "select status from public.live_switch_requests where id = '$R8'")" = "requested" ] && [ "$("${P[@]}" -f "$RB" 2>&1 | grep -c 'ROLLBACK_DRIFT: a request to switch on is waiting')" = "1" ] \
  && [ "$(state)" = "8/true/6" ] && ok "rollback refuses while a request to switch on waits" || bad "rollback with a waiting request"
srv "select public.zella_live_switch_cancel('${U}3', '$R8')" > /dev/null
q "update public.platform_settings set value = 'true' where key = 'email_live'" > /dev/null
S4=$(ask "${U}4" email_live null "'Open ask'" "->> 'id'")
[ "$(q "select status from public.live_switch_stop_asks where id = '$S4'")" = "open" ] && [ "$("${P[@]}" -f "$RB" 2>&1 | grep -c 'ROLLBACK_DRIFT: an ask to switch off is open')" = "1" ] \
  && [ "$(state)" = "8/true/6" ] && ok "rollback refuses while an ask to stop is open" || bad "rollback with an open ask"
srv "select public.zella_live_switch_stop_dismiss('${U}1', '$S4', 'Fine')" > /dev/null
q "create or replace function public.zella_live_switch_stop_dismiss(p_actor uuid, p_id uuid, p_reason text) returns text language sql as \$\$ select 'changed' \$\$" > /dev/null
[ "$("${P[@]}" -f "$F" 2>&1 | grep -c VERSION_MISMATCH)" -ge 1 ] && ok "apply refuses a changed function (VERSION_MISMATCH)" || bad "apply drift"
[ "$("${P[@]}" -f "$RB" 2>&1 | grep -c ROLLBACK_DRIFT)" -ge 1 ] && [ "$(state)" = "8/true/6" ] && ok "rollback refuses a changed function and changes nothing" || bad "rollback drift"
q "drop function public.zella_live_switch_stop_dismiss(uuid, uuid, text)" > /dev/null; "${P[@]}" -f "$F" > /dev/null 2>&1 || bad "re-apply after drift"
# the rollback takes the asks lock before the requests lock (the order a switch off takes them): while a switch off
# holds the asks lock, the rollback waits holding nothing on the requests (review 6182355085)
TMPD=$(mktemp -d)
( PGAPPNAME=zoh1 "${P[@]}" -c "begin" -c "lock table public.live_switch_stop_asks in share row exclusive mode" -c "select pg_sleep(3)" -c "commit" > /dev/null 2>&1 ) &
UP=no; for i in $(seq 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zoh1' and query like 'select pg_sleep%'")" = 1 ] && { UP=yes; break; }; sleep 0.1; done
approve
( PGAPPNAME=zrb2 "${P[@]}" -f "$RB" > "$TMPD/rb" 2>&1 ) &
RW=no; for i in $(seq 25); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zrb2' and wait_event_type = 'Lock'")" = 1 ] && { RW=yes; break; }; sleep 0.1; done
HELD=$(q "select count(*) from pg_locks l join pg_stat_activity a on a.pid = l.pid where a.application_name = 'zrb2' and l.granted and l.relation = 'public.live_switch_requests'::regclass")
wait
[ "$UP/$RW/$HELD" = "yes/yes/0" ] && ! grep -q ERROR "$TMPD/rb" && [ "$(state)" = "0/true/0" ] \
  && ok "the rollback waits for a switch off's asks lock before taking the requests lock (no deadlock), then runs" || bad "rollback lock order: $UP/$RW/held $HELD $(grep -m1 ERROR "$TMPD/rb")"
rm -rf "$TMPD"; "${P[@]}" -f "$F" > /dev/null 2>&1 || bad "re-apply after the lock order check"
# an ask to stop sent while the rollback runs never stays behind, hidden, once the rollback is done; the ask is seen
# waiting on the rollback's lock (not just run after it), and both sessions' results are checked
TMPD=$(mktemp -d); approve
( PGAPPNAME=zrbh "${P[@]}" -c "begin" -c "lock table public.live_switch_stop_asks in share row exclusive mode; select pg_sleep(2)" -f "$RB" > "$TMPD/rb" 2>&1; echo "exit $?" >> "$TMPD/rb" ) &
UP=no; for i in $(seq 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zrbh' and query like '%pg_sleep%'")" = 1 ] && { UP=yes; break; }; sleep 0.1; done
( PGAPPNAME=zask "${P[@]}" -c "set client_min_messages = warning" -c "set role service_role" -c "select public.zella_live_switch_ask_stop('${U}4', 'email_live', null, 'Asked during the rollback')" > "$TMPD/ask" 2>&1 ) &
AW=no; for i in $(seq 25); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zask' and wait_event_type = 'Lock'")" = 1 ] && { AW=yes; break; }; sleep 0.1; done
wait
v=$(grep -m1 -oE 'NOT_INSTALLED|ERROR.*' "$TMPD/ask")
[ "$UP/$AW" = yes/yes ] && grep -q "exit 0" "$TMPD/rb" && ! grep -q ERROR "$TMPD/rb" && [ "$(state)" = "0/true/0" ] && [ -n "$v" ] \
  && [ "$(q "select count(*) from public.live_switch_stop_asks where status = 'open'")" = "0" ] \
  && ok "an ask to stop that waits for the rollback is refused, not kept hidden ($v)" || bad "ask during rollback: $UP/$AW $v $(state) $(grep -m1 ERROR "$TMPD/rb")"
rm -rf "$TMPD"
q "update public.live_switch_stop_asks set status = 'dismissed', closed_at = now() where status = 'open'" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 || bad "re-apply after the rollback race"
n=$(q "select (select count(*) from public.live_switch_approvals) || '/' || (select count(*) from public.live_switch_stop_asks) || '/' || (select count(*) from public.platform_partner)")
approve
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(state)" = "0/true/0" ] && [ "$(fp)" = "$orig" ] \
  && [ "$(q "select (select count(*) from public.live_switch_approvals) || '/' || (select count(*) from public.live_switch_stop_asks) || '/' || (select count(*) from public.platform_partner)")" = "$n" ] \
  && ok "rollback restores the six functions exactly and keeps every row ($n)" || bad "final rollback: $(state)"
[ "$(val sms_live)" = "true" ] && ok "rolling back changes no switch" || bad "rollback changed a switch"
[ "$(q "select count(*) from pg_trigger where tgname = 'zella_platform_partner_guard'")/$(q "select to_regprocedure('public.zella_platform_partner_guard()') is null")" = "0/t" ] \
  && ok "rollback removes the partner guard" || bad "rollback partner guard"

[ "$(q "select count(*) from public.audit_logs where action = 'platform.rollback_run' and new_data ->> 'migration' = 'zella_platform_approvers' and user_id = '${U}1'")" = 4 ] \
  && ok "each approved rollback is audited (platform.rollback_run, with the approving owner)" || bad "rollback audit"

# an approving owner who loses the role while the rollback runs (CodeAnt, PR #491): the rollback waits for that change
# and then refuses, so it never runs on the approval of someone who is no longer an owner (D-119)
"${P[@]}" -f "$F" > /dev/null 2>&1 || bad "re-apply before the approver race"
q "select public.zella_rollback_approve('${U}6', 'zella_platform_approvers', 'Test rollback')" > /dev/null
TMPD=$(mktemp -d)
( PGAPPNAME=zdem "${P[@]}" -c "begin" -c "update public.platform_admins set role = 'security_admin' where user_id = '${U}6'" -c "select pg_sleep(2)" -c "commit" > "$TMPD/dem" 2>&1 ) &
UP=no; for i in $(seq 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zdem' and query like 'select pg_sleep%'")" = 1 ] && { UP=yes; break; }; sleep 0.1; done
out=$("${P[@]}" -f "$RB" 2>&1); wait
[ "$UP" = yes ] && [ "$(q "select role from public.platform_admins where user_id = '${U}6'")" = security_admin ] && [[ "$out" == *ROLLBACK_NOT_APPROVED* ]] && [ "$(state)" = "8/true/6" ] \
  && ok "an approving owner demoted while the rollback runs: it waits, then refuses (ROLLBACK_NOT_APPROVED) and changes nothing" \
  || bad "approver race: up=$UP role=$(q "select role from public.platform_admins where user_id = '${U}6'") state=$(state) $(echo "$out" | grep -m1 ERROR) $(cat "$TMPD/dem")"
rm -rf "$TMPD"

# the approvals file's own rollback while only the six replaced functions are left as this file made them (its own
# functions, triggers and archive rows gone): still part of this file, so the approval mechanism stays (CodeAnt, PR #358)
q "drop trigger if exists zella_platform_partner_guard on public.platform_admins; drop trigger if exists zella_live_switch_direct_off on public.platform_settings;
   drop function if exists public.zella_live_switch_direct_off_trg(); drop function if exists public.zella_platform_partner_guard();
   drop function if exists public.zella_live_switch_stop_dismiss(uuid, uuid, text); drop function if exists public.zella_live_switch_ask_stop(uuid, text, uuid, text);
   drop function if exists public.zella_platform_approvers(uuid); drop function if exists public.zella_platform_partner_named();
   drop function if exists public.zella_platform_vote_counts(uuid, text, timestamptz); drop function if exists public.zella_platform_partner_set(uuid, uuid, text);
   drop function if exists public.zella_platform_is_approver(uuid); drop function if exists public.zella_platform_approver_kind(uuid);
   delete from public.zella_function_archive where migration = 'zella_platform_approvers'" > /dev/null
out=$("${P[@]}" -f "$REPO/sql/rollback/zella_rollback_approvals_rollback.sql" 2>&1)
[ "$(state)" = "0/true/6" ] && [[ "$out" == *ROLLBACK_BLOCKED* ]] && [ "$(q "select to_regprocedure('public.zella_rollback_approval_use(text)') is not null")" = t ] \
  && ok "the approvals file's rollback refuses while a replaced function is still this file's version (ROLLBACK_BLOCKED), keeping the approval check" \
  || bad "replaced functions only: state=$(state) $(echo "$out" | grep -m1 ERROR)"

fi
echo "$passes passed, $fails failed"; [ "$fails" = 0 ]
