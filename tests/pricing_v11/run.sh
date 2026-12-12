#!/bin/bash
# The price list v11 and add-ons v3 as configuration (sql/zella_pricing_v11.sql): the catalog values against the price
# documents and the owner's decisions (docs/admin/OWNER_DECISIONS.md "Pricing (2 Dec 2026)"), the new tiers next to the
# old base and pro rows, the plan-fee discount (P3) with its rounding and audit rows, who may read and write, and the
# exact rollback. Isolated server only (tests/lib/build_live.sh); never production (QA-1). Fake businesses and people
# only (SEC-4). Nothing calls Stripe.
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
# a run-unique database by default, dropped when the run ends; one named in ZT_DB is the caller's and is kept
# (a fixed default name let two runs drop each other's database: CodeAnt on #776, the 7 Dec zella_fixc lesson)
DROP_DB_AT_END=""   # never inherited: only a name this run makes up is dropped (CodeAnt on #776)
if [ -n "${ZT_DB:-}" ]; then DB=$ZT_DB; else
  DB=zt_pricing_v11_$$_$RANDOM
  DROP_DB_AT_END=1
fi
# the same guard as the builder, in this shell too: it clears libpq overrides (PGHOSTADDR...) so every psql below
# reaches the server it checked
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
# dropped at the end only once the guard has confirmed the isolated test server, and only a name this run made up
# ... and only the very database this run built: its OID is recorded after each build (DB_OID), and one that
# no longer has it is left alone (CodeAnt on #776)
zdb_oid() { psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "select oid from pg_database where datname = '$DB'" 2> /dev/null; }
zdrop_own() { local o; o=$(zdb_oid); { [ -n "$o" ] && [ "$o" = "${DB_OID:-}" ]; } || return 0
  psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists \"$DB\" with (force)" > /dev/null 2>&1 \
    || { echo "FAIL cleanup: $DB could not be dropped; drop it by this exact name"; return 1; }; }
DB_OID=""
[ -n "${DROP_DB_AT_END:-}" ] && trap 'rc=$?; zdrop_own || rc=1; exit $rc' EXIT   # a failed drop fails the run
"$REPO/tests/lib/build_live.sh" $DB --until zella_pricing_v11 || exit 1   # applied 9 Dec (sql/MANIFEST): the state just before it
DB_OID=$(zdb_oid)
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1"; }
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_pricing_v11.sql"; RB="$REPO/sql/rollback/zella_pricing_v11_rollback.sql"
"${P[@]}" -f "$REPO/sql/zella_admin_plans_page.sql" > /dev/null || { echo "FAIL zella_admin_plans_page.sql (needed first)"; exit 1; }

# Everything the migration touches, so a rollback can be compared with the state before it: the structure fingerprint,
# the exact text of the two changed functions, the business_plans constraints, the pack prices, grants on functions.
FP=$(grep -v '^--' "$REPO/sql/live/fingerprint.sql" | tr -d ';')
# a failed query or anything but an md5 prints nothing and returns nonzero: never a marker that could compare equal
snapshot() { local out; out=$(q "select md5(string_agg(x, '|' order by x)) from (
    select grp || hash || items as x from ($FP) f
    union all select md5(pg_get_functiondef(p.oid)) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public'
    union all select conname || pg_get_constraintdef(oid) from pg_constraint where conrelid = 'public.business_plans'::regclass
    union all select code || ':' || price_cents || ':' || active from public.billing_pack_catalog
    union all select p.oid::regprocedure::text || coalesce(array_to_string(p.proacl, ','), '') from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public'
    union all select relname || coalesce(array_to_string(relacl, ','), '') from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and relkind = 'r'
    union all select 'archive:' || migration || signature from public.zella_function_archive) s" 2>/dev/null) || return 1
  [[ $out =~ ^[0-9a-f]{32}$ ]] || return 1
  echo "$out"; }
