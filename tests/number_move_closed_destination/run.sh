#!/usr/bin/env bash
# A number move whose receiving business was canceled or paused after approval is canceled when it is completed, and
# the number stays where it was (owner decision D-272, "Cancel move, alert admin"; CodeAnt nitpick on #607),
# sql/zella_number_move_closed_destination.sql. Checks: refuses repeatable read and another version of
# zella_number_move_complete (VERSION_MISMATCH), changing nothing; applies, twice, at its pinned md5; a move to a
# canceled business and one to a suspended business are canceled, the number untouched, audited on both businesses (the
# losing business's row never says why), one admin alert each, and answered (never raised); a second try is
# NOT_APPROVED; an ordinary move still completes paused at the new business with #607's move guard in place; a
# cancellation of the receiving business in flight is waited for (synchronized on pg_locks) and then seen; grants;
# the rollback puts sql/zella_number_moves.sql's version back exactly (4ab99e2a), runs twice, keeps every canceled move,
# audit row and alert, refuses drift; applies again.
# RED=1 runs the behavior checks on sql/zella_number_moves.sql's version without applying the file (they must fail).
# Isolated server only (tests/lib/aiphone_fixtures.sh); never production (QA-1). Made up data only (SEC-4).
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# run-unique database and template names, claimed for the whole run and dropped by tests/lib/name_claim.sh (#740)
ZSFX="$$_$RANDOM"; DB=${DB:-zr607_moveclosed_$ZSFX}
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zr607_moveclosed_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
zella_after_build() { zclaim_record; }
zclaim_check
# zella_number_move_closed_destination is applied (sql/MANIFEST): the copy is built just before it, its own file then applied here
export AIPHONE_UNTIL=${AIPHONE_UNTIL:-zella_number_move_closed_destination}
. "$REPO/tests/lib/aiphone_fixtures.sh" zella_number_moves zella_phone_routing_identity zella_released_number_moves zella_admin_number_assign
[ -n "$ZCLAIM_DB_OID" ] || { echo "FAIL the database's OID was not recorded; $DB is kept"; exit 1; }
F="$REPO/sql/zella_number_move_closed_destination.sql"; RB="$REPO/sql/rollback/zella_number_move_closed_destination_rollback.sql"
OLD=4ab99e2a8595d85c62a4e8b8200205d1; NEW=50ef298cb14b47b868dae03ac5e19052   # pinned in the file and its rollback
md() { q "select md5(pg_get_functiondef('public.zella_number_move_complete(uuid,uuid)'::regprocedure))"; }
prep() { srv "select public.zella_number_move_prepare('${U}3', '$1', '$2', 'Owner Pat agreed by email, ticket 1001', now() - interval '1 hour', 'Business changed hands') ->> 'id'"; }
ready() {   # $1 number, $2 receiving business: a move prepared, approved by the partner, its hold over; prints its id
  local m; m=$(prep "$1" "$2")
  srv "select public.zella_number_move_decide('${U}2', '$m', true, 'Consent checked')" > /dev/null
  q "update public.number_moves set hold_until = now() - interval '1 minute' where id = '$m'" > /dev/null; echo "$m"; }
done_() { srv "select public.zella_number_move_complete('${U}1', '$1')${2:-}"; }
E=ca000000-0000-0000-0000-0000000000e1; G=ca000000-0000-0000-0000-0000000000e2
NE=ca000000-0000-0000-0000-0000000001e1
q "insert into public.businesses (id, name, industry_id, onboarding_status, phone, timezone) values
     ('$E', 'Elm Test Salon', (select id from public.industries where slug = 'beauty-salon'), 'active', '+15125550105', 'America/Chicago'),
     ('$G', 'Gum Test Salon', (select id from public.industries where slug = 'beauty-salon'), 'active', '+15125550106', 'America/Chicago');
   insert into public.business_phone_numbers (id, business_id, e164, label, status, vapi_phone_number_id) values
     ('$NE', '$E', '+15125550205', 'Main', 'active', 'vapi-test-e')" > /dev/null || { bad "extra fixtures"; finish; exit 1; }

