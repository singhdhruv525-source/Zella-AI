# Shared by tests/stripe_schedule_phases/run.sh and tests/stripe_cancel_with_schedule/run.sh (sourced after
# tests/owner_plan_change/lib.sh and the build): businesses with add-ons and extras, Stripe's answers in the shape the
# sandbox gave on 22 Dec 2026, and the worker's own results (accepted, refused, no answer).
eq() { [ "$1" = "$2" ] && ok "$3" || bad "$3
     got  $1
     want $2"; }
CORE=$(opc_price core); NOVA=$(opc_price nova); APEX=$(opc_price apex)

# ---- fixtures --------------------------------------------------------------------------------------------------
# <business> <n>: two active extra numbers at $15 (one Price) and one sign-up add-on at $20 (a paid sign-up checkout)
extras() {
  q "insert into public.locations (business_id, name, status) select '$1', 'Main $2', 'active' where not exists (select 1 from public.locations where business_id = '$1');
     select public.zella_stripe_link_add('price_X$2', 'price', '$1', false, 'extra_phone_number_price', null, 1500);
     insert into public.billing_extra_lines (business_id, kind, location_id, subscription_id, catalog_version, price_cents, status, reason, requested_by, requested_as, stripe_price, stripe_item, activated_at)
       select '$1', 'extra_phone_number', (select id from public.locations where business_id = '$1' limit 1), s.id, (select version from public.pricing_catalog_versions where is_current), 1500, 'active',
              'Test fixture line', '$(owner_of "$1")', 'business_owner', 'price_X$2', 'si_X$2', now() from public.subscriptions s, generate_series(1, 2) where s.business_id = '$1'" > /dev/null || bad "fixture extras $2"
}
addon() { # <business> <n> <plan version>
  q "with c as (insert into public.billing_checkouts (business_id, business_plan_id, mode, status, first_amount_minor, setup_fee_minor, idempotency_key)
                values ('$1', '$3', 'pay', 'paid', 1000, 0, 'ssp-checkout-$2') returning id),
          a as (insert into public.billing_checkout_plan_addons (checkout_id, business_id, addon_code, catalog_version, quantity, unit_minor, billing_interval)
                select id, '$1', '${ADDON}', (select version from public.pricing_catalog_versions where is_current), 1, 2000, 'monthly' from c returning id)
     select public.zella_stripe_link_add('price_A$2', 'price', '$1', false, 'plan_addon_price', id, 2000) from a" > /dev/null || bad "fixture add-on $2"
}
ADDON=$(q "select ad.addon_code from public.pricing_addons ad join public.pricing_addon_plans ap on ap.catalog_version = ad.catalog_version and ap.addon_code = ad.addon_code and ap.plan_code = 'plan_nova'
            join public.pricing_catalog_versions v on v.version = ad.catalog_version and v.is_current where ad.billing = 'monthly' and ap.availability = 'price' order by 1 limit 1")
item() { echo "{\"billing_thresholds\":null,\"discounts\":${3:-[]},\"metadata\":{},\"plan\":\"$1\",\"price\":\"$1\",\"quantity\":$2,\"tax_rates\":[]}"; }
S0=1797945489; S1=1800623889
# Stripe's answer to a created schedule: sched <items json, comma separated> [more phase settings, json object]
sched() {
  jq -cn --argjson items "[$1]" --argjson more "${2:-{\}}" "{phases: [({add_invoice_items: [], application_fee_percent: null, automatic_tax: {disabled_reason: null, enabled: false, liability: null},
    billing_cycle_anchor: null, billing_thresholds: null, collection_method: null, currency: \"usd\", default_payment_method: null, default_tax_rates: [], description: null, discounts: [],
    end_date: $S1, invoice_settings: null, items: \$items, metadata: {}, on_behalf_of: null, proration_behavior: \"create_prorations\", start_date: $S0, transfer_data: null, trial_end: null} + \$more)]}"; }
next_id() { q "select id from public.billing_outbox where business_id = '$1' and status = 'pending' and kind = '$2' order by created_at limit 1"; }
sent() { # <business> <kind> <stripe id> [response json]: Stripe accepted it
  local id; id=$(next_id "$1" "$2"); [ -n "$id" ] || { echo none; return; }
  q "select id from public.zella_billing_outbox_claim(1, '$id')" > /dev/null
  "${P[@]}" -d "$DB" -c "select public.zella_billing_outbox_result('$id', true, '$3', jsonb_build_object('id', '$3', 'livemode', false) || \$j\$${4:-{\}}\$j\$::jsonb, null, false, false, (select attempts from public.billing_outbox where id = '$id'))" 2>&1 | sed -nE 's/^(psql:[^ ]+ )?ERROR: +(.*)/\2/p; /^(sent|held)/p' | head -1
}
refused() { # <business> <kind> [status] [type] [code]: Stripe said no (the worker's own shape)
  local id; id=$(next_id "$1" "$2"); [ -n "$id" ] || { echo none; return; }
  q "select id from public.zella_billing_outbox_claim(1, '$id')" > /dev/null
  q "select public.zella_billing_outbox_result('$id', false, null, '{\"status\":${3:-400},\"type\":\"${4:-invalid_request_error}\",\"code\":\"${5:-parameter_unknown}\"}', '${4:-invalid_request_error}: test', false, ${6:-false}, (select attempts from public.billing_outbox where id = '$id'))"
}
unknown() { # <business> <kind>: no answer from Stripe, the last of the worker's tries
  local id; id=$(next_id "$1" "$2"); [ -n "$id" ] || { echo none; return; }
  q "update public.billing_outbox set attempts = 7 where id = '$id'; select id from public.zella_billing_outbox_claim(1, '$id')" > /dev/null
  q "select public.zella_billing_outbox_result('$id', false, null, '{\"status\":0,\"type\":\"network_error\",\"code\":null}', 'network_error: Stripe timed out', true, false, 8)"
}
begin_change() { q "select public.zella_plan_change_begin('$1', '$2', 'owner', 'Owner chose it in Settings', '$(owner_of "$1")') ->> 'change_id'"; }
begin_change_e() { qe "select public.zella_plan_change_begin('$1', '$2', 'owner', 'Owner chose it in Settings', '$(owner_of "$1")')"; }
ch() { q "select $2 from public.billing_plan_changes where id = '$1'"; }
to_schedule() { sent "$1" change_price "price_$3" "{\"unit_amount\":$2}" > /dev/null; }   # <business> <amount> <n>
body() { q "select body from public.billing_outbox where idempotency_key = '$1'"; }
count() { q "select count(*) from public.billing_outbox where business_id = '$1' and kind = '$2'${3:+ and $3}"; }
alerts() { q "select count(*) || ':' || coalesce(sum(occurrences), 0) || ':' || coalesce(min(severity), '-') from public.platform_alerts where business_id = '$1' and status <> 'resolved' and severity = 'urgent'"; }
note() { q "select title || ' | ' || body from public.staff_notifications where business_id = '$1' and kind = '$2' order by created_at desc limit 1"; }
notes() { q "select count(*) from public.staff_notifications where business_id = '$1' and kind = '$2'"; }


# the renewal checkout
hash() { q "select encode(sha256(convert_to(public.zella_billing_consent_text('plan', $1, false, null, 0), 'UTF8')), 'hex')"; }
rbiz() { # <name> <n>: automatic payment off, one day left, extras and a sign-up add-on
  local b v; read -r b v <<< "$(opc_biz "$1" "$2")"; extras "$b" "$2"; addon "$b" "$2" "$v"
  q "update public.subscriptions set metadata = metadata || '{\"collection_method\":\"send_invoice\"}' where business_id = '$b'" > /dev/null; echo "$b"; }
page() { as_user "$(owner_of "$1")" aal2 "select public.zella_owner_renewal_checkout('$1')"; }
rstart() { as_user "$(owner_of "$1")" aal2 "select public.zella_owner_renewal_checkout_start('$1', '$2', '$3', '[]'::jsonb, '$4', '$(hash "$5")') ->> 'checkout_id'" 2>&1 | tail -1; }
rstart_e() { as_user_e "$(owner_of "$1")" aal2 "select public.zella_owner_renewal_checkout_start('$1', '$2', '$3', '[]'::jsonb, '$4', '$(hash "$5")')"; }
rpay() { # <business> <n> <checkout> <amount>
  sent "$1" renewal_payment "pi_$2" > /dev/null
  zf_apply "evt_pi_$2" payment_intent.succeeded "{\"id\":\"pi_$2\",\"object\":\"payment_intent\",\"livemode\":false,\"status\":\"succeeded\",\"amount\":$4,\"currency\":\"usd\",\"customer\":\"cus_$2\",\"metadata\":{\"renewal_checkout_id\":\"$3\"}}"; }
rc() { q "select $2 from public.renewal_checkouts where id = '$1'"; }
OTHER=5000   # two extra numbers at $15 and the add-on at $20
