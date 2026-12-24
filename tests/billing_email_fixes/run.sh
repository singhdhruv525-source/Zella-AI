#!/bin/bash
# Billing email fixes and the one intent queue (sql/zella_email_intents_one_queue.sql, sql/zella_billing_email_fixes.sql):
# the card fact (brand and last 4 only), dates on the business's own clock in American style, the bank's own reason,
# the bank check (D2), no fallback (D5), pack units (F3), the owner's 100% choice (F2), and the new D8, D9, E14, E15
# and P16; each queued once on a replay; nothing leaves while email_live is off. Rendering: _shared/billingEmails_test.ts.
# Isolated server only (QA-1); fake businesses, people, cards and numbers (SEC-4). Template ZPG_TEMPLATE (zbill_live).
set -u
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zbill_live}
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
. "$REPO/tests/lib/own_state.sh" zella_billing_email_fixes   # applied (sql/MANIFEST): the state before it, then production now
. "$(dirname "$0")/../locations/lib.sh"
. "$REPO/tests/locations/own_now.sh"
loc_build ${ZT_DB:-zbill_emailfix_$$}
loc_people
BA=$(mkbiz 'Test Acme Salons' 'America/Los_Angeles'); BB=$(mkbiz 'Test Other Salon' 'America/Denver'); 
if zown_now; then   # today a zone that isn't one is refused; a business that saved it before that rule still gets its emails
  [[ "$(mkbiz 'Test No Zone Salon' 'Nowhere/Unknown' 2>&1)" == *BAD_TIMEZONE* ]] && ok "a time zone that isn't one is refused (BAD_TIMEZONE)" || bad "bad zone saved"
  BZ=$(mkbiz 'Test No Zone Salon' 'America/Denver'); q "set session_replication_role = replica; update public.businesses set timezone = 'Nowhere/Unknown' where id = '$BZ'" > /dev/null
else BZ=$(mkbiz 'Test No Zone Salon' 'Nowhere/Unknown'); fi
for b in "$BA" "$BB" "$BZ"; do industry "$b" beauty-salon; plan "$b" apex 3 > /dev/null; done
member "$BA" "${U}01" owner > /dev/null; member "$BB" "${U}06" owner > /dev/null; member "$BZ" "${U}11" owner > /dev/null
for f in "${LOC_FILES[@]}" zella_location_number_billing; do apply $f || { bad "needs $f: $(apply_err $f)"; loc_done; exit 1; }; done
# payments are stubbed on in this isolated copy: zella_payments_live answers true for the run and is put back at the
# end; the payments_live flag itself is never switched on (NN-3)
PL_DEF=$(q "select pg_get_functiondef('public.zella_payments_live()'::regprocedure)")
q "create or replace function public.zella_payments_live() returns boolean language sql stable security definer set search_path = public as \$\$ select true \$\$" > /dev/null
stripe_setup() { # business n
  local plan_id; plan_id=$(q "select id from public.business_plans where business_id = '$1' order by version desc limit 1")
  q "select public.zella_stripe_link_add('cus_$2', 'customer', '$1', false); select public.zella_stripe_link_add('sub_$2', 'subscription', '$1', false, 'checkout', null, null);
     select public.zella_stripe_link_add('price_$2', 'price', '$1', false, 'plan_price', '$plan_id', 109900);
     insert into public.subscriptions (business_id, status, billing_interval, provider, external_subscription_id, current_period_start, current_period_end, metadata)
     values ('$1', 'active', 'monthly', 'stripe', 'sub_$2', now() - interval '10 days', now() + interval '20 days', '{\"stripe_item\":\"si_$2\",\"stripe_price\":\"price_$2\"}');
     select public.zella_billing_open_period('$1', now())" > /dev/null
}
stripe_setup "$BA" A; stripe_setup "$BB" B; stripe_setup "$BZ" Z
evt() { # event id, type, object json
  local oid otype id
  oid=$(echo "$3" | python3 -c "import json,sys; print(json.load(sys.stdin)['id'])"); otype=$(echo "$3" | python3 -c "import json,sys; print(json.load(sys.stdin)['object'])")
  q "select public.zella_stripe_event_store(jsonb_build_object('id', '$1', 'type', '$2', 'livemode', false, 'created', extract(epoch from now())::bigint, 'data', jsonb_build_object('object', jsonb_build_object('id', '$oid', 'object', '$otype'))), false)" > /dev/null
  id=$(q "select id from public.billing_events where external_event_id = '$1'")
  q "update public.billing_events set next_attempt_at = now() where id = '$id'" > /dev/null
  q "select public.zella_stripe_apply_event('$id', \$j\$$3\$j\$::jsonb, false)"
}
inv() { # id status reason total paid sub [decline] [next attempt]
  python3 - "$@" <<'PY'
import json, sys, time
i, st, reason, total, paid, sub = sys.argv[1:7]; decline = sys.argv[7] if len(sys.argv) > 7 else ""; nxt = sys.argv[8] if len(sys.argv) > 8 else ""
start = int(time.time()) - 86400 if reason == "subscription_cycle" and st == "paid" else int(time.time()) + 20 * 86400
o = {"id": i, "object": "invoice", "status": st, "currency": "usd", "amount_paid": int(paid), "amount_due": int(total), "total": int(total), "number": "ZV " + i,
  "customer": "cus_" + sub, "billing_reason": reason, "livemode": False, "payment_intent": "pi_" + i, "next_payment_attempt": int(nxt) if nxt else None,
  "period_start": start, "period_end": start + 2592000,
  "parent": {"subscription_details": {"subscription": "sub_" + sub}},
  "lines": {"data": [{"amount": int(total), "quantity": 1, "description": "Apex plan", "pricing": {"price_details": {"price": "price_" + sub}}, "period": {"start": start, "end": start + 2592000}}], "has_more": False}}
if decline: o["zella_last_payment_error"] = {"code": "card_declined", "decline_code": decline}
import os
if os.environ.get("PDF"): o["invoice_pdf"] = os.environ["PDF"]
print(json.dumps(o))
PY
}
n() { q "select count(*) from public.billing_email_intents where code = '$1'${2:+ and business_id = '$2'}"; }
fact() { q "select data ->> '$2' from public.billing_email_intents where code = '$1'${3:+ and business_id = '$3'} order by created_at desc limit 1"; }
la() { q "select to_char(${1:-now()} at time zone 'America/Los_Angeles', 'Mon FMDD, YYYY')"; }

