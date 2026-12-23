#!/bin/bash
# Locations step 1 (sql/zella_locations.sql): every business gets one main location named after it, settings are the
# business's unless changed for a location, members keep every location, location_id on five tables with composite
# foreign keys, who may read and change what (TEN-7, TEN-15), and the exact rollback (DB-4). Isolated server only.
set -u
. "$(dirname "$0")/lib.sh"
loc_build ${ZT_DB:-zloc_locations}
M=zella_locations
loc_people
BA=$(mkbiz 'Test Acme Salons'); BB=$(mkbiz 'Test Other Dental' 'America/Chicago'); BC=$(mkbiz '   ')
LONG79=$(printf 'L%.0s' $(seq 79)); BD=$(mkbiz "$LONG79 Tail")   # a space at character 80
q "update public.businesses set address_line_1 = '1 Main St', city = 'Springfield', state = 'IL' where id = '$BA'" > /dev/null
MOA=$(member "$BA" "${U}01" owner); MAA=$(member "$BA" "${U}02" admin); MMA=$(member "$BA" "${U}03" manager)
MSA=$(member "$BA" "${U}04" staff); MVA=$(member "$BA" "${U}05" viewer); MOB=$(member "$BB" "${U}06" owner); MAB=$(member "$BB" "${U}11" admin)
q "insert into public.business_hours (business_id, weekday, opens, closes) values ('$BA', 1, '09:00', '17:00'), ('$BA', 2, '09:00', '17:00')" > /dev/null
q "insert into public.business_closures (business_id, starts_on, ends_on, label) values ('$BA', '2026-12-25', '2026-12-25', 'Holiday')" > /dev/null
q "insert into public.business_phone_numbers (business_id, e164, status) values ('$BA', '+15555550100', 'active'), ('$BB', '+15555550101', 'active')" > /dev/null
q "insert into public.appointments (business_id, title, start_time, end_time) values ('$BA', 'Old visit', now() - interval '3 days', now() - interval '3 days' + interval '1 hour')" > /dev/null
q "insert into public.calls (business_id, direction, to_number) values ('$BA', 'inbound', '+15555550100')" > /dev/null

# ---- apply, again, roll back, again, apply again (DB-2, DB-4)
BEFORE=$(snapshot)
apply $M && ok "applies" || { bad "apply: $(apply_err $M)"; loc_done; exit 1; }
AFTER=$(snapshot)
apply $M && [ "$(snapshot)" = "$AFTER" ] && ok "applies again with no change (safe to run twice)" || bad "second apply: $(apply_err $M)"
rollback $M && [ "$(snapshot)" = "$BEFORE" ] && ok "rollback restores everything exactly" || bad "rollback: $(rollback_err $M)"
rollback $M && [ "$(snapshot)" = "$BEFORE" ] && ok "rollback runs twice" || bad "second rollback"
apply $M && [ "$(snapshot)" = "$AFTER" ] && ok "applies again after the rollback, to the same state" || bad "re-apply"
[ "$(q "select count(*) from public.appointments where location_id is not null")/$(q "select count(*) from public.calls where location_id is not null")" = "0/0" ] \
  && ok "existing rows are not rewritten by the migration (DB-5: batch fill waits for approval)" || bad "existing rows were rewritten"

# ---- every business has exactly one main location, named after it (REQ-LOC-01, LO10)
[ "$(q "select count(*) from public.businesses b where (select count(*) from public.locations l where l.business_id = b.id and l.is_main) <> 1")" = 0 ] \
  && ok "every existing business has exactly one main location" || bad "main per business"
