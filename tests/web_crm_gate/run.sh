#!/usr/bin/env bash
# sql/zella_web_crm_gate.sql (REQ-MOB-01a, D-278, D-307): zella_web_crm(business) says whether the plan includes the web
# CRM. Saved nova, apex or custom true; saved core, a legacy or an unreadable tier false (WEB_CRM_NOT_IN_PLAN, SEC-9);
# no saved plan true (BIL-8); admins unaffected; members and admins only. On an ISOLATED copy of production just before
# it (tests/lib/build_live.sh --until), then production now; never production (QA-1). Fake rows only.
#   tests/web_crm_gate/run.sh            apply, run again, the rule, roll back exactly, twice, apply again, drift refused
#   BEFORE=1 tests/web_crm_gate/run.sh   the rule's checks without the file (every one must fail)
set -uo pipefail
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}; DB=${ZTEST_DB:-zt_web_crm_gate_$$}
. "$REPO/tests/lib/own_state.sh" zella_web_crm_gate   # applied (sql/MANIFEST): the state before it, then production now
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
# this run's own copy goes on every exit; a name passed in (ZTEST_DB) is kept, as before
[ -n "${ZTEST_DB:-}" ] || trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists $DB with (force)" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
q() { "${P[@]}" -c "$1" 2>&1 | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\|NOTICE\|QUERY\)' | grep -v '^$' | tail -1; }
passes=0; fails=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_web_crm_gate.sql"; RB="$REPO/sql/rollback/zella_web_crm_gate_rollback.sql"
FP="select md5(string_agg(p.oid::regprocedure::text || md5(pg_get_functiondef(p.oid)) || coalesce(array_to_string(p.proacl, ','), ''), ',' order by p.oid::regprocedure::text)) from pg_proc p where p.pronamespace = 'public'::regnamespace"

