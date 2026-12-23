#!/bin/bash
# The Plans and offers page's reads (sql/zella_plans_offers_reads.sql): every business's discount and price against the
# price list, the offers page's payments switch, capabilities, owner flag, problems and honest charge counts, and the
# plans page's fee after the discount. Roles, two step sign in, cross-business, filters, totals, pages, large counts.
# Isolated server only (tests/lib/build_live.sh); never production (QA-1). Fake data only (SEC-4); nothing calls Stripe.
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZT_DB:-zpobe_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "${ZPG_HOST:-/var/lib/postgresql/zella-sec}" "${ZPG_PORT:-55433}" "$DB" || exit 1   # its own database: never another server's, never the shared template
. "$REPO/tests/lib/own_state.sh" zella_plans_offers_reads   # applied (sql/MANIFEST): the state before it, then production now
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" $DB ${zown_until:+--until "$zown_until"} || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1"; }
CV=$(q "select version from public.pricing_catalog_versions where is_current" | tail -1)   # the current price list: v11 when the file was applied, production's own today
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_plans_offers_reads.sql"; RB="$REPO/sql/rollback/zella_plans_offers_reads_rollback.sql"
snap() { q "select md5(string_agg(x, '|' order by x)) from (
    select p.oid::regprocedure::text || md5(pg_get_functiondef(p.oid)) || coalesce(array_to_string(p.proacl, ','), '') as x
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public'
    union all select 'archive:' || migration || signature from public.zella_function_archive) s" || echo "snapshot-failed-$RANDOM$RANDOM"; }
digest() { [[ "$1" =~ ^[0-9a-f]{32}$ ]]; }
BEFORE=$(snap)
if ! zown_now; then
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
fi
AFTER=$(snap)
if ! zown_now; then
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(snap)" = "$AFTER" ] && ok "applies again with no change (DB-2)" || bad "second apply"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(snap)" = "$BEFORE" ] && ok "rollback restores both page reads exactly and drops the new reads (DB-4)" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(snap)" = "$BEFORE" ] && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(snap)" = "$AFTER" ] && ok "applies again after the rollback, to the same state" || bad "re-apply"
digest "$BEFORE" && digest "$AFTER" && [ "$BEFORE" != "$AFTER" ] && ok "the schema snapshots are real digests" || bad "snapshot failed: $BEFORE / $AFTER"
# each of the four reads this file makes, changed after it was applied: a re-run refuses rather than overwrite it, and the
# rollback refuses rather than drop it
for fn in 'zella_business_pricing_summary(uuid)' 'zella_plan_catalog_differences(public.business_plans)' 'zella_business_pricing_flags(text)' 'zella_admin_business_pricing_page(jsonb)'; do
  q "do \$\$ begin execute replace(pg_get_functiondef('public.$fn'::regprocedure), E'AS \$function\$\\n', E'AS \$function\$\\n-- changed after the migration\\n'); end \$\$" > /dev/null 2>&1 || bad "drift setup $fn"
  DR_APPLY=$("${P[@]}" -f "$F" 2>&1 | grep -c VERSION_MISMATCH); DR_RB=$("${P[@]}" -f "$RB" 2>&1 | grep -c ROLLBACK_DRIFT)
  [ "$DR_APPLY" = 1 ] && [ "$DR_RB" = 1 ] && [ "$(q "select position('changed after the migration' in pg_get_functiondef('public.$fn'::regprocedure)) > 0")" = t ] \
    && ok "a changed $fn: the re-run and the rollback both refuse, and it is kept" || bad "drift $fn: apply=$DR_APPLY rollback=$DR_RB"
  q "do \$\$ begin execute replace(pg_get_functiondef('public.$fn'::regprocedure), E'-- changed after the migration\\n', ''); end \$\$" > /dev/null 2>&1
done
fi
[ "$(snap)" = "$AFTER" ] && ok "(the drifted reads put back)" || bad "drift restore"

U=c9300000-0000-0000-0000-00000000000
q "insert into auth.users (id, email, invited_at) values ('${U}1','owner@reads.test',now()), ('${U}3','billing@reads.test',now()), ('${U}4','bizowner@reads.test',now()),
   ('${U}5','reader@reads.test',now()), ('${U}6','support@reads.test',now())" > /dev/null
q "insert into public.platform_admins (user_id, role) values ('${U}1','zella_owner'), ('${U}3','billing_admin'), ('${U}5','read_only_admin'), ('${U}6','support_admin')" > /dev/null
q "delete from public.platform_role_permissions where role in ('billing_admin','read_only_admin','support_admin');
   insert into public.platform_role_permissions (role, permission) values ('billing_admin','billing.view'), ('billing_admin','billing.manage'),
     ('read_only_admin','billing.view'), ('support_admin','businesses.view')" > /dev/null
