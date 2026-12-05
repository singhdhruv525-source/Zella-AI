#!/bin/bash
# Billing emails say what Stripe will really do (owner decision D-136, 5 Dec 2026; NN-11, BIZ-5, ARC-7):
# sql/zella_billing_email_autopay.sql gives every billing email autoPayOn from the Stripe subscription's own
# collection_method (send_invoice = automatic payment off), so C1 (the invoice), B1 (renewal soon) and A3 (trial ending)
# never promise a card charge to a business that pays its invoices itself.
# Checks: before the file, an auto-pay-off business with a card on file gets C1 with no autoPayOn (the defect: it says
# "Automatic payment is on ... We'll charge your card"); refuses repeatable read; applies, twice; C1, B1 and A3 carry
# autoPayOn false for auto-pay off and true for auto-pay on (and for a subscription Stripe has not reported a mode for,
# which Checkout always charges automatically); no Stripe subscription: no autoPayOn at all; an email's own autoPayOn
# (H1, the owner's switch) still wins; drift refused; rollback restores the state before exactly, twice; applies again.
# Rendering of the wordings: _shared/billingEmails_test.ts. Isolated server only (QA-1); fake businesses and cards (SEC-4).
# No Stripe call; nothing is sent (email_live is never switched on, NN-3).
set -u
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zpb_bill_tpl}
. "$(dirname "$0")/../locations/lib.sh"
loc_build ${ZT_DB:-zpb_email_autopay}
loc_people
BA=$(mkbiz 'Test Invoice Salon' 'America/Los_Angeles'); BB=$(mkbiz 'Test Card Salon' 'America/Denver')
BC=$(mkbiz 'Test Unreported Salon' 'America/Chicago'); BN=$(mkbiz 'Test No Stripe Salon' 'America/Chicago')
for b in "$BA" "$BB" "$BC" "$BN"; do industry "$b" beauty-salon; plan "$b" apex 3 > /dev/null; done
for f in "${LOC_FILES[@]}" zella_location_number_billing zella_email_intents_one_queue zella_billing_email_fixes; do
  apply $f || { bad "needs $f: $(apply_err $f)"; loc_done; exit 1; }
done
# payments are stubbed on in this isolated copy only; the payments_live flag itself is never switched on (NN-3)
q "create or replace function public.zella_payments_live() returns boolean language sql stable security definer set search_path = public as \$\$ select true \$\$" > /dev/null
sub() { # business, status, collection_method ('' = not reported), period end (interval from now)
  local cm=''; [ -n "$3" ] && cm=",\"collection_method\":\"$3\""
  q "insert into public.subscriptions (business_id, status, billing_interval, provider, external_subscription_id, current_period_start, current_period_end, trial_end_at, metadata)
     values ('$1', '$2', 'monthly', 'stripe', 'sub_$1', now() - interval '28 days', now() + interval '$4', case when '$2' = 'trial' then now() + interval '$4' end,
             '{\"card_last4\":\"4242\",\"card_brand\":\"visa\"$cm}')" > /dev/null
}
sub "$BA" active send_invoice '2 days'; sub "$BB" active charge_automatically '2 days'; sub "$BC" active '' '2 days'
invoice() { # business, invoice id: an issued plan invoice (C1 is queued when it is recorded open)
  q "insert into public.billing_invoices (business_id, stripe_invoice_id, kind, status, number, total_minor, amount_due_minor, period_start, period_end, livemode, lines)
     values ('$1', '$2', 'renewal', 'open', 'ZV $2', 109900, 109900, now(), now() + interval '30 days', false, '[{\"description\":\"Apex plan\",\"amount\":109900}]')" > /dev/null
}
fact() { q "select coalesce(data ->> '$2', 'absent') from public.billing_email_intents where code = '$1' and business_id = '$3' order by created_at desc limit 1"; }
F=$REPO/sql/zella_billing_email_autopay.sql; RB=$REPO/sql/rollback/zella_billing_email_autopay_rollback.sql
md() { q "select md5(pg_get_functiondef('public.zella_billing_email_common(uuid)'::regprocedure))"; }

# ---- before: the defect
invoice "$BA" in_before
[ "$(fact C1 hasCard "$BA")|$(fact C1 autoPayOn "$BA")" = "true|absent" ] \
  && ok "before: an auto-pay-off business with a card gets C1 without autoPayOn (it would promise a card charge)" || bad "before: $(fact C1 autoPayOn "$BA")"
[ -f "$F" ] || { bad "sql/zella_billing_email_autopay.sql does not exist yet"; loc_done; exit 1; }
BEFORE=$(snapshot); M0=$(md)

