#!/usr/bin/env bash
# No minimum price for a Custom plan (owner, 20 Dec 2026, D-318), sql/zella_custom_no_minimum.sql. BEFORE=1 runs the same
# checks with a file that changes nothing, to show they fail without it.
# Checks: a Custom price below the old floor ($2,499 a month, $24,990 a year) or a setup fee below $1,999 is no longer
# below_from_price; a Core, Nova or Apex price that differs is still locked; a price of 0 is still a red warning; a bad
# price is still an error; the business size minimum (custom_below_minimum) still warns; a saved Custom plan below the
# old floor is no longer a price list difference; refuses repeatable read; applies twice; rollback exact, twice; applies
# again; drift refused both ways. Isolated server only (tests/lib/aiphone_fixtures.sh); never production (QA-1).
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
. "$REPO/tests/lib/own_state.sh" zella_custom_no_minimum   # applied (sql/MANIFEST): the state before it, then production now
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zcnm_$$_$RANDOM}; ZPG_TEMPLATE=${ZPG_TEMPLATE:-zcnm_tpl_$$_$RANDOM}
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"; export ZPG_TEMPLATE
zclaim_check
zella_after_build() { zclaim_record; }
. "$REPO/tests/lib/aiphone_fixtures.sh" zella_ai_texting
[ -n "$ZCLAIM_DB_OID" ] || { zclaim_fail "the database's OID was not recorded"; exit 1; }
F="$REPO/sql/zella_custom_no_minimum.sql"; RB="$REPO/sql/rollback/zella_custom_no_minimum_rollback.sql"
if ! zown_now; then
if [ "${BEFORE:-0}" = 1 ]; then F=$(mktemp); printf 'begin;\ncommit;\n' > "$F"; fi
fi
code() { sed -nE 's/^(psql:[^:]*:[0-9]+: )?ERROR: +([A-Z_]+).*/\2/p' | head -1; }
ferr() { "${P[@]}" -f "$1" 2>&1 | code; }
md() { q "select md5(pg_get_functiondef('public.zella_plan_evaluate_internal(jsonb)'::regprocedure)) || '|' || md5(pg_get_functiondef('public.zella_plan_catalog_differences(business_plans)'::regprocedure))"; }
ORIG="d31217fb126732245ae40889bf38f6cb|4f25b6c88681b37238fbc97c7e854449"; NEW="6ef5d2c8affbaf5f5cb1afba956a4891|088d1e84cd1b24d3a4c129be295214ba"
ev() { # tier, interval, price, setup fee -> the evaluator's answer
  q "select public.zella_plan_evaluate_internal(jsonb_build_object('tier', '$1', 'billing_interval', '$2', 'trial_enabled', false, 'price_cents', $3,
       'setup_fee_cents', $4, 'minutes', 4000, 'texts', 2000, 'emails', 5000, 'team_seats', 12, 'phone_numbers', 2, 'locations', 4, 'languages', jsonb_build_array('en'),
       'business_users', ${5:-12}, 'business_locations', ${6:-4}, 'business_minutes_per_month', 4000, 'custom_reason', 'Large group of salons'))"; }
if ! zown_now; then
[ "$(md)" = "$ORIG" ] && ok "before: production's versions" || bad "start md5 $(md)"
[ "$(PGOPTIONS="-c default_transaction_isolation=repeatable\\ read" "${P[@]}" -f "$REPO/sql/zella_custom_no_minimum.sql" 2>&1 | code)" = ISOLATION_REQUIRED ] && ok "refuses repeatable read" || bad "repeatable read"
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies twice" || bad "second apply"
fi
r=$(ev custom monthly 100000 0)
[ "$(jq -r '.ok' <<< "$r")|$(jq -c '.below_from_price' <<< "$r")" = "true|[]" ] && ok "Custom at \$1,000 a month with no setup fee: allowed, no floor" || bad "custom monthly: $(jq -c '{ok, below_from_price}' <<< "$r")"
r=$(ev custom yearly 500000 0)
[ "$(jq -c '.below_from_price' <<< "$r")" = "[]" ] && ok "Custom yearly below the old floor: allowed" || bad "custom yearly: $(jq -c '.below_from_price' <<< "$r")"
r=$(ev nova monthly 100000 0)
[ "$(jq -c '.locked | sort' <<< "$r")" = '["emails","locations","minutes","phone_numbers","price_cents","setup_fee_cents","team_seats","texts"]' ] && ok "Nova's price is still locked to the price list" || bad "nova locked: $(jq -c '.locked' <<< "$r")"
r=$(ev custom monthly 0 0)
[ "$(jq -r '[.warnings[] | select(.code == "price_zero") | .level] | first' <<< "$r")" = red ] && ok "a price of 0 is still a red warning" || bad "price zero: $(jq -c '.warnings' <<< "$r")"
r=$(q "select public.zella_plan_evaluate_internal('{\"tier\":\"custom\",\"billing_interval\":\"monthly\",\"trial_enabled\":false,\"price_cents\":-5}'::jsonb)")
[ "$(jq -r '.ok' <<< "$r")|$(jq -r '.errors | index("price_cents") != null' <<< "$r")" = "false|true" ] && ok "a negative price is still an error" || bad "negative: $r"
r=$(ev custom monthly 100000 0 2 1)
[ "$(jq -r '[.warnings[] | select(.code == "custom_below_minimum")] | length' <<< "$r")" = 1 ] && ok "the business size minimum still warns" || bad "size minimum: $(jq -c '.warnings' <<< "$r")"
B=cb100000-0000-0000-0000-0000000000a1
q "insert into public.businesses (id, name, industry_id, onboarding_status, phone, timezone) values ('$B', 'No Minimum Test', (select id from public.industries where slug = 'beauty-salon'), 'active', '+15125550401', 'America/Chicago');
   insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, setup_fee_cents, currency, minutes, texts, emails, team_seats, phone_numbers, locations, languages, idempotency_key, values_hash, catalog_version, effective_from)
   values ('$B', 1, 'custom', 'monthly', 100000, 0, 'USD', 4000, 2000, 5000, 12, 2, 4, array['en'], 'plan-nomin-1', md5('x'), (select version from public.pricing_catalog_versions where is_current), now())" > /dev/null || bad "fixture"
[ "$(q "select coalesce(array_to_string(public.zella_plan_catalog_differences(b), ','), '') from public.business_plans b where b.business_id = '$B'")" = "" ] && ok "a saved Custom plan below the old floor is no price list difference" || bad "differences: $(q "select public.zella_plan_catalog_differences(b) from public.business_plans b where b.business_id = '$B'")"
[ "$(md)" = "$NEW" ] && ok "both functions are this file's versions" || bad "md5 $(md)"
if ! zown_now; then
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(md)" = "$ORIG" ] && ok "rollback is exact" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR) $(md)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md)" = "$NEW" ] && ok "applies again" || bad "apply again"
q "do \$\$ begin execute replace(pg_get_functiondef('public.zella_plan_catalog_differences(business_plans)'::regprocedure), 'return d;
end', 'return d; -- changed
end'); end \$\$" > /dev/null
[ "$(ferr "$RB")" = ROLLBACK_DRIFT ] && ok "rollback refuses a changed function" || bad "rollback drift"
[ "$(ferr "$REPO/sql/zella_custom_no_minimum.sql")" = VERSION_MISMATCH ] && ok "apply refuses a changed function" || bad "apply drift"
fi
finish