as() { "${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '${U}$1', 'role', 'authenticated', 'aal', '${AAL:-aal2}')::text, true);
  set local role authenticated; $2; commit;" 2>&1 | grep -v '^{"sub"' | sed -E 's/^ERROR: +([A-Za-z_]+).*/\1/' | grep -v '^\(DETAIL\|HINT\|CONTEXT\|LINE\|PL/\)' | grep . | head -1; }
mk() { q "insert into public.businesses (name, onboarding_status) values ('$1', 'active') returning id" | head -1; }
BA=$(mk 'Test Read A core'); BB=$(mk 'Test Read B hand priced'); BC=$(mk 'Test Read C no plan'); BD=$(mk 'Test Read D discounted')
BE=$(mk 'Test Read E waiting'); BF=$(mk 'Test Read F offer'); BG=$(mk 'Test Read G old base'); BX=$(mk 'Other Co')
q "insert into public.business_members (business_id, user_id, role, status) values ('$BF','${U}4','owner','active')" > /dev/null
save() { as 3 "select public.zella_admin_plan_save('$1', '{\"tier\": \"$2\", \"billing_interval\": \"monthly\", \"languages\": [\"en\"], \"trial_enabled\": false}', '{}', 'read-key-$1') ->> 'result'" > /dev/null; }
for b in "$BA" "$BD" "$BE" "$BF"; do save "$b" core; done
q "insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, setup_fee_cents, minutes, texts, emails, team_seats, phone_numbers, locations,
   languages, idempotency_key, values_hash, created_by) values ('$BB', 1, 'nova', 'monthly', 45000, 34900, 600, 800, 2500, 5, 1, 1, array['en'], 'read-b-key', 'h', '${U}1'),
   ('$BG', 1, 'base', 'monthly', 9900, 500, 300, 200, 200, 3, 2, 1, array['en'], 'read-g-key', 'h', '${U}1')" > /dev/null