# ---- the one queue: a billing intent is claimed exactly as before (owners, no role, mandatory)
apply zella_email_intents_one_queue && ok "the one intent queue applies" || { bad "one queue: $(apply_err zella_email_intents_one_queue)"; loc_done; exit 1; }
q "select public.zella_billing_email('$BB', 'C4', 'in_probe', '1', '{\"invoice\":\"ZV 1\"}')" > /dev/null
C=$(srv "select (select string_agg(k, ',' order by k) from jsonb_object_keys(c.recipients -> 0) k) || '|' || c.mandatory || '|' || (c.recipients -> 0 ->> 'email' like 'person6@%') from public.zella_billing_email_claim(100) c where c.dedupe_key = 'email:C4:in_probe:1'")
[ "$C" = "email,owner,user_id|true|true" ] && ok "a billing intent is claimed for the business's owners with the same facts, and stays mandatory" || bad "claim shape $C"
q "update public.billing_email_intents set status = 'queued' where dedupe_key = 'email:C4:in_probe:1'" > /dev/null

# ---- apply, again, rollback, again
apply_cycle zella_billing_email_fixes

# ---- 1. the card: brand and last 4 only, from the subscription Stripe sent with its payment method (NN-9)
[ "$(evt evt_s1 customer.subscription.updated '{"id":"sub_A","object":"subscription","status":"active","livemode":false,"items":{"data":[{"id":"si_A","price":{"id":"price_A"}}]},"default_payment_method":{"id":"pm_1","object":"payment_method","card":{"brand":"visa","last4":"4242","exp_month":12,"exp_year":2030,"fingerprint":"fp_test"}}}')" = applied ] \
  && [ "$(q "select concat_ws(',', metadata ->> 'card_brand', metadata ->> 'card_last4', metadata ? 'exp_month', metadata::text like '%fp_test%') from public.subscriptions where business_id = '$BA'")" = "visa,4242,f,f" ] \
  && ok "only the brand and the last 4 digits are kept" || bad "card capture"
[ "$(evt evt_p1 invoice.paid "$(inv in_A1 paid subscription_cycle 109900 109900 A)")" = applied ] || bad "paid A: $(q "select error from public.billing_events where external_event_id = 'evt_p1'")"
[ "$(fact C3 card "$BA")/$(fact C3 cardBrand "$BA")/$(fact C3 hasCard "$BA")" = "4242/Visa/true" ] && ok "C3 now carries the card (it was always held before: no card fact)" || bad "C3 card $(fact C3 card "$BA")"
evt evt_p2 invoice.paid "$(inv in_B1 paid subscription_cycle 109900 109900 B)" > /dev/null
[ "$(fact C3 hasCard "$BB")/$(q "select data ? 'card' from public.billing_email_intents where code = 'C3' and business_id = '$BB'")" = "false/f" ] \
  && ok "with no card known: hasCard false and no card at all (the email uses its no card wording)" || bad "no card"

