#!/bin/bash
# A business's add-ons (sql/zella_business_addons.sql, owner decision O7): the table and its row security, the rules
# (plan availability, quantity limits, Core's automation and minute-pack caps, no extra locations, AI call-back never an
# add-on, packs one-off), the quote math (integer cents, the discount on the plan fee only, above 10% waiting for
# approval), the two saves with idempotency and audit rows, stops at the period end, an upgrade stopping included
# add-ons, going live, who may do what across businesses, and the exact rollback. Isolated server only
# (tests/lib/build_live.sh); never production (QA-1). Fake businesses and people only (SEC-4). Nothing calls Stripe.
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZT_DB:-zella_addbe}
"$REPO/tests/lib/build_live.sh" $DB || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1"; }
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_business_addons.sql"; RB="$REPO/sql/rollback/zella_business_addons_rollback.sql"
for f in zella_admin_plans_page zella_pricing_v11; do
  "${P[@]}" -f "$REPO/sql/$f.sql" > /dev/null 2>&1 || { echo "FAIL $f.sql (needed first)"; exit 1; }
done

FP=$(grep -v '^--' "$REPO/sql/live/fingerprint.sql" | tr -d ';')
snapshot() { q "select md5(string_agg(x, '|' order by x)) from (
    select grp || hash || items as x from ($FP) f
    union all select md5(pg_get_functiondef(p.oid)) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public'
    union all select p.oid::regprocedure::text || coalesce(array_to_string(p.proacl, ','), '') from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public'
    union all select relname || coalesce(array_to_string(relacl, ','), '') from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and relkind = 'r'
    union all select tgname || tgrelid::regclass::text from pg_trigger where not tgisinternal
    union all select polname || polrelid::regclass::text from pg_policy) s" 2>&1 | tail -1; }
tables() { q "select count(*) from pg_tables where schemaname = 'public' and tablename in ('business_addons', 'business_addon_requests')"; }

# ---- apply, again, roll back, again, apply again; the rollback restores everything exactly (DB-2, DB-4)
BEFORE=$(snapshot)
[ "$(tables)" = 0 ] || bad "a clean database to start with"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(tables)" = 2 ] && ok "applies (two tables)" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
AFTER=$(snapshot)
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(snapshot)" = "$AFTER" ] && ok "applies again with no change (safe to run twice)" || bad "second apply"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(tables)" = 0 ] && [ "$(snapshot)" = "$BEFORE" ] && ok "rollback restores everything exactly: tables, functions, triggers, policy, grants" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(snapshot)" = "$BEFORE" ] && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(snapshot)" = "$AFTER" ] && ok "applies again after the rollback, to the same state" || bad "re-apply"

