#!/bin/bash
# A claimed offer is confirmed only by the plan invoice that carried it (sql/zella_offer_payment_confirm.sql; owner
# controls audit for Offers, Must 2; NN-11, BIZ-5). Before: any succeeded payment of the business (a minute pack too)
# marked every pending claim "confirmed" with a discount worked out from the shared plan's dollar price, although no
# charge carried it. After: only a payment from a plan invoice (billing reason subscription_create, _cycle or _update)
# that names its Stripe invoice (metadata stripe_invoice), that claim (metadata offer_redemption_id) and the discount taken off it (metadata discount_minor > 0)
# confirms that one claim, with that amount. Nothing writes those fields yet, so every claim stays pending: recorded,
# not applied to a charge. Refunds still reverse the claim their payment confirmed.
# Isolated server only (tests/lib/build_live.sh); never production (QA-1). Fake data only (SEC-4); nothing calls Stripe.
set -u
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${ZT_DB:-zpobe_$$}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "${ZPG_HOST:-/var/lib/postgresql/zella-sec}" "${ZPG_PORT:-55433}" "$DB" || exit 1   # its own database: never another server's, never the shared template
. "$REPO/tests/lib/own_state.sh" zella_offer_payment_confirm   # applied (sql/MANIFEST): the state before it, then production now
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d postgres -qc "drop database if exists $DB" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" $DB ${zown_until:+--until "$zown_until"} || exit 1
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d $DB)
q() { "${P[@]}" -c "$1"; }
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
F="$REPO/sql/zella_offer_payment_confirm.sql"; RB="$REPO/sql/rollback/zella_offer_payment_confirm_rollback.sql"
fp() { q "select md5(pg_get_functiondef('public.zella_offer_on_payment()'::regprocedure)) || ':' || (select count(*) from public.zella_function_archive where migration = 'zella_offer_payment_confirm')"; }

