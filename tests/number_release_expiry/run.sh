#!/usr/bin/env bash
# Release requests expire on their own while number ordering is off (owner decisions of 3 Dec 2026 and D-114, 5 Dec 2026;
# #169 rebuild R3, docs/admin/PR169_REBUILD_PLAN.md), sql/zella_number_release_expiry.sql. A release request that no one
# decided holds its number (zella_number_assign_guard refuses NUMBER_RELEASE_OPEN), and while ordering is off nobody can
# approve it. zella_number_release_expire_due(limit) closes release requests still waiting 7 days after they were made,
# only while number_orders_enabled isn't true, as cancelled with a fixed reason and one telephony.number_order_expired
# audit row each, on the order's own business. While ordering is on, a person decides; nothing expires (D-114).
# Checks: before (the hold never ends); refuses repeatable read; applies, twice (one job); the job is created switched
# off and a re-run keeps the owner's switch; server only (an owner's session, a business's owner, signed out); nothing
# expires while ordering is on; a missing switch counts as off; only old waiting releases expire (not purchases, newer
# ones or decided ones); batch limit, oldest first; never twice; audit on its own business only; the number is free
# again; rollback twice keeps every row; works without pg_cron; drift refused both ways.
# Isolated server only (tests/lib/aiphone_fixtures.sh); never production (QA-1). No provider is called. Made up data only.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; DB=${DB:-zr169_releaseexpiry}
. "$REPO/tests/lib/aiphone_fixtures.sh" zella_number_order_approvers zella_number_order_requests_off
F="$REPO/sql/zella_number_release_expiry.sql"; RB="$REPO/sql/rollback/zella_number_release_expiry_rollback.sql"
FN='zella_number_release_expire_due(integer)'
fn() { q "select count(*) from pg_proc where oid = to_regprocedure('public.$FN')"; }
md() { q "select md5(pg_get_functiondef('public.$FN'::regprocedure))"; }
job() { q "select coalesce((select active::text || '|' || schedule || '|' || command from cron.job where jobname = 'zella_number_release_expiry'), 'none')"; }
MEM=${U}8
q "insert into auth.users (id, email, invited_at) values ('$MEM', 'member@aiphone.test', now());
   insert into public.business_members (business_id, user_id, role, status) values ('$A', '$MEM', 'owner', 'active')" > /dev/null
switch() { q "update public.platform_settings set value = '$1' where key = 'number_orders_enabled'" > /dev/null; }
key() { cat /proc/sys/kernel/random/uuid; }
order() { # kind e164 business-or-null age-days -> id
  local id; id=$(srv "select public.zella_number_order_request('${U}3', '$1', '$2', $3, null, 'Owner asked by email', '$(key)') ->> 'id'")
  q "update public.number_orders set created_at = now() - interval '$4 days', updated_at = now() - interval '$4 days' where id = '$id'" > /dev/null
  echo "$id"; }
st() { q "select status from public.number_orders where id = '$1'"; }
session() { "${P[@]}" -c "set role $1" -c "$2" 2>&1 | head -1; }
switch false
R_OLD=$(order release +15125550701 null 8)          # waiting 8 days: expires
R_OLD_B=$(order release +15125550702 "'$B'" 10)     # for business B, 10 days: expires first (on B's activity)
R_NEW=$(order release +15125550703 null 6)          # 6 days: stays
P_OLD=$(order purchase +15125550704 "'$A'" 9)       # a purchase: never expires here
R_DEC=$(order release +15125550705 null 9)          # decided: stays approved
srv "select public.zella_number_order_decide('${U}1', '$R_DEC', true, 'Approved for the test')" > /dev/null

[ "$(fn)" = 0 ] && [ "$(srv "insert into public.business_phone_numbers (business_id, e164, status) values ('$A', '+15125550701', 'active')")" = NUMBER_RELEASE_OPEN ] \
  && ok "before: the held number can't be assigned, and nothing ends the hold" || bad "before"
[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(fn)" = 0 ] \
  && ok "refuses to run at repeatable read, changing nothing" || bad "isolation"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fn)" = 1 ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
M1=$(md)
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md)" = "$M1" ] && [ "$(q "select count(*) from cron.job where jobname = 'zella_number_release_expiry'")" = 1 ] \
  && ok "applies again (idempotent, one job)" || bad "second apply"
[[ "$(job)" == "false|41 * * * *|select public.zella_number_release_expire_due(100)" ]] && ok "the job exists hourly, switched off (the owner switches it on)" || bad "job: $(job)"

