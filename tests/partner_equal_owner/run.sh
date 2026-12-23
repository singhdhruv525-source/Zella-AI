#!/usr/bin/env bash
# sql/zella_partner_equal_owner.sql on an ISOLATED copy of production's schema (tests/lib/build_live.sh) with the admin
# safety chain it needs (sql/zella_admin_access_safety.sql, sql/zella_live_switches.sql, sql/zella_platform_approvers.sql),
# never production (QA-1). Made up people and businesses only (SEC-4); nothing is sent, no real switch is touched (NN-3).
# Owner decision D-80 (4 Dec 2026): Zella Voice has two owners, the owner and the partner, with exactly the same platform
# rights. Checks:
#   - before the file the partner is refused where the owner is let in (so every check below fails without it, QA-3);
#   - applies, runs twice, rolls back exactly (every changed function, trigger and constraint), runs twice, applies again;
#   - for every changed action: the partner can now do it, an admin who is not an owner still can't, another business
#     is unaffected;
#   - removing or demoting either owner (deactivate, demote, delete, clear the partner) needs both owners: one asks, the
#     other confirms, the asker never confirms, LAST_OWNER still holds; direct writes are refused;
#   - two-person rules refuse the same person twice, and nobody approves their own request (OWN_REQUEST on purges).
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
. "$REPO/tests/lib/own_state.sh" zella_partner_equal_owner zella_message_caller_match   # applied (sql/MANIFEST): the state before it, then production now
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zpeo_equal_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "${ZPG_HOST:-/var/lib/postgresql/zella-sec}" "${ZPG_PORT:-55433}" "$DB" || exit 1   # its own database: never another server's, never the shared template
if [ "$DB" = "${ZPG_TEMPLATE:-zlive}" ]; then echo "run.sh: DB must differ from ZPG_TEMPLATE" >&2; exit 1; fi
# #729: the base is production just before #678 (--until), the state this suite was written for, now that sql/MANIFEST lists #678, #725 and #727 as applied (7 Dec 2026)
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
cleanup() { [ -n "${KEEP_DB:-}" ] || psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists \"$DB\"" > /dev/null 2>&1; }
trap cleanup EXIT
F="$REPO/sql/zella_partner_equal_owner.sql"; RB="$REPO/sql/rollback/zella_partner_equal_owner_rollback.sql"
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1"; }
# a call as the server (p_actor functions), answering the refusal code or the value
srv() { "${P[@]}" -c "set client_min_messages = warning" -c "$1" 2>&1 | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | head -1; }
# a call as a signed in person (auth.uid() functions)
as() { "${P[@]}" -c "set client_min_messages = warning" -c "begin; select '' from (select set_config('request.jwt.claims', json_build_object('sub', '${U}$1', 'role', 'authenticated', 'aal', 'aal2')::text, true)) x(s); $2; commit;" 2>&1 \
  | grep -v '^$' | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | head -1; }
zown_now || for f in zella_admin_access_safety zella_live_switches zella_platform_approvers; do
  "${P[@]}" -f "${PREREQ_DIR:-$REPO/sql}/$f.sql" > /dev/null 2>&1 || { bad "needs $f"; exit 1; }
done

U=c7000000-0000-0000-0000-00000000000
A=c7000000-0000-0000-0000-0000000000a1; B=c7000000-0000-0000-0000-0000000000b1
# 1 the owner, 2 the partner (security admin role), 3 super admin, 4 billing admin, 5 security admin with security.manage,
# 6 read only, 7 a second owner role account (for the demote case)
q "insert into auth.users (id, email, invited_at) values ('${U}1','owner@peo.test',now()), ('${U}2','partner@peo.test',now()), ('${U}3','super@peo.test',now()),
     ('${U}4','billing@peo.test',now()), ('${U}5','security@peo.test',now()), ('${U}6','readonly@peo.test',now()), ('${U}7','owner2@peo.test',now());
   insert into public.platform_admins (user_id, role, is_active) values ('${U}1','zella_owner',true), ('${U}2','security_admin',true), ('${U}3','super_admin',true),
     ('${U}4','billing_admin',true), ('${U}5','support_admin',true), ('${U}6','read_only_admin',true);
   delete from public.platform_role_permissions where role in ('security_admin','billing_admin','support_admin','read_only_admin');
   insert into public.platform_role_permissions (role, permission) values ('security_admin','businesses.view'), ('billing_admin','businesses.view'),
     ('billing_admin','billing.manage'), ('support_admin','security.manage'), ('support_admin','businesses.view'), ('read_only_admin','businesses.view');
   insert into public.businesses (id, name) values ('$A', 'Partner Test Salon'), ('$B', 'Other Partner Salon')" > /dev/null || exit 1
[ "$(srv "select public.zella_platform_partner_set('${U}1', '${U}2', 'Named for the test') ->> 'partner'")" = "${U}2" ] && ok "setup: the owner names the partner" || bad "setup partner"

if ! zown_now; then
# ---- before the file: the partner is refused where the owner is let in (the gap this file closes)
[ "$(srv "select public.zella_retention_switch_set('${U}2', false, 'Before the file')")" = "OWNER_REQUIRED" ] && ok "before: the partner can't change data retention (the gap)" || bad "before: retention"
[ "$(as 2 "select public.zella_is_zella_owner()")" = "f" ] && ok "before: the partner is not a Zella Voice owner to the offer checks (the gap)" || bad "before: is_zella_owner"
[ "$(srv "select public.zella_actor_can('${U}2', 'admins.manage')")" = "f" ] && ok "before: the partner can't manage admins (the gap)" || bad "before: actor_can"

