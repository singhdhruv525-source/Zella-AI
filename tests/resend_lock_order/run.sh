#!/usr/bin/env bash
# Send again and Invite on one business can't deadlock (sql/zella_resend_lock_order.sql; owner approved 5 Dec 2026).
# zella_invite_staff counts the business's invitation limits hour first, then day; zella_staff_invite_resend (D-199)
# counted day first, then hour. Each count locks its rate_limits row until the transaction ends, so an Invite and a
# Send again at the same moment could each hold one row and wait for the other: a deadlock, and one of them refused.
# Checks: the race, run in the order zella_invite_staff counts (hour, then day) against the server step, deadlocks before
# the file (the bug) and finishes both after it; read committed only; applies, twice; exact rollback, twice; drift
# refused by the file and the rollback; behavior unchanged (limits, switch, re-dating). Isolated server only (QA-1).
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; DB=${DB:-zr8_resendlock}
. "$REPO/tests/lib/aiphone_fixtures.sh" zella_invite_email_gate
F="$REPO/sql/zella_resend_lock_order.sql"; RB="$REPO/sql/rollback/zella_resend_lock_order_rollback.sql"
K=auth_invite_emails_live; SIG="'public.zella_staff_invite_resend(uuid,uuid,jsonb)'::regprocedure"
md5f() { q "select md5(pg_get_functiondef($SIG))"; }
MAIN=$(md5f)
[ "$MAIN" = 315b080ec6b9ba43e0ddb1c5b4ebfc0b ] && ok "before: the server step is main's version" || bad "main version $MAIN"
q "insert into auth.users (id, email) values ('${U}8', 'owner.a@example.com');
   insert into public.business_members (business_id, user_id, role, status) values ('$A', '${U}8', 'owner', 'active')" > /dev/null
ID=$(srv "select public.zella_live_switch_request_on('${U}1', '$K', null, 'Send invitation emails')")
srv "select public.zella_live_switch_decide('${U}2', '$ID', true, 'ON', 'Partner agrees')" > /dev/null
inv() { q "insert into public.business_invitations (business_id, email, owner_name, role, status, invited_at, expires_at, invited_by)
         values ('$A', '$1', 'Test', 'staff', 'failed', now() - interval '1 day', now() + interval '1 day', '${U}8') returning id" | head -1; }
# the race, synchronized on the locks themselves (CodeAnt on #722), never on timing: session 1 counts as
# zella_invite_staff does (hour, then day); it takes the hour row, then waits until session 2 is blocked on a lock, and
# only then takes the day row. Session 2 (the server step) starts only once session 1 holds the hour row (it is waiting
# in its loop). Before the fix session 2 holds the day row and waits for the hour row: a deadlock. Prints each outcome.
appwait() {   # $1 application name, $2 wait event type or name; up to 10 seconds
  local n=0; until [ "$(q "select count(*) from pg_stat_activity where application_name = '$1' and (wait_event_type = '$2' or wait_event = '$2')")" = 1 ]; do
    n=$((n + 1)); [ $n -gt 200 ] && { echo "TIMEOUT waiting for $1 $2"; return 1; }; sleep 0.05; done; }
race() {
  local I; I=$(inv "race$1@example.com")
  q "delete from public.rate_limits where key like 'invite:business:$A:%'" > /dev/null
  ( PGAPPNAME=zr_race_s1 "${P[@]}" -c "begin" -c "select public.zella_rate_limit('invite:business:$A:h', 20, 3600)" \
      -c "do \$\$ declare n integer := 0; begin
            while not exists (select 1 from pg_stat_activity where application_name = 'zr_race_s2' and wait_event_type = 'Lock') and n < 200 loop
              perform pg_sleep(0.05); n := n + 1; end loop; end \$\$" \
      -c "select public.zella_rate_limit('invite:business:$A:d', 60, 86400)" -c "commit" > "$ZLOG1" 2>&1; echo "s1 $?" >> "$ZLOG1" ) &
  local S1=$!
  appwait zr_race_s1 PgSleep || { wait "$S1"; return; }   # session 1 holds the hour row and waits in its loop
  PGAPPNAME=zr_race_s2 "${P[@]}" -c "set role service_role" -c "select public.zella_staff_invite_resend('$I', '${U}8', '[]')" > "$ZLOG2" 2>&1; echo "s2 $?" >> "$ZLOG2"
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
[[ "$(q "select array_to_string(proacl, ',') from pg_proc where oid = $SIG")" != *authenticated* ]] && ok "still server only (grants kept)" || bad "grants"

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

"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(md5f)" = "$MAIN" ] && [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_resend_lock_order'")" = 0 ] \
  && ok "rollback puts main's version back exactly" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(md5f)" = "$MAIN" ] && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md5f)" = "$NEW" ] && ok "applies again after the rollback" || bad "re-apply"
q "do \$\$ begin execute replace(pg_get_functiondef($SIG), 'declare i', 'declare  i'); end \$\$" > /dev/null
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && ok "a changed function stops the rollback" || bad "rollback drift"
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "a changed function stops the file" || bad "file drift"
rm -f "$ZLOG1" "$ZLOG2"
finish