[ "$(q "select name || '|' || status from public.locations where business_id = '$BA'")" = "Test Acme Salons|active" ] && ok "the main location is named after the business and active" || bad "main name"
[ "$(q "select name from public.locations where business_id = '$BC'")" = "Main" ] && ok "a business with a blank name gets 'Main' (never an empty name)" || bad "blank name"
[ "$(q "select name from public.locations where business_id = '$BD'")" = "$LONG79" ] && ok "a name cut at 80 characters is trimmed again (no trailing space)" || bad "long name"
BE=$(mkbiz "$LONG79 Again")
[ "$(q "select name from public.locations where business_id = '$BE'")" = "$LONG79" ] && ok "and so is a new business's" || bad "long name new"
BN=$(mkbiz 'Test New Bakery')
[ "$(q "select name || '|' || is_main from public.locations where business_id = '$BN'")" = "Test New Bakery|true" ] && ok "a new business gets its main location at once" || bad "new business main"
[ "$(q "select count(*) from public.locations where is_main and seed_name is distinct from name")" = 0 ] && ok "every main keeps the name it was seeded with (seed_name), the trigger's and the seed's alike" || bad "seed_name"
TL=$(grep -n '^create trigger zella_location_new_business' "$REPO/sql/$M.sql" | cut -d: -f1); SL=$(grep -n '^insert into public.locations' "$REPO/sql/$M.sql" | head -1 | cut -d: -f1)
[ -n "$TL" ] && [ -n "$SL" ] && [ "$TL" -lt "$SL" ] && ok "the new business trigger is installed before the seed, so a business committed during the seed still gets its main" || bad "trigger after seed ($TL, $SL)"
LA=$(q "select id from public.locations where business_id = '$BA'"); LB=$(q "select id from public.locations where business_id = '$BB'")
q "insert into public.locations (business_id, name, is_main) values ('$BA', 'Second Main', true)" > /dev/null 2>&1 && bad "a second main was allowed" || ok "a business can't have two main locations"
q "update public.locations set status = 'closed', closed_at = now(), close_reason = 'test' where id = '$LA'" > /dev/null 2>&1 && bad "main closed" || ok "the main location can't be closed"
# a second location (written here as fixture data; adding through the app is tests/location_lifecycle)
LA2=$(q "insert into public.locations (business_id, name, status) values ('$BA', 'Uptown', 'setting_up') returning id" | head -1)
q "insert into public.locations (business_id, name) values ('$BA', 'uptown')" > /dev/null 2>&1 && bad "duplicate name" || ok "open location names are unique in a business, ignoring case"

# ---- structure: row security, grants, definer functions (TEN-2, SEC-5, SEC-6, SEC-8)
[ "$(q "select count(*) from pg_class where relname in ('locations','location_settings','member_locations') and relrowsecurity")" = 3 ] && ok "row security on all three new tables" || bad "rls"
[ "$(q "select count(*) from information_schema.role_table_grants where table_name in ('locations','location_settings','member_locations') and grantee in ('anon','authenticated','PUBLIC') and (grantee <> 'authenticated' or privilege_type <> 'SELECT')")" = 0 ] \
  && ok "signed out users get nothing; signed in users only read through the policies; no client writes" || bad "table grants"
SD=$(q "select count(*) from pg_proc where proname ~ '^zella_(location|locations|member_locations)' and (not prosecdef or not coalesce(array_to_string(proconfig, ','), '') like '%search_path=public%')")
[ "$SD" = 0 ] && ok "every location function is security definer with a pinned search_path" || bad "definer: $SD"
ANON=$(q "select count(*) from pg_proc where proname ~ '^zella_(location|locations|member_locations)' and has_function_privilege('anon', oid, 'execute')")
SRV=$(q "select string_agg(proname, ',' order by proname) from pg_proc where proname ~ '^zella_(location|locations|member_locations)' and has_function_privilege('authenticated', oid, 'execute')")
[ "$ANON" = 0 ] && [ "$SRV" = "zella_location_setting_reset,zella_location_setting_set,zella_location_settings,zella_location_visible,zella_locations_list,zella_member_locations,zella_member_locations_set" ] \
  && ok "signed out callers run nothing; helpers and the batch fill are server only (SEC-7)" || bad "execute: anon $ANON, signed in $SRV"