if [ "${RED:-}" != 1 ]; then
  [[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(md)" = $OLD ] \
    && ok "refuses to run at repeatable read, changing nothing" || bad "isolation"
  q "do \$\$ begin execute replace(pg_get_functiondef('public.zella_number_move_complete(uuid,uuid)'::regprocedure), 'begin', 'begin  '); end \$\$" > /dev/null
  D0=$(md); out=$("${P[@]}" -f "$F" 2>&1)
  [[ "$out" == *VERSION_MISMATCH* ]] && [ "$(md)" = "$D0" ] && ok "refuses another version of zella_number_move_complete (VERSION_MISMATCH), changing nothing" || bad "drift: $(grep -m1 ERROR <<< "$out")"
  "${P[@]}" -f "$RB" > /dev/null 2>&1; rbo=$?
  [ "$rbo" != 0 ] && [ "$(md)" = "$D0" ] && ok "the rollback refuses that version too (ROLLBACK_DRIFT)" || bad "rollback on drift"
  "${P[@]}" -f "$REPO/sql/zella_number_moves.sql" > /dev/null 2>&1 || q "do \$\$ begin execute replace(pg_get_functiondef('public.zella_number_move_complete(uuid,uuid)'::regprocedure), 'begin  ', 'begin'); end \$\$" > /dev/null
  [ "$(md)" = $OLD ] || { bad "could not put the old version back ($(md))"; finish; exit 1; }
  "${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md)" = "$NEW" ] && ok "applies; zella_number_move_complete is the pinned version ${NEW:0:8}" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR) md5 $(md)"; finish; exit 1; }
  "${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md)" = "$NEW" ] && ok "applies again (idempotent)" || bad "second apply"
fi

# a move to a business canceled during the hold: canceled, the number stays, audited, one alert, answered
M1=$(ready "$NA" "$B")
q "update public.businesses set cancelled_at = now() where id = '$B'" > /dev/null
r=$(done_ "$M1" " ->> 'status'")
[ "$r" = cancelled ] && ok "completing a move to a business canceled after approval answers cancelled (not an error)" || bad "canceled destination answered: $r"
[ "$(q "select business_id || '/' || status from public.business_phone_numbers where id = '$NA'")" = "$A/active" ] \
  && ok "the number stays with its business, still active" || bad "number moved: $(q "select business_id || '/' || status from public.business_phone_numbers where id = '$NA'")"
[ "$(q "select status || '/' || (hold_until is null) || '/' || (completed_at is null) || '/' || (decision_reason like 'Canceled when completed%') from public.number_moves where id = '$M1'")" = "cancelled/true/true/true" ] \
  && ok "the move is canceled (no hold, not completed, the reason recorded)" || bad "move row: $(q "select status, hold_until, decision_reason from public.number_moves where id = '$M1'")"
[ "$(q "select count(*) || '/' || count(distinct business_id) from public.audit_logs where action = 'telephony.number_move_cancelled' and entity_id = '$M1'")" = "2/2" ] \
  && ok "audited telephony.number_move_cancelled on both businesses" || bad "audit: $(q "select count(*) from public.audit_logs where entity_id = '$M1' and action = 'telephony.number_move_cancelled'")"
[ "$(q "select (new_data::text !~* 'paused|cancel(l)?ed b|closed|$B') from public.audit_logs where action = 'telephony.number_move_cancelled' and entity_id = '$M1' and business_id = '$A'")" = t ] \
  && ok "the losing business's audit row never says why or names the other business (TEN-8)" || bad "losing business's audit row leaks"
[ "$(q "select count(*) || '/' || min(business_id::text) || '/' || min(severity) from public.platform_alerts where kind = 'number_move_destination_closed' and meta ->> 'move' = '$M1'")" = "1/$B/warning" ] \
  && ok "one admin alert (number_move_destination_closed) on the receiving business" || bad "alert: $(q "select count(*) from public.platform_alerts where kind = 'number_move_destination_closed'")"
[ "$(done_ "$M1")" = NOT_APPROVED ] && [ "$(q "select count(*) from public.platform_alerts where kind = 'number_move_destination_closed'")" = 1 ] \
  && ok "a second try is NOT_APPROVED, and raises no second alert" || bad "second try"

# a move to a business suspended during the hold: the same
M2=$(ready "$NE" "$C")
q "update public.businesses set suspended_at = now(), suspension_reason = 'Payment overdue' where id = '$C'" > /dev/null
[ "$(done_ "$M2" " ->> 'cancelled_because'")" = DESTINATION_CLOSED ] && [ "$(q "select business_id || '/' || status from public.business_phone_numbers where id = '$NE'")" = "$E/active" ] \
  && [ "$(q "select status from public.number_moves where id = '$M2'")" = cancelled ] \
  && [ "$(q "select count(*) from public.platform_alerts where kind = 'number_move_destination_closed' and business_id = '$C'")" = 1 ] \
  && ok "a move to a business suspended after approval is canceled the same way (DESTINATION_CLOSED), the number stays, one alert" || bad "suspended destination: $(q "select status from public.number_moves where id = '$M2'")"

