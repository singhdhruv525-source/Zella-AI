#!/bin/bash
# The plan step (sql/zella_plan_step_guard.sql): the Stripe guard merged into the catalog-locked plan functions, the
# plan step's one server read, and the owner decisions of 4 Dec 2026 (trial, every discount approved, costs for
# the owner and the partner only (D-72), Custom below the minimum with a written reason).
# Isolated server only (tests/lib/build_live.sh and tests/lib/isolated_guard.sh); never production (QA-1). Every email,
# id and reason below is fake (SEC-4). Nothing calls Stripe: "Stripe" subscriptions are plain rows.
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
. "$REPO/tests/lib/own_state.sh" zella_plan_step_guard zella_message_caller_match   # applied (sql/MANIFEST): the state before it, then production now
ZBASE=$(zown_now && echo today || echo before); UNTIL=(${zown_until:+--until "$zown_until"})
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZT_DB:-zplan_step_$$}
. "$REPO/tests/lib/isolated_guard.sh"
for d in "$DB" "${DB}_rb" "${DB}_wv"; do zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$d" || exit 1; done
PP=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
CHAIN=(zella_admin_plans_page zella_pricing_v11 zella_offers_owner_only zella_offer_payment_confirm zella_plan_discount_rule
       zella_plan_catalog_lock zella_plans_offers_reads zella_discount_controls zella_pricing_versions)
F="$REPO/sql/zella_plan_step_guard.sql"; RB="$REPO/sql/rollback/zella_plan_step_guard_rollback.sql"
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
trap 'for d in "$DB" "${DB}_wv" "${DB}_rb"; do psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists \"$d\" with (force)" > /dev/null 2>&1; done' EXIT
build() { "$REPO/tests/lib/build_live.sh" "$1" "${UNTIL[@]}" || { echo "FAIL build $1"; exit 1; }; }
chain() { local f; for f in "${CHAIN[@]}"; do "${PP[@]}" -d "$1" -f "$REPO/sql/$f.sql" > /dev/null 2>&1 || { echo "FAIL $f.sql (needed first)"; exit 1; }; done; }
# the structure the app owns (every public function body, column, trigger, policy, index; sql/live/fingerprint.sql)
fp() { "${PP[@]}" -d "$1" -f "$REPO/sql/live/fingerprint.sql" | md5sum | cut -c1-32; }
snap() { "${PP[@]}" -d "$1" -c "select md5(string_agg(x, '|' order by x)) from (
    select p.oid::regprocedure::text || md5(pg_get_functiondef(p.oid)) || coalesce(array_to_string(p.proacl, ','), '') as x
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public'
    union all select 'archive:' || migration || signature || definition_md5 from public.zella_function_archive
    union all select 'policy:' || case when to_regclass('public.billing_discount_policy') is not null
               then query_to_xml('select approval_above_bp from public.billing_discount_policy', false, false, '')::text end
    union all select 'default:' || coalesce(column_default, '') from information_schema.columns
               where table_schema = 'public' and table_name = 'billing_discount_policy' and column_name = 'approval_above_bp') s" || echo "snapshot-failed-$RANDOM"; }
# the first error of a file, or nothing when it ran cleanly (a file that can't be read is an error too)
err() { local o; o=$("${PP[@]}" -d "$1" -f "$2" 2>&1) && return 0; echo "$o" | grep -m1 -E 'ERROR|No such file' | sed -E 's/.*ERROR: +//' | grep . || echo "failed"; }

# ---------------------------------------------------------------------------------------------------------------
# 1. The wrong prior version: production as it is (no catalog lock), and a plan_get changed by hand
# ---------------------------------------------------------------------------------------------------------------
build "${DB}_wv"
S0=$(snap "${DB}_wv")
if ! zown_now; then
[[ "$(err "${DB}_wv" "$F")" == VERSION_MISMATCH* ]] && [ "$(snap "${DB}_wv")" = "$S0" ] \
  && ok "refuses production as it is (no catalog lock): VERSION_MISMATCH, nothing changed" || bad "applied without the catalog lock"
chain "${DB}_wv"
"${PP[@]}" -d "${DB}_wv" -c "do \$\$ begin execute replace(pg_get_functiondef('public.zella_admin_plan_get(uuid)'::regprocedure), 'one business''s plan', 'one business''s plan (edited)'); end \$\$" > /dev/null 2>&1
"${PP[@]}" -d "${DB}_wv" -c "do \$\$ begin execute replace(pg_get_functiondef('public.zella_admin_plan_get(uuid)'::regprocedure), 'jsonb_build_object(''can_edit''', 'jsonb_build_object( ''can_edit'''); end \$\$" > /dev/null
S1=$(snap "${DB}_wv")
[[ "$(err "${DB}_wv" "$F")" == VERSION_MISMATCH* ]] && [ "$(snap "${DB}_wv")" = "$S1" ] \
  && ok "refuses a zella_admin_plan_get it wasn't written for: VERSION_MISMATCH, nothing changed" || bad "applied on a drifted plan_get"
"${PP[@]}" -d postgres -c "drop database if exists ${DB}_wv" > /dev/null

# ---------------------------------------------------------------------------------------------------------------
# 2. The whole chain, applied and rolled back newest first, back to production exactly
# ---------------------------------------------------------------------------------------------------------------
build "${DB}_rb"
PROD=$(fp "${DB}_rb")
chain "${DB}_rb"
# before step 9a: the read only check lists the waiting Custom requests that lack what 9a requires (the business's size
# and "Why Custom"), so a person decides about each before 9a is applied (CodeRabbit on #227); one with all of it is not
# listed. The check changes nothing.
"${PP[@]}" -d "${DB}_rb" -qc "insert into public.businesses (id, name, onboarding_status) values ('0a227000-0000-0000-0000-00000000000a', 'Test Pre 9a', 'active');
  insert into public.custom_plan_requests (id, business_id, plan_values, idempotency_key, values_hash, requested_by) values
   ('0a227000-0000-0000-0000-0000000000a1', '0a227000-0000-0000-0000-00000000000a', '{\"tier\": \"custom\", \"price_cents\": 290000}', 'key-pre9a-old', 'h1', gen_random_uuid()),
   ('0a227000-0000-0000-0000-0000000000a2', '0a227000-0000-0000-0000-00000000000a', '{\"tier\": \"custom\", \"price_cents\": 290000, \"business_users\": 8, \"business_locations\": 3, \"business_minutes_per_month\": 2500, \"custom_reason\": \"Fake: three clinics\"}', 'key-pre9a-new', 'h2', gen_random_uuid())" > /dev/null
PRE=$("${PP[@]}" -d "${DB}_rb" -qtAX -f "$REPO/tests/plan_step_guard/pre_apply_check.sql" 2>&1)
[ "$PRE" = "0a227000-0000-0000-0000-0000000000a1|0a227000-0000-0000-0000-00000000000a|business_users,business_locations,business_minutes_per_month,custom_reason" ] \
  && ok "pre-apply check: lists the waiting Custom request without the size and the reason (and what it lacks), not the complete one" || bad "pre-apply check: $PRE"
"${PP[@]}" -d "${DB}_rb" -qc "delete from public.custom_plan_requests where business_id = '0a227000-0000-0000-0000-00000000000a'; delete from public.businesses where id = '0a227000-0000-0000-0000-00000000000a'" > /dev/null
"${PP[@]}" -d "${DB}_rb" -f "$F" > /dev/null 2>&1 || bad "apply on the chain: $(err "${DB}_rb" "$F")"
rbok=1
for f in zella_plan_step_guard $(printf '%s\n' "${CHAIN[@]}" | tac); do
  o=$(err "${DB}_rb" "$REPO/sql/rollback/${f}_rollback.sql"); [ -z "$o" ] || { bad "rollback $f: $o"; rbok=0; break; }
done
[ $rbok = 1 ] && [ "$(fp "${DB}_rb")" = "$PROD" ] && ok "full chain rolled back newest first: production's fingerprint exactly" || bad "full chain rollback differs from production"
"${PP[@]}" -d postgres -c "drop database if exists ${DB}_rb" > /dev/null
fi

# ---------------------------------------------------------------------------------------------------------------
# 3. Rehearsal on the chain: apply, twice, roll back, twice, re-apply; the old guard and the catalog lock rollback
# ---------------------------------------------------------------------------------------------------------------
build "$DB"; zown_now || chain "$DB"   # today has every one of them
P=("${PP[@]}" -d "$DB"); q() { "${P[@]}" -c "$1"; }
CV=$(q "select version from public.pricing_catalog_versions where is_current" | tail -1)   # the current price list: v11 when the file was applied, production's own today
if ! zown_now; then
B=$(snap "$DB")
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || { bad "apply: $(err "$DB" "$F")"; echo "$passes passed, $fails failed"; exit 1; }
A=$(snap "$DB")
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(snap "$DB")" = "$A" ] && ok "applies twice with no change (DB-2)" || bad "second apply"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(snap "$DB")" = "$B" ] && ok "rollback restores the functions, the archive and the discount policy exactly (DB-4)" || bad "rollback: $(err "$DB" "$RB")"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(snap "$DB")" = "$B" ] && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(snap "$DB")" = "$A" ] && ok "applies again after the rollback, to the same state" || bad "re-apply"
[[ "$B" =~ ^[0-9a-f]{32}$ && "$A" =~ ^[0-9a-f]{32}$ && "$A" != "$B" ]] || bad "snapshot failed: $B / $A"
[[ "$(err "$DB" "$REPO/sql/zella_stripe_plan_guard.sql")" == VERSION_MISMATCH* ]] && [ "$(snap "$DB")" = "$A" ] \
  && ok "the superseded zella_stripe_plan_guard.sql refuses on top (VERSION_MISMATCH), nothing changed" || bad "old guard applied on top"
[[ "$(err "$DB" "$REPO/sql/rollback/zella_plan_catalog_lock_rollback.sql")" == ROLLBACK_DRIFT* ]] && [ "$(snap "$DB")" = "$A" ] \
  && ok "the catalog lock rollback refuses while this file is applied (newest first)" || bad "catalog lock rolled back under this file"