SIGS="'public.zella_is_zella_owner()','public.zella_admin_can(text)','public.zella_actor_can(uuid,text)','public.is_platform_admin()',
  'public.zella_retention_policy_set(uuid,text,integer,text,text)','public.zella_retention_switch_set(uuid,boolean,text)','public.zella_legal_hold_release(uuid,uuid,text)',
  'public.zella_recording_legal_set(uuid,boolean,text,text)','public.zella_retention_run_approve(uuid,uuid,text)','public.zella_admin_refund_decide(uuid,boolean,text)',
  'public.zella_admin_refund_raise(uuid,bigint,text)','public.zella_export_decide(uuid,uuid,boolean,text)','public.zella_delete_draft_business(uuid,uuid,text,text)',
  'public.zella_setup_voice_apply(uuid,text,uuid)','public.zella_claim_admin_alert_email(integer)','public.zella_keep_an_owner_trg()',
  'public.zella_admin_access_set(uuid,uuid,text,boolean,text,boolean,text,boolean)','public.zella_platform_partner_set(uuid,uuid,text)','public.zella_platform_approvers(uuid)',
  'public.zella_access_request(uuid,text,uuid,text,text[],text)','public.zella_access_decide(uuid,uuid,boolean,text)','public.zella_access_cancel(uuid,uuid)','public.zella_access_requests(uuid)'"
fp() { q "select md5(string_agg(md5(pg_get_functiondef(s::regprocedure)), ',' order by s)) from unnest(array[$SIGS]) s"; }
shape() { q "select md5(string_agg(conname || pg_get_constraintdef(oid), ',' order by conname)) || '/' ||
  (select count(*) from pg_trigger where tgname in ('zella_owner_change_guard','zella_keep_an_owner_partner','zella_keep_an_owner_partner_turn')) || '/' ||
  (select count(*) from pg_proc where proname in ('zella_owner_change_guard','zella_keep_an_owner_partner_trg'))
  from pg_constraint where conrelid = 'public.platform_access_requests'::regclass"; }
ORIG="$(fp)/$(shape)"
# review 6194759454: the project convention, read committed only
v=$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1 | grep -m1 -o 'ISOLATION_REQUIRED')
[ "$v" = ISOLATION_REQUIRED ] && [ "$(fp)/$(shape)" = "$ORIG" ] && ok "refuses to run at repeatable read (ISOLATION_REQUIRED), changing nothing" || bad "file isolation: $v"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)/$(shape)" != "$ORIG" ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$passes passed, $fails failed"; exit 1; }
NEW="$(fp)/$(shape)"
v=$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$RB" 2>&1 | grep -m1 -o 'ISOLATION_REQUIRED')
[ "$v" = ISOLATION_REQUIRED ] && [ "$(fp)/$(shape)" = "$NEW" ] && ok "the rollback refuses to run at repeatable read too, changing nothing" || bad "rollback isolation: $v"
[ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_partner_equal_owner'")" = "23" ] && ok "archives the 23 functions it changes first" || bad "archive count"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)/$(shape)" = "$NEW" ] && ok "applies again (no change)" || bad "second apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fp)/$(shape)" = "$ORIG" ] && ok "rollback restores every function, trigger and constraint exactly" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fp)/$(shape)" = "$ORIG" ] && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)/$(shape)" = "$NEW" ] && ok "applies again after the rollback" || bad "re-apply"
# a function changed since is refused, and nothing changes
DEF_CANCEL=$(q "select pg_get_functiondef('public.zella_access_cancel(uuid,uuid)'::regprocedure)")
q "create or replace function public.zella_access_cancel(p_actor uuid, p_id uuid) returns text language sql as \$\$ select 'drift' \$\$" > /dev/null
v=$("${P[@]}" -f "$RB" 2>&1 | grep -m1 -o 'ROLLBACK_DRIFT')
[ "$v" = "ROLLBACK_DRIFT" ] && [ "$(q "select count(*) from pg_trigger where tgname = 'zella_owner_change_guard'")" = "1" ] && ok "rollback refuses a function changed since, and changes nothing" || bad "rollback drift: $v"
q "$DEF_CANCEL" > /dev/null
[ "$(fp)/$(shape)" = "$NEW" ] || bad "restore after drift"
# a version it wasn't written for is refused before anything changes
"${P[@]}" -f "$RB" > /dev/null 2>&1
DEF_EXPORT=$(q "select pg_get_functiondef('public.zella_export_decide(uuid,uuid,boolean,text)'::regprocedure)")
q "create or replace function public.zella_export_decide(p_id uuid, p_actor uuid, p_approve boolean, p_reason text) returns text language sql as \$\$ select 'other' \$\$" > /dev/null
v=$("${P[@]}" -f "$F" 2>&1 | grep -m1 -o 'VERSION_MISMATCH')
[ "$v" = "VERSION_MISMATCH" ] && [ "$(q "select count(*) from pg_trigger where tgname = 'zella_owner_change_guard'")/$(q "select count(*) from public.zella_function_archive where migration = 'zella_partner_equal_owner'")" = "0/0" ] \
  && ok "a function it wasn't written for: VERSION_MISMATCH, nothing changes" || bad "version guard: $v"
q "$DEF_EXPORT" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)/$(shape)" = "$NEW" ] && ok "applies once the original is back" || { bad "final apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$passes passed, $fails failed"; exit 1; }
fi
# ---- one rule: either owner
[ "$(as 2 "select public.zella_is_zella_owner()")" = "t" ] && [ "$(as 1 "select public.zella_is_zella_owner()")" = "t" ] && [ "$(as 3 "select public.zella_is_zella_owner()")" = "f" ] \
  && ok "zella_is_zella_owner: the owner and the partner, never a super admin" || bad "is_zella_owner"