# ---- 2. dates on the business's own clock, American style (AA21, AA27)
[ "$(fact C3 date "$BA")" = "$(la)" ] && ok "the paid date is Acme's own date: $(la)" || bad "date $(fact C3 date "$BA")"
YEAR=; zown_now && YEAR=", YYYY"   # today a period over the new year names both years
PTXT=$(q "select to_char(period_start at time zone 'America/Los_Angeles', 'Mon FMDD' || case when extract(year from period_start at time zone 'America/Los_Angeles') <> extract(year from period_end at time zone 'America/Los_Angeles') then '$YEAR' else '' end) || ' to ' || to_char(period_end at time zone 'America/Los_Angeles', 'Mon FMDD, YYYY') from public.billing_invoices where stripe_invoice_id = 'in_A1'")
[ "$(fact C3 period "$BA")" = "$PTXT" ] && ! grep -q UTC <<< "$(fact C3 period "$BA")" && ok "and the period too: $PTXT" || bad "period $(fact C3 period "$BA")"
evt evt_p3 invoice.paid "$(inv in_Z1 paid subscription_cycle 109900 109900 Z)" > /dev/null
if ! zown_now; then
[ "$(q "select (data ? 'date') || ',' || (data ? 'period') from public.billing_email_intents where code = 'C3' and business_id = '$BZ'")" = "false,false" ] \
  && ok "a business with no known zone gets no date at all (held for a person, never UTC)" || bad "no zone: $(q "select data from public.billing_email_intents where code = 'C3' and business_id = '$BZ'")"
else   # since sql/zella_business_clock.sql a zone Postgres doesn't know means the platform's default clock (New York), never UTC
  NY=$(q "select to_char(now() at time zone 'America/New_York', 'Mon FMDD, YYYY')")
  [ "$(fact C3 date "$BZ")" = "$NY" ] && ! grep -q UTC <<< "$(fact C3 period "$BZ")" && ok "a business with no known zone gets New York's date ($NY), never UTC" || bad "no zone $(fact C3 date "$BZ")"
fi

# ---- 3. the bank's reason, the retry date, the bank check
NEXT=$(( $(date +%s) + 3 * 86400 ))
[ "$(evt evt_f1 invoice.payment_failed "$(inv in_A2 open subscription_cycle 109900 0 A insufficient_funds $NEXT)")" = applied ] || bad "failed A"
[ "$(fact D1 reason "$BA")" = "Your bank said there was not enough money available." ] && [ "$(fact D1 retryDate "$BA")" = "$(la "to_timestamp($NEXT)")" ] \
  && ok "D1 gives the bank's own reason and Stripe's next try on Acme's clock" || bad "D1 $(fact D1 reason "$BA") $(fact D1 retryDate "$BA")"
evt evt_f2 invoice.payment_failed "$(inv in_B2 open subscription_cycle 109900 0 B)" > /dev/null
[ "$(fact D1 reason "$BB")/$(fact D1 retryDate "$BB")" = "Your bank didn't say why./" ] && ok "no decline code: \"Your bank didn't say why.\" and no retry date" || bad "D1 B $(fact D1 reason "$BB")"
evt evt_f1 invoice.payment_failed "$(inv in_A2 open subscription_cycle 109900 0 A insufficient_funds $NEXT)" > /dev/null
[ "$(n D1 "$BA")" = 1 ] && ok "a replayed event queues D1 once" || bad "D1 replay"
[ "$(evt evt_f3 invoice.payment_action_required "$(inv in_A3 open subscription_update 5000 0 A)")" = applied ] && [ "$(n D2 "$BA")/$(q "select count(*) from public.billing_email_intents where code = 'D1' and dedupe_key like '%in_A3%'")" = "1/0" ] \
  && ok "an unfinished bank check sends D2 (confirm with your bank), not D1" || bad "D2 $(n D2 "$BA")"