# a function changed after this file: its rollback refuses rather than overwrite it
q "do \$\$ begin execute replace(pg_get_functiondef('public.zella_plan_evaluate(jsonb)'::regprocedure), 'declare r jsonb;', 'declare r jsonb; /* hand edit */'); end \$\$" > /dev/null
[[ "$(err "$DB" "$RB")" == ROLLBACK_DRIFT* ]] && ok "rollback refuses a function changed after it (ROLLBACK_DRIFT)" || bad "rollback over a drifted function"
q "do \$\$ begin execute replace(pg_get_functiondef('public.zella_plan_evaluate(jsonb)'::regprocedure), 'declare r jsonb; /* hand edit */', 'declare r jsonb;'); end \$\$" > /dev/null
[ "$(snap "$DB")" = "$A" ] || bad "could not undo the hand edit"
# the discount threshold's archive entry lost while the file is applied: the rollback refuses rather than restore the
# functions and leave the threshold at 0 (DB-4: back exactly, or not at all)
KEEP=$(q "select definition || '|' || definition_md5 from public.zella_function_archive where migration = 'zella_plan_step_guard' and signature = 'data:billing_discount_policy.approval_above_bp'")
q "delete from public.zella_function_archive where migration = 'zella_plan_step_guard' and signature = 'data:billing_discount_policy.approval_above_bp'" > /dev/null
S2=$(snap "$DB")
[[ "$(err "$DB" "$RB")" == ROLLBACK_DRIFT* ]] && [ "$(snap "$DB")" = "$S2" ] \
  && ok "rollback refuses when the archived discount threshold is missing while the file is applied (ROLLBACK_DRIFT), nothing changed" || bad "rollback without the threshold's archive entry: $(err "$DB" "$RB")"
q "insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_plan_step_guard', 'data:billing_discount_policy.approval_above_bp', \$k\$${KEEP%|*}\$k\$, '${KEEP##*|}')" > /dev/null
[ "$(snap "$DB")" = "$A" ] || bad "could not put the threshold's archive entry back"
# the threshold's column default changed after the file set it to 0 (the value still 0): the rollback refuses rather
# than overwrite that later change
q "alter table public.billing_discount_policy alter column approval_above_bp set default 500" > /dev/null
S3=$(snap "$DB")
[[ "$(err "$DB" "$RB")" == ROLLBACK_DRIFT* ]] && [ "$(snap "$DB")" = "$S3" ] \
  && ok "rollback refuses when the threshold's column default changed after the file set it to 0 (ROLLBACK_DRIFT), nothing changed" || bad "rollback over a changed column default: $(err "$DB" "$RB")"
q "alter table public.billing_discount_policy alter column approval_above_bp set default 0" > /dev/null
[ "$(snap "$DB")" = "$A" ] || bad "could not put the column default back"
# both files run only at read committed, so the version check after the lock sees what an earlier change committed
for f in "$F" "$RB"; do
  o=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${P[@]}" -f "$f" 2>&1) && { bad "$(basename "$f") ran at repeatable read"; continue; }
  [[ "$o" == *ISOLATION_REQUIRED* ]] && [ "$(snap "$DB")" = "$A" ] && ok "$(basename "$f") refuses at repeatable read (ISOLATION_REQUIRED), nothing changed" || bad "$(basename "$f") at repeatable read: $(echo "$o" | grep -m1 ERROR)"
done
# the billing chain lock (docs/admin/DEPLOY_ORDER.md): an apply and a rollback that overlap wait for it and run one
# after the other, so the second sees what the first committed: never half of each
LOCK="hashtextextended('zella_billing_chain', 0)"
for f in "$F" "$RB"; do grep -qF "select pg_advisory_xact_lock($LOCK);" "$f" || bad "$(basename "$f") does not take the billing chain lock"; done
waitlock() { local k=0   # <application name> <granted>: that session holds (true) or waits for (false) the lock in this database
  until [ "$(q "select count(*) from pg_locks l join pg_stat_activity a on a.pid = l.pid where l.locktype = 'advisory' and l.objsubid = 1
                 and l.database = (select oid from pg_database where datname = current_database())
                 and ((l.classid::bigint << 32) | l.objid::bigint) = $LOCK and a.application_name = '$1' and l.granted = $2")" = 1 ]; do
    k=$((k + 1)); [ $k -gt 50 ] && return 1; sleep 0.2; done; }
H="psg_hold_$$" R1="psg_rb_$$" R2="psg_apply_$$"
PGAPPNAME=$H "${P[@]}" -c "begin; select pg_advisory_xact_lock($LOCK); select pg_sleep(3); commit;" > /dev/null & hp=$!
waitlock "$H" true
PGAPPNAME=$R1 "${P[@]}" -f "$RB" > /dev/null 2>&1 & p1=$!
waitlock "$R1" false && q1=yes || q1=no
PGAPPNAME=$R2 "${P[@]}" -f "$F" > /dev/null 2>&1 & p2=$!
waitlock "$R2" false && q2=yes || q2=no
wait $hp; wait $p1; r1=$?; wait $p2; r2=$?
[ "$q1$q2" = yesyes ] && [ "$r1 $r2" = "0 0" ] && [ "$(snap "$DB")" = "$A" ] \
  && ok "the rollback and the apply overlapping: both waited for the billing chain lock, ran in turn, and end applied exactly" || bad "lock race: queued $q1/$q2, rc $r1 $r2"
fi

# ---------------------------------------------------------------------------------------------------------------
# 4. People and businesses (fake)
# ---------------------------------------------------------------------------------------------------------------
U=c9400000-0000-0000-0000-00000000000
# 1 the Zella Voice owner, 2 a delegated approver (an admin the owner granted approvals.decide), 3 a billing admin,
# 4 a business's own owner, 5 a read-only admin, 6 support, 7 a second billing admin, 8 the partner to be (named in 10)
q "insert into auth.users (id, email, invited_at) values ('${U}1','owner@example.com',now()), ('${U}2','approver@example.com',now()),
   ('${U}3','billing@example.com',now()), ('${U}4','bizowner@example.com',now()), ('${U}5','reader@example.com',now()),
   ('${U}6','support@example.com',now()), ('${U}7','billing2@example.com',now()), ('${U}8','partner@example.com',now())" > /dev/null
q "insert into public.platform_admins (user_id, role) values ('${U}1','zella_owner'), ('${U}2','billing_admin'), ('${U}3','billing_admin'),
   ('${U}5','read_only_admin'), ('${U}6','support_admin'), ('${U}7','billing_admin'), ('${U}8','billing_admin')" > /dev/null
q "delete from public.platform_role_permissions where role in ('billing_admin','read_only_admin','support_admin');
   insert into public.platform_role_permissions (role, permission) values ('billing_admin','billing.view'), ('billing_admin','billing.manage'),
   ('read_only_admin','billing.view'), ('support_admin','businesses.view')" > /dev/null
# the delegated approver: the approver the owner chose (zella_can_approve: the approvals.decide grant). Approves
# trials, Custom prices and discounts, but never sees costs or profit (D-72)
q "insert into public.platform_admin_grants (user_id, grant_key, granted_by) values ('${U}2','approvals.decide','${U}1')" > /dev/null
as() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '${U}$1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
  set local role authenticated; $2; commit;" 2>&1 | grep -v '^{"sub"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | head -1; }
mk() { q "insert into public.businesses (name, onboarding_status) values ('$1', 'active') returning id" | head -1; }
BA=$(mk 'Test Step Alpha'); BB=$(mk 'Test Step Beta'); BS=$(mk 'Test Step Stripe'); BC=$(mk 'Test Step Gamma'); BD=$(mk 'Test Step Delta')
BE=$(mk 'Test Step Epsilon'); BT=$(mk 'Test Step Trial'); BL=$(mk 'Test Step Lang')
q "insert into public.business_members (business_id, user_id, role, status) values ('$BA','${U}4','owner','active')" > /dev/null
q "insert into public.subscriptions (business_id, status, provider, external_subscription_id) values ('$BS','active','stripe','sub_test_1')" > /dev/null

CORE='{"tier":"core","billing_interval":"monthly","languages":["en"],"trial_enabled":false}'
NOVA='{"tier":"nova","billing_interval":"monthly","languages":["en"],"trial_enabled":false}'
# Custom: a business of 12 users and 5 locations (meets the minimum); SMALL: 3 users, 1 location, 500 minutes a month
# (below it); BYMIN: 2 users, 3,000 minutes a month expected (below it: 10 users are always needed). The minimum is
# the business's size, not the allowances: at least 10 users AND (4 or more locations OR 3,000 or more minutes a month)
# (owner, 4 Dec 2026; price list v11).
CUST='{"tier":"custom","billing_interval":"monthly","languages":["en"],"trial_enabled":false,"price_cents":300000,"setup_fee_cents":199900,"minutes":5000,"texts":4000,"emails":10000,"team_seats":12,"phone_numbers":2,"locations":5,"business_users":12,"business_locations":5,"business_minutes_per_month":5000,"custom_reason":"Fake: a chain of five clinics"}'
SMALL='{"tier":"custom","billing_interval":"monthly","languages":["en"],"trial_enabled":false,"price_cents":260000,"setup_fee_cents":199900,"minutes":500,"texts":1000,"emails":2000,"team_seats":3,"phone_numbers":1,"locations":1,"business_users":3,"business_locations":1,"business_minutes_per_month":500,"custom_reason":"Fake: needs a bespoke contract"}'
BYMIN='{"tier":"custom","billing_interval":"monthly","languages":["en"],"trial_enabled":false,"price_cents":260000,"setup_fee_cents":199900,"minutes":1000,"texts":1000,"emails":2000,"team_seats":2,"phone_numbers":1,"locations":1,"business_users":2,"business_locations":1,"business_minutes_per_month":3000,"custom_reason":"Fake: very busy phones"}'
NOACK='{}'
COSTKEYS='monthly_cost_cents|margin_percent|target_margin_percent|margin_after_discount|costs_not_configured|below_target_margin|overage_below_cost'

# ---------------------------------------------------------------------------------------------------------------
# 5. The read (zella_admin_plan_get): one answer, no business rules left to the screen
# ---------------------------------------------------------------------------------------------------------------
G=$(as 3 "select public.zella_admin_plan_get('$BA')")
[ "$(echo "$G" | jq -r '.stripe_managed')" = false ] && [ "$(echo "$G" | jq -r '.read_only_reason')" = null ] && [ "$(echo "$G" | jq -r '.can_edit')" = true ] \
  && ok "billing admin: can_edit, not Stripe managed, no read only reason" || bad "read basics: $(echo "$G" | jq -c '{can_edit,stripe_managed,read_only_reason}')"
