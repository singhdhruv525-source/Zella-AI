#!/usr/bin/env bash
# sql/zella_setup_test_calls.sql on an isolated database (tests/lib/aiphone_fixtures.sh), never production (QA-1).
# Checks: applies, again, rolls back, again, applies again; the switch is listed and off; only businesses.manage asks;
# a reason; only a business in setup; only its own phone or its own Zella Voice number (another business's number is
# not found); a dry run while the switch is off, a request once the owner and the partner switch it on; at most 5 in
# 24 hours; audited with the number masked; the list read; no direct writes; nothing is sent anywhere; grants; the
# rollback refuses while the switch is on, then keeps every row.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; DB=${DB:-zaip_testcalls}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "${ZPG_HOST:-/var/lib/postgresql/zella-sec}" "${ZPG_PORT:-55433}" "$DB" || exit 1   # its own database: never another server's, never the shared template
# zella_setup_test_calls is applied (sql/MANIFEST): the copy is built just before it, its own file then applied here
export AIPHONE_UNTIL=${AIPHONE_UNTIL:-zella_setup_test_calls}
. "$REPO/tests/lib/aiphone_fixtures.sh"
F="$REPO/sql/zella_setup_test_calls.sql"; RB="$REPO/sql/rollback/zella_setup_test_calls_rollback.sql"
state() { q "select (select count(*) from pg_proc where proname in ('zella_setup_test_call_request','zella_setup_test_calls')) || '/' ||
  (select count(*) from public.live_switch_catalog where key = 'setup_test_calls_live') || '/' || (to_regclass('public.setup_test_calls') is not null)"; }
[ "$(state)" = "0/0/false" ] && ok "before: no setup test calls switch or record (the gap)" || bad "before: $(state)"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = "2/1/true" ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = "2/1/true" ] && ok "applies again (idempotent)" || bad "second apply"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(state)" = "0/0/true" ] && ok "rolls back (keeps the table)" || bad "rollback: $(state)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = "2/1/true" ] && ok "applies again after the rollback" || bad "re-apply"
[ "$(q "select value from public.platform_settings where key = 'setup_test_calls_live'")" = "false" ] && ok "Setup test calls is listed as a live switch and starts off (ARC-8)" || bad "switch off"

