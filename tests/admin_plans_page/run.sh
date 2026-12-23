#!/bin/bash
# The Plans and offers page's database reads (sql/zella_admin_plans_page.sql):
#   zella_admin_plans_page(p jsonb)   one page of business plans (each business's own versioned plan) or of the shared
#                                     plans, with exact totals: businesses on each version, subscriptions by status
#   zella_admin_offers_page(p jsonb)  one page of offers and promotions: status, dates, redemptions and businesses
# Isolated server only (tests/lib/build_live.sh); never production (QA-1). Fake data only (SEC-4): no real price, plan
# or offer is seeded; every amount below is a made-up test value. Nothing here calls Stripe.
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZT_DB:-zella_plansbe}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "${ZPG_HOST:-/var/lib/postgresql/zella-sec}" "${ZPG_PORT:-55433}" "$DB" || exit 1   # its own database: never another server's, never the shared template
. "$REPO/tests/lib/own_state.sh" zella_admin_plans_page   # applied (sql/MANIFEST): the state before it, then production now
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" $DB ${zown_until:+--until "$zown_until"} || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1"; }
fails=0; ok() { echo "PASS $*"; }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_admin_plans_page.sql"; RB="$REPO/sql/rollback/zella_admin_plans_page_rollback.sql"
fns() { q "select count(*) from pg_proc where proname in ('zella_admin_plans_page','zella_admin_offers_page')"; }
state() { fns; }

# apply, again, roll back, again, apply again
if ! zown_now; then
[ "$(state)" = 0 ] || bad "a clean database to start with: $(state)"
fi
if ! zown_now; then
"${P[@]}" -f "$F" > /dev/null && [ "$(state)" = 2 ] && ok "applies (two functions)" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
"${P[@]}" -f "$F" > /dev/null && [ "$(state)" = 2 ] && ok "applies again" || bad "second apply"
"${P[@]}" -f "$RB" > /dev/null && [ "$(state)" = 0 ] && ok "rollback removes all of it" || bad "rollback: $(state)"
"${P[@]}" -f "$RB" > /dev/null && [ "$(state)" = 0 ] && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null && [ "$(state)" = 2 ] && ok "applies again after the rollback" || bad "re-apply"
fi
SD=$(q "select string_agg(p.proname || ':' || p.prosecdef || ':' || coalesce(array_to_string(p.proconfig, ','), '-'), ';' order by p.proname) from pg_proc p where proname in ('zella_admin_plans_page','zella_admin_offers_page')")
[ "$SD" = "zella_admin_offers_page:true:search_path=public;zella_admin_plans_page:true:search_path=public" ] && ok "both are security definer with a pinned search_path (SEC-5)" || bad "definer/search_path: $SD"

# people: 1 a Zella Voice owner, 2 a support admin with businesses.view only (no billing.view), 3 a business owner
# (member, not an admin), 4 a signed in user who isn't an admin, 5 a read only admin with billing.view only
U=c6000000-0000-0000-0000-00000000000
q "insert into auth.users (id, email, invited_at) values ('${U}1','admin@plans.test',now()), ('${U}2','support@plans.test',now()),
   ('${U}3','owner@plans.test',now()), ('${U}4','someone@plans.test',now()), ('${U}5','reader@plans.test',now())" > /dev/null
q "insert into public.platform_admins (user_id, role) values ('${U}1','zella_owner'), ('${U}2','support_admin'), ('${U}5','read_only_admin')" > /dev/null
q "delete from public.platform_role_permissions where role in ('support_admin','read_only_admin');
   insert into public.platform_role_permissions (role, permission) values ('support_admin','businesses.view'), ('read_only_admin','billing.view')" > /dev/null
# as <user digit> <sql> [aal]: runs as that signed in person; prints the first line, or the error code
as() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '${U}$1', 'role', 'authenticated', 'aal', '${3:-aal2}')::text, true);
  set local role authenticated; $2; commit;" 2>&1 | grep -v '^{"sub"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | head -1; }
