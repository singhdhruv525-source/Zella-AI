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
# default receptionist while another session registers their number as a Zella Voice number wait and are refused.
# Cleanup drops a database only by the OID this run recorded, in one step (tests/fallback_number_required/
# cleanup_test.sh): a database dropped and made again under the name meanwhile is never dropped; a drop that fails
# fails the run.
# Isolated server only (tests/lib/aiphone_fixtures.sh); never production (QA-1). Made up data only.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; ZSFX=${ZSFX:-$$_$RANDOM}; DB=${DB:-zr12_fallback_$ZSFX}
[[ "$ZSFX" =~ ^[a-z0-9_]+$ ]] || { echo "REFUSED: ZSFX $ZSFX (lower case letters, digits and _ only)"; exit 1; }
# Test databases (as tests/resend_lock_order/run.sh, #740): run-unique names by default, the database and the template
# build_live keeps (never the shared zlive); a database that already exists is refused, never rebuilt; on exit this run
# drops only what it made, each checked by its OID: the database, and the template only when this run made it (a
# template passed in ZPG_TEMPLATE that already existed is used, never dropped).
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zr12_fallback_tpl_$ZSFX}
PQ=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d postgres)
# $1 a database name: prints its OID, or nothing when there is no such database; fails when the lookup itself failed
# (CodeAnt on #740: an empty answer from a failed query read as "doesn't exist")
dboid() { "${PQ[@]}" -c "select oid from pg_database where datname = '$1'"; }
lookup() {   # $1 a name, $2 the variable to set: its OID or ''; a failed lookup refuses the run, nothing dropped or made
  local o; o=$(dboid "$1") || { echo "REFUSED: could not check whether database $1 exists ($ZPG_HOST port $ZPG_PORT); nothing was dropped or made"; exit 1; }
  printf -v "$2" '%s' "$o"; }
for n in "$DB" "$ZPG_TEMPLATE"; do
  [[ "$n" =~ ^[a-z0-9_]+$ ]] || { echo "REFUSED: database name $n (lower case letters, digits and _ only)"; exit 1; }
done
[ "$DB" != "$ZPG_TEMPLATE" ] || { echo "REFUSED: the database and the template must differ"; exit 1; }
# The names are claimed before they are checked, and held for the whole run: a session advisory lock per name, in one
# psql session kept open beside this run. A second run with the same name refuses at once, so two runs can never both
# pass the "doesn't exist" check below and then rebuild, and so drop, each other's database. The session, and with it
# the locks, ends when this run does. Only an explicit "f" from the server means another run holds a name; no answer
# (the session could not be opened, or stopped) is reported as that, with psql's own message.
ZLKERR=$(mktemp)
coproc ZLK { exec "${PQ[@]}" 2> "$ZLKERR"; }
ZLK_PID=$ZLK_PID
trap 'kill "$ZLK_PID" 2> /dev/null; rm -f "$ZLKERR"' EXIT   # until the full cleanup below
zlock() {   # $1 a database name: 0 when this run now holds it; 1 when another run does; 2 when the server did not answer
  local got=""
  { echo "select pg_try_advisory_lock(hashtextextended('zella_test_db:' || '$1', 0));" >&"${ZLK[1]}"; } 2> /dev/null
  read -r -t 10 got <&"${ZLK[0]}" 2> /dev/null
  case "$got" in t) return 0;; f) return 1;; esac
  echo "REFUSED: could not open the lock session to the test server ($ZPG_HOST port $ZPG_PORT)$(kill -0 "$ZLK_PID" 2> /dev/null || echo '; it has stopped'): $(head -3 "$ZLKERR")"
  return 2; }
