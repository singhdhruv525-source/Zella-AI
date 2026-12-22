#!/usr/bin/env bash
# sql/zella_messaging_profiles.sql (owner, 14 Dec 2026: each business has its own Telnyx messaging profile, made from the
# admin dashboard, so a STOP to one business never blocks another) on an ISOLATED copy of production's structure (never
# production; QA-1). No provider is called: the claim and finish steps only. Checks: before, there is nowhere to record a
# profile; applies twice; only telephony.manage claims, a closed business is refused; one claim at a time (a second is
# BUSY), the finish needs that claim and records ready or failed, audited; a ready profile is never claimed again; a
# failed one is claimed again keeping the profile id made so far; a number put on another business's profile and moved back is put on
# this one again; two records at once, each holding a number the other has now, never deadlock; the read needs
# businesses.view and shows no id;
# signed in people and anonymous can't call anything or read the table; the rollback refuses while a profile is recorded
# (a claim that commits while it runs included), is exact otherwise, and runs twice; a changed function stops the file.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
ZSFX="$$_$RANDOM"; DB=${DB:-zmsp_$ZSFX}
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zmsp_tpl_$ZSFX}
. "$REPO/tests/lib/own_state.sh" zella_messaging_profiles   # applied (sql/MANIFEST): the state before it, then production now
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
zclaim_build ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build"; ZCLAIM_STATUS=1; exit 1; }
FILE="$REPO/sql/zella_messaging_profiles.sql"; RB="$REPO/sql/rollback/zella_messaging_profiles_rollback.sql"
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "$1" 2>&1; }
srv() { "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "set role service_role" -c "$1" 2>&1 | head -1; }
OWNER=e5000000-0000-4000-8000-000000000001; RO=e5000000-0000-4000-8000-000000000002
BIZ=e5000000-0000-4000-8000-0000000000b1; SHUT=e5000000-0000-4000-8000-0000000000b2; OTHER=e5000000-0000-4000-8000-0000000000b3
q "insert into auth.users (id, email, invited_at) values ('$OWNER', 'owner@msp.test', now()), ('$RO', 'readonly@msp.test', now());
   insert into public.platform_admins (user_id, role) values ('$OWNER', 'zella_owner'), ('$RO', 'read_only_admin') on conflict do nothing;
   insert into public.platform_role_permissions (role, permission) values ('read_only_admin', 'businesses.view') on conflict do nothing;
   insert into public.businesses (id, name, industry_id, onboarding_status, timezone) values
     ('$BIZ', 'Profile Test Plumbing', (select id from public.industries where slug = 'beauty-salon'), 'active', 'America/Chicago'),
     ('$SHUT', 'Closed Test Salon', (select id from public.industries where slug = 'beauty-salon'), 'active', 'America/Chicago');
   update public.businesses set cancelled_at = now(), is_active = false where id = '$SHUT'" > /dev/null 2>&1 || { echo "FAIL fixtures"; ZCLAIM_STATUS=1; exit 1; }

if ! zown_now; then
[ "$(q "select to_regclass('public.business_messaging_profiles') is null")" = t ] && ok "before: nowhere to record a business's messaging profile (the gap)" || bad "before"
"${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && "${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && ok "applies, and applies again" || bad "apply $("${P[@]}" -d "$DB" -f "$FILE" 2>&1 | grep -m1 ERROR)"
fi

claim() { srv "select public.zella_messaging_profile_claim('$1', '$2')::text"; }
v=$(claim "$RO" "$BIZ"); [[ "$v" == *NOT_ALLOWED* ]] && ok "only telephony.manage may claim" || bad "ro claim $v"
v=$(claim "$OWNER" "$SHUT"); [[ "$v" == *BUSINESS_CLOSED* ]] && ok "a closed business is refused" || bad "closed $v"
q "update public.businesses set suspended_at = now() where id = '$BIZ'" > /dev/null
v=$(claim "$OWNER" "$BIZ"); [[ "$v" == *BUSINESS_NOT_AVAILABLE* ]] && ok "a suspended business is refused (CodeAnt on #823)" || bad "suspended $v"
q "update public.businesses set suspended_at = null where id = '$BIZ'" > /dev/null
c1=$(claim "$OWNER" "$BIZ"); C=$(echo "$c1" | sed -E 's/.*"claim": "([0-9a-f-]+)".*/\1/')
[[ "$c1" == *'"state": "claimed"'* && "$c1" == *'"business_name": "Profile Test Plumbing"'* ]] && ok "a claim names the business, nothing made yet" || bad "claim $c1"
v=$(claim "$OWNER" "$BIZ"); [[ "$v" == *PROFILE_BUSY* ]] && ok "a second claim while one runs is BUSY" || bad "busy $v"
fin() { srv "select public.zella_messaging_profile_finish('$OWNER', '$BIZ', '$1', '$2', ${3:-null}, ${4:-null}) ->> 'status'"; }
v=$(fin "00000000-0000-4000-8000-000000000000" ready "'mp_1'"); [[ "$v" == *NOT_CLAIMED* ]] && ok "a finish needs the claim" || bad "wrong claim $v"
[ "$(fin "$C" failed "'mp_1'" "'Telnyx refused the keyword replies'")" = failed ] && ok "a failure is recorded with the profile made so far" || bad "fail"
c2=$(claim "$OWNER" "$BIZ"); C2=$(echo "$c2" | sed -E 's/.*"claim": "([0-9a-f-]+)".*/\1/')
[[ "$c2" == *'"profile_id": "mp_1"'* ]] && ok "a failed one is claimed again, keeping the profile id (never made twice)" || bad "reclaim $c2"
[ "$(fin "$C2" ready "'mp_1'")" = ready ] && ok "ready is recorded" || bad "ready"
v=$(claim "$OWNER" "$BIZ"); [[ "$v" == *'"state": "ready"'* ]] && ok "a ready profile is never claimed again" || bad "ready claim $v"
[ "$(q "select count(*) from public.audit_logs where business_id = '$BIZ' and action in ('telephony.messaging_profile_ready', 'telephony.messaging_profile_failed')")" = 2 ] && ok "each finish is audited on the business" || bad "audit"
# the business's numbers on its profile: only its own active numbers, recorded and audited; the read counts them
q "insert into public.business_phone_numbers (business_id, e164, status) values ('$BIZ', '+15550170001', 'active'), ('$BIZ', '+15550170002', 'paused'), ('$SHUT', '+15550170003', 'active')" > /dev/null
v=$(srv "select public.zella_messaging_profile_numbers('$OWNER', '$BIZ')::text")
[[ "$v" == *'"profile_id": "mp_1"'* && "$v" == *'"to_attach": ["+15550170001"]'* ]] && ok "the numbers to put on the profile: this business's active ones only" || bad "numbers $v"
v=$(srv "select public.zella_messaging_profile_numbers('$RO', '$BIZ')::text"); [[ "$v" == *NOT_ALLOWED* ]] && ok "only telephony.manage reads the profile id" || bad "ro numbers $v"
srv "select public.zella_messaging_profile_attached('$OWNER', '$BIZ', array['+15550170001', '+15550170003', '+15550170002'])" > /dev/null
[ "$(q "select array_to_string(attached_numbers, ',') from public.business_messaging_profiles where business_id = '$BIZ'")" = "+15550170001" ] && ok "only the business's own active numbers are recorded as on its profile" || bad "attached $(q "select attached_numbers from public.business_messaging_profiles")"
[ "$(q "select count(*) from public.audit_logs where business_id = '$BIZ' and action = 'telephony.messaging_numbers_attached'")" = 1 ] && ok "putting numbers on the profile is audited" || bad "attach audit"
v=$(srv "select public.zella_messaging_profile_numbers('$OWNER', '$BIZ')::text"); [[ "$v" == *'"to_attach": []'* ]] && ok "an attached number isn't put on again" || bad "to_attach after $v"
# CodeAnt on #823 (sql/zella_messaging_profiles.sql:156): a number moved to another business, or paused, after Telnyx put it
# on this profile but before the record: the record waits for that change (the number's row FOR SHARE, as a move locks it
# FOR UPDATE), then leaves it out and names it, so it is never recorded for its old business
q "insert into public.businesses (id, name, industry_id, onboarding_status, timezone) values ('$OTHER', 'Other Test Salon', (select id from public.industries where slug = 'beauty-salon'), 'active', 'America/Chicago');
   insert into public.business_phone_numbers (business_id, e164, status) values ('$BIZ', '+15550170004', 'active'), ('$BIZ', '+15550170005', 'active');
   insert into public.number_moves (phone_number_id, e164, from_business, to_business, reason, consent_note, consent_at, prepared_by, status, hold_until)
     select id, e164, '$BIZ', '$OTHER', 'Test move', 'Owner agreed', now(), '$OWNER', 'approved', now() - interval '1 minute' from public.business_phone_numbers where e164 = '+15550170005'" > /dev/null
MOVE=$(q "select id from public.number_moves where e164 = '+15550170005'")
( "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "begin" -c "update public.business_phone_numbers set status = 'paused' where e164 = '+15550170004'" \
    -c "select public.zella_number_move_complete('$OWNER', '$MOVE')" -c "select pg_sleep(2)" -c "commit" > "$HERE/.move_$ZSFX.log" 2>&1 ) &
MOVER=$!
sleep 0.7
v=$(srv "select public.zella_messaging_profile_attached('$OWNER', '$BIZ', array['+15550170004', '+15550170005'])::text"); wait "$MOVER"
mv=$(q "select business_id = '$OTHER' from public.business_phone_numbers where e164 = '+15550170005'"); cat "$HERE/.move_$ZSFX.log" | grep -m1 ERROR; rm -f "$HERE/.move_$ZSFX.log"
[[ "$mv" == t && "$v" == *'"numbers_left_out": ["+15550170004", "+15550170005"]'* && "$v" == *'"numbers_on_profile": 1'* ]] \
  && [ "$(q "select array_to_string(attached_numbers, ',') from public.business_messaging_profiles where business_id = '$BIZ'")" = "+15550170001" ] \
  && ok "a number moved or paused while it was put on the profile is waited for, left out and named, never recorded for its old business" || bad "moved while recording ($mv) $v"
v=$(srv "select public.zella_messaging_profile_get('$RO', '$BIZ')::text")
[[ "$v" == *'"status": "ready"'* && "$v" != *mp_1* && "$v" == *'"numbers_on_profile": 1'* && "$v" == *'"numbers_active": 1'* ]] && ok "the read needs businesses.view and shows the state and counts, never the provider id" || bad "get $v"
for role in authenticated anon; do
  v=$("${P[@]}" -d "$DB" -c "set role $role" -c "select public.zella_messaging_profile_numbers('$OWNER', '$BIZ')" 2>&1 | tail -1)
  w=$("${P[@]}" -d "$DB" -c "set role $role" -c "select count(*) from public.business_messaging_profiles" 2>&1 | tail -1)
  [[ "$v" == *"permission denied"* && "$w" == *"permission denied"* ]] && ok "$role can't call the functions or read the table" || bad "$role $v $w"
done
[ "$(q "select relrowsecurity from pg_class where oid = 'public.business_messaging_profiles'::regclass")" = t ] && ok "row security on (TEN-2)" || bad "rls"

# CodeAnt on #823 (sql/zella_messaging_profiles.sql:142): a number put on A's profile, moved to B and put on B's profile
# (at Telnyx a number sits on one profile), then moved back to A, is put on A's profile again: B's record takes it off
# A's list, so A's list never says it is still there
X=+15550170006
c3=$(claim "$OWNER" "$OTHER"); C3=$(echo "$c3" | sed -E 's/.*"claim": "([0-9a-f-]+)".*/\1/')
srv "select public.zella_messaging_profile_finish('$OWNER', '$OTHER', '$C3', 'ready', 'mp_2', null)" > /dev/null
q "insert into public.business_phone_numbers (business_id, e164, status) values ('$BIZ', '$X', 'active')" > /dev/null
srv "select public.zella_messaging_profile_attached('$OWNER', '$BIZ', array['$X'])" > /dev/null
move_num() {   # the number moves from one business to the other through a number move (the move guard refuses a plain update)
  local m; m=$(q "insert into public.number_moves (phone_number_id, e164, from_business, to_business, reason, consent_note, consent_at, prepared_by, status, hold_until)
    select id, e164, '$2', '$3', 'Test move', 'Owner agreed', now(), '$OWNER', 'approved', now() - interval '1 minute' from public.business_phone_numbers where e164 = '$1' returning id" | head -1)
  q "select public.zella_number_move_complete('$OWNER', '$m')" > /dev/null; q "update public.business_phone_numbers set status = 'active' where e164 = '$1'" > /dev/null; }   # a moved number arrives paused
move_num "$X" "$BIZ" "$OTHER"
v=$(srv "select public.zella_messaging_profile_numbers('$OWNER', '$OTHER') -> 'to_attach'"); [[ "$v" == *"$X"* ]] || bad "moved to B, B should put it on: $v"
srv "select public.zella_messaging_profile_attached('$OWNER', '$OTHER', array['$X'])" > /dev/null
move_num "$X" "$OTHER" "$BIZ"
v=$(srv "select public.zella_messaging_profile_numbers('$OWNER', '$BIZ') -> 'to_attach'")
g=$(srv "select public.zella_messaging_profile_get('$RO', '$BIZ') ->> 'numbers_on_profile'")
[[ "$v" == *"$X"* && "$g" == 1 && "$(q "select count(*) from public.business_messaging_profiles where '$X' = any (attached_numbers)")" == 1 ]] \
  && ok "a number put on another business's profile and moved back is put on this profile again, not read as still on it" || bad "moved back: to_attach $v, on profile $g"
# CodeAnt on #823 (sql/zella_messaging_profiles.sql:171): two records at once, each business's list holding a number
# the other one has now, never deadlock. A third session holds both numbers' rows, so each record has locked its own
# profile row (the old order) before it reads the numbers; once both wait, it lets go, and each then takes the other's
# number off the other's list
Y1=+15550170007; Y2=+15550170008
q "insert into public.business_phone_numbers (business_id, e164, status) values ('$BIZ', '$Y1', 'active'), ('$OTHER', '$Y2', 'active');
   update public.business_messaging_profiles set attached_numbers = attached_numbers || '{$Y2}'::text[] where business_id = '$BIZ';
   update public.business_messaging_profiles set attached_numbers = attached_numbers || '{$Y1}'::text[] where business_id = '$OTHER'" > /dev/null
DL=zmsp_dl_$ZSFX
( "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "set application_name = '${DL}_h'" -c "begin" \
    -c "select count(*) from public.business_phone_numbers where e164 in ('$Y1', '$Y2') for update" \
    -c "do \$\$ begin for i in 1..250 loop perform pg_stat_clear_snapshot();
          exit when (select count(*) from pg_stat_activity where application_name like '${DL}_r%' and wait_event_type = 'Lock') = 2; perform pg_sleep(0.02); end loop; end \$\$" \
    -c "commit" > /dev/null 2>&1 ) &
HOLDER=$!
sleep 0.3
rec() { PGAPPNAME=${DL}_r$1 "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "set role service_role" -c "select public.zella_messaging_profile_attached('$OWNER', '$2', array['$3'])::text" > "$HERE/.dl$1_$ZSFX.log" 2>&1; }
rec 1 "$BIZ" "$Y1" & R1=$!
rec 2 "$OTHER" "$Y2" & R2=$!
wait "$R1" "$R2" "$HOLDER"
d1=$(cat "$HERE/.dl1_$ZSFX.log"); d2=$(cat "$HERE/.dl2_$ZSFX.log"); rm -f "$HERE/.dl1_$ZSFX.log" "$HERE/.dl2_$ZSFX.log"
[[ "$d1" == *numbers_on_profile* && "$d2" == *numbers_on_profile* && "$d1$d2" != *deadlock* ]] \
  && [ "$(q "select count(*) from public.business_messaging_profiles where '$Y1' = any (attached_numbers) or '$Y2' = any (attached_numbers)")" = 2 ] \
  && [ "$(q "select bool_and(not ('$Y2' = any (attached_numbers))) from public.business_messaging_profiles where business_id = '$BIZ'")" = t ] \
  && ok "two records at once, each holding a number the other has now, both finish: no deadlock" || bad "records at once: $d1 | $d2"
if ! zown_now; then   # production now is never rolled back here
v=$("${P[@]}" -d "$DB" -f "$RB" 2>&1); [[ "$v" == *PROFILES_RECORDED* ]] && [ "$(q "select to_regclass('public.business_messaging_profiles') is not null")" = t ] && ok "the rollback refuses while a profile is recorded (DB-4)" || bad "rb refuse $v"
q "delete from public.business_messaging_profiles; delete from public.number_moves where e164 like '+1555017000%'; delete from public.business_phone_numbers where e164 like '+1555017000%'" > /dev/null
# CodeAnt on #823 (rollback:20): a claim that commits while the rollback runs is seen, never dropped with the table (the
# admin's handler would then make a Telnyx profile its finish can't record). Session A claims and holds its transaction
# until the rollback (B) is waiting on the table, then commits: the rollback refuses (PROFILES_RECORDED), table kept
RACE=zmsp_race_$ZSFX
( "${P[@]}" -d "$DB" -c "set client_min_messages = warning" -c "set application_name = '${RACE}_a'" -c "begin" -c "set local role service_role" \
    -c "select public.zella_messaging_profile_claim('$OWNER', '$BIZ')" -c "reset role" \
    -c "do \$\$ begin for i in 1..400 loop perform pg_stat_clear_snapshot();
          exit when exists (select 1 from pg_stat_activity where application_name = '${RACE}_b' and wait_event_type = 'Lock'); perform pg_sleep(0.02); end loop; end \$\$" \
    -c "commit" > /dev/null 2>&1 ) &
CLAIMER=$!
for _ in $(seq 1 200); do
  [ "$(q "select count(*) from pg_locks l join pg_stat_activity a on a.pid = l.pid where a.application_name = '${RACE}_a' and l.locktype = 'relation' and l.relation = to_regclass('public.business_messaging_profiles') and l.mode = 'RowExclusiveLock'")" = 1 ] && break; sleep 0.05
done
v=$(PGAPPNAME=${RACE}_b "${P[@]}" -d "$DB" -f "$RB" 2>&1); wait "$CLAIMER"
[[ "$v" == *PROFILES_RECORDED* ]] && [ "$(q "select count(*) from public.business_messaging_profiles where business_id = '$BIZ'")" = 1 ] \
  && ok "a claim that commits while the rollback waits is seen: refused (PROFILES_RECORDED), the table and the claim kept" || bad "claim during rollback: $v"
q "delete from public.business_messaging_profiles" > /dev/null
"${P[@]}" -d "$DB" -f "$RB" > /dev/null 2>&1 && "${P[@]}" -d "$DB" -f "$RB" > /dev/null 2>&1 \
  && [ "$(q "select to_regclass('public.business_messaging_profiles') is null and to_regprocedure('public.zella_messaging_profile_claim(uuid,uuid)') is null and to_regprocedure('public.zella_messaging_profile_attached(uuid,uuid,text[])') is null")" = t ] && ok "rolls back twice, exactly" || bad "rollback"
"${P[@]}" -d "$DB" -f "$FILE" > /dev/null 2>&1 && ok "applies again after the rollback" || bad "reapply"
"${P[@]}" -d "$DB" -f "$RB" > /dev/null 2>&1
q "create function public.zella_messaging_profile_get(p_actor uuid, p_business uuid) returns jsonb language sql as \$\$ select null::jsonb \$\$" > /dev/null
v=$("${P[@]}" -d "$DB" -f "$FILE" 2>&1); [[ "$v" == *VERSION_MISMATCH* ]] && [ "$(q "select to_regclass('public.business_messaging_profiles') is null")" = t ] && ok "a different function of the same name stops the file" || bad "mismatch $v"
fi

echo; [ $fails = 0 ] && echo "ALL PASSED" || echo "$fails FAILED"
zown_now || zown_again || fails=$((fails + 1))
ZCLAIM_STATUS=$((fails > 0)); exit $((fails > 0))
