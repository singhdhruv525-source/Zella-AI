#!/usr/bin/env bash
# sql/zella_stripe_schedule_phases.sql on an ISOLATED copy of production's schema (never production). Test data only;
# Stripe is never called: each command's answer is recorded as the worker records it, in the shape the Stripe sandbox
# gave on 22 Dec 2026 (API 2026-02-25.clover). What it proves:
#   1. a schedule's phases are built from Stripe's own answer: every item, quantity, discount and tax rate of the current
#      phase stays; the next phase swaps only the plan's Price, found by Price and never by place; nothing prorated
#   2. "iterations" (refused by Stripe) is sent by no function and is in no command
#   3. a phase that can't be read safely is refused: the schedule is released, the change failed, the owner and team told
#   4. Stripe refusing either step (create, phases) does the same; the next try works; an unknown outcome is held
#   5. the invoices after a schedule are granted with their add-on and extra lines
#   6. the renewal checkout charges for everything Stripe will bill, and a refused schedule after payment never says
#      nothing was charged
#   BEFORE=1 runs the same checks without the file (they must fail).
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
. "$REPO/tests/lib/own_state.sh" zella_stripe_schedule_phases   # just before the file, then production now
export OPC_TEMPLATE=${OPC_TEMPLATE:-zssp_live}; . "$HERE/../owner_plan_change/lib.sh"
SDB=${SSP_DB:-zssp_$$}; M=zella_stripe_schedule_phases
opc_build "$SDB"
if [ "${BEFORE:-0}" = 1 ]; then echo "BEFORE: $M is not applied"
elif zown_now; then echo "production now: $M is applied, nothing to apply"
else zf_cycle $M ${M}_rollback 'public.zella_extra_schedule_phases(billing_plan_changes)'
  out=$("${P[@]}" -d "$DB" -c "begin isolation level repeatable read" -f "$ZF_REPO/sql/$M.sql" 2>&1); [[ "$out" == *ISOLATION_REQUIRED* ]] && ok "refuses to run outside read committed" || bad "isolation"
fi
q "update public.platform_settings set value = 'true' where key = 'payments_live'" > /dev/null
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

# ---- 1. a downgrade keeps the add-on and the extras, in any order -----------------------------------------------
read -r b1 v1 <<< "$(opc_biz "Phases One" P1)"; extras "$b1" P1; addon "$b1" P1 "$v1"
c1=$(begin_change "$b1" core); to_schedule "$b1" "$CORE" C1
DISC='[{"coupon":"co_ten","discount":null,"promotion_code":null}]'
R1=$(sched "$(item price_AP1 1 '[{"coupon":"co_half","discount":null,"promotion_code":null}]'),$(item price_P1 1),$(item price_XP1 2)" "{\"discounts\":$DISC,\"default_tax_rates\":[{\"id\":\"txr_1\",\"object\":\"tax_rate\"}],\"metadata\":{\"k\":\"v\"}}")
sent "$b1" schedule sub_sched_1 "$R1" > /dev/null
B1=$(body "downgrade:$c1:phases")
eq "$(jq -c '.phases[0].items' <<< "$B1")" '[{"price":"price_AP1","quantity":1,"discounts":[{"coupon":"co_half"}]},{"price":"price_P1","quantity":1},{"price":"price_XP1","quantity":2}]' \
  "downgrade: the current phase keeps every item Stripe has (add-on, plan, two extras), its own quantity and discount" 2> /dev/null
eq "$(jq -cS '.phases[1].items' <<< "$B1")" '[{"discounts":[{"coupon":"co_half"}],"price":"price_AP1","quantity":1},{"price":"price_C1","quantity":1},{"price":"price_XP1","quantity":2}]' \
  "downgrade: the next phase swaps only the plan's Price (second in the list), the add-on and extras stay"
eq "$(jq -c '[.phases[0].start_date, .phases[0].end_date]' <<< "$B1")" "[$S0,$S1]" "downgrade: the current phase's dates are Stripe's, not ours"
eq "$(jq -c '[.proration_behavior, .phases[0].proration_behavior, .phases[1].proration_behavior, .end_behavior]' <<< "$B1")" '["none","none","none","release"]' "downgrade: nothing prorated, on the update and on both phases"
eq "$(jq -c '[.phases[1].duration, (.phases[1] | has("billing_cycle_anchor")), (.phases | tostring | contains("iterations"))]' <<< "$B1")" '[{"interval":"month","interval_count":1},false,false]' "downgrade: one month by duration, never iterations, the billing day kept"
eq "$(jq -cS '[.phases[] | {discounts, default_tax_rates, metadata}] | unique' <<< "$B1")" '[{"default_tax_rates":["txr_1"],"discounts":[{"coupon":"co_ten"}],"metadata":{"k":"v"}}]' "downgrade: discounts, tax rates and metadata are in both phases (an omitted one is unset by Stripe)"
sent "$b1" schedule sub_sched_1 > /dev/null
eq "$(ch "$c1" status)" scheduled "downgrade: scheduled once Stripe has both phases"
eq "$(begin_change_e "$b1" apex)" DOWNGRADE_SCHEDULED "downgrade: another change waits for it, as before"