[[ "$(session authenticated "select public.zella_number_release_expire_due(10)")" == *"permission denied"* ]] && ok "a signed in session can't run it (server only, SEC-7)" || bad "authenticated"
[[ "$(session anon "select public.zella_number_release_expire_due(10)")" == *"permission denied"* ]] && ok "signed out callers can't run it" || bad "anon"

switch true
[ "$(srv "select public.zella_number_release_expire_due(100)")" = 0 ] && [ "$(st "$R_OLD")" = requested ] && ok "while ordering is on, nothing expires: a person decides (D-114)" || bad "expired while on"
switch false
[ "$(srv "select public.zella_number_release_expire_due(0)")" = 0 ] && [ "$(srv "select public.zella_number_release_expire_due(null)")" = 0 ] && ok "a limit under 1 does nothing" || bad "zero limit"
[ "$(srv "select public.zella_number_release_expire_due(1)")" = 1 ] && [ "$(st "$R_OLD_B")" = cancelled ] && [ "$(st "$R_OLD")" = requested ] \
  && ok "while ordering is off, one batch closes at most its limit, oldest first" || bad "batch limit: $(st "$R_OLD_B") $(st "$R_OLD")"
q "delete from public.platform_settings where key = 'number_orders_enabled'" > /dev/null
[ "$(srv "select public.zella_number_release_expire_due(100)")" = 1 ] && [ "$(st "$R_OLD")" = cancelled ] && ok "a missing switch counts as off: the next batch closes the rest" || bad "second batch"
q "insert into public.platform_settings (key, value) values ('number_orders_enabled', 'false')" > /dev/null
[ "$(st "$R_NEW")/$(st "$P_OLD")/$(st "$R_DEC")" = "requested/requested/approved" ] && ok "newer releases, purchases and decided orders are untouched" || bad "others"
[ "$(srv "select public.zella_number_release_expire_due(100)")" = 0 ] && ok "a second run finds nothing (never twice)" || bad "rerun"
[ "$(q "select decision_reason || '|' || (decided_by is null)::text from public.number_orders where id = '$R_OLD'")" = "Expired: not decided within 7 days while number ordering was off.|true" ] \
  && ok "the order says why, and no person decided it" || bad "reason"
[ "$(q "select count(*) from public.audit_logs where action = 'telephony.number_order_expired' and user_id is null
       and old_data ->> 'status' = 'requested' and new_data ->> 'status' = 'cancelled' and (new_data ->> 'after_days')::int = 7")" = 2 ] \
  && ok "each expiry is audited once" || bad "audit"
[ "$(q "select count(*) from public.audit_logs where action = 'telephony.number_order_expired' and entity_id = '$R_OLD_B' and business_id = '$B'")" = 1 ] \
  && [ "$(q "select count(*) from public.audit_logs where action = 'telephony.number_order_expired' and business_id = '$A'")" = 0 ] \
  && ok "an expiry shows only on its own business's activity (TEN-1)" || bad "audit business"
[ "$(srv "insert into public.business_phone_numbers (business_id, e164, status) values ('$A', '+15125550701', 'active') returning e164")" = +15125550701 ] \
  && ok "the freed number can be assigned again" || bad "still held"

q "update cron.job set active = true where jobname = 'zella_number_release_expiry'" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && [[ "$(job)" == true\|* ]] && ok "a re-run never switches the owner's job off" || bad "re-run reset the job"
ROWS=$(q "select count(*) from public.number_orders"); AUD=$(q "select count(*) from public.audit_logs where action = 'telephony.number_order_expired'")
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fn)" = 0 ] && [ "$(job)" = none ] && ok "rollback removes the function and the job" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fn)" = 0 ] && ok "rollback runs twice" || bad "second rollback"
[ "$(q "select count(*) from public.number_orders")" = "$ROWS" ] && [ "$(q "select count(*) from public.audit_logs where action = 'telephony.number_order_expired'")" = "$AUD" ] \
  && ok "rollback keeps every order and audit row" || bad "rollback rows"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md)" = "$M1" ] && ok "applies again after the rollback" || bad "re-apply"
"${P[@]}" -f "$RB" > /dev/null 2>&1
nocron_cycle "$F" "$RB" && [ "$(fn)" = 0 ] && ok "applies and rolls back on a database without pg_cron (no job)" || bad "without pg_cron"
"${P[@]}" -f "$F" > /dev/null 2>&1
q "do \$\$ begin execute replace(pg_get_functiondef('public.$FN'::regprocedure), 'begin', 'begin  '); end \$\$" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "a changed function stops the migration" || bad "migration drift"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(fn)" = 1 ] && ok "a changed function stops the rollback, changing nothing" || bad "rollback drift"
finish