SD=$(q "select string_agg(p.proname || ':' || p.prosecdef || ':' || coalesce(array_to_string(p.proconfig, ','), '-'), ';' order by p.proname) from pg_proc p
        where proname in ('zella_admin_addons_quote','zella_admin_setup_save_addons','zella_admin_business_addons_set','zella_addons_quote_build',
                          'zella_addons_check','zella_business_addons_plan_trg','zella_business_addons_live_trg')")
[ "$(echo "$SD" | tr ';' '\n' | grep -vc ':true:search_path=public')" = 0 ] && [ "$(echo "$SD" | tr ';' '\n' | wc -l)" = 7 ] \
  && ok "every privileged function is security definer with a pinned search_path (SEC-5)" || bad "definer: $SD"
RLS=$(q "select string_agg(relname || '=' || relrowsecurity, ',' order by relname) from pg_class where relname in ('business_addons','business_addon_requests') and relkind = 'r'")
GR=$(q "select string_agg(table_name || ':' || grantee || ':' || privilege_type, ',' order by table_name, grantee, privilege_type) from information_schema.role_table_grants
        where table_schema = 'public' and table_name in ('business_addons','business_addon_requests') and grantee in ('anon','authenticated','PUBLIC')")
[ "$RLS|$GR" = "business_addon_requests=true,business_addons=true|business_addons:authenticated:SELECT" ] \
  && ok "row security on both tables; signed in users may only select add-on rows (the policy decides which), never the requests (TEN-2, SEC-8)" || bad "rls/grants: $RLS|$GR"
PRIV=$(q "select string_agg(r || '=' || has_function_privilege(r, f, 'execute')::text, ',' order by r, f) from unnest(array['anon','authenticated']) r,
  unnest(array['public.zella_admin_addons_quote(uuid,jsonb)','public.zella_admin_business_addons_set(uuid,jsonb,text,text)','public.zella_admin_setup_save_addons(uuid,jsonb,text)',
               'public.zella_addons_check(text,text,jsonb,text[],boolean)','public.zella_addons_quote_build(uuid,jsonb,text)','public.zella_business_addons_settle(uuid)']) f")
[ "$PRIV" = "anon=false,anon=false,anon=false,anon=false,anon=false,anon=false,authenticated=false,authenticated=false,authenticated=true,authenticated=true,authenticated=true,authenticated=false" ] \
  && ok "signed out callers run nothing; the helpers are server only; the three admin calls check inside (SEC-6, SEC-7)" || bad "execute: $PRIV"
[ "$(q "select count(*) from information_schema.columns where table_name = 'business_addons' and column_name ~ '(price|cents|amount)'")" = 0 ] \
  && ok "no price is stored on a business's add-on: every price is read from the catalog version (O4)" || bad "a price column exists"
FK=$(q "select pg_get_constraintdef(oid) from pg_constraint where conrelid = 'public.business_addons'::regclass and contype = 'f' and pg_get_constraintdef(oid) like '%pricing_addons%'")
[ "$FK" = "FOREIGN KEY (catalog_version, addon_code) REFERENCES pricing_addons(catalog_version, addon_code)" ] && ok "an add-on row names a catalog add-on by its composite key" || bad "fk: $FK"

# ---- people and businesses
U=c8000000-0000-0000-0000-00000000000
q "insert into auth.users (id, email, invited_at) values ('${U}1','owner@addons.test',now()), ('${U}2','support@addons.test',now()),
   ('${U}3','bizowner@addons.test',now()), ('${U}4','someone@addons.test',now()), ('${U}5','reader@addons.test',now()), ('${U}6','billing@addons.test',now()),
   ('${U}7','staff@addons.test',now()), ('${U}8','otherowner@addons.test',now())" > /dev/null
q "insert into public.platform_admins (user_id, role) values ('${U}1','zella_owner'), ('${U}2','support_admin'), ('${U}5','read_only_admin'), ('${U}6','billing_admin')" > /dev/null
q "delete from public.platform_role_permissions where role in ('support_admin','read_only_admin','billing_admin');
   insert into public.platform_role_permissions (role, permission) values ('support_admin','businesses.view'), ('read_only_admin','billing.view'),
     ('billing_admin','billing.view'), ('billing_admin','billing.manage')" > /dev/null
mk() { q "insert into public.businesses (name, onboarding_status) values ('$1', '${2:-business_info}') returning id" | head -1; }
plan() { # business tier price setup [interval]
  q "insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, setup_fee_cents, minutes, texts, emails, team_seats,
     phone_numbers, locations, languages, idempotency_key, values_hash, created_by)
     values ('$1', coalesce((select max(version) from public.business_plans where business_id = '$1'), 0) + 1, '$2', '${5:-monthly}', $3, $4, 200, 400, 1000, 2, 1, 1,
             array['en'], 'addons-plan-' || md5(random()::text), 'h', '${U}1')" > /dev/null; }
BA=$(mk 'Test Core Salon'); plan "$BA" core 23900 19900
BB=$(mk 'Test Nova Clinic'); plan "$BB" nova 49900 34900
BX=$(mk 'Test Apex Group'); plan "$BX" apex 109900 79900
BC=$(mk 'Test Custom Group'); plan "$BC" custom 249900 199900
BN=$(mk 'Test No Plan Co')
BO=$(mk 'Test Old Base Co'); plan "$BO" base 9900 500
BL=$(mk 'Test Live Plumbing' active); plan "$BL" nova 49900 34900
BZ=$(mk 'Test Closed Co'); plan "$BZ" core 23900 19900; q "update public.businesses set cancelled_at = now() where id = '$BZ'" > /dev/null
q "insert into public.business_members (business_id, user_id, role, status) values ('$BA','${U}3','owner','active'), ('$BA','${U}7','staff','active'), ('$BB','${U}8','owner','active')" > /dev/null

# as <user digit> <sql> [aal]: runs as that signed in person; prints the first line, or the error code
as() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '${U}$1', 'role', 'authenticated', 'aal', '${3:-aal2}')::text, true);
  set local role authenticated; $2; commit;" 2>&1 | grep -v '^{"sub"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | head -1; }
items() { local out="" x; for x in "$@"; do out="$out,{\"code\":\"${x%%=*}\",\"quantity\":${x##*=}}"; done; echo "[${out#,}]"; }
setup() { local b=$1 k=$2; shift 2; as 6 "select public.zella_admin_setup_save_addons('$b', '$(items "$@")'::jsonb, '$k')"; }
setr() { local b=$1 k=$2; shift 2; as 6 "select public.zella_admin_business_addons_set('$b', '$(items "$@")'::jsonb, 'The owner asked by phone', '$k')"; }
draft() { local b=$1; shift; as 5 "select public.zella_admin_addons_quote('$b', '$(items "$@")'::jsonb)"; }
quote() { as 5 "select public.zella_admin_addons_quote('$1')"; }
rows() { q "select coalesce(string_agg(addon_code || ':' || quantity || ':' || status || coalesce(':' || quantity_after_stop, ''), ',' order by addon_code, status), '-') from public.business_addons where business_id = '$1' and status <> 'stopped'"; }
audits() { q "select count(*) from public.audit_logs where business_id = '$1' and action = '$2'"; }

# ---- who may do what (NOT_ALLOWED and MFA_REQUIRED come first)
for who in 4 3 2; do [ "$(as $who "select public.zella_admin_addons_quote('$BA')")" = NOT_ALLOWED ] || bad "quote by user $who"; done \
  && ok "quote refused to a non admin, the business's own owner and an admin without billing.view"
[ "$(as 5 "select public.zella_admin_addons_quote('$BA')" aal1)" = MFA_REQUIRED ] && ok "quote needs a two step sign in" || bad "quote aal1"
[ "$(as 5 "select public.zella_admin_setup_save_addons('$BA', '[]'::jsonb, 'addons-role-01')")" = NOT_ALLOWED ] \
  && [ "$(as 5 "select public.zella_admin_business_addons_set('$BL', '[{\"code\":\"extra_user\",\"quantity\":1}]'::jsonb, 'The owner asked', 'addons-role-02')")" = NOT_ALLOWED ] \
  && ok "both saves refused with billing.view only (they need billing.manage)" || bad "view-only save"
[ "$(as 6 "select public.zella_admin_setup_save_addons('$BA', '[]'::jsonb, 'addons-role-03')" aal1)" = MFA_REQUIRED ] \
  && [ "$(as 6 "select public.zella_admin_business_addons_set('$BL', '[{\"code\":\"extra_user\",\"quantity\":1}]'::jsonb, 'The owner asked', 'addons-role-04')" aal1)" = MFA_REQUIRED ] \
  && ok "both saves need a two step sign in" || bad "save aal1"
[ "$(as 3 "select public.zella_admin_setup_save_addons('$BA', '[]'::jsonb, 'addons-role-05')")" = NOT_ALLOWED ] && [ "$(as 8 "select public.zella_admin_business_addons_set('$BA', '[{\"code\":\"extra_user\",\"quantity\":1}]'::jsonb, 'The owner asked', 'addons-role-06')")" = NOT_ALLOWED ] \
  && ok "a business's own owner, and another business's owner, can't save add-ons through the admin calls" || bad "member save"
[ "$(as 4 "select public.zella_business_addons_lines('$BA')")" = permission ] && [ "$(as 4 "select public.zella_addons_quote_build('$BA', '[]', 'saved')")" = permission ] \
  && ok "the internal helpers can't be called by a signed in user" || bad "helper callable"
[ "$(as 3 "insert into public.business_addons (business_id, catalog_version, addon_code, quantity, status) values ('$BA', 'v11', 'extra_user', 1, 'chosen')")" = permission ] \
  && ok "nobody writes add-on rows directly: only through the audited functions" || bad "direct insert"
[ "$(as 6 "select public.zella_admin_addons_quote('c8000000-0000-0000-0000-0000000000ff')")" = NOT_FOUND ] && ok "an unknown business is NOT_FOUND" || bad "unknown business"
[ "$(quote "$BN")" = PLAN_REQUIRED ] && [ "$(setup "$BN" addons-noplan-01 extra_user=1)" = PLAN_REQUIRED ] && ok "no saved plan: PLAN_REQUIRED (the Add ons step comes after the plan step)" || bad "no plan"
[ "$(quote "$BO")" = PLAN_NOT_IN_CATALOG ] && [ "$(setup "$BO" addons-old-01 extra_user=1)" = PLAN_NOT_IN_CATALOG ] && ok "a plan on an old tier (base, pro): PLAN_NOT_IN_CATALOG" || bad "old tier"

# ---- input (SEC-13)
for bad_in in '{"code":"extra_user"}' '[{"code":"extra_user","quantity":1,"price_cents":100}]' '[{"code":"extra_user","quantity":1.5}]' '[{"code":"extra_user","quantity":"1"}]' \
              '[{"code":"extra_user","quantity":1},{"code":"extra_user","quantity":2}]' '[{"code":"extra_user","quantity":0}]' '[{"code":"Extra User","quantity":1}]' '[{"code":"extra_user","quantity":1001}]'; do
  [ "$(as 6 "select public.zella_admin_setup_save_addons('$BA', '$bad_in'::jsonb, 'addons-input-01')")" = INVALID_INPUT ] || bad "input $bad_in"
done && ok "a price, a fraction, a text quantity, a code twice, quantity 0 in setup, a bad code or over 1,000: INVALID_INPUT (a price is never accepted)"
[ "$(as 6 "select public.zella_admin_setup_save_addons('$BA', '[]'::jsonb, 'short')")" = INVALID_INPUT ] && ok "an idempotency key under 8 characters: INVALID_INPUT" || bad "short key"

# ---- what each plan allows (catalog-driven)
[ "$(draft "$BA" extra_location=1)" = LOCATIONS_NOT_SOLD ] && [ "$(draft "$BX" extra_location=1)" = LOCATIONS_NOT_SOLD ] && [ "$(draft "$BC" extra_location=1)" = LOCATIONS_NOT_SOLD ] \
  && ok "extra locations are refused on every plan while multi-location isn't sold (E8): LOCATIONS_NOT_SOLD" || bad "locations"
[ "$(draft "$BA" ai_call_back=1)" = NOT_SOLD_AS_ADDON ] && [ "$(draft "$BX" ai_call_back=1)" = NOT_SOLD_AS_ADDON ] && [ "$(draft "$BA" essentials=1)" = NOT_SOLD_AS_ADDON ] \
  && ok "AI call-back and the essentials are never sold as add-ons: NOT_SOLD_AS_ADDON" || bad "ai call-back"
[ "$(draft "$BA" extra_custom_workflow=1)" = NOT_AVAILABLE_ON_PLAN ] && [ "$(draft "$BA" custom_brand_voice=1)" = NOT_AVAILABLE_ON_PLAN ] && [ "$(draft "$BB" custom_integration=1)" = NOT_AVAILABLE_ON_PLAN ] \
  && ok "'Not available' on the plan is refused: NOT_AVAILABLE_ON_PLAN" || bad "not available"
[ "$(draft "$BB" follow_up_plus_pack=1)" = INCLUDED_IN_PLAN ] && [ "$(draft "$BX" extra_user=1)" = INCLUDED_IN_PLAN ] && [ "$(draft "$BB" call_recordings=1)" = INCLUDED_IN_PLAN ] \
  && ok "'Included' needs no row: INCLUDED_IN_PLAN (Nova packs, Apex users, Nova recordings)" || bad "included"
[ "$(draft "$BC" call_intelligence=1)" = CONTRACT_PRICED ] && [ "$(draft "$BC" minutes_100=1)" = CONTRACT_PRICED ] && ok "Custom's contract-priced add-ons and packs: CONTRACT_PRICED" || bad "contract"
[ "$(draft "$BA" mystery_addon=1)" = UNKNOWN_ADDON ] && ok "an add-on not in the catalog: UNKNOWN_ADDON" || bad "unknown"
NUM=""; for t in "$BA:2" "$BB:5" "$BX:10"; do b=${t%%:*}; m=${t##*:}
  [ "$(draft "$b" extra_phone_number=$m | jq -r '.monthly_addons[0].quantity')" = "$m" ] && [ "$(draft "$b" extra_phone_number=$((m + 1)))" = QUANTITY_LIMIT ] || NUM="$NUM $t"; done
[ -z "$NUM" ] && ok "extra numbers: up to 2 on Core, 5 on Nova, 10 on Apex; one more is QUANTITY_LIMIT" || bad "numbers:$NUM"
[ "$(draft "$BC" extra_phone_number=40 | jq -r '.monthly_addons[0].unit_price.amount_minor')" = 1500 ] && ok "Custom extra numbers: \$15, no stated limit" || bad "custom numbers"
USR=""; for t in "$BA:3" "$BB:10"; do b=${t%%:*}; m=${t##*:}
  [ "$(draft "$b" extra_user=$m | jq -r '.monthly_addons[0].quantity')" = "$m" ] && [ "$(draft "$b" extra_user=$((m + 1)))" = QUANTITY_LIMIT ] || USR="$USR $t"; done
[ -z "$USR" ] && ok "extra users: up to 3 on Core, 10 on Nova; included without limit on Apex" || bad "users:$USR"
[ "$(draft "$BA" follow_up_plus_pack=1 win_back_recall_pack=1 | jq -r '.monthly_addons | length')" = 2 ] && [ "$(draft "$BA" follow_up_plus_pack=1 win_back_recall_pack=1 extra_industry_pack=1)" = AUTOMATION_LIMIT ] \
  && [ "$(draft "$BA" single_automation=4 | jq -r '.monthly_addons[0].quantity')" = 4 ] && [ "$(draft "$BA" single_automation=5)" = AUTOMATION_LIMIT ] \
  && [ "$(draft "$BA" follow_up_plus_pack=1 single_automation=2 | jq -r '.monthly_addons | length')" = 2 ] && [ "$(draft "$BA" follow_up_plus_pack=1 single_automation=3)" = AUTOMATION_LIMIT ] \
  && [ "$(draft "$BA" extra_industry_pack=3)" = AUTOMATION_LIMIT ] \
  && ok "Core automations: up to 2 packs or 4 single automations (a pack uses half): AUTOMATION_LIMIT past it" || bad "core automations"
[ "$(draft "$BB" single_automation=12 extra_industry_pack=3 | jq -r '.monthly_addons | length')" = 2 ] && ok "Nova has no automation cap" || bad "nova automations"
[ "$(draft "$BA" minutes_100=2 | jq -r '.one_off_packs[0].quantity')" = 2 ] && [ "$(draft "$BA" minutes_100=3)" = PACK_LIMIT ] && [ "$(draft "$BA" minutes_500=1 minutes_100=1)" = PACK_LIMIT ] \
  && [ "$(draft "$BB" minutes_1000=1 minutes_500=1 | jq -r '.one_off_packs | length')" = 2 ] && [ "$(draft "$BB" minutes_1000=1 minutes_500=1 minutes_100=1)" = PACK_LIMIT ] \
  && [ "$(draft "$BX" minutes_1000=3 | jq -r '.one_off_packs[0].quantity')" = 3 ] && [ "$(draft "$BX" minutes_1000=3 minutes_100=1)" = PACK_LIMIT ] \
  && [ "$(draft "$BA" texts_5000=3 | jq -r '.one_off_packs[0].quantity')" = 3 ] \
  && ok "minute packs a month: Core 2 packs and 500 minutes, Nova 1,500, Apex 3,000 (PACK_LIMIT); texts packs not capped" || bad "minute packs"

# ---- the quote math (integer cents; the discount is on the plan fee only)
DQ=$(draft "$BA" extra_phone_number=2 extra_user=3 follow_up_plus_pack=1 minutes_100=1)
[ "$(echo "$DQ" | jq -c '[.source, .business_state, .charging, .currency, .rounding, .plan.plan_code, .plan.name, .plan_fee.amount_minor, .setup_fee.amount_minor, .discount]')" = '["draft","setup","not_charged","USD","half_up_cents","plan_core","Core",23900,19900,null]' ] \
  && ok "draft quote: labelled not charged, the plan and setup fee from the saved plan, no discount" || bad "draft head: $(echo "$DQ" | jq -c '[.source, .charging, .plan, .discount]')"
[ "$(echo "$DQ" | jq -c '[.monthly_addons[] | [.code, .quantity, .unit_price.amount_minor, .amount.amount_minor, .billing]]')" = '[["follow_up_plus_pack",1,1900,1900,"monthly"],["extra_phone_number",2,1500,3000,"monthly"],["extra_user",3,1500,4500,"monthly"]]' ] \
  && ok "each add-on with its catalog price times quantity, in the catalog's order" || bad "lines: $(echo "$DQ" | jq -c '.monthly_addons')"
[ "$(echo "$DQ" | jq -c '[.one_off_packs[] | [.code, .quantity, .amount.amount_minor, .billing, .pack.valid_days]]')" = '[["minutes_100",1,3000,"one_off",90]]' ] \
  && ok "usage packs are separate, one-off, lasting 90 days (P9)" || bad "packs: $(echo "$DQ" | jq -c '.one_off_packs')"
[ "$(echo "$DQ" | jq -c '.totals | [.monthly.before_discount_minor, .monthly.discount_minor, .monthly.after_discount_minor, .first_month.before_discount_minor, .first_month.after_discount_minor, .complete]')" = '[33300,0,33300,56200,56200,true]' ] \
  && ok "totals: 239 + 94 = 333.00 a month; first month adds the pack and the setup fee: 562.00" || bad "totals: $(echo "$DQ" | jq -c '.totals')"
[ "$(echo "$DQ" | jq -c '[.included[].code] | (index("essentials") == null) and (length == 0)')" = true ] && ok "Core includes no add-on, so nothing shows as included" || bad "core included: $(echo "$DQ" | jq -c '.included')"
[ "$(draft "$BB" extra_user=1 | jq -c '[.included[].code] | (index("follow_up_plus_pack") != null) and (index("call_recordings") != null) and (index("extra_user") == null)')" = true ] \
  && ok "the quote lists what the plan includes (Nova: the packs, recordings), so it shows as included" || bad "nova included"
[ "$(q "select count(*) from public.business_addons where business_id = '$BA'")" = 0 ] && ok "a draft quote writes nothing" || bad "draft wrote"
disc() { q "insert into public.business_plan_discounts (business_id, percent_bp, entered_by, idempotency_key) values ('$1', $2, '${U}6', 'addons-disc-' || md5(random()::text))" > /dev/null; }
disc "$BA" 1000
DQ=$(draft "$BA" extra_phone_number=2 extra_user=3 follow_up_plus_pack=1 minutes_100=1)
[ "$(echo "$DQ" | jq -c '[.discount.percent_bp, .discount.status, .discount.applies_to, .plan_fee.discount_minor, .totals.monthly.before_discount_minor, .totals.monthly.discount_minor, .totals.monthly.after_discount_minor, .totals.first_month.discount_minor, .totals.first_month.after_discount_minor]')" = '[1000,"applies","plan_fee",2390,33300,2390,30910,2390,53810]' ] \
  && ok "10% applies at once and comes off the plan fee only (23.90), never the add-ons, packs or setup fee (O1 to O3)" || bad "10%: $(echo "$DQ" | jq -c '[.discount, .totals]')"
disc "$BA" 1500
[ "$(draft "$BA" extra_user=1 | jq -c '[.discount.status, .plan_fee.amount_minor, .totals.monthly.after_discount_minor]')" = '["waiting_for_approval",20315,21815]' ] \
  && ok "above 10% shows as waiting for approval (O2); before and after are both given" || bad "15%"
disc "$BA" 3333
[ "$(draft "$BA" extra_user=1 | jq -c '[.plan_fee.discount_minor, .plan_fee.amount_minor]')" = '[7966,15934]' ] && ok "one rounding rule: 33.33% of 239.00 is 79.66 (half up), in whole cents" || bad "rounding"
disc "$BA" 0
BY=$(mk 'Test Yearly Nova'); plan "$BY" nova 499000 34900 yearly
[ "$(draft "$BY" extra_user=2 | jq -c '.totals | [.monthly.plan_fee_minor, .monthly.before_discount_minor, .first_month.before_discount_minor]')" = '[0,3000,536900]' ] \
  && ok "a yearly plan: add-ons are monthly; the yearly fee is in the first month only" || bad "yearly"

# ---- the setup save (chosen rows, the saved step, audit, idempotency)
q "update public.businesses set setup_data = '{\"draft\":{\"x\":1},\"saved_steps\":{\"plan\":\"2026-12-01T10:00:00Z\"}}' where id = '$BA'" > /dev/null
R=$(setup "$BA" addons-setup-0001 extra_phone_number=2 extra_user=3 follow_up_plus_pack=1 minutes_100=1)
[ "$(echo "$R" | jq -c '[.result, .saved_step, (.changes | length), .quote.source, .quote.totals.monthly.before_discount_minor]')" = '["saved","addons",4,"saved",33300]' ] \
  && [ "$(rows "$BA")" = "extra_phone_number:2:chosen,extra_user:3:chosen,follow_up_plus_pack:1:chosen,minutes_100:1:chosen" ] \
  && ok "setup save: four add-ons chosen (not paid until the business goes live), with its quote" || bad "setup save: $R / $(rows "$BA")"
[ "$(q "select (setup_data -> 'saved_steps' ? 'addons') and (setup_data -> 'saved_steps' ->> 'plan') = '2026-12-01T10:00:00Z' and (setup_data -> 'draft' ->> 'x') = '1' from public.businesses where id = '$BA'")" = t ] \
  && ok "the step is recorded in setup_data.saved_steps.addons; other steps and keys are kept" || bad "saved step"
A1=$(q "select jsonb_build_object('who', user_id = '${U}6', 'old', jsonb_array_length(old_data -> 'addons'), 'new', jsonb_array_length(new_data -> 'addons'), 'changes', jsonb_array_length(new_data -> 'changes')) from public.audit_logs where business_id = '$BA' and action = 'billing.addons_setup_saved'")
[ "$A1" = '{"new": 4, "old": 0, "who": true, "changes": 4}' ] && ok "audited in the same transaction: who, before (none) and after (four)" || bad "audit: $A1"
[ "$(setup "$BA" addons-setup-0001 extra_phone_number=2 extra_user=3 follow_up_plus_pack=1 minutes_100=1 | jq -r .result)" = duplicate ] && [ "$(audits "$BA" billing.addons_setup_saved)" = 1 ] \
  && ok "the same key again answers duplicate and writes nothing" || bad "duplicate"
[ "$(setup "$BA" addons-setup-0001 extra_user=1)" = IDEMPOTENCY_CONFLICT ] && ok "the same key with other add-ons: IDEMPOTENCY_CONFLICT" || bad "conflict"
[ "$(setup "$BA" addons-setup-0002 extra_phone_number=2 extra_user=3 follow_up_plus_pack=1 minutes_100=1 | jq -r .result)" = unchanged ] && [ "$(audits "$BA" billing.addons_setup_saved)" = 1 ] \
  && ok "saving the same add-ons with a new key: unchanged, no audit row" || bad "unchanged"
R=$(setup "$BA" addons-setup-0003 extra_phone_number=1 extra_user=3 follow_up_plus_pack=1 minutes_100=1 texts_500=1)
[ "$(rows "$BA")" = "extra_phone_number:1:chosen,extra_user:3:chosen,follow_up_plus_pack:1:chosen,minutes_100:1:chosen,texts_500:1:chosen" ] && [ "$(audits "$BA" billing.addons_setup_saved)" = 2 ] \
  && ok "in setup a change is immediate (2 numbers to 1; a texts pack added)" || bad "setup change: $(rows "$BA")"
[ "$(setup "$BA" addons-setup-0004 extra_phone_number=3)" = QUANTITY_LIMIT ] && [ "$(rows "$BA")" = "extra_phone_number:1:chosen,extra_user:3:chosen,follow_up_plus_pack:1:chosen,minutes_100:1:chosen,texts_500:1:chosen" ] \
  && ok "a refused save changes nothing" || bad "refused save changed rows"
[ "$(setup "$BL" addons-setup-0005 extra_user=1)" = NOT_IN_SETUP ] && ok "a live business's add-ons change from its page, not the setup step: NOT_IN_SETUP" || bad "live setup"
[ "$(setup "$BZ" addons-setup-0006 extra_user=1)" = BUSINESS_CLOSED ] && [ "$(setr "$BZ" addons-set-0006 extra_user=1)" = BUSINESS_CLOSED ] && ok "a cancelled business: BUSINESS_CLOSED" || bad "closed"

# ---- business page on a live business: a start is immediate, a stop runs to the end of the month
[ "$(as 6 "select public.zella_admin_business_addons_set('$BL', '[{\"code\":\"extra_user\",\"quantity\":2}]'::jsonb, 'no', 'addons-set-0000')")" = REASON_REQUIRED ] && ok "a change needs the business's request as a reason (REASON_REQUIRED)" || bad "reason"
R=$(setr "$BL" addons-set-0001 extra_user=2 extra_phone_number=1)
[ "$(echo "$R" | jq -c '[.result, [.changes[].effective]]')" = '["saved",["now","now"]]' ] && [ "$(rows "$BL")" = "extra_phone_number:1:active,extra_user:2:active" ] \
  && [ "$(q "select bool_and(starts_at is not null) from public.business_addons where business_id = '$BL'")" = t ] && ok "a start on a live business is immediate: active, with its start time" || bad "live start: $R / $(rows "$BL")"
[ "$(setr "$BL" addons-set-0002 minutes_100=1)" = PACK_ONE_OFF ] && ok "usage packs aren't monthly: on the business page they go through the pack flow (PACK_ONE_OFF)" || bad "pack one-off"
setr "$BL" addons-set-0003 extra_user=4 > /dev/null
R=$(setr "$BL" addons-set-0004 extra_user=1)
EXP=$(q "select (date_trunc('month', now() at time zone 'America/New_York') + interval '1 month') at time zone 'America/New_York'")
GOT=$(q "select stop_at from public.business_addons where business_id = '$BL' and addon_code = 'extra_user' and status <> 'stopped'")
[ "$(rows "$BL")" = "extra_phone_number:1:active,extra_user:4:active:1" ] && [ "$GOT" = "$EXP" ] && [ "$(echo "$R" | jq -r '.changes[0].effective')" = period_end ] \
  && ok "an increase (2 to 4) is immediate; a decrease (4 to 1) runs to the end of the business's month in its time zone" || bad "decrease: $(rows "$BL") $GOT vs $EXP"
LQ=$(quote "$BL")
[ "$(echo "$LQ" | jq -c '.monthly_addons[] | select(.code == "extra_user") | [.quantity, .quantity_after_stop, .amount.amount_minor, (.stop_at != null)]')" = '[4,1,6000,true]' ] \
  && ok "the quote shows 4 paid this month and 1 from the period end" || bad "live quote: $(echo "$LQ" | jq -c '.monthly_addons')"
setr "$BL" addons-set-0005 extra_user=4 > /dev/null
[ "$(rows "$BL")" = "extra_phone_number:1:active,extra_user:4:active" ] && ok "setting the quantity it has now cancels the scheduled decrease" || bad "cancel stop: $(rows "$BL")"
[ "$(setr "$BL" addons-set-0006 extra_user=4 | jq -r .result)" = unchanged ] && ok "no change: unchanged" || bad "unchanged set"
setr "$BL" addons-set-0007 extra_phone_number=0 > /dev/null
[ "$(rows "$BL")" = "extra_phone_number:1:active:0,extra_user:4:active" ] && [ "$(q "select stop_reason from public.business_addons where business_id = '$BL' and addon_code = 'extra_phone_number'")" = removed ] \
  && ok "a stop runs to the end of the month too" || bad "stop: $(rows "$BL")"
[ "$(setr "$BL" addons-set-0008 extra_user=11)" = QUANTITY_LIMIT ] && [ "$(setr "$BL" addons-set-0009 extra_location=1)" = LOCATIONS_NOT_SOLD ] && [ "$(setr "$BL" addons-set-0010 follow_up_plus_pack=1)" = INCLUDED_IN_PLAN ] \
  && ok "the business page keeps the same rules" || bad "set rules"
# the period ends: the stop counts as done in reads at once, and the next write records it
q "update public.business_addons set stop_at = now() - interval '1 minute' where business_id = '$BL' and addon_code = 'extra_phone_number'" > /dev/null
[ "$(quote "$BL" | jq -c '[.monthly_addons[].code]')" = '["extra_user"]' ] && ok "after the period end the stopped add-on is gone from the quote" || bad "lazy stop"
setr "$BL" addons-set-0011 extra_user=5 > /dev/null
[ "$(q "select status || ':' || (stopped_at < now()) from public.business_addons where business_id = '$BL' and addon_code = 'extra_phone_number'")" = "stopped:true" ] \
  && ok "the next save writes the stop as it happened" || bad "settle"
A2=$(q "select count(*) filter (where new_data ? 'reason' and old_data ? 'addons') || '/' || count(*) from public.audit_logs where business_id = '$BL' and action = 'billing.addons_changed'")
[ "$A2" = "6/6" ] && ok "every business page change is audited with before, after and the reason (6 changes, 6 rows)" || bad "set audits: $A2"
[ "$(setr "$BL" addons-set-0001 extra_user=2 extra_phone_number=1 | jq -r .result)" = duplicate ] && [ "$(setr "$BL" addons-set-0001 extra_user=3)" = IDEMPOTENCY_CONFLICT ] \
  && ok "business page saves are idempotent too" || bad "set idempotency"

# ---- upgrading stops paying for add-ons the new plan includes
BU=$(mk 'Test Upgrade Salon'); plan "$BU" core 23900 19900
setup "$BU" addons-up-0001 follow_up_plus_pack=1 extra_user=2 extra_phone_number=1 > /dev/null
plan "$BU" nova 49900 34900
[ "$(rows "$BU")" = "extra_phone_number:1:chosen,extra_user:2:chosen" ] && [ "$(q "select stop_reason from public.business_addons where business_id = '$BU' and addon_code = 'follow_up_plus_pack'")" = included_in_plan ] \
  && [ "$(audits "$BU" billing.addons_included_in_plan)" = 1 ] && ok "Core to Nova in setup: the Follow-up Plus pack stops at once (Nova includes it), audited" || bad "upgrade nova: $(rows "$BU")"
plan "$BU" apex 109900 79900
[ "$(rows "$BU")" = "extra_phone_number:1:chosen" ] && ok "Nova to Apex: extra users stop (Apex includes users)" || bad "upgrade apex: $(rows "$BU")"
plan "$BL" apex 109900 79900
[ "$(rows "$BL")" = "extra_user:5:active:0" ] && [ "$(quote "$BL" | jq -c '.monthly_addons[0] | [.included_in_plan, .amount.amount_minor, .stop_reason]')" = '[true,0,"included_in_plan"]' ] \
  && ok "a live business moving to Apex: extra users run to the period end and cost nothing on the new plan" || bad "live upgrade: $(rows "$BL")"
plan "$BU" core 23900 19900
[ "$(rows "$BU")" = "extra_phone_number:1:chosen" ] && [ "$(audits "$BU" billing.addons_included_in_plan)" = 2 ] && ok "a downgrade stops nothing by itself" || bad "downgrade"

# ---- going live: chosen monthly add-ons start; packs wait until they are bought
q "update public.businesses set onboarding_status = 'active' where id = '$BA'" > /dev/null
[ "$(rows "$BA")" = "extra_phone_number:1:active,extra_user:3:active,follow_up_plus_pack:1:active,minutes_100:1:chosen,texts_500:1:chosen" ] \
  && [ "$(audits "$BA" billing.addons_activated)" = 1 ] && ok "going live starts the monthly add-ons chosen in setup (audited); packs stay chosen" || bad "go live: $(rows "$BA")"

# ---- across businesses (TEN-1, TEN-7): a business's own owners and admins read only their rows; staff and others nothing
own() { as $1 "select coalesce(string_agg(distinct business_id::text, ','), '-') from public.business_addons"; }
[ "$(own 3)" = "$BA" ] && [ "$(own 7)" = "-" ] && [ "$(own 8)" = "-" ] && [ "$(own 4)" = "-" ] \
  && ok "row security: Salon's owner sees only Salon's rows; Salon's staff, the Clinic's owner and a stranger see none" || bad "rls: $(own 3) $(own 7) $(own 8)"
[ "$(as 3 "select count(*) from public.business_addon_requests")" = permission ] && ok "saved requests are server only" || bad "requests readable"
[ "$(quote "$BB" | jq -c '.monthly_addons')" = '[]' ] && ok "another business's quote holds none of Salon's add-ons" || bad "cross quote"

# ---- the rollback refuses while customer data exists, and changes nothing; drift is refused
NOW=$(snapshot)
[ "$("${P[@]}" -f "$RB" 2>&1 | grep -c ROLLBACK_BLOCKED)" = 1 ] && [ "$(snapshot)" = "$NOW" ] && ok "rollback refuses (ROLLBACK_BLOCKED) while businesses have add-ons; nothing changed" || bad "rollback with data"
q "create or replace function public.zella_business_addons_lines(p_business_id uuid) returns jsonb language sql as \$\$ select '[]'::jsonb \$\$" > /dev/null
[ "$("${P[@]}" -f "$F" 2>&1 | grep -c VERSION_MISMATCH)" -ge 1 ] && ok "apply refuses a changed function (VERSION_MISMATCH)" || bad "apply drift"
[ "$("${P[@]}" -f "$RB" 2>&1 | grep -c ROLLBACK_DRIFT)" -ge 1 ] && ok "rollback refuses a changed function (ROLLBACK_DRIFT)" || bad "rollback drift"

echo "$passes passed, $fails failed"; [ $fails -eq 0 ]
