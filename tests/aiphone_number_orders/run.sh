#!/usr/bin/env bash
# sql/zella_number_order_approvers.sql on an isolated database (tests/lib/aiphone_fixtures.sh), never production.
# Made up numbers only; nothing calls a provider (no edge function runs here). Checks: before, the partner can't
# decide (the gap); applies, again, rolls back exactly, again, applies again; the owner or the partner decides, never
# the requester, never another admin; only the approver places and finishes; cancel; the 48 hour reminder alerts both
# again, never changes an order and never approves it; the list says who may decide; the timed job starts off;
# grants; the rollback refuses while a partner approved order is open, then restores the functions exactly.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; DB=${DB:-zaip_numorders}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "${ZPG_HOST:-/var/lib/postgresql/zella-sec}" "${ZPG_PORT:-55433}" "$DB" || exit 1   # its own database: never another server's, never the shared template
# zella_number_order_approvers is applied (sql/MANIFEST): the copy is built just before it, its own file then applied here
export AIPHONE_UNTIL=${AIPHONE_UNTIL:-zella_number_order_approvers}
. "$REPO/tests/lib/aiphone_fixtures.sh"
F="$REPO/sql/zella_number_order_approvers.sql"; RB="$REPO/sql/rollback/zella_number_order_approvers_rollback.sql"
SIX="'zella_number_order_decide','zella_number_order_claim','zella_number_order_finish','zella_number_order_resolve','zella_number_order_cancel','zella_number_orders_list'"
fp() { q "select md5(string_agg(md5(pg_get_functiondef(p.oid)), ',' order by p.proname)) from pg_proc p where proname in ($SIX)"; }
state() { q "select (to_regprocedure('public.zella_number_orders_remind()') is not null) || '/' || (select count(*) from pg_proc where proname in ($SIX) and prosrc like '%zella_platform_is_approver%')"; }
key() { cat /proc/sys/kernel/random/uuid; }
req() { srv "select public.zella_number_order_request('$1', '$2', '$3', '$A', null, 'Test order', '$(key)') ->> 'id'"; }
dec() { srv "select public.zella_number_order_decide('$1', '$2', $3, ${4:-'Checked'})${5:-->> 'status'}"; }

O0=$(req "${U}3" purchase "+15125550301")
[ "$(dec "${U}2" "$O0" true)" = "OWNER_REQUIRED" ] && ok "before: the partner can't decide a number order (the gap)" || bad "before"
srv "select public.zella_number_order_cancel('${U}3', '$O0', 'Gap check done')" > /dev/null
orig=$(fp)
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = "true/6" ] && ok "applies (six functions follow the one rule)" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR) $(state)"; finish; exit 1; }
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = "true/6" ] && ok "applies again (idempotent)" || bad "second apply"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(state)" = "false/0" ] && [ "$(fp)" = "$orig" ] && ok "rollback restores the six functions exactly" || bad "rollback: $(state)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fp)" = "$orig" ] && ok "rollback runs twice" || bad "second rollback"
nocron_cycle "$F" "$RB" && ok "applies and rolls back on a database without pg_cron (the job is skipped)" || bad "without pg_cron"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = "true/6" ] && ok "applies again after the rollback" || bad "re-apply"

O1=$(req "${U}3" purchase "+15125550302")
[[ "$O1" =~ ^[0-9a-f-]{36}$ ]] && ok "platform operations asks for a number" || bad "request: $O1"
[ "$(dec "${U}3" "$O1" true)" = "OWNER_REQUIRED" ] && ok "the requester (not an approver) can't decide" || bad "requester"
[ "$(dec "${U}5" "$O1" true)" = "OWNER_REQUIRED" ] && ok "a read only admin can't decide" || bad "read only"
[ "$(dec "${U}7" "$O1" true)" = "OWNER_REQUIRED" ] && ok "billing can't decide" || bad "billing"
[ "$(dec "${U}2" "$O1" true "' '")" = "REASON_REQUIRED" ] && ok "a decision needs a reason" || bad "reason"
[ "$(dec "${U}2" "$O1" true)" = "approved" ] && ok "the partner approves (AA1)" || bad "partner approves"
[ "$(srv "select public.zella_number_order_claim('${U}1', '$O1')")" = "NOT_APPROVED" ] && ok "only the approver places it: the owner can't take it over" || bad "claim other"
[ "$(srv "select public.zella_number_order_claim('${U}2', '$O1') ->> 'status'")" = "placing" ] && ok "the partner places it" || bad "claim"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && bad "rollback with a partner order open" || ok "rollback refuses while an order the partner approved is open"
[ "$(srv "select public.zella_number_order_finish('${U}2', '$O1', 'completed', 'ord-test', 'num-test', null, null) ->> 'status'")" = "completed" ] && ok "and records what the provider answered" || bad "finish"
O2=$(req "${U}1" purchase "+15125550303")
[ "$(dec "${U}1" "$O2" true)" = "SECOND_PERSON_REQUIRED" ] && ok "the owner can't approve their own order" || bad "owner own"
[ "$(dec "${U}2" "$O2" false "'Not needed'")" = "rejected" ] && ok "the partner rejects it" || bad "partner rejects"
[ "$(q "select count(*) from public.audit_logs where action in ('telephony.number_order_approved','telephony.number_order_rejected') and user_id = '${U}2'")" = "2" ] && ok "both decisions audited" || bad "audit"
O3=$(req "${U}3" release "+15125550304")
[ "$(srv "select public.zella_number_order_cancel('${U}4', '$O3', 'Not mine')")" = "NOT_ALLOWED" ] && ok "support can't cancel an order" || bad "cancel support"
[ "$(srv "select public.zella_number_order_cancel('${U}1', '$O3', 'Not needed') ->> 'status'")" = "cancelled" ] && ok "the owner cancels another admin's order" || bad "cancel owner"

