#!/bin/bash
# Core, Nova and Apex locked to the price list, Custom priced by the owner, base and pro retired, and plan costs and
# margins for the owner only, after the discount (sql/zella_plan_catalog_lock.sql; owner decisions O3, O4).
# Unit costs and the target below are obviously fake test values (SEC-4); no real cost or margin is in the repository.
# Isolated server only (tests/lib/build_live.sh); never production (QA-1). Nothing calls Stripe.
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZT_DB:-zella_pobe}
"$REPO/tests/lib/build_live.sh" $DB || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1"; }
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
for f in zella_admin_plans_page zella_pricing_v11 zella_offers_owner_only zella_plan_discount_rule; do
  "${P[@]}" -f "$REPO/sql/$f.sql" > /dev/null 2>&1 || { echo "FAIL $f.sql (needed first)"; exit 1; }
done
F="$REPO/sql/zella_plan_catalog_lock.sql"; RB="$REPO/sql/rollback/zella_plan_catalog_lock_rollback.sql"
snap() { q "select md5(string_agg(x, '|' order by x)) from (
    select p.oid::regprocedure::text || md5(pg_get_functiondef(p.oid)) || coalesce(array_to_string(p.proacl, ','), '') as x
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public'
    union all select table_name || '.' || column_name || data_type from information_schema.columns where table_schema = 'public' and table_name = 'business_plans'
    union all select indexname from pg_indexes where schemaname = 'public' and tablename = 'business_plans'
    union all select 'archive:' || migration || signature from public.zella_function_archive) s"; }

U=c9200000-0000-0000-0000-00000000000
q "insert into auth.users (id, email, invited_at) values ('${U}1','owner@lock.test',now()), ('${U}3','billing@lock.test',now()), ('${U}4','bizowner@lock.test',now()), ('${U}5','reader@lock.test',now())" > /dev/null
q "insert into public.platform_admins (user_id, role) values ('${U}1','zella_owner'), ('${U}3','billing_admin'), ('${U}5','read_only_admin')" > /dev/null
q "delete from public.platform_role_permissions where role in ('billing_admin','read_only_admin');
   insert into public.platform_role_permissions (role, permission) values ('billing_admin','billing.view'), ('billing_admin','billing.manage'), ('read_only_admin','billing.view')" > /dev/null
as() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '${U}$1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
  set local role authenticated; $2; commit;" 2>&1 | grep -v '^{"sub"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | head -1; }
mk() { q "insert into public.businesses (name, onboarding_status) values ('$1', 'active') returning id" | head -1; }
BA=$(mk 'Test Lock Alpha'); BB=$(mk 'Test Lock Beta'); BC=$(mk 'Test Lock Gamma'); BOLD=$(mk 'Test Lock Old')
q "insert into public.business_members (business_id, user_id, role, status) values ('$BA','${U}4','owner','active')" > /dev/null
q "insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, setup_fee_cents, minutes, texts, emails, team_seats,
   phone_numbers, locations, languages, idempotency_key, values_hash, created_by) values ('$BOLD', 1, 'base', 'monthly', 9900, 500, 300, 200, 200, 3, 2, 1, array['en'], 'lock-old-1', 'h', '${U}1')" > /dev/null

BEFORE=$(snap)
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
AFTER=$(snap)
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(snap)" = "$AFTER" ] && ok "applies again with no change (DB-2)" || bad "second apply"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(snap)" = "$BEFORE" ] && ok "rollback restores the four functions, the column and the archive exactly (DB-4)" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(snap)" = "$BEFORE" ] && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(snap)" = "$AFTER" ] && ok "applies again after the rollback, to the same state" || bad "re-apply"

