#!/usr/bin/env bash
# The invitation emails switch (#169 rebuild R6, docs/admin/PR169_REBUILD_PLAN.md item 8; owner decision D-113; NN-3,
# ARC-8, SEC-7, TEN-1, PRV-7), sql/zella_invite_email_gate.sql.
# Checks: before (no switch, no gate); refuses repeatable read; applies, twice, the switch added off and a re-run never
# changes it; the gate (server only; an unknown invitation; off: a dry run recorded once on that invitation's business,
# without the email address, and the answer says not live; on: live and nothing recorded); the switch is a normal live
# switch (a direct write can't turn it on, two people turn it on, one turns it off); rollback (refuses while on and
# while a request waits, and waits for the switch's lock; keeps the dry run records, twice); drift refused.
# Isolated server only (tests/lib/aiphone_fixtures.sh); never production (QA-1). Nothing is emailed. Made up data only.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; DB=${DB:-zr6_invitegate}
. "$REPO/tests/lib/aiphone_fixtures.sh"
F="$REPO/sql/zella_invite_email_gate.sql"; RB="$REPO/sql/rollback/zella_invite_email_gate_rollback.sql"
K=auth_invite_emails_live
fns() { q "select count(*) from pg_proc where proname = 'zella_invite_email_gate'"; }
setting() { q "select coalesce((select value::text from public.platform_settings where key = '$K'), 'none')"; }
catalog() { q "select count(*) from public.live_switch_catalog where key = '$K'"; }
INV=$(q "insert into public.business_invitations (business_id, email, owner_name, role, status, expires_at, invited_by)
         values ('$A', 'new.staff@example.com', 'Test Staff', 'staff', 'pending', now() + interval '14 days', '${U}1') returning id" | head -1)
OWN=$(q "insert into public.business_invitations (business_id, email, owner_name, role, status, expires_at, invited_by)
         values ('$B', 'new.owner@example.com', 'Test Owner', 'owner', 'pending', now() + interval '7 days', '${U}3') returning id" | head -1)
gate() { srv "select public.zella_invite_email_gate('$1', ${2:-null})${3:-}"; }
dry() { q "select count(*) from public.audit_logs where action = 'invitation.email_dry_run' and entity_id = '$1'"; }

# before: nothing stops an invitation email (no switch, no gate)
[ "$(fns)/$(setting)" = "0/none" ] && ok "before: there is no switch and no gate" || bad "before: $(fns)/$(setting)"

[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(fns)" = 0 ] \
  && ok "refuses to run at repeatable read, changing nothing" || bad "isolation"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fns)/$(setting)/$(catalog)" = "1/false/1" ] && ok "applies: the gate, and the switch in the live switch list, off" \
  || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
M1=$(q "select md5(pg_get_functiondef('public.zella_invite_email_gate(uuid,uuid)'::regprocedure))")
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(setting)" = false ] && [ "$(q "select md5(pg_get_functiondef('public.zella_invite_email_gate(uuid,uuid)'::regprocedure))")" = "$M1" ] \
  && ok "applies again with no change" || bad "second apply"

# who may run it
[[ "$("${P[@]}" -c "set role authenticated" -c "select public.zella_invite_email_gate('$INV', null)" 2>&1)" == *"permission denied"* ]] && ok "a signed in session can't run it (server only, SEC-7)" || bad "authenticated"
[[ "$("${P[@]}" -c "set role anon" -c "select public.zella_invite_email_gate('$INV', null)" 2>&1)" == *"permission denied"* ]] && ok "signed out callers can't run it" || bad "anon"
[ "$(gate ca000000-0000-0000-0000-0000000009ff)" = NOT_FOUND ] && ok "an unknown invitation is NOT_FOUND" || bad "unknown"

# off: a dry run, recorded on the invitation's own business, no email address
[ "$(gate "$INV" "'${U}1'" " ->> 'live'")" = false ] && ok "while off the answer is not live (send nothing)" || bad "off answer: $(gate "$INV" "'${U}1'")"
[ "$(dry "$INV")" = 1 ] && [ "$(q "select business_id || '/' || user_id || '/' || (new_data ->> 'role') || '/' || (new_data ->> 'kind') from public.audit_logs where action = 'invitation.email_dry_run' and entity_id = '$INV'")" = "$A/${U}1/staff/staff" ] \
  && ok "a dry run is recorded once, on the invitation's business, with who and the role" || bad "dry run row"
[ "$(q "select count(*) from public.audit_logs where action = 'invitation.email_dry_run' and (new_data::text ilike '%example.com%' or old_data::text ilike '%example.com%')")" = 0 ] \
  && ok "the dry run keeps no email address (PRV-7)" || bad "email in audit"
[ "$(gate "$OWN" "'${U}3'" " ->> 'live'")" = false ] && [ "$(q "select business_id || '/' || (new_data ->> 'kind') from public.audit_logs where action = 'invitation.email_dry_run' and entity_id = '$OWN'")" = "$B/owner" ] \
  && ok "an owner invitation is held too, recorded on its own business" || bad "owner dry run"
[ "$(q "select count(*) from public.audit_logs where action = 'invitation.email_dry_run' and business_id = '$C'")" = 0 ] && ok "no other business gets a record (TEN-1)" || bad "other business"
[ "$(q "select status from public.business_invitations where id = '$INV'")" = pending ] && ok "the invitation itself is unchanged (saved, not sent)" || bad "invitation changed"

# a normal live switch: a direct write can't turn it on; two people turn it on; one turns it off
[ "$(srv "update public.platform_settings set value = 'true'::jsonb where key = '$K'")" = SECOND_PERSON_REQUIRED ] && [ "$(setting)" = false ] \
  && ok "a direct write with the server key can't turn it on" || bad "direct on"
ID=$(srv "select public.zella_live_switch_request_on('${U}1', '$K', null, 'Send invitation emails again')")
[ "$(setting)" = false ] && [ "$(srv "select public.zella_live_switch_decide('${U}1', '$ID', true, 'ON', 'me again')")" = OWN_REQUEST ] && ok "asking isn't enough, and the asker can't approve" || bad "own approve"
srv "select public.zella_live_switch_decide('${U}2', '$ID', true, 'ON', 'Partner agrees')" > /dev/null
[ "$(setting)" = true ] && ok "the second owner's approval turns it on" || bad "on: $(setting)"
B4=$(dry "$INV")
[ "$(gate "$INV" "'${U}1'" " ->> 'live'")" = true ] && [ "$(dry "$INV")" = "$B4" ] && ok "while on the answer is live and nothing is recorded" || bad "on answer"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(setting)" = true ] && ok "a re-run never changes the owners' choice" || bad "re-run changed it"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_SWITCH_ON* ]] && [ "$(fns)" = 1 ] && ok "rollback refuses while the switch is on" || bad "rollback while on"
srv "select public.zella_live_switch_off('${U}1', '$K', null, 'OFF', 'Stop invitation emails')" > /dev/null
[ "$(setting)" = false ] && ok "one owner turns it off alone" || bad "off: $(setting)"
ID2=$(srv "select public.zella_live_switch_request_on('${U}1', '$K', null, 'Ask again')")
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_REQUEST_WAITING* ]] && [ "$(fns)" = 1 ] && ok "rollback refuses while a request to turn it on waits" || bad "rollback request"
srv "select public.zella_live_switch_cancel('${U}1', '$ID2')" > /dev/null

