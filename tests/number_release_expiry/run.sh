#!/usr/bin/env bash
# Release requests expire on their own while number ordering is off (owner decision, 3 Dec 2026; PR #169 review),
# sql/zella_number_release_expiry.sql. A release request that no one decided holds its number: zella_number_assign_guard
# refuses any assignment of a number with an open release. zella_number_release_expire_due(limit) closes release
# requests still waiting 7 days after they were made, only while number_orders_enabled is off, as cancelled with a
# fixed reason and one telephony.number_order_expired audit row each (ARC-5: a database job, created switched off).
# Checks: before (the hold never ends); applies, twice; only old waiting releases expire (not purchases, not newer
# ones, not decided ones); nothing expires while ordering is on; the number can then be assigned; batch limit; server
# only (signed in people, members of a business and signed out callers can't run it); the job exists, switched off, and
# a re-run keeps the owner's switch; rollback twice keeps every row; drift refused.
# Isolated server only (tests/lib/build_live.sh); never production (QA-1). No provider is called. Fake data (SEC-4).
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-${ZT_DB:-zella_release_expiry}}
"$REPO/tests/lib/build_live.sh" "$DB" || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
q() { "${P[@]}" -c "$1"; }
srv() { "${P[@]}" -c "set role service_role" -c "$1" 2>&1 | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep . | head -1; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_number_release_expiry.sql"; RB="$REPO/sql/rollback/zella_number_release_expiry_rollback.sql"
U=ce000000-0000-0000-0000-00000000000
. "$REPO/tests/lib/admin_as.sh"
FN='zella_number_release_expire_due(integer)'
fn() { q "select count(*) from pg_proc where oid in (to_regprocedure('public.$FN'), to_regprocedure('public.zella_number_orders_report_connection(boolean)'))"; }
job() { q "select coalesce((select active::text || '|' || schedule || '|' || command from cron.job where jobname = 'zella_number_release_expiry'), 'none')"; }
# people: 1 operations (telephony.manage), 2 a Zella Voice owner, 3 business A's owner (a member, no platform role)
OPS=${U}1; OWN=${U}2; MEM=${U}3
BA=ce000000-0000-0000-0000-0000000000b1; BB=ce000000-0000-0000-0000-0000000000b2
q "insert into auth.users (id, email, invited_at) values ('$OPS', 'ops@expiry.test', now()), ('$OWN', 'owner@expiry.test', now()), ('$MEM', 'member@expiry.test', now());
   insert into public.platform_admins (user_id, role) values ('$OPS', 'platform_operations'), ('$OWN', 'zella_owner');
   delete from public.platform_role_permissions where role = 'platform_operations';
   insert into public.platform_role_permissions (role, permission) values ('platform_operations', 'telephony.manage'), ('platform_operations', 'businesses.view');
   insert into public.businesses (id, name) values ('$BA', 'Expiry Alpha'), ('$BB', 'Expiry Beta');
   insert into public.business_members (business_id, user_id, role, status) values ('$BA', '$MEM', 'owner', 'active');
   update public.platform_settings set value = 'false' where key = 'number_orders_enabled'" > /dev/null
order() { # kind e164 business-or-null age-days -> id
  local key; key=$(printf 'cf000000-0000-0000-0000-%012d' "${2//[^0-9]/}")
  local id; id=$(srv "select public.zella_number_order_request('$OPS', '$1', '$2', $3, null, 'Owner asked by email', '$key') ->> 'id'")
  q "update public.number_orders set created_at = now() - interval '$4 days', updated_at = now() - interval '$4 days' where id = '$id'" > /dev/null
  echo "$id"; }
st() { q "select status from public.number_orders where id = '$1'"; }
R_OLD=$(order release +15550107001 null 8)          # waiting 8 days: expires
R_OLD_B=$(order release +15550107002 "'$BB'" 10)    # for business B, 10 days: expires (on B's activity)
R_NEW=$(order release +15550107003 null 6)          # 6 days: stays
P_OLD=$(order purchase +15550107004 "'$BA'" 9)      # a purchase: never expires here
R_DEC=$(order release +15550107005 null 9)          # decided: stays approved
srv "select public.zella_number_order_decide('$OWN', '$R_DEC', true, 'Approved for the test')" > /dev/null
q "update public.number_orders set updated_at = now() - interval '9 days' where id = '$R_DEC'" > /dev/null

# the gap: nothing ends the hold; the number can't be assigned while the release waits
[ "$(fn)" = 0 ] && ok "before: no database job ends a waiting release request (the hold never ends)" || bad "before: $(fn)"
[ "$(srv "insert into public.business_phone_numbers (business_id, e164, status) values ('$BA', '+15550107001', 'active')")" = NUMBER_RELEASE_OPEN ] \
  && ok "before: the held number can't be assigned" || bad "before: hold"

"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fn)" = 2 ] && ok "applies (two functions)" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
M1=$(q "select md5(pg_get_functiondef('public.$FN'::regprocedure))")
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(q "select md5(pg_get_functiondef('public.$FN'::regprocedure))")" = "$M1" ] \
  && [ "$(q "select count(*) from cron.job where jobname = 'zella_number_release_expiry'")" = 1 ] && ok "applies again (idempotent, one job)" || bad "second apply"