pl() { as "${3:-1}" "select (public.zella_admin_plans_page('$1'::jsonb)) #>> '{$2}'"; }
of() { as "${3:-1}" "select (public.zella_admin_offers_page('$1'::jsonb)) #>> '{$2}'"; }
plr() { as "${2:-1}" "select public.zella_admin_plans_page('$1'::jsonb)"; }
ofr() { as "${2:-1}" "select public.zella_admin_offers_page('$1'::jsonb)"; }
names() { as 1 "select string_agg(r->>'business_name', ',' order by o) from jsonb_array_elements(public.zella_admin_plans_page('$1'::jsonb)->'rows') with ordinality x(r, o)"; }

# businesses (fake): Alpha (plan v1 then v2, active, period started before v2 so v1 is in force), Beta (pro yearly v1,
# trial), Gamma (no plan of its own, a subscription on a shared plan), Delta (v1, past due), Echo (no plan, nothing)
mk() { q "insert into public.businesses (name, onboarding_status, created_at) values ('$1', '$2', now() - interval '30 days') returning id" | head -1; }
BA=$(mk 'Alpha Plumbing' active); BB=$(mk 'Beta Salon' active); BC=$(mk 'Gamma Dental' active); BD=$(mk 'Delta Cafe' owner_setup); BE=$(mk 'Echo Garage' started)
q "insert into public.business_members (business_id, user_id, role, status) values ('$BA','${U}3','owner','active')" > /dev/null
plan() { # business version tier interval price setup minutes days_ago by
  q "insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, setup_fee_cents, minutes, texts, emails, team_seats,
       phone_numbers, locations, languages, trial_enabled, overage_cents_per_minute, contact_limits, effective_from, idempotency_key, values_hash, created_by, created_at)
     values ('$1', $2, '$3', '$4', $5, $6, $7, 500, 1000, 3, 1, 1, array['en'], false, null, '{}', now() - interval '$8 days', 'test-key-$1-$2', 'h', '${9}', now() - interval '$8 days')" > /dev/null; }
