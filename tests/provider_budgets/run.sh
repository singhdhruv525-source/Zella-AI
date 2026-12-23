#!/usr/bin/env bash
# sql/zella_provider_budgets.sql on an ISOLATED copy of production (made up people only), never production (QA-1).
# Checks: only the two owners set, remove and read budgets, input checks, audited with the old and the new row; this
# month's spend adds the typed bill and the Vapi voice estimate in the same currency; the check raises a warning at 80%
# and an urgent alert at 100%, once per service, month and level; six months of history; grants; applies twice; the
# rollback drops exactly the five functions and keeps the budgets, twice; drift refused both ways.
#   tests/provider_budgets/run.sh            all of it
#   BEFORE=1 tests/provider_budgets/run.sh   the behaviour checks without the file (they must fail)
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"; DB=${DB:-zt_provider_budgets_$$}
. "$REPO/tests/lib/own_state.sh" zella_provider_budgets   # applied (sql/MANIFEST): the state before it, then production now
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1"; }
srv() { "${P[@]}" -c "set client_min_messages = warning" -c "set role service_role" -c "$1" 2>&1 | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | head -1; }
one() { q "$1" | tail -1; }
finish() { echo "$passes passed, $fails failed"; [ "$fails" = 0 ]; }
# the file it builds on (not applied anywhere yet either)
"${P[@]}" -f "$REPO/sql/zella_provider_checks_more.sql" > /dev/null 2>&1 || { echo "FAIL needs sql/zella_provider_checks_more.sql"; exit 1; }
U=cc000000-0000-0000-0000-00000000000
q "insert into auth.users (id, email, invited_at) values ('${U}1','owner@budgets.test',now()), ('${U}2','partner@budgets.test',now()),
     ('${U}5','readonly@budgets.test',now()), ('${U}7','billing@budgets.test',now());
   insert into public.platform_admins (user_id, role, is_active) values ('${U}1','zella_owner',true), ('${U}2','read_only_admin',true),
     ('${U}5','read_only_admin',true), ('${U}7','billing_admin',true)" > /dev/null || { echo "FAIL fixtures"; exit 1; }
[ "$(srv "select public.zella_platform_partner_set('${U}1', '${U}2', 'Test partner')" | grep -c -E '^[A-Z_]+$')" = 0 ] || { echo "FAIL partner"; exit 1; }
# a Vapi price and one 10 minute AI call this month: a $1.00 voice estimate (made up business)
B=$(q "insert into public.businesses (name, industry_id, onboarding_status) values ('Example Budget Plumbing', (select id from public.industries where launch_state = 'launched' order by id limit 1), 'active') returning id" | head -1)
q "insert into public.voice_pricing (provider, unit_cost, currency, billing_increment_seconds, effective_from) values ('vapi', 0.10, 'USD', 60, now() - interval '400 days');
   insert into public.calls (business_id, direction, status, started_at, duration_seconds, ai_handled)
   values ('$B', 'inbound', 'completed', date_trunc('month', now()) + interval '1 minute', 600, true)" > /dev/null || { echo "FAIL call fixture"; exit 1; }
F="$REPO/sql/zella_provider_budgets.sql"; RB="$REPO/sql/rollback/zella_provider_budgets_rollback.sql"
FP="select md5(string_agg(p.oid::regprocedure::text || md5(pg_get_functiondef(p.oid)) || coalesce(array_to_string(p.proacl, ','), ''), ',' order by p.oid::regprocedure::text)) from pg_proc p where p.pronamespace = 'public'::regnamespace"
MONTH=$(one "select to_char(date_trunc('month', now()), 'YYYY-MM-DD')"); YM=${MONTH:0:7}

