#!/usr/bin/env bash
# The fallback number is enforced by the database (owner decisions D-126 and D-131 of 5 Dec 2026; REQ-BIL-34),
# sql/zella_fallback_number_required.sql. Checks: before (an owner invitation without a number, and clearing a live
# business's number, both pass: the gap); refuses repeatable read; applies, twice; the owner invitation (D-228) is
# saved as the wizard's draft during setup, but refused without a valid number when it is sent, reopened for a resend or
# written on a live business (a staff invitation isn't affected), and sent once there is one; a business can't go live (insert or
# change) without one; a live business's number can be replaced, never cleared, emptied, made invalid, pointed at a
# Zella Voice number or at its own forwarding line, also with the server key; its receptionist settings can't be deleted
# while they hold the number; a live business that has no number today still saves its other settings (checked on write
# only); a business in setup and a non-default receptionist are not checked; the DEPLOY_ORDER verify query lists live
# businesses with no valid number; rollback, twice, applies again; drift refused both ways; settings moved onto a live
# default receptionist while another session registers their number as a Zella Voice number wait and are refused;
# Resend's claim on a sent invitation is given back as sent only through zella_owner_invitation_give_back (a plain write
# back to sent is checked); the trigger DDL of the file and its rollback stops at a 2 second lock timeout (AI-12).
# Test databases: tests/lib/name_claim.sh (#740, on main), the one shared claim: run-unique names, both claimed for the
# whole run, an existing database refused; at exit only what this run made is dropped, each by its recorded OID in one
# step (rename, check, drop: a database made again under the name is kept and fails the run), a failed drop fails the
# run, and a lost claim session fails it too (tests/fallback_number_required/cleanup_test.sh checks these through this
# suite).
# Isolated server only (tests/lib/aiphone_fixtures.sh); never production (QA-1). Made up data only.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
. "$REPO/tests/lib/own_state.sh" zella_fallback_number_required   # applied: production just before this file, then production now
ZSFX=${ZSFX:-$$_$RANDOM}; DB=${DB:-zr12_fallback_$ZSFX}
[[ "$ZSFX" =~ ^[a-z0-9_]+$ ]] || { echo "REFUSED: ZSFX $ZSFX (lower case letters, digits and _ only)"; exit 1; }
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zr12_fallback_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
zella_after_build() { zclaim_record; }   # called by the fixtures right after build_live made the database
zclaim_check   # the claim session still holds the names, right before the fixtures build
. "$REPO/tests/lib/aiphone_fixtures.sh"
[ -n "$ZCLAIM_DB_OID" ] || { echo "FAIL the database's OID was not recorded; $DB is kept"; exit 1; }
# (a state from before an applied file is built without any template, so then there is none to record)
[ "$ZCLAIM_TPL_NEW" = 0 ] || [ -n "$ZCLAIM_TPL_OID" ] || { zo=$(zclaim_oid "$ZPG_TEMPLATE") && [ -z "$zo" ]; } || { echo "FAIL the template's OID was not recorded; $ZPG_TEMPLATE is kept (drop it by hand)"; exit 1; }
# a session of another run is never seen: run-unique application names, every look limited to this run's database, and
# the activity snapshot cleared before each look (each psql call is its own session too)
appwait() {   # $1 application name, $2 wait event: up to 10 seconds
  local n=0; until [ "$("${P[@]}" -c "select pg_stat_clear_snapshot()" -c "select count(*) from pg_stat_activity where datname = current_database() and application_name = '$1' and wait_event = '$2'" | tail -1)" = 1 ]; do
    n=$((n + 1)); [ $n -gt 200 ] && { echo "TIMEOUT waiting for $1 $2"; return 1; }; sleep 0.05; done; }
