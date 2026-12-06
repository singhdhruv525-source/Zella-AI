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
# businesses with no valid number; rollback, twice, applies again; drift refused both ways.
# Isolated server only (tests/lib/aiphone_fixtures.sh); never production (QA-1). Made up data only.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; DB=${DB:-zr12_fallback}
. "$REPO/tests/lib/aiphone_fixtures.sh"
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
# switching the default to a receptionist whose number another session is registering as a Zella Voice number: the
# switch waits on that number's lock at commit and is refused (CodeAnt P2 on #681, 6 Dec 2026)
"${P[@]}" -c "begin" -c "insert into public.business_phone_numbers (business_id, e164, status) values ('$B', '+15125550993', 'active')" -c "select pg_sleep(3)" -c "commit" > /dev/null 2>&1 & bgp=$!
sleep 0.7
[ "$(qe "begin; update public.ai_agents set is_default = false where id = '$GA'; update public.ai_agents set is_default = true where id = '$GX'; commit;")" = FALLBACK_NUMBER_REQUIRED ] \
  && [ "$(q "select is_default from public.ai_agents where id = '$GA'")" = t ] && ok "switching the default while its number is being registered as a Zella Voice number waits and is refused" || bad "race default switch"
wait $bgp
q "delete from public.business_phone_numbers where e164 = '+15125550993'" > /dev/null
N=$(q "insert into public.businesses (name, onboarding_status) values ('Setup Two', 'started') returning id" | head -1)
GN=$(agent "$N" true '{}' | head -1)
[ "$(qe "update public.ai_agents set is_default = false where id = '$GN'")" = "" ] && ok "a business in setup isn't checked" || bad "setup switch"
agent "$C" true '{"fallback_number": "+15125550994"}' > /dev/null
[ -z "$(q "$VERIFY")" ] && ok "the verify query is empty once every live business has a number" || bad "verify after"

# rollback
[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$RB" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(fns)" = 2 ] && ok "rollback refuses repeatable read" || bad "rb iso"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fns)" = 0 ] && [ "$(q "select count(*) from pg_trigger where tgname = 'zella_fallback_number_guard'")" = 0 ] && [ "$(setfb "$GA" null)" = "" ] && ok "rollback removes the checks (no row changed)" || bad "rb"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback twice" || bad "rb twice"
setfb "$GA" '"+15125550999"' > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fns)" = 2 ] && ok "applies again" || bad "reapply"
q "do \$\$ begin execute replace(pg_get_functiondef('public.zella_fallback_number_guard()'::regprocedure), 'begin', 'begin  '); end \$\$" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "apply refuses a changed function" || bad "drift apply"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(fns)" = 2 ] && ok "rollback refuses a changed function, changing nothing" || bad "drift rb"
finish
