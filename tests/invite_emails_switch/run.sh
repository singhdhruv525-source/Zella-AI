#!/usr/bin/env bash
# The invitation emails switch (#169 rebuild R6, docs/admin/PR169_REBUILD_PLAN.md item 8; owner decision D-113; NN-3,
# ARC-8, SEC-7, TEN-1, PRV-7), sql/zella_invite_email_gate.sql.
# Checks: before (no switch, no gate); refuses repeatable read; applies, twice, the switch added off and a re-run never
# changes it; the gate (server only; an unknown invitation; off: a dry run recorded once on that invitation's business,
# without the email address, and the answer says not live; on: live and nothing recorded); the switch is a normal live
# switch (a direct write can't turn it on, two people turn it on, one turns it off); rollback (refuses while on and
# while a request waits, and waits for the switch's lock; keeps the dry run records, twice); drift refused.
# D-187: Send again (zella_resend_invitation) while off is refused INVITE_EMAILS_OFF after authorization, changing
# nothing (no 14 more days, no limit counted); on, it re-dates as before; all four of main's versions apply and roll back.
# Isolated server only (tests/lib/aiphone_fixtures.sh); never production (QA-1). Nothing is emailed. Made up data only.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; DB=${DB:-zr6_invitegate}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "${ZPG_HOST:-/var/lib/postgresql/zella-sec}" "${ZPG_PORT:-55433}" "$DB" || exit 1   # its own database: never another server's, never the shared template
# zella_invite_email_gate is applied (sql/MANIFEST): the copy is built just before it, its own file then applied here
export AIPHONE_UNTIL=${AIPHONE_UNTIL:-zella_invite_email_gate}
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
# D-187 (owner, 5 Dec 2026): Send again (zella_resend_invitation) while invitation emails are off changes nothing.
# U8 owns business A, U9 owns business B (members, signed in); EXP is an expired staff invitation of A.
q "insert into auth.users (id, email) values ('${U}8', 'owner.a@example.com'), ('${U}9', 'owner.b@example.com');
   insert into public.business_members (business_id, user_id, role, status) values ('$A', '${U}8', 'owner', 'active'), ('$B', '${U}9', 'owner', 'active')" > /dev/null