# ---- fake businesses and people (made before the file: they are data, the file changes none)
mk() { q "insert into public.businesses (name, onboarding_status) values ('$1', 'active') returning id" | head -1; }
plan() { # business, version, tier, effective_from
  q "insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, minutes, texts, emails, team_seats, phone_numbers, locations, languages, idempotency_key, values_hash, effective_from)
     values ('$1', $2, '$3', 'monthly', 100, 10, 10, 10, 5, 1, 1, array['en'], 'webcrm-key-$1-$2', 'h', $4)" > /dev/null; }
BCORE=$(mk 'Web Core'); BNOVA=$(mk 'Web Nova'); BAPEX=$(mk 'Web Apex'); BCUST=$(mk 'Web Custom'); BNONE=$(mk 'Web None')
BUNK=$(mk 'Web Unknown'); BPRO=$(mk 'Web Pro'); BUP=$(mk 'Web Upgrade'); BDOWN=$(mk 'Web Downgrade')
plan "$BCORE" 1 core "now() - interval '1 day'"; plan "$BNOVA" 1 nova "now() - interval '1 day'"
plan "$BAPEX" 1 apex "now() - interval '1 day'"; plan "$BCUST" 1 custom "now() - interval '1 day'"
plan "$BPRO" 1 pro "now() - interval '1 day'"
plan "$BUP" 1 core "now() - interval '10 days'"; plan "$BUP" 2 nova "now() - interval '1 hour'"
plan "$BDOWN" 1 nova "now() - interval '10 days'"; plan "$BDOWN" 2 core "now() + interval '20 days'"
# a tier that can't be read: the table's check would refuse it, so it is let in for this one fake row only
q "alter table public.business_plans drop constraint business_plans_tier_check" > /dev/null
plan "$BUNK" 1 "Nova " "now() - interval '1 day'"
q "alter table public.business_plans add constraint business_plans_tier_check check (tier = any (array['base','pro','core','nova','apex','custom'])) not valid" > /dev/null
U=d7000000-0000-0000-0000-00000000000
q "insert into auth.users (id, email, invited_at) select ('${U}' || g)::uuid, 'person' || g || '@webcrm.test', now() from generate_series(1, 9) g" > /dev/null
# 1 owns every business; 2 staff of Core; 3 nobody's member; 4 invited (not active) to Nova; 5 zella_owner admin;
# 6 super_admin who is also a Core member; 7 read_only_admin with no permissions
q "insert into public.business_members (business_id, user_id, role, status)
   select b, '${U}1', 'owner', 'active' from unnest(array['$BCORE','$BNOVA','$BAPEX','$BCUST','$BNONE','$BUNK','$BPRO','$BUP','$BDOWN']::uuid[]) b" > /dev/null
q "insert into public.business_members (business_id, user_id, role, status) values ('$BCORE','${U}2','staff','active'),
   ('$BNOVA','${U}4','staff','invited'), ('$BCORE','${U}6','staff','active')" > /dev/null
q "insert into public.platform_admins (user_id, role) values ('${U}5','zella_owner'), ('${U}6','super_admin'), ('${U}7','read_only_admin')" > /dev/null
q "delete from public.platform_role_permissions where role = 'read_only_admin' and permission = 'businesses.view'" > /dev/null
# the fake rows really exist (a refused insert would make the checks below prove nothing)
[ "$(q "select count(*) from public.business_plans where idempotency_key like 'webcrm-key-%'")" = 10 ] \
  && [ "$(q "select count(*) from public.platform_admins where user_id::text like 'd7000000-%' and is_active")" = 3 ] \
  && [ "$(q "select count(*) from public.business_members where user_id::text like 'd7000000-%'")" = 12 ] \
  || { echo "FAIL the fake rows were not all made"; exit 1; }

# as(user or "", business, field): the answer's field, or the refusal's code
as() {
  local claims; [ -n "$1" ] && claims="json_build_object('sub','$1','role','authenticated')::text" || claims="'{\"role\":\"anon\"}'"
  "${P[@]}" -c "begin; select 1 where set_config('request.jwt.claims', $claims, true) is null;
    set local role ${4:-authenticated}; select public.zella_web_crm('$2') ->> '$3'; commit;" 2>&1 \
    | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\|QUERY\)' | grep . | head -1
}
expect() { # description, actual, expected
  [ "$2" = "$3" ] && ok "$1" || bad "$1 (got '$2', expected '$3')"; }
checks() {
  expect "Nova owner: web CRM" "$(as "${U}1" "$BNOVA" web_crm)" true
  expect "Apex owner: web CRM" "$(as "${U}1" "$BAPEX" web_crm)" true
  expect "Custom owner: web CRM" "$(as "${U}1" "$BCUST" web_crm)" true
  expect "Core owner: no web CRM" "$(as "${U}1" "$BCORE" web_crm)" false
  expect "Core owner: the stable code WEB_CRM_NOT_IN_PLAN" "$(as "${U}1" "$BCORE" code)" WEB_CRM_NOT_IN_PLAN
  expect "Nova owner: no code" "$(as "${U}1" "$BNOVA" code)" ""
  expect "Core: the plan named" "$(as "${U}1" "$BCORE" plan)" core
  expect "no saved plan: web CRM (BIL-8)" "$(as "${U}1" "$BNONE" web_crm)" true
  expect "no saved plan: source no_plan" "$(as "${U}1" "$BNONE" source)" no_plan
  expect "an unreadable tier ('Nova '): no web CRM, fails closed (SEC-9)" "$(as "${U}1" "$BUNK" web_crm)" false
  expect "an unreadable tier is named unknown" "$(as "${U}1" "$BUNK" plan)" unknown
  expect "a legacy tier (pro): no web CRM, fails closed" "$(as "${U}1" "$BPRO" web_crm)" false
  expect "Core upgraded to Nova (in force now): web CRM at once" "$(as "${U}1" "$BUP" web_crm)" true
  expect "Nova with a Core version from the period end: web CRM until then" "$(as "${U}1" "$BDOWN" web_crm)" true
  expect "a Core staff member: no web CRM" "$(as "${U}2" "$BCORE" web_crm)" false
  expect "a non member: NOT_ALLOWED" "$(as "${U}3" "$BNOVA" web_crm)" NOT_ALLOWED
  expect "a non member of a Core business: NOT_ALLOWED, never the plan" "$(as "${U}3" "$BCORE" code)" NOT_ALLOWED
  expect "an invited (not active) member: NOT_ALLOWED" "$(as "${U}4" "$BNOVA" web_crm)" NOT_ALLOWED
  expect "a Zella Voice admin (zella_owner) on a Core business: web CRM (unaffected)" "$(as "${U}5" "$BCORE" web_crm)" true
  expect "the admin is told the plan's own answer" "$(as "${U}5" "$BCORE" plan_allows)" false
  expect "the admin's source is admin" "$(as "${U}5" "$BCORE" source)" admin
  expect "an admin who is a Core member (super_admin): web CRM" "$(as "${U}6" "$BCORE" web_crm)" true
  expect "an admin without businesses.view, not a member: NOT_ALLOWED" "$(as "${U}7" "$BNOVA" web_crm)" NOT_ALLOWED
  expect "an admin asking about no business: NOT_FOUND" "$(as "${U}5" "$(uuidgen 2>/dev/null || echo 00000000-0000-0000-0000-0000000000aa)" web_crm)" NOT_FOUND
  expect "no sign-in (anon role): refused, permission denied" "$(as "" "$BNOVA" web_crm anon)" permission
  expect "no sign-in under authenticated: NOT_ALLOWED" "$(as "" "$BNOVA" web_crm)" NOT_ALLOWED
  expect "execute: authenticated only (not public, anon or service_role)" \
    "$(q "select has_function_privilege('anon', 'public.zella_web_crm(uuid)', 'execute')::text || has_function_privilege('service_role', 'public.zella_web_crm(uuid)', 'execute')::text || has_function_privilege('authenticated', 'public.zella_web_crm(uuid)', 'execute')::text")" falsefalsetrue
}
if [ "${BEFORE:-}" = 1 ]; then
  checks; echo "$passes passed, $fails failed (before the file: every check must fail)"; [ $passes -eq 0 ]; exit $?
fi
if zown_now; then checks; echo "$passes passed, $fails failed"; [ $fails = 0 ]; exit; fi   # production now: the rule only
before=$(q "$FP")
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$passes passed, $fails failed"; exit 1; }
after=$(q "$FP"); checks
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(q "$FP")" = "$after" ] && ok "a second run changes nothing (DB-2)" || bad "second run"
[ "$(q "select md5(pg_get_functiondef('public.zella_web_crm(uuid)'::regprocedure))")" = b8236a8c8a7c31b13d89bdfb07f2a7fc ] && ok "md5 b8236a8c8a7c31b13d89bdfb07f2a7fc" || bad "md5"
[ "$(q "select count(*) from pg_proc where oid = 'public.zella_web_crm(uuid)'::regprocedure and provolatile = 's' and prosecdef")" = 1 ] && ok "read only (stable), security definer" || bad "stable"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(q "$FP")" = "$before" ] && ok "the rollback puts every public function back exactly (md5 and grants)" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(q "$FP")" = "$before" ] && ok "the rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(q "$FP")" = "$after" ] && ok "applies again after the rollback" || bad "re-apply"
# drift: a changed function stops both, and nothing changes
"${P[@]}" -c "create or replace function public.zella_web_crm(p_business_id uuid) returns jsonb language sql as \$\$select '{\"web_crm\": true}'::jsonb\$\$" > /dev/null
drift=$(q "$FP")
[ "$(q "$(cat "$RB")")" = ROLLBACK_DRIFT ] && [ "$(q "$FP")" = "$drift" ] && ok "the rollback refuses a changed function (ROLLBACK_DRIFT), nothing changed" || bad "rollback drift"
[ "$(q "$(cat "$F")")" = VERSION_MISMATCH ] && [ "$(q "$FP")" = "$drift" ] && ok "the file refuses a changed function (VERSION_MISMATCH), nothing changed" || bad "apply drift"
r=$("${P[@]}" -c "begin isolation level repeatable read; $(sed -e '/^begin;$/d' "$F")" 2>&1 | grep -o 'ISOLATION_REQUIRED' | head -1)
[ "$r" = ISOLATION_REQUIRED ] && ok "refuses to run above read committed" || bad "isolation: $r"
echo "$passes passed, $fails failed"; [ $fails = 0 ]