mk() { q "insert into public.businesses (name, onboarding_status) values ('$1', 'active') returning id" | head -1; }
BA=$(mk 'Test Pay Alpha'); BB=$(mk 'Test Pay Beta')
OF=$(q "insert into public.offers (name, status, discount_kind, percent_off_bp, starts_at, ends_at, channels, max_per_business)
        values ('Fake ten off', 'active', 'percent', 1000, now() - interval '1 day', now() + interval '30 days', array['dashboard','sales'], 5) returning id" | head -1)
claim() { q "insert into public.offer_redemptions (offer_id, business_id, status, source, idempotency_key, terms, hold_until)
             select '$OF', '$1', 'pending', 'admin', 'test-pay-' || gen_random_uuid(), public.zella_offer_terms(o), now() + interval '14 days'
               from public.offers o where o.id = '$OF' returning id" | head -1; }
# pay <business> <metadata>: prints the new payment's id; a failed insert prints nothing and returns psql's failure
pay() { local out; out=$(q "insert into public.payments (business_id, amount, amount_minor, currency, status, provider, external_payment_id, paid_at, metadata)
           values ('$1', 10, 1000, 'usd', 'succeeded', 'stripe', 'pi_test_' || gen_random_uuid(), now(), '$2'::jsonb) returning id") || return 1
  out=${out%%$'\n'*}; [[ $out =~ ^[0-9a-f-]{36}$ ]] || return 1; echo "$out"; }
st() { q "select status || ':' || coalesce(discount_cents::text, '-') || ':' || coalesce(payment_id::text, '-') from public.offer_redemptions where id = '$1'"; }

# ---- without the fix: a pack payment confirms every pending claim (the defect this file removes; proves the test bites)
R0=$(claim "$BA"); pay "$BA" '{"kind": "pack", "purchase_id": "00000000-0000-0000-0000-000000000001"}' > /dev/null
if ! zown_now; then
[ "$(st "$R0" | cut -d: -f1)" = confirmed ] && ok "before the fix a minute-pack payment confirms a pending claim (the defect)" || bad "the defect is not reproduced: $(st "$R0")"
fi

ORIG=$(fp)
if ! zown_now; then
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" != "$ORIG" ] && ok "applies" || { bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"; echo "$fails failed"; exit 1; }
NEW=$(fp)
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" = "$NEW" ] && ok "applies again with no change (DB-2)" || bad "second apply"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fp)" = "$ORIG" ] && ok "rollback restores the function exactly and clears its archive (DB-4)" || bad "rollback: $(fp)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && [ "$(fp)" = "$ORIG" ] && ok "rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(fp)" = "$NEW" ] && ok "applies again after the rollback, to the same state" || bad "re-apply"
fi

# ---- after the fix
R1=$(claim "$BA"); R2=$(claim "$BA"); RB1=$(claim "$BB")
N1=$(pay "$BA" '{"kind": "pack", "purchase_id": "00000000-0000-0000-0000-000000000001"}')
[ -n "$N1" ] && [ "$(st "$R1")" = "pending:-:-" ] && ok "a minute-pack payment no longer confirms a claim" || bad "pack payment: $(st "$R1")"
N2=$(pay "$BA" '{"stripe_invoice": "in_test_1", "billing_reason": "subscription_cycle", "bound": true}')
[ -n "$N2" ] && [ "$(st "$R1")" = "pending:-:-" ] && ok "a plan invoice that carried no discount doesn't confirm a claim (nothing reaches Stripe today)" || bad "plain plan invoice: $(st "$R1")"
N2=$(pay "$BA" "{\"stripe_invoice\": \"in_test_2\", \"billing_reason\": \"manual\", \"offer_redemption_id\": \"$R1\", \"discount_minor\": 2390}")
[ -n "$N2" ] && [ "$(st "$R1")" = "pending:-:-" ] && ok "a payment that isn't a plan invoice doesn't confirm, even naming the claim" || bad "manual invoice: $(st "$R1")"
N3=$(pay "$BA" "{\"stripe_invoice\": \"in_test_3\", \"billing_reason\": \"subscription_cycle\", \"offer_redemption_id\": \"$R1\", \"discount_minor\": 0}")
[ -n "$N3" ] && [ "$(st "$R1")" = "pending:-:-" ] && ok "a plan invoice with no discount taken off doesn't confirm" || bad "zero discount: $(st "$R1")"
N4=$(pay "$BB" "{\"stripe_invoice\": \"in_test_4\", \"billing_reason\": \"subscription_cycle\", \"offer_redemption_id\": \"$R1\", \"discount_minor\": 2390}")
[ -n "$N4" ] && [ "$(st "$R1")" = "pending:-:-" ] && ok "cross-business: another business's invoice naming this claim confirms nothing (TEN-3)" || bad "cross-business: $(st "$R1")"
[ "$(st "$RB1")" = "pending:-:-" ] && ok "cross-business: and that business's own claim isn't confirmed by an invoice that names another claim" || bad "beta claim: $(st "$RB1")"
N6=$(pay "$BA" "{\"billing_reason\": \"subscription_cycle\", \"offer_redemption_id\": \"$R1\", \"discount_minor\": 2390}")
[ -n "$N6" ] && [ "$(st "$R1")" = "pending:-:-" ] && ok "a plan invoice naming the claim and its discount but no invoice reference doesn't confirm" || bad "no invoice ref: $(st "$R1")"
N7=$(pay "$BA" "{\"stripe_invoice\": \"\", \"billing_reason\": \"subscription_cycle\", \"offer_redemption_id\": \"$R1\", \"discount_minor\": 2390}")
[ -n "$N7" ] && [ "$(st "$R1")" = "pending:-:-" ] && ok "an empty invoice reference doesn't confirm either" || bad "empty invoice ref: $(st "$R1")"
PAY=$(pay "$BA" "{\"stripe_invoice\": \"in_test_5\", \"billing_reason\": \"subscription_cycle\", \"offer_redemption_id\": \"$R1\", \"discount_minor\": 2390}")
[ "$(st "$R1")" = "confirmed:2390:$PAY" ] && ok "the plan invoice that carried the claim confirms it, with the discount the invoice took off" || bad "matching invoice: $(st "$R1")"
[ "$(st "$R2")" = "pending:-:-" ] && ok "only the named claim is confirmed, never every pending claim of the business" || bad "other claim: $(st "$R2")"
[ "$(q "select count(*) from public.offer_events where kind = 'claim_confirmed' and detail ->> 'redemption_id' = '$R1' and detail ->> 'stripe_invoice' = 'in_test_5'")" = 1 ] \
  && ok "the confirmation is recorded once, with the invoice" || bad "confirm event"
REP=$(q "update public.payments set metadata = metadata || '{\"note\": \"x\"}', status = 'succeeded' where id = '$PAY' returning id" 2>&1)
[ -n "$PAY" ] && [ "$REP" = "$PAY" ] && [ "$(q "select count(*) from public.offer_events where kind = 'claim_confirmed' and detail ->> 'redemption_id' = '$R1'")" = 1 ] \
  && ok "a repeat of the same payment is accepted and changes nothing (AUT-3)" || bad "repeat: $REP"
q "update public.payments set status = 'refunded' where id = '$PAY'" > /dev/null
[ "$(st "$R1" | cut -d: -f1)" = reversed ] && ok "refunding that payment still reverses the claim it confirmed" || bad "refund: $(st "$R1")"
if ! zown_now; then
[ "$(st "$R0" | cut -d: -f1)" = confirmed ] && ok "a claim confirmed before the fix is left as it was (no data rewritten, DB-5)" || bad "old claim changed"
fi

# ---- version guard (DB-3): a function that isn't production's or this file's is refused, nothing changes
if ! zown_now; then
"${P[@]}" -f "$RB" > /dev/null 2>&1
q "create or replace function public.zella_offer_on_payment() returns trigger language plpgsql security definer set search_path = public as \$\$ begin return new; end \$\$" > /dev/null
DRIFT=$(fp)
out=$("${P[@]}" -f "$F" 2>&1); grep -q VERSION_MISMATCH <<< "$out" && [ "$(fp)" = "$DRIFT" ] && ok "refuses a version it wasn't written for and changes nothing" || bad "guard: $out"
out=$("${P[@]}" -f "$RB" 2>&1); [ "$(fp)" = "$DRIFT" ] && ok "the rollback leaves a version it didn't make alone" || bad "rollback on drift: $out"
fi

echo "$passes passed, $fails failed"
[ "$fails" = 0 ]