claimed() { case $1 in 0) return 0;; 1) echo "REFUSED: another run is using the name $2 (set $3 to a new name)";; esac; exit 1; }
zlock "$DB"; claimed $? "$DB" DB
lookup "$DB" have; [ -z "$have" ] || { echo "REFUSED: database $DB already exists; this run uses only a database it makes (set DB to a new name)"; exit 1; }
# the template name is claimed whether or not it exists (as #257 and #278): a template another run has just made exists,
# and that run drops it at its end, so seeing it is no reason to skip the claim. Only after the claim is "made by this
# run" decided, by whether it exists now
zlock "$ZPG_TEMPLATE"; claimed $? "$ZPG_TEMPLATE" ZPG_TEMPLATE
TPL_NEW=0; lookup "$ZPG_TEMPLATE" have; [ -z "$have" ] && TPL_NEW=1
# the names this run holds, the template always: build_live (called by the fixtures) refuses a name another run has
# claimed, never these
export ZELLA_NAME_CLAIMED="$DB $ZPG_TEMPLATE"
OWN_OID=""; TPL_OID=""
# $1 a database this run made, $2 its OID as made ('' = not recorded: nothing is dropped). The OID check and the drop are
# one step (CodeAnt on #681: a database dropped and made again under the name between a separate check and the drop
# would be dropped instead). In one transaction the database is renamed to a name only this run uses (with its OID in
# it) and its OID checked; the rename holds the database's lock until commit, and another OID rolls the rename back, so
# that database is kept. Only the renamed one is then dropped; its sessions are ended by OID first, and a template is
# unmarked. A database of this run's left behind (no answer, or the drop failed) returns 1, and fails the run.
zdrop() {
  local o tmp="zdrop_${2}_$ZSFX" out try
  o=$(dboid "$1") || { echo "FAIL cleanup: $1 could not be checked; drop it by this exact name if this run made it"; return 1; }
  [ -n "$o" ] || return 0
  [ -n "$2" ] || { echo "cleanup: $1 has no recorded OID from this run; it is kept" >&2; return 0; }
  for try in 1 2 3 4 5; do
    "${PQ[@]}" -c "select pg_terminate_backend(pid) from pg_stat_activity where datid = $2 and pid <> pg_backend_pid()" > /dev/null 2>&1
    out=$("${PQ[@]}" -c "do \$z\$ begin
        execute format('alter database %I rename to %I', '$1', '$tmp');
        if (select oid from pg_database where datname = '$tmp') is distinct from $2 then raise exception 'ZDROP_NOT_OURS'; end if;
        execute format('alter database %I is_template false', '$tmp');
      end \$z\$" 2>&1) && break
    [[ "$out" == *ZDROP_NOT_OURS* ]] && { echo "cleanup: $1 is not the database this run made (made $2); it is kept" >&2; return 0; }
    [[ "$out" == *"does not exist"* ]] && [ -z "$(dboid "$1")" ] && return 0   # gone meanwhile
    out="rename: $out"
  done
  [[ "$out" == rename:* ]] && { echo "FAIL cleanup: could not drop $1 (made by this run, OID $2): ${out#rename: }"; return 1; }
  "${PQ[@]}" -c "drop database \"$tmp\" with (force)" > /dev/null 2>&1
  [ "$("${PQ[@]}" -c "select count(*) from pg_database where oid = $2")" = 0 ] \
    || { echo "FAIL cleanup: could not drop $1 (made by this run, OID $2, now named $tmp); drop it by that name"; return 1; }
}
dropall() { local r=0
  # a build that failed after making the database or the template exited before the fixtures' hook: the names are
  # this run's (claimed, and absent when it started), so what is under them now is recorded (CodeAnt on #283)
  [ -n "$OWN_OID" ] || [ "${BUILT:-0}" = 1 ] || zella_after_build
  zdrop "$DB" "$OWN_OID" || r=1; OWN_OID=""
  if [ "$TPL_NEW" = 1 ]; then zdrop "$ZPG_TEMPLATE" "$TPL_OID" || r=1; TPL_OID=""; fi; BUILT=1; return $r; }
# on any exit: what is left is dropped, and a database of this run's left behind turns the exit status into a failure
cleanup() { local rc=$?; dropall || rc=1; kill "$ZLK_PID" 2> /dev/null; rm -f "$ZLKERR"; exit $rc; }
trap cleanup EXIT
# called by the fixtures right after build_live made the database (and the template, when this run made it)
# (a failed lookup records nothing, so nothing is dropped; the checks after the fixtures then fail the run)
zella_after_build() { OWN_OID=$(dboid "$DB") || OWN_OID=""
  if [ "$TPL_NEW" = 1 ]; then TPL_OID=$(dboid "$ZPG_TEMPLATE") || TPL_OID=""; fi; BUILT=1; return 0; }
. "$REPO/tests/lib/aiphone_fixtures.sh"
[ -n "$OWN_OID" ] || { echo "FAIL the database's OID was not recorded; $DB is kept"; exit 1; }
# a template this run made but couldn't record would be left behind by a passing run (CodeAnt nitpick on #740)
[ "$TPL_NEW" = 0 ] || [ -n "$TPL_OID" ] || { echo "FAIL the template's OID was not recorded; $ZPG_TEMPLATE is kept (drop it by hand)"; exit 1; }
# a session of another run is never seen: run-unique application names, every look limited to this run's database, and
# the activity snapshot cleared before each look (each psql call is its own session too)
appwait() {   # $1 application name, $2 wait event: up to 10 seconds
  local n=0; until [ "$("${P[@]}" -c "select pg_stat_clear_snapshot()" -c "select count(*) from pg_stat_activity where datname = current_database() and application_name = '$1' and wait_event = '$2'" | tail -1)" = 1 ]; do
    n=$((n + 1)); [ $n -gt 200 ] && { echo "TIMEOUT waiting for $1 $2"; return 1; }; sleep 0.05; done; }
F="$REPO/sql/zella_fallback_number_required.sql"; RB="$REPO/sql/rollback/zella_fallback_number_required_rollback.sql"
fns() { q "select count(*) from pg_proc where proname in ('zella_fallback_number', 'zella_fallback_number_guard')"; }
agent() { q "with a as (insert into public.ai_agents (business_id, name, is_default, agent_type) values ('$1', 'Receptionist', $2, 'receptionist') returning id)
              insert into public.ai_agent_configs (agent_id, business_id, escalation_rules) select id, '$1', '$3'::jsonb from a returning agent_id"; }
setfb() { q "update public.ai_agent_configs set escalation_rules = escalation_rules || '{\"fallback_number\": $2}'::jsonb where agent_id = '$1'" 2>&1 | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | grep -v '^DETAIL' | head -1; }
fb() { q "select escalation_rules ->> 'fallback_number' from public.ai_agent_configs where agent_id = '$1'"; }
invite() { q "insert into public.business_invitations (business_id, email, owner_name, invited_by, role) values ('$1', '$2', 'Test Person', '${U}1', '$3')" 2>&1 | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | grep -v '^DETAIL' | head -1; }
live() { q "update public.businesses set onboarding_status = 'active' where id = '$1'" 2>&1 | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | grep -v '^DETAIL' | head -1; }
VERIFY="$(sed -n '/^-- fallback-verify-start/,/^-- fallback-verify-end/p' "$REPO/docs/admin/DEPLOY_ORDER.md" | grep -v '^--')"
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
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fns)" = 2 ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(q "select count(*) from pg_trigger where tgname = 'zella_fallback_number_guard'")" = 5 ] && ok "applies again (five triggers)" || bad "twice"

