#!/bin/bash
# Locations step 4 (sql/zella_location_lifecycle.sql): the allowance per plan (LO1, LO2), add within it (LO9) and paid
# extras approved by the owner or the partner (AA1, AA3, AA11), rename, pause, resume, main, close with typed name
# (LO9, SEC-18), the 30 day number hold (LO13), metered extra days (LO5), the downgrade refusal (LO6), who may do what
# (TEN-7, TEN-15) and the exact rollback (DB-4). Isolated server only; nothing is called, texted or charged.
set -u
. "$(dirname "$0")/../locations/lib.sh"
loc_build ${ZT_DB:-zloc_lifecycle}
M=zella_location_lifecycle
loc_people
BA=$(mkbiz 'Test Acme Salons'); BB=$(mkbiz 'Test Other Salon'); BN=$(mkbiz 'Test Nova Salon')
industry "$BA" beauty-salon; industry "$BB" beauty-salon; industry "$BN" beauty-salon
plan "$BA" apex 3 > /dev/null; plan "$BB" apex 3 > /dev/null; plan "$BN" nova 1 > /dev/null
MOA=$(member "$BA" "${U}01" owner); MAA=$(member "$BA" "${U}02" admin); member "$BA" "${U}03" manager > /dev/null
MSA=$(member "$BA" "${U}04" staff); member "$BB" "${U}06" owner > /dev/null; member "$BB" "${U}11" admin > /dev/null
for f in zella_locations zella_location_reservations zella_location_pilot; do apply $f || { bad "needs $f: $(apply_err $f)"; loc_done; exit 1; }; done
cron() { q "select count(*) from cron.job where jobname = 'zella_location_resume_due'"; }
BEFORE=$(snapshot)
apply $M && ok "applies" || { bad "apply: $(apply_err $M)"; loc_done; exit 1; }
AFTER=$(snapshot)
apply $M && [ "$(snapshot)" = "$AFTER" ] && ok "applies again with no change" || bad "second apply: $(apply_err $M)"
[ "$(cron)" = 1 ] && ok "one scheduled resume job (ARC-5)" || bad "resume jobs after the second apply: $(cron), not 1"
rollback $M && [ "$(snapshot)" = "$BEFORE" ] && ok "rollback restores everything exactly" || bad "rollback: $(rollback_err $M)"
[ "$(cron)" = 0 ] && ok "the rollback removes the scheduled job" || bad "resume jobs after the rollback: $(cron), not 0"
rollback $M && [ "$(snapshot)" = "$BEFORE" ] && ok "rollback runs twice" || bad "second rollback"
apply $M && [ "$(snapshot)" = "$AFTER" ] && ok "applies again after the rollback, to the same state" || bad "re-apply"

# ---- the allowance per plan (LO1, LO2)
lim() { q "select concat_ws('|', l ->> 'included', l ->> 'extras_allowed', coalesce(l ->> 'extra_price_cents', '-'), coalesce(l ->> 'extra_max', '-'), coalesce(l ->> 'most', 'no limit'), l ->> 'number_included') from public.zella_location_limits(null, '$1', $2) l"; }
[ "$(lim core 1)" = "1|false|-|0|1|true" ] && ok "Core: 1 location, no extras" || bad "core $(lim core 1)"
[ "$(lim nova 1)" = "1|true|3900|2|3|true" ] && ok "Nova: 1 included, up to 2 extra at \$39, 3 at most" || bad "nova $(lim nova 1)"
[ "$(lim apex 3)" = "3|true|3900|-|no limit|true" ] && ok "Apex: 3 included, more at \$39, no limit" || bad "apex $(lim apex 3)"
[ "$(lim custom 5)" = "5|true|2000|5|10|true" ] && ok "Custom: 5 included, up to 5 more at \$20, 10 at most" || bad "custom $(lim custom 5)"
[ "$(lim base 1)" = "1|false|-|0|1|true" ] && [ "$(q "select public.zella_location_limits(null, null, null) ->> 'most'")" = 1 ] && ok "old plans and no plan: the one main location, no extras (fails closed)" || bad "base/none"
al() { as "$1" "select public.zella_location_allowance('$2') ->> '$3'" "${4:-aal1}"; }
[ "$(al "${U}01" "$BA" next)" = not_enabled ] && ok "before the pilot, the allowance says Locations is not enabled" || bad "allowance off"
[ "$(as "${U}01" "select public.zella_location_add('$BA', 'Uptown')")" = LOCATIONS_NOT_ENABLED ] && ok "no business adds a location before the pilot (E8, LO14)" || bad "add before pilot"
# owner decision (3 Dec 2026): the main location keeps its name unless the business is the Locations pilot with the switch
# on (a renamed main blocks the shared core rollback)
LM0=$(q "select id from public.locations where business_id = '$BA' and is_main")
[ "$(as "${U}01" "select public.zella_location_rename('$LM0', 'Acme Downtown')")/$(q "select name from public.locations where id = '$LM0'")" = "MAIN_RENAME_NOT_ENABLED/Test Acme Salons" ] \
  && ok "before the pilot, the owner can't rename the main location (MAIN_RENAME_NOT_ENABLED); its name is unchanged" || bad "main rename before pilot"
