#!/usr/bin/env bash
# sql/zella_plan_step_next_steps.sql (Create Business, the Plan and pricing step, step 2) on an ISOLATED copy of
# production's structure (never production; QA-1). Test data only (SEC-4). Nothing is changed by the function.
# Checks:
#   - before the file, there is no read of what each plan sets for the later steps (must fail);
#   - after it, the read gives each plan's numbers, locations, users, AI voices, recordings and packs exactly from the
#     current price list (v11): Core's recordings and Win back pack are priced, Nova keeps recordings 30 days, Apex has
#     unlimited users and AI call back, Core can't add a location and adds at most 2 numbers; unlimited automation runs
#     are said, never left out;
#   - only a signed in admin with billing.view may read it (NOT_ALLOWED for one without, and for anyone signed out);
#   - a price list change shows at once (nothing is copied); with no current price list it says so;
#   - applies twice; a function of the same name that isn't this file's is refused (VERSION_MISMATCH); the rollback
#     drops it, runs twice, and refuses (ROLLBACK_DRIFT) if it was changed after this file.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
ZSFX="$$_$RANDOM"; DB=${DB:-zpns_$ZSFX}
. "$REPO/tests/lib/own_state.sh" zella_plan_step_next_steps   # applied (sql/MANIFEST): the state before it, then production now
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zpns_tpl_$ZSFX}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
zclaim_build ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build"; ZCLAIM_STATUS=1; exit 1; }
FILE="$REPO/sql/zella_plan_step_next_steps.sql"; RB="$REPO/sql/rollback/zella_plan_step_next_steps_rollback.sql"
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
chk() { if [ "$2" = "$3" ]; then ok "$1"; else bad "$1 (got '$2', want '$3')"; fi; }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1" 2>&1; }
CV=$(q "select version from public.pricing_catalog_versions where is_current" | tail -1)   # the current price list: v11 when the file was applied, production's own today
code() { sed -E 's/^(psql:[^ ]* )?ERROR: +([A-Za-z_]+).*/\2/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\|{"role"\|{"sub"\)' | grep . | head -1; }
U=e9700000-0000-4000-8000-00000000000
q "insert into auth.users (id, email, invited_at) values ('${U}1', 'billing@planstep.test', now()), ('${U}2', 'support@planstep.test', now());
   insert into public.platform_admins (user_id, role) values ('${U}1', 'zella_owner'), ('${U}2', 'support_admin') on conflict do nothing;
   delete from public.platform_role_permissions where role = 'support_admin';
   insert into public.platform_role_permissions (role, permission) values ('support_admin', 'businesses.view')" > /dev/null || { echo "FAIL users"; ZCLAIM_STATUS=1; exit 1; }
as() {   # user number ("" for signed out), sql: the value, or the error's code
  local claims="json_build_object('role', 'anon')::text"
  [ -n "$1" ] && claims="json_build_object('sub', '${U}$1', 'role', 'authenticated', 'aal', 'aal2')::text"
  local out; out=$("${P[@]}" -c "begin; select set_config('request.jwt.claims', $claims, true); set local role $([ -n "$1" ] && echo authenticated || echo anon); $2; commit;" 2>&1)
  if [[ "$out" == *ERROR* ]]; then echo "$out" | code; else echo "$out" | grep -v '^{"\(sub\|role\)"' | tail -1; fi; }
R="select public.zella_plan_step_next_steps()"
j() { as 1 "select ($R) #>> '$1'"; }

# before the file: no read (must fail)
zown_now || chk "before: the read of what each plan sets is missing" "$(as 1 "$R")" "function"
if ! zown_now; then
o=$("${P[@]}" -f "$FILE" 2>&1); [[ "$o" != *ERROR* ]] && ok "applies" || bad "apply: $o"
o=$("${P[@]}" -f "$FILE" 2>&1); [[ "$o" != *ERROR* ]] && ok "applies twice" || bad "apply twice: $o"
fi

