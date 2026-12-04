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
# the wait counts from the migration, not from whichever location is main today: a newer location made main everywhere doesn't restart it
[ "$(q "begin;
     insert into public.locations (business_id, name, status) select id, 'Newer main', 'active' from public.businesses;
     update public.locations set is_main = false where is_main and name <> 'Newer main';
     update public.locations set is_main = true where name = 'Newer main';
     select coalesce(public.zella_location_pilot_problem('$BA', true), 'none') || '/' || (select count(*) from public.locations where is_main and created_at > now() - interval '1 day');
     rollback;" | tail -1)" = "none/$(q "select count(*) from public.businesses")" ] \
  && ok "making a newer location main doesn't restart the 14 days (the wait counts from the migration)" || bad "newer main restarts the wait"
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
[ "$(rollback_try $M)" = ROLLBACK_BLOCKED ] && ok "rollback refuses while the pilot is on" || bad "rollback not blocked"
srv "select public.zella_live_switch_off('${U}10', 'locations_pilot_enabled', null, 'OFF', 'Pause the pilot')" > /dev/null
[ "$(q "select public.zella_location_pilot_on('$BA')")" = f ] && ok "the partner alone switches it off (AA12)" || bad "off"
[ "$(rollback_try $M)" = ROLLBACK_BLOCKED ] && ok "rollback refuses with the switch off while a business is still named (that guard alone)" || bad "named guard: $(rollback_err $M)"
as "${U}07" "select public.zella_location_pilot_set(null, 'Pilot over')" aal2 > /dev/null
[ "$(q "select count(*) from public.audit_logs where action = 'location.pilot_cleared'")" = 1 ] && ok "clearing the pilot is audited" || bad "clear"
q "update public.platform_settings set value = 'true'::jsonb where key = 'locations_pilot_enabled'" > /dev/null
[ "$(rollback_try $M)" = ROLLBACK_BLOCKED ] && ok "rollback refuses with the switch on and no business named (that guard alone)" || bad "switch guard: $(rollback_err $M)"
q "update public.platform_settings set value = 'false'::jsonb where key = 'locations_pilot_enabled'" > /dev/null
# naming the pilot while an approval is turning the switch on: the name waits for it, then is refused (PILOT_SWITCH_ON)
( PGAPPNAME=zpl1 "${P[@]}" -c "begin" -c "update public.platform_settings set value = 'true'::jsonb where key = 'locations_pilot_enabled'" -c "select pg_sleep(3)" -c "commit" > /dev/null 2>&1 ) &
UP=no; for i in $(seq 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zpl1' and query like 'select pg_sleep%'")" = 1 ] && { UP=yes; break; }; sleep 0.1; done
R=$(as "${U}07" "select public.zella_location_pilot_set('$BA', 'Pilot again') ->> 'business_id'" aal2)
wait
[ "$UP/$R/$(q "select value from public.platform_settings where key = 'locations_pilot_business'")" = "yes/PILOT_SWITCH_ON/null" ] \
  && ok "a pilot named while the switch is being turned on waits for it, then is refused; no business is named under a live switch" || bad "pilot during switch on: $UP/$R"
q "update public.platform_settings set value = 'false'::jsonb where key = 'locations_pilot_enabled'; update public.platform_settings set value = 'null'::jsonb where key = 'locations_pilot_business'" > /dev/null
# review 6182355085: a request to switch the pilot on is for the business named when it was asked; changing the name
# cancels it, so the approval can't switch the pilot on for another business (or none)
as "${U}07" "select public.zella_location_pilot_set('$BA', 'Pilot again')" aal2 > /dev/null
RQ=$(srv "select public.zella_live_switch_request_on('${U}07', 'locations_pilot_enabled', null, 'Start the pilot for Acme')")
as "${U}10" "select public.zella_location_pilot_set(null, 'Pick another business later')" aal2 > /dev/null
R=$(srv "select public.zella_live_switch_decide('${U}10', '$RQ', true, 'ON', 'Partner agrees')")
[ "$(q "select status from public.live_switch_requests where id = '$RQ'")/$R/$(q "select value #>> '{}' from public.platform_settings where key = 'locations_pilot_enabled'")" = "cancelled/NOT_REQUESTED/false" ] \
  && [ "$(q "select count(*) from public.audit_logs where action = 'platform.live_switch_request_cancelled' and entity_id = '$RQ'")" = 1 ] \
  && ok "changing the pilot business cancels the open request to switch it on (audited); its approval then changes nothing" || bad "request after nominee change: $R $(q "select status from public.live_switch_requests where id = '$RQ'")"
q "update public.platform_settings set value = 'false'::jsonb where key = 'locations_pilot_enabled'; update public.platform_settings set value = 'null'::jsonb where key = 'locations_pilot_business'" > /dev/null
OLD=$(q "insert into public.live_switch_requests (switch_key, reason, requested_by, expires_at) values ('locations_pilot_enabled', 'Start again', '${U}07', now() + interval '1 day') returning id" | head -1)
[ "$(rollback_try $M)" = ROLLBACK_BLOCKED ] && ok "rollback refuses while a request to turn the pilot on can still be approved" || bad "open request: $(rollback_err $M)"
q "update public.live_switch_requests set created_at = now() - interval '5 days', expires_at = now() - interval '3 days' where id = '$OLD'" > /dev/null
rollback $M && [ "$(q "select count(*) from public.platform_settings where key like 'locations_pilot%'")" = 0 ] && ok "rollback works once it is off and cleared (an expired request doesn't block it)" || bad "rollback: $(rollback_err $M)"
# the rollback still runs where the live switch requests table doesn't exist (its query is planned only when it does)
apply $M || bad "re-apply: $(apply_err $M)"
q "alter table public.live_switch_requests rename to live_switch_requests_away" > /dev/null
rollback $M && ok "the rollback runs without the live switch requests table" || bad "rollback without requests table: $(rollback_err $M)"
q "alter table public.live_switch_requests_away rename to live_switch_requests" > /dev/null
loc_done
