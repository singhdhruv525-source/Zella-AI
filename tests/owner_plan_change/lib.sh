#!/usr/bin/env bash
# Shared by tests/plan_change_on_effect/run.sh and tests/owner_plan_change/run.sh (sourced). ISOLATED copies only (never
# production). The template is production's current state (tests/lib/build_live.sh, the full sql/MANIFEST) under its
# own name (OPC_TEMPLATE, default zopc_live), rebuilt only when its inputs change; each suite copies it.
#   opc_build <db> [files...]   a fresh copy, then sql/<file>.sql for each file named. With zown_until set (the suite sourced
#                               tests/lib/own_state.sh) the template is the state just before that file, made for this
#                               run only and dropped at its end
#   opc_biz <name> <n>          a business on Nova (from the price list) with an active Stripe subscription linked as
#                               cus_<n>, sub_<n>, price_<n>, si_<n>, prod_<n>; prints "<business> <plan version>"
#   opc_price <tier>            the current price list's monthly price for a tier (never typed in a test)
#   opc_member <business> <role> <id> <email>   an active member with a role
. "$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/stripe_pipeline/lib.sh"
OPC_TEMPLATE=${OPC_TEMPLATE:-zopc_live}
opc_build() {
  local db=$1; shift
  zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$db" || exit 1   # before the clean up below is set: a refused name is never dropped
  OPC_MADE="$db ${db}_drift ${db}_arc ${db}_rb"   # what a run makes, dropped on every exit; a shared template is kept
  trap 'for d in $OPC_MADE; do "${P[@]}" -d postgres -c "drop database if exists \"$d\" with (force)" > /dev/null 2>&1; done' EXIT
  if [ -n "${zown_until:-}" ]; then
    OPC_TEMPLATE=zopc_until_$$; OPC_MADE="$OPC_MADE $OPC_TEMPLATE"
    ZPG_TEMPLATE=zopc_none_$$ "$ZF_REPO/tests/lib/build_live.sh" "$OPC_TEMPLATE" --until "$zown_until" > /dev/null || { echo "FAIL building the state before $zown_until"; exit 1; }
  else ZLIVE_PLANT="" ZPG_TEMPLATE=$OPC_TEMPLATE "$ZF_REPO/tests/lib/build_live.sh" "$OPC_TEMPLATE" > /dev/null || { echo "FAIL building template $OPC_TEMPLATE"; exit 1; }; fi
  "${P[@]}" -d postgres -c "set client_min_messages = warning" -c "drop database if exists $db" -c "create database $db template $OPC_TEMPLATE" > /dev/null || exit 1
  DB=$db
  # a business written as live goes live as a real one does (tests/lib/live_businesses.sql), in the copy only
  if [ "${ZLIVE_BUSINESSES:-0}" = 1 ]; then "${P[@]}" -d "$db" -f "$ZF_REPO/tests/lib/live_businesses.sql" > /dev/null 2>&1 || { echo "FAIL live_businesses"; exit 1; }; fi
  # a planted fault (tests/lib/plant.sh) goes into this run's own copy, never into the shared template
  if [ -n "${ZLIVE_PLANT:-}" ] && [ -z "${zown_until:-}" ]; then "${P[@]}" -d "$db" -f "$ZLIVE_PLANT" > /dev/null || { echo "FAIL the planted fault did not apply"; exit 1; }; fi
  local f; for f in "$@"; do
    "${P[@]}" -d "$db" -f "$ZF_REPO/sql/$f.sql" > /dev/null 2>&1 || { echo "FAIL building $db: $f"; "${P[@]}" -d "$db" -f "$ZF_REPO/sql/$f.sql" 2>&1 | grep -m3 ERROR; exit 1; }
  done
}
opc_price() { q "select p.monthly_price_cents from public.pricing_plans p join public.pricing_catalog_versions v on v.version = p.catalog_version and v.is_current where p.tier = '$1'"; }
opc_biz() {
  local b v n=$2
  b=$(zf_business "$1")
  v=$(q "with r as (select public.zella_plan_evaluate_internal(jsonb_build_object('tier', 'nova', 'billing_interval', 'monthly', 'languages', '[\"en\"]'::jsonb,
            'contact_limits', '{}'::jsonb, 'catalog_version', (select version from public.pricing_catalog_versions where is_current))) -> 'values' x)
         insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, setup_fee_cents, minutes, texts, emails, team_seats,
           phone_numbers, locations, languages, trial_enabled, overage_cents_per_minute, contact_limits, effective_from, idempotency_key, values_hash, catalog_version)
         select '$b', 1, x ->> 'tier', 'monthly', (x ->> 'price_cents')::bigint, (x ->> 'setup_fee_cents')::bigint, (x ->> 'minutes')::int, (x ->> 'texts')::int,
           (x ->> 'emails')::int, (x ->> 'team_seats')::int, (x ->> 'phone_numbers')::int, (x ->> 'locations')::int, array['en'], false,
           (x ->> 'overage_cents_per_minute')::int, '{}', now() - interval '40 days', 'opc-plan-' || substr(md5(random()::text), 1, 8), md5(x::text), x ->> 'catalog_version'
           from r returning id")
  zf_active "$b" "$v" "$(opc_price nova)" "$n"
  q "update public.subscriptions set metadata = metadata || jsonb_build_object('stripe_item', 'si_$n', 'stripe_price', 'price_$n', 'collection_method', 'charge_automatically') where business_id = '$b';
     select public.zella_stripe_link_add('prod_$n', 'product', '$b', false)" > /dev/null
  echo "$b $v"
}
opc_member() {
  zf_person "$3" "$4"
  q "insert into public.business_members (business_id, user_id, role, status) values ('$1', '$3', '$2', 'active')" > /dev/null
}
# a paid subscription_update invoice: opc_inv <invoice id> <total> <subscription n> <price>...
opc_inv() {
  local id=$1 total=$2 n=$3; shift 3
  local lines="" p; for p in "$@"; do lines="$lines${lines:+,}{\"amount\":$(( total / $# )),\"pricing\":{\"price_details\":{\"price\":\"$p\"}}}"; done
  echo "{\"id\":\"$id\",\"object\":\"invoice\",\"status\":\"paid\",\"currency\":\"usd\",\"amount_paid\":$total,\"amount_due\":$total,\"total\":$total,\"customer\":\"cus_$n\",\"billing_reason\":\"subscription_update\",\"livemode\":false,\"parent\":{\"subscription_details\":{\"subscription\":\"sub_$n\"}},\"lines\":{\"data\":[$lines],\"has_more\":false}}"
}
# Stripe's answer to a schedule made from a subscription, in the shape the Stripe sandbox gave on 22 Dec 2026: its one phase holds what
# the subscription bills now. Since sql/zella_stripe_schedule_phases.sql the next step is built from these phases, and an answer without
# them is refused: the schedule is released and the change fails. opc_sched <price id of the plan in force>
opc_sched() {
  jq -cn --arg p "$1" '{object: "subscription_schedule", status: "active", phases: [{add_invoice_items: [], application_fee_percent: null,
    automatic_tax: {disabled_reason: null, enabled: false, liability: null}, billing_cycle_anchor: null, billing_thresholds: null, collection_method: null, currency: "usd",
    default_payment_method: null, default_tax_rates: [], description: null, discounts: [], start_date: 1797945489, end_date: 1800623889, invoice_settings: null,
    items: [{billing_thresholds: null, discounts: [], metadata: {}, plan: $p, price: $p, quantity: 1, tax_rates: []}],
    metadata: {}, on_behalf_of: null, proration_behavior: "create_prorations", transfer_data: null, trial_end: null}]}'; }