# the bank asks for a check on an invoice already marked failed: its status stays payment_failed, D2 still goes once
[ "$(evt evt_f4 invoice.payment_action_required "$(inv in_A2 open subscription_cycle 109900 0 A)")" = applied ] \
  && [ "$(q "select count(*) from public.billing_email_intents where code = 'D2' and dedupe_key like '%in_A2%'")" = 1 ] \
  && [ "$(evt evt_f5 invoice.payment_action_required "$(inv in_A2 open subscription_cycle 109900 0 A)")" = applied ] \
  && [ "$(q "select count(*) from public.billing_email_intents where code = 'D2' and dedupe_key like '%in_A2%'")/$(n D1 "$BA")" = "1/1" ] \
  && ok "a bank check on an invoice already failed still sends D2, once, and no second D1" || bad "D2 after D1 $(q "select count(*) from public.billing_email_intents where code = 'D2' and dedupe_key like '%in_A2%'")"

# ---- 3b. C1 links Stripe's own PDF of this invoice, only when Stripe gave one (https)
evt evt_c1 invoice.finalized "$(PDF=https://pay.stripe.com/invoice/acct_x/in_C1/pdf inv in_C1 open subscription_cycle 109900 0 A)" > /dev/null
evt evt_c2 invoice.finalized "$(PDF=http://insecure.example.com/x.pdf inv in_C2 open subscription_cycle 109900 0 B)" > /dev/null
[ "$(q "select coalesce(data ->> 'pdfUrl', '-') from public.billing_email_intents where code = 'C1' and dedupe_key like '%in_C1%'")/$(q "select coalesce(data ->> 'pdfUrl', '-') from public.billing_email_intents where code = 'C1' and dedupe_key like '%in_C2%'")" \
  = "https://pay.stripe.com/invoice/acct_x/in_C1/pdf/-" ] && ok "C1 carries this invoice's own PDF link from Stripe, never an insecure one" || bad "C1 pdf $(q "select string_agg(data::text, ' | ') from public.billing_email_intents where code = 'C1'")"

# ---- 4. D5 with no fallback number
# a business that was live before a fallback number was required (sql/zella_fallback_number_required.sql never checks one that is there)
q "begin; set local session_replication_role = replica; delete from public.ai_agent_configs where business_id = '$BB'; delete from public.ai_agents where business_id = '$BB'; commit" > /dev/null
q "update public.subscriptions set status = 'paused_nonpayment' where business_id = '$BB'" > /dev/null
[ "$(n D5 "$BB")/$(fact D5 hasFallback "$BB")" = "1/false" ] && ok "D5 with no fallback number: hasFallback false, so it is sent with its own wording, not held" || bad "D5 $(fact D5 hasFallback "$BB")"

# ---- 5. packs name their own unit; one Zella Voice adds says so (F3)
PER=$(q "select id from public.billing_periods where business_id = '$BA' order by period_start desc limit 1")
q "insert into public.pack_purchases (business_id, pack_code, resource, quantity, price_cents, status, source, reason, period_id, idempotency_key) values
   ('$BA', 'texts_1000', 'texts', 1000, 3400, 'pending', 'owner_purchase', 'Bought texts', '$PER', 'pack-texts-1'),
   ('$BA', 'minutes_100', 'minutes', 100, 0, 'pending', 'admin_grant', 'Free minutes from Zella Voice', '$PER', 'pack-grant-1');
   update public.pack_purchases set status = 'granted' where business_id = '$BA'" > /dev/null
[ "$(q "select string_agg((data ->> 'packQuantity') || ' ' || (data ->> 'packUnit') || ' by ' || (data ->> 'addedBy'), ',' order by data ->> 'packUnit' desc) from public.billing_email_intents where code = 'F3'")" = "1,000 texts by you,100 minutes by Zella Voice" ] \
  && ok "F3: a texts pack says texts, and Zella Voice's grant says who added it" || bad "F3"

# ---- 6. F2 follows the owner's own choice at 100%
q "insert into public.business_usage_preferences (business_id, overage_mode, fallback) values ('$BA', 'stop', 'voicemail_only') on conflict (business_id) do update set overage_mode = 'stop', fallback = 'voicemail_only';
   insert into public.usage_threshold_events (business_id, threshold_key, period_key, event_type, usage_minutes, limit_minutes, resource) values ('$BA', 'minutes:pct:100', 'p1', 'threshold', 100, 100, 'minutes')" > /dev/null 2>&1
[ "$(fact F2 overageMode "$BA")/$(fact F2 fallbackChoice "$BA")" = "stop/voicemail_only" ] && ok "F2 carries the owner's choice (stop, voicemail), so it never quotes pay as you go words" || bad "F2 $(fact F2 overageMode "$BA")"