# an extra released while it is scheduled: gone from both phases, everything else kept
L1=$(q "select id from public.billing_extra_lines where business_id = '$b1' limit 1")
q "select public.zella_extra_line_end('$L1', 'Not needed')" > /dev/null
BX=$(body "extra_schedule:$L1:$c1")
eq "$(jq -c '[.phases[] | [.items[] | [.price, .quantity]]]' <<< "$BX")" '[[["price_AP1",1],["price_P1",1],["price_XP1",1]],[["price_AP1",1],["price_C1",1],["price_XP1",1]]]' "an extra released while scheduled: both phases have one less, the add-on is still there"
eq "$(jq -cS '[.phases[1].duration.interval, .phases[1].discounts, .proration_behavior]' <<< "$BX")" '["month",[{"coupon":"co_ten"}],"none"]' "an extra released while scheduled: the rest of the phase is unchanged"
sent "$b1" extra_end sub_P1 > /dev/null; sent "$b1" extra_schedule sub_sched_1 > /dev/null

# the period ends: Stripe's invoice for the smaller plan carries the add-on and the extras (subscription_cycle, sandbox)
q "update public.subscriptions set current_period_start = now() - interval '31 days', current_period_end = now() - interval '1 minute' where business_id = '$b1';
   set session_replication_role = replica;   -- the versions are immutable: moved here only to stand at the renewal date
   update public.business_plans set effective_from = now() - interval '2 minutes' where business_id = '$b1' and version = 2; set session_replication_role = origin;
   update public.billing_periods set period_start = now() - interval '31 days', period_end = now() - interval '1 minute' where business_id = '$b1'" > /dev/null
PS=$(( $(date +%s) - 60 )); PE=$(( PS + 2592000 ))
iline() { echo "{\"amount\":$2,\"quantity\":${3:-1},\"pricing\":{\"price_details\":{\"price\":\"$1\"}},\"period\":{\"start\":$PS,\"end\":$PE}}"; }
inv() { # <invoice> <n> <reason> <total> <lines>
  echo "{\"id\":\"$1\",\"object\":\"invoice\",\"status\":\"paid\",\"currency\":\"usd\",\"amount_paid\":${6:-$4},\"amount_due\":${6:-$4},\"total\":$4,\"customer\":\"cus_$2\",\"billing_reason\":\"$3\",\"livemode\":false,\"parent\":{\"subscription_details\":{\"subscription\":\"sub_$2\"}},\"lines\":{\"data\":[$5],\"has_more\":false}}"; }
everr() { q "select coalesce(max(error), '-') from public.billing_events where external_event_id = '$1'" 2> /dev/null; }
eq "$(zf_apply evt_cyc1 invoice.paid "$(inv in_cyc1 P1 subscription_cycle $((CORE + 2000 + 1500)) "$(iline price_AP1 2000),$(iline price_XP1 1500),$(iline price_C1 "$CORE")")" 2>&1 | tail -1)" applied "the renewal invoice with the add-on and extra lines is accepted (it was quarantined after the customer paid)"
eq "$(q "select pl.tier from public.billing_periods p join public.business_plans pl on pl.id = p.business_plan_id where p.business_id = '$b1' order by p.period_start desc limit 1")" core "and the new period's allowances are granted on the smaller plan"
eq "$(zf_apply evt_cyc2 invoice.paid "$(inv in_cyc2 P1 subscription_cycle $((CORE + 4000)) "$(iline price_AP1 4000 2),$(iline price_C1 "$CORE")")" 2>&1 | tail -1)" quarantined "more units of an add-on than were sold: still refused"
subev() { echo "{\"id\":\"sub_$1\",\"object\":\"subscription\",\"status\":\"active\",\"cancel_at_period_end\":false,\"collection_method\":\"${3:-charge_automatically}\",\"items\":{\"data\":[{\"id\":\"si_A\",\"price\":{\"id\":\"price_A$1\"}},{\"id\":\"si_new\",\"price\":{\"id\":\"$2\"}}]}}"; }
zf_apply evt_sub1 customer.subscription.updated "$(subev P1 price_C1)" > /dev/null
eq "$(ch "$c1" status)" applied "Stripe bills the smaller plan: the change is applied"
eq "$(q "select path from public.billing_outbox where business_id = '$b1' and kind = 'schedule_done'")" /v1/subscription_schedules/sub_sched_1/release "and its schedule is released, so cancelling or another switch isn't refused by Stripe for the next month"
sent "$b1" schedule_done sub_sched_1 > /dev/null
eq "$(ch "$c1" status)" applied "releasing a finished schedule changes nothing here"