[ "$(as 2 "select public.zella_admin_can('admins.manage')")" = "t" ] && [ "$(as 3 "select public.zella_admin_can('admins.manage')")" = "f" ] && [ "$(as 4 "select public.zella_admin_can('admins.manage')")" = "f" ] \
  && ok "zella_admin_can: the partner holds every permission, a super admin and a billing admin still don't hold admins.manage" || bad "admin_can"
[ "$(srv "select public.zella_actor_can('${U}2', 'roles.manage')")" = "t" ] && [ "$(srv "select public.zella_actor_can('${U}4', 'roles.manage')")" = "f" ] \
  && ok "zella_actor_can: the same for a verified actor" || bad "actor_can"
[ "$(as 2 "select public.is_platform_admin()")" = "t" ] && [ "$(as 4 "select public.is_platform_admin()")" = "f" ] && ok "is_platform_admin: the partner yes, a billing admin no" || bad "is_platform_admin"
q "update public.platform_admins set is_active = false where user_id = '${U}6'" > /dev/null
[ "$(srv "select public.zella_actor_can('${U}6', 'businesses.view')")" = "f" ] && ok "an inactive admin holds nothing (fails closed)" || bad "inactive"
q "update public.platform_admins set is_active = true where user_id = '${U}6'" > /dev/null

# ---- data retention, recording and legal holds
[ "$(srv "select public.zella_retention_switch_set('${U}2', false, 'Partner switches purges off') is not null")" = "t" ] && ok "the partner sets the purge switch" || bad "partner switch: $(srv "select public.zella_retention_switch_set('${U}2', false, 'x x x')")"
[ "$(srv "select public.zella_retention_switch_set('${U}3', false, 'Super admin tries')")" = "OWNER_REQUIRED" ] && ok "a super admin still can't" || bad "super switch"
d0=$(q "select days from public.data_retention_policies where data_class = 'message_bodies'")
[ "$(srv "select (public.zella_retention_policy_set('${U}2', 'message_bodies', 700, 'pending_legal_review', 'Partner shortens it') ->> 'days')::int")" = "700" ] \
  && ok "the partner changes a retention period" || bad "partner policy: $(srv "select public.zella_retention_policy_set('${U}2', 'message_bodies', 700, 'pending_legal_review', 'Partner shortens it')")"
[ "$(srv "select public.zella_retention_policy_set('${U}4', 'message_bodies', 1, 'pending_legal_review', 'Billing tries')")" = "OWNER_REQUIRED" ] \
  && [ "$(q "select days from public.data_retention_policies where data_class = 'message_bodies'")" = "700" ] && ok "a billing admin can't, and nothing changed" || bad "billing policy"
q "update public.data_retention_policies set days = $d0 where data_class = 'message_bodies'" > /dev/null
HA=$(q "insert into public.legal_holds (business_id, reason, placed_by) values ('$A', 'Fake hold A', '${U}1') returning id" | head -1)
HB=$(q "insert into public.legal_holds (business_id, reason, placed_by) values ('$B', 'Fake hold B', '${U}1') returning id" | head -1)
[ "$(srv "select public.zella_legal_hold_release('${U}3', '$HA', 'Super admin tries')")" = "OWNER_REQUIRED" ] && ok "a super admin can't release a legal hold" || bad "super hold"
[ "$(srv "select public.zella_legal_hold_release('${U}2', '$HA', 'Counsel released it') ->> 'business_id'")" = "$A" ] \
  && [ "$(q "select released_at is null from public.legal_holds where id = '$HB'")" = "t" ] && ok "the partner releases business A's hold; business B's hold stays" || bad "partner hold"
[ "$(srv "select public.zella_recording_legal_set('${U}6', false, null, 'Read only tries')")" = "OWNER_REQUIRED" ] && ok "a read only admin can't record the legal review" || bad "readonly recording"
[ "$(srv "select public.zella_recording_legal_set('${U}2', false, null, 'Partner records it is not approved') is not null")" = "t" ] && ok "the partner records the recording legal review" \
  || bad "partner recording: $(srv "select public.zella_recording_legal_set('${U}2', false, null, 'Partner records it is not approved')")"

# ---- purge runs (owner decision, 4 Dec 2026): one approval from an owner who didn't ask; the asker never approves
run() { q "insert into public.retention_purge_runs (data_class, requested_by, request_reason, cutoff, item_count) values ('$2', '$1', 'Fake purge', now(), 0) returning id" | head -1; }
appr() { srv "select public.zella_retention_run_approve('$1', '$2', 'Looked at the list')${3:-}"; }
st() { q "select status || '/' || coalesce(owner_approved_by::text, '-') || '/' || coalesce(second_approved_by::text, '-') from public.retention_purge_runs where id = '$1'"; }
R1=$(run "${U}1" message_bodies)
[ "$(appr "${U}1" "$R1")" = "OWN_REQUEST" ] && ok "the owner who asked for a purge can't approve it (OWN_REQUEST)" || bad "own purge: $(appr "${U}1" "$R1")"
[ "$(appr "${U}5" "$R1")" = "OWNER_REQUIRED" ] && [ "$(appr "${U}3" "$R1")" = "OWNER_REQUIRED" ] && [ "$(st "$R1")" = "requested/-/-" ] \
  && ok "an admin who isn't an owner can't approve it, even with security.manage, and nothing is recorded" || bad "non-owner purge: $(appr "${U}5" "$R1") $(st "$R1")"