as 3 "select public.zella_admin_plan_discount_set('$BD', 1000, 'read-disc-d')" > /dev/null
as 3 "select public.zella_admin_plan_discount_set('$BE', 1500, 'read-disc-e')" > /dev/null
OF=$(q "insert into public.offers (name, status, discount_kind, percent_off_bp, starts_at, ends_at, channels, max_per_business, code)
        values ('Fake five off', 'active', 'percent', 500, now() - interval '1 day', now() + interval '30 days', array['dashboard','sales'], 1, null) returning id" | head -1)
OD=$(q "insert into public.offers (name, status, discount_kind, percent_off_bp, channels) values ('Fake draft', 'draft', 'percent', 500, array['dashboard']) returning id" | head -1)
as 4 "select public.zella_offer_claim('$BF', '$OF', null, 'read-claim-f1')" > /dev/null

# today every discount waits for the owner's or partner's answer (approval_above_bp 0, sql/zella_plan_step_guard.sql):
# approve <business> answers the ones waiting, as the owner
approve() { local id; for id in $(q "select id from public.discount_approvals where business_id = '$1' and status = 'pending'"); do
  [ "$(as 1 "select public.zella_admin_discount_decide('$id', 'approve', 'Fake approval') ->> 'status'")" = approved ] || bad "approving $id"; done; }
waiting() { q "select count(*) from public.discount_approvals where business_id = '$1' and status = 'pending'"; }
if zown_now; then
  [ "$(waiting "$BD")/$(waiting "$BE")/$(waiting "$BF")" = 1/1/1 ] && ok "today both setup discounts and the offer claim wait for approval first" || bad "not waiting: $(waiting "$BD")/$(waiting "$BE")/$(waiting "$BF")"
  approve "$BD"; approve "$BF"
fi
page() { as "$1" "select public.zella_admin_business_pricing_page('$2'::jsonb) $3"; }
S='"search": "test read"'
[ "$(page 5 "{$S}" "-> 'totals' = '{\"no_plan\": 1, \"offers\": 1, \"differs\": 2, \"discounted\": 2, \"with_plan\": 6, \"businesses\": 7, \"setup_discounts\": 1, \"pending_approval\": 1}'::jsonb")" = t ] \
  && ok "totals for the search: 7 businesses, 2 discounted, 1 waiting, 2 differ from the price list, 1 without a plan" || bad "totals: $(page 5 "{$S}" "#>> '{totals}'")"
[ "$(page 5 "{$S, \"show\": \"discounted\"}" "->> 'total'")" = 2 ] && [ "$(page 5 "{$S, \"show\": \"pending_approval\"}" "#>> '{rows,0,business_name}'")" = "Test Read E waiting" ] \
  && ok "filters: discounted, waiting for approval" || bad "filters"
[ "$(page 5 "{$S, \"show\": \"differs\"}" "-> 'rows' -> 0 -> 'differences'")" = '["no_catalog_version", "price", "overage"]' ] \
  && [ "$(page 5 "{$S, \"show\": \"differs\"}" "-> 'rows' -> 1 -> 'differences'")" = '["retired_tier"]' ] && ok "differs: a hand-typed Nova price and an old base plan, with reasons" || bad "differs rows"
ROWD=$(page 5 "{\"search\": \"test read d\"}" "-> 'rows' -> 0")
echo "$ROWD" | jq -e '.tier == "core" and .catalog_version == "'"$CV"'" and .list_price.amount_minor == 23900 and .saved_price.amount_minor == 23900
  and .setup_discount.percent_bp == 1000 and .setup_discount.entered_by.email == "billing@reads.test"
  and .discount_minor == 2390 and .amount_minor == 21510 and .applied == "setup" and .differs_from_price_list == false and .charged_by_stripe == false' > /dev/null 2>&1 && ok "a row: tier, catalog version, list price, discount, entered by, fee after the discount (21510), not charged" || bad "row D: $ROWD"
[ "$(page 5 "{\"search\": \"test read e\"}" "#>> '{rows,0,pending_setup_discount,percent_bp}'")" = 1500 ] && [ "$(page 5 "{\"search\": \"test read e\"}" "#>> '{rows,0,amount_minor}'")" = 23900 ] \
  && ok "a waiting 15% is shown as waiting, and the fee stays the list price" || bad "row E"
[ "$(page 5 "{\"search\": \"test read f\"}" "#>> '{rows,0,offer,applied}'")" = true ] && [ "$(page 5 "{\"search\": \"test read f\"}" "#>> '{rows,0,offer,claimed_by,email}'")" = bizowner@reads.test ] \
  && [ "$(page 5 "{\"search\": \"test read f\"}" "#>> '{rows,0,amount_minor}'")" = 22705 ] && ok "an offer row: applied, who claimed it, 23900 -> 22705" || bad "row F"
[ "$(page 5 "{$S, \"size\": 25, \"page\": 9}" "->> 'page'")" = 0 ] && ok "a page past the end answers the last page" || bad "paging"
[ "$(page 5 '{"show": "everything"}' "")" = INVALID_INPUT ] && [ "$(page 5 "{\"search\": \"$(printf 'x%.0s' {1..81})\"}" "")" = INVALID_INPUT ] && ok "unknown filter and too long a search are refused" || bad "input"
[ "$(page 6 "{}" "")" = NOT_ALLOWED ] && ok "wrong role: an admin without billing.view can't read it" || bad "support"
[ "$(page 4 "{}" "")" = NOT_ALLOWED ] && ok "cross-business: a business's own owner can't read every business's discount" || bad "member"
[ "$(AAL=aal1 page 5 "{}" "")" = MFA_REQUIRED ] && ok "a two step sign in is needed" || bad "mfa"
[ "$(page 5 "{}" "->> 'payments'")" = off ] && ok "the page says payments are off" || bad "payments"
[ "$(as 4 "select public.zella_business_pricing_summary('$BF')")" = permission ] && ok "the summary is server only" || bad "summary grant"

# a price list minute rate that isn't whole cents is saved as no rate (the evaluator's rule), so that plan doesn't differ
OVD=$("${P[@]}" -c "begin; alter table public.pricing_overage disable trigger zella_pricing_immutable;
  update public.pricing_overage set unit_price_millicents = 40500 where catalog_version = '$CV' and plan_code = 'plan_core' and resource = 'minutes';
  select array_to_string(public.zella_plan_catalog_differences(jsonb_populate_record(b, '{\"overage_cents_per_minute\": null}')), ',') || '|'
    from public.business_plans b where b.business_id = '$BA' order by b.version desc limit 1; rollback;" 2>&1 | grep '|')
[ "$OVD" = "|" ] && ok "a 40.5 cent minute rate: a Core plan saved with no rate doesn't differ on overage" || bad "overage whole cents: '$OVD'"
# the current price list has no minute rate: a Core plan saved at 40 cents differs on overage; one saved with none doesn't
OVM=$("${P[@]}" -c "begin; alter table public.pricing_overage disable trigger zella_pricing_immutable;
  delete from public.pricing_overage where catalog_version = '$CV' and plan_code = 'plan_core' and resource = 'minutes';
  select array_to_string(public.zella_plan_catalog_differences(b), ',') || '|'
         || array_to_string(public.zella_plan_catalog_differences(jsonb_populate_record(b, '{\"overage_cents_per_minute\": null}')), ',')
    from public.business_plans b where b.business_id = '$BA' order by b.version desc limit 1; rollback;" 2>&1 | grep '|')
[ "$OVM" = "overage|" ] && ok "no minute rate in the price list: a plan saved at 40 cents differs on overage, one saved with none doesn't" || bad "overage removed: '$OVM'"
# ---- offers page
op() { as "$1" "select public.zella_admin_offers_page('${2:-{\}}'::jsonb) $3"; }
[ "$(op 5 "" "->> 'payments'")" = off ] && [ "$(op 5 "" "-> 'capabilities' ? 'billing'")" = t ] && ok "offers_page: payments switch and capabilities (as zella_offers_list gave)" || bad "offers top"
[ "$(op 3 "" "->> 'is_owner'")" = false ] && [ "$(op 1 "" "->> 'is_owner'")" = true ] && ok "offers_page: is_owner is the caller's" || bad "is_owner"
[ "$(op 5 "" "#>> '{claims}'")" = '{"total": 1, "pending": 1, "applied_to_charge": 0, "waiting_for_approval": 0}' ] && ok "claim totals: 1 pending, 0 applied to a charge" || bad "claims: $(op 5 "" "#>> '{claims}'")"
[ "$(op 5 '{"status": "active"}' "#>> '{rows,0,charges}'")" = '{"applied": 0, "not_applied": 1, "confirmed_unverified": 0, "waiting_for_approval": 0}' ] \
  && ok "per offer: the claim is recorded, not applied to a charge" || bad "charges: $(op 5 '{"status": "active"}' "#>> '{rows,0,charges}'")"
PR=$(op 5 '{"status": "draft"}' "#> '{rows,0,problems}'")
echo "$PR" | jq -e 'type == "array" and length > 0' > /dev/null 2>&1 && ok "a draft offer lists its problems (a nonempty array)" || bad "problems: $PR"
q "insert into public.offer_redemptions (offer_id, business_id, status, source, idempotency_key, terms)
   select '$OF', '$BX', 'pending', 'admin', 'read-bulk-' || g, '{}' from generate_series(1, 1500) g" > /dev/null
[ "$(op 5 "" "#>> '{claims,pending}'")" = 1501 ] && [ "$(op 5 "" "#> '{claims,pending}'" | grep -c '^1501$')" = 1 ] && ok "thousands of claims count exactly, as whole numbers" || bad "bulk claims"
q "insert into public.platform_settings (key, value) values ('payments_live', 'true') on conflict (key) do update set value = 'true'" > /dev/null
[ "$(op 5 "" "->> 'payments'")" = on ] && ok "when payments are switched on the page says so" || bad "payments on"
q "update public.platform_settings set value = 'false' where key = 'payments_live'" > /dev/null

# ---- plans page
[ "$(as 5 "select public.zella_admin_plans_page('{\"search\": \"test read d\"}') #>> '{rows,0,pricing,amount_minor}'")" = 21510 ] \
  && [ "$(as 5 "select public.zella_admin_plans_page('{}') ->> 'payments'")" = off ] && ok "plans_page: each business's fee after the discount, and the payments switch" || bad "plans page"
[ "$(as 5 "select public.zella_admin_plans_page('{\"view\": \"shared\"}') ? 'payments'")" = f ] && ok "the shared view is unchanged" || bad "shared view"

# ---- a quick scale check: 600 more businesses with plans (SCL-1)
q "insert into public.businesses (name, onboarding_status) select 'Scale Co ' || g, 'active' from generate_series(1, 600) g" > /dev/null
q "insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, setup_fee_cents, minutes, texts, emails, team_seats, phone_numbers, locations,
   languages, idempotency_key, values_hash, catalog_version) select id, 1, 'core', 'monthly', 23900, 19900, 200, 400, 1000, 2, 1, 1, array['en'], 'scale-' || id, 'h', 'v11'
   from public.businesses where name like 'Scale Co %'" > /dev/null
t0=$(date +%s%N); SC=$("${P[@]}" -c "begin; select set_config('request.jwt.claims', json_build_object('sub', '${U}5', 'role', 'authenticated', 'aal', 'aal2')::text, true);
  set local role authenticated; select (r ->> 'total') || ':' || jsonb_array_length(r -> 'rows') from (select public.zella_admin_business_pricing_page('{\"size\": 100}') r) x; commit;" 2>&1 | grep -v '^{"sub"' | grep .)
ms=$(( ($(date +%s%N) - t0) / 1000000 ))
EXPT=$(q "select count(*) from public.businesses")
[ "$SC" = "$EXPT:100" ] && [ "$EXPT" -ge 608 ] || bad "scale page: $SC (expected $EXPT:100)"
[ "$SC" = "$EXPT:100" ] && [ "$ms" -lt 1000 ] && ok "608 businesses: one page of 100 with exact totals in ${ms} ms (budget 1000)" || bad "slow: ${ms} ms"

echo "$passes passed, $fails failed"
[ "$fails" = 0 ]