F="$REPO/sql/zella_fallback_number_required.sql"; RB="$REPO/sql/rollback/zella_fallback_number_required_rollback.sql"
fns() { q "select count(*) from pg_proc where proname in ('zella_fallback_number', 'zella_fallback_number_guard', 'zella_owner_invitation_give_back', 'zella_deletion_freeze_mark')"; }
agent() { q "with a as (insert into public.ai_agents (business_id, name, is_default, agent_type) values ('$1', 'Receptionist', $2, 'receptionist') returning id)
              insert into public.ai_agent_configs (agent_id, business_id, escalation_rules) select id, '$1', '$3'::jsonb from a returning agent_id"; }
setfb() { q "update public.ai_agent_configs set escalation_rules = escalation_rules || '{\"fallback_number\": $2}'::jsonb where agent_id = '$1'" 2>&1 | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | grep -v '^DETAIL' | head -1; }
fb() { q "select escalation_rules ->> 'fallback_number' from public.ai_agent_configs where agent_id = '$1'"; }
# the error code a statement stops with, or nothing (defined before its first use: CodeAnt round on #681, adc4005b)
inv() { q "$1" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+).*/\1/p' | head -1; }
invite() { q "insert into public.business_invitations (business_id, email, owner_name, invited_by, role) values ('$1', '$2', 'Test Person', '${U}1', '$3')" 2>&1 | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | grep -v '^DETAIL' | head -1; }
live() { q "update public.businesses set onboarding_status = 'active' where id = '$1'" 2>&1 | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | grep -v '^DETAIL' | head -1; }
VERIFY="$(sed -n '/^-- fallback-verify-start/,/^-- fallback-verify-end/p' "$REPO/docs/admin/deploy-steps/202612230130-fallback-number-required.md" | grep -v '^--')"
# the DEPLOY_ORDER verify step names every function the file makes with its md5, and each matches what was applied
# (backend review of #681): lines "- `public.<function>`: `<md5>`" between fallback-md5-start and fallback-md5-end
check_pins() {
  PINS=$(sed -n '/fallback-md5-start/,/fallback-md5-end/p' "$REPO/docs/admin/deploy-steps/202612230130-fallback-number-required.md" | sed -nE 's/^ *- `(public\.[^`]+)`: `([0-9a-f]{32})`.*/\1 \2/p')
  r=""; while read -r fn want; do [ -n "$fn" ] && r="$r$fn=$([ "$(q "select md5(pg_get_functiondef('$fn'::regprocedure))")" = "$want" ] && echo ok || echo WRONG) "; done <<< "$PINS"
  [ "$r" = "public.zella_fallback_number(uuid,text)=ok public.zella_fallback_number_guard()=ok public.zella_owner_invitation_give_back(uuid,timestamptz,timestamptz)=ok public.zella_deletion_freeze_mark()=ok public.zella_business_deletion_cancel(uuid)=ok " ] \
    && ok "the DEPLOY_ORDER verify step pins all five functions, each as applied" || bad "DEPLOY_ORDER pins: '$r'"
}
if zown_now; then   # production now: nothing is applied; the rule is there as it was tested in part 1, and it refuses
  check_pins
  [ "$(q "select count(*) from pg_trigger where tgname = 'zella_fallback_number_guard'")" = 5 ] && ok "the five triggers are there" || bad "triggers"
  DA=$(q "select id from public.ai_agents where business_id = '$A' and is_default")
  [ "$(setfb "$DA" null)" = FALLBACK_NUMBER_REQUIRED ] && [ -n "$(fb "$DA")" ] && ok "a live business's number can't be cleared" || bad "clear: $(fb "$DA")"
  [ "$(setfb "$DA" '"+15125550990"')" = "" ] && [ "$(fb "$DA")" = "+15125550990" ] && ok "a live business's number can be replaced" || bad "replace: $(fb "$DA")"
  [ "$(invite "$S" owner0@aiphone.test owner)" = "" ] \
    && [ "$(inv "update public.business_invitations set status = 'sent', updated_at = now() where email = 'owner0@aiphone.test'")" = FALLBACK_NUMBER_REQUIRED ] \
    && ok "a business in setup: the owner invitation saves as a draft and isn't sent without a number" || bad "owner invitation"
  [ -n "$VERIFY" ] && [ "$(q "$VERIFY")" = "" ] && ok "the DEPLOY_ORDER verify query lists no live business" || bad "verify: $(q "$VERIFY")"
  finish; exit
fi
GA=$(agent "$A" true '{"fallback_number": "+15125550999", "transfer_number": "+15125550990"}' | head -1)
GB=$(agent "$B" true '{}' | head -1)
GS=$(agent "$S" true '{}' | head -1)
GX=$(agent "$A" false '{"fallback_number": "+15125550997"}' | head -1)
q "update public.businesses set setup_data = jsonb_build_object('integrations', jsonb_build_object('phone', jsonb_build_object('forward_from', '+15125550101'))) where id in ('$A', '$S')" > /dev/null

[ -n "$VERIFY" ] && [ "$(q "$VERIFY" | tr '\n' ' ')" = "$B|Birch Test Salon $C|Cedar Test Dental " ] && ok "the DEPLOY_ORDER verify query lists the live business with no valid number (read only)" || bad "verify: $(q "$VERIFY" | tr '\n' ' ')"
# a live business whose default receptionist has no settings, and a spare receptionist whose settings hold a number
# (as a business made before this file can be): the race below moves the spare's settings onto the default
NM=$(q "insert into public.businesses (name, onboarding_status) values ('Move Race', 'active') returning id" | head -1)
GM=$(q "insert into public.ai_agents (business_id, name, is_default, agent_type) values ('$NM', 'Receptionist', true, 'receptionist') returning id" | head -1)
GMS=$(agent "$NM" false '{"fallback_number": "+15125550979"}' | head -1)
[ -n "$NM" ] && [ -n "$GM" ] && [ -n "$GMS" ] || bad "fixture: the move race business"
[ "$(invite "$S" owner0@aiphone.test owner)" = "" ] && [ "$(setfb "$GA" null)" = "" ] && ok "before: an owner invitation without a number and clearing a live number both pass (the gap)" || bad "before"
setfb "$GA" '"+15125550999"' > /dev/null; q "delete from public.business_invitations where email = 'owner0@aiphone.test'" > /dev/null
[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(fns)" = 0 ] && ok "refuses repeatable read, changing nothing" || bad "isolation"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fns)" = 4 ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(q "select count(*) from pg_trigger where tgname = 'zella_fallback_number_guard'")" = 5 ] && ok "applies again (five triggers)" || bad "twice"
check_pins
# settings saved for the first time on a live business's default receptionist (CodeAnt on #681, adc4005b): a live
# default with no settings row can't get an invalid fallback number by an insert; an insert without one (its other
# settings) is allowed, as an unchanged missing number never blocks other edits; a valid one is allowed
[ "$(inv "insert into public.ai_agent_configs (agent_id, business_id, escalation_rules) values ('$GM', '$NM', '{\"fallback_number\": \"+15125550201\"}')")" = FALLBACK_LOOPS ] \
  && [ "$(inv "insert into public.ai_agent_configs (agent_id, business_id, escalation_rules) values ('$GM', '$NM', '{\"fallback_number\": \"not a number\"}')")" = FALLBACK_NUMBER_NOT_ALLOWED ] \
  && ok "a first settings row for a live default receptionist can't bring an invalid fallback number (a Zella Voice number, or not a number)" || bad "insert invalid on a live default"
[ "$(q "begin; insert into public.ai_agent_configs (agent_id, business_id, escalation_rules) values ('$GM', '$NM', '{\"fallback_number\": \"+15125550975\"}') returning agent_id; rollback;" 2>&1 | head -1)" = "$GM" ] \
  && [ "$(q "begin; insert into public.ai_agent_configs (agent_id, business_id, escalation_rules) values ('$GM', '$NM', '{}') returning agent_id; rollback;" 2>&1 | head -1)" = "$GM" ] \
  && ok "a valid number, or no number (other settings), is saved" || bad "insert valid or none on a live default"
[ "$(q "select count(*) from public.ai_agent_configs where agent_id = '$GM'")" = 0 ] || bad "fixture: the move race default must keep no settings"

# 1. creation can't finish without the number (owner decision, option A, 6 Dec 2026): the wizard's Owner step saves a
# draft owner invitation before Phone & integrations, so a draft during setup is allowed; sending it is not
claim() { inv "update public.business_invitations set status = 'sent', updated_at = now() where email = '$1'"; }
st() { q "select status from public.business_invitations where email = '$1'"; }
[ "$(invite "$S" owner1@aiphone.test owner)" = "" ] && [ "$(st owner1@aiphone.test)" = pending ] && ok "the wizard's draft owner invitation saves during setup without a number" || bad "draft"
[ "$(claim owner1@aiphone.test)" = FALLBACK_NUMBER_REQUIRED ] && [ "$(st owner1@aiphone.test)" = pending ] && ok "Finish setup's claim (to sent, before the email) is refused without a fallback number" || bad "claim"
[ "$(inv "update public.business_invitations set status = 'failed' where email = 'owner1@aiphone.test'")" = "" ] \
  && [ "$(inv "update public.business_invitations set status = 'pending' where email = 'owner1@aiphone.test'")" = "" ] && ok "the Owner step may save a failed draft again during setup" || bad "draft again"
[ "$(inv "insert into public.business_invitations (business_id, email, owner_name, invited_by, role, status) values ('$S', 'owner9@aiphone.test', 'Test Person', '${U}1', 'owner', 'sent')")" = FALLBACK_NUMBER_REQUIRED ] \
  && ok "an owner invitation can't be written as sent without one" || bad "insert sent"
[ "$(inv "insert into public.business_invitations (business_id, email, owner_name, invited_by, role, status) values ('$S', 'staff9@aiphone.test', 'Test Person', '${U}1', 'staff', 'sent')")" = "" ] \
  && [ "$(invite "$S" staff1@aiphone.test staff)" = "" ] && ok "a staff invitation isn't affected" || bad "staff invite"
[ "$(setfb "$GS" '"+15125550101"')" = "" ] && [ "$(claim owner1@aiphone.test)" = FALLBACK_NUMBER_REQUIRED ] && ok "a number that would loop doesn't count (a business in setup may still save it)" || bad "loop setup"
setfb "$GS" '"+15125550201"' > /dev/null
[ "$(claim owner1@aiphone.test)" = FALLBACK_NUMBER_REQUIRED ] && ok "a Zella Voice number doesn't count" || bad "zella number"
[ "$(setfb "$GS" '"(512) 555-0996"')" = "" ] && [ "$(claim owner1@aiphone.test)" = "" ] && [ "$(st owner1@aiphone.test)" = sent ] && ok "with a valid number the owner invitation is sent" || bad "valid claim"
# Resend reopens a sent invitation (to pending, with a send lease) before it emails: checked; giving a claim back after
# the email switch went off (to pending or failed, the time as it was) isn't
setfb "$GS" null > /dev/null
[ "$(inv "update public.business_invitations set status = 'pending', updated_at = now() + interval '7 minutes' where email = 'owner1@aiphone.test'")" = FALLBACK_NUMBER_REQUIRED ] \
  && [ "$(st owner1@aiphone.test)" = sent ] && ok "Resend's reopen (a send lease) is refused without a number" || bad "resend reopen"
[ "$(inv "update public.business_invitations set status = 'pending', updated_at = now() - interval '1 minute' where email = 'owner1@aiphone.test'")" = "" ] \
  && ok "a claim given back (no email went out) is never refused" || bad "unclaim"
setfb "$GS" '"(512) 555-0996"' > /dev/null
# Resend's give-back from a sent invitation (backend review of #681, P2): Resend reopened it (sent to pending, with a
# send lease) while the number was valid; the number then stopped being valid before the email, and the give-back must
# restore 'sent' at its old time. A plain write back to sent is refused like any move to sent, so the server gives it
# back with zella_owner_invitation_give_back (server only): exactly that claim, only while the lease is the one given
[ "$(claim owner1@aiphone.test)" = "" ] && [ "$(st owner1@aiphone.test)" = sent ] || bad "fixture: a sent owner invitation"
IID=$(q "select id from public.business_invitations where email = 'owner1@aiphone.test'")
# as a real send leaves it: emailed (invited_at) and linked to the owner's account (auth_user_id)
q "update public.business_invitations set invited_at = now() - interval '1 day', auth_user_id = '${U}1' where id = '$IID'" > /dev/null
T0=$(q "select updated_at from public.business_invitations where id = '$IID'")
LEASE=$(q "update public.business_invitations set status = 'pending', updated_at = now() + interval '7 minutes' where id = '$IID' returning updated_at" | head -1)
[ -n "$LEASE" ] && [ "$(st owner1@aiphone.test)" = pending ] || bad "fixture: Resend's reopen"
setfb "$GS" null > /dev/null
[ "$(inv "update public.business_invitations set status = 'sent', updated_at = '$T0' where id = '$IID'")" = FALLBACK_NUMBER_REQUIRED ] && [ "$(st owner1@aiphone.test)" = pending ] \
  && ok "(the review's case) a plain write back to sent is refused once the number is gone" || bad "plain give-back"
gb() { srv "select public.zella_owner_invitation_give_back('$IID', '$1', '$2')"; }
WRONG=$(q "select '$LEASE'::timestamptz + interval '1 second'")
[ "$(gb "$WRONG" "$T0")" = f ] && [ "$(st owner1@aiphone.test)" = pending ] && ok "a give-back that doesn't name the open lease changes nothing" || bad "give-back, wrong lease: $(gb "$WRONG" "$T0")"
[ "$(gb "$LEASE" "$LEASE")" = BAD_GIVE_BACK ] && ok "a give-back must go back to a time before the lease" || bad "give-back time: $(gb "$LEASE" "$LEASE")"
[ "$(gb "$LEASE" "$T0")" = t ] && [ "$(q "select status || '|' || (updated_at = '$T0'::timestamptz)::text from public.business_invitations where id = '$IID'")" = "sent|true" ] \
  && ok "the server gives Resend's claim back: sent, at its old time, though the number is gone" || bad "give-back: $(gb "$LEASE" "$T0") $(st owner1@aiphone.test)"
[ "$(inv "update public.business_invitations set status = 'pending', updated_at = now() + interval '7 minutes' where id = '$IID'")" = FALLBACK_NUMBER_REQUIRED ] && ok "and a new reopen is refused" || bad "reopen after give-back"
# CodeAnt on #681 (09480f81): Resend's reopen refused (the number is gone) leaves the row sent under Resend's lease
# (its claim, updated_at ahead); the server's give-back matches only a pending row, so the edge gives the lease back on
# the row as it is (owner-provision-business invitationResend): updated_at as it was, status untouched, only while the
# lease is its own. The guard lets that write through (it moves nothing to sent): sent at its old time, no lease left
SL=$(q "update public.business_invitations set updated_at = now() + interval '7 minutes' where id = '$IID' and updated_at = '$T0' returning updated_at" | head -1)
[ -n "$SL" ] && [ "$(inv "update public.business_invitations set status = 'pending', updated_at = '$SL' where id = '$IID' and status = 'sent'")" = FALLBACK_NUMBER_REQUIRED ] \
  && [ "$(gb "$SL" "$T0")" = f ] \
  && [ "$(inv "update public.business_invitations set updated_at = '$T0' where id = '$IID' and role = 'owner' and status = 'sent' and updated_at = '$SL'")" = "" ] \
  && [ "$(q "select status || '|' || (updated_at = '$T0'::timestamptz)::text from public.business_invitations where id = '$IID'")" = "sent|true" ] \
  && ok "a refused reopen: the server's give-back can't match the still-sent row, and the edge's write gives the lease back (sent, old time)" \
  || bad "refused reopen: lease $SL, $(q "select status || '|' || updated_at from public.business_invitations where id = '$IID'")"
# no way past the check: with a lease open (Resend's reopen), a give-back that doesn't match changes nothing, and a
# write to sent after it in the same transaction (Finish setup's claim of that invitation) is still refused
setfb "$GS" '"(512) 555-0996"' > /dev/null
q "update public.business_invitations set status = 'pending', updated_at = now() + interval '7 minutes' where id = '$IID'" > /dev/null
setfb "$GS" null > /dev/null
[ "$(inv "begin; select public.zella_owner_invitation_give_back('$IID', now() + interval '1 hour', now() - interval '1 day'); update public.business_invitations set status = 'sent', updated_at = now() where id = '$IID'; commit;")" = FALLBACK_NUMBER_REQUIRED ] \
  && [ "$(st owner1@aiphone.test)" = pending ] && ok "it is no way past the check: Finish setup's claim in the same transaction is still refused" || bad "marker leak: $(st owner1@aiphone.test)"
q "update public.business_invitations set status = 'pending', updated_at = now() - interval '1 minute' where id = '$IID'" > /dev/null
[ "$("${P[@]}" -c "set role authenticated" -c "select public.zella_owner_invitation_give_back('$IID', now(), now())" 2>&1 | grep -c 'permission denied')" = 1 ] && ok "signed in people can't run it (server only)" || bad "give-back grant"
# a never-sent owner invitation (no invited_at, no account) can't be marked sent through the give-back (tenant review of
# #681): the function finds nothing to give back, and the guard checks the write even with the give-back's marker set
# (a direct session can set that marker; it only ever lets through a row that was already sent)
[ "$(invite "$S" ownerns@aiphone.test owner)" = "" ] || bad "fixture: a draft owner invitation"
NID=$(q "select id from public.business_invitations where email = 'ownerns@aiphone.test'")
NT0=$(q "select updated_at from public.business_invitations where id = '$NID'")
NL=$(q "update public.business_invitations set updated_at = now() + interval '7 minutes' where id = '$NID' returning updated_at" | head -1)
[ "$(srv "select public.zella_owner_invitation_give_back('$NID', '$NL', '$NT0')")" = f ] && [ "$(st ownerns@aiphone.test)" = pending ] \
  && ok "a never-sent owner invitation can't be marked sent through the give-back" || bad "give-back of a never-sent invitation: $(st ownerns@aiphone.test)"
[ "$(inv "begin; select set_config('zella.owner_invitation_give_back', '$NID', true); update public.business_invitations set status = 'sent', updated_at = '$NT0' where id = '$NID'; commit;")" = FALLBACK_NUMBER_REQUIRED ] \
  && [ "$(st ownerns@aiphone.test)" = pending ] && ok "nor by setting the give-back's marker directly: the write is checked" || bad "marker on a never-sent invitation: $(st ownerns@aiphone.test)"
q "delete from public.business_invitations where id = '$NID'" > /dev/null
setfb "$GS" '"(512) 555-0996"' > /dev/null
# 2. going live
setfb "$GS" null > /dev/null
[ "$(live "$S")" = FALLBACK_NUMBER_REQUIRED ] && ok "a business can't go live without one" || bad "live without"
[ "$(q "insert into public.businesses (name, onboarding_status) values ('New Live', 'active')" 2>&1 | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | head -1)" = FALLBACK_NUMBER_REQUIRED ] && ok "a business can't be created live without one" || bad "insert live"
setfb "$GS" '"+15125550996"' > /dev/null
[ "$(live "$S")" = "" ] && ok "with one it goes live" || bad "live with"
# on a live business every owner invitation is checked (B is live with no number yet)
[ "$(invite "$B" ownerb@aiphone.test owner)" = FALLBACK_NUMBER_REQUIRED ] && ok "an owner invitation on a live business without a number is refused" || bad "live invite"
q "insert into public.business_invitations (business_id, email, owner_name, invited_by, role, status) values ('$B', 'ownerb2@aiphone.test', 'Test Person', '${U}1', 'staff', 'expired')" > /dev/null
[ "$(inv "update public.business_invitations set role = 'owner' where email = 'ownerb2@aiphone.test'")" = "" ] \
  && [ "$(inv "update public.business_invitations set status = 'pending' where email = 'ownerb2@aiphone.test'")" = FALLBACK_NUMBER_REQUIRED ] \
  && ok "reactivating an owner invitation on a live business without a number is refused" || bad "live reactivate"
# 3. a live business's number: replaced, never cleared
for v in null '""' '"+15125550101"'; do
  [ "$(setfb "$GA" "$v")" = FALLBACK_NUMBER_REQUIRED ] || bad "cleared with $v"; done
# not a US phone number: production's own guard (zella_agent_routing_guard, sql/zella_transfer_numbers_us.sql) refuses it first
[ "$(setfb "$GA" '"not a number"')" = FALLBACK_NUMBER_NOT_ALLOWED ] || bad "cleared with not a number"
[ "$(setfb "$GA" '"+15125550202"')" = FALLBACK_LOOPS ] || bad "made a Zella Voice number"   # D-273: its own code
[ "$(fb "$GA")" = "+15125550999" ] && ok "a live number can't be cleared, emptied, made invalid, a Zella Voice number or its own forwarding line" || bad "kept $(fb "$GA")"
[ "$(q "update public.ai_agent_configs set escalation_rules = escalation_rules - 'fallback_number' where agent_id = '$GA'" 2>&1 | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | head -1)" = FALLBACK_NUMBER_REQUIRED ] && ok "removing the key is refused too" || bad "remove key"
[ "$(srv "update public.ai_agent_configs set escalation_rules = escalation_rules || '{\"fallback_number\": \"\"}' where agent_id = '$GA'")" = FALLBACK_NUMBER_REQUIRED ] && ok "the server key is refused too (every writer)" || bad "server"
[ "$(setfb "$GA" '"+1 512 555 0888"')" = "" ] && [ "$(fb "$GA")" = "+1 512 555 0888" ] && ok "it can be replaced with another valid number" || bad "replace"
[ "$(q "update public.ai_agent_configs set escalation_rules = escalation_rules || '{\"transfer_number\": \"+15125550991\"}' where agent_id = '$GA'" 2>&1 | head -1)" = "" ] && ok "other routing edits save" || bad "other edit"
[ "$(q "delete from public.ai_agent_configs where agent_id = '$GA'" 2>&1 | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | head -1)" = FALLBACK_NUMBER_REQUIRED ] && ok "the receptionist's settings can't be deleted while they hold the number" || bad "delete"
[ "$(q "update public.ai_agent_configs set escalation_rules = '{\"emergency_enabled\": true}' where agent_id = '$GB'" 2>&1 | head -1)" = "" ] && ok "a live business with no number today still saves other settings (checked on write only)" || bad "existing"
# a routing save on a live business with no number writes an empty string where the key was missing: not a change
# (CodeAnt on #681)
[ "$(q "update public.ai_agent_configs set escalation_rules = escalation_rules || '{\"fallback_number\": \"\", \"transfer_number\": \"+15125550992\"}' where agent_id = '$GB'" 2>&1 | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | head -1)" = "" ] \
  && ok "a live business with no number saves routing that writes an empty fallback where none was" || bad "legacy empty"
[ "$(setfb "$GB" '"+15125550995"')" = "" ] && [ "$(setfb "$GB" null)" = FALLBACK_NUMBER_REQUIRED ] && ok "once it adds one, it can't clear it" || bad "B add then clear"
# what makes a number valid can't change under a live business either (CodeAnt P1 on #681): its forwarding line, and
# the Zella Voice numbers
fwd() { q "update public.businesses set setup_data = jsonb_set(coalesce(setup_data, '{}'), '{integrations,phone,forward_from}', '\"$2\"') where id = '$1'" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+).*/\1/p' | head -1; }
[ "$(fwd "$A" "+15125550888")" = FALLBACK_NUMBER_REQUIRED ] && [ "$(q "select setup_data #>> '{integrations,phone,forward_from}' from public.businesses where id = '$A'")" = "+15125550101" ] \
  && ok "a live business's forwarding line can't be changed to its fallback number (the call would loop)" || bad "forward_from loop"
[ "$(fwd "$A" "+15125550102")" = "" ] && [ "$(fwd "$A" "+15125550101")" = "" ] && ok "its forwarding line can change to another line" || bad "forward_from other"
zn() { q "insert into public.business_phone_numbers (business_id, e164, status) values ('$1', '$2', '$3') returning status" 2>&1 | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | grep -v '^DETAIL' | head -1; }
[ "$(zn "$B" "+15125550888" active)" = FALLBACK_NUMBER_REQUIRED ] && ok "a live business's fallback number can't be registered as a Zella Voice number (any business)" || bad "register fallback"
# D-273 (owner, 9 Dec 2026, "Same number cant use"): a paused Zella Voice number is still a Zella Voice number, so it
# can't be registered with a live business's fallback number either (before the ruling it could: CodeAnt on #681)
[ "$(zn "$B" "+15125550888" paused)" = FALLBACK_NUMBER_REQUIRED ] && ok "D-273: a paused Zella Voice number can't be registered with a live business's fallback number either" || bad "paused fallback number"
# a paused row already in the data: the call gate's loop check (zella_business_for_number) still forwards to it, as it
# matches only active rows of businesses not suspended or cancelled; the guard counts it as no valid fallback number,
# so the number can be replaced but nothing is checked against it as valid
q "set session_replication_role = replica; insert into public.business_phone_numbers (business_id, e164, status) values ('$B', '+15125550888', 'paused')" > /dev/null
[ "$(q "select coalesce(public.zella_business_for_number('+15125550888', null, null)::text, 'none') || ':' || coalesce(public.zella_fallback_number('$A'), 'none')")" = "none:none" ] \
  && ok "D-273: with a paused row already in the data, the guard no longer takes it as a valid fallback number" || bad "paused row read: $(q "select coalesce(public.zella_fallback_number('$A'), 'none')")"
[ "$(q "update public.business_phone_numbers set status = 'active' where e164 = '+15125550888'" 2>&1 | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | head -1)" = FALLBACK_NUMBER_REQUIRED ] \
  && ok "a paused one can't be switched on" || bad "activate fallback number"
q "delete from public.business_phone_numbers where e164 = '+15125550888'" > /dev/null
[ "$(zn "$B" "+15125550887" active)" = active ] && ok "another number registers as before" || bad "register other"
# CodeAnt nitpick on #681: while the business that has a Zella Voice number is suspended, the call gate doesn't see that
# number (zella_business_for_number skips suspended and cancelled businesses), so a live business may save it as its
# fallback. Restoring the suspended business would make that fallback invalid behind the guard's back: the restore is
# refused, and goes through once the fallback is changed
FB0=$(fb "$GA")
# (since D-273 such a save is refused, below; the clash is written as data saved before the ruling)
q "update public.businesses set suspended_at = now() where id = '$B'" > /dev/null
q "set session_replication_role = replica; update public.ai_agent_configs set escalation_rules = escalation_rules || '{\"fallback_number\": \"+15125550887\"}' where agent_id = '$GA'" > /dev/null
[ "$(fb "$GA")" = "+15125550887" ] || bad "(set up) a suspended business's number saved as a live fallback: $(fb "$GA")"
RS=$(q "update public.businesses set suspended_at = null where id = '$B'" 2>&1 | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | grep -v '^DETAIL' | head -1)
[ "$RS" = FALLBACK_NUMBER_REQUIRED ] && [ -n "$(q "select suspended_at from public.businesses where id = '$B'")" ] && [ "$(fb "$GA")" = "+15125550887" ] \
  && ok "restoring a business whose number is a live business's fallback is refused, nothing changed" \
  || bad "restore over a fallback: [$RS] suspended $(q "select suspended_at is not null from public.businesses where id = '$B'") fallback $(fb "$GA")"
# the same for a cancelled business: trading the suspension for a cancellation is allowed, lifting it is refused
q "update public.businesses set cancelled_at = now(), suspended_at = null where id = '$B'" > /dev/null
RC=$(q "update public.businesses set cancelled_at = null where id = '$B'" 2>&1 | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | grep -v '^DETAIL' | head -1)
[ "$RC" = FALLBACK_NUMBER_REQUIRED ] && [ -n "$(q "select cancelled_at from public.businesses where id = '$B'")" ] \
  && ok "nor is lifting a cancellation over it (nothing changed)" || bad "lift cancellation over a fallback: [$RC]"
q "update public.businesses set suspended_at = now(), cancelled_at = null where id = '$B'" > /dev/null
setfb "$GA" "\"$FB0\"" > /dev/null
# CodeAnt Majors on #681 (9 Dec): restoring a live business is going live again, so it needs a valid fallback number
# too: B is live with no fallback (a legacy business); lifting its suspension is refused, changing nothing, and goes
# through once it has one
# (a legacy business: its fallback cleared as before this file, the triggers out of the way for this one write only)
q "set session_replication_role = replica; update public.ai_agent_configs set escalation_rules = escalation_rules - 'fallback_number' where agent_id = '$GB'" > /dev/null
[ "$(q "select coalesce(public.zella_fallback_number('$B'), 'none')")" = none ] || bad "(set up) B has no fallback: $(fb "$GB")"
RL=$(q "update public.businesses set suspended_at = null where id = '$B'" 2>&1 | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | grep -v '^DETAIL' | head -1)
[ "$RL" = FALLBACK_NUMBER_REQUIRED ] && [ -n "$(q "select suspended_at from public.businesses where id = '$B'")" ] \
  && ok "restoring a live business with no valid fallback number is refused, nothing changed" || bad "restore without a fallback: [$RL]"
q "update public.businesses set cancelled_at = now(), suspended_at = null where id = '$B'" > /dev/null
RL=$(q "update public.businesses set cancelled_at = null where id = '$B'" 2>&1 | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | grep -v '^DETAIL' | head -1)
[ "$RL" = FALLBACK_NUMBER_REQUIRED ] && [ -n "$(q "select cancelled_at from public.businesses where id = '$B'")" ] \
  && ok "nor is lifting its cancellation (nothing changed)" || bad "lift cancellation without a fallback: [$RL]"
q "update public.businesses set suspended_at = now(), cancelled_at = null where id = '$B'" > /dev/null
# Reviewer P1 on #681 (9 Dec 2026), ruling: lifting a deletion freeze passes through, as it restores the exact state from
# before the freeze. Only zella_business_deletion_cancel, only the suspension that freeze set, in the very transaction
# that cancels the request (its flag zella.deletion_cancel names that request); never admin reactivation, never
# cancelled_at, and a flag set by hand doesn't pass
q "update public.businesses set suspension_reason = public.zella_business_deletion_freeze_note() where id = '$B'" > /dev/null
RID=$(q "insert into public.business_deletion_requests (business_id, business_name, status, reason, requested_by, confirmed_at, froze_business)
         values ('$B', 'Birch Test Salon', 'confirmed', 'Closing the shop', '${U}3', now(), true) returning id" | head -1)
FG=$(q "select set_config('zella.deletion_cancel', '$RID', true); update public.businesses set suspended_at = null, suspension_reason = null where id = '$B'" 2>&1 | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | grep -v '^DETAIL' | grep -v "^$RID" | head -1)
[ "$FG" = FALLBACK_NUMBER_REQUIRED ] && [ -n "$(q "select suspended_at from public.businesses where id = '$B'")" ] \
  && ok "the deletion cancel flag set by hand (its request not cancelled in this transaction) doesn't lift the guard" || bad "forged flag: [$FG]"
CL=$("${P[@]}" -c "set role authenticated" -c "select set_config('zella.deletion_cancel', '$RID', true); update public.businesses set suspended_at = null, suspension_reason = null where id = '$B'" 2>&1 | grep -c ERROR)
[ -n "$(q "select suspended_at from public.businesses where id = '$B'")" ] && ok "a signed in client setting the flag can't lift the suspension ($CL refused)" || bad "client flag lifted it"
DC=$("${P[@]}" -c "select set_config('request.jwt.claims', json_build_object('sub', '${U}3', 'role', 'authenticated')::text, false)" -c "set role authenticated" \
     -c "select public.zella_business_deletion_cancel('$B') ->> 'status'" 2>&1 | tail -1)
[ "$DC" = cancelled ] && [ -z "$(q "select suspended_at from public.businesses where id = '$B'")" ] && [ "$(q "select onboarding_status from public.businesses where id = '$B'")" = active ] \
  && ok "Keep my account: cancelling the deletion lifts its freeze on a legacy live business with no fallback; it is live again" || bad "deletion cancel: [$DC] suspended $(q "select suspended_at is not null from public.businesses where id = '$B'")"
q "update public.businesses set suspended_at = now(), suspension_reason = null where id = '$B'" > /dev/null
[ "$(setfb "$GB" '"+15125550777"')" = "" ] || bad "(set up) B's fallback: $(fb "$GB")"
[ "$(q "update public.businesses set suspended_at = null where id = '$B'" 2>&1 | grep -c ERROR)" = 0 ] && [ -z "$(q "select suspended_at from public.businesses where id = '$B'")" ] \
  && ok "once that fallback is changed, the business is restored" || bad "restore after the fallback changed"
# Owner ruling D-273 ("Same number cant use", 9 Dec 2026): a Zella Voice number of any business, whatever the business's
# state (suspended or frozen for deletion included) and whatever the number's (paused too), is never saved as a
# fallback number, on any business (in setup too). The guard reads business_phone_numbers itself: the call gate's
# zella_business_for_number skips suspended and cancelled businesses and paused numbers. Refused FALLBACK_LOOPS
dcancel() { "${P[@]}" -c "select set_config('request.jwt.claims', json_build_object('sub', '${U}3', 'role', 'authenticated')::text, false)" -c "set role authenticated" \
            -c "select public.zella_business_deletion_cancel('$B') ->> 'status'" 2>&1 | tail -1; }
freeze() {   # B frozen by a confirmed deletion request, its suspension set $1 ago; prints the request's id
  q "update public.businesses set suspended_at = now() - interval '$1', suspension_reason = public.zella_business_deletion_freeze_note() where id = '$B'" > /dev/null
  q "insert into public.business_deletion_requests (business_id, business_name, status, reason, requested_by, confirmed_at, froze_business)
     values ('$B', 'Birch Test Salon', 'confirmed', 'Closing the shop', '${U}3', now(), true) returning id" | head -1; }
susp() { q "select (suspended_at is not null)::text from public.businesses where id = '$B'"; }
FB1=$(fb "$GA")
[ "$(q "select business_id || '|' || status from public.business_phone_numbers where e164 = '+15125550887'")" = "$B|active" ] || bad "(set up) B's Zella Voice number"
RID2=$(freeze '3 hours')
[ -n "$RID2" ] && [ "$(susp)" = true ] || bad "(set up) B frozen for deletion"
[ "$(setfb "$GA" '"+15125550887"')" = FALLBACK_LOOPS ] && [ "$(fb "$GA")" = "$FB1" ] \
  && ok "D-273: a frozen business's Zella Voice number can't be saved as a live business's fallback (nothing changed)" || bad "frozen number saved as a fallback: $(fb "$GA")"
[ "$(zn "$B" "+15125550884" paused)" = paused ] && [ "$(setfb "$GA" '"+15125550884"')" = FALLBACK_LOOPS ] && [ "$(fb "$GA")" = "$FB1" ] \
  && ok "D-273: nor a paused Zella Voice number" || bad "paused number saved as a fallback: $(fb "$GA")"
N4=$(q "insert into public.businesses (name, onboarding_status) values ('Setup Four', 'started') returning id" | head -1)
G4=$(agent "$N4" true '{}' | head -1)
[ "$(setfb "$G4" '"+15125550887"')" = FALLBACK_LOOPS ] && [ "$(fb "$G4")" = "" ] && [ "$(setfb "$G4" '"+15125550983"')" = "" ] && ok "D-273: a business in setup can't save one either; another number saves" || bad "setup business saved a Zella Voice number: $(fb "$G4")"
# a clash already in the data (saved before this ruling): "Keep my account" never fails. The request is cancelled, the
# business stays paused (lifting the freeze would make the other business's fallback ring back into Zella Voice), and a
# platform alert tells the admins (D-273, defence in depth)
q "set session_replication_role = replica; update public.ai_agent_configs set escalation_rules = escalation_rules || '{\"fallback_number\": \"+15125550887\"}' where agent_id = '$GA'" > /dev/null
[ "$(fb "$GA")" = "+15125550887" ] || bad "(set up) a clash already in the data"
DC2=$(dcancel)
[ "$DC2" = cancelled ] && [ "$(q "select status from public.business_deletion_requests where id = '$RID2'")" = cancelled ] && [ "$(susp)" = true ] \
  && [ "$(q "select count(*) from public.platform_alerts where kind = 'business_deletion_kept_paused' and business_id = '$B' and status = 'open'")" = 1 ] \
  && ok "D-273: with a clash already in the data, Keep my account succeeds, the business stays paused and an admin alert is raised" \
  || bad "keep my account over a clash: [$DC2] request $(q "select status from public.business_deletion_requests where id = '$RID2'") suspended $(susp) alerts $(q "select count(*) from public.platform_alerts where kind = 'business_deletion_kept_paused' and business_id = '$B'")"
[ "$(setfb "$GA" "\"$FB1\"")" = "" ] && [ "$(q "update public.businesses set suspended_at = null, suspension_reason = null where id = '$B'" 2>&1 | grep -c ERROR)" = 0 ] && [ "$(susp)" = false ] \
  && ok "once that fallback is changed, the admin reactivates it" || bad "reactivate after the clash: suspended $(susp)"
q "delete from public.business_phone_numbers where e164 = '+15125550884'" > /dev/null
# the freeze is recognised by its own marker (reviewer P3 on #681), never by the suspension's words: an admin's own
# suspension that carries the freeze note's text (the freeze lifted by an admin, then suspended again) stays
RID3=$(freeze '2 hours')
[ "$(q "update public.businesses set suspended_at = null, suspension_reason = null where id = '$B'" 2>&1 | grep -c ERROR)" = 0 ] \
  && q "update public.businesses set suspended_at = now() - interval '1 hour', suspension_reason = public.zella_business_deletion_freeze_note() where id = '$B'" > /dev/null \
  && [ "$(susp)" = true ] || bad "(set up) an admin suspension with the freeze note's text"
DC3=$(dcancel)
[ "$DC3" = cancelled ] && [ "$(susp)" = true ] && ok "P3: an admin suspension carrying the freeze note's text isn't lifted by Keep my account" || bad "admin suspension lifted: [$DC3] suspended $(susp)"
q "update public.businesses set suspended_at = null, suspension_reason = null where id = '$B'" > /dev/null
[ "$(susp)" = false ] || bad "(clean up) B restored"
# the marker: set from the business's suspension when froze_business turns on (as the confirm does, in one
# transaction), never changed after; a request frozen before the file gets it when the file is applied (from a
# suspension that still carries the freeze's note), and Keep my account then lifts that freeze
mk() { q "select coalesce((r.froze_suspended_at = b.suspended_at)::text, 'null') from public.business_deletion_requests r join public.businesses b on b.id = r.business_id where r.id = '$1'"; }
q "update public.businesses set suspended_at = now() - interval '5 hours', suspension_reason = public.zella_business_deletion_freeze_note() where id = '$B'" > /dev/null
RID4=$(q "insert into public.business_deletion_requests (business_id, business_name, status, reason, requested_by, confirmed_at) values ('$B', 'Birch Test Salon', 'confirmed', 'Closing the shop', '${U}3', now()) returning id" | head -1)
M0=$(mk "$RID4"); q "update public.business_deletion_requests set froze_business = true where id = '$RID4'" > /dev/null; M1=$(mk "$RID4")
q "update public.business_deletion_requests set froze_suspended_at = now() where id = '$RID4'" > /dev/null; M2=$(mk "$RID4")
[ "$M0|$M1|$M2" = "null|true|true" ] && ok "P3: the marker is the freeze's suspension, set when froze_business turns on and set once, never changed after" || bad "marker: $M0|$M1|$M2"
q "set session_replication_role = replica; update public.business_deletion_requests set froze_suspended_at = null where id = '$RID4'" > /dev/null
M2N=$(mk "$RID4"); AP=$("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR); M3=$(mk "$RID4"); DC4=$(dcancel)
[ "$M2N|$M3" = "null|true" ] && [ -z "$AP" ] && [ "$DC4" = cancelled ] && [ "$(susp)" = false ] \
  && ok "P3: a request frozen before the file gets its marker at the apply, and Keep my account lifts that freeze" || bad "backfill: $M2N|$M3 [$AP] [$DC4] suspended $(susp)"

# concurrent writes are serialized per business and per number (CodeAnt P2 on #681): each check sees what the other
# committed
N2=$(q "insert into public.businesses (name, onboarding_status) values ('Setup Race', 'started') returning id" | head -1)
G2=$(agent "$N2" true '{"fallback_number": "+15125550986"}' | head -1)
PGAPPNAME=zr12_rc1_$ZSFX "${P[@]}" -c "begin" -c "update public.ai_agent_configs set escalation_rules = escalation_rules - 'fallback_number' where agent_id = '$G2'" -c "select pg_sleep(3)" -c "commit" > /dev/null 2>&1 & bgp=$!
appwait "zr12_rc1_$ZSFX" PgSleep || bad "the other session never reached its sleep"   # it holds its locks (CodeAnt nitpick: no fixed delay)
[ "$(live "$N2")" = FALLBACK_NUMBER_REQUIRED ] && ok "going live while the number is being cleared waits for it and is refused" || bad "race live: $(q "select onboarding_status from public.businesses where id = '$N2'")"
wait $bgp
PGAPPNAME=zr12_rc2_$ZSFX "${P[@]}" -c "begin" -c "insert into public.business_phone_numbers (business_id, e164, status) values ('$B', '+15125550886', 'active')" -c "select pg_sleep(3)" -c "commit" > /dev/null 2>&1 & bgp=$!
appwait "zr12_rc2_$ZSFX" PgSleep || bad "the other session never reached its sleep"   # it holds its locks (CodeAnt nitpick: no fixed delay)
[ "$(setfb "$GA" '"+15125550886"')" = FALLBACK_LOOPS ] && [ "$(fb "$GA")" = "+1 512 555 0888" ] && ok "a fallback set to a number being registered meanwhile waits for it and is refused" || bad "race number: $(fb "$GA")"
wait $bgp

# going live while another session registers the business's fallback number as a Zella Voice number: the go live waits
# on that number's lock and is refused (CodeAnt P1 on #681, 6 Dec 2026)
N3=$(q "insert into public.businesses (name, onboarding_status) values ('Setup Race Two', 'started') returning id" | head -1)
agent "$N3" true '{"fallback_number": "+15125550985"}' > /dev/null
PGAPPNAME=zr12_rc3_$ZSFX "${P[@]}" -c "begin" -c "insert into public.business_phone_numbers (business_id, e164, status) values ('$B', '+15125550985', 'active')" -c "select pg_sleep(3)" -c "commit" > /dev/null 2>&1 & bgp=$!
appwait "zr12_rc3_$ZSFX" PgSleep || bad "the other session never reached its sleep"   # it holds its locks (CodeAnt nitpick: no fixed delay)
[ "$(live "$N3")" = FALLBACK_NUMBER_REQUIRED ] && ok "going live while its fallback number is being registered as a Zella Voice number waits and is refused" || bad "race live number: $(q "select onboarding_status from public.businesses where id = '$N3'")"
wait $bgp
# the default receptionist's settings can't be moved to another receptionist (CodeAnt P1 on #681, 6 Dec 2026)
GY=$(q "insert into public.ai_agents (business_id, name, is_default, agent_type) values ('$A', 'Spare', false, 'receptionist') returning id" | head -1)
[ "$(q "update public.ai_agent_configs set agent_id = '$GY' where agent_id = '$GA'" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+).*/\1/p' | head -1)" = FALLBACK_NUMBER_REQUIRED ] \
  && [ "$(fb "$GA")" = "+1 512 555 0888" ] && ok "a live default receptionist's settings can't be moved to another receptionist" || bad "config moved: $(fb "$GA")"
q "delete from public.ai_agents where id = '$GY'" > /dev/null
[ "$(setfb "$GX" null)" = "" ] && ok "a non-default receptionist isn't checked" || bad "non default"
# which receptionist is the default (review of #681): the end of the change must still have a valid number
qe() { q "$1" 2>&1 | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | grep -v '^DETAIL' | head -1; }
[ "$(qe "begin; update public.ai_agents set is_default = false where id = '$GA'; update public.ai_agents set is_default = true where id = '$GX'; commit;")" = FALLBACK_NUMBER_REQUIRED ] \
  && [ "$(q "select is_default from public.ai_agents where id = '$GA'")" = t ] && ok "switching the default to a receptionist without a number is refused (nothing changed)" || bad "switch default"
[ "$(qe "update public.ai_agents set is_default = false where id = '$GA'")" = FALLBACK_NUMBER_REQUIRED ] && ok "leaving a live business with no default is refused" || bad "unset default"
[ "$(qe "delete from public.ai_agents where id = '$GA'")" = FALLBACK_NUMBER_REQUIRED ] && [ "$(q "select count(*) from public.ai_agents where id = '$GA'")" = 1 ] && ok "deleting the default receptionist is refused" || bad "delete default"
[ "$(qe "update public.ai_agents set status = 'disabled' where id = '$GA'")" = "" ] && ok "deactivating it keeps its number (the call gate still forwards to it)" || bad "deactivate"
q "update public.ai_agents set status = 'active' where id = '$GA'" > /dev/null
setfb "$GX" '"+15125550993"' > /dev/null
[ "$(qe "begin; update public.ai_agents set is_default = false where id = '$GA'; update public.ai_agents set is_default = true where id = '$GX'; commit;")" = "" ] \
  && [ "$(q "select is_default from public.ai_agents where id = '$GX'")" = t ] && ok "switching the default to one with a valid number is allowed" || bad "switch ok"
[ "$(qe "begin; update public.ai_agents set is_default = false where id = '$GX'; update public.ai_agents set is_default = true where id = '$GA'; commit;")" = "" ] && ok "and back" || bad "switch back"
# settings moved onto a live business's default receptionist while another session registers their number as an active
# Zella Voice number (CodeAnt on #681): the move takes the number's lock after the business's and reads the number
# again, so it waits for the registration and is refused; the two can never both commit. Session A registers and stays
# open; B moves; B is seen waiting on an advisory lock (pg_locks, this database, its run-unique application name, the
# activity snapshot cleared before each look); then A commits. No sleeps.
MA="zr12_movea_$ZSFX"; MB="zr12_moveb_$ZSFX"; MOUT=$(mktemp); MDIR=$(mktemp -d); mkfifo "$MDIR/in" "$MDIR/out"
PGAPPNAME=$MA "${P[@]}" < "$MDIR/in" > "$MDIR/out" 2>&1 & MRA_PID=$!
exec {MAW}> "$MDIR/in"; exec {MAR}< "$MDIR/out"
mra() { local got=""; echo "$1" >&"$MAW"; echo "select 'mra_$2';" >&"$MAW"
  while read -r -t 30 got <&"$MAR"; do [ "$got" = "mra_$2" ] && return 0; echo "$got" >> "$MOUT"; done; return 1; }
mra "begin; insert into public.business_phone_numbers (business_id, e164, status) values ('$B', '+15125550979', 'active');" registered \
  || bad "session A could not register the number: $(cat "$MOUT")"
PGAPPNAME=$MB "${P[@]}" -c "update public.ai_agent_configs set agent_id = '$GM' where agent_id = '$GMS'" > "$MOUT.b" 2>&1 & mbp=$!
waited=0; n=0
while kill -0 "$mbp" 2> /dev/null && [ $n -lt 3000 ]; do
  n=$((n + 1))
  [ "$("${P[@]}" -c "select pg_stat_clear_snapshot()" -c "select count(*) from pg_locks l join pg_stat_activity a on a.pid = l.pid where a.datname = current_database() and a.application_name = '$MB' and l.locktype = 'advisory' and not l.granted" | tail -1)" = 1 ] && { waited=1; break; }
done
mra "commit;" committed || bad "session A could not commit"
wait "$mbp"
[ $waited = 1 ] && ok "the move onto the live default waits on the number's lock while the registration is open" || bad "the move never waited on the number's lock: $(sed -nE 's/^.*ERROR: +([A-Z_]+).*/\1/p' "$MOUT.b" | head -1)"
[ "$(sed -nE 's/^.*ERROR: +([A-Z_]+).*/\1/p' "$MOUT.b" | head -1)" = FALLBACK_LOOPS ] \
  && [ "$(q "select count(*) from public.ai_agent_configs where agent_id = '$GMS'")" = 1 ] && [ "$(q "select count(*) from public.ai_agent_configs where agent_id = '$GM'")" = 0 ] \
  && [ "$(q "select count(*) from public.business_phone_numbers where e164 = '+15125550979' and status = 'active'")" = 1 ] \
  && ok "then it reads the number again and is refused: the registration stands, the settings stay where they were" \
  || bad "move race: $(head -2 "$MOUT.b"); on the default: $(q "select count(*) from public.ai_agent_configs where agent_id = '$GM'")"
exec {MAW}>&-; wait "$MRA_PID" 2> /dev/null; exec {MAR}<&-; rm -rf "$MOUT" "$MOUT.b" "$MDIR"
q "delete from public.business_phone_numbers where e164 = '+15125550979'" > /dev/null
q "update public.businesses set onboarding_status = 'started' where id = '$NM'" > /dev/null   # out of the verify query below
# switching the default to a receptionist whose number another session is registering as a Zella Voice number: the
# switch waits on that number's lock at commit and is refused (CodeAnt P2 on #681, 6 Dec 2026)
RAPP="zr12_race_$ZSFX"
PGAPPNAME=$RAPP "${P[@]}" -c "begin" -c "insert into public.business_phone_numbers (business_id, e164, status) values ('$B', '+15125550993', 'active')" -c "select pg_sleep(3)" -c "commit" > /dev/null 2>&1 & bgp=$!
appwait "$RAPP" PgSleep || bad "the registration never reached its sleep"   # it holds the number's lock
[ "$(qe "begin; update public.ai_agents set is_default = false where id = '$GA'; update public.ai_agents set is_default = true where id = '$GX'; commit;")" = FALLBACK_NUMBER_REQUIRED ] \
  && [ "$(q "select is_default from public.ai_agents where id = '$GA'")" = t ] && ok "switching the default while its number is being registered as a Zella Voice number waits and is refused" || bad "race default switch"
wait $bgp
q "delete from public.business_phone_numbers where e164 = '+15125550993'" > /dev/null
N=$(q "insert into public.businesses (name, onboarding_status) values ('Setup Two', 'started') returning id" | head -1)
GN=$(agent "$N" true '{}' | head -1)
[ "$(qe "update public.ai_agents set is_default = false where id = '$GN'")" = "" ] && ok "a business in setup isn't checked" || bad "setup switch"
agent "$C" true '{"fallback_number": "+15125550994"}' > /dev/null
[ -z "$(q "$VERIFY")" ] && ok "the verify query is empty once every live business has a number" || bad "verify after"

# an owner invitation moved to another business is checked there (CodeAnt P2 on #681): a sent one moved from a live
# business with a number onto a business without one is refused, and stays where it was; a staff invitation moves freely
q "insert into public.business_invitations (business_id, email, owner_name, invited_by, role, status) values ('$S', 'ownermove@aiphone.test', 'Test Person', '${U}1', 'owner', 'sent')" > /dev/null || bad "fixture: a sent owner invitation on S"
[ "$(inv "update public.business_invitations set business_id = '$N' where email = 'ownermove@aiphone.test'")" = FALLBACK_NUMBER_REQUIRED ] \
  && [ "$(q "select business_id from public.business_invitations where email = 'ownermove@aiphone.test'")" = "$S" ] \
  && ok "a sent owner invitation moved onto a business without a valid number is refused, and stays where it was" || bad "moved invitation: $(q "select business_id from public.business_invitations where email = 'ownermove@aiphone.test'")"
[ "$(inv "update public.business_invitations set business_id = '$N' where email = 'staff1@aiphone.test'")" = "" ] && ok "a staff invitation moves freely" || bad "staff move"
q "delete from public.business_invitations where email in ('ownermove@aiphone.test', 'staff1@aiphone.test')" > /dev/null
# sending an owner invitation while another session registers its fallback number as an active Zella Voice number
# (CodeAnt P2 on #681): the send waits on that number's lock, reads the number again and is refused, so it never goes
# out on a number the registration made invalid; the registration (a business in setup) is not refused
N2=$(q "insert into public.businesses (name, onboarding_status) values ('Setup Three', 'started') returning id" | head -1)
agent "$N2" true '{"fallback_number": "+15125550980"}' > /dev/null
[ "$(invite "$N2" ownerrace@aiphone.test owner)" = "" ] || bad "fixture: the draft owner invitation"
RAPP2="zr12_race2_$ZSFX"
PGAPPNAME=$RAPP2 "${P[@]}" -c "begin" -c "insert into public.business_phone_numbers (business_id, e164, status) values ('$A', '+15125550980', 'active')" -c "select pg_sleep(2)" -c "commit" > /dev/null 2>&1 & bgp=$!
appwait "$RAPP2" PgSleep || bad "the registration never reached its sleep"   # it holds the number's lock
[ "$(claim ownerrace@aiphone.test)" = FALLBACK_NUMBER_REQUIRED ] && [ "$(st ownerrace@aiphone.test)" = pending ] \
  && ok "sending an owner invitation while its fallback number is registered as a Zella Voice number waits and is refused" || bad "race invitation: $(st ownerrace@aiphone.test)"
wait $bgp
[ "$(q "select count(*) from public.business_phone_numbers where e164 = '+15125550980' and status = 'active'")" = 1 ] && ok "the registration itself (a business in setup) went through" || bad "registration"
q "delete from public.business_phone_numbers where e164 = '+15125550980'; delete from public.business_invitations where email = 'ownerrace@aiphone.test'" > /dev/null

# AI-12 (backend review of #681, P2): business_phone_numbers and ai_agent_configs are read on the call path, so the file
# and its rollback wait at most 2 seconds for their trigger DDL's lock, then refuse and change nothing. A real second
# session holds a lock on each while the file runs: a write in progress (row exclusive, which CREATE TRIGGER waits for)
# for the apply, a read (access share, which DROP TRIGGER waits for) for the rollback
lockwait() {   # $1 table, $2 file, $3 lock mode: the file's error with the table held, and how long it took
  local app="zr12_lk_${ZSFX}_$RANDOM" t0 t1 out
  PGAPPNAME=$app "${P[@]}" -c "begin" -c "lock table public.$1 in $3 mode" -c "select pg_sleep(20)" -c "commit" > /dev/null 2>&1 & local hp=$!
  appwait "$app" PgSleep || echo "NOHOLD"
  t0=$(date +%s); out=$(PGOPTIONS="-c statement_timeout=15s" "${P[@]}" -f "$2" 2>&1); t1=$(date +%s)
  "${P[@]}" -c "select pg_terminate_backend(pid) from pg_stat_activity where application_name = '$app'" > /dev/null; wait $hp 2> /dev/null
  echo "$(echo "$out" | grep -o -m1 'lock timeout')|$((t1 - t0))"; }
TRG="select count(*) || ':' || string_agg(md5(pg_get_triggerdef(oid)), ',' order by tgrelid::regclass::text) from pg_trigger where tgname = 'zella_fallback_number_guard'"
TB=$(q "$TRG")
# the ai_agents constraint trigger can't be replaced, so it is dropped and made again: last, so a run holds ai_agents'
# exclusive lock only for that moment, never while it waits on another table (backend review of #681)
[ "$(grep -E '^(create or replace trigger|drop trigger|create constraint trigger)' "$F" | tail -2 | grep -c 'on public.ai_agents')" = 2 ] \
  && ok "the ai_agents trigger is dropped and made again last" || bad "trigger order: $(grep -E '^(create or replace trigger|drop trigger|create constraint trigger)' "$F" | tail -2)"
for t in business_phone_numbers ai_agent_configs; do
  r=$(lockwait $t "$F" "row exclusive"); [[ "$r" == "lock timeout|"* ]] && [ "${r#*|}" -lt 10 ] && [ "$(q "$TRG")" = "$TB" ] \
    && ok "apply with $t busy in another session: stops at its 2 second lock timeout, changing nothing" || bad "apply lock wait on $t: $r"
  r=$(lockwait $t "$RB" "access share"); [[ "$r" == "lock timeout|"* ]] && [ "${r#*|}" -lt 10 ] && [ "$(q "$TRG")" = "$TB" ] \
    && ok "rollback with $t busy in another session: stops at its 2 second lock timeout, changing nothing" || bad "rollback lock wait on $t: $r"
done

# a trigger of the file's changed after the apply (another event set, CodeAnt on #681, adc4005b): the rollback refuses
# rather than drop it, and the apply refuses rather than replace it; nothing changes either way
q "create or replace trigger zella_fallback_number_guard before update of escalation_rules on public.ai_agent_configs for each row execute function public.zella_fallback_number_guard()" > /dev/null
TD=$(q "$TRG")
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(q "$TRG")" = "$TD" ] && [ "$(fns)" = 4 ] && ok "rollback refuses a changed trigger, changing nothing" || bad "trigger drift rollback"
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && [ "$(q "$TRG")" = "$TD" ] && ok "apply refuses a changed trigger, changing nothing" || bad "trigger drift apply"
q "drop trigger zella_fallback_number_guard on public.ai_agent_configs" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(q "$TRG")" = "$TB" ] && ok "with the changed trigger gone, the file puts its own back" || bad "trigger drift repair"
# a trigger of the file's switched to disabled, replica only or always (CodeAnt round 3 on #681): pg_get_triggerdef
# doesn't show tgenabled, so its text alone passed. Only enabled as made ('O') is the file's; anything else is refused
# by the rollback (ROLLBACK_DRIFT) and by the apply (VERSION_MISMATCH), changing nothing
TE="select string_agg(tgrelid::regclass::text || '=' || tgenabled::text, ',' order by tgrelid::regclass::text) from pg_trigger where tgname = 'zella_fallback_number_guard'"
TEB=$(q "$TE")
for m in "disable" "enable replica" "enable always"; do
  q "alter table public.businesses $m trigger zella_fallback_number_guard" > /dev/null
  TED=$(q "$TE")
  [[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(q "$TE")" = "$TED" ] && [ "$(fns)" = 4 ] \
    && ok "rollback refuses the businesses trigger after '$m', changing nothing" || bad "rollback over '$m': $(q "$TE") fns $(fns)"
  [[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && [ "$(q "$TE")" = "$TED" ] \
    && ok "apply refuses the businesses trigger after '$m', changing nothing" || bad "apply over '$m': $(q "$TE")"
  q "alter table public.businesses enable trigger zella_fallback_number_guard" > /dev/null
  [ "$(fns)" = 4 ] || "${P[@]}" -f "$F" > /dev/null 2>&1   # a red run's rollback went through: put the file back
done
[ "$(q "$TE")" = "$TEB" ] && [ "$(q "$TRG")" = "$TB" ] && ok "enabled again, the triggers are the file's" || bad "triggers after the tgenabled checks: $(q "$TE")"

# rollback
[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$RB" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(fns)" = 4 ] && ok "rollback refuses repeatable read" || bad "rb iso"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fns)" = 0 ] && [ "$(q "select count(*) from pg_trigger where tgname = 'zella_fallback_number_guard'")" = 0 ] && [ "$(setfb "$GA" null)" = "" ] && ok "rollback removes the checks (no row changed)" || bad "rb"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback twice" || bad "rb twice"
[ "$(q "select md5(pg_get_functiondef('public.zella_business_deletion_cancel(uuid)'::regprocedure))")" = f3e11179817eb9477d4dabcee45c3344 ] \
  && ok "the rollback puts zella_business_deletion_cancel back exactly (production's f3e11179)" || bad "deletion cancel after the rollback"
setfb "$GA" '"+15125550999"' > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fns)" = 4 ] && ok "applies again" || bad "reapply"
q "do \$\$ begin execute replace(pg_get_functiondef('public.zella_fallback_number_guard()'::regprocedure), 'begin', 'begin  '); end \$\$" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "apply refuses a changed function" || bad "drift apply"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(fns)" = 4 ] && ok "rollback refuses a changed function, changing nothing" || bad "drift rb"
# the run's own databases are dropped before the summary, so a drop that fails is counted
finish   # the library drops what this run made at exit, and a failed drop fails the run