[ "$(appr "${U}2" "$R1" " ->> 'status'")" = "approved" ] && [ "$(st "$R1")" = "approved/${U}2/-" ] && ok "the other owner's one approval completes it: the two owners alone can run a purge" || bad "partner approves: $(st "$R1")"
[ "$(appr "${U}2" "$R1")" = "NOT_PENDING" ] && ok "an approved run can't be approved again" || bad "again"
R2=$(run "${U}2" audit_logs)
[ "$(appr "${U}2" "$R2")" = "OWN_REQUEST" ] && ok "the partner who asked can't approve it" || bad "partner own purge"
[ "$(appr "${U}1" "$R2" " ->> 'status'")" = "approved" ] && ok "the owner approves the partner's purge" || bad "owner approves: $(st "$R2")"
R3=$(run "${U}5" documents_replaced)
[ "$(appr "${U}5" "$R3")" = "OWN_REQUEST" ] && [ "$(appr "${U}3" "$R3")" = "OWNER_REQUIRED" ] && ok "an admin who isn't an owner may ask, but never approves (their own or anyone's)" || bad "non-owner asks"
[ "$(appr "${U}1" "$R3" " ->> 'status'")" = "approved" ] && [ "$(st "$R3")" = "approved/${U}1/-" ] && ok "and still needs an owner's approval, which completes it" || bad "owner completes non-owner's: $(st "$R3")"
# review 6194759454: a run half approved under the earlier rule (the owner's place filled, the second empty)
q "update public.retention_purge_runs set status = 'cancelled' where id in ('$R1','$R2','$R3')" > /dev/null   # one open run per class
R4=$(run "${U}2" message_bodies); q "update public.retention_purge_runs set owner_approved_by = '${U}1', owner_approved_at = now() where id = '$R4'" > /dev/null
[ "$(appr "${U}5" "$R4")" = "OWNER_REQUIRED" ] && [ "$(st "$R4")" = "requested/${U}1/-" ] && ok "a half approved run: an admin who isn't an owner still can't complete it" || bad "half approved non-owner: $(appr "${U}5" "$R4") $(st "$R4")"
[ "$(appr "${U}1" "$R4" " ->> 'status'")" = "approved" ] && [ "$(st "$R4")" = "approved/${U}1/-" ] \
  && ok "the owner whose earlier yes is recorded (and who didn't ask) confirms it, and the run is approved" || bad "half approved owner confirms: $(appr "${U}1" "$R4") $(st "$R4")"