# the 48 hour reminder
O4=$(req "${U}3" purchase "+15125550305"); O5=$(req "${U}3" purchase "+15125550306")
q "update public.number_orders set created_at = now() - interval '49 hours' where id = '$O4'; update public.number_orders set created_at = now() - interval '47 hours' where id = '$O5'" > /dev/null
[ "$(srv "select public.zella_number_orders_remind()")" = "1" ] && ok "an order waiting 49 hours is reminded; one waiting 47 hours isn't" || bad "remind"
[ "$(q "select severity || '/' || (meta ->> 'for') || '/' || business_id from public.platform_alerts where kind = 'number_order_waiting' and dedupe_key = '$O4'")" = "urgent/owner_and_partner/$A" ] \
  && ok "an urgent alert for the owner and the partner" || bad "alert"
[ "$(q "select count(*) from public.platform_alerts where kind = 'number_order_waiting' and detail like '%5125550305%'")" = "0" ] && ok "the alert shows only the last 4 digits" || bad "alert digits"
[ "$(q "select status from public.number_orders where id = '$O4'")" = "requested" ] && ok "the reminder never decides: still waiting (nothing approves itself)" || bad "status"
[ "$(srv "select public.zella_number_orders_remind()")" = "0" ] && ok "no second reminder within 48 hours" || bad "remind twice"
q "update public.number_orders set reminded_at = now() - interval '49 hours' where id = '$O4'" > /dev/null
[ "$(srv "select public.zella_number_orders_remind()")" = "1" ] && [ "$(q "select occurrences from public.platform_alerts where kind = 'number_order_waiting' and dedupe_key = '$O4'")" = "2" ] \
  && ok "48 hours later it reminds both again" || bad "remind again"
[ "$(q "select count(*) from public.audit_logs where action = 'telephony.number_order_reminded'")" = "2" ] && ok "each reminder is audited" || bad "remind audit"
# the list
v=$(srv "select string_agg((o ->> 'can_decide'), ',') from jsonb_array_elements(public.zella_number_orders_list('${U}2', 50)) o where o ->> 'id' = '$O4'")
w=$(srv "select string_agg((o ->> 'can_decide'), ',') from jsonb_array_elements(public.zella_number_orders_list('${U}3', 50)) o where o ->> 'id' = '$O4'")
[ "$v/$w" = "true/false" ] && ok "the list lets the partner decide, not the requester" || bad "list: $v/$w"
[ "$(srv "select o ->> 'waiting_hours' from jsonb_array_elements(public.zella_number_orders_list('${U}5', 50)) o where o ->> 'id' = '$O4'")" = "49" ] && ok "and shows how long it waited" || bad "waiting hours"
O6=$(req "${U}3" purchase "+15125550307"); q "update public.number_orders set status = 'needs_check', decided_by = '${U}1' where id = '$O6'" > /dev/null
cr() { srv "select o ->> 'can_resolve' from jsonb_array_elements(public.zella_number_orders_list('$1', 50)) o where o ->> 'id' = '$2'"; }
[ "$(cr "${U}2" "$O6")/$(cr "${U}1" "$O6")/$(cr "${U}3" "$O6")/$(cr "${U}2" "$O4")" = "true/true/false/false" ] \
  && ok "the list says who may resolve: the owner or the partner, only an order that needs a check" || bad "can_resolve"
if [ "$(q "select to_regnamespace('cron') is not null")" = "t" ]; then
  [ "$(q "select active from cron.job where jobname = 'zella_number_orders_remind'")" = "f" ] && ok "the hourly reminder job exists, switched off" || bad "cron"
fi
[ "$(q "select has_function_privilege('authenticated', 'public.zella_number_orders_remind()', 'execute')::text || has_function_privilege('service_role', 'public.zella_number_orders_remind()', 'execute')::text")" = "falsetrue" ] \
  && ok "only the server runs the reminder" || bad "grants"
q "update public.number_orders set status = 'cancelled' where status in ('requested', 'needs_check')" > /dev/null
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(state)" = "false/0" ] && [ "$(fp)" = "$orig" ] && [ "$(q "select count(*) from public.number_orders where reminded_at is not null")" = "1" ] \
  && ok "rollback restores the functions exactly and keeps reminded_at" || bad "final rollback: $(state)"
finish