# a failed snapshot prints nothing and returns nonzero, so every comparison checks that status first
same() { local now; [[ ${1:-} =~ ^[0-9a-f]{32}$ ]] || return 1; now=$(snapshot) || return 1; [ "$now" = "$1" ]; }
GOOD=$(snapshot) || GOOD=""
OUT=$(P=("${P[@]}"); P[${#P[@]}-1]="zella_no_such_db_$$"; snapshot 2>/dev/null); RC=$?
NOSAME=$(P=("${P[@]}"); P[${#P[@]}-1]="zella_no_such_db_$$"; same "$GOOD" 2>/dev/null && echo same || echo differ)
[ "$RC" != 0 ] && [ -z "$OUT" ] && [ "$NOSAME" = differ ] && same "$GOOD" \
  && ok "a failed snapshot returns nonzero with no fingerprint, and a comparison with it never matches" || bad "snapshot failure: rc=$RC out=$OUT same=$NOSAME"
tables() { q "select count(*) from pg_tables where schemaname = 'public' and (tablename like 'pricing\\_%' or tablename in ('business_plan_discounts', 'business_plan_discount_receipts'))"; }

# old tiers exist before the change (test data only): they must keep working after it
U=c7000000-0000-0000-0000-00000000000
q "insert into auth.users (id, email, invited_at) values ('${U}1','owner@price.test',now()), ('${U}2','support@price.test',now()),
   ('${U}3','bizowner@price.test',now()), ('${U}4','someone@price.test',now()), ('${U}5','reader@price.test',now()), ('${U}6','billing@price.test',now())" > /dev/null
q "insert into public.platform_admins (user_id, role) values ('${U}1','zella_owner'), ('${U}2','support_admin'), ('${U}5','read_only_admin'), ('${U}6','billing_admin')" > /dev/null
q "delete from public.platform_role_permissions where role in ('support_admin','read_only_admin','billing_admin');
   insert into public.platform_role_permissions (role, permission) values ('support_admin','businesses.view'), ('read_only_admin','billing.view'),
     ('billing_admin','billing.view'), ('billing_admin','billing.manage')" > /dev/null
mk() { q "insert into public.businesses (name, onboarding_status) values ('$1', 'active') returning id" | head -1; }
BOLD1=$(mk 'Test Old Base Co'); BOLD2=$(mk 'Test Old Pro Co')
q "insert into public.business_members (business_id, user_id, role, status) values ('$BOLD1','${U}3','owner','active')" > /dev/null
oldplan() { q "insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, setup_fee_cents, minutes, texts, emails, team_seats,
   phone_numbers, locations, languages, idempotency_key, values_hash, created_by) values ('$1', 1, '$2', 'monthly', $3, 500, 300, 200, 200, 3, 2, 1, array['en'], 'price-old-$2', 'h', '${U}1')" > /dev/null; }
oldplan "$BOLD1" base 9900; oldplan "$BOLD2" pro 19900

# ---- apply, again, roll back, again, apply again; the rollback restores everything exactly (DB-2, DB-4)
BEFORE=$(snapshot) || { bad "snapshot before apply"; echo "$fails failed"; exit 1; }
[[ "$BEFORE" =~ ^[0-9a-f]{32}$ ]] && ok "the structure snapshot reads (a failed read never counts as a match)" || bad "snapshot: $BEFORE"
[ "$(tables)" = 0 ] || bad "a clean database to start with: $(tables)"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(tables)" = 11 ] && ok "applies (eleven tables)" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
AFTER=$(snapshot) || { bad "snapshot after apply"; echo "$fails failed"; exit 1; }
"${P[@]}" -f "$F" > /dev/null 2>&1 && same "$AFTER" && ok "applies again with no change (safe to run twice)" || bad "second apply"
[ "$(q "select count(*) from public.audit_logs where action = 'pricing.catalog_published'")" = 1 ] && ok "the publication is audited once, not on the second run" || bad "publish audit rows"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(tables)" = 0 ] && ok "rollback removes the tables" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
same "$BEFORE" && ok "rollback restores everything exactly: functions, constraint, pack prices, grants, archive" || bad "rollback is not exact"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && same "$BEFORE" && ok "rollback runs twice" || bad "second rollback"
[ "$(q "select count(*) from public.audit_logs where action = 'pricing.catalog_withdrawn'")" = 1 ] && ok "the withdrawal is audited once; no audit row is removed" || bad "withdraw audit rows"
"${P[@]}" -f "$F" > /dev/null 2>&1 && same "$AFTER" && ok "applies again after the rollback, to the same state" || bad "re-apply"

# a discount entered in another session while the rollback runs waits for it, and then blocks it: never dropped
( "${P[@]}" -c "begin; insert into public.business_plan_discounts (business_id, percent_bp, entered_by, idempotency_key) values ('$BOLD1', 500, '${U}6', 'race-discount-1');
  select pg_sleep(3); commit;" > /dev/null 2>&1 ) & BG=$!
q "select pg_sleep(1)" > /dev/null
RACE=$("${P[@]}" -f "$RB" 2>&1 | grep -c ROLLBACK_BLOCKED); wait $BG
[ "$RACE" = 1 ] && [ "$(tables)" = 11 ] && [ "$(q "select count(*) from public.business_plan_discounts where idempotency_key = 'race-discount-1'")" = 1 ] \
  && ok "a discount committed while the rollback runs blocks it (table lock); the discount is kept" || bad "rollback race: blocked=$RACE tables=$(tables)"
q "delete from public.business_plan_discounts where idempotency_key = 'race-discount-1'" > /dev/null

SD=$(q "select string_agg(p.proname || ':' || p.prosecdef || ':' || coalesce(array_to_string(p.proconfig, ','), '-'), ';' order by p.proname) from pg_proc p
        where proname in ('zella_admin_plan_discount_set','zella_admin_plan_pricing','zella_admin_pricing_catalog','zella_plan_effective_prices')")
[ "$SD" = "zella_admin_plan_discount_set:true:search_path=public;zella_admin_plan_pricing:true:search_path=public;zella_admin_pricing_catalog:true:search_path=public;zella_plan_effective_prices:true:search_path=public" ] \
  && ok "every privileged function is security definer with a pinned search_path (SEC-5)" || bad "definer: $SD"
RLS=$(q "select count(*) from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and (relname like 'pricing\\_%' or relname in ('business_plan_discounts', 'business_plan_discount_receipts')) and relkind = 'r' and relrowsecurity")
GR=$(q "select count(*) from information_schema.role_table_grants where table_schema = 'public' and (table_name like 'pricing\\_%' or table_name in ('business_plan_discounts', 'business_plan_discount_receipts')) and grantee in ('anon','authenticated','PUBLIC')")
[ "$RLS/$GR" = "11/0" ] && ok "row security on all eleven tables, no table grant to signed in or signed out users (TEN-2, SEC-8)" || bad "rls/grants: $RLS/$GR"
PRIV=$(q "select string_agg(r || '=' || has_function_privilege(r, f, 'execute')::text, ',' order by r, f) from unnest(array['anon','authenticated']) r,
  unnest(array['public.zella_plan_effective_prices(uuid)','public.zella_plan_fee_after_discount(bigint,integer)','public.zella_admin_pricing_catalog()','public.zella_admin_plan_pricing(uuid)','public.zella_admin_plan_discount_set(uuid,integer,text)']) f")
[ "$PRIV" = "anon=false,anon=false,anon=false,anon=false,anon=false,authenticated=true,authenticated=true,authenticated=true,authenticated=false,authenticated=false" ] \
  && ok "signed out callers run nothing; the two helpers are server only; the three admin calls check inside" || bad "execute: $PRIV"

# ---- every price and limit matches the documents and the owner's decisions (table driven, one check per plan)
# tier|monthly|yearly|setup|priced per business (PRC p3, p20; OWNER P5: Apex $1,099 / $10,990)
EXPECT_PRICES="apex|109900|1099000|79900|false
core|23900|239000|19900|false
custom|249900||199900|true
nova|49900|499000|34900|false"
# tier|limit|value (U = unlimited); a limit the documents don't state has no row
EXPECT_LIMITS="core|minutes|200 core|texts|400 core|emails|1000 core|automation_runs|1000 core|users|2 core|locations_included|1 core|phone_numbers_included|1
core|concurrent_calls|2 core|ai_voices|2 core|max_call_minutes|10 core|crm_contacts|1000 core|custom_fields|0 core|knowledge_words|5000 core|texts_per_day|100
core|default_spend_cap_cents|10000 core|rollover_percent|20 core|rollover_max_minutes|40
core|activation_business_days_min|3 core|activation_business_days_max|3 core|minute_packs_per_month_max|2 core|pack_minutes_per_month_max|500
core|automation_packs_max|2 core|single_automations_max|4
nova|minutes|600 nova|texts|800 nova|emails|2500 nova|automation_runs|2500 nova|users|5 nova|locations_included|1 nova|phone_numbers_included|1
nova|concurrent_calls|5 nova|ai_voices|6 nova|max_call_minutes|10 nova|crm_contacts|10000 nova|custom_fields|20 nova|knowledge_words|20000 nova|texts_per_day|300
nova|default_spend_cap_cents|30000 nova|rollover_percent|20 nova|rollover_max_minutes|120
nova|recording_retention_days|30 nova|activation_business_days_min|5 nova|activation_business_days_max|5 nova|minute_packs_per_month_max|U nova|pack_minutes_per_month_max|1500
apex|minutes|1750 apex|texts|1750 apex|emails|5000 apex|automation_runs|6000 apex|users|U apex|locations_included|3 apex|phone_numbers_included|3
apex|concurrent_calls|10 apex|ai_voices|12 apex|max_call_minutes|10 apex|crm_contacts|50000 apex|custom_fields|U apex|knowledge_words|50000 apex|texts_per_day|750
apex|default_spend_cap_cents|60000 apex|rollover_percent|20 apex|rollover_max_minutes|350
apex|recording_retention_days|90 apex|activation_business_days_min|7 apex|activation_business_days_max|7 apex|minute_packs_per_month_max|U apex|pack_minutes_per_month_max|3000
custom|minutes|4000 custom|texts|3500 custom|emails|10000 custom|users|U custom|locations_included|5 custom|phone_numbers_included|5 custom|concurrent_calls|20
custom|ai_voices|12 custom|max_call_minutes|10 custom|crm_contacts|100000 custom|rollover_percent|20 custom|recording_retention_days|365
custom|activation_business_days_min|10 custom|activation_business_days_max|15 custom|eligibility_min_users|10 custom|eligibility_min_locations|4 custom|eligibility_min_minutes|3000"
for t in core nova apex custom; do
  want=$(echo "$EXPECT_PRICES" | grep "^$t|")
  have=$(q "select tier || '|' || monthly_price_cents || '|' || coalesce(yearly_price_cents::text, '') || '|' || setup_fee_cents || '|' || priced_per_business from public.pricing_plans where tier = '$t' and currency = 'USD' and plan_code = 'plan_$t'")
  [ "$have" = "$want" ] && ok "$t prices in integer US cents: $have" || bad "$t prices: have '$have' want '$want'"
  want=$(echo $EXPECT_LIMITS | tr ' ' '\n' | grep "^$t|" | sort)
  have=$(q "select tier || '|' || l.limit_key || '|' || case when unlimited then 'U' else value::text end from public.pricing_plan_limits l
            join public.pricing_plans p using (catalog_version, plan_code) where tier = '$t'" | sort)
  [ "$have" = "$want" ] && ok "$t: all $(echo "$want" | wc -l) limits match the price list and decisions" || bad "$t limits differ: $(diff <(echo "$want") <(echo "$have") | grep '^[<>]' | tr '\n' ' ')"
done
[ "$(q "select tier from public.pricing_plans where 'plan_' || tier <> plan_code or plan_code in ('base','pro','nova','core')")" = "" ] && ok "plan codes are namespaced (plan_core, plan_nova...), never a bare word a speech model also uses" || bad "plan codes"
# Apex rollover is 20% of 1,750 (P5); every rollover cap is 20% of its plan's allowance
RC=$(q "select count(*) from public.pricing_plan_limits r join public.pricing_plan_limits a on a.plan_code = r.plan_code and a.limit_key = substr(r.limit_key, 14)
        where r.limit_key like 'rollover_max_%' and r.value * 5 <> a.value")
[ "$RC" = 0 ] && [ "$(q "select count(*) from public.pricing_plan_limits where limit_key like 'rollover_max_%' and limit_key <> 'rollover_max_minutes'")" = 0 ] && [ "$(q "select count(*) from public.pricing_plan_limits where limit_key = 'rollover_max_minutes'")" = 3 ] && [ "$(q "select string_agg(distinct rollover_applies_to, ',') from public.pricing_plans")" = monthly_and_yearly ] && ok "the rollover cap is exactly 20% of the plan's minutes (Apex 350 of 1,750); no text or email rollover (P7)" || bad "rollover caps: $RC off"

# add-ons: 6 automation, 22 service, 12 packs; price|availability on core,nova,apex,custom ($ = the price, $n = up to n)
[ "$(q "select string_agg(kind || '=' || n, ',' order by kind) from (select kind, count(*) n from public.pricing_addons group by kind) x")" = "automation=6,pack=12,service=22" ] \
  && ok "6 automation add-ons, 22 service add-ons, 12 usage packs" || bad "add-on counts"
EXPECT_ADDONS="follow_up_plus_pack|1900|$|i|i|i win_back_recall_pack|2900|$|i|i|i membership_package_pack|1900|$|i|i|i extra_industry_pack|1900|$|$|i|i
single_automation|700|$|$|i|i extra_custom_workflow|4900|-|-|$|c call_recordings|1900|$|i|i|i recording_storage_1_year|1500|-|$|$|i
call_intelligence|2500|$|$|i|c auto_knowledge_refresh|1500|$|$|i|c custom_brand_voice|3900|-|$|$|i extra_call_line|2500|\$2|\$5|\$10|c
advanced_spam_protection|900|$|i|i|i website_google_leads|1900|$|i|i|c facebook_instagram_leads|3900|$|$|i|c inbound_email_assistant|3900|$|$|i|c
online_store_connection|2900|$|$|i|c extra_phone_number|1500|\$2|\$5|\$10|$ toll_free_number|1900|$|$|$|c number_porting|0|$|$|$|c
extra_location|3900|-|\$2|$|2000x5 extra_user|1500|\$3|\$10|i|i extra_synced_calendar|900|\$3|\$10|i|c extra_crm_contacts|2500|\$1|\$4|\$10|c
daily_owner_summary|1500|$|i|i|c detailed_reports|2900|$|i|i|i extra_connector|4900|-|$|$|c custom_integration|14900|-|-|$|c
minutes_100|3000|$|$|$|c minutes_250|7000|$|$|$|c minutes_500|13000|$|$|$|c minutes_1000|25000|$|$|$|c texts_500|1800|$|$|$|c texts_1000|3400|$|$|$|c
texts_2500|8000|$|$|$|c texts_5000|15000|$|$|$|c emails_10000|1000|$|$|$|c emails_25000|2200|$|$|$|c emails_50000|4000|$|$|$|c automation_runs_1000|3500|$|$|$|c"
HAVE_ADDONS=$(q "select a.addon_code || '|' || a.price_cents || '|' || string_agg(
    case ap.availability when 'included' then 'i' when 'not_available' then '-' when 'contract' then 'c'
      when 'price' then case when ap.price_cents = a.price_cents then '\$' || coalesce(ap.max_quantity::text, '') else ap.price_cents::text || coalesce('x' || ap.max_quantity, '') end end,
    '|' order by pp.sort_order)
  from public.pricing_addons a join public.pricing_addon_plans ap using (catalog_version, addon_code) join public.pricing_plans pp on pp.plan_code = ap.plan_code
  group by a.addon_code, a.price_cents" | sort)
WANT_ADDONS=$(echo $EXPECT_ADDONS | tr ' ' '\n' | sort)
[ "$HAVE_ADDONS" = "$WANT_ADDONS" ] && ok "all 40 add-ons and packs: price and availability on each plan, with the most a business may add (2, 5, 10 numbers...)" \
  || bad "add-ons differ: $(diff <(echo "$WANT_ADDONS") <(echo "$HAVE_ADDONS") | grep '^[<>]' | tr '\n' ' ')"
[ "$(q "select string_agg(addon_code || ':' || pack_resource || ':' || pack_quantity || ':' || pack_valid_days, ',' order by addon_code) from public.pricing_addons where kind = 'pack' and pack_valid_days <> 90")" = "" ] \
  && ok "every pack lasts 90 days (PRC p23)" || bad "pack days"
[ "$(q "select string_agg(code || ':' || price_cents, ',' order by code) from public.billing_pack_catalog")" = "$(q "select string_agg(addon_code || ':' || price_cents, ',' order by addon_code) from public.pricing_addons where kind = 'pack' and pack_resource <> 'automation_runs'")" ] \
  && ok "the pack grant's prices are the v11 list (one price per pack)" || bad "billing_pack_catalog differs from the catalog"
OV=$(q "select string_agg(p.tier || ':' || o.resource || ':' || o.unit_price_millicents, ',' order by p.sort_order, o.resource) from public.pricing_overage o join public.pricing_plans p using (catalog_version, plan_code)")
[ "$OV" = "core:emails:300,core:minutes:40000,core:texts:5000,nova:emails:300,nova:minutes:40000,nova:texts:5000,apex:emails:300,apex:minutes:40000,apex:texts:5000,custom:minutes:30000" ] \
  && ok "overage in thousandths of a cent: minute 40 cents (Custom 30), text 5 cents, email 0.3 cents exactly (L5)" || bad "overage: $OV"

# the 44 automations and their packs on each plan (P1)
AUT=$(q "select string_agg(pack_code || '=' || n, ',' order by s) from (select k.pack_code, k.sort_order s, count(*) n from public.pricing_automations a join public.pricing_automation_packs k using (catalog_version, pack_code) group by 1, 2) x")
[ "$AUT" = "essentials=9,follow_up_plus=6,win_back_recall=7,membership_package=6,industry_events=5,industry_restaurants_walk_ins=5,industry_education_tours=5,ai_call_back=1" ] \
  && [ "$(q "select count(*) from public.pricing_automations")" = 44 ] && ok "44 automations: 9 + 6 + 7 + 6 + 5 + 5 + 5 + 1" || bad "automations: $AUT"
INC=$(q "select string_agg(k.pack_code || ':' || (select string_agg(left(i.inclusion, 3), '/' order by p.sort_order) from public.pricing_automation_pack_plans i join public.pricing_plans p using (catalog_version, plan_code) where i.pack_code = k.pack_code), ',' order by k.sort_order) from public.pricing_automation_packs k")
[ "$INC" = "essentials:inc/inc/inc/inc,follow_up_plus:add/inc/inc/inc,win_back_recall:add/inc/inc/inc,membership_package:add/inc/inc/inc,industry_events:if_/if_/inc/inc,industry_restaurants_walk_ins:if_/if_/inc/inc,industry_education_tours:if_/if_/inc/inc,ai_call_back:not/not/inc/inc" ] \
  && ok "essentials on every plan; three packs add-on on Core, included from Nova; industry packs yours on Core and Nova; all 44 on Apex and Custom" || bad "inclusion: $INC"
[ "$(q "select count(*) from public.pricing_automations a where (select count(*) from public.pricing_automation_pack_plans i where i.pack_code = a.pack_code and i.inclusion = 'included' and i.plan_code in ('plan_apex','plan_custom')) <> 2")" = 0 ] \
  && [ "$(q "select count(*) from public.pricing_automations a join public.pricing_automation_pack_plans i using (catalog_version, pack_code) where i.plan_code = 'plan_nova' and i.inclusion = 'included'")" = 28 ] \
  && ok "Apex and Custom include all 44; Nova includes 28 outright (all but the industry packs, which are its own industry's only, and AI call-back)" || bad "per plan totals"

# prices are written once (ARC-6)
for t in pricing_plans pricing_plan_limits pricing_addons pricing_addon_plans pricing_overage pricing_automations; do
  [ "$(q "update public.$t set catalog_version = catalog_version" 2>&1 | grep -c IMMUTABLE)" = 1 ] && [ "$(q "delete from public.$t" 2>&1 | grep -c IMMUTABLE)" = 1 ] || { bad "$t can be edited"; continue; }
done && ok "catalog rows can't be edited or deleted, even by the server (a change is a new catalog version)"
# publishing a later version: insert it and move the current flag in one transaction (rolled back here); a version's
# own values still can't change
[ "$(q "begin; insert into public.pricing_catalog_versions (version) values ('v12'); update public.pricing_catalog_versions set is_current = (version = 'v12');
       select string_agg(version, ',') from public.pricing_catalog_versions where is_current; rollback;")" = v12 ] \
  && [ "$(q "select version from public.pricing_catalog_versions where is_current")" = v11 ] \
  && [ "$(q "update public.pricing_catalog_versions set published_at = now()" 2>&1 | grep -c IMMUTABLE)" = 1 ] \
  && [ "$(q "update public.pricing_catalog_versions set version = 'v99', is_current = false" 2>&1 | grep -c IMMUTABLE)" = 1 ] \
  && [ "$(q "delete from public.pricing_catalog_versions" 2>&1 | grep -c IMMUTABLE)" = 1 ] \
  && ok "a new catalog version can become current in one transaction; nothing else about a version can change" || bad "catalog publication path"
[ "$(q "select count(*) from public.pricing_addons where name ~* '(cost|margin|vendor|profit)'")" = 0 ] && ok "no cost, margin or vendor word in the catalog" || bad "internal words"

# ---- people. as <user digit> <sql> [aal]: runs as that signed in person; prints the first line, or the error code
as() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '${U}$1', 'role', 'authenticated', 'aal', '${3:-aal2}')::text, true);
  set local role authenticated; $2; commit;" 2>&1 | grep -v '^{"sub"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | head -1; }
CAT=$(as 5 "select public.zella_admin_pricing_catalog()")
[ "$(echo "$CAT" | jq -r '[.catalog_version, .currency, (.plans | length), (.addons | length), .automations.total, (.automations.packs | length)] | join("/")')" = "v11/USD/4/40/44/8" ] \
  && ok "catalog read (billing.view): v11, USD, 4 plans, 40 add-ons and packs, 44 automations in 8 packs" || bad "catalog read: $(echo "$CAT" | head -c 300)"
[ "$(echo "$CAT" | jq -c '.plans[2] | [.code, .tier, .name, .monthly.amount_minor, .yearly.amount_minor, .setup_fee.amount_minor, .limits.minutes, .limits.users, .limits.rollover_max_minutes, .overage.emails.amount_millicents]')" = '["plan_apex","apex","Apex",109900,1099000,79900,1750,"unlimited",350,300]' ] \
  && ok "catalog read: a plan's prices in cents, limits (unlimited as a word), overage in thousandths of a cent" || bad "catalog plan: $(echo "$CAT" | jq -c '.plans[2]')"
[ "$(echo "$CAT" | jq -c '[.plans[3].yearly, .plans[3].priced_per_business, (.plans[3].limits | has("knowledge_words"))]')" = '[null,true,false]' ] && ok "catalog read: Custom is priced per business, its yearly price quoted, unstated limits absent" || bad "custom read"
[ "$(echo "$CAT" | jq -c '.addons[] | select(.code == "extra_phone_number") | [.plans.core.max_quantity, .plans.nova.max_quantity, .plans.apex.max_quantity, .plans.custom.price.amount_minor]')" = '[2,5,10,1500]' ] \
  && ok "catalog read: extra numbers up to 2, 5 and 10" || bad "addon read"
[ "$(echo "$CAT" | jq -c '.automations.packs[1] | [.code, .addon_code, .plans.core, .plans.nova, (.automations | length)]')" = '["follow_up_plus","follow_up_plus_pack","add_on","included",6]' ] \
  && ok "catalog read: a pack's automations and inclusion per plan" || bad "pack read: $(echo "$CAT" | jq -c '.automations.packs[1]')"
echo "$CAT" | grep -qiE 'cost|margin|profit|vendor' && bad "the catalog answer names a cost" || ok "the catalog answer holds customer prices and limits only"
for who in 4 3 2; do [ "$(as $who "select public.zella_admin_pricing_catalog()")" = NOT_ALLOWED ] || bad "catalog read by user $who"; done && ok "catalog read refused to a non admin, a business owner and an admin without billing.view"
[ "$(as 5 "select public.zella_admin_pricing_catalog()" aal1)" = MFA_REQUIRED ] && ok "catalog read needs a two step sign in" || bad "catalog aal1"

# ---- tiers: expand, old rows keep working (DB-6)
EV() { as 6 "select (public.zella_plan_evaluate('{\"tier\":\"$1\",\"billing_interval\":\"monthly\",\"trial_enabled\":false,\"price_cents\":23900,\"setup_fee_cents\":19900,\"minutes\":200,\"texts\":400,\"emails\":1000,\"team_seats\":2,\"phone_numbers\":1,\"locations\":1,\"languages\":[\"en\",\"es\"]}'::jsonb))->>'ok'"; }
[ "$(EV core)/$(EV nova)/$(EV apex)/$(EV custom)/$(EV base)/$(EV pro)/$(EV gold)" = "true/true/true/true/true/true/false" ] && ok "a plan may be saved on core, nova, apex, custom, and still base or pro; gold is refused" || bad "evaluate tiers: $(EV core)/$(EV gold)"
BN=$(mk 'Test Nova Salon'); BC=$(mk 'Test Custom Group'); BX=$(mk 'Test No Plan Cafe')
q "insert into public.business_members (business_id, user_id, role, status) values ('$BN','${U}3','owner','active')" > /dev/null
save() { as 6 "select public.zella_admin_plan_save('$1', '{\"tier\":\"$2\",\"billing_interval\":\"$3\",\"trial_enabled\":false,\"price_cents\":$4,\"setup_fee_cents\":$5,\"minutes\":$6,\"texts\":800,\"emails\":2500,\"team_seats\":5,\"phone_numbers\":1,\"locations\":1,\"languages\":[\"en\",\"es\"]}'::jsonb, '{\"costs_not_configured\":\"test values only\",\"below_target_margin\":\"test values only\",\"loss\":\"test values only\"}'::jsonb, 'price-test-$2-$3')->>'result'"; }
[ "$(save "$BN" nova monthly 49900 34900 600)" = saved ] && [ "$(save "$BC" custom monthly 249999 199900 4000)" = saved ] && ok "plans saved on nova and custom (Custom priced per business)" || bad "save: $(save "$BN" nova monthly 49900 34900 600)"
PG() { as 5 "select (public.zella_admin_plans_page('$1'::jsonb)) #>> '{$2}'"; }
[ "$(PG '{"search":"test "}' totals,by_tier | jq -cS .)" = '{"apex":0,"base":1,"core":0,"custom":1,"nova":1,"pro":1}' ] && ok "plans page counts every tier, old and new" || bad "by_tier: $(PG '{"search":"test "}' totals,by_tier)"
NM() { as 5 "select string_agg(r->>'business_name' || ':' || (r #>> '{plan,name}'), ',' order by r->>'business_name') from jsonb_array_elements(public.zella_admin_plans_page('$1'::jsonb)->'rows') r"; }
[ "$(NM '{"tier":"base"}')" = "Test Old Base Co:Base" ] && [ "$(NM '{"tier":"pro"}')" = "Test Old Pro Co:Pro" ] && [ "$(NM '{"tier":"nova"}')" = "Test Nova Salon:Nova" ] && [ "$(NM '{"tier":"custom"}')" = "Test Custom Group:Custom" ] \
  && ok "the tier filter and plan names work for base, pro, nova and custom" || bad "tier filter: $(NM '{"tier":"base"}') $(NM '{"tier":"nova"}')"
[ "$(as 5 "select public.zella_admin_plans_page('{\"tier\":\"gold\"}'::jsonb)")" = INVALID_INPUT ] && ok "an unknown tier is still refused" || bad "gold tier"
[ "$(q "select public.zella_plan_limits('$BOLD1') ->> 'team_members'")/$(q "select (public.zella_entitlement_allows('$BOLD1', 'phone_numbers', 1))")" = "3/t" ] && ok "an old base plan's limits still apply after the change" || bad "old limits: $(q "select public.zella_plan_limits('$BOLD1')")"
[ "$(q "insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, minutes, texts, emails, team_seats, phone_numbers, locations, languages, idempotency_key, values_hash) values ('$BX', 1, 'gold', 'monthly', 1, 1, 1, 1, 1, 1, 1, array['en'], 'price-gold-1', 'h')" 2>&1 | grep -c business_plans_tier_check)" = 1 ] \
  && ok "the table refuses an unknown tier too (constraint, DB-8)" || bad "tier constraint"

# ---- the discount (P3): math, never the setup fee, audit, idempotency
DS() { as ${4:-6} "select public.zella_admin_plan_discount_set('$1', $2, '$3')"; }
fee() { as 5 "select (public.zella_admin_plan_pricing('$1')) #>> '{$2}'"; }
[ "$(DS "$BN" 0 disc-nova-0000 | jq -r .result)" = unchanged ] && [ "$(q "select count(*) from public.business_plan_discounts")" = 0 ] && ok "0% with no discount before changes nothing" || bad "0%: $(DS "$BN" 0 disc-nova-0000)"
[ "$(fee "$BN" plan_fee,amount_minor)/$(fee "$BN" plan_fee,discount_minor)/$(fee "$BN" setup_fee,amount_minor)/$(fee "$BN" discount)" = "49900/0/34900/" ] && ok "no discount: plan fee 49900, setup fee 34900" || bad "no discount: $(as 5 "select public.zella_admin_plan_pricing('$BN')")"
R=$(DS "$BN" 1000 disc-nova-1000)
[ "$(echo "$R" | jq -r '[.result, .percent_bp, .prices.plan_fee.amount_minor, .prices.plan_fee.discount_minor, .prices.plan_fee.list_minor, .prices.setup_fee.amount_minor, .prices.currency] | join("/")')" = "saved/1000/44910/4990/49900/34900/USD" ] \
  && ok "10%: Nova 49900 -> 44910, setup fee stays 34900" || bad "10%: $R"
[ "$(DS "$BC" 3300 disc-cust-3300 | jq -r '[.prices.plan_fee.amount_minor, .prices.setup_fee.amount_minor] | join("/")')" = "167499/199900" ] && ok "33%: 249999 x 0.67 = 167499.33 -> 167499 cents (half up), setup 199900 untouched" || bad "33%"
[ "$(q "select public.zella_plan_fee_after_discount(23900, 1250)")/$(q "select public.zella_plan_fee_after_discount(23900, 3333)")/$(q "select public.zella_plan_fee_after_discount(1, 5000)")/$(q "select public.zella_plan_fee_after_discount(3, 5000)")" = "20913/15934/1/2" ] \
  && ok "rounding is integer cents, half up: 20912.5 -> 20913, 15934.13 -> 15934, 0.5 -> 1, 1.5 -> 2" || bad "rounding"
[ "$(DS "$BC" 10000 disc-cust-10000 | jq -r '[.prices.plan_fee.amount_minor, .prices.plan_fee.discount_minor, .prices.setup_fee.amount_minor] | join("/")')" = "0/249999/199900" ] && ok "100%: plan fee 0, setup fee still 199900" || bad "100%"
[ "$(DS "$BX" 1500 disc-none-1500 | jq -c '[.result, .prices.plan, .prices.plan_fee, .prices.discount.percent_bp]')" = '["saved",null,null,1500]' ] && ok "a business with no plan yet keeps its discount for when one is saved" || bad "no plan discount"
[ "$(DS "$BN" 1000 disc-nova-1000 | jq -r .result)" = duplicate ] && [ "$(DS "$BN" 2000 disc-nova-1000)" = IDEMPOTENCY_CONFLICT ] && [ "$(DS "$BN" 1000 disc-nova-again | jq -r .result)" = unchanged ] \
  && ok "the same key answers the first result; another percent on it is refused; the same percent changes nothing" || bad "idempotency"
for v in -1 10001 null; do [ "$(DS "$BN" $v disc-bad-value)" = INVALID_INPUT ] || bad "percent $v accepted"; done
[ "$(DS "$BN" 500 short)" = INVALID_INPUT ] && [ "$(DS 00000000-0000-0000-0000-000000000000 500 disc-missing-biz)" = NOT_FOUND ] && ok "a percent outside 0 to 100, a short key, or an unknown business is refused" || bad "input checks"
[ "$(q "select count(*) from public.business_plan_discounts")" = 4 ] && ok "exactly four discount rows (refusals and repeats wrote nothing)" || bad "discount rows: $(q "select count(*) from public.business_plan_discounts")"
AUD=$(q "select string_agg(coalesce(old_data ->> 'percent_bp', '-') || '>' || (new_data ->> 'percent_bp') || ':' || (user_id = '${U}6')::text || ':' || entity_type, ',' order by created_at, (new_data ->> 'percent_bp')::int) from public.audit_logs where action = 'billing.plan_discount_set'")
[ "$AUD" = "->1000:true:business_plan_discount,->3300:true:business_plan_discount,3300>10000:true:business_plan_discount,->1500:true:business_plan_discount" ] \
  && ok "one audit row per change, with before and after and who entered it (DB-13)" || bad "audit: $AUD"
[ "$(q "select count(*) from public.business_plan_discounts d join public.audit_logs a on a.entity_id = d.id and a.business_id = d.business_id where d.entered_by = a.user_id")" = 4 ] && ok "each discount row names who entered it, matching its audit row" || bad "entered_by"
[ "$(fee "$BN" discount,entered_by,email)/$(fee "$BN" discount,percent_bp)" = "billing@price.test/1000" ] && ok "the pricing read shows who entered the discount" || bad "entered by read"
[ "$(q "update public.business_plan_discounts set percent_bp = 0" 2>&1 | grep -c IMMUTABLE)" = 1 ] && ok "a discount row is never edited (a change is a new row)" || bad "discount editable"
# a save that changed nothing keeps its key: a late retry after a newer change answers the same and never undoes it
NBX=$(q "select count(*) from public.business_plan_discounts where business_id = '$BX'")
[ "$(DS "$BX" 1500 disc-none-same | jq -r .result)" = unchanged ] && [ "$(DS "$BX" 2500 disc-none-2500 | jq -r .result)" = saved ] \
  && [ "$(DS "$BX" 1500 disc-none-same | jq -r '[.result, .percent_bp] | join("/")')" = unchanged/1500 ] && [ "$(fee "$BX" discount,percent_bp)" = 2500 ] \
  && [ "$(DS "$BX" 3000 disc-none-same)" = IDEMPOTENCY_CONFLICT ] && [ "$(q "select count(*) from public.business_plan_discounts where business_id = '$BX'")" = $((NBX + 1)) ] \
  && [ "$(q "select count(*) from public.audit_logs where action = 'billing.plan_discount_set' and business_id = '$BX'")" = $((NBX + 1)) ] \
  && ok "an unchanged save holds its key: its retry after a newer change answers unchanged and leaves 25% in force; another percent on it is refused" \
  || bad "unchanged receipt: $(DS "$BX" 1500 disc-none-same) now $(fee "$BX" discount,percent_bp)"
[ "$(q "update public.business_plan_discount_receipts set percent_bp = 0" 2>&1 | grep -c IMMUTABLE)" = 1 ] && ok "a receipt is never edited" || bad "receipt editable"

# ---- who may enter and read (TEN-7)
[ "$(DS "$BN" 500 disc-role-0001 5)" = NOT_ALLOWED ] && ok "billing.view alone can't enter a discount" || bad "reader wrote"
[ "$(DS "$BN" 500 disc-role-0002 3)" = NOT_ALLOWED ] && ok "a business's own owner can't enter a discount (cross-tenant and wrong role)" || bad "owner wrote"
[ "$(DS "$BN" 500 disc-role-0003 4)" = NOT_ALLOWED ] && [ "$(DS "$BN" 500 disc-role-0004 2)" = NOT_ALLOWED ] && ok "a non admin and a support admin can't either" || bad "others wrote"
[ "$(as 6 "select public.zella_admin_plan_discount_set('$BN', 500, 'disc-role-0005')" aal1)" = MFA_REQUIRED ] && ok "entering a discount needs a two step sign in" || bad "aal1 write"
[ "$(DS "$BN" 9000 disc-owner-9000 1 | jq -r .prices.plan_fee.amount_minor)" = 4990 ] && ok "a Zella Voice owner may enter any percent (90%: 4990)" || bad "owner admin"
[ "$(as 3 "select public.zella_admin_plan_pricing('$BN')")" = NOT_ALLOWED ] && [ "$(as 3 "select public.zella_admin_plan_pricing('$BOLD1')")" = NOT_ALLOWED ] && ok "a business owner can't read effective prices, their own or another's" || bad "owner read"
[ "$(as 2 "select public.zella_admin_plan_pricing('$BN')")" = NOT_ALLOWED ] && [ "$(as 5 "select public.zella_admin_plan_pricing('$BN')" aal1)" = MFA_REQUIRED ] && ok "pricing read needs billing.view and a two step sign in" || bad "pricing read roles"
[ "$(as 4 "select public.zella_plan_effective_prices('$BN')")" = permission ] || [ "$(as 4 "select public.zella_plan_effective_prices('$BN')" | grep -c 'permission denied')" = 1 ] && ok "the internal price helper can't be called by a signed in user" || bad "helper callable"
[ "$(fee "$BOLD2" plan_fee,amount_minor)/$(fee "$BOLD2" discount)" = "19900/" ] && ok "another business's price is untouched by these discounts" || bad "cross business price"

# ---- the rollback refuses while customer data uses the new parts, and changes nothing
NOW=$(snapshot) || bad "snapshot before the blocked rollback"
[ "$("${P[@]}" -f "$RB" 2>&1 | grep -c ROLLBACK_BLOCKED)" = 1 ] && same "$NOW" && ok "rollback refuses (ROLLBACK_BLOCKED) while a business is on a new tier or has a discount; nothing changed" || bad "rollback with data"
# a discount alone blocks it too: with no plan on a new tier left (test rows only), the discount guard is what refuses
q "delete from public.business_plans where tier not in ('base', 'pro')" > /dev/null
ND=$(q "select count(*) from public.business_plan_discounts"); NOW=$(snapshot) || bad "snapshot before the discount only rollback"
[ "$(q "select count(*) from public.business_plans where tier not in ('base', 'pro')")" = 0 ] && [ "$ND" -gt 0 ] \
  && [ "$("${P[@]}" -f "$RB" 2>&1 | grep -c 'ROLLBACK_BLOCKED: a plan discount')" = 1 ] && same "$NOW" && [ "$(q "select count(*) from public.business_plan_discounts")" = "$ND" ] \
  && ok "rollback refuses on a discount alone (no new tier plan); every discount row is kept" || bad "discount only rollback"
# a receipt alone blocks it too (a first 0% save leaves a receipt and no discount): receipts are customer records (DB-4)
q "delete from public.business_plan_discounts" > /dev/null
q "insert into public.business_plan_discount_receipts (business_id, idempotency_key, percent_bp, discount_id) values ('$BOLD2', 'disc-receipt-only', 0, null)
   on conflict do nothing" > /dev/null
NR=$(q "select count(*) from public.business_plan_discount_receipts"); NOW=$(snapshot) || bad "snapshot before the receipt only rollback"
[ "$(q "select count(*) from public.business_plan_discounts")" = 0 ] && [ "$NR" -gt 0 ] \
  && [ "$("${P[@]}" -f "$RB" 2>&1 | grep -c 'ROLLBACK_BLOCKED: a discount save receipt')" = 1 ] && same "$NOW" && [ "$(q "select count(*) from public.business_plan_discount_receipts")" = "$NR" ] \
  && ok "rollback refuses on a save receipt alone (no discount, no new tier plan); every receipt is kept" || bad "receipt only rollback"

# ---- drift
q "create or replace function public.zella_admin_pricing_catalog() returns jsonb language sql as \$\$ select '{}'::jsonb \$\$" > /dev/null
[ "$("${P[@]}" -f "$F" 2>&1 | grep -c VERSION_MISMATCH)" -ge 1 ] && ok "apply refuses a changed function (VERSION_MISMATCH)" || bad "apply drift"
[ "$("${P[@]}" -f "$RB" 2>&1 | grep -c ROLLBACK_DRIFT)" -ge 1 ] && ok "rollback refuses a changed function (ROLLBACK_DRIFT)" || bad "rollback drift"

echo "$passes passed, $fails failed"; [ $fails -eq 0 ]