R5=$(run "${U}2" audit_logs); q "update public.retention_purge_runs set owner_approved_by = '${U}3', owner_approved_at = now() where id = '$R5'" > /dev/null
[ "$(appr "${U}3" "$R5")" = "OWNER_REQUIRED" ] && [ "$(st "$R5")" = "requested/${U}3/-" ] && ok "a recorded yes from someone who isn't an owner now counts for nothing; the run stays waiting" || bad "half approved by a non-owner: $(appr "${U}3" "$R5") $(st "$R5")"
[ "$(appr "${U}1" "$R5" " ->> 'status'")" = "approved" ] && [ "$(st "$R5")" = "approved/${U}3/${U}1" ] && ok "and an owner who didn't ask approves it" || bad "owner after a non-owner's yes: $(st "$R5")"
# review 6194759454: the rollback refuses while a run approved by one owner waits to run (the earlier executor runs any approved run)
if ! zown_now; then
v=$("${P[@]}" -f "$RB" 2>&1 | grep -m1 -o 'ROLLBACK_ONE_APPROVAL_RUN')
[ "$v" = ROLLBACK_ONE_APPROVAL_RUN ] && [ "$(fp)/$(shape)" = "$NEW" ] && ok "rollback refuses while a run approved by one owner waits to run, changing nothing" || bad "rollback one approval: $v"
fi
q "update public.retention_purge_runs set status = 'cancelled' where id = '$R4'" > /dev/null
if ! zown_now; then
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fp)/$(shape)" = "$ORIG" ] && "${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)/$(shape)" = "$NEW" ] \
  && ok "once those runs are cancelled (a run approved by both, the earlier way, doesn't block), it rolls back, and applies again" || bad "rollback after cancel: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
fi
# review 6194759454 (follow up): under the earlier rule an admin who wasn't an owner filled the second place of the
# owner's run, then became the partner. Their old yes doesn't count by itself; as an owner now, they may approve afresh.
R6=$(run "${U}1" message_bodies); q "update public.retention_purge_runs set second_approved_by = '${U}2', second_approved_at = now() - interval '1 day' where id = '$R6'" > /dev/null
[ "$(st "$R6")" = "requested/-/${U}2" ] && [ "$(appr "${U}1" "$R6")" = "OWN_REQUEST" ] && ok "a run with only a second place yes from before stays waiting; its asker still can't approve" || bad "second place waiting: $(st "$R6")"
[ "$(appr "${U}2" "$R6" " ->> 'status'")" = "approved" ] && [ "$(st "$R6")" = "approved/-/${U}2" ] \
  && [ "$(q "select second_approved_at > now() - interval '1 minute' from public.retention_purge_runs where id = '$R6'")" = "t" ] \
  && ok "the partner recorded in the second place approves afresh as an owner who didn't ask (the time is now)" || bad "second place approves afresh: $(appr "${U}2" "$R6") $(st "$R6")"
q "update public.retention_purge_runs set status = 'cancelled' where id = '$R6'" > /dev/null

# ---- refunds (auth.uid() functions)
[ "$(as 2 "select public.zella_admin_refund_raise('00000000-0000-0000-0000-000000000001', 100, 'Partner raises a refund')")" = "NOT_ELIGIBLE" ] && ok "the partner passes the refund raise check (an unknown payment: NOT_ELIGIBLE, nothing written)" \
  || bad "partner refund raise: $(as 2 "select public.zella_admin_refund_raise('00000000-0000-0000-0000-000000000001', 100, 'Partner raises a refund')")"
[ "$(as 4 "select public.zella_admin_refund_raise('00000000-0000-0000-0000-000000000001', 100, 'Billing raises a refund')")" = "NOT_ALLOWED" ] && ok "a billing admin still can't raise one" || bad "billing refund raise"
[ "$(as 2 "select public.zella_admin_refund_decide('00000000-0000-0000-0000-000000000001', true, 'Partner decides a refund')")" = "NOT_FOUND" ] && ok "the partner passes the refund decision check" \
  || bad "partner refund decide: $(as 2 "select public.zella_admin_refund_decide('00000000-0000-0000-0000-000000000001', true, 'Partner decides a refund')")"
[ "$(as 3 "select public.zella_admin_refund_decide('00000000-0000-0000-0000-000000000001', true, 'Super decides a refund')")" = "NOT_ALLOWED" ] && ok "a super admin still can't decide one" || bad "super refund decide"

# ---- whole business export: decided by an owner other than the person who asked
EA=$(q "insert into public.business_export_jobs (business_id, business_name, requested_by, request_reason) values ('$A', 'Partner Test Salon', '${U}1', 'Fake export') returning id" | head -1)
EB=$(q "insert into public.business_export_jobs (business_id, business_name, requested_by, request_reason) values ('$B', 'Other Partner Salon', '${U}1', 'Fake export') returning id" | head -1)
[ "$(srv "select public.zella_export_decide('$EA', '${U}3', true, null)")" = "NOT_ALLOWED" ] && ok "a super admin can't decide an export" || bad "super export"
[ "$(srv "select public.zella_export_decide('$EA', '${U}1', true, null)")" = "OWN_REQUEST" ] && ok "the owner who asked can't decide it" || bad "own export"
[ "$(srv "select public.zella_export_decide('$EA', '${U}2', true, null)")" = "approved" ] && [ "$(q "select status from public.business_export_jobs where id = '$EB'")" = "requested" ] \
  && ok "the partner approves business A's export; business B's stays waiting" || bad "partner export: $(srv "select public.zella_export_decide('$EA', '${U}2', true, null)")"

# ---- a never finished draft: the owner role, super admin, or the partner
[ "$(srv "select public.zella_delete_draft_business('$A', '${U}4', 'Partner Test Salon', 'Billing tries')")" = "NOT_ALLOWED" ] && ok "a billing admin can't delete a draft" || bad "billing draft"
v=$(srv "select public.zella_delete_draft_business('$A', '${U}2', 'Wrong name', 'Partner tries a wrong name')")
# review 6194759454: exactly the typed name refusal, so the partner got past the owner check and nothing was deleted
[ "$v" = "NAME_MISMATCH" ] && [ "$(q "select count(*) from public.businesses where id in ('$A','$B')")" = "2" ] && ok "the partner passes the draft delete check and reaches the typed name check (NAME_MISMATCH); both businesses remain" || bad "partner draft: $v"

# ---- the setup wizard's voice
VA=fake-voice-a; VB=fake-voice-b   # today only voices on Zella Voice's own list can be stored (D-335)
if zown_now; then VA=$(q "select value -> 0 ->> 'id' from public.platform_settings where key = 'voice_tts_choices'"); VB=$(q "select value -> 1 ->> 'id' from public.platform_settings where key = 'voice_tts_choices'"); fi
q "insert into public.business_voice (business_id, voice_id, provider, updated_by) values ('$A', '$VA', 'cartesia', '${U}1'), ('$B', '$VB', 'cartesia', '${U}1')
   on conflict (business_id) do update set voice_id = excluded.voice_id" > /dev/null
[ "$(srv "select public.zella_setup_voice_apply('$A', null, '${U}6') ->> 'reason'")" = "NOT_ALLOWED" ] && ok "a read only admin can't set a business's voice" || bad "readonly voice"
[ "$(srv "select public.zella_setup_voice_apply('$A', null, '${U}2') ->> 'changed'")" = "true" ] && [ "$(q "select voice_id from public.business_voice where business_id = '$B'")" = "$VB" ] \
  && ok "the partner sets business A's voice; business B's is unchanged" || bad "partner voice: $(srv "select public.zella_setup_voice_apply('$A', null, '${U}2')")"

# ---- platform alert emails: a group only the owner held (admins.manage) now reaches the partner too
q "$(zown_now && echo "set zella.sender_setting = 'on';") insert into public.platform_settings (key, value) values ('email_live', 'true'), ('email_from_address', '\"alerts@peo.test\"') on conflict (key) do update set value = excluded.value;
   insert into public.platform_alert_rules (kind, destination, email_permission, severity) values ('peo_test_kind', 'bell_and_email', 'admins.manage', 'urgent') on conflict (kind) do update set email_permission = excluded.email_permission;
   insert into public.platform_alerts (kind, severity, title) values ('peo_test_kind', 'urgent', 'Fake alert')" > /dev/null
to=$(q "select public.zella_claim_admin_alert_email(5) -> 'to'")
grep -q 'partner@peo.test' <<< "$to" && grep -q 'owner@peo.test' <<< "$to" && ! grep -q 'billing@peo.test' <<< "$to" && ! grep -q 'super@peo.test' <<< "$to" \
  && ok "an admins.manage alert email goes to both owners, not to a billing or super admin" || bad "alert email: $to"
q "update public.platform_settings set value = 'false' where key = 'email_live'" > /dev/null

# ---- admin access: either owner manages admins; neither removes an owner alone
[ "$(srv "select public.zella_admin_access_set('${U}2', '${U}6', 'billing_admin', true, null, null, 'read_only_admin', true) -> 'after' ->> 'role'")" = "billing_admin" ] && ok "the partner changes another admin's role" || bad "partner access_set: $(srv "select public.zella_admin_access_set('${U}2', '${U}6', 'billing_admin', true, null, null, 'read_only_admin', true)")"
[ "$(srv "select public.zella_admin_access_set('${U}3', '${U}6', 'read_only_admin', true, null, null, 'billing_admin', true)")" = "OWNER_REQUIRED" ] && ok "a super admin still can't" || bad "super access_set"
q "update public.platform_admins set role = 'read_only_admin' where user_id = '${U}6'" > /dev/null
[ "$(srv "select public.zella_admin_access_set('${U}2', '${U}1', 'zella_owner', false, null, null, 'zella_owner', true)")" = "OWNER_CHANGE_NEEDS_REQUEST" ] && ok "the partner can't deactivate the owner alone" || bad "partner deactivates owner"
[ "$(srv "select public.zella_admin_access_set('${U}2', '${U}1', 'super_admin', true, 'Demote', null, 'zella_owner', true)")" = "OWNER_CHANGE_NEEDS_REQUEST" ] && ok "or demote the owner alone" || bad "partner demotes owner"
[ "$(srv "select public.zella_admin_access_set('${U}1', '${U}2', 'security_admin', false, null, null, 'security_admin', true)")" = "OWNER_CHANGE_NEEDS_REQUEST" ] && ok "the owner can't deactivate the partner alone" || bad "owner deactivates partner"
[ "$(srv "select public.zella_admin_access_set('${U}1', '${U}2', 'billing_admin', true, null, null, 'security_admin', true) -> 'after' ->> 'role'")" = "billing_admin" ] \
  && [ "$(srv "select public.zella_platform_approver_kind('${U}2')")" = "partner" ] && ok "changing the partner's platform role keeps them an owner" || bad "partner role change"
[ "$(srv "select public.zella_platform_partner_set('${U}1', null, 'Owner clears alone')")" = "OWNER_CHANGE_NEEDS_REQUEST" ] && ok "the owner can't clear the partner alone" || bad "clear alone"
[ "$(srv "select public.zella_platform_partner_set('${U}1', '${U}6', 'Owner replaces alone')")" = "OWNER_CHANGE_NEEDS_REQUEST" ] && ok "or replace the partner alone" || bad "replace alone"
[ "$(srv "select public.zella_platform_partner_set('${U}2', '${U}6', 'Partner replaces themselves')")" = "OWNER_CHANGE_NEEDS_REQUEST" ] && ok "the partner can't hand their place to someone else alone" || bad "partner hands over"
[ "$(srv "select public.zella_platform_partner_set('${U}3', '${U}6', 'Super admin names')")" = "OWNER_REQUIRED" ] && ok "a super admin can't name a partner" || bad "super names"
# direct writes with the server key, as an edge function would make them
dw() { "${P[@]}" -c "set client_min_messages = warning" -c "set role service_role" -c "$1" 2>&1 | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | head -1; }
q "grant update, delete on public.platform_admins to service_role" > /dev/null
[ "$(dw "update public.platform_admins set is_active = false where user_id = '${U}1'")" = "OWNER_CHANGE_NEEDS_REQUEST" ] && ok "a direct write can't deactivate the owner" || bad "direct deactivate"
[ "$(dw "update public.platform_admins set is_active = false where user_id = '${U}2'")" = "OWNER_CHANGE_NEEDS_REQUEST" ] && ok "or the partner" || bad "direct partner"
[ "$(dw "delete from public.platform_admins where user_id = '${U}1'")" = "OWNER_CHANGE_NEEDS_REQUEST" ] && ok "or delete an owner" || bad "direct delete"
[ "$(dw "update public.platform_admins set role = 'billing_admin' where user_id = '${U}6'")" = "" ] && ok "a direct write to an admin who isn't an owner still works as before" || bad "direct other"
q "revoke update, delete on public.platform_admins from service_role" > /dev/null
[ "$(q "select count(*) from public.platform_admins where user_id in ('${U}1','${U}2') and is_active")" = "2" ] && ok "both owners are still active after the refusals" || bad "owners changed"

# ---- the two-person request: one owner asks, the other confirms, the asker never does
areq() { srv "select public.zella_access_request('$1', 'owner_change', '$2', '$3', null, '${4:-Fake reason}')"; }
adec() { srv "select public.zella_access_decide('$1', '$2', ${3:-true}, ${4:-null})${5:-}"; }
[ "$(areq "${U}3" "${U}2" deactivate)" = "OWNER_REQUIRED" ] && ok "a super admin can't ask to remove an owner" || bad "super asks"
[ "$(areq "${U}1" "${U}3" deactivate)" = "NOT_AN_OWNER" ] && ok "an owner change is only about an owner" || bad "not an owner"
[ "$(areq "${U}1" "${U}2" zella_owner)" = "INVALID_OWNER_CHANGE" ] && [ "$(areq "${U}1" "${U}1" clear_partner)" = "INVALID_OWNER_CHANGE" ] && [ "$(areq "${U}1" "${U}2" billing_admin)" = "INVALID_OWNER_CHANGE" ] \
  && ok "only deactivate, clear the partner (of the partner) or another role (of the owner role) can be asked" || bad "invalid change"
RQ=$(areq "${U}1" "${U}2" deactivate)
[[ "$RQ" =~ ^[0-9a-f-]{36}$ ]] && ok "the owner asks to deactivate the partner" || bad "ask: $RQ"
[ "$(areq "${U}1" "${U}2" clear_partner)" = "REQUEST_OPEN" ] && ok "one open request per owner" || bad "request open"
[ "$(adec "${U}1" "$RQ")" = "OWN_REQUEST" ] && ok "the asker can't confirm it" || bad "asker confirms: $(adec "${U}1" "$RQ")"
[ "$(adec "${U}3" "$RQ")" = "APPROVER_REQUIRED" ] && ok "a super admin can't confirm it" || bad "super confirms"
[ "$(srv "select (r ->> 'can_decide')::text || '/' || (r ->> 'kind') from jsonb_array_elements(public.zella_access_requests('${U}2') -> 'requests') r where r ->> 'id' = '$RQ'")" = "true/owner_change" ] \
  && [ "$(srv "select (r ->> 'can_decide')::text from jsonb_array_elements(public.zella_access_requests('${U}1') -> 'requests') r where r ->> 'id' = '$RQ'")" = "false" ] \
  && ok "the list says the other owner (here the one it is about) decides, never the asker" || bad "list can_decide"
[ "$(adec "${U}2" "$RQ" false "'Not yet'" " ->> 'status'")" = "rejected" ] && [ "$(srv "select public.zella_platform_approver_kind('${U}2')")" = "partner" ] && ok "the other owner can say no, and nothing changes" || bad "reject"
RQ=$(areq "${U}1" "${U}2" deactivate)
[ "$(srv "select public.zella_access_cancel('${U}3', '$RQ')")" = "NOT_ALLOWED" ] && ok "a super admin can't cancel an owner's request" || bad "super cancel"
[ "$(srv "select public.zella_access_cancel('${U}2', '$RQ')")" = "cancelled" ] && ok "either owner can cancel it" || bad "partner cancel: $(srv "select public.zella_access_cancel('${U}2', '$RQ')")"
RQ=$(areq "${U}1" "${U}2" clear_partner "The partner leaves")
[ "$(adec "${U}2" "$RQ" true null " ->> 'status'")" = "applied" ] && [ "$(q "select count(*) from public.platform_partner")" = "0" ] && [ "$(srv "select public.zella_platform_approver_kind('${U}2')")" = "" ] \
  && ok "the partner confirms; the partner is cleared and is no longer an owner" || bad "clear applied: $(adec "${U}2" "$RQ")"
[ "$(q "select count(*) from public.audit_logs where action = 'admin.owner_changed' and entity_id = '${U}2'")" = "1" ] && ok "audited (admin.owner_changed, before and after)" || bad "audit"
[ "$(srv "select public.zella_platform_approvers('${U}1') ->> 'can_set_partner'")" = "true" ] && ok "with no partner, the owner may name one again" || bad "can_set_partner none"
[ "$(srv "select public.zella_platform_partner_set('${U}1', '${U}2', 'Named again') ->> 'partner'")" = "${U}2" ] && ok "the owner names the partner again" || bad "rename"
[ "$(srv "select public.zella_platform_approvers('${U}2') ->> 'can_set_partner'")" = "false" ] && ok "while one is named, nobody changes it alone (can_set_partner false)" || bad "can_set_partner named"
# demote the owner role: the partner asks, the owner confirms
RQ=$(areq "${U}2" "${U}1" super_admin "The owner steps back")
[ "$(adec "${U}2" "$RQ")" = "OWN_REQUEST" ] && ok "the partner, who asked, can't confirm the owner's demotion" || bad "partner own"
[ "$(adec "${U}1" "$RQ" true null " ->> 'status'")" = "applied" ] && [ "$(q "select role from public.platform_admins where user_id = '${U}1'")" = "super_admin" ] \
  && ok "the owner confirms; the owner role becomes super admin" || bad "demote: $(adec "${U}1" "$RQ")"
if ! zown_now; then
# review 6194759454: the partner is now the only owner; the earlier functions let in only the owner role, so the rollback
# refuses until an active admin holds it again
B4="$(fp)/$(shape)"; v=$("${P[@]}" -f "$RB" 2>&1 | grep -m1 -o 'ROLLBACK_NO_OWNER_ROLE')
[ "$v" = ROLLBACK_NO_OWNER_ROLE ] && [ "$(fp)/$(shape)" = "$B4" ] && [ "$(q "select count(*) from pg_trigger where tgname = 'zella_owner_change_guard'")" = 1 ] \
  && [ "$(srv "select public.zella_platform_approver_kind('${U}2')")" = "partner" ] && ok "rollback refuses while no active admin holds the owner role (ROLLBACK_NO_OWNER_ROLE), changing nothing" || bad "rollback with no owner role: $v"
fi
# LAST_OWNER: the partner is now the only owner
RQ=$(areq "${U}2" "${U}2" deactivate "Leaving")
[[ "$RQ" =~ ^[0-9a-f-]{36}$ ]] && ok "an owner may ask about themselves" || bad "self ask: $RQ"
[ "$(adec "${U}3" "$RQ")" = "APPROVER_REQUIRED" ] && [ "$(adec "${U}2" "$RQ")" = "OWN_REQUEST" ] && ok "but with no other owner, nobody can confirm it" || bad "no other owner"
q "update public.platform_access_requests set status = 'cancelled' where id = '$RQ'" > /dev/null
v=$("${P[@]}" -c "delete from public.platform_partner" 2>&1 | grep -m1 -o 'LAST_OWNER')
[ "$v" = "LAST_OWNER" ] && [ "$(q "select count(*) from public.platform_partner")" = "1" ] && ok "the last owner's partner place can't be cleared (LAST_OWNER)" || bad "partner last owner: $v"
v=$("${P[@]}" -c "update public.platform_admins set is_active = false where user_id = '${U}2'" 2>&1 | grep -m1 -o 'LAST_OWNER')
[ "$v" = "LAST_OWNER" ] && ok "and the last owner can't be deactivated, even by the database owner (LAST_OWNER)" || bad "admin last owner: $v"
v=$("${P[@]}" -c "delete from public.platform_admins where user_id = '${U}2'" 2>&1 | grep -m1 -o 'LAST_OWNER')
[ "$v" = "LAST_OWNER" ] && ok "or deleted" || bad "delete last owner: $v"
# two owner role accounts and the partner: a removal that would leave one passes, then both remaining remove each other
q "update public.platform_admins set role = 'zella_owner' where user_id = '${U}1'" > /dev/null
R_A=$(areq "${U}1" "${U}2" clear_partner "Clear"); R_B=$(areq "${U}2" "${U}1" deactivate "Deactivate")
[ "$(adec "${U}2" "$R_A" true null " ->> 'status'")" = "applied" ] && ok "the partner confirms being cleared; the owner remains" || bad "clear 2: $(adec "${U}2" "$R_A")"
[ "$(adec "${U}1" "$R_B")" = "APPROVER_REQUIRED" ] || [ "$(adec "${U}1" "$R_B")" = "LAST_OWNER" ] && [ "$(q "select is_active from public.platform_admins where user_id = '${U}1'")" = "t" ] \
  && ok "the owner's own deactivation, asked by the former partner, can't leave Zella Voice with no owner" || bad "last owner by request"

# ---- two-person rule: the same person never counts twice (live switch on)
q "update public.platform_access_requests set status = 'cancelled' where status = 'requested'" > /dev/null
[ "$(srv "select public.zella_platform_partner_set('${U}1', '${U}2', 'Named for the switch test') ->> 'partner'")" = "${U}2" ] || bad "rename for switch"
q "insert into public.platform_settings (key, value) values ('sms_live', 'false') on conflict (key) do update set value = excluded.value" > /dev/null
LS=$(srv "select public.zella_live_switch_request_on('${U}1', 'sms_live', null, 'Owner asks')")
[ "$(srv "select public.zella_live_switch_decide('${U}1', '$LS', true, 'ON', null)")" = "OWN_REQUEST" ] && ok "switching on: the owner who asked can't approve their own request" || bad "switch own"
[ "$(srv "select public.zella_live_switch_decide('${U}2', '$LS', true, 'ON', null) ->> 'status'")" = "applied" ] && ok "the partner's yes is the second owner's" || bad "switch partner: $(srv "select public.zella_live_switch_decide('${U}2', '$LS', true, 'ON', null)")"
q "update public.platform_settings set value = 'false' where key = 'sms_live'" > /dev/null

# ---- review 6194759454: an owner whose own removal commits while their confirmation waits is refused after the wait
# three owners (two owner role accounts and the partner); 7 confirms 1's removal and holds it; 1 confirms 7's meanwhile
q "update public.platform_access_requests set status = 'cancelled' where status = 'requested';
   insert into public.platform_admins (user_id, role, is_active) values ('${U}7', 'zella_owner', true) on conflict (user_id) do update set role = 'zella_owner', is_active = true" > /dev/null
RQ7=$(areq "${U}2" "${U}7" deactivate "Remove the second owner role account"); RQ1=$(areq "${U}2" "${U}1" deactivate "Remove the first owner role account")
TMPD=$(mktemp -d)
( PGAPPNAME=zpeo1 "${P[@]}" -c "set client_min_messages = warning" -c "begin" -c "select public.zella_access_decide('${U}7', '$RQ1', true, null) ->> 'status'" \
    -c "select pg_sleep(3)" -c "commit" > "$TMPD/first" 2>&1 ) &
UP=no; for i in $(seq 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zpeo1' and query like 'select pg_sleep%'")" = 1 ] && { UP=yes; break; }; sleep 0.1; done
( PGAPPNAME=zpeo2 "${P[@]}" -c "set client_min_messages = warning" -c "select public.zella_access_decide('${U}1', '$RQ7', true, null) ->> 'status'" > "$TMPD/second" 2>&1 ) &
AW=no; for i in $(seq 25); do [ "$(q "select count(*) from pg_stat_activity a join pg_stat_activity b on b.pid = any(pg_blocking_pids(a.pid)) where a.datname = current_database() and a.application_name = 'zpeo2' and b.application_name = 'zpeo1'")" = 1 ] && { AW=yes; break; }; sleep 0.1; done
wait
[ "$UP/$AW" = yes/yes ] && grep -qx applied "$TMPD/first" && grep -q 'ERROR:  APPROVER_REQUIRED' "$TMPD/second" \
  && [ "$(q "select is_active from public.platform_admins where user_id = '${U}1'")/$(q "select is_active from public.platform_admins where user_id = '${U}7'")" = "f/t" ] \
  && [ "$(q "select status from public.platform_access_requests where id = '$RQ7'")" = requested ] \
  && ok "a confirmation that waited while its own owner was removed is refused (APPROVER_REQUIRED); the other owner stays" \
  || bad "owner removed during a wait: $UP/$AW $(cat "$TMPD/first" "$TMPD/second") $(q "select string_agg(user_id::text || '=' || is_active, ' ') from public.platform_admins where user_id in ('${U}1','${U}7')")"
rm -rf "$TMPD"

echo "$passes passed, $fails failed"
[ "$fails" -eq 0 ]
