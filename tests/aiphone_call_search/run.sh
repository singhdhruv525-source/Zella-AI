#!/usr/bin/env bash
# sql/zella_call_search.sql on an isolated database (tests/lib/aiphone_fixtures.sh), never production. Made up calls
# only. Checks: applies, again, rolls back, again, applies again; support or content admins only; a reason every time;
# something to search for; at most 31 days; matches by business name or the caller's last 4 digits across businesses;
# never a transcript, summary, name or full number; paginated; every search audited without the full number; grants.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; DB=${DB:-zaip_callsearch}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "${ZPG_HOST:-/var/lib/postgresql/zella-sec}" "${ZPG_PORT:-55433}" "$DB" || exit 1   # its own database: never another server's, never the shared template
# zella_call_search is applied (sql/MANIFEST): the copy is built just before it, its own file then applied here
export AIPHONE_UNTIL=${AIPHONE_UNTIL:-zella_call_search}
. "$REPO/tests/lib/aiphone_fixtures.sh"
F="$REPO/sql/zella_call_search.sql"; RB="$REPO/sql/rollback/zella_call_search_rollback.sql"
state() { q "select count(*) from pg_proc where proname = 'zella_aiphone_call_search'"; }
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = "1" ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies again (idempotent)" || bad "second apply"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(state)" = "0" ] && ok "rolls back" || bad "rollback"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = "1" ] && ok "applies again after the rollback" || bad "re-apply"
q "insert into public.calls (business_id, direction, status, ai_handled, started_at, from_number, transcript, summary, failure_reason) values
   ('$A', 'inbound', 'completed', true, now() - interval '1 hour', '+15125557788', 'Private words from Pat', 'Pat asked about prices', null),
   ('$B', 'inbound', 'failed', false, now() - interval '2 hours', '+15125557788', null, null, 'number_paused'),
   ('$B', 'inbound', 'completed', true, now() - interval '3 hours', '+15125551234', null, null, null),
   ('$A', 'inbound', 'completed', true, now() - interval '3 days', '+15125557788', null, null, null)" > /dev/null || bad "fixtures"
cs() { srv "select public.zella_aiphone_call_search('$1', $2, $3, ${4:-null}, ${5:-null}, ${6:-'Ticket 4411: owner asks why a call was missed'}, ${7:-50}, ${8:-0})${9:-}"; }
[ "$(cs "${U}5" null "'7788'")" = "NOT_ALLOWED" ] && ok "a read only admin can't search calls" || bad "read only"
[ "$(cs "${U}3" null "'7788'")" = "NOT_ALLOWED" ] && ok "platform operations can't either" || bad "ops"
[ "$(cs "${U}4" null "'7788'" null null "''")" = "REASON_REQUIRED" ] && ok "every search needs a reason (AA5)" || bad "reason"
[ "$(cs "${U}4" null null)" = "SEARCH_REQUIRED" ] && ok "a business name or the last 4 digits is needed" || bad "nothing"
[ "$(cs "${U}4" null "'77'")" = "INVALID_SEARCH" ] && ok "the last 4 digits are exactly 4 digits" || bad "last4"
[ "$(cs "${U}4" "'M'" null)" = "INVALID_SEARCH" ] && ok "a business name of at least 2 characters" || bad "name"
[ "$(cs "${U}4" null "'7788'" "now() - interval '40 days'" "now()")" = "INVALID_WINDOW" ] && ok "at most 31 days at a time" || bad "window"
v=$(cs "${U}4" null "'7788'" null null "" 50 0 "::text")
[ "$(echo "$v" | grep -o '"total": [0-9]*')" = '"total": 2' ] && ok "support finds the caller's two calls in the last 24 hours, across two businesses" || bad "search: $v"
grep -q 'number_paused' <<< "$v" && ok "with the failure reason" || bad "reason field"
[ "$(echo "$v" | grep -cE 'Pat|Private|prices|5125557788|transcript|summary')" = "0" ] && ok "never a transcript, summary, name or full number" || bad "masked"
grep -q '"caller": "…7788"' <<< "$v" && ok "the caller as the last 4 digits" || bad "caller last4"
[ "$(cs "${U}6" null "'7788'" "now() - interval '4 days'" "now()" "" 50 0 "->> 'total'")" = "3" ] && ok "a content admin searches a wider window" || bad "content wide"
[ "$(cs "${U}4" "'birch'" null null null "" 1 1 "->> 'calls'" | grep -o '"call_id"' | wc -l)" = "1" ] && [ "$(cs "${U}4" "'birch'" null null null "" 1 0 "->> 'total'")" = "2" ] \
  && ok "by business name, paginated" || bad "name search"
[ "$(cs "${U}4" "'%%'" null null null "" 50 0 "->> 'total'")" = "0" ] && ok "a wildcard typed in the name matches nothing extra" || bad "wildcard"
# a call that started 20 days ago but was recorded only now (a late status event may carry a start up to 30 days old)
q "insert into public.calls (business_id, direction, status, ai_handled, started_at, created_at, from_number) values ('$B', 'inbound', 'completed', true, now() - interval '20 days', now(), '+15125554455')" > /dev/null
[ "$(cs "${U}4" null "'4455'" "now() - interval '25 days'" "now() - interval '15 days'" "" 50 0 "->> 'total'")" = "1" ] && ok "a call recorded late is found by when it started" || bad "late recorded"
[ "$(q "select count(*) from public.audit_logs where action = 'calls.searched'")" = "6" ] && ok "every search is audited" || bad "audit count"
[ "$(q "select (new_data ->> 'caller_last4') || '/' || (new_data ->> 'matched') || '/' || (new_data ->> 'reason') from public.audit_logs where action = 'calls.searched' order by created_at limit 1")" = "7788/2/Ticket 4411: owner asks why a call was missed" ] \
  && ok "with what was searched, how many matched and the reason" || bad "audit content"
[ "$(q "select count(*) from public.audit_logs where action = 'calls.searched' and new_data::text like '%5125557788%'")" = "0" ] && ok "the audit never holds the full number" || bad "audit number"
[ "$(q "select has_function_privilege('authenticated', 'public.zella_aiphone_call_search(uuid,text,text,timestamptz,timestamptz,text,integer,integer)', 'execute')::text || has_function_privilege('service_role', 'public.zella_aiphone_call_search(uuid,text,text,timestamptz,timestamptz,text,integer,integer)', 'execute')::text")" = "falsetrue" ] \
  && ok "only the server calls it" || bad "grants"
finish