pilot_on "$BA"
[ "$(as "${U}01" "select public.zella_location_rename('$LM0', 'Acme Downtown') ->> 'result'")" = renamed ] && ok "with the pilot on, the owner renames the main location" || bad "main rename with pilot"
as "${U}01" "select public.zella_location_rename('$LM0', 'Test Acme Salons')" > /dev/null
[ "$(q "select public.zella_location_pilot_on('$BA')")" = t ] || bad "pilot did not switch on"
[ "$(al "${U}01" "$BA" next)/$(al "${U}01" "$BA" used)/$(al "${U}01" "$BA" included)" = "included/1/3" ] && ok "the pilot: 1 of 3 used, the next is included" || bad "allowance on"
[ "$(as "${U}06" "select public.zella_location_add('$BB', 'Elsewhere')")" = LOCATIONS_NOT_ENABLED ] && ok "another business still can't add (only the pilot)" || bad "other business add"

# ---- add within the plan (LO9)
LMAIN=$(q "select id from public.locations where business_id = '$BA' and is_main")
R=$(q "select public.zella_location_setting_set(id, 'greeting', '\"Thanks for calling\"') from public.locations where business_id = '$BA'" 2>&1)
echo "$R" | grep -q 'ERROR: *NOT_ALLOWED' && [ "$(q "select count(*) from public.location_settings where location_id = '$LMAIN'")" = 0 ] \
  && ok "a signed out settings write is refused (NOT_ALLOWED) and writes nothing" || bad "signed out write: $R"
q "insert into public.location_settings (business_id, location_id, setting_key, value) values ('$BA', '$LMAIN', 'greeting', '\"Thanks for calling Acme\"')" > /dev/null
R=$(as "${U}01" "select public.zella_location_add('$BA', 'Uptown', 'America/Chicago', '{\"line1\":\"5 Oak Ave\",\"city\":\"Chicago\"}', '$LMAIN')")
LUP=$(echo "$R" | grep -oE '"location_id": "[0-9a-f-]+"' | grep -oE '[0-9a-f-]{36}')
[ -n "$LUP" ] && [ "$(q "select status || '|' || is_extra from public.locations where id = '$LUP'")" = "setting_up|false" ] && ok "the business owner adds Uptown within the plan: setting up, not extra" || bad "add: $R"
[ "$(q "select string_agg(setting_key, ',' order by setting_key) from public.location_settings where location_id = '$LUP'")" = "address,greeting,time_zone" ] \
  && ok "it starts as a copy of Main's changes plus its own zone and address" || bad "copy"
[ "$(as "${U}03" "select public.zella_location_add('$BA', 'Lakeside')")" = NOT_ALLOWED ] && ok "a manager can't add a location" || bad "manager add"
[ "$(as "${U}06" "select public.zella_location_add('$BA', 'Lakeside')")" = NOT_ALLOWED ] && ok "another business's owner can't add one here" || bad "cross add"
[ "$(as "${U}02" "select public.zella_location_add('$BA', 'uptown')")" = LOCATION_NAME_TAKEN ] && ok "names are unique in the business" || bad "dup"
[ "$(as "${U}02" "select public.zella_location_add('$BA', 'Lakeside', 'Mars/Base')")" = INVALID_SETTING ] && [ "$(q "select count(*) from public.locations where name = 'Lakeside'")" = 0 ] \
  && ok "a bad time zone refuses the whole add; nothing is saved" || bad "bad tz"
q "insert into public.location_requests (business_id, name, price_cents, reason, requested_by, requested_as) values ('$BA', 'Pier', 4900, 'Asked earlier', '${U}01', 'business_owner')" > /dev/null
[ "$(as "${U}02" "select public.zella_location_add('$BA', 'pier')")/$(q "select count(*) from public.locations where business_id = '$BA' and lower(name) = 'pier'")" = "LOCATION_NAME_TAKEN/0" ] \
  && ok "an included add can't take the name a pending paid request holds (LOCATION_NAME_TAKEN)" || bad "included add over pending request name"
q "delete from public.location_requests where business_id = '$BA' and name = 'Pier'" > /dev/null
LLK=$(as "${U}02" "select public.zella_location_add('$BA', 'Lakeside') ->> 'location_id'")
[ -n "$LLK" ] && [ "$(q "select count(*) from public.audit_logs where action = 'location.added' and business_id = '$BA'")" = 2 ] && ok "an admin adds the third included location; both adds audited" || bad "admin add $LLK"