# fake unit costs and a fake target so margins exist (SEC-4: obviously fake)
q "insert into public.voice_pricing (provider, unit_cost, effective_from) values ('other', 0.05, now() - interval '1 day')" > /dev/null
q "insert into public.platform_settings (key, value) values ('billing_rules', '{\"unit_costs\": {\"sms_part\": 1, \"email\": 0, \"phone_number_month\": 100, \"texting_registration_month\": 100}}')
   on conflict (key) do update set value = excluded.value" > /dev/null
base='"billing_interval": "monthly", "languages": ["en", "es"], "trial_enabled": false'
save() { as "$1" "select public.zella_admin_plan_save('$2', '{\"tier\": \"$3\", $base $4}'::jsonb, '${6:-{\}}'::jsonb, 'lock-key-$5') ->> '${7:-result}'"; }
row() { q "select tier || ':' || price_cents || ':' || setup_fee_cents || ':' || minutes || ':' || texts || ':' || emails || ':' || team_seats || ':' || phone_numbers || ':' || locations || ':' || coalesce(overage_cents_per_minute::text, '-') || ':' || coalesce(catalog_version, '-') from public.business_plans where business_id = '$1' order by version desc limit 1"; }

# ---- O4: Core, Nova, Apex from the price list
[ "$(save 3 "$BA" core "" a1)" = saved ] && [ "$(row "$BA")" = "core:23900:19900:200:400:1000:2:1:1:40:v11" ] \
  && ok "Core is filled from the price list (23900, 200 minutes, 2 users, 40 cents a minute) and records v11" || bad "core: $(row "$BA")"
[ "$(save 3 "$BB" apex "" b1)" = saved ] && [ "$(row "$BB")" = "apex:109900:79900:1750:1750:5000:1000:3:3:40:v11" ] \
  && ok "Apex: 1,750 minutes (P5), unlimited users saved as the column's maximum" || bad "apex: $(row "$BB")"
[ "$(as 3 "select public.zella_admin_plan_save('$BC', '{\"tier\": \"nova\", \"billing_interval\": \"yearly\", \"languages\": [\"en\"], \"trial_enabled\": false}', '{}', 'lock-key-c1') ->> 'result'")" = saved ] \
  && [ "$(row "$BC" | cut -d: -f2)" = 499000 ] && ok "Nova yearly takes the yearly list price" || bad "nova yearly: $(row "$BC")"
[ "$(save 3 "$BA" core ', "price_cents": 19900' a2)" = PRICE_LOCKED ] && ok "a lower Core price is refused (PRICE_LOCKED)" || bad "price edit"
[ "$(save 3 "$BA" core ', "minutes": 300' a3)" = PRICE_LOCKED ] && ok "more Core minutes are refused (PRICE_LOCKED)" || bad "minutes edit"
[ "$(save 1 "$BA" core ', "setup_fee_cents": 0' a4)" = PRICE_LOCKED ] && ok "even the owner can't edit a locked tier: the discount or an offer is the only way lower" || bad "owner edit"
[ "$(save 3 "$BA" core ', "price_cents": 23900, "minutes": 200' a5)" = saved ] && ok "sending the list's own values is fine" || bad "same values"
[ "$(save 3 "$BA" base ', "price_cents": 9900, "setup_fee_cents": 0, "minutes": 1, "texts": 1, "emails": 1, "team_seats": 1, "phone_numbers": 1, "locations": 1' a6)" = TIER_RETIRED ] \
  && [ "$(save 3 "$BA" pro ', "price_cents": 9900' a7)" = TIER_RETIRED ] && ok "base and pro can no longer be chosen (TIER_RETIRED)" || bad "retired tiers"
