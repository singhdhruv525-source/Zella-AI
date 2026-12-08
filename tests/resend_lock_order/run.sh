#!/usr/bin/env bash
# Send again and Invite on one business can't deadlock (sql/zella_resend_lock_order.sql; owner approved 5 Dec 2026).
# zella_invite_staff counts the business's invitation limits hour first, then day; zella_staff_invite_resend (D-199)
# counted day first, then hour. Each count locks its rate_limits row until the transaction ends, so an Invite and a
# Send again at the same moment could each hold one row and wait for the other: a deadlock, and one of them refused.
# Checks: the race, run in the order zella_invite_staff counts (hour, then day) against the server step, deadlocks before
# the file (the bug) and finishes both after it; read committed only; applies, twice; exact rollback, twice; drift
# refused by the file and the rollback; behavior unchanged (limits, switch, re-dating). Isolated server only (QA-1).
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; DB=${DB:-zr8_resendlock_$$_$RANDOM}
# Test databases (handoff rule 8, tenant review on #722): a run-unique name by default; a database that already exists
# is refused, never rebuilt; on exit this run drops only the database it made, checked by its OID.
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
PQ=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d postgres)
dboid() { "${PQ[@]}" -c "select oid from pg_database where datname = '$1'"; }
[[ "$DB" =~ ^[a-z0-9_]+$ ]] || { echo "REFUSED: database name $DB (lower case letters, digits and _ only)"; exit 1; }
# The name is claimed before it is checked, and held for the whole run (CodeAnt on #687, the same gap here): a session
# advisory lock on it, in one psql session kept open beside this run. A second run with the same name refuses at once,
# so two runs can never both pass the "doesn't exist" check below and then rebuild, and so drop, each other's database.
# The session, and with it the lock, ends when this run does.
coproc ZLK { exec "${PQ[@]}" 2> /dev/null; }
ZLK_PID=$ZLK_PID
echo "select pg_try_advisory_lock(hashtextextended('zella_test_db:' || '$DB', 0));" >&"${ZLK[1]}"
ZGOT=""; read -r -t 10 ZGOT <&"${ZLK[0]}"
[ "$ZGOT" = t ] || { echo "REFUSED: another run is using the name $DB (set DB to a new name)"; exit 1; }
[ -z "$(dboid "$DB")" ] || { echo "REFUSED: database $DB already exists; this run uses only a database it makes (set DB to a new name)"; exit 1; }
OWN_OID=""; ZLOG1=""; ZLOG2=""
cleanup() {   # drops this run's database only: the one that did not exist before it, with the OID it got when made
  local o; rm -f "$ZLOG1" "$ZLOG2"
  o=$(dboid "$DB") || { echo "cleanup: $DB could not be checked; it is kept" >&2; return 0; }
  [ -n "$o" ] || return 0
  [ -n "$OWN_OID" ] || { echo "cleanup: $DB has no recorded OID from this run; it is kept" >&2; return 0; }
  if [ "$o" = "$OWN_OID" ]; then "${PQ[@]}" -c "drop database \"$DB\" with (force)" > /dev/null || echo "cleanup: could not drop $DB" >&2
  else echo "cleanup: $DB is not the database this run made (OID $o, made $OWN_OID); it is kept" >&2; fi
}
trap 'cleanup; kill "$ZLK_PID" 2> /dev/null' EXIT
zella_after_build() { OWN_OID=$(dboid "$DB"); }   # called by the fixtures right after build_live made the database
. "$REPO/tests/lib/aiphone_fixtures.sh" zella_invite_email_gate
[ -n "$OWN_OID" ] || { echo "FAIL the database's OID was not recorded"; exit 1; }
F="$REPO/sql/zella_resend_lock_order.sql"; RB="$REPO/sql/rollback/zella_resend_lock_order_rollback.sql"
K=auth_invite_emails_live; SIG="'public.zella_staff_invite_resend(uuid,uuid,jsonb)'::regprocedure"
md5f() { q "select md5(pg_get_functiondef($SIG))"; }
MAIN=$(md5f)
ACL="select array_to_string(proacl, ',') from pg_proc where oid = $SIG"
MAIN_ACL=$(q "$ACL")
[ "$MAIN_ACL" = "postgres=X/postgres,service_role=X/postgres" ] && ok "before: the server step is granted to service_role only ($MAIN_ACL)" || bad "main grants $MAIN_ACL"
[ "$MAIN" = 315b080ec6b9ba43e0ddb1c5b4ebfc0b ] && ok "before: the server step is main's version" || bad "main version $MAIN"
q "insert into auth.users (id, email) values ('${U}8', 'owner.a@example.com');
   insert into public.business_members (business_id, user_id, role, status) values ('$A', '${U}8', 'owner', 'active')" > /dev/null
