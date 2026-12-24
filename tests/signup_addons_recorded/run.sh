#!/usr/bin/env bash
# sql/zella_signup_addons_recorded.sql on an ISOLATED copy of production's schema plus the files before it (never production;
# Stripe is never called: each answer is recorded as the worker records it, in the sandbox's shape). Test data only. What it proves:
#   1. an add-on paid for at sign-up is recorded once when the first payment is captured, and its features and limits work then;
#      never before, not for a payment that isn't the right one, and a repeated event changes nothing
#   2. a team member stops one: its item comes off the Stripe subscription, our record ends when what is paid for ends, and only
#      once Stripe confirms; kept after all: it goes back on. Refused, no clear answer, already gone: one alert or none, never a guess
#   3. a Stripe schedule, a plan change or a renewal paid in advance is respected
#   4. a full refund, or the end of the subscription, leaves none
#   5. the renewal page counts it once, and not once it is taken off
#   BEFORE=1 runs the same checks without the file (they must fail).
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
. "$REPO/tests/lib/own_state.sh" zella_signup_addons_recorded   # applied (sql/MANIFEST): just before the file, then production now
export OPC_TEMPLATE=${OPC_TEMPLATE:-zssp_live}; . "$HERE/../owner_plan_change/lib.sh"
SDB=${SSA_DB:-zssp_addons}; M=zella_signup_addons_recorded
opc_build "$SDB"
if [ "${BEFORE:-0}" = 1 ]; then echo "BEFORE: $M is not applied"
elif zown_now; then echo "production now: $M is applied, nothing to apply"
else zf_cycle $M ${M}_rollback 'public.zella_renewal_stripe_items(uuid)'
  out=$("${P[@]}" -d "$DB" -c "begin isolation level repeatable read" -f "$ZF_REPO/sql/$M.sql" 2>&1); [[ "$out" == *ISOLATION_REQUIRED* ]] && ok "refuses to run outside read committed" || bad "isolation"
  eq() { [ "$1" = "$2" ] && ok "$3" || bad "$3: $1"; }
  eq "$(q "select count(*) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public' and p.proname ~ '^zella_(addon_|signup_addons_|stripe_(after|failed)_addon_)' and p.proname <> 'zella_addons_plan'
                  and p.proname not like 'zella_stripe_%_addon_price' and (has_function_privilege('authenticated', p.oid, 'execute') or has_function_privilege('anon', p.oid, 'execute'))")" 0 "every new function is server only"
fi
q "update public.platform_settings set value = 'true' where key = 'payments_live'" > /dev/null
. "$HERE/../stripe_schedule_phases/fixtures.sh"
CAT=$(q "select version from public.pricing_catalog_versions where is_current")
AD=5e000000-0000-0000-0000-0000000000aa
q "insert into auth.users (id, email, invited_at) values ('$AD', 'team@addons.test', now()); insert into public.platform_admins (user_id, role) values ('$AD', 'zella_owner') on conflict do nothing" > /dev/null