EXP=$(q "insert into public.business_invitations (business_id, email, owner_name, role, status, invited_at, expires_at, invited_by)
         values ('$A', 'late.staff@example.com', 'Late Staff', 'staff', 'expired', now() - interval '20 days', now() - interval '6 days', '${U}8') returning id" | head -1)
RFN="'public.zella_resend_invitation(uuid)'::regprocedure"
rmd5() { q "select md5(pg_get_functiondef($RFN))"; }
# Send again as a signed in member ($1 the user, $2 the invitation): the stable code, or ok
resend() { local out; out=$("${P[@]}" -c "set client_min_messages = warning" -c "select set_config('request.jwt.claims', '{\"sub\":\"$1\",\"role\":\"authenticated\"}', false)" \
  -c "set role authenticated" -c "select public.zella_resend_invitation('$2')" 2>&1 >/dev/null)
  if [ -z "$out" ]; then echo ok; else sed -nE '0,/^ERROR/s/^ERROR: +([A-Z_]+).*/\1/p' <<< "$out"; fi; }
row() { q "select status || '/' || expires_at || '/' || coalesce(invited_at::text, '') from public.business_invitations where id = '$1'"; }
hits() { q "select coalesce(sum(hits), 0) from public.rate_limits where key like 'invite:business:$A%'"; }
PROD_MD5=$(rmd5)
# D-199 (owner, 5 Dec 2026): Send again's checks, limits and re-dating run in zella_staff_invite_resend, which staff-invite
# calls right before the email (server only); $1 actor, $2 invitation; the answer is ok or a stable code
SR() { srv "select public.zella_staff_invite_resend('$2', '$1', '[[\"invite-email:invitation:$2:60\", 1, 60]]'::jsonb)"; }
allhits() { q "select coalesce(sum(hits), 0) from public.rate_limits"; }
audits() { q "select count(*) from public.audit_logs"; }

# before: nothing stops an invitation email (no switch, no gate)
[ "$(fns)/$(setting)" = "0/none" ] && ok "before: there is no switch and no gate" || bad "before: $(fns)/$(setting)"
BEF=$(q "insert into public.business_invitations (business_id, email, owner_name, role, status, invited_at, expires_at, invited_by)
         values ('$A', 'before.staff@example.com', 'Before Staff', 'staff', 'expired', now() - interval '20 days', now() - interval '6 days', '${U}8') returning id" | head -1)
[ "$(resend "${U}8" "$BEF")" != INVITE_EMAILS_OFF ] && [ "$(q "select status || '/' || (expires_at > now() + interval '13 days') from public.business_invitations where id = '$BEF'")" = "pending/true" ] \
  && ok "before: Send again reopens an expired invitation for 14 more days, with no switch asked" || bad "before resend: $(row "$BEF")"

[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(fns)" = 0 ] \
  && ok "refuses to run at repeatable read, changing nothing" || bad "isolation"
# CodeAnt on #704 (P1, D-113): turning this switch on must take the two owners, which sql/zella_platform_approvers.sql
# provides; without it the file refuses and changes nothing
q "alter function public.zella_platform_is_approver(uuid) rename to zella_platform_is_approver_hidden" > /dev/null
OUT=$("${P[@]}" -f "$F" 2>&1)
q "alter function public.zella_platform_is_approver_hidden(uuid) rename to zella_platform_is_approver" > /dev/null
[[ "$OUT" == *"VERSION_MISMATCH"*zella_platform_approvers* ]] && [ "$(fns)/$(setting)/$(catalog)" = "0/none/0" ] && [ "$(rmd5)" = "$PROD_MD5" ] \
  && ok "without the two owner approval rule (zella_platform_approvers.sql) it refuses, changing nothing" || bad "approvers prerequisite: $OUT"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fns)/$(setting)/$(catalog)" = "1/false/1" ] && ok "applies: the gate, and the switch in the live switch list, off" \
  || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
M1=$(q "select md5(pg_get_functiondef('public.zella_invite_email_gate(uuid,uuid)'::regprocedure))")
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(setting)" = false ] && [ "$(q "select md5(pg_get_functiondef('public.zella_invite_email_gate(uuid,uuid)'::regprocedure))")" = "$M1" ] \
  && ok "applies again with no change" || bad "second apply"

# D-187: Send again while invitation emails are off (the switch is off now): authorization first, then the switch, and
# nothing changes (no 14 more days, no rate limit counted, no email)
R0=$(row "$EXP"); H0=$(hits)
[ "$(resend "${U}9" "$EXP")" = NOT_ALLOWED ] && ok "another business's owner is still NOT_ALLOWED first (authorization before the switch, TEN-3)" || bad "other owner: $(resend "${U}9" "$EXP")"
[ "$(resend "${U}8" "$EXP")" = INVITE_EMAILS_OFF ] && ok "while off, Send again is refused with INVITE_EMAILS_OFF (D-187)" || bad "off resend: $(resend "${U}8" "$EXP")"
[ "$(row "$EXP")" = "$R0" ] && ok "while off, the invitation is unchanged: still expired, no 14 more days (D-187)" || bad "changed: $(row "$EXP") was $R0"
[ "$(hits)" = "$H0" ] && ok "while off, nothing is counted against the business's invitation limits" || bad "hits $(hits) was $H0"
[ "$(resend "${U}8" "$INV")" = INVITE_EMAILS_OFF ] && [ "$(q "select status from public.business_invitations where id = '$INV'")" = pending ] \
  && ok "a pending invitation is refused the same way and stays as it was" || bad "pending resend"
# CodeAnt on #704 (P2): Send again reads the switch under the switch's own lock (shared), so it can't race a switch-off:
# while a switch change holds that lock, Send again waits for it (here it times out, changing nothing)
"${P[@]}" -c "select pg_advisory_lock(hashtextextended('zella_live_switch:$K:', 0)), pg_sleep(4)" > /dev/null 2>&1 & HOLD=$!
sleep 1
LOCKED=$("${P[@]}" -c "set lock_timeout = '1s'" -c "select set_config('request.jwt.claims', '{\"sub\":\"${U}8\",\"role\":\"authenticated\"}', false)" \
  -c "set role authenticated" -c "select public.zella_resend_invitation('$EXP')" 2>&1)
wait "$HOLD"
[[ "$LOCKED" == *"lock timeout"* ]] && [ "$(row "$EXP")" = "$R0" ] && ok "Send again waits for a switch change in progress (the switch's lock), changing nothing" || bad "resend lock: $LOCKED"
[ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_invite_email_gate' and signature = 'public.zella_resend_invitation(uuid)' and definition_md5 = '$PROD_MD5'")" = 1 ] \
  && ok "the replaced Send again is archived once, exactly as it was" || bad "archive"
[[ "$(q "select array_to_string(proacl, ',') from pg_proc where oid = $RFN")" == *authenticated=X* ]] && ok "signed in members can still call Send again (grants kept)" || bad "grants"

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
# D-199: the business app's database call no longer re-dates (even while on); the server step does, once
R1=$(row "$EXP"); H1=$(allhits)
[ "$(resend "${U}8" "$EXP")" = ok ] && [ "$(row "$EXP")" = "$R1" ] && [ "$(allhits)" = "$H1" ] \
  && ok "D-199: zella_resend_invitation no longer changes or counts anything, even while on" || bad "rpc still re-dates: $(row "$EXP")"
[[ "$("${P[@]}" -c "set role authenticated" -c "select public.zella_staff_invite_resend('$EXP', '${U}8', '[]')" 2>&1)" == *"permission denied"* ]] \
  && ok "D-199: a signed in session can't call the server step (SEC-7)" || bad "server step grant"
[ "$(SR "${U}9" "$EXP")" = NOT_ALLOWED ] && [ "$(row "$EXP")" = "$R1" ] && ok "D-199: another business's owner is refused against the invitation's own business, nothing changes (TEN-3)" || bad "other owner: $(SR "${U}9" "$EXP")"
[ "$(SR "${U}8" "$EXP")" = ok ] && [ "$(q "select status || '/' || (expires_at > now() + interval '13 days') from public.business_invitations where id = '$EXP'")" = "pending/true" ] \
  && [ "$(q "select hits from public.rate_limits where key = 'invite-email:invitation:$EXP:60'")" = 1 ] \
  && ok "D-199: while on, the server step reopens it for 14 days and counts the email limit" || bad "on server step: $(row "$EXP")"
[ "$(SR "${U}8" "$EXP")" = TOO_MANY_EMAILS ] && [ "$(q "select hits from public.rate_limits where key = 'invite-email:invitation:$EXP:60'")" = 1 ] \
  && ok "D-199: a refused limit changes and counts nothing (the whole step rolls back)" || bad "limit refusal: $(SR "${U}8" "$EXP")"
q "delete from public.rate_limits where key like 'invite-email:invitation:$EXP:%'" > /dev/null
# CodeAnt on #704 (P2): with zella_date_cosmetics.sql applied, the day limit is the business's own day
# (zella_rate_limit_day); the server step uses it when it is there, as that version of zella_resend_invitation does.
# A stand-in records its calls here.
q "create table public.zr_day (key text, max integer, business uuid);
   create function public.zella_rate_limit_day(p_key text, p_max integer, p_business uuid) returns boolean language sql
     as \$\$ insert into public.zr_day values (p_key, p_max, p_business) returning true \$\$" > /dev/null
q "update public.business_invitations set status = 'failed' where id = '$EXP'" > /dev/null
DH=$(q "select coalesce(sum(hits), 0) from public.rate_limits where key = 'invite:business:$A:d'")
[ "$(SR "${U}8" "$EXP")" = ok ] && [ "$(q "select count(*) from public.zr_day where key = 'invite:business:$A:d' and max = 60 and business = '$A'")" = 1 ] \
  && [ "$(q "select coalesce(sum(hits), 0) from public.rate_limits where key = 'invite:business:$A:d'")" = "$DH" ] \
  && ok "the day limit follows the business's own day (zella_rate_limit_day) when date cosmetics is applied" || bad "day limit: $(q "select count(*) from public.zr_day")"
q "drop function public.zella_rate_limit_day(text, integer, uuid); drop table public.zr_day;
   delete from public.rate_limits where key like 'invite-email:invitation:$EXP:%'" > /dev/null
RON=$(row "$EXP")
B4=$(dry "$INV")
[ "$(gate "$INV" "'${U}1'" " ->> 'live'")" = true ] && [ "$(dry "$INV")" = "$B4" ] && ok "while on the answer is live and nothing is recorded" || bad "on answer"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(setting)" = true ] && ok "a re-run never changes the owners' choice" || bad "re-run changed it"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_SWITCH_ON* ]] && [ "$(fns)" = 1 ] && ok "rollback refuses while the switch is on" || bad "rollback while on"
srv "select public.zella_live_switch_off('${U}1', '$K', null, 'OFF', 'Stop invitation emails')" > /dev/null
[ "$(setting)" = false ] && ok "one owner turns it off alone" || bad "off: $(setting)"
# D-199: the server step reads the switch under its own lock (shared): while a switch change holds it, it waits
"${P[@]}" -c "select pg_advisory_lock(hashtextextended('zella_live_switch:$K:', 0)), pg_sleep(4)" > /dev/null 2>&1 & HOLD=$!
sleep 1
LK=$("${P[@]}" -c "set lock_timeout = '1s'" -c "set role service_role" -c "select public.zella_staff_invite_resend('$EXP', '${U}8', '[]')" 2>&1)
wait "$HOLD"
[[ "$LK" == *"lock timeout"* ]] && [ "$(row "$EXP")" = "$RON" ] && ok "D-199: the server step waits for a switch change in progress, changing nothing" || bad "server step lock: $LK"
# D-199: switched off between the press (staff-invite's first check said on) and the email: the server step refuses,
# and the invitation, every limit and the audit log are unchanged (D-187: Send again while off changes nothing)
H2=$(allhits); A2=$(audits)
[ "$(SR "${U}8" "$EXP")" = INVITE_EMAILS_OFF ] && [ "$(row "$EXP")" = "$RON" ] && [ "$(allhits)" = "$H2" ] && [ "$(audits)" = "$A2" ] \
  && ok "D-199: switched off between the press and the email: nothing changes, no limit counted, no audit row" || bad "off between: $(SR "${U}8" "$EXP") $(row "$EXP")"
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
[ "$(rmd5)" = "$PROD_MD5" ] && [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_invite_email_gate'")" = 0 ] \
  && ok "rollback puts Send again back exactly (md5) and removes its archive row" || bad "rollback resend: $(rmd5)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fns)/$(setting)/$(catalog)" = "0/none/0" ] && ok "rollback runs twice" || bad "second rollback"
[ "$(q "select count(*) from public.audit_logs where action = 'invitation.email_dry_run'")" = "$ROWS" ] && ok "rollback keeps the dry run records" || bad "rollback rows"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(setting)" = false ] && ok "applies again after the rollback, off" || bad "re-apply"
NEW_MD5=$(rmd5)
[ "$NEW_MD5" = 72d8d381ea0a50575411dcd0ad8bbc22 ] && ok "on production's Send again the change gives exactly the md5 the file expects" || bad "prod md5 $NEW_MD5"
# main's other three versions of Send again (date cosmetics, and either with the resend authorization check), each built
# here from main's own files: the change gives each its expected md5 and the rollback puts each back exactly
# both are main's historical versions, so both are read from main's last commit that had them (git show, never the
# working tree, never into this branch): the resend authorization check was retired from the queue (superseded by
# production's zella_staff_invite_resend, owner 15 Dec 2026), and the deploy queue repair (15 Dec 2026) rebased date
# cosmetics onto production, so its "replaced" block in this branch is now production's Send again (4046c1e0...), not
# main's date cosmetics version a0c7a9e4... that this check builds
AUTH_SRC=c2613a7e915e2c29f14fb536825ed1dcd9d00c89
DCB() { git -C "$REPO" show "$AUTH_SRC:sql/zella_date_cosmetics.sql" | sed -n '/^-- ---- replaced: public.zella_resend_invitation(uuid)/,/^end \$function\$;/p' | "${P[@]}" -f - > /dev/null; }
AUTH() { q "delete from public.zella_function_archive where migration = 'zella_invitation_resend_authorization'" > /dev/null
  git -C "$REPO" show "$AUTH_SRC:sql/zella_invitation_resend_authorization.sql" | "${P[@]}" -f - > /dev/null 2>&1; }
for v in "AUTH:9bac27f52a66cdc8211352dfad9d2396:8b2784077dd6906ed3be668af5e54171" "DCB:a0c7a9e4e89dbbe930f0b1a1aa41781b:4046c1e0284549bc77c61efcb594df12" \
         "AUTH:969860489ef3702d74d58988c103af75:f4b829df83ca6d2ae3c2dda6797c5fa1"; do
  IFS=: read -r how base want <<< "$v"
  "${P[@]}" -f "$RB" > /dev/null 2>&1; $how
  if [ "$(rmd5)" != "$base" ]; then bad "could not build version $base (got $(rmd5))"; continue; fi
  "${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(rmd5)" = "$want" ] && "${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(rmd5)" = "$want" ] \
    && [ "$(resend "${U}8" "$EXP")" = INVITE_EMAILS_OFF ] && "${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(rmd5)" = "$base" ] \
    && ok "version $base: applies (twice) to $want, refuses while off, and rolls back exactly" || bad "version $base: $(rmd5)"
done
"${P[@]}" -f "$RB" > /dev/null 2>&1; q "select 1" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(rmd5)" = f4b829df83ca6d2ae3c2dda6797c5fa1 ] || bad "re-apply on the last version"
NEW_MD5=$(rmd5)
[ "$NEW_MD5" != "$PROD_MD5" ] && ok "applied again, Send again checks the switch again" || bad "re-apply resend"
# a Send again changed by someone else stops the rollback (nothing changes) and a re-run of the migration
q "do \$\$ begin execute replace(pg_get_functiondef($RFN), 'declare i', 'declare  i'); end \$\$" > /dev/null
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(fns)" = 1 ] && ok "a changed Send again stops the rollback, changing nothing" || bad "rollback resend drift"
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "a changed Send again stops the migration" || bad "migration resend drift"
q "do \$\$ begin execute replace(pg_get_functiondef($RFN), 'declare  i', 'declare i'); end \$\$" > /dev/null
[ "$(rmd5)" = "$NEW_MD5" ] || bad "could not undo the test's own drift"
q "do \$\$ begin execute replace(pg_get_functiondef('public.zella_invite_email_gate(uuid,uuid)'::regprocedure), 'begin', 'begin  '); end \$\$" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "a changed gate stops the migration" || bad "migration drift"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(fns)" = 1 ] && ok "a changed gate stops the rollback, changing nothing" || bad "rollback drift"
finish