chk "the price list it read" "$(j '{catalog_version}')" "$CV"
chk "Core: 1 number, 1 location, 2 users, 2 AI voices, 2 calls at once, 1,000 automation runs" \
  "$(j '{plans,core,phone_numbers}') $(j '{plans,core,locations}') $(j '{plans,core,users}') $(j '{plans,core,ai_voices}') $(j '{plans,core,concurrent_calls}') $(j '{plans,core,automation_runs}')" "1 1 2 2 2 1000"
chk "Core: recordings \$19 a month, no extra location, an extra number \$15" \
  "$(j '{plans,core,recordings,availability}') $(j '{plans,core,recordings,price_cents}') $(j '{plans,core,extra_location,availability}') $(j '{plans,core,extra_phone_number,price_cents}')" "price 1900 not_available 1500"
chk "Core: Win back and recall is a \$29 add on, AI call back isn't available" \
  "$(as 1 "select string_agg((p ->> 'inclusion') || ':' || coalesce(p ->> 'price_cents', '-'), ',') from jsonb_array_elements(($R) #> '{plans,core,packs}') p where p ->> 'code' in ('win_back_recall', 'ai_call_back')")" "add_on:2900,not_available:-"
chk "Nova: recordings included, kept 30 days; Win back included" \
  "$(j '{plans,nova,recordings,availability}') $(j '{plans,nova,recordings,retention_days}') $(as 1 "select p ->> 'inclusion' from jsonb_array_elements(($R) #> '{plans,nova,packs}') p where p ->> 'code' = 'win_back_recall'")" "included 30 included"
chk "Apex: 3 numbers, 3 locations, unlimited users (null), 12 voices, AI call back included" \
  "$(j '{plans,apex,phone_numbers}') $(j '{plans,apex,locations}') $(as 1 "select coalesce(($R) #>> '{plans,apex,users}', 'null')") $(j '{plans,apex,ai_voices}') $(as 1 "select p ->> 'inclusion' from jsonb_array_elements(($R) #> '{plans,apex,packs}') p where p ->> 'code' = 'ai_call_back'")" "3 3 null 12 included"
# CodeAnt on #848 (sql:74-76): an extra's most a business may add comes with its price (Core: up to 2 more numbers)
chk "Core: an extra number is \$15, up to 2 more; Custom's has no stated most" \
  "$(j '{plans,core,extra_phone_number,max_quantity}') $(as 1 "select coalesce(($R) #>> '{plans,custom,extra_phone_number,max_quantity}', 'null')")" "2 null"
chk "Custom: recordings kept 365 days" "$(j '{plans,custom,recordings,retention_days}')" "365"
chk "an industry pack on Nova is for the business's own industry, \$19 otherwise" \
  "$(as 1 "select (p ->> 'inclusion') || ':' || (p ->> 'price_cents') from jsonb_array_elements(($R) #> '{plans,nova,packs}') p where p ->> 'code' = 'industry_events'")" "if_own_industry:1900"
# CodeAnt on #848 (4992280390): a pack with no row for a plan is still listed, with no inclusion, so the page never
# counts "every industry pack" from the packs that happen to have rows
q "set session_replication_role = replica; create table zt_pack_row as select * from public.pricing_automation_pack_plans kp
     where kp.catalog_version = '$CV' and kp.plan_code = 'plan_apex' and kp.pack_code = 'industry_events';
   delete from public.pricing_automation_pack_plans kp using zt_pack_row z
    where kp.catalog_version = z.catalog_version and kp.plan_code = z.plan_code and kp.pack_code = z.pack_code" > /dev/null || bad "pack row out"
chk "the pack's row is out for the check" "$(q "select count(*) from public.pricing_automation_pack_plans where catalog_version = '$CV' and plan_code = 'plan_apex' and pack_code = 'industry_events'")" "0"
chk "a pack with no row for the plan is listed with no inclusion" \
  "$(as 1 "select coalesce(p ->> 'inclusion', 'none') from jsonb_array_elements(($R) #> '{plans,apex,packs}') p where p ->> 'code' = 'industry_events'")" "none"
q "set session_replication_role = replica; insert into public.pricing_automation_pack_plans select * from zt_pack_row; drop table zt_pack_row" > /dev/null || bad "pack row back"
chk "an admin without billing.view: NOT_ALLOWED" "$(as 2 "$R")" "NOT_ALLOWED"
chk "signed out: refused (no execute right)" "$(as "" "$R")" "permission"
q "set session_replication_role = replica; update public.pricing_plan_limits set value = 7 where catalog_version = '$CV' and plan_code = 'plan_core' and limit_key = 'ai_voices'" > /dev/null
chk "a price list change shows at once" "$(j '{plans,core,ai_voices}')" "7"
q "set session_replication_role = replica; update public.pricing_plan_limits set value = 2 where catalog_version = '$CV' and plan_code = 'plan_core' and limit_key = 'ai_voices'" > /dev/null
# CodeAnt on #848 (sql:70): a plan whose automation runs are unlimited says so, never a missing allowance
chk "limited automation runs aren't unlimited" "$(j '{plans,core,automation_runs_unlimited}')" "false"
# CodeAnt on #848 (nextSteps.js:32): unlimited users say so; a plan with no users limit row is unstated, never unlimited
chk "Apex's users are unlimited, Core's aren't" "$(j '{plans,apex,users_unlimited}') $(j '{plans,core,users_unlimited}')" "true false"
q "set session_replication_role = replica; delete from public.pricing_plan_limits where catalog_version = '$CV' and plan_code = 'plan_nova' and limit_key = 'users'" > /dev/null
chk "no users limit row: users null and not unlimited" "$(as 1 "select coalesce(($R) #>> '{plans,nova,users}', 'null')") $(j '{plans,nova,users_unlimited}')" "null false"
q "set session_replication_role = replica; insert into public.pricing_plan_limits (catalog_version, plan_code, limit_key, value, unlimited) values ('$CV', 'plan_nova', 'users', 5, false)" > /dev/null
q "set session_replication_role = replica; update public.pricing_plan_limits set value = null, unlimited = true where catalog_version = '$CV' and plan_code = 'plan_apex' and limit_key = 'automation_runs'" > /dev/null
chk "unlimited automation runs say so" "$(as 1 "select coalesce(($R) #>> '{plans,apex,automation_runs}', 'null')") $(j '{plans,apex,automation_runs_unlimited}')" "null true"
q "set session_replication_role = replica; update public.pricing_plan_limits set value = 6000, unlimited = false where catalog_version = '$CV' and plan_code = 'plan_apex' and limit_key = 'automation_runs'" > /dev/null
q "set session_replication_role = replica; update public.pricing_catalog_versions set is_current = false, status = 'superseded', superseded_at = now() where version = '$CV'" > /dev/null
chk "no current price list: says so" "$(as 1 "select ($R)::text")" '{"plans": {}, "catalog_version": null}'
q "set session_replication_role = replica; update public.pricing_catalog_versions set is_current = true, status = 'published', superseded_at = null where version = '$CV'" > /dev/null
chk "the read can't write (stable, read only)" "$(q "select provolatile from pg_proc where oid = 'public.zella_plan_step_next_steps()'::regprocedure")" "s"

# rollback
if ! zown_now; then
o=$("${P[@]}" -f "$RB" 2>&1); [[ "$o" != *ERROR* ]] && ok "rollback runs" || bad "rollback: $o"
chk "rollback drops the function" "$(q "select to_regprocedure('public.zella_plan_step_next_steps()') is null")" "t"
o=$("${P[@]}" -f "$RB" 2>&1); [[ "$o" != *ERROR* ]] && ok "rollback runs twice" || bad "rollback twice: $o"
q "create function public.zella_plan_step_next_steps() returns jsonb language sql as \$\$ select '{}'::jsonb \$\$" > /dev/null
chk "a function of the same name that isn't this file's: VERSION_MISMATCH" "$("${P[@]}" -f "$FILE" 2>&1 | code)" "VERSION_MISMATCH"
chk "rollback refuses a function changed after this file" "$("${P[@]}" -f "$RB" 2>&1 | code)" "ROLLBACK_DRIFT"
fi
q "drop function public.zella_plan_step_next_steps()" > /dev/null

echo "plan_step_next_steps: $fails failed"
[ "$fails" = 0 ] || ZCLAIM_STATUS=1
exit $ZCLAIM_STATUS