# ---- 7. suspended and active again for payment (D8, D9)
# (a business comes back only with a fallback number, so it has one again)
q "with a as (insert into public.ai_agents (business_id, name, is_default, agent_type) values ('$BB', 'Receptionist', true, 'receptionist') returning id)
   insert into public.ai_agent_configs (agent_id, business_id, escalation_rules) select id, '$BB', '{\"fallback_number\": \"+12125550186\"}'::jsonb from a" > /dev/null || bad "receptionist"
q "update public.businesses set suspended_at = now(), suspension_reason = 'Payment overdue' where id = '$BB'" > /dev/null
q "update public.businesses set suspended_at = null, suspension_reason = null where id = '$BB'" > /dev/null
[ "$(n D8 "$BB")/$(n D9 "$BB")/$(fact D8 date "$BB")" = "1/1/$(q "select to_char(now() at time zone 'America/Denver', 'Mon FMDD, YYYY')")" ] && ok "D8 and D9: suspended for payment and active again, once each, on the business's clock" || bad "D8/D9"
q "update public.businesses set suspended_at = now(), suspension_reason = 'Account deletion' where id = '$BA'; update public.businesses set suspended_at = null, suspension_reason = null where id = '$BA'" > /dev/null
[ "$(n D8 "$BA")/$(n D9 "$BA")" = "0/0" ] && ok "a suspension for another reason sends neither" || bad "other suspension"

# ---- 8. a plan changed by Zella Voice (E14), a discount (E15)
plan "$BA" apex 3 > /dev/null
[ "$(n E14 "$BA")/$(fact E14 oldValue "$BA")/$(fact E14 priceDate "$BA")" = "1/\$1,099.00 a month/$(la)" ] && ok "E14: a new plan version for a paying business, before and after, from Acme's date" || bad "E14 $(fact E14 oldValue "$BA") $(fact E14 priceDate "$BA")"
BN=$(mkbiz 'Test New Salon' 'America/Chicago'); plan "$BN" apex 3 > /dev/null; plan "$BN" apex 3 > /dev/null
[ "$(n E14 "$BN")" = 0 ] && ok "no E14 for a business still in setup (no subscription)" || bad "E14 setup"
q "insert into public.business_plan_discounts (business_id, percent_bp, entered_by, idempotency_key) values ('$BA', 1500, '${U}07', 'discount-key-0001')" > /dev/null
[ "$(n E15 "$BA")/$(fact E15 percent "$BA")" = "1/15%" ] && ok "E15: the discount on the plan fee" || bad "E15 $(fact E15 percent "$BA")"

# ---- 9. a number order declined (P16)
OID=$(q "insert into public.number_orders (kind, e164, business_id, idempotency_key, requested_by, request_reason) values ('purchase', '+15555550199', '$BA', gen_random_uuid(), '${U}09', 'New line') returning id" | head -1)
q "update public.number_orders set status = 'rejected' where id = '$OID'" > /dev/null
[ "$(n P16 "$BA")/$(fact P16 phone "$BA")" = "1/(555) 555 0199" ] && [ "$(q "select string_agg(p ->> 'user_id', ',') from public.billing_email_intents i, jsonb_array_elements(i.people) p where i.code = 'P16'")" = "${U}01" ] \
  && ok "P16: a declined number order reaches the business's owner (P11 promised a follow up)" || bad "P16"

# ---- 10. nothing leaves while email_live is off; server only
srv "select public.zella_queue_platform_email('$BA', 'D8', 'email:D8:test:${U}01', 'person1@locations.test', 'Suspended', '<p>x</p>', 'x', true, '${U}01', '{}')" > /dev/null
q "update public.platform_settings set value = 'false' where key = 'email_live'" > /dev/null
[ "$(srv "select count(*) from public.zella_claim_platform_emails(20)")/$(q "select status from public.platform_emails where dedupe_key = 'email:D8:test:${U}01'")" = "0/dry_run" ] \
  && ok "with email_live off nothing is handed to the provider (NN-3)" || bad "email_live"
[ -n "$(as "${U}01" "select public.zella_decline_words('expired_card')" | grep -i 'permission denied')" ] && ok "signed in users can't run the email functions" || bad "grants"
q "$PL_DEF" > /dev/null
[ "$(q "select coalesce((select value::text from public.platform_settings where key = 'payments_live'), 'unset')")" != true ] && [ "$(q "select public.zella_payments_live()")" = f ] \
  && ok "the test never switches payments_live on (the lookup was stubbed and is put back)" || bad "payments_live"
loc_done