# ---- 2. refused before anything is sent: a phase we can't read safely -------------------------------------------
n=10
unsafe() { # <what> <items> [phase settings]
  n=$((n + 1)); local b v c; read -r b v <<< "$(opc_biz "Phases $n" "U$n")"; extras "$b" "U$n"
  q "select public.zella_stripe_link_add('price_old_U$n', 'price', '$b', false, 'plan_price', gen_random_uuid(), 100)" > /dev/null
  c=$(begin_change "$b" core); to_schedule "$b" "$CORE" "CU$n"
  sent "$b" schedule "sub_sched_$n" "$(sched "${2//@/U$n}" "${3:-{\}}")" > /dev/null
  eq "$(ch "$c" status)|$(count "$b" schedule "idempotency_key like '%:phases'")|$(q "select path from public.billing_outbox where idempotency_key = 'release:$c'")|$(alerts "$b")|$(notes "$b" plan_change_failed)" \
     "failed|0|/v1/subscription_schedules/sub_sched_$n/release|1:1:urgent|1" "$1: no phases sent, the schedule released, the change failed, one alert, the owner told"
}
X2="$(item price_X@ 2)"
unsafe "the plan's Price is missing" "$X2"
unsafe "the plan's Price is there twice" "$(item price_@ 1),$(item price_@ 1),$X2"
unsafe "the plan has a quantity of 2" "$(item price_@ 2),$X2"
unsafe "an item we don't know" "$(item price_@ 1),$(item price_stranger 1),$X2"
unsafe "another plan's Price" "$(item price_@ 1),$(item price_old_@ 1),$X2"
unsafe "an extra we sold isn't at Stripe" "$(item price_@ 1)"
unsafe "fewer extras at Stripe than we sold" "$(item price_@ 1),$(item price_X@ 1)"
unsafe "a one-time item is waiting in the phase" "$(item price_@ 1),$X2" '{"add_invoice_items":[{"price":"price_z","quantity":1}]}'
unsafe "money sent on to another account" "$(item price_@ 1),$X2" '{"transfer_data":{"destination":"acct_x"}}'
unsafe "the phase has no end" "$(item price_@ 1),$X2" '{"end_date":null}'
read -r b2 v2 <<< "$(opc_biz "Phases Two" P2)"; c2=$(begin_change "$b2" core); to_schedule "$b2" "$CORE" C2
eq "$(sent "$b2" schedule sub_sched_2 '{"phases":[]}')|$(ch "$c2" status)" "sent|failed" "an answer with no phase: failed, not left waiting"

# ---- 3. Stripe refuses a step ------------------------------------------------------------------------------------
read -r b3 v3 <<< "$(opc_biz "Phases Three" P3)"; c3=$(begin_change "$b3" core); to_schedule "$b3" "$CORE" C3
refused "$b3" schedule > /dev/null
eq "$(ch "$c3" status)|$(q "select count(*) from public.billing_outbox where idempotency_key = 'release:$c3'")|$(alerts "$b3")" "failed|0|1:1:urgent" "Stripe refuses to make the schedule: failed, nothing to release, one alert"
eq "$(note "$b3" plan_change_failed)" "Your plan didn't change | We couldn't set up your switch to Core. You're still on Nova and nothing was charged. Please try again, or message us and we'll help." "the owner is told in plain words"
eq "$(q "select count(*) from public.business_plans where business_id = '$b3'")" 1 "no plan version was written"
eq "$(as_user "$(owner_of "$b3")" aal2 "select public.zella_owner_plan_change('$b3') is null")" t "the owner's page no longer shows a change waiting"
c3b=$(begin_change "$b3" core); to_schedule "$b3" "$CORE" C3b
sent "$b3" schedule sub_sched_3b "$(sched "$(item price_P3 1)")" > /dev/null; refused "$b3" schedule > /dev/null
eq "$(ch "$c3b" status)|$(q "select path from public.billing_outbox where idempotency_key = 'release:$c3b'")|$(notes "$b3" plan_change_failed)" "failed|/v1/subscription_schedules/sub_sched_3b/release|2" "Stripe refuses the phases: failed and the schedule it made is released"
sent "$b3" schedule_release sub_sched_3b '{"status":"released"}' > /dev/null
eq "$(ch "$c3b" status)" failed "the release is confirmed: the change stays failed"
c3c=$(begin_change "$b3" core); to_schedule "$b3" "$CORE" C3c; sent "$b3" schedule sub_sched_3c "$(sched "$(item price_P3 1)")" > /dev/null; sent "$b3" schedule sub_sched_3c > /dev/null
eq "$(ch "$c3c" status)" scheduled "trying again afterwards works"
# an unknown outcome is held for a person, never treated as failed
read -r b4 v4 <<< "$(opc_biz "Phases Four" P4)"; c4=$(begin_change "$b4" core); to_schedule "$b4" "$CORE" C4
eq "$(unknown "$b4" schedule)|$(ch "$c4" status)|$(notes "$b4" plan_change_failed)|$(alerts "$b4")" "held|preparing|0|1:1:urgent" "no answer to the create: held with one alert, the change is not called failed"
read -r b5 v5 <<< "$(opc_biz "Phases Five" P5)"; c5=$(begin_change "$b5" core); to_schedule "$b5" "$CORE" C5
sent "$b5" schedule sub_sched_5 "$(sched "$(item price_P5 1)")" > /dev/null
eq "$(unknown "$b5" schedule)|$(ch "$c5" status)|$(count "$b5" schedule_release)|$(notes "$b5" plan_change_failed)" "held|preparing|0|0" "no answer to the phases: held, nothing released, the owner isn't told it failed"
read -r b6 v6 <<< "$(opc_biz "Phases Six" P6)"; c6=$(begin_change "$b6" core); to_schedule "$b6" "$CORE" C6
eq "$(refused "$b6" schedule 400 idempotency_error idempotency_error true)|$(ch "$c6" status)" "held|preparing" "the key was used with other values: the first send may have worked, so held"

# a released extra's schedule update refused: the switch is undone at Stripe and here, together
read -r b7 v7 <<< "$(opc_biz "Phases Seven" P7)"; extras "$b7" P7; c7=$(begin_change "$b7" core); to_schedule "$b7" "$CORE" C7
sent "$b7" schedule sub_sched_7 "$(sched "$(item price_P7 1),$(item price_XP7 2)")" > /dev/null; sent "$b7" schedule sub_sched_7 > /dev/null
q "select public.zella_extra_line_end((select id from public.billing_extra_lines where business_id = '$b7' limit 1), 'Not needed')" > /dev/null
refused "$b7" extra_schedule > /dev/null
eq "$(ch "$c7" status)|$(count "$b7" schedule_release)|$(notes "$b7" plan_change_failed)|$(alerts "$b7")" "scheduled|1|0|1:1:urgent" "a released extra's update refused: the schedule's release is asked for; nothing claimed before Stripe confirms"
sent "$b7" schedule_release sub_sched_7 '{"status":"released"}' > /dev/null
eq "$(ch "$c7" status)|$(notes "$b7" plan_change_failed)|$(q "select tier from public.zella_billing_plan_at('$b7', now() + interval '3 days')")" "failed|1|nova" "Stripe confirms: the switch failed, the owner told, and the next period is on today's plan again"
read -r b8 v8 <<< "$(opc_biz "Phases Eight" P8)"; extras "$b8" P8; c8=$(begin_change "$b8" core); to_schedule "$b8" "$CORE" C8
sent "$b8" schedule sub_sched_8 "$(sched "$(item price_P8 1),$(item price_XP8 2)")" > /dev/null; sent "$b8" schedule sub_sched_8 > /dev/null
q "select public.zella_extra_line_end((select id from public.billing_extra_lines where business_id = '$b8' limit 1), 'Not needed')" > /dev/null
eq "$(unknown "$b8" extra_schedule)|$(ch "$c8" status)|$(count "$b8" schedule_release)" "held|scheduled|0" "a released extra's update with no answer: held, nothing undone"

# ---- 4. the renewal checkout -------------------------------------------------------------------------------------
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
g=$(rbiz "Renew One" R1)
PG=$(page "$g")
eq "$(jq -c '[.other_items[] | [.name, .quantity, .amount_minor]]' <<< "$PG")" "[[\"$(q "select ad.name from public.pricing_addons ad join public.pricing_catalog_versions v on v.version = ad.catalog_version and v.is_current where ad.addon_code = '$ADDON'")\",1,2000],[\"Extra phone number\",2,3000]]" "the renewal page lists what Stripe also bills: the add-on and the two extras"
eq "$(jq -r '.plans[] | select(.tier == "core") | .choices.monthly.total_minor' <<< "$PG")" $((CORE + OTHER)) "the total before paying includes them"
eq "$(jq -c '[.plans[] | .choices | keys] | unique' <<< "$PG")" '[["monthly"]]' "another billing interval isn't offered while they are billed monthly (their Prices can't be carried over)"
eq "$(jq -r ".addons.core | map(select(.code == \"$ADDON\")) | length" <<< "$PG")" 0 "the add-on already billed isn't offered a second time"
eq "$(jq -r '[.addons[][] | select(.code == "extra_phone_number")] | length' <<< "$PG")" 0 "nor is another extra phone number, since its switch would bill the ones they have a second time"
for dup in "$ADDON" extra_phone_number; do
  eq "$(as_user_e "$(owner_of "$g")" aal2 "select public.zella_owner_renewal_checkout_start('$g', 'nova', 'monthly', '[{\"code\":\"$dup\"}]'::jsonb, 'key-ssp-dup-1', '$(hash 1)')")|$(q "select count(*) from public.renewal_checkouts where business_id = '$g'")" "ADDON_ACTIVE|0" "asking for $dup anyway: refused, nothing charged"
done
eq "$(rstart_e "$g" core yearly key-ssp-yearly 100)" EXTRAS_KEEP_INTERVAL "starting another interval is refused before anything is charged"
eq "$(rstart_e "$g" core monthly key-ssp-old00 "$CORE")" CONSENT_MISMATCH "agreeing to the plan's price alone is refused: that isn't the total"
k=$(rstart "$g" core monthly key-ssp-00001 $((CORE + OTHER)))
eq "$(rc "$k" "amount_minor || ':' || plan_amount_minor || ':' || other_minor")" "$((CORE + OTHER)):$CORE:$OTHER" "the checkout charges the plan and everything else Stripe bills" 2> /dev/null
eq "$(rpay "$g" R1 "$k" $((CORE + OTHER)))" applied "paid"
eq "$(q "select body ->> 'amount' from public.billing_outbox where business_id = '$g' and kind = 'renewal_credit'")" "-$((CORE + OTHER))" "the credit covers Stripe's whole renewal invoice"
sent "$g" renewal_credit cbtxn_1 > /dev/null; sent "$g" renewal_price price_RC1 > /dev/null
sent "$g" renewal_schedule sub_sched_R1 "$(sched "$(item price_AR1 1),$(item price_R1 1),$(item price_XR1 2)")" > /dev/null
BR=$(body "renewal-phases:$k")
eq "$(jq -c '[.phases[] | [.items[] | [.price, .quantity]]]' <<< "$BR")" '[[["price_AR1",1],["price_R1",1],["price_XR1",2]],[["price_AR1",1],["price_RC1",1],["price_XR1",2]]]' "renewal schedule: both phases keep the add-on and the extras"
eq "$(jq -c '[.phases[0].start_date, .phases[0].end_date, .phases[1].duration.interval, .phases[1].billing_cycle_anchor, .proration_behavior, .phases[0].proration_behavior, .phases[1].proration_behavior]' <<< "$BR")" "[$S0,$S1,\"month\",\"phase_start\",\"none\",\"none\",\"none\"]" "renewal schedule: Stripe's dates, anchored at the renewal, nothing prorated"
sent "$g" renewal_phases sub_sched_R1 > /dev/null; eq "$(rc "$k" change_status)" done "renewal schedule: set"
# while it waits, nothing else may change what Stripe bills
eq "$(begin_change_e "$g" apex)" CHANGE_OPEN "a plan change is refused while a paid renewal's schedule waits (the schedule would undo it)"
q "update public.subscriptions set metadata = metadata || '{\"collection_method\":\"charge_automatically\"}' where business_id = '$g'" > /dev/null
XL=$(q "insert into public.billing_extra_lines (business_id, kind, location_id, catalog_version, price_cents, status, reason, requested_by, requested_as, pay_by)
        select '$g', 'extra_phone_number', location_id, catalog_version, 1500, 'approved', 'Test fixture line', requested_by, 'business_owner', now() + interval '7 days' from public.billing_extra_lines where business_id = '$g' limit 1 returning id" | head -1)
eq "$(qe "select public.zella_extra_line_begin('$XL')")" PLAN_CHANGE_OPEN "a new extra is refused too (the next phase would drop it)"
q "delete from public.billing_extra_lines where id = '$XL'; update public.subscriptions set metadata = metadata || '{\"collection_method\":\"send_invoice\"}' where business_id = '$g'" > /dev/null
LG=$(q "select id from public.billing_extra_lines where business_id = '$g' and status = 'active' limit 1"); q "select public.zella_extra_line_end('$LG', 'Not needed')" > /dev/null
eq "$(jq -c '[.phases[] | [.items[] | [.price, .quantity]]] + [.phases[1].billing_cycle_anchor]' <<< "$(body "extra_schedule:$LG:$k")")" '[[["price_AR1",1],["price_R1",1],["price_XR1",1]],[["price_AR1",1],["price_RC1",1],["price_XR1",1]],"phase_start"]' "an extra released while a renewal's schedule waits: taken out of both phases (it would have come back)"
q "update public.renewal_checkouts set period_start = now() - interval '1 minute' where id = '$k'; set session_replication_role = replica; update public.business_plans set effective_from = now() - interval '1 minute' where id = (select to_plan_id from public.renewal_checkouts where id = '$k'); set session_replication_role = origin;
   update public.subscriptions set current_period_start = now() - interval '1 minute' where business_id = '$g'; update public.billing_periods set period_start = now() - interval '31 days', period_end = now() - interval '1 minute' where business_id = '$g'" > /dev/null
eq "$(zf_apply evt_r1bad invoice.paid "$(inv in_r1bad R1 subscription_update $((CORE + 3000)) "$(iline price_AR1 3000),$(iline price_RC1 "$CORE")" 0)" | tail -1)" quarantined "a renewal invoice with an add-on at another amount: refused"
eq "$(zf_apply evt_r1big invoice.paid "$(inv in_r1big R1 subscription_update $((CORE + 9999)) "$(iline price_who 9999),$(iline price_RC1 "$CORE")" 0)" | tail -1)" quarantined "a renewal invoice with an item we don't know: refused"
eq "$(zf_apply evt_r1ok invoice.paid "$(inv in_r1ok R1 subscription_update $((CORE + 3500)) "$(iline price_AR1 2000),$(iline price_XR1 1500),$(iline price_RC1 "$CORE")" 0)" | tail -1)" applied "the renewal invoice with its add-on and the extra still kept: accepted (one was released, so it is less than was paid)"
eq "$(q "select count(*) from public.renewal_change_invoices where checkout_id = '$k' and period_id is not null")|$(count "$g" schedule_done)" "1|1" "the paid period is opened with its allowances, and the finished schedule is released"

# the same add-on in both lists: billed by Stripe since sign-up, and recorded in our own add-ons (a person may add it so the
# service works). It is one purchase: never charged again, and never stopped because the page didn't send it. Our own extra
# number beside the two bought through Stripe is a third number: charged, once
gb=$(rbiz "Renew Both" R9)
q "insert into public.business_addons (business_id, catalog_version, addon_code, quantity, status, starts_at) select '$gb', version, c, 1, 'active', now() - interval '20 days' from public.pricing_catalog_versions, unnest(array['$ADDON', 'extra_phone_number']) c where is_current" > /dev/null || bad "fixture both lists"
NUM=$(q "select coalesce(ap.price_cents, ad.price_cents) from public.pricing_addons ad join public.pricing_addon_plans ap on ap.catalog_version = ad.catalog_version and ap.addon_code = ad.addon_code and ap.plan_code = 'plan_nova' join public.pricing_catalog_versions v on v.version = ad.catalog_version and v.is_current where ad.addon_code = 'extra_phone_number'")
PB=$(page "$gb")
eq "$(jq -c '[[.running_addons[].code], [.other_items[] | [.code, .source]]]' <<< "$PB")" "[[\"extra_phone_number\"],[[\"$ADDON\",\"signup\"],[\"extra_phone_number\",\"extra\"]]]" "both lists: the sign-up add-on is only what Stripe bills; our own extra number still runs"
eq "$(as_user_e "$(owner_of "$gb")" aal2 "select public.zella_owner_renewal_checkout_start('$gb', 'nova', 'monthly', '[{\"code\":\"$ADDON\"},{\"code\":\"extra_phone_number\"}]'::jsonb, 'key-ssp-both-1', '$(hash $((NOVA + OTHER + NUM + 2000)))')")" ADDON_ACTIVE "both lists: the server can't be made to charge the sign-up add-on a second time"
kb=$(as_user "$(owner_of "$gb")" aal2 "select public.zella_owner_renewal_checkout_start('$gb', 'nova', 'monthly', '[{\"code\":\"extra_phone_number\"}]'::jsonb, 'key-ssp-both-2', '$(hash $((NOVA + OTHER + NUM)))') ->> 'checkout_id'" 2>&1 | tail -1)
eq "$(rc "$kb" "amount_minor || '|' || other_minor || '|' || addon_stops::text")" "$((NOVA + OTHER + NUM))|$OTHER|[]" "both lists: plan, what Stripe bills once, and our own number; the sign-up add-on isn't marked to stop"
rpay "$gb" R9 "$kb" $((NOVA + OTHER + NUM)) > /dev/null
eq "$(q "select string_agg(addon_code || ':' || status || ':' || (stop_at is null), ',' order by addon_code) from public.business_addons where business_id = '$gb'")|$(q "select body ->> 'amount' from public.billing_outbox where business_id = '$gb' and kind = 'renewal_credit'")" "$(q "select string_agg(c || ':active:true', ',' order by c) from unnest(array['$ADDON', 'extra_phone_number']) c")|-$((NOVA + OTHER))" "both lists, paid: both records run on, and the credit is what Stripe will bill"

# a renewal on the same plan: nothing moves at Stripe, the credit still covers everything
gs=$(rbiz "Renew Same" R2); ks=$(rstart "$gs" nova monthly key-ssp-00002 $((NOVA + OTHER))); rpay "$gs" R2 "$ks" $((NOVA + OTHER)) > /dev/null
eq "$(q "select body ->> 'amount' from public.billing_outbox where business_id = '$gs' and kind = 'renewal_credit'")|$(rc "$ks" change_status)" "-$((NOVA + OTHER))|none" "renewing the same plan: the credit covers the add-on and extras too"

# an upgrade that starts now: Stripe's own total has everything in it
gu=$(rbiz "Renew Up" R3)
need=$(q "select public.zella_renewal_upgrade_need('$gu', 'apex', 'monthly')")
eq "$(jq -r .other_minor <<< "$need")" "$OTHER" "an upgrade's quote knows what else Stripe bills again"
UN=$(jq -r .estimate_credit_minor <<< "$need"); [ "$UN" -gt "$(( NOVA / 31 ))" ] && ok "and our own estimate credits their unused days too" || bad "estimate $UN"
QT=$((APEX + OTHER - UN))
eq "$(q "select public.zella_renewal_quote_record('$gu', 'apex', 'monthly', $QT, false) ->> 'status'")" quoted "Stripe's total above the plan's price alone is accepted when the extras explain it"
eq "$(qe "select public.zella_renewal_quote_record('$gu', 'apex', 'monthly', $((APEX + OTHER + 1)), false)")" QUOTE_UNEXPECTED "more than everything together: still refused"
ku=$(rstart "$gu" apex monthly key-ssp-00003 "$QT"); eq "$(rc "$ku" amount_minor)" "$QT" "the upgrade charges Stripe's exact total"
rpay "$gu" R3 "$ku" "$QT" > /dev/null; eq "$(q "select body ->> 'amount' from public.billing_outbox where business_id = '$gu' and kind = 'renewal_credit'")" "-$QT" "and the credit is that total"
sent "$gu" renewal_credit cbtxn_3 > /dev/null; sent "$gu" renewal_price price_RU3 > /dev/null
sent "$gu" renewal_switch sub_R3 "{\"latest_invoice\":{\"id\":\"in_u3\",\"status\":\"paid\",\"total\":$QT,\"amount_remaining\":0}}" > /dev/null
eq "$(rc "$ku" stripe_gap_minor)" 0 "the switch's invoice matches what was paid: no false gap"
eq "$(zf_apply evt_u3 invoice.paid "$(inv in_u3 R3 subscription_update "$QT" "$(iline price_R3 "-$((UN - 100))"),$(iline price_AR3 2000),$(iline price_XR3 -100 2),$(iline price_XR3 3000 2),$(iline price_RU3 "$APEX")" 0)" | tail -1)" applied "and it is granted with the add-on and extra lines Stripe re-bills"

# Stripe refuses the renewal's schedule: it has been PAID, so it is never reset and never called free
rfail() { local b k; b=$(rbiz "$1" "$2"); k=$(rstart "$b" core monthly "key-ssp-$2-1" $((CORE + OTHER))); rpay "$b" "$2" "$k" $((CORE + OTHER)) > /dev/null
  sent "$b" renewal_credit "cb_$2" > /dev/null; sent "$b" renewal_price "price_RF$2" > /dev/null; echo "$b $k"; }
PAIDWORDS="Your renewal is paid, your plan switch needs our help | Your payment went through and your service is on. We couldn't finish switching you to Core, so our team is fixing it. You don't need to do anything or pay again."
read -r f1 kf1 <<< "$(rfail "Renew Fail One" F1)"; refused "$f1" renewal_schedule > /dev/null
eq "$(rc "$kf1" "status || ':' || change_status")|$(count "$f1" renewal_release)|$(alerts "$f1")" "paid:failed|0|1:1:urgent" "renewal, the schedule refused: still paid, the switch failed, one urgent alert"
eq "$(note "$f1" renewal_switch_failed)" "$PAIDWORDS" "the owner is told it is paid and being fixed (never that nothing was charged)"
read -r f2 kf2 <<< "$(rfail "Renew Fail Two" F2)"; sent "$f2" renewal_schedule sub_sched_F2 "$(sched "$(item price_AF2 1),$(item price_F2 1),$(item price_XF2 2)")" > /dev/null; refused "$f2" renewal_phases > /dev/null
eq "$(rc "$kf2" "status || ':' || change_status")|$(q "select path from public.billing_outbox where business_id = '$f2' and kind = 'renewal_release'")|$(alerts "$f2")|$(notes "$f2" renewal_switch_failed)" "paid:failed|/v1/subscription_schedules/sub_sched_F2/release|1:1:urgent|1" "renewal, the phases refused: the schedule is released, still paid, one urgent alert, the owner told"
read -r f3 kf3 <<< "$(rfail "Renew Fail Three" F3)"; sent "$f3" renewal_schedule sub_sched_F3 "$(sched "$(item price_F3 1),$(item price_stranger 1)")" > /dev/null
eq "$(rc "$kf3" "status || ':' || change_status")|$(count "$f3" renewal_phases)|$(count "$f3" renewal_release)|$(alerts "$f3")" "paid:failed|0|1|1:1:urgent" "renewal, an item we don't know: nothing sent, released, one urgent alert"
read -r f4 kf4 <<< "$(rfail "Renew Fail Four" F4)"
eq "$(unknown "$f4" renewal_schedule)|$(rc "$kf4" change_status)|$(notes "$f4" renewal_switch_failed)" "held|pending|0" "renewal, no answer to the create: held, not called failed"
read -r f5 kf5 <<< "$(rfail "Renew Fail Five" F5)"; sent "$f5" renewal_schedule sub_sched_F5 "$(sched "$(item price_AF5 1),$(item price_F5 1),$(item price_XF5 2)")" > /dev/null
eq "$(unknown "$f5" renewal_phases)|$(rc "$kf5" change_status)|$(count "$f5" renewal_release)" "held|pending|0" "renewal, no answer to the phases: held, nothing released"
eq "$(begin_change_e "$f2" core)" "" "after a failed renewal switch, the plan can be changed again"

# a downgrade already scheduled: renewing by hand would collide with it, so it is refused before anyone pays
read -r d1 vd1 <<< "$(opc_biz "Renew Collide" D1)"; cd1=$(begin_change "$d1" core); to_schedule "$d1" "$CORE" CD1
sent "$d1" schedule sub_sched_D1 "$(sched "$(item price_D1 1)")" > /dev/null; sent "$d1" schedule sub_sched_D1 > /dev/null
q "update public.subscriptions set metadata = metadata || '{\"collection_method\":\"send_invoice\"}' where business_id = '$d1'" > /dev/null
eq "$(rstart_e "$d1" nova monthly key-ssp-coll1 "$NOVA")" PLAN_CHANGE_OPEN "a scheduled downgrade: the renewal checkout is refused before payment"
eq "$(q "select count(*) from public.renewal_checkouts where business_id = '$d1'")" 0 "and nothing was charged"

# ---- 5. through the worker's own send step and the fake Stripe (never Stripe) ------------------------------------
read -r w1 vw1 <<< "$(opc_biz "Phases Worker" W1)"; extras "$w1" W1; addon "$w1" W1 "$vw1"
FOUT=$(cd "$HERE" && NO_COLOR=1 ZS_DB=$DB ZS_BIZ=$w1 ZS_N=W1 ZS_OWNER=$(owner_of "$w1") deno test --no-lock --no-check --allow-net=127.0.0.1 --allow-env --allow-run=psql --allow-read flow_test.ts 2>&1)
grep -qE '^ok \| [0-9]+ passed \| 0 failed' <<< "$FOUT" && ok "the worker flow with the fake Stripe: $(grep -oE '[0-9]+ passed \| [0-9]+ failed' <<< "$FOUT" | tail -1)" \
  || bad "the worker flow with the fake Stripe: $(grep -E 'error|AssertionError|FAILED|^ *[-+] ' <<< "$FOUT" | head -12)"

# ---- 6. iterations ------------------------------------------------------------------------------------------------
eq "$(q "select coalesce(string_agg(p.oid::regprocedure::text, ', '), 'none') from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.prokind = 'f' and p.prosrc like '%''iterations''%'")" none "no live function builds a body with iterations"
eq "$(q "select count(*) from public.billing_outbox where body::text like '%iterations%'")" 0 "and no command has it"
[ "$(q "select count(*) from public.billing_outbox where path like '/v1/subscription_schedules/%' and body ? 'phases'")" -gt 5 ] && ok "(the commands checked include every schedule above)" || bad "no schedule commands"
if [ "${BEFORE:-0}" != 1 ]; then
  out=$("${P[@]}" -d "$DB" -f "$ZF_REPO/sql/rollback/${M}_rollback.sql" 2>&1); [[ "$out" == *ROLLBACK_IN_USE* ]] && ok "the rollback refuses once a schedule or an all-in total was made with it" || bad "rollback in use: $(grep -m1 ERROR <<< "$out")"
fi
echo "$fails failed"; [ "$fails" = 0 ]