# ---- apply
[[ "$("${P[@]}" -c "set default_transaction_isolation = 'repeatable read'" -f "$F" 2>&1)" == *ISOLATION_REQUIRED* ]] && [ "$(md)" = "$M0" ] \
  && ok "refuses to run at repeatable read, changing nothing" || bad "isolation"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md)" != "$M0" ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; loc_done; exit 1; }
M1=$(md); AFTER=$(snapshot)
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md)" = "$M1" ] && [ "$(snapshot)" = "$AFTER" ] && ok "applies again, changing nothing (DB-2)" || bad "second apply"

# ---- C1: the invoice
invoice "$BA" in_a1; invoice "$BB" in_b1; invoice "$BC" in_c1; invoice "$BN" in_n1
[ "$(fact C1 autoPayOn "$BA")" = false ] && ok "C1: automatic payment off (send_invoice) says autoPayOn false" || bad "C1 A $(fact C1 autoPayOn "$BA")"
[ "$(fact C1 autoPayOn "$BB")" = true ] && ok "C1: automatic payment on (charge_automatically) says autoPayOn true" || bad "C1 B $(fact C1 autoPayOn "$BB")"
[ "$(fact C1 autoPayOn "$BC")" = true ] && ok "C1: a mode Stripe hasn't reported yet is on (Checkout charges automatically)" || bad "C1 C $(fact C1 autoPayOn "$BC")"
[ "$(fact C1 autoPayOn "$BN")" = absent ] && ok "C1: no Stripe subscription, no autoPayOn (never a guess)" || bad "C1 N $(fact C1 autoPayOn "$BN")"
[ "$(fact C1 hasCard "$BA")|$(fact C1 card "$BA")" = "true|4242" ] && ok "C1 keeps the card facts (brand and last 4 only)" || bad "C1 card"

# ---- B1: renewal soon (the sweep, 3 days before)
q "select public.zella_billing_email_sweep()" > /dev/null
[ "$(fact B1 autoPayOn "$BA")|$(fact B1 autoPayOn "$BB")" = "false|true" ] && ok "B1: renewal notice carries autoPayOn from the subscription (off, on)" \
  || bad "B1 $(fact B1 autoPayOn "$BA")|$(fact B1 autoPayOn "$BB")"

# ---- A3: trial ending
q "update public.subscriptions set status = 'trial' , trial_end_at = now() + interval '2 days' where business_id in ('$BA', '$BB')" > /dev/null
q "select public.zella_billing_email_sweep()" > /dev/null
[ "$(fact A3 autoPayOn "$BA")|$(fact A3 autoPayOn "$BB")" = "false|true" ] && ok "A3: trial ending carries autoPayOn from the subscription (off, on)" \
  || bad "A3 $(fact A3 autoPayOn "$BA")|$(fact A3 autoPayOn "$BB")"

# ---- an email's own value wins (H1 reports the owner's switch as it was asked)
q "select public.zella_billing_email('$BA', 'H1', 'probe', '1', '{\"autoPayOn\": true}')" > /dev/null
[ "$(fact H1 autoPayOn "$BA")" = true ] && ok "an email's own autoPayOn still wins over the subscription's (H1)" || bad "H1 $(fact H1 autoPayOn "$BA")"

# ---- drift and rollback
q "begin; create or replace function public.zella_billing_email_common(p_business_id uuid) returns jsonb language sql stable as \$\$ select '{}'::jsonb \$\$; commit" > /dev/null
D1=$(md)
[[ "$("${P[@]}" -f "$F" 2>&1)" == *VERSION_MISMATCH* ]] && [ "$(md)" = "$D1" ] && ok "a drifted version is refused, nothing changed (DB-3)" || bad "drift apply"
[[ "$("${P[@]}" -f "$RB" 2>&1)" == *ROLLBACK_DRIFT* ]] && [ "$(md)" = "$D1" ] && ok "rollback refuses a drifted version, nothing changed" || bad "drift rollback"
# put the version before back from this file's archive, then this file's version over it
q "$(q "select definition from public.zella_function_archive where migration = 'zella_billing_email_autopay' and signature = 'public.zella_billing_email_common(uuid)'")" > /dev/null
[ "$(md)" = "$M0" ] && "${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md)" = "$M1" ] && ok "(set up) the archived version and then this file's version back" || bad "restore setup $(md)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(md)" = "$M0" ] && [ "$(snapshot)" = "$BEFORE" ] && ok "rollback restores the state before exactly (DB-4)" || bad "rollback $(rollback_err zella_billing_email_autopay)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(snapshot)" = "$BEFORE" ] && ok "rollback again changes nothing" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(md)" = "$M1" ] && ok "applies again after the rollback" || bad "reapply"
loc_done