[ "$(as 3 "select public.zella_plan_evaluate('{\"tier\": \"base\", $base}') -> 'errors' ? 'tier'")" = t ] && ok "evaluate says the old tier isn't allowed" || bad "evaluate base"
[ "$(as 3 "select public.zella_admin_plan_get('$BOLD') #>> '{plan,tier}'")" = base ] && ok "an old base plan still reads (history kept)" || bad "old plan read"

# ---- O4: Custom, by the owner, never below its from prices
cust() { save "$1" "$2" custom ", \"price_cents\": $3, \"setup_fee_cents\": $4, \"minutes\": 4000, \"texts\": 3500, \"emails\": 10000, \"team_seats\": 20, \"phone_numbers\": 5, \"locations\": 5" "$5" '{"minutes_high": "Fake reason five"}'; }
[ "$(cust 3 "$BC" 300000 199900 c2)" = pending_approval ] && [ "$(row "$BC" | cut -d: -f1)" = nova ] && ok "R1: a billing admin's Custom price is a request; the plan in force is unchanged" || bad "custom by billing"
[ "$(cust 1 "$BC" 249899 199900 c3)" = BELOW_FROM_PRICE ] && ok "Custom below its from price is refused (BELOW_FROM_PRICE)" || bad "below from"
[ "$(cust 1 "$BC" 249900 199899 c4)" = BELOW_FROM_PRICE ] && ok "and below its from setup fee" || bad "setup below from"
REQ=$(q "select id from public.custom_plan_requests where business_id = '$BC' and status = 'pending'")
[ "$(as 3 "select public.zella_admin_custom_plan_decide('$REQ', 'approve', null)")" = APPROVER_ONLY ] && ok "R1: a plain admin can't approve a Custom price" || bad "plain approve"
[ "$(as 5 "select public.zella_admin_approvals_page('{}') #>> '{rows,0,kind}'")" = custom_plan ] && [ "$(as 5 "select public.zella_admin_approvals_page('{}') #>> '{rows,0,detail,estimate}'")" = "" ] \
  && ok "the approvals queue lists it, with no cost for a non-owner" || bad "queue"
[ "$(as 1 "select public.zella_admin_custom_plan_decide('$REQ', 'approve', 'Fake: agreed') ->> 'status'")" = approved ] && [ "$(row "$BC" | cut -d: -f1,2,11)" = custom:300000:v11 ] \
  && [ "$(q "select created_by from public.business_plans where business_id = '$BC' order by version desc limit 1")" = "${U}3" ] \
  && ok "R1: the owner approves the billing admin's Custom price; the plan is saved, made by the requester" || bad "custom approve: $(row "$BC")"
[ "$(q "select count(*) from public.audit_logs where action = 'billing.custom_plan_decided' and entity_id = '$REQ' and user_id = '${U}1'")" = 1 ] \
  && [ "$(q "select new_data ->> 'approved_by' from public.audit_logs where action = 'billing.plan_saved' and business_id = '$BC' order by created_at desc limit 1")" = "${U}1" ] \
  && ok "the decision and the saved plan are audited with who asked and who approved" || bad "custom audit"
[ "$(cust 1 "$BC" 260000 199900 c6)" = pending_approval ] && REQ2=$(q "select id from public.custom_plan_requests where business_id = '$BC' and status = 'pending'") \
  && [ "$(as 1 "select public.zella_admin_custom_plan_decide('$REQ2', 'approve', null)")" = SECOND_PERSON_REQUIRED ] && ok "R1: the owner can't approve the owner's own Custom price" || bad "owner self custom"
[ "$(as 1 "select public.zella_admin_custom_plan_decide('$REQ', 'decline', null)")" = NOT_PENDING ] && ok "a decided request can't be decided again" || bad "re-decide"

# ---- O3: costs and margins for the owner only, after the discount
EV="{\"tier\": \"core\", $base}"
[ "$(as 3 "select (public.zella_plan_evaluate('$EV') -> 'estimate') ? 'margin_percent'")" = f ] && [ "$(as 3 "select public.zella_plan_evaluate('$EV') ->> 'costs_visible'")" = false ] \
  && [ "$(as 3 "select (public.zella_plan_evaluate('$EV') -> 'estimate') ? 'monthly_cost_cents'")" = f ] && ok "a billing admin's estimate has no cost or margin" || bad "billing admin sees costs"
[ "$(as 5 "select (public.zella_plan_evaluate('$EV') -> 'estimate') ->> 'monthly_revenue_cents'")" = 23900 ] && ok "a billing.view admin still sees the price" || bad "reader price"
[ "$(as 1 "select (public.zella_plan_evaluate('$EV') -> 'estimate') ? 'margin_percent'")" = t ] && ok "the owner sees cost and margin" || bad "owner estimate"
[ "$(as 1 "select public.zella_plan_evaluate('{\"tier\": \"core\", $base, \"discount_bp\": 1000}') #>> '{estimate,monthly_revenue_cents}'")" = 21510 ] \
  && ok "the margin is worked out after the discount (10%: revenue 21510)" || bad "after discount"
[ "$(as 1 "select public.zella_plan_evaluate('$EV') #>> '{estimate,target_margin_percent}'")" = "" ] && ok "with no target set by the owner there is no default target" || bad "target default"
q "update public.platform_settings set value = value || '{\"target_margin_percent\": 42}' where key = 'billing_rules'" > /dev/null
[ "$(as 1 "select public.zella_plan_evaluate('$EV') #>> '{estimate,target_margin_percent}'")" = 42 ] && ok "the target is the owner's platform setting" || bad "target setting"
[ "$(as 3 "select (public.zella_admin_plan_get('$BA') -> 'settings') ? 'target_margin_percent'")" = f ] && [ "$(as 3 "select public.zella_admin_plan_get('$BA') #>> '{plan,estimate}'")" = "" ] \
  && ok "the plan step's read gives a billing admin no target or estimate" || bad "plan_get billing"
[ "$(as 1 "select (public.zella_admin_plan_get('$BA') -> 'plan') ? 'estimate'")" = t ] && ok "the owner gets the estimate" || bad "plan_get owner"
as 3 "select public.zella_admin_plan_discount_set('$BA', 1000, 'lock-disc-a1')" > /dev/null
[ "$(as 1 "select public.zella_admin_plan_get('$BA') #>> '{plan,margin_after_discount,monthly_revenue_cents}'")" = 21510 ] \
  && ok "the owner's margin uses the fee after the discount in force" || bad "margin after discount: $(as 1 "select public.zella_admin_plan_get('$BA') -> 'plan'")"
[ "$(as 3 "select public.zella_admin_plan_save('$BB', '{\"tier\": \"nova\", $base}', '{}', 'lock-key-b2') ? 'estimate'")" = t ] \
  && [ "$(as 3 "select public.zella_admin_plan_save('$BB', '{\"tier\": \"nova\", $base}', '{}', 'lock-key-b3') ->> 'estimate'")" = "" ] && ok "the save answer carries no estimate for a billing admin" || bad "save answer"
[ "$(q "select count(*) from public.audit_logs where action = 'billing.plan_saved' and business_id = '$BB' and (new_data ? 'estimate' or coalesce(old_data, '{}') ? 'estimate')")" = 0 ] \
  && ok "the audit row keeps the plan, never its cost or margin" || bad "audit estimate"

# ---- roles and cross-business
[ "$(save 4 "$BA" core "" x1)" = NOT_ALLOWED ] && ok "a business's own owner can't save a plan" || bad "member save"
[ "$(as 4 "select public.zella_plan_evaluate_internal('$EV')")" = permission ] && ok "the full evaluate is server only" || bad "internal grant"
[ "$(as 4 "select public.zella_admin_plan_get('$BB')")" = NOT_ALLOWED ] && ok "cross-business: a member can't read another business's plan" || bad "member read"

out=$("${P[@]}" -f "$RB" 2>&1); echo "$out" | grep -q ROLLBACK_WOULD_LOSE_DATA && [ "$(row "$BA" | cut -d: -f11)" = v11 ] \
  && ok "the rollback refuses while plan versions record their price list version" || bad "rollback with data: $out"

echo "$passes passed, $fails failed"
[ "$fails" = 0 ]