# CodeAnt on #704: the rollback takes the switch's own lock (the one zella_live_switch_request_on and _decide take), so a
# request can't slip in between its checks and the removal: while another session holds it, the rollback waits
"${P[@]}" -c "select pg_advisory_lock(hashtextextended('zella_live_switch:$K:', 0)), pg_sleep(4)" > /dev/null 2>&1 & HOLD=$!
sleep 1
[[ "$("${P[@]}" -c "set lock_timeout = '1s'" -f "$RB" 2>&1)" == *"lock timeout"* ]] && [ "$(fns)/$(catalog)" = "1/1" ] \
  && ok "rollback waits for the switch's lock (a request to turn it on can't slip in), changing nothing" || bad "rollback lock"
wait "$HOLD"
ROWS=$(q "select count(*) from public.audit_logs where action = 'invitation.email_dry_run'")
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fns)/$(setting)/$(catalog)" = "0/none/0" ] && ok "rollback removes the gate and the switch" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fns)/$(setting)/$(catalog)" = "0/none/0" ] && ok "rollback runs twice" || bad "second rollback"
[ "$(q "select count(*) from public.audit_logs where action = 'invitation.email_dry_run'")" = "$ROWS" ] && ok "rollback keeps the dry run records" || bad "rollback rows"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(setting)" = false ] && ok "applies again after the rollback, off" || bad "re-apply"
q "do \$\$ begin execute replace(pg_get_functiondef('public.zella_invite_email_gate(uuid,uuid)'::regprocedure), 'begin', 'begin  '); end \$\$" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "a changed gate stops the migration" || bad "migration drift"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(fns)" = 1 ] && ok "a changed gate stops the rollback, changing nothing" || bad "rollback drift"
finish
