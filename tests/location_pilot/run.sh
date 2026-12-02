#!/bin/bash
# Locations step 3 (sql/zella_location_pilot.sql): the LO14 pilot. One business named by the owner or the partner, only
# while the switch is off, only an Apex business in a known, non-regulated industry (AA11, I4) after 14 days of the
# migration; the switch itself needs both the owner and the partner (AA2). Exact rollback (DB-4).
set -u
. "$(dirname "$0")/../locations/lib.sh"
loc_build ${ZT_DB:-zloc_pilot}
M=zella_location_pilot
loc_people
BA=$(mkbiz 'Test Acme Salons'); BD=$(mkbiz 'Test Smile Dental'); BN=$(mkbiz 'Test Nova Salon'); BI=$(mkbiz 'Test No Industry')
industry "$BA" beauty-salon; industry "$BD" dental; industry "$BN" beauty-salon
plan "$BA" apex 3 > /dev/null; plan "$BD" apex 3 > /dev/null; plan "$BN" nova 1 > /dev/null; plan "$BI" apex 3 > /dev/null
member "$BA" "${U}01" owner > /dev/null
apply zella_locations || { bad "needs zella_locations"; loc_done; exit 1; }
BEFORE=$(snapshot)
apply $M && ok "applies" || { bad "apply: $(apply_err $M)"; loc_done; exit 1; }
AFTER=$(snapshot)
apply $M && [ "$(snapshot)" = "$AFTER" ] && ok "applies again with no change (safe to run twice)" || bad "second apply: $(apply_err $M)"
rollback $M && [ "$(snapshot)" = "$BEFORE" ] && ok "rollback restores everything exactly" || bad "rollback: $(rollback_err $M)"
rollback $M && [ "$(snapshot)" = "$BEFORE" ] && ok "rollback runs twice" || bad "second rollback"
apply $M && [ "$(snapshot)" = "$AFTER" ] && ok "applies again after the rollback, to the same state" || bad "re-apply"
[ "$(q "select value from public.platform_settings where key = 'locations_pilot_enabled'")" = false ] && ok "the switch starts off (ARC-8)" || bad "default"
[ "$(q "select count(*) from public.live_switch_catalog where key = 'locations_pilot_enabled'")" = 1 ] && ok "it is a live switch in the one catalog (no copy of the switch logic, ARC-7)" || bad "catalog"

srv "select public.zella_platform_partner_set('${U}07', '${U}10', 'The owner names the partner')" > /dev/null
[ "$(as "${U}07" "select public.zella_location_pilot_set('$BA', 'Pilot')" aal2)" = PILOT_TOO_EARLY ] && ok "no pilot before the migration has run 14 days (LO14)" || bad "too early"
q "update public.locations set created_at = created_at - interval '15 days' where is_main" > /dev/null
[ "$(as "${U}07" "select public.zella_location_pilot_set('$BD', 'Pilot')" aal2)" = PILOT_REGULATED ] && ok "a dental business can't be the pilot (AA11)" || bad "regulated"
[ "$(as "${U}07" "select public.zella_location_pilot_set('$BN', 'Pilot')" aal2)" = PILOT_NOT_APEX ] && ok "a Nova business can't be the pilot (LO14: Apex)" || bad "not apex"
[ "$(as "${U}07" "select public.zella_location_pilot_set('$BI', 'Pilot')" aal2)" = PILOT_INDUSTRY_UNKNOWN ] && ok "a business with no industry can't be the pilot (fails closed)" || bad "no industry"
[ "$(as "${U}09" "select public.zella_location_pilot_set('$BA', 'Pilot')" aal2)" = NOT_ALLOWED ] && ok "another platform admin can't name the pilot (AA1)" || bad "admin names"
[ "$(as "${U}07" "select public.zella_location_pilot_set('$BA', 'Pilot')" aal1)" = NOT_ALLOWED ] && ok "the owner needs a two step sign in" || bad "mfa"
[ "$(as "${U}01" "select public.zella_location_pilot_set('$BA', 'Pilot')" aal2)" = NOT_ALLOWED ] && ok "the business's own owner can't name it" || bad "business owner"
[ "$(as "${U}10" "select public.zella_location_pilot_set('$BA', 'x')" aal2)" = REASON_REQUIRED ] && ok "a reason is required" || bad "reason"
[ "$(as "${U}10" "select public.zella_location_pilot_set('$BA', 'The partner picks Acme') ->> 'business_id'" aal2)" = "$BA" ] && ok "the partner names an eligible business" || bad "partner names"
[ "$(q "select count(*) from public.audit_logs where action = 'location.pilot_set' and business_id = '$BA'")" = 1 ] && ok "naming it is audited" || bad "audit"
[ "$(q "select public.zella_location_pilot_on('$BA')")" = f ] && ok "named but switched off: the pilot is not on" || bad "on while off"
ID=$(srv "select public.zella_live_switch_request_on('${U}07', 'locations_pilot_enabled', null, 'Start the Locations pilot')")
[ "$(q "select public.zella_location_pilot_on('$BA')")" = f ] && ok "asked by the owner only: still off (two people, AA2)" || bad "one person on"
[ "$(srv "select public.zella_live_switch_decide('${U}07', '$ID', true, 'ON', 'me again')")" = OWN_REQUEST ] && ok "the owner can't approve their own request" || bad "own"
srv "select public.zella_live_switch_decide('${U}10', '$ID', true, 'ON', 'Partner agrees')" > /dev/null
[ "$(q "select public.zella_location_pilot_on('$BA')")/$(q "select public.zella_location_pilot_on('$BN')")" = "t/f" ] && ok "with the partner's yes: on for the pilot only, never for another business" || bad "on"
[ "$(as "${U}07" "select public.zella_location_pilot_set('$BN', 'Change')" aal2)" = PILOT_SWITCH_ON ] && ok "the pilot business can't change while the switch is on" || bad "change while on"
[ "$(as "${U}08" "select public.zella_location_pilot_state() ->> 'active'" aal2)" = true ] && ok "platform admins with businesses.view read the state" || bad "state"
[ "$(as "${U}01" "select public.zella_location_pilot_state()")" = NOT_ALLOWED ] && ok "business members can't read it" || bad "member state"
industry "$BA" healthcare
[ "$(q "select public.zella_location_pilot_on('$BA')")" = f ] && ok "if the pilot's industry becomes regulated, it is off at once (fails closed)" || bad "industry change"
industry "$BA" beauty-salon
[ "$(rollback_err $M)" = ROLLBACK_BLOCKED ] && ok "rollback refuses while the pilot is on" || bad "rollback not blocked"
srv "select public.zella_live_switch_off('${U}10', 'locations_pilot_enabled', null, 'OFF', 'Pause the pilot')" > /dev/null
[ "$(q "select public.zella_location_pilot_on('$BA')")" = f ] && ok "the partner alone switches it off (AA12)" || bad "off"
as "${U}07" "select public.zella_location_pilot_set(null, 'Pilot over')" aal2 > /dev/null
[ "$(q "select count(*) from public.audit_logs where action = 'location.pilot_cleared'")" = 1 ] && ok "clearing the pilot is audited" || bad "clear"
rollback $M && [ "$(q "select count(*) from public.platform_settings where key like 'locations_pilot%'")" = 0 ] && ok "rollback works once it is off and cleared" || bad "rollback: $(rollback_err $M)"
loc_done