# ---- paid extras: asked by the business owner or a platform admin, approved by the owner or the partner (AA1, AA3, AA11)
[ "$(al "${U}01" "$BA" next)" = paid ] && ok "at 3 of 3 the next is a paid extra" || bad "next paid"
[ "$(as "${U}02" "select public.zella_location_add('$BA', 'Harbor', null, null, null, 'We need it')")" = PAID_LOCATION_NEEDS_OWNER ] && ok "a business admin can't take a paid extra (AA3)" || bad "admin paid"
[ "$(as "${U}01" "select public.zella_location_add('$BA', 'Harbor')")" = REASON_REQUIRED ] && ok "asking for a paid extra needs a reason" || bad "reason"
RQ=$(as "${U}01" "select public.zella_location_add('$BA', 'Harbor', null, null, null, 'Opening a third salon in March')")
RID=$(echo "$RQ" | grep -oE '"request_id": "[0-9a-f-]+"' | grep -oE '[0-9a-f-]{36}')
[ -n "$RID" ] && echo "$RQ" | grep -q '"price_cents": 3900' && [ "$(q "select count(*) from public.locations where name = 'Harbor'")" = 0 ] \
  && ok "the business owner asks: a request at \$39 a month, no location yet" || bad "request: $RQ"
RID2=$(as "${U}09" "select public.zella_location_add('$BA', 'Airport', null, null, null, 'Owner asked by phone') ->> 'request_id'" aal2)
[ -n "$(echo "$RID2" | grep -E '^[0-9a-f-]{36}$')" ] && ok "a platform admin can submit one for approval (AA11)" || bad "platform request $RID2"
[ "$(as "${U}09" "select public.zella_location_request_decide('$RID', true, 'ok')" aal2)" = APPROVER_REQUIRED ] && ok "another platform admin can't approve (AA1)" || bad "admin approves"
[ "$(as "${U}10" "select public.zella_location_request_decide('$RID', true, 'Approved')" aal1)" = APPROVER_REQUIRED ] && ok "the partner needs a two step sign in" || bad "partner mfa"
[ "$(as "${U}01" "select public.zella_location_request_decide('$RID', true, 'ok')" aal2)" = APPROVER_REQUIRED ] && ok "the business owner can't approve their own paid extra" || bad "business owner approves"
LHB=$(as "${U}10" "select public.zella_location_request_decide('$RID', true, 'Approved for March') ->> 'location_id'" aal2)
[ "$(as "${U}01" "select string_agg((i ->> 'is_extra'), ',' order by i ->> 'is_extra') from jsonb_array_elements(public.zella_locations_list('$BA') -> 'items') i where i ->> 'id' in ('$LHB', '$LMAIN')")" = "false,true" ] \
  && ok "the locations list says which location is a paid extra (is_extra), with the same reads as before" || bad "list is_extra"
[ "$(as "${U}06" "select public.zella_locations_list('$BA')")" = NOT_ALLOWED ] && ok "(another business still can't read the list)" || bad "list cross"
[ "$(q "select status || '|' || is_extra from public.locations where id = '$LHB'")" = "setting_up|true" ] && ok "the partner approves: Harbor exists, marked extra, still setting up" || bad "approve $LHB"
[ "$(as "${U}10" "select public.zella_location_request_decide('$RID', true, 'again')" aal2)" = NOT_REQUESTED ] && ok "a request is decided once" || bad "twice"
[ "$(as "${U}07" "select public.zella_location_request_decide('$RID2', false, 'Not this one') ->> 'result'" aal2)" = rejected ] && [ "$(q "select count(*) from public.locations where name = 'Airport'")" = 0 ] \
  && ok "the owner rejects the other: nothing is created" || bad "reject"