# 1. creation can't finish without the number (owner decision, option A, 6 Dec 2026): the wizard's Owner step saves a
# draft owner invitation before Phone & integrations, so a draft during setup is allowed; sending it is not
inv() { q "$1" 2>&1 | sed -nE 's/^.*ERROR: +([A-Z_]+).*/\1/p' | head -1; }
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
for v in null '""' '"not a number"' '"+15125550202"' '"+15125550101"'; do
  [ "$(setfb "$GA" "$v")" = FALLBACK_NUMBER_REQUIRED ] || bad "cleared with $v"; done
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
[ "$(zn "$B" "+15125550888" paused)" = paused ] && [ "$(q "update public.business_phone_numbers set status = 'active' where e164 = '+15125550888'" 2>&1 | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | head -1)" = FALLBACK_NUMBER_REQUIRED ] \
  && ok "a paused one can't be switched on either" || bad "activate fallback number"
q "delete from public.business_phone_numbers where e164 = '+15125550888'" > /dev/null
[ "$(zn "$B" "+15125550887" active)" = active ] && ok "another number registers as before" || bad "register other"

# concurrent writes are serialized per business and per number (CodeAnt P2 on #681): each check sees what the other
# committed
N2=$(q "insert into public.businesses (name, onboarding_status) values ('Setup Race', 'started') returning id" | head -1)
G2=$(agent "$N2" true '{"fallback_number": "+15125550986"}' | head -1)
"${P[@]}" -c "begin" -c "update public.ai_agent_configs set escalation_rules = escalation_rules - 'fallback_number' where agent_id = '$G2'" -c "select pg_sleep(3)" -c "commit" > /dev/null 2>&1 & bgp=$!
sleep 0.7
[ "$(live "$N2")" = FALLBACK_NUMBER_REQUIRED ] && ok "going live while the number is being cleared waits for it and is refused" || bad "race live: $(q "select onboarding_status from public.businesses where id = '$N2'")"
wait $bgp
"${P[@]}" -c "begin" -c "insert into public.business_phone_numbers (business_id, e164, status) values ('$B', '+15125550886', 'active')" -c "select pg_sleep(3)" -c "commit" > /dev/null 2>&1 & bgp=$!
sleep 0.7
[ "$(setfb "$GA" '"+15125550886"')" = FALLBACK_NUMBER_REQUIRED ] && [ "$(fb "$GA")" = "+1 512 555 0888" ] && ok "a fallback set to a number being registered meanwhile waits for it and is refused" || bad "race number: $(fb "$GA")"
wait $bgp