[ "$(echo "$G" | jq -r '.options.plans | map(.tier) | join(",")')" = "core,nova,apex" ] && [ "$(echo "$G" | jq -r '.options.catalog_version')" = $CV ] \
  && ok "options: Core, Nova and Apex from price list $CV" || bad "options: $(echo "$G" | jq -c .options)"
[ "$(echo "$G" | jq -r '[.options.plans[0].monthly.price_cents, .options.plans[0].monthly.setup_fee_cents, .options.plans[0].monthly.minutes, .options.plans[1].yearly.price_cents, .options.plans[2].monthly.price_cents] | join(",")')" = "23900,19900,200,499000,109900" ] \
  && ok "prices and limits come from the evaluator (Core 239.00 + 199.00 setup, 200 min; Nova 4,990.00 a year; Apex 1,099.00)" || bad "prices: $(echo "$G" | jq -c '.options.plans[0]')"
[ "$(echo "$G" | jq -r '[.options.custom.from.monthly_price_cents, .options.custom.from.yearly_price_cents, .options.custom.from.setup_fee_cents, .options.custom.needs_approval, .options.custom.eligibility.min_users, .options.custom.eligibility.min_locations, .options.custom.eligibility.min_minutes] | join(",")')" = "249900,2499000,199900,true,10,4,3000" ] \
  && ok "Custom: from prices, needs approval, the minimum (10 users, with 4 locations or 3,000 minutes)" || bad "custom options: $(echo "$G" | jq -c .options.custom)"
[ "$(echo "$G" | jq -r '.options.custom.eligibility.rule')" = "min_users and (min_locations or min_minutes)" ] && ok "the minimum's rule reads min_users and (min_locations or min_minutes)" || bad "eligibility rule: $(echo "$G" | jq -r '.options.custom.eligibility.rule')"
[ "$(echo "$G" | jq -r '.options.custom.defaults.minutes')" = 4000 ] && ok "Custom defaults from the price list" || bad "custom defaults"
[ "$(echo "$G" | jq -r '[.can_set_trial, .costs_visible, .can_approve] | join(",")')" = "false,false,false" ] \
  && ok "billing admin: no trial switch, no costs, not an approver" || bad "flags: $(echo "$G" | jq -c '{can_set_trial,costs_visible,can_approve}')"
echo "$G" | grep -Eq "$COSTKEYS" && bad "a cost field reaches a billing admin" || ok "no cost or margin field in the read for a billing admin"
[ "$(as 1 "select public.zella_admin_plan_get('$BA') -> 'can_set_trial'")" = true ] && [ "$(as 1 "select public.zella_admin_plan_get('$BA') -> 'costs_visible'")" = true ] \
  && ok "owner: trial switch and costs" || bad "owner flags"
# D-72 (owner, 4 Dec 2026): costs and profit only for the Zella Voice owner and the partner, never a delegated approver
G2=$(as 2 "select public.zella_admin_plan_get('$BA')")
[ "$(echo "$G2" | jq -r '[.can_set_trial, .costs_visible, .can_approve] | join(",")')" = "true,false,true" ] \
  && ok "delegated approver: trial switch and approves, but no costs (D-72)" || bad "delegated approver flags: $(echo "$G2" | jq -c '{can_set_trial,costs_visible,can_approve}')"
echo "$G2" | grep -Eq "$COSTKEYS" && bad "a cost field reaches a delegated approver" || ok "no cost or margin field in the read for a delegated approver"
[ "$(as 8 "select public.zella_admin_plan_get('$BA') -> 'costs_visible'")" = false ] \
  && ok "fails closed: with no partner rule applied (zella_platform_approver_kind absent), only the owner sees costs" || bad "partner to be sees costs before the partner rule"
GS=$(as 3 "select public.zella_admin_plan_get('$BS')")
[ "$(echo "$GS" | jq -r '[.stripe_managed, .read_only_reason] | join(",")')" = "true,stripe_managed" ] && ok "Stripe business: stripe_managed, read only reason stripe_managed" || bad "stripe read: $(echo "$GS" | jq -c '{stripe_managed,read_only_reason}')"
[ "$(as 5 "select public.zella_admin_plan_get('$BA') ->> 'read_only_reason'")" = no_permission ] && ok "read-only admin: read only reason no_permission" || bad "reader reason"
[ "$(as 4 "select public.zella_admin_plan_get('$BA')")" = NOT_ALLOWED ] && ok "a business's own owner (not staff) is refused NOT_ALLOWED" || bad "member read"
[ "$(as 6 "select public.zella_admin_plan_get('$BA')")" = NOT_ALLOWED ] && ok "staff without billing.view are refused" || bad "support read"

# the evaluator: costs only for the owner and the partner (D-72)
E3=$(as 3 "select public.zella_plan_evaluate('$CUST')"); E2=$(as 2 "select public.zella_plan_evaluate('$CUST')"); E1=$(as 1 "select public.zella_plan_evaluate('$CUST')")
echo "$E3" | grep -Eq "$COSTKEYS" && bad "evaluate gives a billing admin costs" || ok "evaluate: no cost for a billing admin (costs_visible $(echo "$E3" | jq -r .costs_visible))"
[ "$(echo "$E2" | jq -r .costs_visible)" = false ] && ! echo "$E2" | grep -Eq "$COSTKEYS" && ok "evaluate: no cost for a delegated approver (D-72)" || bad "delegated approver evaluate: $E2"
[ "$(echo "$E1" | jq -r .costs_visible)" = true ] && echo "$E1" | jq -e '.estimate | has("monthly_cost_cents")' > /dev/null && ok "evaluate: the owner sees the cost estimate" || bad "owner evaluate: $E1"

# ---------------------------------------------------------------------------------------------------------------
# 6. Saving: roles, the price list lock, retries, Stripe
# ---------------------------------------------------------------------------------------------------------------
[ "$(as 5 "select public.zella_admin_plan_save('$BA', '$CORE', '{}', 'key-read-0001')")" = NOT_ALLOWED ] && ok "read-only admin can't save" || bad "reader save"
[ "$(as 4 "select public.zella_admin_plan_save('$BA', '$CORE', '{}', 'key-memb-0001')")" = NOT_ALLOWED ] && ok "a business member can't save" || bad "member save"
TYPED='{"tier":"core","billing_interval":"monthly","languages":["en"],"trial_enabled":false,"price_cents":100}'
[ "$(as 3 "select public.zella_admin_plan_save('$BA', '$TYPED', '{}', 'key-type-0001')")" = PRICE_LOCKED ] && ok "a typed Core price is refused PRICE_LOCKED" || bad "typed price"
R1=$(as 3 "select public.zella_admin_plan_save('$BA', '$CORE', '{}', 'key-core-0001') ->> 'result'")
R2=$(as 3 "select public.zella_admin_plan_save('$BA', '$CORE', '{}', 'key-core-0001') ->> 'result'")
[ "$R1/$R2" = "saved/duplicate" ] && [ "$(q "select count(*) from business_plans where business_id = '$BA'")" = 1 ] \
  && ok "Core saved at its list price; the retry answers duplicate with one version (BE-4)" || bad "save/retry $R1/$R2"
[ "$(q "select price_cents || ',' || setup_fee_cents || ',' || catalog_version from business_plans where business_id = '$BA'")" = "23900,19900,$CV" ] && ok "the saved version holds the price list's values" || bad "saved values"
[ "$(as 3 "select public.zella_admin_plan_save('$BA', '$NOVA', '{}', 'key-core-0001')")" = IDEMPOTENCY_CONFLICT ] && ok "same key, another plan: IDEMPOTENCY_CONFLICT" || bad "conflict"
[ "$(as 3 "select public.zella_admin_plan_get('$BA') -> 'versions' -> 0 ->> 'id'")" = "$(q "select id from business_plans where business_id = '$BA'")" ] && ok "versions carry their id" || bad "version id"
[ "$(as 3 "select public.zella_admin_plan_save('$BS', '$CORE', '{}', 'key-strp-0001')")" = STRIPE_PLAN_MANAGED ] && ok "a Stripe-billed business: save refused STRIPE_PLAN_MANAGED" || bad "stripe save"
[ "$(as 3 "select public.zella_admin_plan_save('$BS', '$CUST', '{}', 'key-strp-0002')")" = STRIPE_PLAN_MANAGED ] && ok "a Stripe-billed business: Custom request refused" || bad "stripe custom"