[ "$(q "select count(*) from public.audit_logs where action in ('location.extra_requested','location.extra_approved','location.extra_rejected')")" = 4 ] && ok "asking, approving and rejecting are audited" || bad "request audit"
[ "$(as "${U}07" "select jsonb_array_length(public.zella_location_requests() -> 'items')" aal2)" = 0 ] && ok "the approvers' list is empty once both are decided" || bad "approver list"
[ "$(as "${U}06" "select public.zella_location_requests('$BA')")" = NOT_ALLOWED ] && ok "another business can't read these requests" || bad "cross requests"
# review 6182355085: a request past its 7 days is not in the approvers' list (it can't be decided), and the business's
# history shows it expired with nothing to decide
XR=$(q "insert into public.location_requests (business_id, name, price_cents, reason, requested_by, requested_as, created_at, expires_at)
        values ('$BA', 'Lapsed', 3900, 'Asked long ago', '${U}01', 'business_owner', now() - interval '9 days', now() - interval '2 days') returning id" | head -1)
[ "$(as "${U}07" "select jsonb_array_length(public.zella_location_requests() -> 'items')" aal2)" = 0 ] \
  && [ "$(as "${U}07" "select (select x ->> 'status' || '|' || (x ->> 'can_decide') from jsonb_array_elements(public.zella_location_requests('$BA') -> 'items') x where x ->> 'id' = '$XR')" aal2)" = "expired|false" ] \
  && ok "an expired request is left out of the approvers' list and shows as expired, not to be decided" || bad "expired in queue: $(as "${U}07" "select jsonb_array_length(public.zella_location_requests() -> 'items')" aal2)"
q "delete from public.location_requests where id = '$XR'" > /dev/null
# a request that expires while its approval waits for the business lock is expired at the decision, never approved
ER=$(as "${U}01" "select public.zella_location_add('$BA', 'Eastgate', null, null, null, 'Another salon') ->> 'request_id'")
q "update public.location_requests set expires_at = clock_timestamp() + interval '1500 milliseconds' where id = '$ER'" > /dev/null
TMPD=$(mktemp -d)
( PGAPPNAME=zexp1 "${P[@]}" -c "begin" -c "select 1 from public.businesses where id = '$BA' for update" -c "select pg_sleep(3)" -c "commit" > /dev/null 2>&1 ) &
UP=no; for i in $(seq 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zexp1' and query like 'select pg_sleep%'")" = 1 ] && { UP=yes; break; }; sleep 0.1; done
R=$(as "${U}10" "select public.zella_location_request_decide('$ER', true, 'Partner agrees') ->> 'result'" aal2); wait; rm -rf "$TMPD"
[ "$UP" = yes ] && [ "$R/$(q "select count(*) from public.locations where name = 'Eastgate'")" = "REQUEST_EXPIRED/0" ] \
  && ok "a request that expires while its approval waits for the lock is refused (REQUEST_EXPIRED); nothing is created" || bad "late approval: $UP $R"
q "delete from public.location_requests where id = '$ER'" > /dev/null
OLDR=$(as "${U}01" "select public.zella_location_add('$BA', 'Marina', null, null, null, 'A fourth salon') ->> 'request_id'")
q "update public.location_requests set created_at = now() - interval '9 days', expires_at = now() - interval '2 days' where id = '$OLDR'" > /dev/null
NEWR=$(as "${U}01" "select public.zella_location_add('$BA', 'Marina', null, null, null, 'Asking again') ->> 'request_id'")
[ -n "$(echo "$NEWR" | grep -E '^[0-9a-f-]{36}$')" ] && [ "$(q "select status from public.location_requests where id = '$OLDR'")" = expired ] \
  && ok "an expired request frees its name: asking again works and the old one is recorded as expired" || bad "expired name: $NEWR"
as "${U}07" "select public.zella_location_request_decide('$NEWR', false, 'Not now')" aal2 > /dev/null
q "delete from public.platform_role_permissions where role = 'platform_operations' and permission = 'businesses.view'" > /dev/null
[ "$(as "${U}09" "select public.zella_location_add('$BA', 'Pier', null, null, null, 'Owner asked by phone')" aal2)" = NOT_ALLOWED ] \
  && ok "a platform admin with businesses.manage but not businesses.view can't add" || bad "manage only add"
q "insert into public.platform_role_permissions (role, permission) values ('platform_operations', 'businesses.view')" > /dev/null

# ---- downgrade below the count (LO6)
[ "$(plan "$BA" nova 1)" = LOCATION_COUNT_OVER_PLAN ] && ok "moving to Nova (3 at most) with 4 locations is refused" || bad "downgrade"
[ "$(plan "$BA" apex 3)" = "" ] && ok "a plan that allows them saves" || bad "same plan"
[ "$(plan "$BN" core 1)" = "" ] && ok "a one location business changes plan as before" || bad "one location"

# ---- rename, pause, resume, main
[ "$(as "${U}02" "select public.zella_location_rename('$LUP', 'Uptown Chicago') ->> 'result'")" = renamed ] && ok "an admin renames a location" || bad "rename"
[ "$(as "${U}11" "select public.zella_location_rename('$LUP', 'Mine')")" = NOT_ALLOWED ] && ok "another business's admin can't" || bad "cross rename"
# a name a paid request still waits with stays reserved for it; an expired request's name is free
q "insert into public.location_requests (business_id, name, price_cents, reason, requested_by, requested_as) values ('$BA', 'North', 3900, 'Asked earlier', '${U}01', 'business_owner')" > /dev/null
[ "$(as "${U}02" "select public.zella_location_rename('$LUP', 'north')")/$(q "select name from public.locations where id = '$LUP'")" = "LOCATION_NAME_TAKEN/Uptown Chicago" ] \
  && ok "a rename can't take the name a pending paid request holds (LOCATION_NAME_TAKEN)" || bad "rename over pending request name"
q "update public.location_requests set created_at = now() - interval '9 days', expires_at = now() - interval '2 days' where name = 'North'" > /dev/null
[ "$(as "${U}02" "select public.zella_location_rename('$LUP', 'North') ->> 'result'")" = renamed ] && ok "an expired request's name can be used" || bad "rename over expired name"
as "${U}02" "select public.zella_location_rename('$LUP', 'Uptown Chicago')" > /dev/null; q "delete from public.location_requests where name = 'North'" > /dev/null
# approval takes the business lock before the request (the order an add uses): while the business is locked, the request stays free
RL=$(as "${U}01" "select public.zella_location_add('$BA', 'Bayside', null, null, null, 'A fifth salon') ->> 'request_id'")
TMPD=$(mktemp -d)
( PGAPPNAME=zbiz1 "${P[@]}" -c "begin" -c "select 1 from public.businesses where id = '$BA' for update" -c "select pg_sleep(3)" -c "commit" > /dev/null 2>&1 ) &
UP=no; for i in $(seq 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zbiz1' and query like 'select pg_sleep%'")" = 1 ] && { UP=yes; break; }; sleep 0.1; done
( PGAPPNAME=zbiz2 "${P[@]}" -c "begin" -c "select set_config('request.jwt.claims', json_build_object('sub','${U}10','role','authenticated','aal','aal2')::text, true)" -c "set local role authenticated" \
    -c "select public.zella_location_request_decide('$RL', false, 'Not now')" -c "commit" > "$TMPD/d2" 2>&1 ) &
WAITED=no; for i in $(seq 30); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zbiz2' and wait_event_type = 'Lock'")" = 1 ] && { WAITED=yes; break; }; sleep 0.1; done
FREE=$(q "select count(*) from (select id from public.location_requests where id = '$RL' for update nowait) x" 2>&1 | head -1)
wait
[ "$UP/$WAITED/$FREE" = "yes/yes/1" ] && grep -q rejected "$TMPD/d2" && ok "an approval waits for the business lock without holding the request (no deadlock with an add)" || bad "approval lock order: $UP/$WAITED/$FREE $(cat "$TMPD/d2")"
rm -rf "$TMPD"
[ "$(as "${U}01" "select public.zella_location_pause('$LMAIN', null, 'Renovation')")" = ONLY_ACTIVE_LOCATION ] && ok "the only answering location can't be paused" || bad "only active"
[ "$(as "${U}01" "select public.zella_location_pause('$LUP', null, 'Renovation')")" = NOT_ACTIVE ] && ok "a location still setting up can't be paused" || bad "setting up pause"
q "update public.locations set status = 'active' where id in ('$LUP', '$LLK')" > /dev/null   # as if gone live (go-live is step 5)
[ "$(as "${U}01" "select public.zella_location_pause('$LUP', null, '')")" = REASON_REQUIRED ] && ok "a pause needs a reason" || bad "pause reason"
[ "$(as "${U}01" "select public.zella_location_pause('$LUP', now() - interval '1 day', 'Renovation')")" = BAD_DATE ] && ok "a pause can't end in the past" || bad "past until"
[ "$(as "${U}04" "select public.zella_location_pause('$LUP', null, 'Renovation')")" = NOT_ALLOWED ] && ok "staff can't pause" || bad "staff pause"
[ "$(as "${U}01" "select public.zella_location_pause('$LUP', now() + interval '1 hour', 'Renovation') ->> 'result'")" = paused ] && ok "the owner pauses Uptown for an hour" || bad "pause"
[ "$(al "${U}01" "$BA" used)/$(al "${U}01" "$BA" paused)" = "4/1" ] && ok "a paused location still counts (LO6)" || bad "paused counts"
q "update public.locations set paused_until = now() - interval '1 minute' where id = '$LUP'" > /dev/null
[ "$(q "select public.zella_location_resume_due()")" = 1 ] && [ "$(q "select status from public.locations where id = '$LUP'")" = active ] && ok "the scheduled job resumes it when its date passes" || bad "resume due"
as "${U}02" "select public.zella_location_pause('$LLK', null, 'Flood')" > /dev/null
[ "$(as "${U}02" "select public.zella_location_resume('$LLK') ->> 'result'")" = resumed ] && ok "an admin resumes a paused location" || bad "resume"
[ "$(as "${U}02" "select public.zella_location_resume('$LLK')")" = NOT_PAUSED ] && ok "resuming an active location is refused" || bad "resume twice"
[ "$(as "${U}02" "select public.zella_location_make_main('$LHB')")" = NOT_ACTIVE ] && ok "a location still setting up can't be main" || bad "main setting up"
as "${U}01" "select public.zella_location_make_main('$LUP')" > /dev/null
[ "$(q "select string_agg(name, ',') from public.locations where business_id = '$BA' and is_main")" = "Uptown Chicago" ] && ok "make main moves the one main flag" || bad "make main"
as "${U}01" "select public.zella_location_make_main('$LMAIN')" > /dev/null
as "${U}01" "select public.zella_location_pause('$LMAIN', null, 'Renovation')" > /dev/null; as "${U}01" "select public.zella_location_pause('$LUP', null, 'Renovation')" > /dev/null
[ "$(as "${U}01" "select public.zella_location_close('$LLK', 'Lakeside', 'Lease ended')")/$(q "select status from public.locations where id = '$LLK'")" = "ONLY_ACTIVE_LOCATION/active" ] \
  && ok "the last answering location can't be closed while the others are paused" || bad "close last active"
as "${U}01" "select public.zella_location_resume('$LMAIN')" > /dev/null; as "${U}01" "select public.zella_location_resume('$LUP')" > /dev/null

# ---- close (LO9, LO13, SEC-18)
q "insert into public.business_phone_numbers (business_id, e164, status, location_id) values ('$BA', '+15555550142', 'active', '$LLK')" > /dev/null
[ "$(as "${U}02" "select public.zella_location_close('$LLK', 'Lakeside', 'Lease ended')")" = NOT_ALLOWED ] && ok "a business admin can't close a location (owner only)" || bad "admin close"
[ "$(as "${U}01" "select public.zella_location_close('$LLK', 'lakeside', 'Lease ended')")" = CONFIRM_NAME_MISMATCH ] && ok "the typed name must match exactly" || bad "typed"
[ "$(as "${U}01" "select public.zella_location_close('$LMAIN', 'Test Acme Salons', 'Lease ended')")" = MAIN_LOCATION ] && ok "the main location can't be closed" || bad "main close"
q "insert into public.appointments (business_id, title, start_time, end_time, location_id) values ('$BA', 'Booked', now() + interval '5 days', now() + interval '5 days 1 hour', '$LLK')" > /dev/null
[ "$(as "${U}01" "select public.zella_location_close('$LLK', 'Lakeside', 'Lease ended')")" = FUTURE_BOOKINGS ] && ok "future bookings must be moved or cancelled first; nothing is cancelled for them" || bad "bookings"
q "update public.appointments set location_id = '$LMAIN' where title = 'Booked'" > /dev/null
q "insert into public.callbacks (business_id, location_id) values ('$BA', '$LLK')" > /dev/null
[ "$(as "${U}01" "select public.zella_location_close('$LLK', 'Lakeside', 'Lease ended')")" = OPEN_CALLBACKS ] && ok "open callbacks must be moved or closed first" || bad "callbacks"
q "update public.callbacks set status = 'completed' where location_id = '$LLK'" > /dev/null
as "${U}02" "select public.zella_member_locations_set('$MSA', array['$LLK']::uuid[])" > /dev/null
[ "$(as "${U}01" "select public.zella_location_close('$LLK', 'Lakeside', 'Lease ended')")" = MEMBERS_ONLY_HERE ] && ok "people who work only there are given another location or removed first" || bad "members"
as "${U}02" "select public.zella_member_locations_set('$MSA', array['$LLK','$LUP']::uuid[])" > /dev/null
# a limit saved while the close is running: the setter waits for the close, then sees the location closed (never a limit on a closed location)
MMA=$(q "select id from public.business_members where business_id = '$BA' and user_id = '${U}03'")
claims() { echo "select set_config('request.jwt.claims', json_build_object('sub','$1','role','authenticated','aal','aal1')::text, true)"; }
TMPD=$(mktemp -d)
( PGAPPNAME=zclose1 "${P[@]}" -c "begin" -c "$(claims "${U}01")" -c "set local role authenticated" \
    -c "select public.zella_location_close('$LLK', 'Lakeside', 'Lease ended') ->> 'numbers_held'" -c "select pg_sleep(4)" -c "commit" > "$TMPD/c1" 2>&1 ) &
UP=no; for i in $(seq 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zclose1' and query like 'select pg_sleep%'")" = 1 ] && { UP=yes; break; }; sleep 0.1; done
[ "$UP" = yes ] && ( PGAPPNAME=zclose2 "${P[@]}" -c "begin" -c "$(claims "${U}02")" -c "set local role authenticated" \
    -c "select public.zella_member_locations_set('$MMA', array['$LLK']::uuid[])" -c "commit" > "$TMPD/c2" 2>&1 ) &
WAITED=no
for i in $(seq 30); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zclose2' and wait_event_type = 'Lock'")" = 1 ] && { WAITED=yes; break; }; sleep 0.1; done
wait
R=$(grep -m1 -xE '[0-9]+' "$TMPD/c1")
[ "$WAITED" = yes ] && grep -q LOCATION_NOT_IN_BUSINESS "$TMPD/c2" && [ "$(q "select count(*) from public.member_locations where member_id = '$MMA'")" = 0 ] \
  && ok "a limit saved while the location is closing waits for the close, then is refused (LOCATION_NOT_IN_BUSINESS): no limit points at a closed location" \
  || bad "limit during close: waited $WAITED; $(grep -m1 -E 'ERROR|^\{' "$TMPD/c2"); $(q "select count(*) from public.member_locations where member_id = '$MMA'") limits"
rm -rf "$TMPD"
[ "$R" = 1 ] && [ "$(q "select status from public.locations where id = '$LLK'")" = closed ] && ok "the owner closes Lakeside; its number is held" || bad "close: $R"
[ "$(q "select string_agg(location_id::text, ',') from public.member_locations where member_id = '$MSA'")" = "$LUP" ] && ok "the closed location leaves people's limits" || bad "limits after close"
[ "$(as "${U}01" "select public.zella_location_rename('$LLK', 'Back')")" = LOCATION_CLOSED ] && ok "a closed location stays as history, read only" || bad "closed rename"
HID=$(q "select id from public.location_number_holds where location_id = '$LLK'")
[ "$(q "select round(extract(epoch from held_until - created_at) / 86400) from public.location_number_holds where id = '$HID'")" = 30 ] && ok "held 30 days (LO13)" || bad "30 days"
[ "$(as "${U}01" "select public.zella_location_number_decide('$HID', 'keep', null)")" = HOLD_NOT_OVER ] && ok "no decision before the 30 days end" || bad "early decide"
q "update public.location_number_holds set held_until = now() - interval '1 minute' where id = '$HID'" > /dev/null
[ "$(as "${U}01" "select public.zella_location_number_holds('$BA') -> 'items' -> 0 ->> 'status'")" = decision_due ] && ok "after 30 days it shows as a decision for the business owner" || bad "due"
[ "$(as "${U}02" "select public.zella_location_number_decide('$HID', 'keep', null)")" = NOT_ALLOWED ] && ok "an admin can't decide it (the business owner chooses)" || bad "admin decide"
[ "$(as "${U}01" "select public.zella_location_number_decide('$HID', 'move', '$(q "select id from public.locations where business_id = '$BB'")')")" = LOCATION_NOT_IN_BUSINESS ] && ok "a number can't be moved to another business's location here (R4 is separate)" || bad "cross move"
[ "$(as "${U}01" "select public.zella_location_number_decide('$HID', null, null)")/$(q "select status from public.location_number_holds where id = '$HID'")" = "BAD_CHOICE/held" ] \
  && ok "no choice is refused (BAD_CHOICE), never read as a release" || bad "null choice"
as "${U}01" "select public.zella_location_number_decide('$HID', 'keep', null)" > /dev/null
[ "$(q "select location_id from public.business_phone_numbers where e164 = '+15555550142'")" = "$LMAIN" ] && ok "keep: the number moves to the main location" || bad "keep"
# a held number that left the business: the old hold ends (number_left), and the new business's close holds it
NB=$(q "insert into public.business_phone_numbers (business_id, e164, status, location_id) values ('$BA', '+15555550143', 'active', '$LMAIN') returning id" | head -1)
H2=$(q "insert into public.location_number_holds (business_id, location_id, number_id, held_until) values ('$BA', '$LLK', '$NB', now() - interval '1 minute') returning id" | head -1)
LBX=$(q "insert into public.locations (business_id, name, status) values ('$BB', 'Dockside', 'active') returning id" | head -1)
q "update public.business_phone_numbers set business_id = '$BB', location_id = '$LBX' where id = '$NB'" > /dev/null
[ "$(q "select status from public.location_number_holds where id = '$H2'")" = number_left ] && ok "a number moved to another business ends the old business's hold on it (number_left)" || bad "hold left: $(q "select status from public.location_number_holds where id = '$H2'")"
[ "$(as "${U}06" "select public.zella_location_close('$LBX', 'Dockside', 'Lease ended') ->> 'numbers_held'")" = 1 ] \
  && [ "$(q "select count(*) from public.location_number_holds where number_id = '$NB' and business_id = '$BB' and status = 'held'")" = 1 ] \
  && ok "the new business's close holds the number for 30 days, not blocked by the old hold" || bad "new hold"
# a hold whose number belongs to another business records no choice (NUMBER_NOT_IN_BUSINESS)
NC=$(q "insert into public.business_phone_numbers (business_id, e164, status) values ('$BB', '+15555550144', 'active') returning id" | head -1)
H3=$(q "insert into public.location_number_holds (business_id, location_id, number_id, held_until) values ('$BA', '$LLK', '$NC', now() - interval '1 minute') returning id" | head -1)
[ "$(as "${U}01" "select public.zella_location_number_decide('$H3', 'keep', null)")/$(q "select status from public.location_number_holds where id = '$H3'")/$(q "select business_id from public.business_phone_numbers where id = '$NC'")" = "NUMBER_NOT_IN_BUSINESS/held/$BB" ] \
  && ok "keep on a number another business now has is refused (NUMBER_NOT_IN_BUSINESS); nothing is recorded or changed" || bad "decide other business number"
q "delete from public.location_number_holds where id = '$H3'" > /dev/null

# ---- extra days, metered only (LO5)
q "update public.locations set status = 'active', went_live_at = now() - interval '10 days' where id = '$LHB'; select public.zella_location_extra_open('$LHB');
   update public.location_extra_periods set starts_at = now() - interval '10 days' where location_id = '$LHB'" > /dev/null
# the billing dates on the business's clock, read once (review 6182355085: one date for every metering check)
NYD="date '$(q "select (now() at time zone 'America/New_York')::date")'"
[ "$(as "${U}01" "select public.zella_location_extra_days('$BA', $NYD - 30, $NYD) -> 'items' -> 0 ->> 'days'")" = 11 ] && ok "an extra live for 10 days counts 11 calendar days so far, by the day (LO5)" || bad "days"
[ "$(as "${U}01" "select public.zella_location_extra_days('$BA', $NYD, $NYD) ->> 'charged'")" = false ] && ok "it is metered only: nothing is charged (payments off)" || bad "charged"
[ "$(as "${U}02" "select public.zella_location_extra_days('$BA', $NYD, $NYD)")" = NOT_ALLOWED ] && ok "a business admin can't read billing days (TEN-9)" || bad "admin days"
# AA18: a paused location still counts against the plan and still bills
U0=$(al "${U}01" "$BA" used)
as "${U}01" "select public.zella_location_pause('$LHB', null, 'Closed for repairs')" > /dev/null
[ "$(q "select status from public.locations where id = '$LHB'")" = paused ] && [ "$(al "${U}01" "$BA" used)" = "$U0" ] \
  && ok "AA18: pausing the paid extra leaves the count unchanged ($U0 used): a paused location counts against the plan" || bad "AA18 count"
[ "$(q "select count(*) from public.location_extra_periods where location_id = '$LHB' and ends_at is null")" = 1 ] \
  && [ "$(as "${U}01" "select public.zella_location_extra_days('$BA', $NYD - 30, $NYD) -> 'items' -> 0 ->> 'days'")" = 11 ] \
  && ok "AA18: while paused its metered days keep running (still billed)" || bad "AA18 billing"
as "${U}01" "select public.zella_location_resume('$LHB')" > /dev/null
q "insert into public.location_settings (business_id, location_id, setting_key, value) values ('$BA', '$LHB', 'time_zone', '\"America/Chicago\"')" > /dev/null
R=$(as "${U}01" "select public.zella_location_close('$LHB', 'Harbor', 'Did not work out') ->> 'extra_ends_at'")
[ "$(q "select to_char(ends_at at time zone 'America/New_York', 'DD HH24:MI') from public.location_extra_periods where location_id = '$LHB'")" = "01 00:00" ] \
  && ok "with no billing period, the extra's days end at midnight on the business's clock, as the day count reads them" || bad "end clock: $(q "select ends_at at time zone 'America/New_York' from public.location_extra_periods where location_id = '$LHB'")"
[ -n "$R" ] && [ "$(q "select ends_at > now() from public.location_extra_periods where location_id = '$LHB'")" = t ] && ok "closing an extra ends its days at the end of the period, not today (LO5)" || bad "extra end: $R"

# ---- structure
[ "$(q "select count(*) from pg_class where relname in ('location_requests','location_number_holds','location_extra_periods') and relrowsecurity")" = 3 ] \
  && [ "$(q "select count(*) from (values ('anon'), ('authenticated')) r(r), (values ('public.location_requests'), ('public.location_number_holds'), ('public.location_extra_periods')) t(t),
              (values ('select'), ('insert'), ('update'), ('delete')) p(p) where has_table_privilege(r, t, p)")" = 0 ] \
  && ok "row security on the three new tables, no client grants (no table privilege for signed out or signed in users)" || bad "rls or grants"
[ "$(q "select count(*) from pg_proc where proname ~ '^zella_location' and has_function_privilege('anon', oid, 'execute')")" = 0 ] && ok "signed out callers run nothing" || bad "anon"
[ "$(q "select count(*) from pg_proc where proname in ('zella_location_create','zella_location_extra_open','zella_location_resume_due','zella_location_limits','zella_location_plan_guard_trg') and has_function_privilege('authenticated', oid, 'execute')")" = 0 ] \
  && ok "the helpers and the job are server only (SEC-7)" || bad "server only"
[ "$(rollback_try $M)" = ROLLBACK_BLOCKED ] && ok "rollback refuses once requests, holds or extra days exist (DB-4)" || bad "rollback not blocked"
loc_done