tc() { srv "select public.zella_setup_test_call_request('$1', '$2', ${3:-null}, ${4:-null})${5:-}"; }
[ "$(tc "${U}5" "$S" null "'Check forwarding'")" = "NOT_ALLOWED" ] && ok "a read only admin can't ask for a test call" || bad "read only"
[ "$(tc "${U}4" "$S" null "'Check forwarding'")" = "NOT_ALLOWED" ] && ok "support can't either" || bad "support"
[ "$(tc "${U}3" "$S")" = "REASON_REQUIRED" ] && ok "a reason is needed" || bad "reason"
[ "$(tc "${U}3" "$A" null "'Check forwarding'")" = "NOT_IN_SETUP" ] && ok "a live business is refused: only during setup" || bad "live business"
[ "$(tc "${U}3" "$S" "'$NA'" "'Check forwarding'")" = "NUMBER_NOT_FOUND" ] && ok "another business's number is refused as not found (TEN-3, TEN-5)" || bad "cross tenant number"
[ "$(tc "${U}3" "ca000000-0000-0000-0000-0000000000ff" null "'Check'")" = "BUSINESS_NOT_FOUND" ] && ok "an unknown business is refused" || bad "unknown business"
v=$(tc "${U}3" "$S" null "'Check forwarding'" "::text")
[ "$(echo "$v" | grep -o '"mode": "[a-z_]*"')" = '"mode": "dry_run"' ] && [ "$(echo "$v" | grep -o '"to": "[^"]*"')" = '"to": "…0100"' ] \
  && ok "with the switch off it is recorded as a dry run, to the business's own phone, shown as the last 4 digits" || bad "dry run: $v"
[ "$(q "select destination from public.setup_test_calls where business_id = '$S' limit 1")" = "+15125550100" ] && ok "the business's phone is stored as a US number" || bad "destination"
[ "$(tc "${U}3" "$S" "'$NS'" "'Own Zella Voice number'" "->> 'mode'")" = "dry_run" ] && ok "its own Zella Voice number is allowed" || bad "own number"
[ "$(q "select (new_data ->> 'to') || '/' || business_id from public.audit_logs where action = 'telephony.setup_test_call_requested' order by created_at limit 1")" = "…0100/$S" ] \
  && ok "audited on the business, number masked (telephony.setup_test_call_requested)" || bad "audit"
[ "$(q "select count(*) from public.audit_logs where action = 'telephony.setup_test_call_requested' and new_data::text like '%5125550100%'")" = "0" ] && ok "the audit never holds the full number (PRV-7)" || bad "audit full number"
# switched on by the owner and the partner (sql/zella_platform_approvers.sql)
R=$(srv "select public.zella_live_switch_request_on('${U}3', 'setup_test_calls_live', null, 'Forwarding tests for setup')")
[ "$(srv "select public.zella_live_switch_decide('${U}1', '$R', true, 'ON', null) ->> 'status'")" = "waiting" ] && ok "the owner's yes alone doesn't switch it on" || bad "half"
[ "$(tc "${U}3" "$S" null "'Still off'" "->> 'mode'")" = "dry_run" ] && ok "so test calls are still dry runs" || bad "still dry"
[ "$(srv "select public.zella_live_switch_decide('${U}2', '$R', true, 'ON', null) ->> 'status'")" = "applied" ] && ok "the partner's yes switches it on" || bad "on"
[ "$(tc "${U}3" "$S" null "'Now on'" "->> 'mode'")" = "requested" ] && ok "now a test call is recorded as requested" || bad "requested"
tc "${U}3" "$S" null "'Fifth'" > /dev/null
[ "$(tc "${U}3" "$S" null "'Sixth'")" = "TOO_MANY" ] && ok "at most 5 a business in 24 hours" || bad "rate limit"
[ "$(q "select count(*) from public.setup_test_calls where business_id = '$S'")" = "5" ] && ok "five recorded, nothing more" || bad "count"
if [ -n "$(q "select to_regclass('net.http_request_queue')")" ]; then
  [ "$(q "select count(*) from net.http_request_queue")" = "0" ] && ok "nothing was sent anywhere (no outbound request queued)" || bad "outbound"
fi
v=$(srv "select (j ->> 'switch_on') || '/' || jsonb_array_length(j -> 'calls') || '/' || (j -> 'calls' -> 0 ->> 'to') from public.zella_setup_test_calls('${U}5', '$S') j")
[ "$v" = "true/5/…0100" ] && ok "a read only admin sees the list, numbers masked" || bad "list: $v"
[ "$(srv "select jsonb_array_length(public.zella_setup_test_calls('${U}5', '$A') -> 'calls')")" = "0" ] && ok "another business's list is empty" || bad "list other"
# moving a number to another business (sql/zella_number_moves.sql) is never blocked by setup history, and the history
# stays with the business that asked (TEN-1, TEN-5): one number with a test call behind it, one without
"${P[@]}" -f "$REPO/sql/zella_number_moves.sql" > /dev/null 2>&1 || bad "number moves file: $("${P[@]}" -f "$REPO/sql/zella_number_moves.sql" 2>&1 | grep -m1 ERROR)"
mv_num() { local m; m=$(srv "select public.zella_number_move_prepare('${U}3', '$1', '$2', 'Owner agreed by email, ticket 1001', now() - interval '1 hour', 'Business changed hands') ->> 'id'")
  srv "select public.zella_number_move_decide('${U}2', '$m', true, 'Consent checked')" > /dev/null
  q "update public.number_moves set hold_until = now() - interval '1 minute' where id = '$m'" > /dev/null
  srv "select public.zella_number_move_complete('${U}1', '$m') ->> 'number_status'"; }
[ "$(q "select count(*) from public.setup_test_calls where business_id = '$S' and own_zella_number")" = "1" ] && ok "Setup's own number has a test call behind it" || bad "own number row"
[ "$(mv_num "$NS" "$A")" = "paused" ] && [ "$(q "select business_id from public.business_phone_numbers where id = '$NS'")" = "$A" ] \
  && ok "a number with a setup test call behind it moves to another business" || bad "move with history"
[ "$(q "select count(*) from public.setup_test_calls where business_id = '$S'")/$(q "select count(*) from public.setup_test_calls where business_id = '$A'")" = "5/0" ] \
  && ok "its setup test calls stay with the business that asked, none go with the number" || bad "history moved"
[ "$(srv "select jsonb_array_length(public.zella_setup_test_calls('${U}5', '$A') -> 'calls')")" = "0" ] && ok "the new owner of the number sees none of them" || bad "new owner list"
[ "$(mv_num "$NB" "$C")" = "paused" ] && ok "a number with no setup test call moves too" || bad "move without history"
[ "$(srv "insert into public.setup_test_calls (business_id, destination, mode, reason, requested_by) values ('$S', '+15125550100', 'requested', 'sneak', '${U}3')" | grep -c 'permission denied')" = "1" ] \
  && ok "the server key can't write the table directly" || bad "direct write"
[ "$(q "select has_function_privilege('authenticated', 'public.zella_setup_test_call_request(uuid,uuid,uuid,text)', 'execute')::text || has_function_privilege('anon', 'public.zella_setup_test_calls(uuid,uuid)', 'execute')::text")" = "falsefalse" ] \
  && ok "only the server calls them" || bad "grants"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && bad "rollback while on" || ok "rollback refuses while the switch is on"
srv "select public.zella_live_switch_off('${U}1', 'setup_test_calls_live', null, 'OFF', 'Done testing')" > /dev/null
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(state)" = "0/0/true" ] && [ "$(q "select count(*) from public.setup_test_calls")" = "5" ] && ok "after switching off, rollback runs and keeps all 5 rows" || bad "final rollback: $(state)"
finish
