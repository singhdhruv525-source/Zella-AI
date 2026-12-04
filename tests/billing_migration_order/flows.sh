#!/usr/bin/env bash
# Sourced by tests/billing_migration_order/run.sh: the owner's payment flows driven end to end through the database's
# own entry points, with made up Stripe answers (no Stripe call, fake businesses only, SEC-4). Needs the helpers of
# tests/stripe_pipeline/lib.sh (q, as_user, zf_business, zf_plan, owner_of, zf_at_payment, zf_sent, zf_apply) and $DB.
#   bmo_signup <tag> <pack code>   the onboarding Pay step with one add on pack: start under the owner's agreement, the
#                                  Stripe commands, checkout.session.completed and the first invoice.paid; prints the
#                                  business id
#   bmo_signup_summary <business>  what the sign-up granted, without ids or times: subscription, checkout, every balance
#                                  (its end against the period's end), the packs, the payment and the ledger
#   bmo_pack_buy <business> <tag> <pack code>
#                                  the owner buys a pack with the saved card (agreement, command, Stripe's
#                                  payment_intent.succeeded); prints the purchase id
bmo_settings() {
  q "insert into public.platform_settings (key, value) values ('payments_live', 'true'), ('app_base_url', '\"https://app.example.test\"')
       on conflict (key) do update set value = excluded.value" > /dev/null
}
bmo_hex() { printf '%s' "$1" | sha256sum | cut -d' ' -f1; }
bmo_price() { q "select price_cents from public.billing_pack_catalog where code = '$1'"; }
# drives the business's waiting Stripe commands of a checkout with made up answers, in order
bmo_open_session() {
  local b=$1 t=$2 n=0 k id
  while :; do
    k=$(q "select kind || ':' || coalesce(body #>> '{metadata,pack_code}', body #>> '{metadata,kind}', '') from public.billing_outbox where business_id = '$b' and status = 'pending' order by created_at limit 1")
    [ -n "$k" ] || break
    n=$((n + 1)); [ $n -gt 9 ] && break
    case "$k" in
      customer:*) id="cus_$t" ;; product:*) id="prod_$t" ;; price:plan_price) id="price_$t" ;; price:setup_fee_price) id="price_${t}s" ;;
      addon_price:*) id="price_${t}_${k#addon_price:}" ;;
      checkout_session:*) zf_sent "$b" "cs_$t" "{\"amount_total\": $(q "select first_amount_minor from public.billing_checkouts where business_id = '$b' order by created_at desc limit 1"), \"expires_at\": $(($(date +%s) + 3600)), \"url\": null}" > /dev/null; continue ;;
      *) break ;;
    esac
    zf_sent "$b" "$id" > /dev/null
  done
}
bmo_signup() {
  local t=$1 code=$2 b u price addon total sha cid meta now later
  bmo_settings
  b=$(zf_business "Order $t"); u=$(owner_of "$b"); zf_plan "$b" 24900 0 > /dev/null; zf_at_payment "$b"
  q "update public.businesses set timezone = 'America/Los_Angeles' where id = '$b'" > /dev/null   # the business's own clock for its emails
  price=24900; addon=$(bmo_price "$code"); total=$((price + addon))
  sha=$(bmo_hex "$(q "select public.zella_billing_consent_text('plan', $total, true, $price, $addon)")")
  cid=$(as_user "$u" aal2 "select public.zella_owner_billing_checkout_start('$b', 'bmo-key-$t', '{$code}', true, '$sha') ->> 'checkout_id'")
  q "set role service_role; select public.zella_billing_checkout_continue('$cid', false)" > /dev/null
  bmo_open_session "$b" "$t"
  meta=$(q "select coalesce(body -> 'metadata', '{}')::text from public.billing_outbox where business_id = '$b' and kind = 'checkout_session'")
  zf_apply "evt_cs_$t" checkout.session.completed "{\"id\": \"cs_$t\", \"object\": \"checkout.session\", \"livemode\": false, \"customer\": \"cus_$t\", \"status\": \"complete\", \"mode\": \"subscription\", \"subscription\": \"sub_$t\", \"metadata\": $meta}" > /dev/null
  now=$(date +%s); later=$((now + 2592000))
  zf_apply "evt_in_$t" invoice.paid "{\"id\": \"in_$t\", \"object\": \"invoice\", \"status\": \"paid\", \"currency\": \"usd\", \"amount_paid\": $total, \"amount_due\": $total, \"total\": $total,
    \"customer\": \"cus_$t\", \"billing_reason\": \"subscription_create\", \"livemode\": false, \"created\": $now, \"parent\": {\"subscription_details\": {\"subscription\": \"sub_$t\"}},
    \"payments\": {\"data\": [{\"status\": \"paid\", \"payment\": {\"payment_intent\": \"pi_in_$t\"}}]},
    \"lines\": {\"has_more\": false, \"data\": [{\"amount\": $price, \"quantity\": 1, \"pricing\": {\"price_details\": {\"price\": \"price_$t\"}}, \"period\": {\"start\": $now, \"end\": $later}},
                                             {\"amount\": $addon, \"quantity\": 1, \"pricing\": {\"price_details\": {\"price\": \"price_${t}_$code\"}}, \"period\": {\"start\": $now, \"end\": $now}}]}}" > /dev/null
  echo "$b"
}
bmo_signup_summary() {
  q "select concat_ws(' | ',
       (select status from public.subscriptions where business_id = '$1'),
       (select string_agg(status, ',') from public.billing_checkouts where business_id = '$1'),
       (select string_agg(k.resource || ':' || k.kind || ':' || k.granted::int || ':' || k.used::int || ':' || case when k.expires_at = per.period_end then 'period_end' else 'other' end, ',' order by k.resource, k.kind, k.granted)
          from public.allowance_buckets k join public.billing_periods per on per.id = k.period_id where k.business_id = '$1'),
       (select string_agg(source || ':' || status || ':' || resource || ':' || quantity || ':' || price_cents, ',' order by resource) from public.pack_purchases where business_id = '$1'),
       (select count(*) || ':' || coalesce(sum(amount_minor), 0) from public.payments where business_id = '$1'),
       (select count(*) || ':' || coalesce(sum(amount_minor), 0) from public.money_ledger where business_id = '$1'))"
}
bmo_pack_buy() {
  local b=$1 t=$2 code=$3 u price sha pid
  u=$(owner_of "$b"); price=$(bmo_price "$code")
  q "update public.subscriptions set metadata = coalesce(metadata, '{}') || '{\"default_payment_method\": \"pm_$t\"}' where business_id = '$b'" > /dev/null
  sha=$(bmo_hex "$(q "select public.zella_billing_consent_text('pack', $price, null, null, 0)")")
  pid=$(as_user "$u" aal2 "select public.zella_owner_pack_buy('$b', '$code', 'bmo-pack-$t', '$sha', null) ->> 'purchase_id'")
  zf_sent "$b" "pi_$t" "{\"amount\": $price, \"status\": \"succeeded\"}" > /dev/null
  zf_apply "evt_pi_$t" payment_intent.succeeded "{\"id\": \"pi_$t\", \"object\": \"payment_intent\", \"status\": \"succeeded\", \"amount\": $price, \"currency\": \"usd\",
    \"customer\": \"$(q "select public.zella_stripe_customer('$b')")\", \"livemode\": false, \"metadata\": {\"purchase_id\": \"$pid\"}}" > /dev/null
  echo "$pid"
}