plan "$BA" 1 base monthly 12345 1000 300 20 "${U}1"
plan "$BA" 2 pro monthly 23456 0 600 1 "${U}5"
plan "$BB" 1 pro yearly 99999 0 900 10 "${U}1"
plan "$BD" 1 base monthly 11111 0 200 5 "${U}1"
SH1=$(q "insert into public.plans (name, slug, description, limits, features, is_active, updated_at) values ('Test Shared One', 'test-shared-one', 'fake', '{\"voice_minutes\": 100}', '{}', true, now() - interval '3 days') returning id" | head -1)
SH2=$(q "insert into public.plans (name, slug, limits, is_active) values ('Test Shared Two', 'test-shared-two', '{}', false) returning id" | head -1)
q "insert into public.audit_logs (user_id, action, entity_type, entity_id, created_at) values ('${U}1', 'plan.updated', 'plan', '$SH1', now() - interval '3 days')" > /dev/null
sub() { q "insert into public.subscriptions (business_id, plan_id, status, billing_interval, current_period_start, current_period_end, trial_start_at, trial_end_at)
            values ('$1', $2, '$3', '$4', now() - interval '$5 days', now() + interval '20 days', now() - interval '1 day', now() + interval '4 days')" > /dev/null; }
sub "$BA" null active monthly 10; sub "$BB" null trial yearly 1; sub "$BC" "'$SH1'" active monthly 10; sub "$BD" null past_due monthly 10

# ---- who may run them (TEN-7, SEC-6, SEC-9)
for f in plans offers; do
  [ "$(as 4 "select public.zella_admin_${f}_page('{}'::jsonb)")" = NOT_ALLOWED ] && ok "$f: a signed in user who isn't an admin is refused" || bad "$f non admin"
  [ "$(as 3 "select public.zella_admin_${f}_page('{}'::jsonb)")" = NOT_ALLOWED ] && ok "$f: a business's own owner is refused (cross-tenant)" || bad "$f business owner"
  [ "$(as 2 "select public.zella_admin_${f}_page('{}'::jsonb)")" = NOT_ALLOWED ] && ok "$f: an admin role without billing.view is refused" || bad "$f no billing.view: $(as 2 "select public.zella_admin_${f}_page('{}'::jsonb)")"
  [ "$(as 1 "select public.zella_admin_${f}_page('{}'::jsonb)" aal1)" = MFA_REQUIRED ] && ok "$f: an admin without two step sign in is refused" || bad "$f aal1: $(as 1 "select public.zella_admin_${f}_page('{}'::jsonb)" aal1)"
  [ "$(as 5 "select public.zella_admin_${f}_page('{}'::jsonb)" aal1)" = MFA_REQUIRED ] && ok "$f: billing.view without two step sign in is refused" || bad "$f reader aal1"
  [ "$(as 5 "select jsonb_typeof(public.zella_admin_${f}_page('{}'::jsonb))")" = object ] && ok "$f: billing.view with two step sign in may read" || bad "$f reader: $(as 5 "select public.zella_admin_${f}_page('{}'::jsonb)")"
done
PRIV=$(q "select string_agg(has_function_privilege(r, f, 'execute')::text, ',' order by r, f) from unnest(array['anon','public']) r,
  unnest(array['public.zella_admin_plans_page(jsonb)','public.zella_admin_offers_page(jsonb)']) f")
[ "$PRIV" = "false,false,false,false" ] && ok "signed out callers can run neither" || bad "anon/public execute: $PRIV"
NOAUTH=$("${P[@]}" -c "select public.zella_admin_plans_page('{}'::jsonb)" 2>&1 | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | head -1)
[ "$NOAUTH" = NOT_ALLOWED ] && ok "server code without a signed in admin is refused too (fails closed)" || bad "no session: $NOAUTH"

# ---- plans page, business view: totals
[ "$(pl '{}' view)/$(pl '{}' size)/$(pl '{}' page)/$(pl '{}' total)" = "business/25/0/5" ] && ok "defaults: business plans, 25 a page, page 0, five businesses" || bad "defaults: $(plr '{}' | head -c 300)"
[ "$(pl '{}' totals,with_plan)/$(pl '{}' totals,without_plan)" = 3/2 ] && ok "exact totals: 3 businesses with a plan of their own, 2 without" || bad "with/without: $(pl '{}' totals)"
[ "$(pl '{}' totals,by_version,1)/$(pl '{}' totals,by_version,2)" = 2/1 ] && ok "businesses on each version: 2 on version 1, 1 on version 2" || bad "by_version: $(pl '{}' totals,by_version)"
[ "$(pl '{}' totals,by_tier,base)/$(pl '{}' totals,by_tier,pro)" = 1/2 ] && ok "businesses by tier of the current version: 1 base, 2 pro" || bad "by_tier: $(pl '{}' totals,by_tier)"
SBS=$(pl '{}' totals,subscriptions_by_status)
[ "$(echo "$SBS" | jq -c '{active, trial, past_due, none}')" = '{"active":2,"trial":1,"past_due":1,"none":1}' ] && ok "subscriptions by status: 2 active, 1 trial, 1 past due, 1 none" || bad "subscriptions_by_status: $SBS"
[ "$(names '{}')" = "Alpha Plumbing,Beta Salon,Delta Cafe,Echo Garage,Gamma Dental" ] && ok "rows by business name" || bad "order: $(names '{}')"

# ---- a row: Alpha's own plan, never another business's (cross-tenant inside the answer)
ROW=$(as 1 "select r from jsonb_array_elements(public.zella_admin_plans_page('{}'::jsonb)->'rows') r where r->>'business_id' = '$BA'")
[ "$(echo "$ROW" | jq -r '[.plan.name, .plan.tier, .plan.current_version, .plan.versions, .plan.in_force_version, .plan.status] | join("/")')" = "Pro/pro/2/2/1/next_period" ] \
  && ok "Alpha: Pro, version 2 of 2 saved, version 1 in force this period (status next_period)" || bad "alpha plan: $(echo "$ROW" | jq -c .plan)"
[ "$(echo "$ROW" | jq -cS '.plan.price')" = '{"amount_minor":23456,"currency":"USD","interval":"monthly"}' ] && ok "price exactly as stored: integer minor units and currency (DB-11)" || bad "price: $(echo "$ROW" | jq -c .plan.price)"
[ "$(echo "$ROW" | jq -cS '.plan.setup_fee')" = '{"amount_minor":0,"currency":"USD"}' ] && [ "$(echo "$ROW" | jq -c '.plan.overage_per_minute')" = null ] && ok "setup fee and pay as you go rate (none) as stored" || bad "setup/overage: $(echo "$ROW" | jq -c '.plan.setup_fee, .plan.overage_per_minute')"
[ "$(echo "$ROW" | jq -c '.plan.limits | {minutes, texts, emails, team_seats, phone_numbers, locations, languages, trial_enabled}')" = '{"minutes":600,"texts":500,"emails":1000,"team_seats":3,"phone_numbers":1,"locations":1,"languages":["en"],"trial_enabled":false}' ] \
  && ok "the limits summary of the current version" || bad "limits: $(echo "$ROW" | jq -c .plan.limits)"
[ "$(echo "$ROW" | jq -r '.plan.last_changed_by.email')" = reader@plans.test ] && [ "$(q "select '$(echo "$ROW" | jq -r .plan.last_changed_at)'::timestamptz = created_at from public.business_plans where business_id = '$BA' and version = 2")" = t ] \
  && ok "last changed at and by: the newest version's time and the admin who saved it" || bad "last changed: $(echo "$ROW" | jq -c '.plan.last_changed_at, .plan.last_changed_by')"
[ "$(echo "$ROW" | jq -r '.subscription.status + "/" + .business_state')" = active/active ] && ok "Alpha's subscription and state" || bad "alpha sub: $(echo "$ROW" | jq -c '.subscription, .business_state')"
[ "$(as 1 "select count(*) from jsonb_array_elements(public.zella_admin_plans_page('{}'::jsonb)->'rows') r where r::text like '%values_hash%' or r::text like '%idempotency%' or r::text like '%test-key%' or r::text like '%acknowledged%'")" = 0 ] \
  && ok "no idempotency keys, hashes or internal fields in any row" || bad "a row leaks internals"
BETA=$(as 1 "select r from jsonb_array_elements(public.zella_admin_plans_page('{}'::jsonb)->'rows') r where r->>'business_id' = '$BB'")
[ "$(echo "$BETA" | jq -r '[.plan.current_version, .plan.in_force_version, .plan.status, .plan.price.amount_minor, .plan.price.interval, .subscription.status] | join("/")')" = "1/1/current/99999/yearly/trial" ] \
  && ok "Beta: its own yearly plan in force, on trial (never Alpha's values)" || bad "beta: $BETA"
GAM=$(as 1 "select r from jsonb_array_elements(public.zella_admin_plans_page('{}'::jsonb)->'rows') r where r->>'business_id' = '$BC'")
[ "$(echo "$GAM" | jq -c '[.plan, .subscription.status, .subscription.shared_plan_name]')" = '[null,"active","Test Shared One"]' ] && ok "Gamma: no plan of its own, its subscription names the shared plan" || bad "gamma: $GAM"

# ---- filters (SEC-13)
[ "$(names '{"plan":"none"}')" = "Echo Garage,Gamma Dental" ] && [ "$(pl '{"plan":"none"}' total)" = 2 ] && ok "plan none: businesses without a plan of their own" || bad "plan none: $(names '{"plan":"none"}')"
[ "$(names '{"plan":"saved"}')" = "Alpha Plumbing,Beta Salon,Delta Cafe" ] && ok "plan saved" || bad "plan saved"
[ "$(names '{"tier":"base"}')" = "Delta Cafe" ] && [ "$(names '{"tier":"pro"}')" = "Alpha Plumbing,Beta Salon" ] && ok "tier filter (current version)" || bad "tier"
[ "$(names '{"subscription":"none"}')" = "Echo Garage" ] && [ "$(names '{"subscription":"past_due"}')" = "Delta Cafe" ] && ok "subscription status filter, none included" || bad "subscription filter"
[ "$(names '{"search":"  sAlOn "}')" = "Beta Salon" ] && [ "$(pl '{"search":"salon"}' totals,with_plan)" = 1 ] && ok "search by business name, totals follow the search" || bad "search: $(names '{"search":"salon"}')"
[ "$(pl '{"search":"%"}' total)" = 0 ] && [ "$(pl '{"search":"_"}' total)" = 0 ] && ok "search wildcards are plain text" || bad "wildcards: $(pl '{"search":"%"}' total)"
[ "$(plr '{"view":"everything"}')" = INVALID_INPUT ] && [ "$(plr '{"tier":"gold"}')" = INVALID_INPUT ] && [ "$(plr '{"subscription":"happy"}')" = INVALID_INPUT ] && [ "$(plr '{"plan":"maybe"}')" = INVALID_INPUT ] \
  && ok "an unknown view, tier, subscription or plan filter is refused" || bad "unknown filters"
LONG=$(printf 'x%.0s' $(seq 1 81))
[ "$(plr "{\"search\":\"$LONG\"}")" = INVALID_INPUT ] && [ "$(plr '{"search":5}')" = INVALID_INPUT ] && ok "a search over 80 characters, or not text, is refused" || bad "search checks"
[ "$(plr '[]')" = INVALID_INPUT ] && ok "a request that isn't an object is refused" || bad "array request"
[ "$(pl '{"size":7}' size)" = 25 ] && [ "$(pl '{"size":50}' size)" = 50 ] && [ "$(pl '{"size":"100"}' size)" = 100 ] && ok "page size 25, 50 or 100" || bad "size"

# ---- shared view
[ "$(pl '{"view":"shared"}' total)/$(pl '{"view":"shared"}' totals,active)/$(pl '{"view":"shared"}' totals,inactive)" = "$(q "select count(*) || '/' || count(*) filter (where is_active) || '/' || count(*) filter (where not is_active) from public.plans")" ] \
  && ok "shared plans: exact totals, active and inactive" || bad "shared totals: $(pl '{"view":"shared"}' totals)"
SR=$(as 1 "select r from jsonb_array_elements(public.zella_admin_plans_page('{\"view\":\"shared\",\"search\":\"test shared\"}'::jsonb)->'rows') r where r->>'id' = '$SH1'")
[ "$(echo "$SR" | jq -c '[.name, .status, .current_version, .businesses, .subscriptions_by_status.active, .limits.voice_minutes, .last_changed_by.email, .price]')" = '["Test Shared One","active",null,1,1,100,"admin@plans.test",null]' ] \
  && ok "a shared plan: status, unversioned, 1 business on it, limits as stored, last changed by, no price (stored in dollars and unused)" || bad "shared row: $SR"
[ "$(as 1 "select count(*) from jsonb_array_elements(public.zella_admin_plans_page('{\"view\":\"shared\"}'::jsonb)->'rows') r where r ? 'price_monthly' or r ? 'price_yearly'")" = 0 ] && ok "shared plan prices (numeric dollars, not minor units) never leave the database" || bad "shared price leaked"
[ "$(as 1 "select string_agg(r->>'name', ',' order by o) from jsonb_array_elements(public.zella_admin_plans_page('{\"view\":\"shared\",\"search\":\"test shared\"}'::jsonb)->'rows') with ordinality x(r, o)")" = "Test Shared One,Test Shared Two" ] && ok "shared plans by name, search on name" || bad "shared order"

# ---- offers (fake)
off() { q "insert into public.offers (name, offer_type, status, discount_kind, percent_off_bp, amount_off_cents, currency, duration, starts_at, ends_at, code, max_redemptions, updated_at)
            values ('$1', '$2', '$3', '$4', $5, $6, 'usd', 'once', now() - interval '5 days', now() + interval '25 days', $7, $8, now() - interval '$9 hours') returning id" | head -1; }
O1=$(off 'Test spring promo' promo_code active percent 1500 null "'TESTSPRING'" 100 1)
O2=$(off 'Test welcome credit' fixed_discount draft fixed null 2500 null null 2)
O3=$(off 'Test old promo' percent_discount expired percent 1000 null null null 3)
red() { q "insert into public.offer_redemptions (offer_id, business_id, status, source, idempotency_key, discount_cents) values ('$1', '$2', '$3', 'admin', 'test-redeem-$4', $5)" > /dev/null; }
red "$O1" "$BA" confirmed 1 300; red "$O1" "$BB" pending 2 null; red "$O1" "$BD" cancelled 3 null; red "$O3" "$BA" lapsed 4 null
# the old promo has one confirmed redemption with a known amount and one whose amount was never worked out
red "$O3" "$BB" confirmed 5 400; red "$O3" "$BD" confirmed 6 null
q "insert into public.offer_events (offer_id, kind, from_status, to_status, actor, created_at) values ('$O1', 'transition', 'scheduled', 'active', '${U}1', now() - interval '1 hour')" > /dev/null
q "insert into public.offer_events (offer_id, business_id, kind, actor, created_at) values ('$O1', '$BA', 'claimed', '${U}3', now())" > /dev/null
ONAMES() { as 1 "select string_agg(r->>'name', ',' order by o) from jsonb_array_elements(public.zella_admin_offers_page('$1'::jsonb)->'rows') with ordinality x(r, o) where r->>'name' like 'Test %'"; }
NOFF=$(q "select count(*) from public.offers")
[ "$(of '{}' status)/$(of '{}' size)/$(of '{}' total)/$(of '{}' totals,all)" = "all/25/$NOFF/$NOFF" ] && ok "offers: defaults, exact total" || bad "offers defaults: $(ofr '{}' | head -c 300)"
[ "$(of '{}' totals,active)/$(of '{}' totals,draft)/$(of '{}' totals,expired)" = "$(q "select count(*) filter (where status='active') || '/' || count(*) filter (where status='draft') || '/' || count(*) filter (where status='expired') from public.offers")" ] \
  && ok "offers: totals by status" || bad "offer totals: $(of '{}' totals)"
[ "$(ONAMES '{}')" = "Test spring promo,Test welcome credit,Test old promo" ] && ok "offers: active first, then draft, then expired" || bad "offer order: $(ONAMES '{}')"
OR=$(as 1 "select r from jsonb_array_elements(public.zella_admin_offers_page('{}'::jsonb)->'rows') r where r->>'id' = '$O1'")
[ "$(echo "$OR" | jq -cS '[.status, .offer_type, .code, .max_redemptions, .redemptions, .businesses, .businesses_holding, .discount_confirmed.amount_minor, .discount_confirmed.currency]')" = '["active","promo_code","TESTSPRING",100,{"cancelled":1,"confirmed":1,"failed":0,"lapsed":0,"pending":1,"reversed":0,"total":3},3,2,300,"usd"]' ] \
  && ok "an offer: status, code, redemptions by status, businesses (3 in all, 2 holding it), confirmed discount in minor units" || bad "offer row: $(echo "$OR" | jq -c '[.status, .offer_type, .code, .max_redemptions, .redemptions, .businesses, .businesses_holding, .discount_confirmed]')"
[ "$(echo "$OR" | jq -cS '.discount')" = '{"amount_off_minor":null,"currency":"usd","kind":"percent","percent_off_bp":1500}' ] && ok "an offer's discount as stored (basis points or minor units)" || bad "discount: $(echo "$OR" | jq -c .discount)"
[ "$(echo "$OR" | jq -r '.last_changed_by.email')" = admin@plans.test ] && ok "last changed by: the admin's change, never a business owner's claim" || bad "offer last_changed_by: $(echo "$OR" | jq -c .last_changed_by)"
[ -n "$(echo "$OR" | jq -r '.starts_at // empty')" ] && [ -n "$(echo "$OR" | jq -r '.ends_at // empty')" ] && ok "an offer's dates" || bad "dates"
[ "$(as 1 "select count(*) from jsonb_array_elements(public.zella_admin_offers_page('{}'::jsonb)->'rows') r where r ? 'internal_note' or r ? 'eligibility' or r::text like '%test-redeem%'")" = 0 ] && ok "no internal notes, eligibility rules or redemption keys in a row" || bad "offer row leaks"
O2R=$(as 1 "select r from jsonb_array_elements(public.zella_admin_offers_page('{\"status\":\"draft\"}'::jsonb)->'rows') r where r->>'id' = '$O2'")
[ "$(echo "$O2R" | jq -c '[.discount.amount_off_minor, .discount.currency, .redemptions.total, .businesses, .last_changed_by]')" = '[2500,"usd",0,0,null]' ] && ok "a draft with a fixed amount and no redemptions" || bad "draft row: $O2R"
O3R=$(as 1 "select r from jsonb_array_elements(public.zella_admin_offers_page('{\"status\":\"expired\"}'::jsonb)->'rows') r where r->>'id' = '$O3'")
[ "$(echo "$O3R" | jq -c '[.redemptions.confirmed, .discount_confirmed.amount_minor, .discount_confirmed.currency]')" = '[2,null,"usd"]' ] && [ "$(echo "$O2R" | jq -c '.discount_confirmed.amount_minor')" = 0 ] \
  && ok "a confirmed redemption with an unknown amount makes the confirmed discount unknown (null), never a partial sum; none confirmed is 0" || bad "unknown confirmed discount: $(echo "$O3R" | jq -c '.discount_confirmed') / $(echo "$O2R" | jq -c '.discount_confirmed')"
[ "$(ONAMES '{"status":"expired"}')" = "Test old promo" ] && [ "$(ONAMES '{"search":"spring"}')" = "Test spring promo" ] && [ "$(ONAMES '{"search":"testspring"}')" = "Test spring promo" ] && ok "offers: status filter, search by name or code" || bad "offer filters"
[ "$(ONAMES '{"type":"fixed_discount"}')" = "Test welcome credit" ] && ok "offers: type filter" || bad "offer type filter"
[ "$(ofr '{"status":"live"}')" = INVALID_INPUT ] && [ "$(ofr '{"type":"bogus"}')" = INVALID_INPUT ] && [ "$(ofr "{\"search\":\"$LONG\"}")" = INVALID_INPUT ] && ok "offers: unknown status or type, or a long search, is refused" || bad "offer input checks"

# ---- paging past 200 and 1,000 rows
q "insert into public.businesses (name, onboarding_status) select 'Many ' || lpad(g::text, 4, '0'), 'active' from generate_series(1, 1100) g" > /dev/null
[ "$(pl '{}' total)" = 1105 ] && [ "$(pl '{}' totals,without_plan)" = 1102 ] && ok "1,105 businesses counted exactly (no 200 or 1,000 cap)" || bad "big total: $(pl '{}' total)"
[ "$(as 1 "select jsonb_array_length(public.zella_admin_plans_page('{\"size\":100,\"page\":10}'::jsonb)->'rows')")" = 100 ] && [ "$(pl '{"size":100,"page":10}' rows,0,business_name)" = "Many 0996" ] && ok "page 11 of 100 starts at row 1,001" || bad "paging: $(pl '{"size":100,"page":10}' rows,0,business_name)"
[ "$(pl '{"size":100,"page":999}' page)" = 11 ] && [ "$(as 1 "select jsonb_array_length(public.zella_admin_plans_page('{\"size\":100,\"page\":999}'::jsonb)->'rows')")" = 5 ] && ok "a page past the end is the last page" || bad "page clamp: $(pl '{"size":100,"page":999}' page)"
[ "$(pl '{"plan":"saved","page":3}' page)" = 0 ] && ok "a filtered page past the end is its last page" || bad "filtered clamp"

# ---- drift
q "create or replace function public.zella_admin_plans_page(p jsonb default '{}'::jsonb) returns jsonb language sql as \$\$ select '{}'::jsonb \$\$" > /dev/null
if ! zown_now; then
[ "$("${P[@]}" -f "$F" 2>&1 | grep -c VERSION_MISMATCH)" -ge 1 ] && ok "apply refuses a changed function (VERSION_MISMATCH)" || bad "apply drift"
[ "$("${P[@]}" -f "$RB" 2>&1 | grep -c ROLLBACK_DRIFT)" -ge 1 ] && [ "$(state)" = 2 ] && ok "rollback refuses a changed function (ROLLBACK_DRIFT) and changes nothing" || bad "rollback drift: $(state)"
q "drop function public.zella_admin_plans_page(jsonb)" > /dev/null; "${P[@]}" -f "$F" > /dev/null && [ "$(state)" = 2 ] && ok "applies again once the real one is back" || bad "re-apply after drift"
fi
echo "$fails failed"; [ $fails -eq 0 ]