ID=$(srv "select public.zella_live_switch_request_on('${U}1', '$K', null, 'Send invitation emails')")
srv "select public.zella_live_switch_decide('${U}2', '$ID', true, 'ON', 'Partner agrees')" > /dev/null
inv() { q "insert into public.business_invitations (business_id, email, owner_name, role, status, invited_at, expires_at, invited_by)
         values ('$A', '$1', 'Test', 'staff', 'failed', now() - interval '1 day', now() + interval '1 day', '${U}8') returning id" | head -1; }
# the race, synchronized on the locks themselves (CodeAnt on #722), never on timing: session 1 counts as
# zella_invite_staff does (hour, then day); it takes the hour row, then waits until session 2 is blocked on a lock (a
# lock of session 2 not granted in pg_locks; the activity snapshot is cleared before every look, since a transaction
# otherwise keeps the view it read first, backend review of #722), and only then takes the day row. If session 2 never
# waits within 10 seconds, session 1 stops with RACE_TIMEOUT and the check fails; it never goes on by timing. Session 2 (the server step) starts only once session 1 holds the hour row (it is waiting
# in its loop). Before the fix session 2 holds the day row and waits for the hour row: a deadlock. Prints each outcome.
# run-unique application names, and every look limited to this run's database: two runs at once never see each other's
# sessions (backend review of #722: pg_locks and pg_stat_activity cover the whole server)
S1APP="zr_race_s1_$$_$RANDOM"; S2APP="zr_race_s2_$$_$RANDOM"
appwait() {   # $1 application name, $2 wait event type or name; up to 10 seconds
  local n=0; until [ "$(q "select count(*) from pg_stat_activity where datname = current_database() and application_name = '$1' and (wait_event_type = '$2' or wait_event = '$2')")" = 1 ]; do
    n=$((n + 1)); [ $n -gt 200 ] && { echo "TIMEOUT waiting for $1 $2"; return 1; }; sleep 0.05; done; }
race() {
  local I; I=$(inv "race$1@example.com")
  q "delete from public.rate_limits where key like 'invite:business:$A:%'" > /dev/null
  ( PGAPPNAME=$S1APP "${P[@]}" -c "begin" -c "select public.zella_rate_limit('invite:business:$A:h', 20, 3600)" \
      -c "do \$\$ declare n integer := 0; begin
            loop
              perform pg_stat_clear_snapshot();   -- else this transaction keeps its first view of pg_stat_activity
              exit when exists (select 1 from pg_locks l join pg_stat_activity a on a.pid = l.pid
                                 where a.datname = current_database() and a.application_name = '$S2APP' and not l.granted);
              n := n + 1; if n > 200 then raise exception 'RACE_TIMEOUT: session 2 never waited on a lock'; end if;
              perform pg_sleep(0.05); end loop; end \$\$" \
      -c "select public.zella_rate_limit('invite:business:$A:d', 60, 86400)" -c "commit" > "$ZLOG1" 2>&1; echo "s1 $?" >> "$ZLOG1" ) &
  local S1=$!
  appwait $S1APP PgSleep || { wait "$S1"; return; }   # session 1 holds the hour row and waits in its loop
  PGAPPNAME=$S2APP "${P[@]}" -c "set role service_role" -c "select public.zella_staff_invite_resend('$I', '${U}8', '[]')" > "$ZLOG2" 2>&1; echo "s2 $?" >> "$ZLOG2"
  wait "$S1"
  cat "$ZLOG1" "$ZLOG2"
}
ZLOG1=$(mktemp); ZLOG2=$(mktemp)
OUT=$(race 1)
[[ "$OUT" == *"deadlock detected"* ]] && ok "before the file: Invite and Send again at the same moment deadlock (the bug)" || bad "before: no deadlock seen: $OUT"

[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(md5f)" = "$MAIN" ] \
  && ok "refuses to run at repeatable read, changing nothing" || bad "isolation"
"${P[@]}" -f "$F" > /dev/null 2>&1 && NEW=$(md5f) && [ "$NEW" != "$MAIN" ] && ok "applies" || bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md5f)" = "$NEW" ] && ok "applies again with no change" || bad "second apply"
[ "$(q "$ACL")" = "$MAIN_ACL" ] && ok "grants exactly as before: service_role only, no anon, public or authenticated" || bad "grants: $(q "$ACL")"

# TEN-7: an owner of business A can't send again an invitation of business B; B's invitation and B's counters stay as they were
q "insert into auth.users (id, email) values ('${U}9', 'owner.b@example.com');
   insert into public.business_members (business_id, user_id, role, status) values ('$B', '${U}9', 'owner', 'active')" > /dev/null
IB=$(q "insert into public.business_invitations (business_id, email, owner_name, role, status, invited_at, expires_at, invited_by)
        values ('$B', 'staff.b@example.com', 'Test', 'staff', 'failed', now() - interval '1 day', now() + interval '1 day', '${U}9') returning id" | head -1)
ROWB="select row_to_json(x)::text from public.business_invitations x where id = '$IB'"
BEFORE_B=$(q "$ROWB"); q "delete from public.rate_limits where key like 'invite:business:$B:%'" > /dev/null
OUT=$(srv "select public.zella_staff_invite_resend('$IB', '${U}8', '[]')")
[[ "$OUT" == *NOT_ALLOWED* ]] && [ "$(q "$ROWB")" = "$BEFORE_B" ] \
  && [ "$(q "select count(*) from public.rate_limits where key like 'invite:business:$B:%'")" = 0 ] \
  && ok "an owner of A sending again B's invitation: NOT_ALLOWED, B's invitation unchanged, no counter for B" || bad "cross business: $OUT"

OUT=$(race 2)
[[ "$OUT" != *"deadlock"* ]] && [[ "$OUT" == *"s1 0"* ]] && [[ "$OUT" == *"s2 0"* ]] && [[ "$OUT" == *" ok"* || "$OUT" == *"ok"* ]] \
  && ok "after the file: Invite and Send again at the same moment both finish (same order, no deadlock)" || bad "after: $OUT"

# behavior unchanged: the hour limit still refuses (and counts nothing), the switch still holds it
I=$(inv "limit@example.com")
q "delete from public.rate_limits where key like 'invite:business:$A:%'; insert into public.rate_limits (key, window_start, hits)
   values ('invite:business:$A:h', to_timestamp(floor(extract(epoch from now()) / 3600) * 3600), 20)" > /dev/null
[ "$(srv "select public.zella_staff_invite_resend('$I', '${U}8', '[]')")" = TOO_MANY_INVITES ] \
  && [ "$(q "select count(*) from public.rate_limits where key = 'invite:business:$A:d'")" = 0 ] \
  && ok "the hour limit still refuses, counting nothing" || bad "hour limit"
q "delete from public.rate_limits where key like 'invite:business:$A:%'" > /dev/null
srv "select public.zella_live_switch_off('${U}1', '$K', null, 'OFF', 'Stop invitation emails')" > /dev/null
[ "$(srv "select public.zella_staff_invite_resend('$I', '${U}8', '[]')")" = INVITE_EMAILS_OFF ] && ok "the switch still holds it" || bad "switch"

# a tampered archive row is refused (tenant review on #722): a changed definition, or a changed definition_md5
AW="where migration = 'zella_resend_lock_order' and signature = 'public.zella_staff_invite_resend(uuid,uuid,jsonb)'"
q "update public.zella_function_archive set definition = replace(definition, 'declare i', 'declare  i') $AW" > /dev/null
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(md5f)" = "$NEW" ] && ok "rollback refuses an archived definition that doesn't match its md5" || bad "tampered definition"
q "update public.zella_function_archive set definition = replace(definition, 'declare  i', 'declare i') $AW" > /dev/null
q "update public.zella_function_archive set definition = replace(definition, 'declare i', 'declare  i'), definition_md5 = md5(replace(definition, 'declare i', 'declare  i')) $AW" > /dev/null
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(md5f)" = "$NEW" ] && ok "rollback refuses an archived definition that isn't main's version, even with a matching md5" || bad "tampered archive md5"
q "update public.zella_function_archive set definition = replace(definition, 'declare  i', 'declare i'), definition_md5 = md5(replace(definition, 'declare  i', 'declare i')) $AW" > /dev/null
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(md5f)" = "$MAIN" ] && [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_resend_lock_order'")" = 0 ] \
  && ok "rollback puts main's version back exactly" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(md5f)" = "$MAIN" ] && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md5f)" = "$NEW" ] && ok "applies again after the rollback" || bad "re-apply"
q "do \$\$ begin execute replace(pg_get_functiondef($SIG), 'declare i', 'declare  i'); end \$\$" > /dev/null
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && ok "a changed function stops the rollback" || bad "rollback drift"
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "a changed function stops the file" || bad "file drift"
finish
