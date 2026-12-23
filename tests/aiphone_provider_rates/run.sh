#!/usr/bin/env bash
# sql/zella_provider_rates.sql on an isolated database (tests/lib/aiphone_fixtures.sh), never production. Made up rates
# only. Checks: applies, again, rolls back, again, applies again; only the owner and the partner read and add rates
# (billing admins don't, AP10); input checks; audited; usage for any admin, cost only for the owner and the partner;
# grants.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; DB=${DB:-zaip_rates}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "${ZPG_HOST:-/var/lib/postgresql/zella-sec}" "${ZPG_PORT:-55433}" "$DB" || exit 1   # its own database: never another server's, never the shared template
# zella_provider_rates is applied (sql/MANIFEST): the copy is built just before it, its own file then applied here
export AIPHONE_UNTIL=${AIPHONE_UNTIL:-zella_provider_rates}
. "$REPO/tests/lib/aiphone_fixtures.sh"
F="$REPO/sql/zella_provider_rates.sql"; RB="$REPO/sql/rollback/zella_provider_rates_rollback.sql"
state() { q "select count(*) from pg_proc where proname in ('zella_provider_rates','zella_provider_rate_add','zella_voice_usage')"; }
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = "3" ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies again (idempotent)" || bad "second apply"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(state)" = "0" ] && ok "rolls back" || bad "rollback"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(state)" = "3" ] && ok "applies again after the rollback" || bad "re-apply"
add() { srv "select public.zella_provider_rate_add('$1', $2, $3, 60, now() - interval '10 days', 'Test rate', 'USD')${4:-->> 'unit_cost'}"; }
[ "$(add "${U}7" "'vapi'" 0.05)" = "APPROVER_REQUIRED" ] && ok "a billing admin can't add a rate any more (AP10)" || bad "billing add"
[ "$(add "${U}3" "'vapi'" 0.05)" = "APPROVER_REQUIRED" ] && ok "nor platform operations" || bad "ops add"
[ "$(add "${U}1" "'acme'" 0.05)" = "INVALID_PROVIDER" ] && ok "only a known provider" || bad "provider"
[ "$(add "${U}1" "'vapi'" -1)" = "INVALID_COST" ] && ok "no negative cost" || bad "cost"
[ "$(add "${U}1" "'vapi'" 0.05)" = "0.050000" ] && ok "the owner adds a rate" || bad "owner add"
[ "$(add "${U}2" "'telnyx'" 0.01)" = "0.010000" ] && ok "the partner adds a rate" || bad "partner add"
[ "$(q "select count(*) from public.audit_logs where action = 'billing.voice_pricing_added'")" = "2" ] && ok "both audited" || bad "audit"
[ "$(srv "select public.zella_provider_rates('${U}7')")" = "APPROVER_REQUIRED" ] && ok "a billing admin can't read rates" || bad "billing read"
[ "$(srv "select public.zella_provider_rates('${U}5')")" = "APPROVER_REQUIRED" ] && ok "nor a read only admin" || bad "read only read"
[ "$(srv "select jsonb_array_length(public.zella_provider_rates('${U}2'))")" = "2" ] && ok "the partner reads both rates" || bad "partner read"
q "insert into public.calls (business_id, direction, status, ai_handled, started_at, duration_seconds) values ('$A', 'inbound', 'completed', true, now() - interval '1 day', 120)" > /dev/null
v=$(srv "select (j ->> 'minutes') || '/' || (j ? 'estimated_cost')::text || '/' || (j ? 'by_provider')::text || '/' || (j ->> 'can_see_cost') from public.zella_voice_usage('${U}7', now() - interval '30 days', now()) j")
[ "$v" = "2.0/false/false/false" ] && ok "a billing admin sees minutes, with no money keys at all" || bad "usage billing: $v"
v=$(srv "select (j ->> 'minutes') || '/' || (j -> 'estimated_cost' ->> 'USD') || '/' || (j ->> 'can_see_cost') from public.zella_voice_usage('${U}1', now() - interval '30 days', now()) j")
[ "$v" = "2.0/0.12/true" ] && ok "the owner sees the estimated cost" || bad "usage owner: $v"
[ "$(srv "select public.zella_voice_usage('${U}5', now(), now() - interval '1 day')")" = "INVALID_WINDOW" ] && ok "a sensible window only" || bad "window"
[ "$(q "select has_function_privilege('authenticated', 'public.zella_provider_rates(uuid)', 'execute')::text || has_function_privilege('anon', 'public.zella_voice_usage(uuid,timestamptz,timestamptz)', 'execute')::text")" = "falsefalse" ] && ok "only the server calls them" || bad "grants"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(state)" = "0" ] && [ "$(q "select count(*) from public.voice_pricing")" = "2" ] && ok "rollback keeps both rates" || bad "final rollback"
finish