# an ordinary move still completes, paused at the new business, through #607's move guard
M3=$(ready "$NS" "$A")
[ "$(done_ "$M3" " ->> 'number_status'")" = paused ] && [ "$(q "select business_id || '/' || status from public.business_phone_numbers where id = '$NS'")" = "$A/paused" ] \
  && [ "$(q "select status from public.number_moves where id = '$M3'")" = completed ] \
  && ok "a move to a business that is open still completes, the number paused at the new business (#607's guard in place)" || bad "ordinary move: $(done_ "$M3")"

# a cancellation of the receiving business in flight: completion waits for it (synchronized on pg_locks), then sees it
M4=$(ready "$NE" "$G")
APP="zr607_cancel_$ZSFX"; DIR=$(mktemp -d); mkfifo "$DIR/in" "$DIR/out"
PGAPPNAME=$APP "${P[@]}" < "$DIR/in" > "$DIR/out" 2> "$DIR/err" & HP=$!
exec {HIN}> "$DIR/in"; exec {HOUT}< "$DIR/out"
printf '%s\n' "begin; update public.businesses set cancelled_at = now() where id = '$G'; select 'held';" >&"$HIN"
got=""; read -r -t 30 got <&"$HOUT" || true
srv "select public.zella_number_move_complete('${U}1', '$M4') ->> 'status'" > "$DIR/res" & CP=$!
q "do \$\$ declare t timestamptz := clock_timestamp() + interval '10 seconds'; begin loop perform pg_stat_clear_snapshot();
     exit when exists (select 1 from pg_stat_activity where datname = current_database() and wait_event_type = 'Lock' and query like '%zella_number_move_complete%');
     if clock_timestamp() > t then raise exception 'RACE_TIMEOUT'; end if; end loop; end \$\$" > /dev/null 2>&1; waited=$?
printf '%s\n' "commit;" >&"$HIN"; exec {HIN}>&-; wait "$HP" 2> /dev/null; exec {HOUT}<&-
wait "$CP"; res=$(cat "$DIR/res"); rm -rf "$DIR"
[ "$got" = held ] && [ "$waited" = 0 ] && [ "$res" = cancelled ] && [ "$(q "select business_id from public.business_phone_numbers where id = '$NE'")" = "$E" ] \
  && ok "a cancellation in flight is waited for (seen waiting on its lock) and then seen: the move is canceled, the number stays" \
  || bad "race: held=$got waited=$waited answer=$res number=$(q "select business_id from public.business_phone_numbers where id = '$NE'")"

[ "$(q "select has_function_privilege('authenticated', 'public.zella_number_move_complete(uuid,uuid)', 'execute')::text || '/' || has_function_privilege('anon', 'public.zella_number_move_complete(uuid,uuid)', 'execute')::text || '/' || has_function_privilege('service_role', 'public.zella_number_move_complete(uuid,uuid)', 'execute')::text")" = false/false/true ] \
  && ok "server only: signed in and signed out callers can't run it" || bad "grants"

if [ "${RED:-}" != 1 ]; then
  K0=$(q "select count(*) from public.number_moves where status = 'cancelled'")/$(q "select count(*) from public.audit_logs where action = 'telephony.number_move_cancelled'")/$(q "select count(*) from public.platform_alerts where kind = 'number_move_destination_closed'")
  "${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(md)" = $OLD ] && ok "rolls back: sql/zella_number_moves.sql's version exactly (${OLD:0:8})" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR) md5 $(md)"
  "${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(md)" = $OLD ] && ok "the rollback runs twice" || bad "second rollback"
  K1=$(q "select count(*) from public.number_moves where status = 'cancelled'")/$(q "select count(*) from public.audit_logs where action = 'telephony.number_move_cancelled'")/$(q "select count(*) from public.platform_alerts where kind = 'number_move_destination_closed'")
  [ "$K0" = "$K1" ] && [ "$K0" = 3/6/3 ] && ok "the rollback keeps every canceled move, audit row and alert ($K1)" || bad "rollback kept $K0 -> $K1"
  "${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md)" = "$NEW" ] && ok "applies again after the rollback" || bad "re-apply"
  "${P[@]}" -f "$RB" > /dev/null 2>&1 && "${P[@]}" -f "$REPO/sql/rollback/zella_admin_number_assign_rollback.sql" > /dev/null 2>&1 \
    && "${P[@]}" -f "$REPO/sql/rollback/zella_number_moves_rollback.sql" > /dev/null 2>&1 \
    && [ "$(q "select count(*) from pg_proc where proname like 'zella_number_move%'")" = 0 ] \
    && ok "rolled back first, then #607's and the number moves' rollbacks run (newest first)" || bad "rollback chain"
fi
finish