[[ "$(job)" == "false|"*"|select public.zella_number_release_expire_due(100)" ]] && ok "the job exists, switched off (the owner switches it on)" || bad "job: $(job)"

# who may run it: the server only (SEC-7)
[[ "$(as 2 "select public.zella_number_release_expire_due(10)")" == permission* ]] && ok "a Zella Voice owner's session can't run it (server only)" || bad "owner session ran it"
[[ "$(as 3 "select public.zella_number_release_expire_due(10)")" == permission* ]] && ok "a business's owner can't run it" || bad "member ran it"
[[ "$(anon "select public.zella_number_release_expire_due(10)")" == *"permission denied"* ]] && ok "signed out callers can't run it" || bad "anon ran it"

# Ordering is live only when the switch is on AND the server reported both provider keys set (owner decision of 3 Dec
# 2026, second review): the keys are edge secrets, so the edge reports them (zella_number_orders_report_connection,
# server only). Live: nothing expires (an owner decides as usual). Switch on but keys missing, or not yet reported: the
# hold expires like with the switch off.
conn() { q "select coalesce((select value::text from public.platform_settings where key = 'number_orders_connected'), 'none')"; }
[ "$(conn)" = false ] && ok "the connection starts as not reported live (false)" || bad "connection start: $(conn)"
[[ "$(as 2 "select public.zella_number_orders_report_connection(true)")" == permission* ]] && [[ "$(anon "select public.zella_number_orders_report_connection(true)")" == *"permission denied"* ]] \
  && ok "only the server reports the connection" || bad "report grants"
q "update public.platform_settings set value = 'true' where key = 'number_orders_enabled'" > /dev/null
[ "$(srv "select public.zella_number_orders_report_connection(true)")" = t ] && [ "$(conn)" = true ] && ok "the server reports both keys set" || bad "report true"
[ "$(srv "select public.zella_number_orders_report_connection(true)")" = f ] && ok "an unchanged report writes nothing" || bad "report again"
[ "$(srv "select public.zella_number_release_expire_due(100)")" = 0 ] && [ "$(st "$R_OLD")" = requested ] && ok "with the switch on and the keys set, nothing expires" || bad "expired while live"
# freshness (owner decision 4 Dec 2026): a report is only believed for 24 hours. An old "set" report reads as not live,
# so a key removed while nobody opens the providers page can't keep a hold for ever. Checked in a transaction rolled back.
q "update public.platform_settings set updated_at = now() - interval '2 hours' where key = 'number_orders_connected'" > /dev/null
srv "select public.zella_number_orders_report_connection(true)" > /dev/null
[ "$(q "select updated_at > now() - interval '1 minute' from public.platform_settings where key = 'number_orders_connected'")" = t ] && ok "every report refreshes its time, changed or not" || bad "report time"
OLDN=$("${P[@]}" -c "begin" -c "update public.platform_settings set updated_at = now() - interval '25 hours' where key = 'number_orders_connected'" \
  -c "set local role service_role" -c "select public.zella_number_release_expire_due(100)" -c "rollback" 2>&1 | grep -E '^[0-9]+$')
[ "$OLDN" = 2 ] && [ "$(st "$R_OLD")" = requested ] && ok "a 'keys set' report older than 24 hours reads as not live: the holds expire (rolled back here)" || bad "stale report: $OLDN"
[ "$(srv "select public.zella_number_orders_report_connection(false)")" = t ] && [ "$(conn)" = false ] && ok "the server reports a key missing" || bad "report false"