# going live while another session registers the business's fallback number as a Zella Voice number: the go live waits
# on that number's lock and is refused (CodeAnt P1 on #681, 6 Dec 2026)
N3=$(q "insert into public.businesses (name, onboarding_status) values ('Setup Race Two', 'started') returning id" | head -1)
agent "$N3" true '{"fallback_number": "+15125550985"}' > /dev/null
"${P[@]}" -c "begin" -c "insert into public.business_phone_numbers (business_id, e164, status) values ('$B', '+15125550985', 'active')" -c "select pg_sleep(3)" -c "commit" > /dev/null 2>&1 & bgp=$!
sleep 0.7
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
[ "$(sed -nE 's/^.*ERROR: +([A-Z_]+).*/\1/p' "$MOUT.b" | head -1)" = FALLBACK_NUMBER_REQUIRED ] \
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

# rollback
[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$RB" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(fns)" = 2 ] && ok "rollback refuses repeatable read" || bad "rb iso"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fns)" = 0 ] && [ "$(q "select count(*) from pg_trigger where tgname = 'zella_fallback_number_guard'")" = 0 ] && [ "$(setfb "$GA" null)" = "" ] && ok "rollback removes the checks (no row changed)" || bad "rb"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback twice" || bad "rb twice"
setfb "$GA" '"+15125550999"' > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fns)" = 2 ] && ok "applies again" || bad "reapply"
q "do \$\$ begin execute replace(pg_get_functiondef('public.zella_fallback_number_guard()'::regprocedure), 'begin', 'begin  '); end \$\$" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "apply refuses a changed function" || bad "drift apply"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(fns)" = 2 ] && ok "rollback refuses a changed function, changing nothing" || bad "drift rb"
# the run's own databases are dropped before the summary, so a drop that fails is counted
dropall || bad "cleanup: a database this run made could not be dropped"
finish