FK=$(q "select string_agg(conrelid::regclass::text, ',' order by conrelid::regclass::text) from pg_constraint where conname like '%\_location\_fkey' and conkey::int[] @> array[(select attnum from pg_attribute where attrelid = conrelid and attname = 'business_id')::int]")
[ "$FK" = "appointments,business_phone_numbers,callbacks,calls,location_settings,member_locations,resources" ] && ok "every link to a location is a composite foreign key with business_id (TEN-5)" || bad "fks: $FK"
IX=$(q "select count(*) from (values ('appointments'), ('calls'), ('callbacks'), ('resources'), ('business_phone_numbers')) t(t)
          join pg_index i on i.indexrelid = to_regclass('public.' || t.t || '_location_idx') and i.indrelid = ('public.' || t.t)::regclass and i.indisvalid")
[ "$IX" = 5 ] && ok "each new location_id has a valid index on its own table (DB-15)" || bad "indexes $IX"

# ---- composite keys and the fill trigger
R=$("${P[@]}" -v VERBOSITY=verbose -c "insert into public.appointments (business_id, title, start_time, end_time, location_id) values ('$BB', 'x', now() + interval '1 day', now() + interval '1 day 1 hour', '$LA')" 2>&1)
grep -qE 'ERROR: +23503: .*violates foreign key constraint "appointments_location_fkey"' <<< "$R" && ok "a row can't point at another business's location (TEN-5)" || bad "cross-business link: $R"
R=$(q "insert into public.appointments (business_id, title, start_time, end_time, location_id) values ('$BB', 'x', now() + interval '1 day', now() + interval '1 day 1 hour', '$LB') returning location_id" 2>&1)
[ "$R" = "$LB" ] && ok "the same row at its own business's location is stored (control)" || bad "same-business link: $R"
q "delete from public.appointments where business_id = '$BB' and title = 'x'" > /dev/null
q "update public.business_phone_numbers set location_id = '$LA2' where e164 = '+15555550100'" > /dev/null
q "insert into public.calls (business_id, direction, to_number) values ('$BA', 'inbound', '+15555550100')" > /dev/null
[ "$(q "select location_id from public.calls where business_id = '$BA' and location_id is not null")" = "$LA2" ] && ok "a new call takes the called number's location" || bad "call fill"
CID=$(q "select id from public.calls where location_id = '$LA2'")
q "insert into public.callbacks (business_id, call_id) values ('$BA', '$CID')" > /dev/null
[ "$(q "select location_id from public.callbacks where call_id = '$CID'")" = "$LA2" ] && ok "a callback takes its call's location" || bad "callback fill"
q "insert into public.appointments (business_id, title, start_time, end_time) values ('$BA', 'New visit', now() + interval '2 days', now() + interval '2 days 1 hour')" > /dev/null
[ "$(q "select location_id from public.appointments where title = 'New visit'")" = "$LA" ] && ok "a new appointment without a location takes the main location" || bad "appointment fill"
q "update public.business_phone_numbers set business_id = '$BB' where e164 = '+15555550100'" > /dev/null 2>&1
[ "$(q "select location_id from public.business_phone_numbers where e164 = '+15555550100'")" = "$LB" ] && ok "a number moved to another business takes that business's main location" || bad "number move"
q "update public.business_phone_numbers set business_id = '$BA', location_id = '$LA' where e164 = '+15555550100'" > /dev/null

# ---- batch fill (server only, waits for the owner's approval)
[ "$(q "select public.zella_location_backfill('appointments', 1)")" = 1 ] && ok "the batch fill does one batch of the size asked" || bad "batch size"
q "select public.zella_location_backfill('appointments', 100)" > /dev/null
[ "$(q "select count(*) from public.appointments a where location_id is distinct from (select id from public.locations l where l.business_id = a.business_id and l.is_main)")" = 0 ] \
  && ok "the batch fill puts every older appointment at its business's main location" || bad "backfill"
[ -n "$(as "${U}01" "select public.zella_location_backfill('calls', 10)" | grep -i 'permission denied')" ] && ok "signed in users can't run the batch fill" || bad "backfill grant"
q "select public.zella_location_backfill('businesses', 10)" > /dev/null 2>&1 && bad "backfill on another table" || ok "the batch fill refuses any other table"

# ---- settings: same as the business until changed here (AA10, REQ-LOC-09)
st() { as "$1" "select string_agg((s ->> 'key') || '=' || (s ->> 'state'), ',') from jsonb_array_elements(public.zella_location_settings('$2') -> 'settings') s" "${3:-aal1}"; }
[ "$(st "${U}01" "$LA2")" = "time_zone=same_as_business,address=same_as_business,hours=same_as_business,closures=same_as_business,greeting=same_as_business,transfers=same_as_business,services=same_as_business,knowledge=same_as_business" ] \
  && ok "a new location's eight settings all read 'same as the business'" || bad "initial states: $(st "${U}01" "$LA2")"
[ "$(as "${U}01" "select public.zella_location_settings('$LA2') -> 'settings' -> 0 ->> 'value'")" = "America/New_York" ] && ok "its time zone is the business's" || bad "tz value"
R=$(as "${U}02" "select public.zella_location_setting_set('$LA2', 'hours', '[{\"weekday\":1,\"opens\":\"10:00\",\"closes\":\"18:00\"}]') -> 'settings' -> 2 ->> 'state'")
[ "$R" = changed_here ] && ok "an admin changes the hours here: 'changed here'" || bad "set hours: $R"
[ "$(as "${U}01" "select public.zella_location_settings('$LA') -> 'settings' -> 2 ->> 'state'")" = same_as_business ] && ok "changing one location never changes another" || bad "other location changed"
[ "$(q "select count(*) from public.business_hours where business_id = '$BA' and opens = '09:00'")" = 2 ] && ok "the business's own hours are untouched" || bad "business hours changed"
R=$(q "select public.zella_location_effective('$LA2', 'hours')"); grep -q '10:00' <<< "$R" && ok "the effective hours at that location are its own" || bad "effective hours"
as "${U}01" "select public.zella_location_setting_set('$LA2', 'closures', '[{\"starts_on\":\"2027-01-03\",\"ends_on\":\"2027-01-03\",\"label\":\"Inventory\"}]')" > /dev/null
[ "$(q "select jsonb_array_length(public.zella_location_effective('$LA2', 'closures'))")" = 2 ] && ok "closed days add to the business's (holiday entered once for all)" || bad "closures"
for bad_value in "'hours'|'[{\"weekday\":1,\"opens\":\"18:00\",\"closes\":\"10:00\"}]'" "'hours'|'[{\"weekday\":1,\"opens\":\"09:00\",\"closes\":\"12:00\"},{\"weekday\":1,\"opens\":\"11:00\",\"closes\":\"13:00\"}]'" \
    "'time_zone'|'\"Mars/Olympus\"'" "'time_zone'|'\"UTC\"'" "'transfers'|'{\"transfer_number\":\"+445555550100\"}'" "'transfers'|'{\"transfer_number\":\"+15555550102\",\"other\":1}'" \
    "'services'|'[\"Not a service\"]'" "'greeting'|'\"\"'" "'address'|'{\"line1\":\"1 St\",\"evil\":\"x\"}'" "'knowledge'|'[{\"question\":\"Q?\",\"answer\":\"\"}]'" \
    "'closures'|'[{\"starts_on\":\"2027-02-30\",\"ends_on\":\"2027-02-30\"}]'" "'nonsense'|'1'"; do
  k=${bad_value%%|*}; v=${bad_value#*|}
  R=$(as "${U}01" "select public.zella_location_setting_set('$LA2', $k, $v)")
  [ "$R" = INVALID_SETTING ] || [ "$R" = BAD_SETTING ] || { bad "accepted $k $v: $R"; mal=$((${mal:-0} + 1)); }
done
[ "${mal:-0}" = 0 ] && ok "12 malformed values are refused with INVALID_SETTING or BAD_SETTING (SEC-13)"
R=$(as "${U}01" "select public.zella_location_setting_set('$LA2', 'hours', '[{\"weekday\":1,\"opens\":\"09:00\",\"closes\":\"12:00\"},{\"weekday\":1,\"opens\":\"09:00\",\"closes\":\"12:00\"}]')")
[ "$R" = INVALID_SETTING ] && ok "the same opening hours entered twice are refused as an overlap" || bad "duplicate hours: $R"
R=$(as "${U}01" "select public.zella_location_setting_set('$LA2', 'hours', '[{\"weekday\":1,\"opens\":\"09:00\",\"closes\":\"12:00\"},{\"weekday\":1,\"opens\":\"12:00\",\"closes\":\"17:00\"}]') -> 'settings' -> 2 ->> 'state'")
[ "$R" = changed_here ] && ok "back to back opening hours are still allowed" || bad "adjacent hours: $R"
as "${U}01" "select public.zella_location_setting_reset('$LA2', 'hours')" > /dev/null
[ "$(q "select count(*) from public.audit_logs where action = 'location.setting_reset' and entity_id = '$LA2'")" = 1 ] && ok "the reset that removes the hours change is audited" || bad "first reset audit"
q "insert into public.business_closures (business_id, starts_on, ends_on, label, opens, closes) values ('$BA', '2026-12-24', '2026-12-24', 'Short day', '09:00', '13:00')" > /dev/null
[ "$(as "${U}01" "select s -> 'value' -> 0 ->> 'opens' || '-' || (s -> 'value' -> 0 ->> 'closes') from jsonb_array_elements(public.zella_location_settings('$LA2') -> 'settings') s where s ->> 'key' = 'closures'")" = "09:00-13:00" ] \
  && ok "a business short day keeps its hours in a location's settings" || bad "short day hours"
q "delete from public.business_closures where business_id = '$BA' and label = 'Short day'" > /dev/null
as "${U}01" "select public.zella_location_setting_set('$LA2', 'transfers', '{\"transfer_number\":\"+15555550102\"}')" > /dev/null
[ "$(as "${U}03" "select public.zella_location_settings('$LA2') -> 'settings' -> 5 -> 'value' ->> 'transfer_number'")" = "•••0102" ] && ok "a manager sees transfer numbers masked (section 27)" || bad "mask"
[ "$(as "${U}01" "select public.zella_location_settings('$LA2') -> 'settings' -> 5 -> 'value' ->> 'transfer_number'")" = "+15555550102" ] && ok "the owner sees the transfer number" || bad "owner transfers"
[ "$(as "${U}03" "select count(*) from public.location_settings where setting_key = 'transfers'")/$(as "${U}01" "select count(*) from public.location_settings where setting_key = 'transfers'")" = "0/1" ] \
  && ok "a manager can't read the transfer row from the table either; the owner can" || bad "manager table transfers"
[ "$(as "${U}03" "select count(*) from public.location_settings where setting_key = 'closures'")" = 1 ] && ok "a manager still reads the other changed settings" || bad "manager table read"
[ "$(q "select count(*) from public.audit_logs where action = 'location.setting_changed' and new_data -> 'value' = '\"changed\"' and old_data -> 'value' = 'null' and new_data ->> 'key' = 'transfers'")" = 1 ] \
  && ok "transfer numbers are audited as 'changed' only (DB-13)" || bad "transfer audit"
R=$(as "${U}01" "select public.zella_location_setting_reset('$LA2', 'hours') -> 'settings' -> 2 ->> 'state'")
[ "$R" = same_as_business ] && [ "$(q "select count(*) from public.audit_logs where action = 'location.setting_reset' and entity_id = '$LA2'")" = 1 ] && ok "resetting again, with nothing changed, stays the business's and adds no audit record" || bad "reset: $R"

# ---- who may do what (TEN-7, TEN-9, LO9)
[ "$(as "${U}03" "select public.zella_location_setting_set('$LA2', 'greeting', '\"Hi\"')")" = NOT_ALLOWED ] && ok "a manager can't change location settings" || bad "manager write"
[ "$(as "${U}04" "select public.zella_location_settings('$LA2')")" = NOT_ALLOWED ] && ok "staff can't read location settings" || bad "staff read"
[ "$(as "${U}06" "select public.zella_location_settings('$LA2')")" = NOT_ALLOWED ] && ok "another business's owner can't read them" || bad "cross read"
[ "$(as "${U}06" "select public.zella_location_setting_set('$LA2', 'greeting', '\"Hi\"')")" = NOT_ALLOWED ] && ok "another business's owner can't change them" || bad "cross write"
[ "$(as "${U}11" "select public.zella_locations_list('$BA')")" = NOT_ALLOWED ] && ok "another business's admin can't list them" || bad "cross list"
[ "$(as "${U}09" "select public.zella_location_setting_set('$LA2', 'greeting', '\"Hi\"', 'Owner asked by phone')" aal1)" = NOT_ALLOWED ] && ok "a platform admin without a two step sign in is refused" || bad "no mfa"
[ "$(as "${U}09" "select public.zella_location_setting_set('$LA2', 'greeting', '\"Hi\"')" aal2)" = REASON_REQUIRED ] && ok "a platform admin must give a reason (LO9)" || bad "no reason"
[ "$(as "${U}08" "select public.zella_location_setting_set('$LA2', 'greeting', '\"Hi\"', 'Asked')" aal2)" = NOT_ALLOWED ] && ok "businesses.view alone can't change settings" || bad "view write"
# businesses.manage without businesses.view: refused, nothing saved and nothing audited (the role gets view back after)
SET_BEFORE=$(q "select coalesce(md5(string_agg(setting_key || ':' || value::text, ',' order by setting_key)), 'none') from public.location_settings where location_id = '$LA2'")
AUD_BEFORE=$(q "select count(*) from public.audit_logs where entity_id = '$LA2'")
q "delete from public.platform_role_permissions where role = 'platform_operations' and permission = 'businesses.view'" > /dev/null
R=$(as "${U}09" "select public.zella_location_setting_set('$LA2', 'greeting', '\"Hi\"', 'Owner asked by phone')" aal2)
q "insert into public.platform_role_permissions (role, permission) values ('platform_operations','businesses.view')" > /dev/null
[ "$R" = NOT_ALLOWED ] \
  && [ "$(q "select coalesce(md5(string_agg(setting_key || ':' || value::text, ',' order by setting_key)), 'none') from public.location_settings where location_id = '$LA2'")" = "$SET_BEFORE" ] \
  && [ "$(q "select count(*) from public.audit_logs where entity_id = '$LA2'")" = "$AUD_BEFORE" ] \
  && ok "businesses.manage without businesses.view can't change settings: nothing saved, nothing audited" || bad "manage without view: $R"
as "${U}09" "select public.zella_location_setting_set('$LA2', 'greeting', '\"Thank you for calling Acme Salons, Uptown.\"', 'Owner asked by phone')" aal2 > /dev/null
[ "$(q "select new_data ->> 'by' || '|' || (new_data ->> 'reason') from public.audit_logs where action = 'location.setting_changed' and new_data ->> 'key' = 'greeting'")" = "platform|Owner asked by phone" ] \
  && ok "a platform admin with businesses.manage changes it with a reason, audited (TEN-6)" || bad "platform write"
[ "$(as "${U}08" "select public.zella_locations_list('$BA') ->> 'total'" aal2)" = 2 ] && ok "a platform admin with businesses.view reads the list" || bad "platform read"
[ "$(as "${U}05" "select public.zella_locations_list('$BA') ->> 'total'")" = 2 ] && ok "a viewer reads the list" || bad "viewer list"
[ "$(as "${U}05" "select public.zella_locations_list('$BA', 0)")" = BAD_INPUT ] && ok "an out of range page size is refused (SCL-1)" || bad "limit"
[ "$(as "${U}01" "select public.zella_locations_list('$BA', 1, 1) -> 'items' -> 0 ->> 'name'")" = "Uptown" ] && ok "the list pages: main first, then by name" || bad "paging"
q "update public.locations set status = 'closed', closed_at = now(), close_reason = 'fixture' where id = '$LA2'" > /dev/null
[ "$(as "${U}01" "select public.zella_location_setting_set('$LA2', 'greeting', '\"Hi\"')")" = LOCATION_CLOSED ] && ok "a closed location's settings can't change" || bad "closed write"
q "update public.locations set status = 'setting_up', closed_at = null, close_reason = null where id = '$LA2'" > /dev/null

# ---- member limits (REQ-LOC-06, LO11)
[ "$(as "${U}04" "select count(*) from public.locations")" = 2 ] && ok "staff with no limit see every location (LO11)" || bad "staff all"
[ "$(as "${U}02" "select public.zella_member_locations_set('$MOA', array['$LA2']::uuid[])")" = ROLE_SEES_ALL_LOCATIONS ] && ok "an owner can't be limited" || bad "limit owner"
[ "$(as "${U}02" "select public.zella_member_locations_set('$MSA', array['$LB']::uuid[])")" = LOCATION_NOT_IN_BUSINESS ] && ok "a member can't be limited to another business's location" || bad "cross limit"
[ "$(as "${U}03" "select public.zella_member_locations_set('$MSA', array['$LA2']::uuid[])")" = NOT_ALLOWED ] && ok "a manager can't set limits" || bad "manager limit"
as "${U}02" "select public.zella_member_locations_set('$MSA', array['$LA2']::uuid[])" > /dev/null
[ "$(as "${U}04" "select string_agg(name, ',') from public.locations")" = "Uptown" ] && ok "a limited staff member sees only their location (row security)" || bad "limited rls"
[ "$(as "${U}04" "select public.zella_locations_list('$BA') ->> 'total'")" = 1 ] && ok "and only that one in the list" || bad "limited list"
[ "$(as "${U}01" "select public.zella_member_locations('$BA') -> 'members' -> 3 -> 'locations' ->> 0")" = "$LA2" ] && ok "the owner sees who is limited where" || bad "member read"
[ "$(as "${U}04" "select public.zella_member_locations('$BA')")" = NOT_ALLOWED ] && ok "staff can't read everyone's limits" || bad "staff member read"
[ "$(as "${U}02" "select public.zella_member_locations_set('$MSA', array[null]::uuid[])")" = BAD_INPUT ] && [ "$(as "${U}04" "select count(*) from public.locations")" = 1 ] \
  && ok "a list of only missing locations is refused and never widens access (SEC-9)" || bad "null limit"
[ "$(as "${U}02" "select public.zella_member_locations_set('$MSA', array['$LA2', null]::uuid[])")" = BAD_INPUT ] && ok "a missing location in a list is refused" || bad "null in list"
# a manager limited to Uptown who is also a platform admin with businesses.manage: the platform write at Main returns its settings
q "update public.business_members set role = 'manager' where id = '$MSA'" > /dev/null
q "insert into public.platform_admins (user_id, role) values ('${U}04', 'platform_operations')" > /dev/null
R=$(as "${U}04" "select public.zella_location_setting_set('$LA', 'greeting', '\"Welcome to Acme\"', 'Owner asked by phone') ->> 'location_id'" aal2)
[ "$R" = "$LA" ] && [ "$(q "select count(*) from public.location_settings where location_id = '$LA' and setting_key = 'greeting'")" = 1 ] \
  && ok "a platform write is answered with that location's settings, not refused by a member limit" || bad "platform write response: $R"
[ "$(as "${U}04" "select public.zella_location_settings('$LA')" aal1)" = NOT_ALLOWED ] && ok "without the platform sign in the limited member still can't read Main" || bad "limited read"
q "delete from public.location_settings where location_id = '$LA'; delete from public.platform_admins where user_id = '${U}04'; update public.business_members set role = 'staff' where id = '$MSA'" > /dev/null
as "${U}02" "select public.zella_member_locations_set('$MSA', '{}')" > /dev/null
[ "$(as "${U}04" "select count(*) from public.locations")" = 2 ] && [ "$(q "select count(*) from public.audit_logs where action = 'location.member_limits_changed'")" = 2 ] \
  && ok "an empty list gives every location back; both changes audited" || bad "unlimit"
[ "$(as "${U}06" "select count(*) from public.locations where business_id = '$BA'")" = 0 ] && ok "another business's owner sees none of these rows" || bad "cross rls"
# owner decision (4 Dec 2026): a save names the locations it was made against; if they changed since, it is refused
# (STALE) and nothing changes; the same list again is still no change
as "${U}02" "select public.zella_member_locations_set('$MSA', array['$LA2']::uuid[], null, '{}'::uuid[])" > /dev/null
[ "$(as "${U}02" "select public.zella_member_locations_set('$MSA', array['$LA']::uuid[], null, '{}'::uuid[])")/$(q "select string_agg(location_id::text, ',') from public.member_locations where member_id = '$MSA'")" = "STALE/$LA2" ] \
  && ok "a member limit saved against an outdated view (expected all, now Uptown) is refused (STALE); the limit stays" || bad "member stale: $(q "select count(*) from public.member_locations where member_id = '$MSA'")"
[ "$(as "${U}02" "select public.zella_member_locations_set('$MSA', array['$LA2']::uuid[], null, '{}'::uuid[]) -> 'members' -> 3 -> 'locations' ->> 0")" = "$LA2" ] \
  && ok "saving the list it already has is still no change, whatever was expected" || bad "member no change"
[ "$(as "${U}02" "select public.zella_member_locations_set('$MSA', '{}'::uuid[], null, array['$LA2']::uuid[]) -> 'members' -> 3 ->> 'locations'")" = all ] \
  && ok "with the current list as expected, the save applies" || bad "member expected save"
# review 6182355085: a platform operator with businesses.manage but not businesses.view saves a limit and gets its answer
q "delete from public.platform_role_permissions where role = 'platform_operations' and permission = 'businesses.view'" > /dev/null
R=$(as "${U}09" "select public.zella_member_locations_set('$MSA', array['$LA2']::uuid[], 'Owner asked by phone') -> 'members' -> 3 -> 'locations' ->> 0" aal2)
[ "$R" = "$LA2" ] && [ "$(q "select count(*) from public.member_locations where member_id = '$MSA'")" = 1 ] \
  && ok "a manage-only operator's saved limit is answered with the limits, not NOT_ALLOWED" || bad "manage-only answer: $R"
q "insert into public.platform_role_permissions (role, permission) values ('platform_operations', 'businesses.view')" > /dev/null
as "${U}02" "select public.zella_member_locations_set('$MSA', '{}')" > /dev/null

# ---- the rollback refuses once there is customer data (DB-4), and works again once it is gone
[ "$(rollback_try $M)" = ROLLBACK_BLOCKED ] && ok "rollback refuses while a business has a second location" || bad "rollback not blocked"
q "delete from public.location_settings; update public.calls set location_id = null where location_id = '$LA2'; update public.callbacks set location_id = null; delete from public.locations where not is_main" > /dev/null
# review 6182355085: a paused main location holds the owner's pause (when, until, why): the rollback never drops it
q "update public.locations set status = 'paused', paused_at = now(), pause_reason = 'Owner paused it' where id = '$LA'" > /dev/null
[ "$(rollback_try $M)" = ROLLBACK_BLOCKED ] && [ "$(q "select status from public.locations where id = '$LA'")" = paused ] \
  && ok "rollback refuses while a location is paused (its pause is kept)" || bad "paused rollback: $(rollback_err $M)"
q "update public.locations set status = 'active', paused_at = null, pause_reason = null where id = '$LA'" > /dev/null
q "update public.locations set name = 'Main' where id = '$LA'" > /dev/null
[ "$(rollback_try $M)" = ROLLBACK_BLOCKED ] && ok "rollback refuses when a main location was renamed to 'Main' (the owner's name is kept)" || bad "renamed to Main"
q "update public.locations set name = 'Test Acme Salons' where id = '$LA'" > /dev/null
# the business renamed after the apply: its untouched main still matches its seed, so the rollback below is not blocked
q "update public.businesses set name = 'Test Acme Salons and Spa' where id = '$BA'" > /dev/null
# a business created while the rollback runs: the rollback takes the businesses lock first, so the two never deadlock
TMPD=$(mktemp -d)
( PGAPPNAME=zbz1 "${P[@]}" -c "begin" -c "lock table public.businesses in row exclusive mode" -c "select pg_sleep(3)" \
    -c "insert into public.businesses (name, onboarding_status, timezone) values ('Test Late Bakery', 'active', 'America/New_York')" -c "commit" > "$TMPD/b1" 2>&1 ) &
UP=no; for i in $(seq 100); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zbz1' and query like 'select pg_sleep%'")" = 1 ] && { UP=yes; break; }; sleep 0.1; done
( PGAPPNAME=zrb1 "${P[@]}" -f "$REPO/sql/rollback/${M}_rollback.sql" > "$TMPD/r1" 2>&1 ) &
# the overlap is seen, not assumed: the rollback waits on a lock while the writer still holds its transaction
RBW=no; for i in $(seq 25); do [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zrb1' and wait_event_type = 'Lock'")" = 1 ] \
  && [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = 'zbz1' and state <> 'idle'")" = 1 ] && { RBW=yes; break; }; sleep 0.1; done
wait
[ "$UP" = yes ] && [ "$RBW" = yes ] && ! grep -q ERROR "$TMPD/b1" && ! grep -q ERROR "$TMPD/r1" && [ "$(q "select to_regclass('public.locations') is null")/$(q "select count(*) from public.businesses where name = 'Test Late Bakery'")" = t/1 ] \
  && ok "rollback works once the extra data is gone, after the business was renamed, and with a business created at the same time (the rollback seen waiting for it; no deadlock)" || bad "rollback with a new business (waited: $RBW): $(grep -m1 ERROR "$TMPD/b1") $(grep -m1 ERROR "$TMPD/r1")"
rm -rf "$TMPD"
# a staged index left invalid by a failed concurrent build stops the apply (INDEX_INVALID); nothing is applied
q "alter table public.calls add column location_id uuid; create index calls_location_idx on public.calls (business_id, location_id);
   update pg_index set indisvalid = false where indexrelid = 'public.calls_location_idx'::regclass" > /dev/null
! apply $M && grep -q INDEX_INVALID "$ZLOG/apply_$M" && [ "$(q "select to_regclass('public.locations') is null")" = t ] \
  && ok "an invalid staged index stops the apply (INDEX_INVALID), with nothing applied" || bad "invalid index: $(apply_err $M)"
q "drop index public.calls_location_idx; alter table public.calls drop column location_id" > /dev/null
loc_done