[ "$(srv "select public.zella_number_release_expire_due(0)")" = 0 ] && [ "$(srv "select public.zella_number_release_expire_due(null)")" = 0 ] && ok "a limit under 1 does nothing" || bad "zero limit"
[ "$(srv "select public.zella_number_release_expire_due(1)")" = 1 ] && [ "$(st "$R_OLD_B")" = cancelled ] && [ "$(st "$R_OLD")" = requested ] \
  && ok "switch on but a key missing: the hold expires; one batch closes at most its limit, oldest first" || bad "batch limit: $(st "$R_OLD_B") $(st "$R_OLD")"
[ "$(srv "select public.zella_number_release_expire_due(100)")" = 1 ] && [ "$(st "$R_OLD")" = cancelled ] && ok "the next batch closes the rest" || bad "second batch"
[ "$(st "$R_NEW")$(st "$P_OLD")$(st "$R_DEC")" = "requestedrequestedapproved" ] && ok "newer releases, purchases and decided orders are untouched" || bad "others: $(st "$R_NEW") $(st "$P_OLD") $(st "$R_DEC")"
[ "$(srv "select public.zella_number_release_expire_due(100)")" = 0 ] && ok "a second run finds nothing (never twice)" || bad "rerun"
q "update public.platform_settings set value = 'false' where key = 'number_orders_enabled'" > /dev/null
[ "$(q "select decision_reason || '|' || (decided_by is null)::text from public.number_orders where id = '$R_OLD'")" = "Expired: not decided within 7 days while number ordering wasn't live.|true" ] \
  && ok "the order says why, and no person decided it" || bad "reason: $(q "select decision_reason from public.number_orders where id = '$R_OLD'")"
[ "$(q "select count(*) from public.audit_logs where action = 'telephony.number_order_expired' and entity_type = 'number_order' and user_id is null
       and old_data ->> 'status' = 'requested' and new_data ->> 'status' = 'cancelled' and (new_data ->> 'after_days')::int = 7")" = 2 ] \
  && ok "each expiry is audited once" || bad "audit"
[ "$(q "select count(*) from public.audit_logs where action = 'telephony.number_order_expired' and entity_id = '$R_OLD_B' and business_id = '$BB'")" = 1 ] \
  && [ "$(q "select count(*) from public.audit_logs where action = 'telephony.number_order_expired' and business_id = '$BA'")" = 0 ] \
  && ok "an expiry shows only on its own business's activity (TEN-1)" || bad "audit business"
[ "$(srv "insert into public.business_phone_numbers (business_id, e164, status) values ('$BA', '+15550107001', 'active') returning e164")" = +15550107001 ] \
  && ok "the freed number can be assigned again" || bad "still held"

# rollback, twice: the function and the job go, every order and audit row stays
q "update cron.job set active = true where jobname = 'zella_number_release_expiry'" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && [[ "$(job)" == true\|* ]] && ok "a re-run never switches the owner's job off" || bad "re-run reset the job: $(job)"
ROWS=$(q "select count(*) from public.number_orders"); AUD=$(q "select count(*) from public.audit_logs where action = 'telephony.number_order_expired'")
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fn)" = 0 ] && [ "$(job)" = none ] && [ "$(conn)" = none ] && ok "rollback removes both functions, the job and the reported connection" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fn)" = 0 ] && ok "rollback runs twice" || bad "second rollback"
[ "$(q "select count(*) from public.number_orders")" = "$ROWS" ] && [ "$(q "select count(*) from public.audit_logs where action = 'telephony.number_order_expired'")" = "$AUD" ] \
  && ok "rollback keeps every order and audit row" || bad "rollback rows"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(q "select md5(pg_get_functiondef('public.$FN'::regprocedure))")" = "$M1" ] && ok "applies again after the rollback" || bad "re-apply"
# without pg_cron (PR #169 review: the cron.job query must sit in its own IF, or Postgres resolves it and fails)
"${P[@]}" -f "$RB" > /dev/null 2>&1; q "alter schema cron rename to cron_away" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fn)" = 2 ] && ok "applies on a database without pg_cron (no job)" || bad "apply without cron: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fn)" = 0 ] && ok "rolls back on a database without pg_cron" || bad "rollback without cron: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
q "alter schema cron_away rename to cron" > /dev/null; "${P[@]}" -f "$F" > /dev/null 2>&1
q "do \$\$ begin execute replace(pg_get_functiondef('public.$FN'::regprocedure), 'begin', 'begin  '); end \$\$" > /dev/null
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && ok "a changed function stops the migration" || bad "migration drift"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && ok "a changed function stops the rollback" || bad "rollback drift"
echo "$fails failed"; [ "$fails" = 0 ]