aprice() { q "select coalesce(ap.price_cents, ad.price_cents) from public.pricing_addon_plans ap join public.pricing_addons ad using (catalog_version, addon_code) where ap.catalog_version = '$CAT' and ap.plan_code = 'plan_nova' and ad.addon_code = '$1'"; }
declare -A TOTAL CO APP
# <n> <add-on>...: an approved sign-up on Nova with these add-ons, its card held, nothing charged yet. Prices: price_<n> and price_<code>_<n>
signup() {
  local n=$1 b v t=$NOVA c; shift; read -r b v <<< "$(opc_biz "Signup $n" "$n")"
  q "set session_replication_role = replica; delete from public.allowance_buckets where business_id = '$b'; delete from public.billing_periods where business_id = '$b'; delete from public.subscriptions where business_id = '$b';
     delete from public.billing_stripe_links where business_id = '$b' and kind = 'subscription'; set session_replication_role = origin" > /dev/null
  for c in "$@"; do t=$((t + $(aprice "$c"))); done
  CO[$n]=$(q "insert into public.billing_checkouts (business_id, business_plan_id, mode, status, first_amount_minor, setup_fee_minor, idempotency_key, ui_mode) values ('$b', '$v', 'pay', 'completed', $t, 0, 'ssa-checkout-$n', 'custom') returning id")
  APP[$n]=$(q "insert into public.signup_applications (user_id, business_id, status, decision, decision_source, hold_payment_intent, hold_amount_minor, hold_checkout_id, held_at)
               values ('$(owner_of "$b")', '$b', 'approved', 'approved', 'auto', 'pi_$n', $t, '${CO[$n]}', now()) returning id")
  q "insert into public.signup_checkouts (checkout_id, application_id, business_id, quote, refund_promise, created_by) values ('${CO[$n]}', '${APP[$n]}', '$b', '{\"tier\":\"nova\",\"plan_minor\":$NOVA,\"addons\":[]}', 'Test', '$(owner_of "$b")');
     select public.zella_stripe_link_add('pi_$n', 'payment_intent', '$b', false, 'signup_hold', '${CO[$n]}', $t)" > /dev/null || bad "fixture $n"
  for c in "$@"; do q "with a as (insert into public.billing_checkout_plan_addons (checkout_id, business_id, addon_code, catalog_version, quantity, unit_minor, billing_interval) values ('${CO[$n]}', '$b', '$c', '$CAT', 1, $(aprice "$c"), 'monthly') returning id)
     select public.zella_stripe_link_add('price_${c}_$n', 'price', '$b', false, 'plan_addon_price', id, $(aprice "$c")) from a" > /dev/null || bad "fixture $n $c"; done
  TOTAL[$n]=$t; BZ=$b; }
paid() { zf_apply "$1" payment_intent.succeeded "{\"id\":\"pi_$2\",\"object\":\"payment_intent\",\"livemode\":false,\"status\":\"succeeded\",\"amount\":${3:-${TOTAL[$2]}},\"amount_received\":${3:-${TOTAL[$2]}},\"currency\":\"usd\",\"customer\":\"cus_$2\",\"payment_method\":\"pm_$2\"}" 2>&1 | tail -1; }
NOW=$(date +%s); PEND=$((NOW + 30 * 86400))
sitems() { # <n> <code>...: the subscription's items as Stripe lists them
  local n=$1 o c; shift; o="{\"id\":\"si_$n\",\"current_period_end\":$PEND,\"price\":{\"id\":\"price_$n\"}}"; for c in "$@"; do o="$o,{\"id\":\"si_${c}_$n\",\"current_period_end\":$PEND,\"price\":{\"id\":\"price_${c}_$n\"}}"; done; echo "{\"has_more\":false,\"data\":[$o]}"; }
subev() { # <event> <n> <code>...
  # Stripe's times are whole seconds and come after what we did: the event waits for the next second, or it would look older than our own
  # clock's time on the subscription (docs/memory.d/2026-12-24-stripe-event-seconds.md)
  q "select pg_sleep(ceil(extract(epoch from clock_timestamp())) - extract(epoch from clock_timestamp()) + 0.01)" > /dev/null
  local e=$1 n=$2; shift 2; zf_apply "$e" customer.subscription.updated "{\"id\":\"sub_$n\",\"object\":\"subscription\",\"status\":\"active\",\"cancel_at_period_end\":false,\"collection_method\":\"charge_automatically\",\"livemode\":false,\"items\":$(sitems "$n" "$@")}" 2>&1 | tail -1; }
live() { # <n> <add-on>...: paid, the subscription made at Stripe, live. Leaves BZ
  signup "$@"; local n=$1; shift; paid "evt_live_$n" "$n" > /dev/null
  q "update public.platform_alerts set status = 'resolved', resolved_at = now() where business_id = '$BZ' and kind = 'signup_payment_review'" > /dev/null   # the fixture records no agreement
  sent "$BZ" signup_subscription "sub_$n" "{\"items\":$(sitems "$n" "$@")}" > /dev/null
  q "update public.subscriptions set metadata = metadata || jsonb_build_object('stripe_item', 'si_$n', 'stripe_price', 'price_$n', 'collection_method', 'charge_automatically') where business_id = '$BZ'" > /dev/null; }
rows() { q "select coalesce(string_agg(addon_code || ':' || status || ':' || quantity${2:-}, ',' order by addon_code, created_at), '-') from public.business_addons where business_id = '$1'"; }
F=" || ':' || stripe_on || '/' || stripe_want || ':' || coalesce(case when abs(extract(epoch from stop_at) - extract(epoch from (select s.current_period_end from public.subscriptions s where s.business_id = business_addons.business_id))) < 86400 * 2 then 'period_end' else stop_at::text end, '-')"
setq() { local KEY=$(date +%s%N); as_user_e "$AD" aal2 "select public.zella_admin_business_addons_set('$1', '[{\"code\":\"$2\",\"quantity\":$3}]'::jsonb, 'The owner asked by phone', 'ssa-key-$KEY')"; }
seto() { local KEY=$(date +%s%N); as_user "$AD" aal2 "select public.zella_admin_business_addons_set('$1', '[{\"code\":\"$2\",\"quantity\":$3}]'::jsonb, 'The owner asked by phone', 'ssa-key-$KEY')"; }
lim() { q "select public.zella_plan_limits('$1') ->> 'team_members'"; }
text_on() { q "select public.zella_ai_texting_offer('$1') ->> 'allowed'"; }
stripe_items() { q "select coalesce(string_agg(i ->> 'code', ',' order by i ->> 'code'), '-') from jsonb_array_elements(public.zella_renewal_stripe_items('$1')) i"; }

# ---- 1. recorded once, at the capture ----------------------------------------------------------------------------
signup N1 ai_texting custom_brand_voice extra_user; b1=$BZ
L0=$(lim "$b1"); eq "$(rows "$b1")|$(text_on "$b1")" "-|false" "approved and held, not charged yet: nothing is on"
eq "$(paid evt_n1bad N1 100)|$(rows "$b1")" "quarantined|-" "a charge of another amount: none recorded"
eq "$(paid evt_n1 N1)|$(rows "$b1")" "applied|ai_texting:active:1,custom_brand_voice:active:1,extra_user:active:1" "charged: each paid add-on is recorded once and is on"
eq "$(text_on "$b1")|$(($(lim "$b1") - L0))" "true|1" "its feature works and its limit counts at once"
eq "$(paid evt_n1b N1)|$(q "select count(*) from public.business_addons where business_id = '$b1'")|$(q "select count(*) from public.audit_logs where business_id = '$b1' and action = 'billing.addon_paid_recorded'")" "applied|3|3" "the same charge again: nothing changes"
q "select public.zella_signup_addons_record('${CO[N1]}')" > /dev/null 2>&1
eq "$(q "select count(*) from public.business_addons where business_id = '$b1'")" 3 "recording it again by itself changes nothing either"
sent "$b1" signup_subscription sub_N1 "{\"items\":$(sitems N1 ai_texting custom_brand_voice extra_user)}" > /dev/null
eq "$(q "select string_agg(stripe_item, ',' order by addon_code) from public.business_addons where business_id = '$b1'")" "si_ai_texting_N1,si_custom_brand_voice_N1,si_extra_user_N1" "each one's Stripe item is known from Stripe's answer"
q "update public.businesses set onboarding_status = 'communications_setup' where id = '$b1'; update public.businesses set onboarding_status = 'active' where id = '$b1'" > /dev/null 2>&1
eq "$(rows "$b1")" "ai_texting:active:1,custom_brand_voice:active:1,extra_user:active:1" "going live adds nothing a second time"
signup N2 ai_texting; b2=$BZ
q "insert into public.billing_outbox (business_id, kind, idempotency_key, method, path, body, local_kind, local_id) values ('$b2', 'signup_capture', 'ssa-cap-N2', 'POST', '/v1/payment_intents/pi_N2/capture', '{}', 'signup_application', '${APP[N2]}')" > /dev/null
eq "$(refused "$b2" signup_capture 402 card_error card_declined)|$(rows "$b2")" "held|-" "the charge is declined: none recorded"
signup N3 ai_texting extra_user; b3=$BZ
q "insert into public.business_addons (business_id, catalog_version, addon_code, quantity, status) values ('$b3', '$CAT', 'extra_user', 2, 'chosen')" > /dev/null
eq "$(paid evt_n3 N3)|$(rows "$b3")" "applied|ai_texting:active:1,extra_user:active:2" "one the team had chosen in setup becomes the paid one, never a second row"

# ---- 2. a team member stops one ------------------------------------------------------------------------------------
live S1 ai_texting custom_brand_voice extra_user; s1=$BZ; L1=$(lim "$s1")
R=$(seto "$s1" extra_user 0)
eq "$(jq -c '.changes | map([.code, .from, .to, .effective, .billed_by_stripe])' <<< "$R")" '[["extra_user",1,0,"period_end",true]]' "stopping one: the page is told it ends with the paid period, because Stripe bills it"
eq "$(q "select body from public.billing_outbox where business_id = '$s1' and kind = 'addon_end'")|$(q "select path from public.billing_outbox where business_id = '$s1' and kind = 'addon_end'")" \
   '{"items": [{"id": "si_extra_user_S1", "deleted": true}], "proration_behavior": "none"}|/v1/subscriptions/sub_S1' "its item, and only its item, is taken off the subscription, without a refund"
eq "$(rows "$s1" "$F")" "ai_texting:active:1:true/true:-,custom_brand_voice:active:1:true/true:-,extra_user:active:1:true/false:-" "until Stripe confirms, our record has no end"
eq "$(jq -r .result <<< "$(seto "$s1" extra_user 0)")|$(count "$s1" addon_end)" "unchanged|1" "stopping it again sends nothing more"
eq "$(sent "$s1" addon_end sub_S1 "{\"items\":$(sitems S1 ai_texting custom_brand_voice)}")|$(rows "$s1" "$F")" "sent|ai_texting:active:1:true/true:-,custom_brand_voice:active:1:true/true:-,extra_user:active:1:false/false:period_end" "Stripe confirms: our record ends when the period does"
eq "$(lim "$s1")|$(stripe_items "$s1")" "$L1|ai_texting,custom_brand_voice" "it is paid for, so it works until then; the next bill is without it"
subev evt_s1a S1 ai_texting custom_brand_voice > /dev/null
eq "$(rows "$s1" "$F")|$(alerts "$s1")" "ai_texting:active:1:true/true:-,custom_brand_voice:active:1:true/true:-,extra_user:active:1:false/false:period_end|0:0:-" "Stripe's own event afterwards changes nothing"
# kept after all
eq "$(jq -c '.changes | map([.code, .from, .to, .effective])' <<< "$(seto "$s1" extra_user 1)")" '[["extra_user",1,1,"now"]]' "kept after all, before it ended"
eq "$(q "select body from public.billing_outbox where business_id = '$s1' and kind = 'addon_resume'")" '{"items": [{"price": "price_extra_user_S1", "quantity": 1}], "proration_behavior": "none"}' "it is put back on, and nothing is charged now"
sent "$s1" addon_resume sub_S1 "{\"items\":$(sitems S1 ai_texting custom_brand_voice extra_user)}" > /dev/null
eq "$(rows "$s1" "$F")|$(stripe_items "$s1")" "ai_texting:active:1:true/true:-,custom_brand_voice:active:1:true/true:-,extra_user:active:1:true/true:-|ai_texting,custom_brand_voice,extra_user" "Stripe confirms: on again, no end"
eq "$(setq "$s1" extra_user 2)" ADDON_STRIPE_BILLED "another quantity is refused: Stripe would go on billing one"
seto "$s1" extra_user 0 > /dev/null; sent "$s1" addon_end sub_S1 > /dev/null
eq "$(count "$s1" addon_end)" 2 "a later stop is a new command"
q "update public.business_addons set stop_at = now() - interval '1 minute' where business_id = '$s1' and addon_code = 'extra_user'" > /dev/null
eq "$(($(lim "$s1") - L1))" -1 "after the period's end its limit is gone"
q "select public.zella_business_addons_settle('$s1')" > /dev/null; eq "$(rows "$s1")" "ai_texting:active:1,custom_brand_voice:active:1,extra_user:stopped:1" "and it is closed"
# the setup step
q "set session_replication_role = replica; update public.businesses set onboarding_status = 'communications_setup' where id = '$s1'; set session_replication_role = origin" > /dev/null
eq "$(as_user_e "$AD" aal2 "select public.zella_admin_setup_save_addons('$s1', '[{\"code\":\"ai_texting\",\"quantity\":1}]'::jsonb, 'ssa-setup-1')")|$(count "$s1" addon_end)" "ADDON_STRIPE_BILLED|2" "a setup save that leaves a paid one out (an old tab, say) is refused, nothing stopped"
eq "$(jq -r .result <<< "$(as_user "$AD" aal2 "select public.zella_admin_setup_save_addons('$s1', '[{\"code\":\"ai_texting\",\"quantity\":1},{\"code\":\"custom_brand_voice\",\"quantity\":1}]'::jsonb, 'ssa-setup-2')")")" unchanged "a setup save with the same add-ons changes nothing"
# before Stripe's subscription is made
signup S2 ai_texting; s2=$BZ; paid evt_s2 S2 > /dev/null; seto "$s2" ai_texting 0 > /dev/null
eq "$(count "$s2" addon_end)" 0 "stopped before the subscription is made at Stripe: it waits"
sent "$s2" signup_subscription sub_S2 "{\"items\":$(sitems S2 ai_texting)}" > /dev/null; eq "$(count "$s2" addon_end)" 1 "and is sent once it is made"

# ---- 3. Stripe says no, says nothing, or it was done already --------------------------------------------------------
live E1 ai_texting; e1=$BZ; seto "$e1" ai_texting 0 > /dev/null
eq "$(refused "$e1" addon_end)|$(rows "$e1" "$F")|$(alerts "$e1")" "held|ai_texting:active:1:true/true:-|1:1:urgent" "Stripe refuses: it stays on and billed, one alert"
eq "$(q "select title || ' | ' || detail from public.platform_alerts where business_id = '$e1' and status <> 'resolved'")" "An add-on could not be taken off at Stripe | Stripe refused it (parameter_unknown). It still runs and is still billed. Check the subscription in Stripe, then stop it again." "the alert says what is true"
seto "$e1" ai_texting 0 > /dev/null; sent "$e1" addon_end sub_E1 > /dev/null
eq "$(rows "$e1" "$F")|$(alerts "$e1")" "ai_texting:active:1:false/false:period_end|0:0:-" "stopped again and confirmed: ended, and the alert is closed"
live E2 ai_texting; e2=$BZ; seto "$e2" ai_texting 0 > /dev/null
eq "$(unknown "$e2" addon_end)|$(rows "$e2" "$F")|$(alerts "$e2")" "held|ai_texting:active:1:true/false:-|1:1:urgent" "no clear answer: held, it goes on, one alert"
subev evt_e2a E2 ai_texting > /dev/null; seto "$e2" ai_texting 0 > /dev/null
eq "$(count "$e2" addon_end)|$(alerts "$e2")" "1|1:1:urgent" "nothing is sent again by itself"
subev evt_e2b E2 > /dev/null
eq "$(rows "$e2" "$F")|$(alerts "$e2")" "ai_texting:active:1:false/false:period_end|0:0:-" "Stripe's own event shows the item gone: it ends with the period, and the alert is closed"
live E3 ai_texting; e3=$BZ; seto "$e3" ai_texting 0 > /dev/null; ID=$(next_id "$e3" addon_end); q "select id from public.zella_billing_outbox_claim(1, '$ID')" > /dev/null
q "select public.zella_billing_outbox_result('$ID', false, null, '{\"status\":400,\"type\":\"invalid_request_error\",\"code\":null}', 'invalid_request_error: No subscription item with this ID (si_ai_texting_E3) on the subscription.', false, false, 1)" > /dev/null
eq "$(rows "$e3" "$F")|$(alerts "$e3")" "ai_texting:active:1:false/false:period_end|0:0:-" "the item was gone already: that is what was asked, no alert"
live E4 ai_texting; e4=$BZ; subev evt_e4a E4 > /dev/null; subev evt_e4b E4 > /dev/null
eq "$(rows "$e4" "$F")|$(q "select title || ':' || occurrences from public.platform_alerts where business_id = '$e4' and status <> 'resolved'")" "ai_texting:active:1:true/true:-|An add-on runs but Stripe doesn't bill it:1" "someone takes it off in Stripe by hand: one alert, nothing assumed"

# ---- 3b. changing one's mind while a command is queued, being sent, or answered -----------------------------------------
taking() { local id; id=$(next_id "$1" "$2"); q "select id from public.zella_billing_outbox_claim(1, '$id')" > /dev/null; echo "$id"; }   # the worker has it, Stripe hasn't answered
yes() { q "select public.zella_billing_outbox_result('$1', true, '$2', '{\"id\":\"$2\",\"livemode\":false,\"items\":$3}', null, false, false, 1)" > /dev/null; }
no() { q "select public.zella_billing_outbox_result('$1', false, null, '{\"status\":400,\"type\":\"invalid_request_error\",\"code\":\"parameter_unknown\"}', 'invalid_request_error: test', false, false, 1)" > /dev/null; }
waits() { q "select coalesce(string_agg(kind, ',' order by created_at), '-') from public.billing_outbox where business_id = '$1' and local_kind = 'business_addon' and status = 'pending'"; }
ON=ai_texting:active:1:true/true:-; OFF=ai_texting:active:1:false/false:period_end
live K1 ai_texting; k1=$BZ; seto "$k1" ai_texting 0 > /dev/null; seto "$k1" ai_texting 1 > /dev/null
eq "$(waits "$k1")|$(rows "$k1" "$F")" "-|$ON" "stopped, then kept before it was sent: nothing is sent, so Stripe never takes it off"
seto "$k1" ai_texting 0 > /dev/null; eq "$(waits "$k1")|$(count "$k1" addon_end "status = 'cancelled'")" "addon_end|1" "stopped again: one command, the first is never sent"
i=$(taking "$k1" addon_end); seto "$k1" ai_texting 1 > /dev/null; eq "$(waits "$k1")" "-" "kept while Stripe is taking it off: nothing until it answers"
yes "$i" sub_K1 "$(sitems K1)"; eq "$(waits "$k1")" addon_resume "it was taken off: it is put back on, as the last choice says"
seto "$k1" ai_texting 0 > /dev/null; eq "$(waits "$k1")|$(rows "$k1" "$F")" "-|$OFF" "stopped again before that was sent: it isn't put back on"
seto "$k1" ai_texting 1 > /dev/null; sent "$k1" addon_resume sub_K1 "{\"items\":$(sitems K1 ai_texting)}" > /dev/null
eq "$(waits "$k1")|$(rows "$k1" "$F")|$(q "select stop_reason is null from public.business_addons where business_id = '$k1'")|$(alerts "$k1")" "-|$ON|t|0:0:-" "kept in the end: on at Stripe and here, no alert"
live K2 ai_texting; k2=$BZ; seto "$k2" ai_texting 0 > /dev/null; i=$(taking "$k2" addon_end); seto "$k2" ai_texting 1 > /dev/null; no "$i"
eq "$(waits "$k2")|$(rows "$k2" "$F")|$(alerts "$k2")" "-|$ON|0:0:-" "Stripe refuses to take off one that was kept meanwhile: that is what was chosen, no alert"
live K3 ai_texting; k3=$BZ; seto "$k3" ai_texting 0 > /dev/null; i=$(taking "$k3" addon_end); seto "$k3" ai_texting 1 > /dev/null; seto "$k3" ai_texting 0 > /dev/null; no "$i"
eq "$(waits "$k3")|$(rows "$k3" "$F")|$(alerts "$k3")" "addon_end|ai_texting:active:1:true/false:-|0:0:-" "stopped, kept and stopped again while the first was being sent and refused: the last stop is sent, not dropped"
eq "$(refused "$k3" addon_end)|$(rows "$k3" "$F")|$(alerts "$k3")" "held|$ON|1:1:urgent" "refused too: it stays on, one alert"
off() { live "$1" ai_texting; seto "$BZ" ai_texting 0 > /dev/null; sent "$BZ" addon_end "sub_$1" "{\"items\":$(sitems "$1")}" > /dev/null; seto "$BZ" ai_texting 1 > /dev/null; }   # taken off, then kept
off K4; k4=$BZ; i=$(taking "$k4" addon_resume); seto "$k4" ai_texting 0 > /dev/null; no "$i"
eq "$(waits "$k4")|$(rows "$k4" "$F")|$(alerts "$k4")" "-|$OFF|0:0:-" "Stripe refuses to put back one that was stopped again meanwhile: no alert"
off K5; k5=$BZ; unknown "$k5" addon_resume > /dev/null; seto "$k5" ai_texting 0 > /dev/null; seto "$k5" ai_texting 1 > /dev/null
eq "$(waits "$k5")|$(count "$k5" addon_resume)|$(alerts "$k5")" "-|1|1:1:urgent" "no clear answer to putting it back, then stopped and kept: never sent a second time, it could be billed twice"
subev evt_k5 K5 ai_texting > /dev/null
eq "$(waits "$k5")|$(rows "$k5" "$F")|$(alerts "$k5")" "-|$ON|0:0:-" "Stripe's event shows it there: on, and the alert is closed"
seto "$k5" ai_texting 0 > /dev/null; sent "$k5" addon_end sub_K5 "{\"items\":$(sitems K5)}" > /dev/null; seto "$k5" ai_texting 1 > /dev/null
eq "$(waits "$k5")" addon_resume "and once that is settled, later choices are sent again"
off K6; k6=$BZ; unknown "$k6" addon_resume > /dev/null; seto "$k6" ai_texting 0 > /dev/null; subev evt_k6 K6 ai_texting > /dev/null
eq "$(waits "$k6")|$(rows "$k6" "$F")|$(alerts "$k6")" "addon_end|ai_texting:active:1:true/false:-|0:0:-" "no clear answer, stopped again, and Stripe's event shows it was put back: it is taken off, not billed on unseen"
live K7 ai_texting; k7=$BZ; seto "$k7" ai_texting 0 > /dev/null; unknown "$k7" addon_end > /dev/null; seto "$k7" ai_texting 1 > /dev/null
eq "$(waits "$k7")|$(rows "$k7" "$F")|$(alerts "$k7")" "-|$ON|1:1:urgent" "no clear answer to taking it off, then kept: nothing is sent on a guess"
subev evt_k7 K7 > /dev/null
eq "$(waits "$k7")|$(rows "$k7" "$F")|$(alerts "$k7")" "addon_resume|ai_texting:active:1:false/true:period_end|0:0:-" "Stripe's event shows it gone: it is put back on, as the last choice says"

# ---- 4. schedules, plan changes and renewals ------------------------------------------------------------------------
live D1 ai_texting custom_brand_voice; d1=$BZ; c1=$(begin_change "$d1" core); to_schedule "$d1" "$CORE" CD1
seto "$d1" ai_texting 0 > /dev/null; eq "$(count "$d1" addon_end)|$(count "$d1" addon_schedule)" "0|0" "a switch still being set up: it waits"
ITEMS="$(item price_ai_texting_D1 1),$(item price_custom_brand_voice_D1 1),$(item price_D1 1)"
sent "$d1" schedule sub_sched_D1 "$(sched "$ITEMS")" > /dev/null
eq "$(jq -c '[.phases[] | [.items[].price]]' <<< "$(body "downgrade:$c1:phases")")" '[["price_custom_brand_voice_D1","price_D1"],["price_custom_brand_voice_D1","price_CD1"]]' "the schedule is made without the one being stopped"
sent "$d1" schedule sub_sched_D1 > /dev/null; eq "$(ch "$c1" status)" scheduled "the switch is scheduled"
eq "$(q "select string_agg(addon_code || ':' || stripe_want, ',' order by addon_code) from public.business_addons where business_id = '$d1'")" "ai_texting:false,custom_brand_voice:false" "an add-on the smaller plan doesn't offer is stopped with it"
eq "$(q "select string_agg(distinct (select string_agg(i ->> 'price', '+') from jsonb_array_elements(p -> 'items') i), ' / ') from public.billing_outbox b, jsonb_array_elements(b.body -> 'phases') p where b.business_id = '$d1' and b.kind = 'addon_schedule'")|$(count "$d1" addon_end)" \
   "price_CD1 / price_D1|0" "both go through the schedule, never beside it"
sent "$d1" addon_schedule sub_sched_D1 "{\"current_phase\":{\"end_date\":$PEND}}" > /dev/null; sent "$d1" addon_schedule sub_sched_D1 "{\"current_phase\":{\"end_date\":$PEND}}" > /dev/null
eq "$(rows "$d1" "$F")" "ai_texting:active:1:false/false:period_end,custom_brand_voice:active:1:false/false:period_end" "both end with the period"
as_user "$(owner_of "$d1")" aal2 "select public.zella_owner_plan_change_cancel('$d1', '$c1')" > /dev/null 2>&1
sent "$d1" schedule_release sub_sched_D1 '{"status":"released"}' > /dev/null
eq "$(q "select string_agg(addon_code || ':' || stripe_want, ',' order by addon_code) from public.business_addons where business_id = '$d1'")|$(count "$d1" addon_resume)" "ai_texting:false,custom_brand_voice:true|1" "the switch is taken back: only the one it stopped is put back on, the one the team stopped still ends"
sent "$d1" addon_resume sub_D1 "{\"items\":$(sitems D1 custom_brand_voice)}" > /dev/null
eq "$(rows "$d1" "$F")" "ai_texting:active:1:false/false:period_end,custom_brand_voice:active:1:true/true:-" "back on at Stripe"
# an upgrade that includes it
live D2 ai_texting custom_brand_voice; d2=$BZ
q "insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, setup_fee_cents, minutes, texts, emails, team_seats, phone_numbers, locations, languages, trial_enabled, contact_limits, effective_from, idempotency_key, values_hash, catalog_version)
     select business_id, 2, 'apex', 'monthly', $APEX, 0, minutes, texts, emails, team_seats, phone_numbers, locations, languages, false, '{}', now(), 'ssa-up-D2', 'h', catalog_version from public.business_plans where business_id = '$d2'" > /dev/null
eq "$(count "$d2" addon_end "body::text like '%si_ai_texting_D2%'")|$(count "$d2" addon_end)|$(q "select stop_reason from public.business_addons where business_id = '$d2' and addon_code = 'ai_texting'")" "1|1|included_in_plan" "a plan that includes it: it comes off the bill, the other stays"
# a renewal paid in advance that counted it
live D3 ai_texting; d3=$BZ; AP=$(aprice ai_texting)
q "insert into public.renewal_checkouts (business_id, subscription_id, kind, tier, billing_interval, amount_minor, plan_amount_minor, addons, period_start, period_end, idempotency_key, consent_sha256, created_by, other_items, other_minor, status, paid_at)
     select '$d3', s.id, 'renew_early', 'nova', 'monthly', $((NOVA + AP)), $NOVA, '[]', now() + interval '5 days', now() + interval '35 days', 'ssa-renew-D3', repeat('a', 64), '$(owner_of "$d3")', public.zella_renewal_stripe_items('$d3'), $AP, 'paid', now() from public.subscriptions s where s.business_id = '$d3';
   update public.subscriptions set current_period_end = now() + interval '35 days' where business_id = '$d3'" > /dev/null || bad "fixture renewal"
seto "$d3" ai_texting 0 > /dev/null
eq "$(count "$d3" addon_end)|$(stripe_items "$d3")" "0|ai_texting" "the next period is paid with it: Stripe's invoice must still have it, so it waits"
q "update public.renewal_checkouts set period_start = now() - interval '1 minute' where business_id = '$d3'" > /dev/null; subev evt_d3 D3 ai_texting > /dev/null
eq "$(count "$d3" addon_end)" 1 "that period begins: now it comes off"

# ---- 5. counted once on the renewal page -----------------------------------------------------------------------------
live R1 ai_texting extra_user; r1=$BZ
q "update public.subscriptions set metadata = metadata || '{\"collection_method\":\"send_invoice\"}', current_period_end = now() + interval '1 day' where business_id = '$r1'" > /dev/null
PG=$(page "$r1"); TWO=$((AP + $(aprice extra_user)))
eq "$(jq -c '[.other_items[].amount_minor] | add' <<< "$PG")|$(jq -r '.plans[] | select(.tier == "nova") | .choices.monthly.total_minor' <<< "$PG")" "$TWO|$((NOVA + TWO))" "the page lists both once and the total has them once"
eq "$(q "select count(*) from public.zella_renewal_running_addons('$r1', now()) z where not public.zella_renewal_stripe_items('$r1') @> jsonb_build_array(jsonb_build_object('code', z.addon_code, 'source', 'signup'))")|$(jq -r '[.addons[][] | select(.code == "ai_texting")] | length' <<< "$PG")" "0|0" "neither is listed as running beside it, nor offered again"
k=$(rstart "$r1" nova monthly key-ssa-r1 $((NOVA + TWO)))
eq "$(rc "$k" "amount_minor || ':' || other_minor || ':' || jsonb_array_length(addons) || ':' || jsonb_array_length(addon_stops)")" "$((NOVA + TWO)):$TWO:0:0" "the payment has them once, and leaving them out of the choice stops nothing"

# ---- 6. refunded, or over ---------------------------------------------------------------------------------------------
live X1 ai_texting; x1=$BZ
refund() { zf_apply "$1" refund.created "{\"id\":\"re_$1\",\"object\":\"refund\",\"livemode\":false,\"status\":\"succeeded\",\"amount\":$3,\"currency\":\"usd\",\"payment_intent\":\"pi_$2\",\"metadata\":{}}" 2>&1 | tail -1; }
eq "$(refund evt_x1a X1 100)|$(rows "$x1" "$F")" "applied|ai_texting:active:1:true/true:-" "a partial refund changes nothing"
eq "$(refund evt_x1b X1 $((TOTAL[X1] - 100)))|$(count "$x1" addon_end)" "applied|1" "refunded in full: it comes off at Stripe"
sent "$x1" addon_end sub_X1 "{\"items\":$(sitems X1)}" > /dev/null; eq "$(rows "$x1")|$(text_on "$x1")" "ai_texting:stopped:1|false" "and none is left, at once"
live X2 ai_texting; x2=$BZ; seto "$x2" ai_texting 0 > /dev/null
eq "$(zf_apply evt_x2 customer.subscription.deleted '{"id":"sub_X2","object":"subscription","status":"canceled","livemode":false}' | tail -1)|$(rows "$x2")|$(count "$x2" addon_end "status = 'cancelled'")" "applied|ai_texting:stopped:1|1" "the subscription ends: none is left, and what was waiting isn't sent"

if [ "${BEFORE:-0}" != 1 ] && ! zown_now; then   # (a rollback is never run on production now: later files changed the same functions)
  out=$("${P[@]}" -d "$DB" -f "$ZF_REPO/sql/rollback/${M}_rollback.sql" 2>&1); [[ "$out" == *ROLLBACK_IN_USE* ]] && ok "the rollback refuses while one is recorded" || bad "rollback in use: $out"
fi
echo "$fails failed"; [ "$fails" = 0 ]