# A Stripe Checkout in flight (billing_checkouts preparing, open, expiring, or completed: Stripe took the payment, our
# first invoice.paid not processed yet) and no Stripe subscription row yet: no local plan change until it ends, or
# Stripe could bill a plan that is no longer the one in force. Expired, failed and paid checkouts don't hold it.
BK=$(mk 'Test Step Checkout'); BN=$(mk 'Test Step Neighbour')
as 3 "select public.zella_admin_plan_save('$BK', '$CORE', '{}', 'key-chk-00001')" > /dev/null
CK=$(q "insert into public.billing_checkouts (business_id, business_plan_id, mode, status, first_amount_minor, setup_fee_minor, idempotency_key)
        select business_id, id, 'pay', 'preparing', price_cents + setup_fee_cents, setup_fee_cents, 'chk-test-0001' from public.business_plans
         where business_id = '$BK' returning id" | head -1)
inflight=1
for st in preparing open expiring completed; do
  q "update public.billing_checkouts set status = '$st' where id = '$CK'" > /dev/null
  [ "$(as 3 "select public.zella_admin_plan_save('$BK', '$NOVA', '{}', 'key-chk-$st-n')")" = CHECKOUT_IN_PROGRESS ] || { inflight=0; bad "Nova saved during a $st checkout"; }
  [ "$(as 3 "select public.zella_admin_plan_save('$BK', '$CUST', '{\"minutes_high\": \"Fake reason for a test\"}', 'key-chk-$st-c')")" = CHECKOUT_IN_PROGRESS ] || { inflight=0; bad "Custom asked for during a $st checkout"; }
done
[ $inflight = 1 ] && [ "$(q "select count(*) from public.business_plans where business_id = '$BK'")/$(q "select count(*) from public.custom_plan_requests where business_id = '$BK'")" = 1/0 ] \
  && ok "a checkout preparing, open, expiring or completed (not yet paid): save and Custom request refused CHECKOUT_IN_PROGRESS, nothing saved" || bad "saved during a checkout in flight"
[ "$(as 3 "select public.zella_admin_plan_save('$BN', '$CORE', '{}', 'key-chk-neigh') ->> 'result'")" = saved ] && ok "another business saves while this one's checkout is in flight" || bad "neighbour refused"
[ "$(as 3 "select public.zella_admin_plan_get('$BK') ->> 'read_only_reason'")" = checkout_in_progress ] && [ -z "$(as 3 "select public.zella_admin_plan_get('$BN') ->> 'read_only_reason'")" ] \
  && ok "the read says why: read_only_reason checkout_in_progress (the other business: none)" || bad "read_only_reason during checkout: $(as 3 "select public.zella_admin_plan_get('$BK') ->> 'read_only_reason'")"
done_ok=1; n=0
for st in expired failed paid; do
  n=$((n + 1)); q "update public.billing_checkouts set status = '$st' where id = '$CK'" > /dev/null
  [ "$(as 3 "select public.zella_admin_plan_save('$BK', '$(if [ $((n % 2)) = 1 ]; then echo "$NOVA"; else echo "$CORE"; fi)', '{}', 'key-chk-done-$st') ->> 'result'")" = saved ] || { done_ok=0; bad "refused after the checkout $st"; }
done
[ $done_ok = 1 ] && [ "$(q "select count(*) from public.business_plans where business_id = '$BK'")" = 4 ] && ok "once the checkout expired, failed or was paid (no Stripe subscription in force): saves again" || bad "saves after the checkout"
# approving a Custom price: the checkout may have started after the request
RK=$(as 3 "select public.zella_admin_plan_save('$BK', '$CUST', '{\"minutes_high\": \"Fake reason for a test\"}', 'key-chk-cust1') ->> 'request_id'")
q "update public.billing_checkouts set status = 'open' where id = '$CK'" > /dev/null
[ "$(as 1 "select public.zella_admin_custom_plan_decide('$RK','approve',null)")" = CHECKOUT_IN_PROGRESS ] && [ "$(q "select count(*) from public.business_plans where business_id = '$BK'")" = 4 ] \
  && [ "$(q "select status from public.custom_plan_requests where id = '$RK'")" = pending ] && ok "approving a Custom price while a checkout is open: CHECKOUT_IN_PROGRESS, nothing saved, still pending" || bad "approved during a checkout"
q "update public.billing_checkouts set status = 'expired' where id = '$CK'" > /dev/null
[ "$(as 1 "select public.zella_admin_custom_plan_decide('$RK','approve',null) ->> 'status'")" = approved ] && ok "once the checkout expired, the Custom price is approved" || bad "approve after checkout expired"

# Spanish has no price: the same plan with English and Spanish costs the same
L1=$(as 3 "select public.zella_plan_evaluate('{\"tier\":\"core\",\"billing_interval\":\"monthly\",\"languages\":[\"en\"],\"trial_enabled\":false}') -> 'values'")
L2=$(as 3 "select public.zella_plan_evaluate('{\"tier\":\"core\",\"billing_interval\":\"monthly\",\"languages\":[\"en\",\"es\"],\"trial_enabled\":false}') -> 'values'")
[ "$(echo "$L1" | jq -c 'del(.languages)')" = "$(echo "$L2" | jq -c 'del(.languages)')" ] && ok "English and Spanish: the same price, setup fee and limits as English only" || bad "language price: $L1 / $L2"
as 3 "select public.zella_admin_plan_save('$BL', '{\"tier\":\"core\",\"billing_interval\":\"monthly\",\"languages\":[\"en\",\"es\"],\"trial_enabled\":false}', '{}', 'key-lang-0001')" > /dev/null
[ "$(q "select price_cents || ',' || setup_fee_cents from business_plans where business_id = '$BL'")" = "23900,19900" ] && ok "a saved English and Spanish Core plan is charged the Core price" || bad "saved language price"

# ---------------------------------------------------------------------------------------------------------------
# 7. Trial: off by default; only an approver (the owner or an admin the owner granted approvals.decide) turns it on
# ---------------------------------------------------------------------------------------------------------------
CORE_T='{"tier":"core","billing_interval":"monthly","languages":["en"],"trial_enabled":true}'
[ "$(q "select (public.zella_plan_evaluate_internal('$CORE') -> 'values' ->> 'trial_enabled')")" = false ] && ok "no plan includes a trial" || bad "trial default"
[ "$(as 3 "select public.zella_admin_plan_save('$BT', '$CORE_T', '{}', 'key-tri-00001')")" = TRIAL_OWNER_ONLY ] && ok "billing admin turning a trial on: TRIAL_OWNER_ONLY" || bad "trial by billing admin"
CUST_T=$(echo "$CUST" | jq -c '.trial_enabled = true')
[ "$(as 3 "select public.zella_admin_plan_save('$BT', '$CUST_T', '{}', 'key-tri-00002')")" = TRIAL_OWNER_ONLY ] && ok "billing admin asking for Custom with a trial: TRIAL_OWNER_ONLY" || bad "custom trial by billing admin"
[ "$(q "select count(*) from business_plans where business_id = '$BT'")/$(q "select count(*) from custom_plan_requests where business_id = '$BT'")" = 0/0 ] && ok "nothing saved by the refused trials" || bad "refused trial saved"
[ "$(as 2 "select public.zella_admin_plan_save('$BT', '$CORE_T', '{}', 'key-tri-00003') ->> 'result'")" = saved ] && ok "a delegated approver turns a trial on" || bad "delegated approver trial"
# a trial an approver turned on is kept by a later save; only turning one on is theirs
NOVA_T='{"tier":"nova","billing_interval":"monthly","languages":["en"],"trial_enabled":true}'
[ "$(as 3 "select public.zella_admin_plan_save('$BT', '$NOVA_T', '{}', 'key-tri-00004') ->> 'result'")" = saved ] && ok "billing admin may keep a trial already on" || bad "keep trial"
as 3 "select public.zella_admin_plan_save('$BT', '$CORE', '{}', 'key-tri-00005')" > /dev/null
[ "$(as 3 "select public.zella_admin_plan_save('$BT', '$CORE_T', '{}', 'key-tri-00006')")" = TRIAL_OWNER_ONLY ] && ok "after it was turned off, turning it on again is an approver's" || bad "trial back on"

# ---------------------------------------------------------------------------------------------------------------
# 8. Custom: a request with no effect until an approver approves; below the minimum only with a written reason
# ---------------------------------------------------------------------------------------------------------------
LIM0=$(q "select public.zella_plan_limits('$BA')::text"); CUR0=$(q "select (public.zella_billing_plan_current('$BA')).id")
CR=$(as 3 "select public.zella_admin_plan_save('$BA', '$CUST', '{\"minutes_high\": \"Fake reason for a test\"}', 'key-cust-0001')")
[ "$(echo "$CR" | jq -r .result)" = pending_approval ] && ok "Custom becomes a request (pending_approval)" || bad "custom: $CR"
RA=$(echo "$CR" | jq -r .request_id)
[ "$(q "select count(*) from business_plans where business_id = '$BA'")" = 1 ] && [ "$(q "select (public.zella_billing_plan_current('$BA')).id")" = "$CUR0" ] \
  && [ "$(q "select public.zella_plan_limits('$BA')::text")" = "$LIM0" ] && ok "while it waits: no new version, the plan in force and its limits unchanged" || bad "pending request had an effect"
[ "$(as 3 "select public.zella_admin_plan_get('$BA') -> 'custom_request' ->> 'status'")" = pending ] && ok "the read shows the request as pending" || bad "custom_request"
[ "$(as 3 "select public.zella_admin_custom_plan_decide('$RA','approve',null)")" = APPROVER_ONLY ] && ok "a billing admin who isn't an approver: APPROVER_ONLY" || bad "approver only"
# below the minimum
[ "$(as 3 "select public.zella_admin_plan_save('$BB', '$SMALL', '$NOACK', 'key-smal-0001')")" = CUSTOM_REASON_REQUIRED ] && ok "Custom below the minimum without a reason: CUSTOM_REASON_REQUIRED" || bad "below minimum no reason"
[ "$(as 3 "select public.zella_admin_plan_save('$BB', '$SMALL', '{\"custom_below_minimum\": \"no\"}', 'key-smal-0002')")" = CUSTOM_REASON_REQUIRED ] && ok "a reason shorter than 5 characters is no reason" || bad "short reason"
[ "$(q "select count(*) from custom_plan_requests where business_id = '$BB'")" = 0 ] && ok "nothing saved by the refused requests" || bad "refused request saved"
[ "$(as 3 "select public.zella_plan_evaluate('$SMALL') -> 'warnings'" | jq -r 'map(.code) | index("custom_below_minimum") != null')" = true ] && ok "evaluate warns custom_below_minimum, so the screen asks for the reason" || bad "warning missing"
[ "$(as 3 "select public.zella_plan_evaluate('$BYMIN') -> 'warnings'" | jq -r 'map(.code) | index("custom_below_minimum") != null')" = true ] && ok "3,000 expected minutes a month with 2 users: below the minimum (10 users always needed)" || bad "minutes alone met the minimum"
# the owner's cases (4 Dec 2026): users AND (locations OR minutes)
size() { echo "$SMALL" | jq -c ".business_users = $1 | .business_locations = $2 | .business_minutes_per_month = $3"; }
[ "$(as 3 "select public.zella_plan_evaluate('$(size 12 1 3500)') -> 'warnings'" | jq -r 'map(.code) | index("custom_below_minimum") == null')" = true ] && ok "12 users, 1 location, 3,500 minutes: meets the minimum" || bad "12 users and 3,500 minutes refused"
[ "$(as 3 "select public.zella_plan_evaluate('$(size 5 6 4000)') -> 'warnings'" | jq -r 'map(.code) | index("custom_below_minimum") != null')" = true ] && ok "5 users, 6 locations, 4,000 minutes: below the minimum" || bad "5 users met the minimum"
[ "$(as 3 "select public.zella_plan_evaluate('$(size 10 4 500)') -> 'warnings'" | jq -r 'map(.code) | index("custom_below_minimum") == null')" = true ] && ok "10 users and 4 locations: meets the minimum" || bad "10 users and 4 locations refused"
[ "$(as 3 "select public.zella_plan_evaluate('$(size 10 3 2999)') -> 'warnings'" | jq -r 'map(.code) | index("custom_below_minimum") != null')" = true ] && ok "10 users, 3 locations, 2,999 minutes: below the minimum" || bad "edge below met the minimum"
[ "$(as 3 "select public.zella_plan_evaluate('$CUST') -> 'warnings'" | jq -r 'map(.code) | index("custom_below_minimum") == null')" = true ] && ok "12 users and 5 locations meet the minimum" || bad "users rule"
# the business's size, not the allowances, decides
BIGALLOW=$(echo "$SMALL" | jq -c '.team_seats = 20 | .locations = 8 | .minutes = 6000')
[ "$(as 3 "select public.zella_plan_evaluate('$BIGALLOW') -> 'warnings'" | jq -r 'map(.code) | index("custom_below_minimum") != null')" = true ] && ok "large allowances for a small business: still below the minimum" || bad "allowances decided"
SMALLALLOW=$(echo "$CUST" | jq -c '.team_seats = 2 | .locations = 1 | .minutes = 500')
[ "$(as 3 "select public.zella_plan_evaluate('$SMALLALLOW') -> 'warnings'" | jq -r 'map(.code) | index("custom_below_minimum") == null')" = true ] && ok "small allowances for a large business: meets the minimum" || bad "allowances decided (2)"
for k in business_users business_locations business_minutes_per_month; do
  [ "$(as 3 "select public.zella_plan_evaluate('$(echo "$CUST" | jq -c "del(.$k)")') -> 'errors'" | jq -r --arg k $k 'index($k) != null')" = true ] || bad "missing $k not an error"
done
[ "$(as 3 "select public.zella_admin_plan_save('$BB', '$(echo "$CUST" | jq -c 'del(.business_users)')', '{}', 'key-size-0001')")" = INVALID_PLAN ] && ok "Custom without the business's size: INVALID_PLAN (business_users, business_locations, business_minutes_per_month required)" || bad "size required"
for bad_v in '.business_users = 0' '.business_users = 100001' '.business_locations = 0' '.business_locations = 10001' '.business_minutes_per_month = -1' '.business_minutes_per_month = 10000001' '.business_users = 2.5' '.business_users = "12"'; do
  [ "$(as 3 "select public.zella_plan_evaluate('$(echo "$CUST" | jq -c "$bad_v")') ->> 'ok'")" = false ] || bad "accepted $bad_v"
done
# "Why Custom": required, 5 to 1,000 characters
[ "$(as 3 "select public.zella_plan_evaluate('$(echo "$CUST" | jq -c 'del(.custom_reason)')') -> 'errors'" | jq -r 'index("custom_reason") != null')" = true ] \
  && [ "$(as 3 "select public.zella_admin_plan_save('$BB', '$(echo "$CUST" | jq -c 'del(.custom_reason)')', '{}', 'key-why-00001')")" = INVALID_PLAN ] && ok "Custom without a reason: INVALID_PLAN, custom_reason in errors" || bad "custom_reason required"
for bad_v in '.custom_reason = "  abc  "' '.custom_reason = 12345' ".custom_reason = \"$(printf 'x%.0s' $(seq 1 1001))\""; do
  [ "$(as 3 "select public.zella_plan_evaluate('$(echo "$CUST" | jq -c "$bad_v")') -> 'errors'" | jq -r 'index("custom_reason") != null')" = true ] || bad "accepted $bad_v"
done
[ "$(as 3 "select public.zella_plan_evaluate('$(echo "$CUST" | jq -c ".custom_reason = \"$(printf 'x%.0s' $(seq 1 1000))\"")') ->> 'ok'")" = true ] && ok "a reason of 1,000 characters is accepted; under 5 (trimmed), over 1,000 or not text is an error" || bad "1000 chars refused"
[ "$(as 3 "select public.zella_plan_evaluate('$(echo "$CORE" | jq -c '.custom_reason = "x"')') ->> 'ok'")" = true ] && [ "$(as 3 "select ((public.zella_plan_evaluate('$(echo "$CORE" | jq -c '.custom_reason = "Fake reason"')') -> 'values') ? 'custom_reason')::text")" = false ] \
  && ok "ready plans ignore custom_reason" || bad "ready plan custom_reason"
ok "sizes outside 1 to 100,000 users, 1 to 10,000 locations, 0 to 10,000,000 minutes, or not whole numbers, are errors"
[ "$(as 3 "select public.zella_plan_evaluate('$(echo "$SMALL" | jq -c '.business_actuals = {"users": 50, "locations": 50}')') -> 'warnings'" | jq -r 'map(.code) | index("custom_below_minimum") != null')" = true ] && ok "a business_actuals sent by the caller is ignored" || bad "caller actuals trusted"
# what the business really has today counts when it is more than stated: 10 active members, stated 2
BR=$(mk 'Test Step Real')
for n in 0 1 2 3 4 5 6 7 8 9; do q "insert into auth.users (id, email, invited_at) values ('c9500000-0000-0000-0000-00000000000$n', 'member$n@example.com', now());
  insert into public.business_members (business_id, user_id, role, status) values ('$BR', 'c9500000-0000-0000-0000-00000000000$n', 'staff', 'active')" > /dev/null; done
REAL=$(echo "$SMALL" | jq -c --arg b "$BR" '.business_users = 2 | .business_locations = 4 | .business_id = $b')
[ "$(as 3 "select public.zella_admin_plan_get('$BR') -> 'business_actuals' ->> 'users'")" = 10 ] && ok "the read gives the business's real size (10 active members)" || bad "business_actuals"
[ "$(as 3 "select public.zella_plan_evaluate('$REAL') -> 'warnings'" | jq -r 'map(.code) | index("custom_below_minimum") == null')" = true ] && ok "evaluate with business_id: 10 real members and 4 locations meet the minimum though 2 users were stated" || bad "real members not counted"
RR=$(as 3 "select public.zella_admin_plan_save('$BR', '$(echo "$REAL" | jq -c 'del(.business_id)')', '{}', 'key-real-0001')")
[ "$(echo "$RR" | jq -r .result)" = pending_approval ] && ok "the save counts the real members too: no reason needed" || bad "save real size: $RR"
[ "$(q "select plan_values -> 'business_actuals' ->> 'users' from custom_plan_requests where id = '$(echo "$RR" | jq -r .request_id)'")" = 10 ] && ok "the request keeps the real size seen when it was made" || bad "actuals on request"
SR=$(as 3 "select public.zella_admin_plan_save('$BB', '$SMALL', '{\"custom_below_minimum\": \"Fake: a long-standing partner deal\"}', 'key-smal-0003')")
RB_ID=$(echo "$SR" | jq -r .request_id)
[ "$(echo "$SR" | jq -r .result)" = pending_approval ] && ok "with a written reason it becomes a request" || bad "below minimum with reason: $SR"
[ "$(q "select a ->> 'reason' from custom_plan_requests c, jsonb_array_elements(c.acknowledged_warnings) a where c.id = '$RB_ID' and a ->> 'code' = 'custom_below_minimum'")" = "Fake: a long-standing partner deal" ] && ok "the reason is kept on the request" || bad "reason on request"
[ "$(q "select new_data ->> 'below_minimum_reason' from audit_logs where action = 'billing.custom_plan_requested' and entity_id = '$RB_ID'")" = "Fake: a long-standing partner deal" ] && ok "the reason is in the audit record" || bad "reason in audit"
[ "$(as 2 "select public.zella_admin_approvals_page('{}')" | jq -r --arg id "$RB_ID" '.rows[] | select(.id == $id) | .detail.below_minimum_reason')" = "Fake: a long-standing partner deal" ] && ok "the approver sees the reason in the approvals list" || bad "reason for approver"
[ "$(as 3 "select public.zella_admin_plan_get('$BB') -> 'custom_request' ->> 'below_minimum_reason'")" = "Fake: a long-standing partner deal" ] && ok "the plan step shows the reason with the waiting request" || bad "reason in read"
[ "$(as 3 "select public.zella_admin_plan_get('$BB') -> 'custom_request' -> 'values'" | jq -c '[.business_users, .business_locations, .business_minutes_per_month]')" = "[3,1,500]" ] && ok "the read returns the stated business size with the request" || bad "size in read"
[ "$(as 2 "select public.zella_admin_approvals_page('{}')" | jq -c --arg id "$RB_ID" '.rows[] | select(.id == $id) | .detail | [.business_users, .business_locations, .business_minutes_per_month, .business_actuals.users]')" = "[3,1,500,0]" ] && ok "the approver sees the stated size and the real one" || bad "size for approver"
[ "$(q "select new_data -> 'values' ->> 'business_minutes_per_month' from audit_logs where action = 'billing.custom_plan_requested' and entity_id = '$RB_ID'")" = 500 ] && ok "the size is in the audit record" || bad "size in audit"
[ "$(q "select plan_values ->> 'custom_reason' from custom_plan_requests where id = '$RB_ID'")" = "Fake: needs a bespoke contract" ] \
  && [ "$(q "select new_data -> 'values' ->> 'custom_reason' from audit_logs where action = 'billing.custom_plan_requested' and entity_id = '$RB_ID'")" = "Fake: needs a bespoke contract" ] \
  && [ "$(as 2 "select public.zella_admin_approvals_page('{}')" | jq -r --arg id "$RB_ID" '.rows[] | select(.id == $id) | .detail.custom_reason')" = "Fake: needs a bespoke contract" ] \
  && [ "$(as 3 "select public.zella_admin_plan_get('$BB') -> 'custom_request' -> 'values' ->> 'custom_reason'")" = "Fake: needs a bespoke contract" ] \
  && ok "\"Why Custom\" is kept on the request, in the audit, in the approvers' list and in the read" || bad "custom_reason stored"
echo "$(as 3 "select public.zella_admin_approvals_page('{}')")" | grep -Eq "$COSTKEYS" && bad "approvals list gives a billing admin costs" || ok "approvals list: no cost for a billing admin"
AP2=$(as 2 "select public.zella_admin_approvals_page('{}')")
[ "$(echo "$AP2" | jq -r --arg id "$RB_ID" '.rows[] | select(.id == $id) | [.can_decide, (.detail | has("estimate"))] | join(",")')" = "true,false" ] && ! echo "$AP2" | grep -Eq "$COSTKEYS" \
  && ok "approvals list: a delegated approver can decide but sees no cost (D-72)" || bad "approvals list for a delegated approver: $(echo "$AP2" | jq -c --arg id "$RB_ID" '.rows[] | select(.id == $id)')"
[ "$(as 1 "select public.zella_admin_approvals_page('{}')" | jq -r --arg id "$RB_ID" '.rows[] | select(.id == $id) | .detail | has("estimate")')" = true ] \
  && ok "approvals list: the owner sees the estimate" || bad "approvals list estimate for the owner"

# a request id from business B can't touch business A
RA_BEFORE=$(q "select status from custom_plan_requests where id = '$RA'")
[ "$(as 3 "select public.zella_admin_plan_save('$BA', '$CUST', '{\"minutes_high\": \"Fake reason for a test\", \"replace_pending_request\": \"$RB_ID\"}', 'key-cust-0002')")" = PENDING_REQUEST_EXISTS ] \
  && [ "$(q "select status from custom_plan_requests where id = '$RB_ID'")" = pending ] && [ "$(q "select status from custom_plan_requests where id = '$RA'")" = "$RA_BEFORE" ] \
  && ok "replacing with business B's request id on business A: PENDING_REQUEST_EXISTS, both requests untouched" || bad "cross business replace"
[ "$(as 2 "select public.zella_admin_custom_plan_decide('$RB_ID','approve','Fake approval') ->> 'business_id'")" = "$BB" ] \
  && [ "$(q "select count(*) from business_plans where business_id = '$BA'")" = 1 ] && [ "$(q "select (public.zella_billing_plan_current('$BA')).tier")" = core ] \
  && [ "$(q "select (public.zella_billing_plan_current('$BB')).tier")" = custom ] && ok "approving B's request changes B only; A keeps Core" || bad "cross business approve"
[ "$(q "select count(*) from business_plans where business_id = '$BB' and acknowledged_warnings @> '[{\"code\": \"custom_below_minimum\"}]'")" = 1 ] && ok "the approved version keeps the reason" || bad "reason on version"

# a ready plan saved after a request withdraws it, but only the request the admin confirmed (CodeRabbit on #227: the
# confirmation is bound to the request in the save itself, never to the page's last read)
[ "$(as 3 "select public.zella_admin_plan_save('$BA', '$NOVA', '{}', 'key-nova-0000')")" = PENDING_REQUEST_EXISTS ] \
  && [ "$(q "select status from custom_plan_requests where id = '$RA'")" = pending ] && [ "$(q "select count(*) from business_plans where business_id = '$BA'")" = 1 ] \
  && ok "saving Nova while a Custom request waits, without confirming it: PENDING_REQUEST_EXISTS, nothing saved, still pending" || bad "silent withdraw"
[ "$(as 3 "select public.zella_admin_plan_save('$BA', '$NOVA', '{\"replace_pending_request\": \"$RB_ID\"}', 'key-nova-000b')")" = PENDING_REQUEST_EXISTS ] \
  && [ "$(q "select status from custom_plan_requests where id = '$RA'")" = pending ] && [ "$(q "select count(*) from business_plans where business_id = '$BA'")" = 1 ] \
  && ok "saving Nova confirming another request (one the page didn't show): PENDING_REQUEST_EXISTS, nothing saved" || bad "withdraw with another id"
[ "$(as 3 "select public.zella_admin_plan_save('$BA', '$NOVA', '{\"replace_pending_request\": \"$RA\"}', 'key-nova-0001') ->> 'withdrawn_request_id'")" = "$RA" ] \
  && [ "$(q "select status from custom_plan_requests where id = '$RA'")" = withdrawn ] && ok "saving Nova confirming the waiting request withdraws exactly that one" || bad "withdraw"
[ "$(as 1 "select public.zella_admin_custom_plan_decide('$RA','approve',null)")" = NOT_PENDING ] && ok "the withdrawn request can't be approved later" || bad "approve withdrawn"
[ "$(as 3 "select public.zella_admin_plan_get('$BA') -> 'custom_request' ->> 'status'")" = withdrawn ] && ok "the read shows the newest request as withdrawn" || bad "withdrawn read"

# approved after Stripe started: refused
RC=$(as 3 "select public.zella_admin_plan_save('$BC', '$CUST', '{\"minutes_high\": \"Fake reason for a test\"}', 'key-cust-gamm') ->> 'request_id'")
q "insert into public.subscriptions (business_id, status, provider, external_subscription_id) values ('$BC','active','stripe','sub_test_2')" > /dev/null
[ "$(as 1 "select public.zella_admin_custom_plan_decide('$RC','approve',null)")" = STRIPE_PLAN_MANAGED ] && [ "$(q "select count(*) from business_plans where business_id = '$BC'")" = 0 ] \
  && ok "a request approved after Stripe started billing is refused, nothing saved" || bad "decide stripe"
# the requester can't approve their own; a delegated approver approves the owner's
RD=$(as 1 "select public.zella_admin_plan_save('$BD', '$CUST', '{\"minutes_high\": \"Fake reason for a test\"}', 'key-cust-delt') ->> 'request_id'")
[ "$(as 1 "select public.zella_admin_custom_plan_decide('$RD','approve',null)")" = SECOND_PERSON_REQUIRED ] && ok "the owner can't approve their own request" || bad "self approve"
[ "$(as 2 "select public.zella_admin_custom_plan_decide('$RD','approve',null) ->> 'status'")" = approved ] && ok "a delegated approver approves the owner's request" || bad "delegated approver approve"

# ---------------------------------------------------------------------------------------------------------------
# 9. Discounts: every plan-fee discount waits for an approver (the owner or a delegated approver)
# ---------------------------------------------------------------------------------------------------------------
[ "$(q "select approval_above_bp from billing_discount_policy")" = 0 ] && ok "the discount rule: approval above 0%, so every discount" || bad "policy value"
as 3 "select public.zella_admin_plan_save('$BE', '$CORE', '{}', 'key-epsi-0001')" > /dev/null
D=$(as 3 "select public.zella_admin_plan_discount_set('$BE', 500, 'key-disc-0001')")
[ "$(echo "$D" | jq -r '.approval.status')" = pending ] && ok "a 5% discount waits for approval" || bad "5% discount: $D"
[ "$(q "select (public.zella_plan_effective_price('$BE') ->> 'amount_minor')")" = 23900 ] && ok "until approved, the fee stays the list price" || bad "pending discount applied"
AL=$(q "select title || ' | ' || detail from platform_alerts where kind = 'discount_approval_needed' and dedupe_key = 'discount_approval:$(echo "$D" | jq -r .approval.id)'")
[ "$AL" = "A discount is waiting for your approval | Every discount needs approval. A discount was entered; it applies only once an approver (the owner or an admin the owner chose) approves it." ] \
  && ok "the approvers' alert says every discount needs approval" || bad "alert text: $AL"
[ "$(as 1 "select public.zella_admin_discount_policy_save('{\"approval_above_bp\": 1000}')")" = INVALID_INPUT ] && ok "the threshold can't be raised again (INVALID_INPUT)" || bad "policy raise"
[ "$(as 3 "select public.zella_admin_discount_decide('$(echo "$D" | jq -r .approval.id)','approve',null)")" = APPROVER_ONLY ] && ok "a billing admin can't approve a discount" || bad "discount approver"
[ "$(as 2 "select public.zella_admin_discount_decide('$(echo "$D" | jq -r .approval.id)','approve','Fake approval') ->> 'status'")" = approved ] \
  && [ "$(q "select (public.zella_plan_effective_price('$BE') ->> 'amount_minor')")" = 22705 ] && ok "approved by a delegated approver, the fee is 5% off (239.00 to 227.05)" || bad "approved discount"

# a Custom plan can have a plan-fee discount, approved like every discount (owner, 4 Dec 2026)
DC=$(as 3 "select public.zella_admin_plan_discount_set('$BB', 500, 'key-disc-cust')")
[ "$(echo "$DC" | jq -r '.approval.status')" = pending ] && ok "a 5% discount on a Custom plan waits for approval" || bad "custom discount: $DC"
[ "$(as 2 "select public.zella_admin_discount_decide('$(echo "$DC" | jq -r .approval.id)','approve','Fake approval') ->> 'status'")" = approved ] \
  && [ "$(q "select (public.zella_plan_effective_price('$BB') ->> 'amount_minor')")" = 247000 ] && ok "approved, the Custom fee is 5% off (2,600.00 to 2,470.00)" || bad "custom discount approved"

# ---------------------------------------------------------------------------------------------------------------
# 10. Costs and profit with the partner rule applied (sql/zella_platform_approvers.sql; D-72): the owner and the
#     partner see them; a delegated approver and a plain billing admin never do
# ---------------------------------------------------------------------------------------------------------------
if [ "$ZBASE" = today ]; then echo "NOTE not run on today's production: section 10 (costs with the partner rule) needs files that refuse there (stale base, D-258); it runs on the before base"; else
for f in zella_admin_access_safety zella_live_switches zella_platform_approvers; do
  "${P[@]}" -f "$REPO/sql/$f.sql" > /dev/null 2>&1 || { bad "the partner rule needs $f.sql: $(err "$DB" "$REPO/sql/$f.sql")"; break; }
done
"${P[@]}" -c "set role service_role" -c "select public.zella_platform_partner_set('${U}1', '${U}8', 'Fake partner for the cost check')" > /dev/null 2>&1 || bad "naming the partner"
[ "$(q "select public.zella_platform_approver_kind('${U}8')")" = partner ] && ok "the partner is named (zella_platform_approver_kind)" || bad "partner kind"
# one Custom request waiting, so the approvals list has a row to show (or hide) costs in
BX=$(mk 'Test Step Costs')
[ "$(as 3 "select public.zella_admin_plan_save('$BX', '$CUST', '{\"minutes_high\": \"Fake reason for a test\"}', 'key-cost-0001') ->> 'result'")" = pending_approval ] || bad "a Custom request for the cost check"
costs() { as "$1" "select (public.zella_admin_plan_get('$BA') ->> 'costs_visible') || ',' || (public.zella_plan_evaluate('$CUST') -> 'estimate' ? 'monthly_cost_cents')::text || ','
  || coalesce((select bool_or(r -> 'detail' ? 'estimate') from jsonb_array_elements(public.zella_admin_approvals_page('{}') -> 'rows') r where r ->> 'kind' = 'custom_plan')::text, 'none')"; }
[ "$(costs 1)" = "true,true,true" ] && ok "owner sees costs in the read, the evaluator and the approvals list" || bad "owner costs: $(costs 1)"
[ "$(costs 8)" = "true,true,true" ] && ok "partner sees costs in the read, the evaluator and the approvals list (D-72)" || bad "partner costs: $(costs 8)"
# no cost or profit value anywhere in the read (a version's estimate and margin_after_discount answer null)
[[ "$(costs 2)" == "false,false,"* ]] && [ "$(as 2 "select public.zella_admin_plan_get('$BA')" | jq --arg k "^($COSTKEYS|estimate)$" '[.. | objects | to_entries[] | select((.key | test($k)) and .value != null)] | length')" = 0 ] \
  && ok "delegated approver (approvals.decide) still sees no costs with the partner rule applied (D-72)" || bad "delegated approver costs: $(costs 2)"
[[ "$(costs 3)" == "false,false,"* ]] && ok "a plain billing admin sees no costs" || bad "billing admin costs: $(costs 3)"
[ "$(as 2 "select public.zella_admin_plan_get('$BA') ->> 'can_set_trial'")" = true ] && ok "the delegated approver keeps the trial switch (only costs are hidden)" || bad "delegated approver trial"
q "update public.platform_admins set is_active = false where user_id = '${U}8'" > /dev/null
[ "$(as 8 "select public.zella_admin_plan_get('$BA') ->> 'costs_visible'")" != true ] && ok "a partner no longer active sees no costs (fails closed)" || bad "inactive partner costs"
fi

# ---------------------------------------------------------------------------------------------------------------
# 11. Approving a Custom price checks the minimum again: a request that met it when made, below it now (the price
#     list's minimum was raised meanwhile), needs a written reason. The requester's reason counts; without one, the
#     approver may write it while approving (owner, 4 Dec 2026, option A): kept on the request with who and when, in the
#     audit record and on the approved version. Test fixture: the current list's minimum is raised in place (the price
#     list is immutable to the app; triggers are bypassed here as the superuser only)
# ---------------------------------------------------------------------------------------------------------------
BM=$(mk 'Test Step Minimum'); BW=$(mk 'Test Step Minimum Reason'); BO=$(mk 'Test Step Minimum Other'); BQ=$(mk 'Test Step Minimum Decline')
HI='{"minutes_high": "Fake reason for a test"}'
RM=$(as 3 "select public.zella_admin_plan_save('$BM', '$CUST', '$HI', 'key-min-00001') ->> 'request_id'")
RO=$(as 3 "select public.zella_admin_plan_save('$BO', '$CUST', '$HI', 'key-min-00003') ->> 'request_id'")
RQ=$(as 3 "select public.zella_admin_plan_save('$BQ', '$CUST', '$HI', 'key-min-00004') ->> 'request_id'")
RO_ACK=$(q "select acknowledged_warnings::text from public.custom_plan_requests where id = '$RO'")
minusers() { "${P[@]}" -c "set session_replication_role = replica" -c "update public.pricing_plan_limits l set value = $1 from public.pricing_plans p
  where p.catalog_version = l.catalog_version and p.plan_code = l.plan_code and p.tier = 'custom' and p.catalog_version = (select version from public.pricing_catalog_versions where is_current)
    and l.limit_key = 'eligibility_min_users'" > /dev/null; }
minusers 20
[ "$(as 3 "select public.zella_plan_evaluate('$CUST') -> 'warnings'" | jq -r 'map(.code) | index("custom_below_minimum") != null')" = true ] || bad "fixture: 12 users still meet a minimum of 20"
RM_ACK=$(q "select acknowledged_warnings::text from public.custom_plan_requests where id = '$RM'")
unchanged() { [ "$(q "select count(*) from public.business_plans where business_id = '$BM'")" = 0 ] && [ "$(q "select status || ' ' || acknowledged_warnings::text from public.custom_plan_requests where id = '$RM'")" = "pending $RM_ACK" ]; }
[ "$(as 1 "select public.zella_admin_custom_plan_decide('$RM','approve',null)")" = CUSTOM_REASON_REQUIRED ] && unchanged \
  && ok "the minimum raised after the request: approval without a reason refused CUSTOM_REASON_REQUIRED, nothing saved, still pending" || bad "approved below the minimum without a reason"
[ "$(as 1 "select public.zella_admin_custom_plan_decide('$RM','approve',null,'    ')")" = CUSTOM_REASON_REQUIRED ] && unchanged \
  && [ "$(as 1 "select public.zella_admin_custom_plan_decide('$RM','approve',null,' abcd ')")" = CUSTOM_REASON_REQUIRED ] && unchanged \
  && ok "an empty, blank or shorter than 5 character reason at approval is refused CUSTOM_REASON_REQUIRED, nothing saved" || bad "blank or short approver reason accepted"
[ "$(as 1 "select public.zella_admin_custom_plan_decide('$RM','approve',null,'$(printf 'x%.0s' $(seq 1 501))')")" = INVALID_INPUT ] && unchanged \
  && ok "a reason over 500 characters (the request reason's limit) is refused INVALID_INPUT, nothing saved" || bad "501 character reason accepted"
[ "$(as 4 "select public.zella_admin_custom_plan_decide('$RM','approve',null,'Fake: a member trying')")" = NOT_ALLOWED ] && [ "$(as 3 "select public.zella_admin_custom_plan_decide('$RM','approve',null,'Fake: the requester trying')")" = APPROVER_ONLY ] && unchanged \
  && ok "a business member or a non-approver can't approve by writing a reason" || bad "reason opened approval to others"
REASON500=$(printf 'y%.0s' $(seq 1 500))
D=$(as 1 "select public.zella_admin_custom_plan_decide('$RM','approve',null,'  $REASON500  ')")
[ "$(echo "$D" | jq -r '[.status, .reason_saved] | join(",")')" = "approved,true" ] && ok "with a reason of 500 characters written at approval: approved (reason_saved true)" || bad "approve with approver reason: $D"
[ "$(q "select a ->> 'reason' = '$REASON500' and a ->> 'given_by' = '${U}1' and a ->> 'given_at' = 'approval' and (a ->> 'given_on')::timestamptz > now() - interval '5 minutes'
       from public.custom_plan_requests c, jsonb_array_elements(c.acknowledged_warnings) a where c.id = '$RM' and a ->> 'code' = 'custom_below_minimum'")" = t ] \
  && ok "the reason is kept on the request, trimmed, with the approver's id and the time" || bad "approver reason on request"
[ "$(q "select new_data ->> 'below_minimum_reason' = '$REASON500' and new_data ->> 'below_minimum_reason_by' = '${U}1' from public.audit_logs where action = 'billing.custom_plan_decided' and entity_id = '$RM'")" = t ] \
  && ok "the audit record has the reason and who wrote it (DB-13)" || bad "approver reason in audit"
[ "$(q "select count(*) from public.business_plans b, jsonb_array_elements(b.acknowledged_warnings) a where b.business_id = '$BM' and a ->> 'code' = 'custom_below_minimum' and a ->> 'given_by' = '${U}1'")" = 1 ] \
  && ok "the approved version keeps the approver's reason" || bad "approver reason on version"
[ "$(q "select acknowledged_warnings::text || status from public.custom_plan_requests where id = '$RO'")" = "${RO_ACK}pending" ] && [ "$(q "select count(*) from public.business_plans where business_id = '$BO'")" = 0 ] \
  && ok "the other business's request is untouched (still pending, its reasons unchanged, no plan)" || bad "other business changed"
[ "$(as 1 "select public.zella_admin_custom_plan_decide('$RQ','decline','Fake: ask again with a reason') ->> 'status'")" = declined ] && ok "below the minimum it can still be declined without a reason" || bad "decline below minimum"
RW=$(as 3 "select public.zella_admin_plan_save('$BW', '$CUST', '{\"minutes_high\": \"Fake reason for a test\", \"custom_below_minimum\": \"Fake: agreed with the owner\"}', 'key-min-00002') ->> 'request_id'")
DW=$(as 1 "select public.zella_admin_custom_plan_decide('$RW','approve',null,'Fake: the approver would overwrite this')")
[ "$(echo "$DW" | jq -r '[.status, .reason_saved] | join(",")')" = "approved,false" ] \
  && [ "$(q "select string_agg(a ->> 'reason', '|') from public.custom_plan_requests c, jsonb_array_elements(c.acknowledged_warnings) a where c.id = '$RW' and a ->> 'code' = 'custom_below_minimum'")" = "Fake: agreed with the owner" ] \
  && ok "a request carrying the requester's reason is approved; the requester's reason is never overwritten (an approver's is not added, reason_saved false)" || bad "requester reason overwritten: $DW"
minusers 10
[ "$(as 3 "select public.zella_plan_evaluate('$CUST') -> 'warnings'" | jq -r 'map(.code) | index("custom_below_minimum") == null')" = true ] || bad "fixture: minimum not restored"
# the approval screen's path: the edge sends p_reason only when one is written; a three-argument call stays the same
[ "$(q "select count(*) from pg_proc where proname = 'zella_admin_custom_plan_decide' and pronamespace = 'public'::regnamespace")" = 2 ] \
  && [ "$(q "select has_function_privilege('anon', 'public.zella_admin_custom_plan_decide(uuid,text,text,text)', 'execute')::text || has_function_privilege('authenticated', 'public.zella_admin_custom_plan_decide(uuid,text,text,text)', 'execute')::text")" = falsetrue ] \
  && ok "decide with a reason (four arguments) next to the three-argument call: signed-in admins only, never anon" || bad "decide signatures or grants"

# ---------------------------------------------------------------------------------------------------------------
# 11. CodeRabbit review 6201866631 on PR #227
# ---------------------------------------------------------------------------------------------------------------
# approval checks the business's size NOW: RR was asked with 10 active members (meets the minimum, no reason); the
# members have since left, so approving it needs a written reason. The request's values stay as they were
RR_ID=$(echo "$RR" | jq -r .request_id)
RR_VALS=$(q "select plan_values::text from public.custom_plan_requests where id = '$RR_ID'")
q "update public.business_members set status = 'suspended' where business_id = '$BR'" > /dev/null
[ "$(as 1 "select public.zella_admin_custom_plan_decide('$RR_ID','approve',null)")" = CUSTOM_REASON_REQUIRED ] \
  && [ "$(q "select status from public.custom_plan_requests where id = '$RR_ID'")" = pending ] && [ "$(q "select count(*) from public.business_plans where business_id = '$BR'")" = 0 ] \
  && ok "approval uses the business's size today: members left since the request, so a reason is required (nothing saved)" || bad "approval used the size saved with the request"
DR=$(as 1 "select public.zella_admin_custom_plan_decide('$RR_ID','approve',null,'Fake: the team is rehiring next month')")
[ "$(echo "$DR" | jq -r '[.status, .reason_saved] | join(",")')" = "approved,true" ] && [ "$(q "select plan_values::text from public.custom_plan_requests where id = '$RR_ID'")" = "$RR_VALS" ] \
  && ok "with the approver's reason it is approved, and the request's stored values are unchanged" || bad "approve with reason after size change: $DR"
BRD=$(mk 'Test Step Decline Now')
RRD=$(as 3 "select public.zella_admin_plan_save('$BRD', '$SMALL', '{\"custom_below_minimum\": \"Fake: a long-standing partner deal\"}', 'key-rdec-0001') ->> 'request_id'")
[ "$(as 1 "select public.zella_admin_custom_plan_decide('$RRD','decline','Fake: no') ->> 'status'")" = declined ] && ok "declining stays open whatever the size" || bad "decline after size check"

# a discount retry (the same key) or an unchanged entry names the approval of the discount it refers to: waiting
# stays waiting, never "saved" (the screen keeps the waiting words)
D7=$(as 3 "select public.zella_admin_plan_discount_set('$BE', 700, 'key-disc-0007')")
D7R=$(as 3 "select public.zella_admin_plan_discount_set('$BE', 700, 'key-disc-0007')")
D7U=$(as 3 "select public.zella_admin_plan_discount_set('$BE', 700, 'key-disc-0008')")
[ "$(echo "$D7" | jq -r .approval.status)/$(echo "$D7R" | jq -r '[.result, .approval.status] | join(",")')/$(echo "$D7U" | jq -r '[.result, .approval.status] | join(",")')" = "pending/duplicate,pending/unchanged,pending" ] \
  && ok "a retried or unchanged discount still waiting answers approval pending" || bad "retry approval: $D7R | $D7U"
as 2 "select public.zella_admin_discount_decide('$(echo "$D7" | jq -r .approval.id)','decline','Fake: too much')" > /dev/null
[ "$(as 3 "select public.zella_admin_plan_discount_set('$BE', 700, 'key-disc-0007')" | jq -r '[.result, .approval.status] | join(",")')" = "duplicate,declined" ] \
  && ok "a retry of a declined discount answers approval declined" || bad "retry declined"
[ "$(as 3 "select public.zella_admin_plan_discount_set('$BE', 500, 'key-disc-0001')" | jq -r '[.result, .approval.status] | join(",")')" = "duplicate,approved" ] \
  && ok "a retry of an approved discount answers approval approved" || bad "retry approved"
[ "$(as 3 "select public.zella_admin_plan_discount_set('$BE', 0, 'key-disc-zero')" | jq -c '[.result, .approval]')" = '["saved",null]' ] && ok "removing a discount needs no approval (approval null)" || bad "remove discount"

# Core, Nova and Apex: a save names the price list version the admin reviewed; another version is refused PRICE_LOCKED
# and nothing is saved (a list that changed only allowances can't slip through); the same version saves as before
BK=$(mk 'Test Step Catalog')
[ "$(as 3 "select public.zella_admin_plan_save('$BK', '$(echo "$NOVA" | jq -c '.catalog_version = "v10"')', '{}', 'key-catv-0001')")" = PRICE_LOCKED ] \
  && [ "$(q "select count(*) from public.business_plans where business_id = '$BK'")" = 0 ] && ok "a save from another price list version is refused PRICE_LOCKED, nothing saved" || bad "stale catalog version saved"
[ "$(as 3 "select public.zella_admin_plan_save('$BK', '$(echo "$NOVA" | jq -c --arg v "$CV" '.catalog_version = $v')', '{}', 'key-catv-0002') ->> 'result'")" = saved ] && ok "the version shown saves as before" || bad "current catalog version refused"
[ "$(as 3 "select public.zella_admin_plan_save('$BK', '$(echo "$NOVA" | jq -c '.catalog_version = 11')', '{}', 'key-catv-0003')")" = PRICE_LOCKED ] && ok "a catalog version that isn't text is refused too" || bad "number catalog version"

# the published limits the cards and Compare plans show come with the options, from the same price list; unlimited is
# a word; a limit the list doesn't set is absent; the evaluator still gives every price
G=$(as 3 "select public.zella_admin_plan_get('$BA')")
[ "$(echo "$G" | jq -c '.options.plans[0].monthly | [.price_cents, .concurrent_calls, .crm_contacts, .max_call_minutes, .automation_runs, .custom_fields, .spend_limit_cents]')" = "[23900,2,1000,10,1000,0,10000]" ] \
  && [ "$(echo "$G" | jq -c '.options.plans[2].yearly | [.price_cents, .custom_fields, .crm_contacts]')" = '[1099000,"unlimited",50000]' ] \
  && ok "options carry the published limits (Core 2 calls at once, 1,000 CRM contacts; Apex custom fields unlimited)" || bad "limits: $(echo "$G" | jq -c '.options.plans[0].monthly')"
[ "$("${P[@]}" -c "begin; set local session_replication_role = replica; delete from public.pricing_plan_limits l using public.pricing_plans p where p.plan_code = l.plan_code and p.catalog_version = l.catalog_version and p.tier = 'core' and l.limit_key = 'concurrent_calls' and p.catalog_version = '$CV';
   select (public.zella_plan_step_options() #> '{plans,0,monthly}') ? 'concurrent_calls'; rollback;")" = f ] && ok "a limit the price list doesn't set is absent, never 0" || bad "absent limit"

# CodeAnt on #227: a save holds the current price list until it commits, so a publish waits for it: the version the
# save checked and the prices it evaluated are one list. A save left open for 3 seconds: the publish's wait is measured
BPUB=$(mk 'Test Step Publish Race')
"${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '${U}3', 'role', 'authenticated', 'aal', 'aal2')::text, true);
  set local role authenticated; select public.zella_admin_plan_save('$BPUB', '$(echo "$NOVA" | jq -c --arg v "$CV" '.catalog_version = $v')', '{}', 'key-race-0001'); reset role; select pg_sleep(3); commit;" > /dev/null 2>&1 &
sleep 1
LOCKED=$(q "select count(*) from pg_locks l join pg_class c on c.oid = l.relation where c.relname = 'pricing_catalog_versions' and l.mode = 'RowShareLock' and l.granted and l.pid <> pg_backend_pid()")
BLOCK=$("${P[@]}" -c "select 1 from public.pricing_catalog_versions where is_current for update nowait" 2>&1 | grep -c "could not obtain lock"); wait
[ "$LOCKED" -ge 1 ] && [ "$BLOCK" = 1 ] && [ "$(q "select count(*) from public.business_plans where business_id = '$BPUB'")" = 1 ] \
  && ok "an open save holds the current price list row: changing it (a publish) waits until the save commits" || bad "price list not held by the save (row share locks $LOCKED, blocked $BLOCK)"

# CodeAnt on #227: the below-minimum reason is 5 to 500 characters; a longer one is refused, never cut short
BLR=$(mk 'Test Step Long Reason')
[ "$(as 3 "select public.zella_admin_plan_save('$BLR', '$SMALL', '{\"custom_below_minimum\": \"$(printf 'z%.0s' $(seq 1 501))\"}', 'key-long-0001')")" = INVALID_PLAN ] \
  && [ "$(q "select count(*) from public.custom_plan_requests where business_id = '$BLR'")" = 0 ] && ok "a below-minimum reason over 500 characters is refused (INVALID_PLAN), nothing saved" || bad "501 character reason accepted"
R500=$(as 3 "select public.zella_admin_plan_save('$BLR', '$SMALL', '{\"custom_below_minimum\": \"$(printf 'z%.0s' $(seq 1 500))\"}', 'key-long-0002') ->> 'request_id'")
[ "$(q "select length(a ->> 'reason') from public.custom_plan_requests c, jsonb_array_elements(c.acknowledged_warnings) a where c.id = '$R500' and a ->> 'code' = 'custom_below_minimum'")" = 500 ] \
  && ok "a reason of exactly 500 characters is kept whole" || bad "500 character reason: $R500"

# the rollback with no archive table: it refuses while this file's helpers are installed (it would drop helpers the
# installed functions still call) and changes nothing
q "alter table public.zella_function_archive rename to zella_function_archive_moved" > /dev/null
if ! zown_now; then
[[ "$(err "$DB" "$RB")" == ROLLBACK_DRIFT* ]] && [ "$(q "select to_regprocedure('public.zella_business_actuals(uuid)') is not null and to_regprocedure('public.zella_can_see_costs()') is not null")" = t ] \
  && ok "rollback refuses with no archive table while this file's helpers are installed (ROLLBACK_DRIFT), nothing dropped" || bad "rollback without archive: $(err "$DB" "$RB")"
q "alter table public.zella_function_archive_moved rename to zella_function_archive" > /dev/null

# the rollback puts back the column default as it was: none at all, or an expression, exactly
DEF0=$(q "select column_default from information_schema.columns where table_schema = 'public' and table_name = 'billing_discount_policy' and column_name = 'approval_above_bp'")
coldef() { q "select coalesce(column_default, '<none>') from information_schema.columns where table_schema = 'public' and table_name = 'billing_discount_policy' and column_name = 'approval_above_bp'"; }
"${P[@]}" -f "$RB" > /dev/null 2>&1 || bad "rollback before the default checks: $(err "$DB" "$RB")"
q "alter table public.billing_discount_policy alter column approval_above_bp drop default" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && "${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(coldef)" = "<none>" ] && ok "a column with no default gets none back after the rollback" || bad "no default restored as: $(coldef)"
q "alter table public.billing_discount_policy alter column approval_above_bp set default (500 + 500)" > /dev/null
EXPR=$(coldef)
"${P[@]}" -f "$F" > /dev/null 2>&1 && "${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(coldef)" = "$EXPR" ] && ok "an expression default comes back exactly ($EXPR)" || bad "expression default restored as: $(coldef)"
q "alter table public.billing_discount_policy alter column approval_above_bp set default $DEF0" > /dev/null
"${P[@]}" -f "$F" > /dev/null 2>&1 && "${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(coldef)" = "$DEF0" ] && ok "a plain default comes back as before ($DEF0)" || bad "plain default restored as: $(coldef)"
fi

echo "$passes passed, $fails failed"
"${PP[@]}" -d postgres -c "drop database if exists $DB" > /dev/null
[ $fails = 0 ]