checks() {
  setb() { srv "select public.zella_provider_budget_set('$1', '$2', $3, 'USD')${4:-->> 'monthly_cents'}"; }
  [ "$(setb "${U}7" vapi 1000)" = APPROVER_REQUIRED ] && ok "a billing admin can't set a budget" || bad "billing set"
  [ "$(setb "${U}5" vapi 1000)" = APPROVER_REQUIRED ] && ok "nor a read only admin" || bad "read only set"
  [ "$(setb "${U}1" acme 1000)" = INVALID_PROVIDER ] && ok "only a known service" || bad "provider"
  [ "$(setb "${U}1" vapi -1)" = INVALID_AMOUNT ] && ok "no negative budget" || bad "negative"
  [ "$(setb "${U}1" vapi 100000001)" = INVALID_AMOUNT ] && ok "at most \$1,000,000" || bad "too big"
  [ "$(srv "select public.zella_provider_budget_set('${U}1', 'vapi', 1, 'JPY')")" = INVALID_CURRENCY ] && ok "a price currency only" || bad "currency"
  [ "$(setb "${U}1" vapi 1000)" = 1000 ] && ok "the owner sets a budget" || bad "owner set"
  [ "$(setb "${U}2" vapi 120)" = 120 ] && ok "the partner changes it" || bad "partner set"
  [ "$(setb "${U}1" resend 5000)" = 5000 ] && ok "another service's budget" || bad "resend"
  [ "$(setb "${U}1" n8n 3000)" = 3000 ] && ok "a third" || bad "n8n"
  [ "$(srv "select public.zella_provider_budget_set('${U}1', 'n8n', null) ->> 'removed'")" = true ] && ok "null removes a budget" || bad "remove"
  a=$(one "select count(*) filter (where action = 'billing.provider_budget_set') || '/' || count(*) filter (where action = 'billing.provider_budget_removed')
    || '/' || count(*) filter (where action = 'billing.provider_budget_set' and (old_data ->> 'monthly_cents') = '1000' and (new_data ->> 'monthly_cents') = '120')
    from public.audit_logs where action like 'billing.provider_budget_%'")
  [ "$a" = "4/1/1" ] && ok "each change audited with the old and the new row" || bad "audit: $a"
  # this month: Resend's typed bill $40 of a $50 budget (80%), Vapi's $1.00 voice estimate of a $1.20 budget (83%)
  srv "select public.zella_provider_bill_set('${U}1', 'resend', '$MONTH', 4000, 'USD', null)" > /dev/null
  s=$(srv "select string_agg((x ->> 'provider') || '=' || (x ->> 'cents'), ',' order by x ->> 'provider') from jsonb_array_elements(public.zella_provider_month_spend('$MONTH')) x")
  [ "$s" = "resend=4000,vapi=100" ] && ok "this month's spend adds typed bills and the Vapi voice estimate" || bad "spend: $s"
  r=$(srv "select string_agg((x ->> 'provider') || '=' || (x ->> 'spent_cents') || '/' || (x ->> 'used_percent'), ',' order by x ->> 'provider') from jsonb_array_elements(public.zella_provider_budgets('${U}2') -> 'rows') x")
  [ "$r" = "resend=4000/80,vapi=100/83" ] && ok "the partner reads budgets with the spend and share used" || bad "budgets: $r"
  [ "$(srv "select public.zella_provider_budgets('${U}5')")" = APPROVER_REQUIRED ] && ok "a read only admin can't read them" || bad "read only read"
  c=$(srv "select string_agg((x ->> 'provider') || ':' || (x ->> 'level'), ',' order by x ->> 'provider') from jsonb_array_elements(public.zella_provider_budget_check()) x")
  [ "$c" = "resend:80,vapi:80" ] && ok "the check warns at 80%" || bad "check 80: $c"
  srv "select public.zella_provider_budget_check()" > /dev/null
  w=$(one "select count(*) || '/' || max(occurrences) || '/' || min(severity) from public.platform_alerts where kind = 'provider_budget'")
  [ "$w" = "2/2/warning" ] && ok "one open warning per service, raised again not doubled" || bad "warnings: $w"
  srv "select public.zella_provider_bill_set('${U}1', 'resend', '$MONTH', 6000, 'USD', null)" > /dev/null
  c=$(srv "select string_agg((x ->> 'provider') || ':' || (x ->> 'level'), ',' order by x ->> 'provider') from jsonb_array_elements(public.zella_provider_budget_check()) x")
  [ "$c" = "resend:100,vapi:80" ] && ok "over the budget is the 100% level" || bad "check 100: $c"
  u=$(one "select severity || '/' || dedupe_key from public.platform_alerts where kind = 'provider_budget' and dedupe_key like '%:100'")
  [ "$u" = "urgent/provider_budget:resend:$YM:100" ] && ok "an urgent alert, keyed by service, month and level" || bad "urgent: $u"
  h=$(srv "select jsonb_array_length(public.zella_provider_cost_history('${U}1', 6) -> 'months') || '/' || (public.zella_provider_cost_history('${U}1', 6) -> 'months' -> 5 ->> 'month')")
  [ "$h" = "6/$MONTH" ] && ok "six months of costs, this month last" || bad "history: $h"
  [ "$(srv "select public.zella_provider_cost_history('${U}1', 13)")" = INVALID_MONTHS ] && ok "at most 12 months" || bad "13 months"
  [ "$(srv "select public.zella_provider_cost_history('${U}7', 6)")" = APPROVER_REQUIRED ] && ok "a billing admin can't read the history" || bad "history billing"
  g=$(one "select has_function_privilege('authenticated', 'public.zella_provider_budget_set(uuid,text,bigint,text)', 'execute')::text
    || has_function_privilege('authenticated', 'public.zella_provider_budget_check()', 'execute')::text
    || has_function_privilege('anon', 'public.zella_provider_month_spend(date)', 'execute')::text
    || has_table_privilege('authenticated', 'public.provider_budgets', 'select')::text")
  [ "$g" = falsefalsefalsefalse ] && ok "only the server calls them; nobody signed in reads the table" || bad "grants: $g"
}
if [ "${BEFORE:-}" = 1 ]; then checks; echo "$passes passed, $fails failed (before the file: the checks of new behaviour must fail)"; [ "$fails" -gt 0 ]; exit $?; fi
before=$(one "$FP")
if ! zown_now; then
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; finish; exit 1; }
after=$(one "$FP")
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(one "$FP")" = "$after" ] && ok "a second run changes nothing (DB-2)" || bad "second run"
fi
checks
if ! zown_now; then
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(one "$FP")" = "$before" ] && ok "the rollback puts every public function and grant back exactly" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
[ "$(one "select count(*) from public.provider_budgets")" = 2 ] && ok "the rollback keeps the budgets (DB-4)" || bad "budgets kept"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(one "$FP")" = "$before" ] && ok "the rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(one "$FP")" = "$after" ] && ok "applies again after the rollback" || bad "re-apply"
"${P[@]}" -c "create or replace function public.zella_provider_budget_check() returns jsonb language sql as 'select ''[]''::jsonb'" > /dev/null
drift=$(one "$FP")
[ "$(q "$(cat "$RB")" 2>&1 | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | grep -m1 -E '^[A-Z_]+$')" = ROLLBACK_DRIFT ] && [ "$(one "$FP")" = "$drift" ] \
  && ok "the rollback refuses a changed function (ROLLBACK_DRIFT), nothing changed" || bad "rollback drift"
[ "$(q "$(cat "$F")" 2>&1 | sed -E 's/^ERROR: +([A-Z_]+).*/\1/' | grep -m1 -E '^[A-Z_]+$')" = VERSION_MISMATCH ] && [ "$(one "$FP")" = "$drift" ] \
  && ok "the file refuses a changed function (VERSION_MISMATCH), nothing changed" || bad "apply drift"
fi
finish
