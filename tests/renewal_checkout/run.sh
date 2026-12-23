#!/usr/bin/env bash
# The prepaid renewal checkout, server side, part 1 (owner decisions D-217, D-218, D-219; owner, 20 Dec 2026; D-318
# draft), sql/zella_renewal_checkout.sql. BEFORE=1 runs the same checks with a file that changes nothing, to show they
# fail without it.
# Checks: the window (early renewal from 7 days before with automatic payment off; closed before that and with
# automatic payment on; open to resume while stopped, and to pay the open invoice itself when one is there); what is
# offered (Core, Nova and Apex at catalogue prices, monthly and yearly; never a Custom price, except a business's own
# agreed Custom plan at its amount); the business's active owner only; starting: the server's price, the agreement's
# sha256, payments live, one PaymentIntent queued through the outbox with its own key, the same key answers the same
# checkout (also two calls at once), a different plan, add-ons, a second checkout of another amount while one waits and
# paying the open invoice are refused, and a checkout left waiting is answered again (period brought up to now); the
# outbox after steps (link, card decline); payment_intent.succeeded: the period paid for is set, a stop ends at once, the
# payment, ledger and customer credit recorded once, a second event changes nothing, a wrong amount, customer or
# checkout, or a missing status, currency or amount is a BINDING error, an unlinked renewal payment waits or is a
# BINDING error, a pack payment is unchanged;
# the renewal link once per period; the renewal stop file (CHECKOUT_MISSING gate) applies on top and its stop ends on
# payment; rollback refuses while a checkout is paid or waiting and while the renewal stop is applied, is exact, twice,
# applies again; drift refused.
# Isolated server only (tests/lib/aiphone_fixtures.sh); never production (QA-1). No provider is called: Stripe's
# answers and events are made up here. Made up data only.
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zrc_renewal_$$_$RANDOM}; ZPG_TEMPLATE=${ZPG_TEMPLATE:-zrc_renewal_tpl_$$_$RANDOM}
. "$REPO/tests/lib/own_state.sh" zella_renewal_checkout   # applied (sql/MANIFEST): the state before it, then production now
. "$REPO/tests/lib/name_claim.sh"
zclaim_init "$DB" "$ZPG_TEMPLATE"; export ZPG_TEMPLATE
zclaim_check
zella_after_build() { zclaim_record; }
. "$REPO/tests/lib/aiphone_fixtures.sh" zella_payment_stop zella_payment_stop_automations zella_payment_stop_notice
[ -n "$ZCLAIM_DB_OID" ] || { zclaim_fail "the database's OID was not recorded"; exit 1; }
F="$REPO/sql/zella_renewal_checkout.sql"; RB="$REPO/sql/rollback/zella_renewal_checkout_rollback.sql"
# the renewal plan change's paid invoice (sql/zella_renewal_change_invoice.sql, after this file; its checks are below)
F2="$REPO/sql/zella_renewal_change_invoice.sql"; RB2="$REPO/sql/rollback/zella_renewal_change_invoice_rollback.sql"
if [ "${BEFORE:-0}" = 1 ]; then F=$(mktemp); printf 'begin;\ncommit;\n' > "$F"; fi
code() { sed -nE 's/^(psql:[^:]*:[0-9]+: )?ERROR: +([A-Z_]+).*/\2/p' | head -1; }
as() { q "set role authenticated; select set_config('request.jwt.claims', json_build_object('sub', '$1', 'role', 'authenticated', 'aal', 'aal2')::text, false); $2" | tail -n +2; }
aserr() { "${P[@]}" -c "set role authenticated; select set_config('request.jwt.claims', json_build_object('sub', '$1', 'role', 'authenticated', 'aal', 'aal2')::text, false); $2" 2>&1 | code; }
qerr() { "${P[@]}" -c "$1" 2>&1 | code; }
ferr() { "${P[@]}" -f "$1" 2>&1 | code; }
HFN="public.zella_stripe_on_payment_intent_succeeded(billing_events,jsonb)"
hmd5() { q "select md5(pg_get_functiondef('$HFN'::regprocedure))"; }
hash() { q "select encode(sha256(convert_to(public.zella_billing_consent_text('plan', $1, false, null, 0), 'UTF8')), 'hex')"; }

# made up owners, businesses and subscriptions: R renews early (Nova monthly, 5 days left), N not yet (20 days left),
# W automatic payment on, K Custom (its agreed $3,200 a month), X stopped (past due, no open invoice), Y stopped with an
# open invoice, Z unpaid renewal (for the renewal stop file)
O=cb000000-0000-0000-0000-000000000001; ST=cb000000-0000-0000-0000-000000000002
R=cb000000-0000-0000-0000-0000000000a1; N=cb000000-0000-0000-0000-0000000000a2; W=cb000000-0000-0000-0000-0000000000a3
E=cb000000-0000-0000-0000-0000000000a8; D=cb000000-0000-0000-0000-0000000000a9; G=cb000000-0000-0000-0000-0000000000b0
K=cb000000-0000-0000-0000-0000000000a4; X=cb000000-0000-0000-0000-0000000000a5; Y=cb000000-0000-0000-0000-0000000000a6; Z=cb000000-0000-0000-0000-0000000000a7
C=cb000000-0000-0000-0000-0000000000b2; CC=cb000000-0000-0000-0000-0000000000b3   # Custom monthly, 3 days left, renew with add-ons (CodeAnt on #897)
V1=cb000000-0000-0000-0000-0000000000b4; V2=cb000000-0000-0000-0000-0000000000b5   # D-331: Nova, 4 days left, add-ons that keep running
QD=cb000000-0000-0000-0000-0000000000c1   # QD renews early (Nova monthly, 4 days left), then is stopped: no stale reuse (CodeAnt on #904)
S=cb000000-0000-0000-0000-0000000000b1   # S renews early (Core monthly, 4 days left): two starts at once (CodeAnt on #894)
q "insert into auth.users (id, email, invited_at) values ('$O', 'renewal-owner@test.invalid', now()), ('$ST', 'renewal-staff@test.invalid', now());
   insert into public.platform_settings (key, value) values ('payments_live', 'true'::jsonb) on conflict (key) do update set value = 'true'::jsonb;" > /dev/null || { bad "fixtures"; finish; exit 1; }
i=0
for b in $R $N $W $K $X $Y $Z $E $D $S $C $CC $G $V1 $V2 $QD; do i=$((i + 1))
  q "insert into public.businesses (id, name, industry_id, onboarding_status, phone, timezone) values
       ('$b', 'Renewal Test $i', (select id from public.industries where slug = 'beauty-salon'), 'active', '+151255503$(printf %02d $i)', 'America/Chicago');
     insert into public.business_members (business_id, user_id, role, status) values ('$b', '$O', 'owner', 'active'), ('$b', '$ST', 'staff', 'active');
     insert into public.billing_stripe_links (stripe_id, kind, business_id, livemode) values ('cus_renew$i', 'customer', '$b', false), ('prod_renew$i', 'product', '$b', false);" > /dev/null || bad "fixture business $i"
done
sub() { # business, status, collection method, period end from now, interval, tier (its plan price for apex: 109900)
  q "insert into public.subscriptions (business_id, status, provider, external_subscription_id, billing_interval, current_period_start, current_period_end, metadata)
       values ('$1', '$2', 'stripe', 'sub_' || right('$1', 6), '$5', now() + interval '$4' - interval '1 month', now() + interval '$4',
               jsonb_build_object('collection_method', '$3', 'stripe_item', 'si_' || right('$1', 6), 'stripe_price', 'price_old_' || right('$1', 6)));
     insert into public.business_plans (business_id, version, tier, billing_interval, price_cents, setup_fee_cents, currency, minutes, texts, emails, team_seats,
         phone_numbers, locations, languages, idempotency_key, values_hash, catalog_version, effective_from)
       values ('$1', 1, '$6', '$5', case '$6' when 'custom' then 320000 when 'nova' then 49900 when 'apex' then 109900 else 23900 end, 0, 'USD', 600, 800, 2500, 5, 1, 1, array['en'],
         'plan-' || right('$1', 6), md5('$1'), 'v11', now() - interval '1 month')" > /dev/null || bad "sub $1"; }
sub $R active send_invoice '5 days' monthly nova
sub $N active send_invoice '20 days' monthly nova
sub $W active charge_automatically '5 days' monthly nova
sub $K active send_invoice '3 days' monthly custom
sub $C active send_invoice '3 days' monthly custom
sub $CC active send_invoice '3 days' monthly custom
sub $X past_due charge_automatically '10 days' monthly core
sub $Y past_due charge_automatically '10 days' monthly core
sub $Z active send_invoice '-1 day' monthly nova
sub $E active send_invoice '4 days' monthly nova
sub $G active send_invoice '3 days' monthly apex
sub $D past_due charge_automatically '10 days' monthly apex
sub $S active send_invoice '4 days' monthly core
sub $V1 active send_invoice '4 days' monthly nova
sub $V2 active send_invoice '4 days' monthly nova
sub $QD active send_invoice '4 days' monthly nova
q "update public.subscriptions set past_due_since = now() - interval '2 days' where business_id in ('$X', '$Y', '$D');
   insert into public.billing_invoices (business_id, stripe_invoice_id, stripe_subscription_id, kind, status, currency, total_minor, amount_due_minor, amount_paid_minor, livemode)
   values ('$Y', 'in_renewY', 'sub_' || right('$Y', 6), 'renewal', 'open', 'usd', 23900, 23900, 0, false)" > /dev/null || bad "fixture invoice"

if ! zown_now; then
# before: the entry point the renewal stop needs is missing
[ "$(q "select to_regprocedure('public.zella_owner_renewal_checkout(uuid)') is not null")" = t ] && bad "before: already there" || ok "before: no renewal checkout entry point"
[ "$(PGOPTIONS="-c default_transaction_isolation=repeatable\\ read" "${P[@]}" -f "$F" 2>&1 | code)" = ISOLATION_REQUIRED ] && ok "refuses repeatable read" || bad "repeatable read not refused"
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || bad "apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies twice" || bad "second apply: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
[ "$(hmd5)" = e23581f356b3bf09c0f116b2cee6b1f3 ] && ok "payment_intent.succeeded is this file's version" || bad "handler md5 $(hmd5)"
fi

# the window
w() { as "$O" "select public.zella_owner_renewal_checkout('$1') ->> '$2'"; }
[ "$(w $R open)|$(w $R kind)" = "true|renew_early" ] && ok "auto pay off, 5 days left: open to renew early" || bad "R window $(w $R open) $(w $R kind)"
[ "$(w $N open)|$(as "$O" "select public.zella_owner_renewal_checkout('$N') ->> 'why'")" = "false|not_yet" ] && ok "20 days left: not open yet" || bad "N window"
[ "$(w $N opens_at | cut -c1-10)" = "$(q "select to_char(current_period_end - interval '7 days', 'YYYY-MM-DD') from public.subscriptions where business_id = '$N'")" ] && ok "says when it opens (7 days before)" || bad "N opens_at"
[ "$(w $W open)|$(w $W why)" = "false|autopay_on" ] && ok "auto pay on: nothing to pay" || bad "W window"
[ "$(w $X open)|$(w $X kind)|$(w $X pay_invoice)" = "true|resume|" ] && ok "stopped, no open invoice: open to resume" || bad "X window $(w $X open)|$(w $X kind)|$(w $X pay_invoice)"
[ "$(w $Y kind)|$(w $Y pay_invoice)" = "resume|$(q "select id from public.billing_invoices where stripe_invoice_id = 'in_renewY'")" ] && ok "stopped with an open invoice: pay that invoice (D-219)" || bad "Y window"
# what is offered
plans=$(as "$O" "select string_agg(p ->> 'tier' || ':' || coalesce(p ->> 'monthly_minor', '') || ':' || coalesce(p ->> 'yearly_minor', ''), ' ') from jsonb_array_elements(public.zella_owner_renewal_checkout('$R') -> 'plans') p")
[ "$plans" = "core:23900:239000 nova:49900:499000 apex:109900:1099000" ] && ok "Core, Nova, Apex at catalogue prices, monthly and yearly; no Custom" || bad "plans: $plans"
[ "$(as "$O" "select (public.zella_owner_renewal_checkout('$R'))::text ~ '249900|199900'")" = f ] && ok "no Custom starting price anywhere (D-318 draft)" || bad "a Custom price is shown"
kplans=$(as "$O" "select string_agg(p ->> 'tier' || ':' || coalesce(p ->> 'monthly_minor', '-') || ':' || coalesce(p ->> 'agreed', ''), ' ') from jsonb_array_elements(public.zella_owner_renewal_checkout('$K') -> 'plans') p")
[ "${kplans%% *}" = "custom:320000:true" ] && ok "a Custom business sees its own agreed plan first, at its amount" || bad "K plans: $kplans"
[ "$(as "$O" "select jsonb_array_length(public.zella_owner_renewal_checkout('$R') -> 'addons' -> 'core') > 0")" = t ] && ok "the add-ons each plan allows are listed" || bad "add-ons"
[ "$(aserr "$ST" "select public.zella_owner_renewal_checkout('$R')")" = NOT_ALLOWED ] && ok "staff can't open it (owner only)" || bad "staff opened it"
case "$(srv "select public.zella_owner_renewal_checkout('$R')")" in NOT_SIGNED_IN|*"permission denied"*) ok "the server key without a person: refused";; *) bad "server key: $(srv "select public.zella_owner_renewal_checkout('$R')")";; esac

# starting
H=$(hash 49900)
start() { as "$O" "select public.zella_owner_renewal_checkout_start('$1', '$2', '$3', '[]'::jsonb, '$4', '$5') ->> '$6'"; }
starterr() { aserr "$O" "select public.zella_owner_renewal_checkout_start('$1', '$2', '$3', ${6:-'[]'::jsonb}, '$4', '$5')"; }
[ "$(starterr $R nova monthly key-bad-hash-1 "$(hash 23900)")" = CONSENT_MISMATCH ] && ok "another agreement's words: refused" || bad "consent not checked"
[ "$(starterr $K core monthly key-custom-chg "$(hash 23900)")" = NOT_OFFERED ] && ok "a Custom plan renews only as agreed (no change)" || bad "custom change"
[ "$(starterr $R nova monthly key-addon-bad "$H" "'[{\"code\":\"no_such_addon\"}]'::jsonb")" = ADDON_NOT_OFFERED ] && ok "an add-on the plan doesn't sell: refused" || bad "unknown add-on"
[ "$(starterr $R nova monthly key-addon-inc "$H" "'[{\"code\":\"call_recordings\"}]'::jsonb")" = ADDON_INCLUDED ] && ok "an add-on the plan includes: refused (never charged twice)" || bad "included add-on"
[ "$(starterr $R nova monthly key-addon-dup "$H" "'[{\"code\":\"extra_user\"},{\"code\":\"extra_user\"}]'::jsonb")" = INVALID_INPUT ] && ok "the same add-on twice: refused" || bad "duplicate add-on"
q "update public.platform_settings set value = 'false'::jsonb where key = 'payments_live'" > /dev/null
[ "$(starterr $R nova monthly key-notlive-1 "$H")" = PAYMENTS_NOT_LIVE ] && ok "payments off: refused" || bad "payments off"
q "update public.platform_settings set value = 'true'::jsonb where key = 'payments_live'" > /dev/null
[ "$(aserr "$ST" "select public.zella_owner_renewal_checkout_start('$R', 'nova', 'monthly', '[]'::jsonb, 'key-staff-001', '$H')")" = NOT_ALLOWED ] && ok "staff can't start one" || bad "staff started"
[ "$(starterr $N nova monthly key-notyet-01 "$H")" = CHECKOUT_CLOSED ] && ok "not open yet: refused" || bad "N started"
[ "$(starterr $Y core monthly key-payinv-01 "$(hash 23900)")" = PAY_INVOICE ] && ok "an open invoice: its own Pay now, never a second payment" || bad "Y started"
CK=$(start $R nova monthly key-renew-0001 "$H" checkout_id)
[ -n "$CK" ] && [ "$(start $R nova monthly key-renew-0001 "$H" amount_minor)" = 49900 ] && ok "starts at the server's price; the same key answers the same checkout" || bad "start: $(starterr $R nova monthly key-renew-0001 "$H")"
[ "$(q "select count(*) || '|' || min(kind) || '|' || min(path) || '|' || min((body ->> 'amount')) || '|' || min(body #>> '{metadata,renewal_checkout_id}') || '|' || min(idempotency_key) from public.billing_outbox where local_id = '$CK'")" = "1|renewal_payment|/v1/payment_intents|49900|$CK|renewal:$CK" ] && ok "one PaymentIntent queued through the outbox, its own key" || bad "outbox: $(q "select count(*), min(kind) from public.billing_outbox where local_id = '$CK'")"
[ "$(q "select period_start = (select current_period_end from public.subscriptions where business_id = '$R') and period_end = period_start + interval '1 month' from public.renewal_checkouts where id = '$CK'")" = t ] && ok "pays for the next period, from the renewal date" || bad "period"
[ "$(q "select count(*) from public.billing_payment_consents where payment_id = '$CK' and consent_sha256 = '$H'")" = 1 ] && ok "the agreement is recorded" || bad "consent record"
# CodeAnt on #894: a checkout left waiting (its PaymentIntent never paid) never locks the owner out: a later start of
# the same choice under a new key answers that waiting checkout, so it can be paid, and never queues a second payment
[ "$(start $R nova monthly key-renew-0002 "$H" checkout_id)" = "$CK" ] && [ "$(q "select count(*) from public.billing_outbox where kind = 'renewal_payment' and local_id = '$CK'")|$(q "select count(*) from public.renewal_checkouts where business_id = '$R'")" = "1|1" ] \
  && ok "a second start while one waits: the waiting checkout is answered (it can still be paid), never a second payment" || bad "second checkout: $(starterr $R nova monthly key-renew-0002 "$H")"
[ "$(starterr $R nova monthly key-renew-0001 "$(hash 23900)")" = IDEMPOTENCY_CONFLICT ] && ok "the same key with other words: conflict" || bad "idempotency"
[ "$(as "$ST" "select count(*) from public.renewal_checkouts")" = 0 ] && [ "$(as "$O" "select count(*) from public.renewal_checkouts where id = '$CK'")" = 1 ] && ok "checkouts: the owner reads them, staff don't" || bad "rls"
[ "$(qerr "set role authenticated; insert into public.renewal_checkouts (business_id) values ('$R')")" = "" ] && [ "$("${P[@]}" -c "set role authenticated; insert into public.renewal_checkouts (business_id) values ('$R')" 2>&1 | grep -c 'permission denied')" = 1 ] && ok "no client writes" || bad "client write"

# CodeAnt on #894: two starts at once with the same key: the second waits for the first and answers its checkout (never
# CHECKOUT_WAITING, never a second checkout or payment)
HS=$(hash 23900); RACE1=$(mktemp)
SQL1="set role authenticated; select set_config('request.jwt.claims', json_build_object('sub', '$O', 'role', 'authenticated', 'aal', 'aal2')::text, false);"
( "${P[@]}" -c "begin" -c "$SQL1" -c "select 'first:' || (public.zella_owner_renewal_checkout_start('$S', 'core', 'monthly', '[]'::jsonb, 'key-race-0001', '$HS') ->> 'checkout_id')" \
    -c "select pg_sleep(2)" -c "commit" > "$RACE1" 2>&1 ) &
RACE=$!; sleep 1
SECOND=$("${P[@]}" -c "$SQL1" -c "select 'second:' || (public.zella_owner_renewal_checkout_start('$S', 'core', 'monthly', '[]'::jsonb, 'key-race-0001', '$HS') ->> 'checkout_id')" 2>&1)
wait $RACE
RC1=$(sed -n 's/^ *first:\(.*\)$/\1/p' "$RACE1"); RC2=$(sed -n 's/^ *second:\(.*\)$/\1/p' <<< "$SECOND")
[ -n "$RC1" ] && [ "$RC1" = "$RC2" ] && [ "$(q "select count(*) from public.renewal_checkouts where business_id = '$S'")|$(q "select count(*) from public.billing_outbox where kind = 'renewal_payment' and business_id = '$S'")" = "1|1" ] \
  && ok "two starts at once with the same key: the second answers the first's checkout, one payment" || bad "same key race: first=$RC1 second=$(grep -m1 ERROR <<< "$SECOND")"
rm -f "$RACE1"
# A waiting checkout is replaced only safely (D-326, the stale waiting checkout fix): never sent to Stripe, it is expired
# at once; sent, its PaymentIntent is cancelled through the outbox first and only Stripe's confirmed cancel expires it; a
# cancel Stripe refuses (the payment went through) leaves it waiting, and the payment makes it paid, never expired
sst() { q "select string_agg(status, ',' order by created_at) from public.renewal_checkouts where business_id = '$S'"; }
srun() { as "$O" "select public.zella_owner_renewal_checkout_start('$S', '$1', '$2', '[]'::jsonb, '$3', '$4')"; }
# another amount at today's prices (the price changed since), never sent: expired at once, the new choice starts
q "update public.renewal_checkouts set amount_minor = 22900 where business_id = '$S'" > /dev/null
S2=$(srun core monthly key-race-0002 "$HS" | jq -r '.checkout_id // empty')
[ -n "$S2" ] && [ "$(sst)" = "expired,pending" ] && [ "$(q "select string_agg(status, ',' order by created_at) from public.billing_outbox where kind = 'renewal_payment' and business_id = '$S'")" = "cancelled,pending" ] \
  && ok "a stale quote (another amount today), never sent: its command cancelled, expired at once, the new one starts" || bad "stale amount: $(sst) $(starterr $S core monthly key-race-0002 "$HS")"
# older than a day (the quote's validity), the same choice, never sent: replaced the same way
q "update public.renewal_checkouts set created_at = now() - interval '2 days' where id = '$S2'" > /dev/null
S3=$(srun core monthly key-race-0003 "$HS" | jq -r '.checkout_id // empty')
[ -n "$S3" ] && [ "$S3" != "$S2" ] && [ "$(sst)" = "expired,expired,pending" ] && ok "a waiting checkout older than a day: replaced the same safe way" || bad "stale age: $(sst)"
# sent (Stripe has its PaymentIntent): another choice asks Stripe to cancel it first; nothing new starts yet
O3=$(q "select id from public.billing_outbox where local_id = '$S3' and kind = 'renewal_payment'")
q "update public.billing_outbox set stripe_id = 'pi_S3', response = '{\"id\":\"pi_S3\",\"livemode\":false}'::jsonb, status = 'sent', attempts = 1 where id = '$O3';
   select public.zella_stripe_after_renewal_payment(b) from public.billing_outbox b where b.id = '$O3'" > /dev/null
ANS=$(srun core yearly key-race-0004 "$(hash 239000)")
CX=$(q "select id from public.billing_outbox where kind = 'renewal_cancel' and local_id = '$S3'")
[ "$(jq -r '.status + "|" + .replacing_checkout_id + "|" + (.command_id // "")' <<< "$ANS")" = "replacing|$S3|$CX" ] && [ "$(sst)" = "expired,expired,cancelling" ] \
  && [ "$(q "select path || '|' || (body ->> 'cancellation_reason') from public.billing_outbox where id = '$CX'")" = "/v1/payment_intents/pi_S3/cancel|abandoned" ] \
  && ok "sent: the old PaymentIntent's cancel goes through the outbox first, the answer says replacing, nothing new starts" || bad "replacing: $ANS $(sst)"
[ "$(srun core yearly key-race-0004 "$(hash 239000)" | jq -r '.status')|$(q "select count(*) from public.billing_outbox where kind = 'renewal_cancel' and business_id = '$S'")" = "replacing|1" ] \
  && ok "asked again while Stripe cancels: still replacing, one cancel" || bad "second replacing"
# Stripe confirms the cancel: only now is it expired, and the new choice starts
q "update public.billing_outbox set status = 'sent', stripe_id = 'pi_S3', response = '{\"id\":\"pi_S3\",\"status\":\"canceled\"}'::jsonb where id = '$CX';
   select public.zella_stripe_after_renewal_cancel(b) from public.billing_outbox b where b.id = '$CX'" > /dev/null
S4=$(srun core yearly key-race-0004 "$(hash 239000)" | jq -r '.checkout_id // empty')
[ -n "$S4" ] && [ "$(sst)" = "expired,expired,expired,pending" ] && ok "Stripe confirmed the cancel: the old one expired, the new choice starts" || bad "after cancel: $(sst)"
# sent again, then another choice; Stripe refuses the cancel because the payment already went through
O4=$(q "select id from public.billing_outbox where local_id = '$S4' and kind = 'renewal_payment'")
q "update public.billing_outbox set stripe_id = 'pi_S4', response = '{\"id\":\"pi_S4\",\"livemode\":false}'::jsonb, status = 'sent', attempts = 1 where id = '$O4';
   select public.zella_stripe_after_renewal_payment(b) from public.billing_outbox b where b.id = '$O4'" > /dev/null
[ "$(srun core monthly key-race-0005 "$HS" | jq -r '.status')" = replacing ] || bad "S4 replacing"
CX4=$(q "select id from public.billing_outbox where kind = 'renewal_cancel' and local_id = '$S4'")
q "update public.billing_outbox set response = '{\"type\":\"invalid_request_error\",\"code\":\"payment_intent_unexpected_state\"}'::jsonb where id = '$CX4';
   select public.zella_stripe_failed_renewal_cancel(b) from public.billing_outbox b where b.id = '$CX4'" > /dev/null
[ "$(q "select status from public.renewal_checkouts where id = '$S4'")" = pending ] && ok "Stripe refused the cancel (already paid): the checkout waits again, never expired" || bad "refused cancel: $(sst)"
EVS=$(q "insert into public.billing_events (provider, external_event_id, type, data, status, event_created_at) values ('stripe', 'evt_S4', 'payment_intent.succeeded', '{}'::jsonb, 'received', now()) returning id" | head -1)
q "select public.zella_stripe_on_payment_intent_succeeded(e, jsonb_build_object('id', 'pi_S4', 'status', 'succeeded', 'amount', 239000, 'currency', 'usd', 'customer', 'cus_renew10',
     'metadata', jsonb_build_object('renewal_checkout_id', '$S4'))) from public.billing_events e where e.id = '$EVS'" > /dev/null
[ "$(sst)" = "expired,expired,expired,paid" ] && ok "its payment then applies: paid, never expired" || bad "S4 paid: $(sst)"
# the outbox's after step links the PaymentIntent (as Stripe's answer would)
OB=$(q "select id from public.billing_outbox where local_id = '$CK'")
q "update public.billing_outbox set stripe_id = 'pi_renewR1', response = '{\"id\":\"pi_renewR1\",\"livemode\":false}'::jsonb, status = 'sent' where id = '$OB';
   select public.zella_stripe_after_renewal_payment(b) from public.billing_outbox b where b.id = '$OB'" > /dev/null || bad "after step"
[ "$(q "select local_kind || '|' || expected_amount_minor from public.billing_stripe_links where stripe_id = 'pi_renewR1'")|$(q "select payment_intent from public.renewal_checkouts where id = '$CK'")" = "renewal|49900|pi_renewR1" ] && ok "after send: the PaymentIntent is linked with its amount" || bad "link"

# payment_intent.succeeded
ev() { q "insert into public.billing_events (provider, external_event_id, type, data, status, event_created_at) values ('stripe', '$1', 'payment_intent.succeeded', '{}'::jsonb, 'received', now()) returning id"; }
pay() { # event id, PaymentIntent, amount, customer, checkout
  q "select public.zella_stripe_on_payment_intent_succeeded(e, jsonb_build_object('id', '$2', 'status', 'succeeded', 'amount', $3, 'currency', 'usd', 'customer', '$4',
       'metadata', jsonb_build_object('renewal_checkout_id', '$5'))) from public.billing_events e where e.id = '$1'"; }
payerr() { "${P[@]}" -c "select public.zella_stripe_on_payment_intent_succeeded(e, jsonb_build_object('id', '$2', 'status', 'succeeded', 'amount', $3, 'currency', 'usd', 'customer', '$4',
       'metadata', jsonb_build_object('renewal_checkout_id', '$5'))) from public.billing_events e where e.id = '$1'" 2>&1 | code; }
E1=$(ev evt_r1 | head -1)
[ "$(payerr "$E1" pi_renewR1 23900 cus_renew1 "$CK")" = BINDING ] && ok "a wrong amount: BINDING, nothing applied" || bad "wrong amount"
[ "$(payerr "$E1" pi_renewR1 49900 cus_other "$CK")" = BINDING ] && ok "another customer: BINDING" || bad "wrong customer"
END0=$(q "select current_period_end from public.subscriptions where business_id = '$R'")
[ "$(pay "$E1" pi_renewR1 49900 cus_renew1 "$CK")" = applied ] && ok "the payment applies" || bad "pay: $(payerr "$E1" pi_renewR1 49900 cus_renew1 "$CK")"
[ "$(q "select status from public.renewal_checkouts where id = '$CK'")|$(q "select current_period_end = (select period_end from public.renewal_checkouts where id = '$CK') from public.subscriptions where business_id = '$R'")" = "paid|t" ] && ok "paid: the subscription runs to the end of the period paid for" || bad "period not moved"
[ "$(q "select count(*) from public.payments where external_payment_id = 'pi_renewR1'")|$(q "select count(*) from public.billing_outbox where kind = 'renewal_credit' and local_id = '$CK' and body ->> 'amount' = '-49900' and path = '/v1/customers/cus_renew1/balance_transactions'")" = "1|1" ] && ok "the payment and ONE customer credit recorded (the renewal invoice is settled from it, never charged again)" || bad "payment or credit"
E2=$(ev evt_r1b | head -1)
[ "$(pay "$E2" pi_renewR1 49900 cus_renew1 "$CK")" = applied ] && [ "$(q "select count(*) from public.payments where external_payment_id = 'pi_renewR1'")|$(q "select count(*) from public.billing_outbox where kind = 'renewal_credit' and local_id = '$CK'")" = "1|1" ] && ok "the same payment again changes nothing" || bad "not idempotent"
[ "$(as "$O" "select public.zella_owner_renewal_checkout('$R') ->> 'open'")" = false ] && ok "paid: the checkout closes until the next window" || bad "still open"
# CodeAnt on #894: a payment missing its status, currency or amount is a BINDING error (fails closed), never applied
for drop in status currency amount; do
  got=$("${P[@]}" -c "select public.zella_stripe_on_payment_intent_succeeded(e, jsonb_build_object('id', 'pi_renewR1', 'status', 'succeeded', 'amount', 49900, 'currency', 'usd',
         'customer', 'cus_renew1', 'metadata', jsonb_build_object('renewal_checkout_id', '$CK')) - '$drop') from public.billing_events e where e.id = '$E2'" 2>&1 | code)
  [ "$got" = BINDING ] && ok "a payment with no $drop: BINDING, nothing applied" || bad "no $drop: '$got'"
done
# unlinked renewal payments
E3=$(ev evt_r3 | head -1)
CX=$(start $X core monthly key-resume-001 "$(hash 23900)" checkout_id)
[ -n "$CX" ] && [ "$(payerr "$E3" pi_unlinked1 23900 cus_renew5 "$CX")" = WAITING ] && ok "its command still in flight: the event waits, never dropped" || bad "waiting: $CX $(payerr "$E3" pi_unlinked1 23900 cus_renew5 "$CX")"
# CodeAnt on #894: a resume checkout left waiting (its period starts when it was started) is answered again later, its
# period moved to start now, so the owner can still pay it and gets the whole period, never CHECKOUT_WAITING
q "update public.renewal_checkouts set period_start = period_start - interval '2 days', period_end = period_end - interval '2 days' where id = '$CX'" > /dev/null
[ "$(start $X core monthly key-resume-002 "$(hash 23900)" checkout_id)" = "$CX" ] \
  && [ "$(q "select period_start > now() - interval '1 minute' and period_end = period_start + interval '1 month' and status = 'pending' from public.renewal_checkouts where id = '$CX'")|$(q "select count(*) from public.billing_outbox where kind = 'renewal_payment' and business_id = '$X'")" = "t|1" ] \
  && ok "a resume checkout left waiting: a later start answers it, its period from now, never a second payment" || bad "resume again: $(starterr $X core monthly key-resume-002 "$(hash 23900)")"
[ "$(payerr "$E3" pi_unlinked2 23900 cus_renew5 cb000000-0000-0000-0000-00000000dead)" = BINDING ] && ok "a renewal payment with no link: BINDING (money may have been taken)" || bad "unlinked binding"
[ "$(q "select public.zella_stripe_on_payment_intent_succeeded(e, '{\"id\":\"pi_plain\",\"status\":\"succeeded\",\"amount\":100,\"currency\":\"usd\",\"metadata\":{}}'::jsonb) from public.billing_events e where e.id = '$E3'")" = ignored ] && ok "a plan invoice's payment is still left to invoice.paid" || bad "plain payment"
# resume: a stopped business pays and is back at once
OX=$(q "select id from public.billing_outbox where local_id = '$CX'")
q "update public.billing_outbox set stripe_id = 'pi_resumeX', response = '{\"id\":\"pi_resumeX\",\"livemode\":false}'::jsonb, status = 'sent' where id = '$OX';
   select public.zella_stripe_after_renewal_payment(b) from public.billing_outbox b where b.id = '$OX'" > /dev/null
# CodeAnt on #894 (second pass): the resume is paid 3 days after it was started (the owner came back to the same
# PaymentIntent without starting again): the whole period still runs from the payment, never from the start
q "update public.renewal_checkouts set period_start = period_start - interval '3 days', period_end = period_end - interval '3 days' where id = '$CX'" > /dev/null
STOPPED_X=$(q "select public.zella_payment_stop('$X') ->> 'stopped'")
# CodeAnt on #894 (second pass): one lock order, the subscription before the checkout, as the start takes them, so a
# start and a payment at once never deadlock. With the subscription held by another session, the payment waits for it
# and holds nothing else yet: the checkout is still free
LOCK1=$(mktemp); PAY1=$(mktemp)
( "${P[@]}" -c "begin" -c "select 1 from public.subscriptions where business_id = '$X' for update" -c "select pg_sleep(3)" -c "commit" > "$LOCK1" 2>&1 ) &
HOLD=$!; sleep 1
( pay "$E3" pi_resumeX 23900 cus_renew5 "$CX" > "$PAY1" 2>&1 ) &
PAYING=$!; sleep 1
FREE=$("${P[@]}" -c "begin" -c "select 'free' from public.renewal_checkouts where id = '$CX' for update nowait" -c "rollback" 2>&1 | grep -c '^free$')
wait $HOLD; wait $PAYING
[ "$FREE" = 1 ] && [ "$(cat "$PAY1")" = applied ] && ok "a payment waits for the subscription before it locks the checkout (one lock order with the start)" \
  || bad "lock order: checkout free=$FREE pay=$(cat "$PAY1")"
rm -f "$LOCK1" "$PAY1"
[ "$(q "select current_period_start > now() - interval '1 minute' and current_period_end = current_period_start + interval '1 month' from public.subscriptions where business_id = '$X'")|$(q "select period_start > now() - interval '1 minute' from public.renewal_checkouts where id = '$CX'")" = "t|t" ] \
  && ok "a resume paid later: its whole period runs from the payment, and the checkout records it" || bad "resume period: $(q "select current_period_start || ' ' || current_period_end from public.subscriptions where business_id = '$X'")"
[ "$STOPPED_X" = true ] \
  && [ "$(q "select status || '|' || (past_due_since is null) from public.subscriptions where business_id = '$X'")|$(q "select public.zella_payment_stop('$X') ->> 'stopped'")" = "active|true|false" ] \
  && ok "resume: paying ends the stop at once" || bad "resume: $(q "select status from public.subscriptions where business_id = '$X'") $(q "select public.zella_payment_stop('$X') ->> 'stopped'")"
# a card decline
CK2=$(start $K custom monthly key-custom-01 "$(hash 320000)" checkout_id)
[ "$(q "select amount_minor || '|' || tier || '|' || (business_plan_id is not null) from public.renewal_checkouts where id = '$CK2'")" = "320000|custom|true" ] && ok "a Custom business renews at its agreed amount" || bad "custom start: $(starterr $K custom monthly key-custom-01 "$(hash 320000)")"
OK2=$(q "select id from public.billing_outbox where local_id = '$CK2'")
q "update public.billing_outbox set response = '{\"type\":\"card_error\",\"code\":\"card_declined\"}'::jsonb where id = '$OK2';
   select public.zella_stripe_failed_renewal_payment(b) from public.billing_outbox b where b.id = '$OK2'" > /dev/null
[ "$(q "select status || '|' || failure_reason from public.renewal_checkouts where id = '$CK2'")|$(q "select status from public.billing_outbox where id = '$OK2'")" = "failed|card_declined|cancelled" ] && ok "a declined card: the checkout fails, nothing charged, a new one can start" || bad "decline"
# CodeAnt on #897: a Custom checkout's add-ons (the checkout has no price list version of its own) take the price list's
# version; an add-on ending exactly when the new period starts is a hand over: its one row runs on; one made current
# between the start and the payment is never granted twice (recorded for review instead)
read -r KA1 KP1 KA2 KP2 <<< "$(q "select string_agg(ad.addon_code || ' ' || coalesce(ap.price_cents, ad.price_cents), ' ' order by ad.addon_code)
   from public.pricing_addons ad join public.pricing_addon_plans ap on ap.catalog_version = ad.catalog_version and ap.addon_code = ad.addon_code and ap.plan_code = 'plan_custom'
  where ad.catalog_version = public.zella_renewal_catalog() and ad.billing = 'monthly' and ap.availability = 'price' and coalesce(ap.price_cents, ad.price_cents) > 0")"
[ -n "$KA2" ] || bad "no two add-ons priced for Custom in the price list"
q "insert into public.business_addons (business_id, catalog_version, addon_code, quantity, status, starts_at, stop_at, quantity_after_stop)
   select '$C', public.zella_renewal_catalog(), '$KA1', 1, 'active', current_period_start, current_period_end, 0 from public.subscriptions where business_id = '$C'" > /dev/null || bad "fixture C add-on"
KT=$((320000 + KP1 + KP2))
cpay() { # business, checkout, PaymentIntent, amount, customer
  local o; o=$(q "select id from public.billing_outbox where local_id = '$2' and kind = 'renewal_payment'")
  q "update public.billing_outbox set stripe_id = '$3', response = jsonb_build_object('id', '$3', 'livemode', false), status = 'sent' where id = '$o';
     select public.zella_stripe_after_renewal_payment(b) from public.billing_outbox b where b.id = '$o'" > /dev/null
  local ev; ev=$(q "insert into public.billing_events (provider, external_event_id, type, data, status, event_created_at) values ('stripe', 'evt_$3', 'payment_intent.succeeded', '{}'::jsonb, 'received', now()) returning id" | head -1)
  q "select public.zella_stripe_on_payment_intent_succeeded(e, jsonb_build_object('id', '$3', 'status', 'succeeded', 'amount', $4, 'currency', 'usd', 'customer', '$5',
       'metadata', jsonb_build_object('renewal_checkout_id', '$2'))) from public.billing_events e where e.id = '$ev'" 2>&1
}
CK3=$(as "$O" "select public.zella_owner_renewal_checkout_start('$C', 'custom', 'monthly', '[{\"code\":\"$KA1\"},{\"code\":\"$KA2\"}]'::jsonb, 'key-custom-02', '$(hash $KT)') ->> 'checkout_id'")
[ -n "$CK3" ] && ok "an add-on ending when the new period starts (a hand over) can be bought again for the next period" || bad "C add-ons start: $(starterr $C custom monthly key-custom-02 "$(hash $KT)" "'[{\"code\":\"$KA1\"},{\"code\":\"$KA2\"}]'::jsonb")"
KPAY=$(cpay $C "$CK3" pi_customC $KT cus_renew11)
[ "$(q "select status || '|' || (catalog_version is null) from public.renewal_checkouts where id = '$CK3'")" = "paid|true" ] && ok "a Custom checkout with add-ons is paid (it has no price list version of its own)" || bad "C pay: $KPAY"
[ "$(q "select count(*) || '|' || bool_and(stop_at = (select period_end from public.renewal_checkouts where id = '$CK3')) from public.business_addons where business_id = '$C' and addon_code = '$KA1'")" = "1|true" ] \
  && ok "the hand over: the add-on's one row runs on to the new period's end (never a second current row)" || bad "C add-on 1: $(q "select starts_at, stop_at, status from public.business_addons where business_id = '$C' and addon_code = '$KA1'")"
[ "$(q "select count(*) || '|' || bool_and(catalog_version = public.zella_renewal_catalog()) || '|' || bool_and(starts_at = (select period_start from public.renewal_checkouts where id = '$CK3')) from public.business_addons where business_id = '$C' and addon_code = '$KA2'")" = "1|true|true" ] \
  && ok "a new add-on on a Custom checkout is granted from the price list's version" || bad "C add-on 2: $(q "select catalog_version, starts_at from public.business_addons where business_id = '$C' and addon_code = '$KA2'")"
CK4=$(as "$O" "select public.zella_owner_renewal_checkout_start('$CC', 'custom', 'monthly', '[{\"code\":\"$KA1\"}]'::jsonb, 'key-custom-03', '$(hash $((320000 + KP1)))') ->> 'checkout_id'")
q "insert into public.business_addons (business_id, catalog_version, addon_code, quantity, status, starts_at, stop_at, quantity_after_stop)
   values ('$CC', public.zella_renewal_catalog(), '$KA1', 1, 'active', now(), null, null)" > /dev/null || bad "fixture CC admin add-on"
KPAY=$(cpay $CC "$CK4" pi_customC2 $((320000 + KP1)) cus_renew12)
[ "$(q "select status from public.renewal_checkouts where id = '$CK4'")|$(q "select count(*) from public.business_addons where business_id = '$CC' and addon_code = '$KA1'")|$(q "select count(*) from public.audit_logs where entity_id = '$CK4' and action = 'billing.renewal_addon_already_active' and (new_data ->> 'amount_minor')::bigint = $KP1")" = "paid|1|1" ] \
  && ok "an add-on made current between the start and the payment: the payment applies, never granted twice, recorded for review with its amount" || bad "CC: $KPAY"
[ "$(as "$O" "select string_agg(a ->> 'code', ',' order by a ->> 'code') from jsonb_array_elements(public.zella_owner_renewal_checkout('$C') -> 'owned_addons') a")" = "$(printf '%s\n' "$KA1" "$KA2" | sort | paste -sd,)" ] \
  && ok "the offer lists the add-ons the business already has, so their switches start on" || bad "owned add-ons: $(as "$O" "select public.zella_owner_renewal_checkout('$C') -> 'owned_addons'")"
# D-331 (owner, 21 Dec 2026): with automatic payment off, an add-on that keeps running is paid in the renewal with the
# plan, switched on by default; switched off, it stops at the end of the period already paid for, once paid
# two add-ons Nova prices (from the price list in force), and their prices
read -r VA1 VP1 VA2 VP2 <<< "$(q "select string_agg(ad.addon_code || ' ' || coalesce(ap.price_cents, ad.price_cents), ' ' order by ad.addon_code)
   from (select ad.* from public.pricing_addons ad join public.pricing_addon_plans ap on ap.catalog_version = ad.catalog_version and ap.addon_code = ad.addon_code
          join public.pricing_plans pp on pp.catalog_version = ap.catalog_version and pp.plan_code = ap.plan_code and pp.tier = 'nova'
         where ad.catalog_version = public.zella_renewal_catalog() and ad.billing = 'monthly' and ap.availability = 'price' and coalesce(ap.price_cents, ad.price_cents) > 0
         order by ad.addon_code limit 2) ad
   join public.pricing_addon_plans ap on ap.catalog_version = ad.catalog_version and ap.addon_code = ad.addon_code
   join public.pricing_plans pp on pp.catalog_version = ap.catalog_version and pp.plan_code = ap.plan_code and pp.tier = 'nova'")"
[ -n "$VA2" ] || bad "no two add-ons priced for Nova in the price list"
for b in $V1 $V2; do
  # VA1 open ended (an admin added it, it runs on); VA2 paid to the period's end (a renewal's or going live's row)
  q "insert into public.business_addons (business_id, catalog_version, addon_code, quantity, status, starts_at, stop_at, quantity_after_stop)
     select '$b', public.zella_renewal_catalog(), '$VA1', 1, 'active', current_period_start, null, null from public.subscriptions where business_id = '$b';
     insert into public.business_addons (business_id, catalog_version, addon_code, quantity, status, starts_at, stop_at, quantity_after_stop)
     select '$b', public.zella_renewal_catalog(), '$VA2', 1, 'active', current_period_start, current_period_end, 0 from public.subscriptions where business_id = '$b'" > /dev/null || bad "fixture D-331 add-ons $b"
done
run=$(as "$O" "select string_agg(a ->> 'code' || ':' || (a #>> '{plans,nova,status}') || ':' || coalesce(a #>> '{plans,nova,monthly_minor}', '') || ':' || ((a ->> 'stops_at')::timestamptz = (select current_period_end from public.subscriptions where business_id = '$V1')), ',' order by a ->> 'code')
   from jsonb_array_elements(public.zella_owner_renewal_checkout('$V1') -> 'running_addons') a")
[ "$run" = "$VA1:renewing:$VP1:true,$VA2:renewing:$VP2:true" ] && ok "D-331: the offer lists the add-ons that keep running, renewing on Nova at their price, stopping at the period's end if switched off" || bad "running add-ons: $run"
# each plan says what happens to them: renewing at a price, included, or ending (the price list decides which)
exp=$(q "select string_agg(t.tier || ':' || coalesce(case ap.availability when 'price' then 'renewing' when 'included' then 'included' end, 'ending'), ',' order by t.tier)
   from (values ('core'), ('nova'), ('apex')) t(tier) join public.pricing_plans pp on pp.catalog_version = public.zella_renewal_catalog() and pp.tier = t.tier
   left join public.pricing_addon_plans ap on ap.catalog_version = pp.catalog_version and ap.plan_code = pp.plan_code and ap.addon_code = '$VA2' and ap.availability in ('price', 'included')")
got=$(as "$O" "select string_agg(k || ':' || (v ->> 'status'), ',' order by k) from jsonb_array_elements(public.zella_owner_renewal_checkout('$V1') -> 'running_addons') a, jsonb_each(a -> 'plans') e(k, v) where a ->> 'code' = '$VA2'")
[ "$got" = "$exp" ] && ok "D-331: for each plan, a running add-on is renewing, included or ending, as the price list says ($got)" || bad "per plan: $got (expected $exp)"
VT=$((49900 + VP1 + VP2))
CV1=$(as "$O" "select public.zella_owner_renewal_checkout_start('$V1', 'nova', 'monthly', '[{\"code\":\"$VA1\"},{\"code\":\"$VA2\"}]'::jsonb, 'key-d331-v1', '$(hash $VT)') ->> 'checkout_id'")
[ -n "$CV1" ] && [ "$(q "select amount_minor || '|' || jsonb_array_length(addon_stops) || '|' || (select bool_and((a ->> 'renewing')::boolean) from jsonb_array_elements(addons) a) from public.renewal_checkouts where id = '$CV1'")" = "$VT|0|true" ] \
  && ok "D-331: running add-ons are no longer refused (ADDON_ACTIVE); renewed with the plan, in one total the owner agrees to" || bad "V1 start: $(starterr $V1 nova monthly key-d331-v1x "$(hash $VT)" "'[{\"code\":\"$VA1\"},{\"code\":\"$VA2\"}]'::jsonb")"
VS=$((49900 + VP1))
CV2=$(as "$O" "select public.zella_owner_renewal_checkout_start('$V2', 'nova', 'monthly', '[{\"code\":\"$VA1\"}]'::jsonb, 'key-d331-v2', '$(hash $VS)') ->> 'checkout_id'")
[ -n "$CV2" ] && [ "$(q "select amount_minor || '|' || addon_stops::text from public.renewal_checkouts where id = '$CV2'")" = "$VS|[{\"code\": \"$VA2\"}]" ] \
  && ok "D-331: a running add-on switched off is not charged and is recorded to stop" || bad "V2 start: $(q "select amount_minor, addon_stops from public.renewal_checkouts where id = '$CV2'") $(starterr $V2 nova monthly key-d331-v2x "$(hash $VS)" "'[{\"code\":\"$VA1\"}]'::jsonb")"
[ "$(starterr $V2 apex monthly key-d331-v2a "$(hash $VS)" "'[{\"code\":\"$VA2\"}]'::jsonb")" = "$(as "$O" "select case public.zella_owner_renewal_checkout('$V2') #>> '{running_addons,1,plans,apex,status}' when 'included' then 'ADDON_INCLUDED' else 'ADDON_NOT_OFFERED' end")" ] \
  && ok "D-331: a running add-on the new plan includes (or doesn't sell) is never charged" || bad "included running add-on charged"
# an add-on a plan doesn't sell, on that plan: ending, with a reason
read -r XA XT <<< "$(q "select ad.addon_code || ' ' || pp.tier from public.pricing_addons ad cross join public.pricing_plans pp
   where ad.catalog_version = public.zella_renewal_catalog() and pp.catalog_version = ad.catalog_version and pp.tier in ('core', 'nova', 'apex') and ad.billing = 'monthly'
     and not exists (select 1 from public.pricing_addon_plans ap where ap.catalog_version = ad.catalog_version and ap.addon_code = ad.addon_code and ap.plan_code = pp.plan_code and ap.availability in ('price', 'included'))
   order by ad.addon_code, pp.tier limit 1")"
if [ -n "$XA" ]; then
  [ "$(q "select public.zella_renewal_addon_on_plan(jsonb_populate_record(null::public.business_addons, jsonb_build_object('id', gen_random_uuid(), 'business_id', '$V2', 'catalog_version', public.zella_renewal_catalog(), 'addon_code', '$XA', 'quantity', 1, 'status', 'active', 'starts_at', now())), '$XT')::text")" = '{"reason": "not_offered", "status": "ending"}' ] \
    && ok "D-331: on a plan that doesn't sell it, a running add-on is ending (not_offered)" || bad "ending: $XA on $XT"
else ok "D-331: every monthly add-on is sold on every plan in this price list (no ending case to check)"; fi
[ "$(q "select count(*) from public.business_addons where business_id = '$V2' and stop_reason is null and status = 'active'")" = 2 ] && ok "D-331: an unpaid checkout changes no add-on" || bad "V2 changed before payment"
[ "$(starterr $V1 nova monthly key-d331-v1d "$(hash $VT)" "'[{\"code\":\"$VA1\"},{\"code\":\"$VA1\"}]'::jsonb")" = INVALID_INPUT ] && ok "D-331: a running add-on twice: refused" || bad "running twice"
VPAY=$(cpay $V1 "$CV1" pi_d331v1 $VT cus_renew14)
[ "$(q "select status from public.renewal_checkouts where id = '$CV1'")|$(q "select count(*) || '|' || count(*) filter (where stop_at is null) || '|' || count(*) filter (where stop_at = (select period_end from public.renewal_checkouts where id = '$CV1')) from public.business_addons where business_id = '$V1'")|$(q "select count(*) from public.audit_logs where entity_id = '$CV1' and action in ('billing.renewal_addon_already_active', 'billing.renewal_addon_not_renewed')")" = "paid|2|1|1|0" ] \
  && ok "D-331: paid: each running add-on keeps its one row, the open ended one runs on, the one paid to the period's end runs on to the new end" || bad "V1 pay: $VPAY $(q "select addon_code, stop_at, status from public.business_addons where business_id = '$V1'")"
VEND=$(q "select current_period_end from public.subscriptions where business_id = '$V2'")
VPAY=$(cpay $V2 "$CV2" pi_d331v2 $VS cus_renew15)
[ "$(q "select status from public.renewal_checkouts where id = '$CV2'")|$(q "select stop_reason || '|' || quantity_after_stop || '|' || (stop_at = '$VEND'::timestamptz) from public.business_addons where business_id = '$V2' and addon_code = '$VA2'")|$(q "select count(*) from public.audit_logs where entity_id = '$CV2' and action = 'billing.renewal_addon_stopped'")" = "paid|removed|0|true|1" ] \
  && ok "D-331: paid: the add-on switched off stops at the end of the period already paid for, recorded" || bad "V2 pay: $VPAY $(q "select addon_code, stop_at, stop_reason from public.business_addons where business_id = '$V2'")"
[ "$(as "$O" "select string_agg(a ->> 'code', ',') from jsonb_array_elements(public.zella_owner_renewal_checkout('$V2') -> 'running_addons') a")" != "$VA1,$VA2" ] && ok "D-331: a stopped add-on no longer renews" || bad "V2 still lists the stopped add-on"
# D-330 (owner, 20 Dec 2026, the owner's example): on Nova, due in 4 days, upgrading to Apex: Apex starts now, a new
# period from the payment (the due date moves a month on), and the 4 unused Nova days are credited against Apex's price
ADDS="'[{\"code\":\"extra_phone_number\"}]'::jsonb"
# the 4 unused Nova days (a part day counts as a day), at Nova's price over the period's length, to the cent
UNUSED=$(q "select round(49900 * (4 * 86400.0) / extract(epoch from (current_period_end - current_period_start)))::bigint from public.subscriptions where business_id = '$E'")
TOTAL=$((109900 - UNUSED + 1500)); HE=$(hash $TOTAL)
# D-350 (owner, 21 Dec 2026, "Stripe's exact total"): the credit is Stripe's, from billing-api's invoice preview recorded as
# a quote (zella_renewal_quote_record); with no quote the start refuses, so nobody is charged on our whole days figure
[ "$(starterr $E apex monthly key-change-00 "$HE" "$ADDS")" = QUOTE_REQUIRED ] && ok "D-350: an upgrade renewing early with no quote from Stripe: refused (QUOTE_REQUIRED)" || bad "no quote: $(starterr $E apex monthly key-change-00 "$HE" "$ADDS")"
[ "$(q "select public.zella_renewal_upgrade_need('$E', 'apex', 'monthly') ->> 'subscription' is not null")|$(q "select public.zella_renewal_upgrade_need('$E', 'core', 'monthly') is null")|$(q "select public.zella_renewal_upgrade_need('$E', 'nova', 'monthly') is null")" = "t|t|t" ] \
  && ok "D-350: only an upgrade renewing early needs a quote (a downgrade or the same plan has no credit)" || bad "need: $(q "select public.zella_renewal_upgrade_need('$E', 'apex', 'monthly') ->> 'subscription' is not null")|$(q "select public.zella_renewal_upgrade_need('$E', 'core', 'monthly')")|$(q "select public.zella_renewal_upgrade_need('$E', 'nova', 'monthly')")"
[ "$(q "select public.zella_renewal_quote_record('$E', 'apex', 'monthly', 109900 - $UNUSED - 20000, false) ->> 'status'")|$(q "select count(*) from public.renewal_upgrade_quotes where business_id = '$E'")|$(q "select count(*) from public.platform_alerts where kind = 'renewal_quote_gap' and business_id = '$E' and severity = 'urgent'")" = "unexpected|0|1" ] \
  && ok "D-350: a Stripe credit far from our whole days figure is not used, and the owners are alerted" || bad "far quote"
[ "$(qerr "select public.zella_renewal_quote_record('$E', 'apex', 'monthly', 109901, false)")|$(qerr "select public.zella_renewal_quote_record('$E', 'apex', 'monthly', 0, false)")|$(qerr "select public.zella_renewal_quote_record('$E', 'nova', 'monthly', 100, false)")" = "QUOTE_UNEXPECTED|QUOTE_UNEXPECTED|NOT_OFFERED" ] \
  && ok "D-350: a quote above the plan's price or of nothing, or for a choice with no credit, is refused" || bad "bad quotes"
[ "$("${P[@]}" -c "set role authenticated; select set_config('request.jwt.claims', json_build_object('sub', '$O', 'role', 'authenticated', 'aal', 'aal2')::text, false); select public.zella_renewal_quote_record('$E', 'apex', 'monthly', 100000, false)" 2>&1 | grep -c 'permission denied for function')|$("${P[@]}" -c "set role authenticated; select count(*) from public.renewal_upgrade_quotes" 2>&1 | grep -c 'permission denied for table')" = "1|1" ] \
  && ok "D-350: the quote is recorded by the server only, never by a signed in person (and the owner reads no quotes)" || bad "owner could record a quote"
# a stale quote (older than 10 minutes) is not used
q "select public.zella_renewal_quote_record('$E', 'apex', 'monthly', 109900 - $UNUSED, false); update public.renewal_upgrade_quotes set quoted_at = now() - interval '11 minutes' where business_id = '$E'" > /dev/null
[ "$(starterr $E apex monthly key-change-00 "$HE" "$ADDS")" = QUOTE_REQUIRED ] && ok "D-350: a quote older than 10 minutes is not used (QUOTE_REQUIRED: billing-api asks Stripe again)" || bad "stale quote used"
# Stripe's preview here comes to our figure (the same unused time), so the earlier totals still hold
[ "$(q "select public.zella_renewal_quote_record('$E', 'apex', 'monthly', 109900 - $UNUSED, false) ->> 'unused_credit_minor'")" = "$UNUSED" ] && ok "D-350: Stripe's quote is recorded: its credit is the plan's price less Stripe's total" || bad "quote record"
[ "$(starterr $E apex monthly key-change-01 "$(hash 111400)" "$ADDS")" = CONSENT_MISMATCH ] && ok "the words name the total less the unused days, not the full price" || bad "consent total"
CE=$(as "$O" "select public.zella_owner_renewal_checkout_start('$E', 'apex', 'monthly', $ADDS, 'key-change-01', '$HE') ->> 'checkout_id'")
[ -n "$CE" ] || bad "upgrade start: $(starterr $E apex monthly key-change-01 "$HE" "$ADDS") (expected total $TOTAL, unused $UNUSED)"
[ "$(q "select change_when || '|' || plan_amount_minor || '|' || (prorate_minor = $UNUSED) || '|' || (amount_minor = plan_amount_minor - prorate_minor + 1500) from public.renewal_checkouts where id = '$CE'")" = "now|109900|true|true" ] \
  && ok "an upgrade renewing early: at once, Apex's price less the unused Nova days ($UNUSED cents), plus the add-on" || bad "upgrade figures: $(q "select change_when, plan_amount_minor, prorate_minor, amount_minor from public.renewal_checkouts where id = '$CE'")"
[ "$(q "select prorate_at = (select quoted_at from public.renewal_upgrade_quotes where business_id = '$E' and tier = 'apex' and billing_interval = 'monthly') from public.renewal_checkouts where id = '$CE'")" = t ] \
  && ok "D-350: the checkout keeps the moment of Stripe's quote it was priced from" || bad "prorate_at"
[ "$(as "$O" "select (x -> 'unused_credit' ->> 'days') || '|' || (x -> 'unused_credit' ->> 'amount_minor') from public.zella_owner_renewal_checkout('$E') x")" = "4|$UNUSED" ] \
  && ok "the offer tells the screen the credit for the 4 unused days, so its total and the start's agree" || bad "offer credit: $(as "$O" "select public.zella_owner_renewal_checkout('$E') -> 'unused_credit'")"
# what each choice means, for the screen (D-330): Apex starts now less the 4 unused days, due a month on; Nova (the same
# plan) and Core (a downgrade) start at the renewal date; each plan's limits from the price list
OFF=$(as "$O" "select public.zella_owner_renewal_checkout('$E')")
[ "$(jq -r '.plans[] | select(.tier == "apex") | .choices.monthly | [.starts, (.unused_credit_minor|tostring), (.unused_days|tostring), (.total_minor|tostring)] | join("|")' <<< "$OFF")" = "now|$UNUSED|4|$((109900 - UNUSED))" ] \
  && ok "the offer: Apex monthly starts now, 4 unused days credited, the total less the credit" || bad "apex choice: $(jq -c '.plans[] | select(.tier == "apex") | .choices' <<< "$OFF")"
[ "$(q "select (('$(jq -r '.plans[] | select(.tier == "apex") | .choices.monthly.due_at' <<< "$OFF")')::timestamptz - (now() + interval '1 month')) < interval '1 minute'")" = t ] \
  && ok "the offer: Apex's next due date is a month from today (the due date moves)" || bad "apex due"
[ "$(jq -r '[.plans[] | select(.tier == "nova" or .tier == "core") | .choices.monthly | .starts + ":" + (.unused_credit_minor|tostring)] | join("|")' <<< "$OFF")" = "renewal_date:0|renewal_date:0" ] \
  && [ "$(q "select '$(jq -r '.plans[] | select(.tier == "nova") | .choices.monthly.due_at' <<< "$OFF")'::timestamptz = current_period_end + interval '1 month' from public.subscriptions where business_id = '$E'")" = t ] \
  && ok "the offer: the same plan and a downgrade start at the renewal date, no credit, due a period after it" || bad "nova/core choices: $(jq -c '[.plans[] | {tier, choices}]' <<< "$OFF")"
[ "$(jq -r '.plans[] | select(.tier == "apex") | .limits | [.minutes, .texts, .emails, .users, .phone_numbers, .concurrent_calls] | map(tostring) | join("|")' <<< "$OFF")" \
    = "$(q "select string_agg(coalesce(case when unlimited then 'unlimited' else value::text end, 'null'), '|' order by array_position(array['minutes','texts','emails','users','phone_numbers_included','concurrent_calls'], limit_key))
          from public.pricing_plan_limits where catalog_version = public.zella_renewal_catalog() and plan_code = 'plan_apex' and limit_key in ('minutes','texts','emails','users','phone_numbers_included','concurrent_calls')")" ] \
  && ok "the offer: each plan's limits from the price list (minutes, texts, emails, users, numbers, calls at once)" || bad "limits: $(jq -c '.plans[] | select(.tier == "apex") | .limits' <<< "$OFF")"
[ "$(as "$O" "select public.zella_owner_renewal_checkout_start('$E', 'apex', 'monthly', $ADDS, 'key-change-02', '$HE') ->> 'checkout_id'")|$(q "select count(*) from public.billing_outbox where kind = 'renewal_payment' and business_id = '$E'")" = "$CE|1" ] \
  && ok "the same upgrade started again while it waits: the waiting checkout answers, one payment" || bad "upgrade reuse: $(starterr $E apex monthly key-change-02 "$HE" "$ADDS")"
AMT=$(q "select amount_minor from public.renewal_checkouts where id = '$CE'")
OE=$(q "select id from public.billing_outbox where local_id = '$CE' and kind = 'renewal_payment'")
[ "$(q "select body ->> 'amount' from public.billing_outbox where id = '$OE'")" = "$AMT" ] && ok "one PaymentIntent for that total" || bad "pi amount"
q "update public.billing_outbox set stripe_id = 'pi_changeE', response = '{\"id\":\"pi_changeE\",\"livemode\":false}'::jsonb, status = 'sent' where id = '$OE';
   select public.zella_stripe_after_renewal_payment(b) from public.billing_outbox b where b.id = '$OE'" > /dev/null
EE=$(ev evt_change | head -1)
[ "$(pay "$EE" pi_changeE "$AMT" cus_renew8 "$CE")" = applied ] && ok "the payment applies" || bad "change pay: $(payerr "$EE" pi_changeE "$AMT" cus_renew8 "$CE")"
[ "$(q "select (current_period_start > now() - interval '1 minute') || '|' || (current_period_end = current_period_start + interval '1 month') from public.subscriptions where business_id = '$E'")" = "true|true" ] \
  && ok "the new period starts at the payment and the due date moves a month on (Dec 23 to Jan 23 in the owner's example)" || bad "upgrade dates: $(q "select current_period_start, current_period_end from public.subscriptions where business_id = '$E'")"
[ "$(q "select tier from public.zella_billing_plan_current('$E')")" = apex ] && ok "Apex is in effect at once" || bad "upgrade version: $(q "select tier, effective_from from public.business_plans where business_id = '$E'")"
[ "$(q "select (body ->> 'amount')::bigint = -(109900 - (select prorate_minor from public.renewal_checkouts where id = '$CE')) from public.billing_outbox where kind = 'renewal_credit' and local_id = '$CE'")" = t ] \
  && ok "the credit is Apex less the unused days (what Stripe's switch invoice comes to); the add-on is never on it" || bad "credit amount"
[ "$(q "select count(*) || '|' || min(addon_code) || '|' || bool_and(starts_at = (select period_start from public.renewal_checkouts where id = '$CE') and stop_at = (select period_end from public.renewal_checkouts where id = '$CE')) from public.business_addons where business_id = '$E'")" = "1|extra_phone_number|true" ] \
  && ok "the add-on is granted for the new period" || bad "add-on grant"
PR=$(q "select id from public.billing_outbox where kind = 'renewal_price' and local_id = '$CE'")
[ "$(q "select (body ->> 'unit_amount') || '|' || (body #>> '{recurring,interval}') || '|' || (body ->> 'product') from public.billing_outbox where id = '$PR'")" = "109900|month|prod_renew8" ] && ok "Apex's Stripe Price is made through the outbox" || bad "price command"
q "update public.billing_outbox set stripe_id = 'price_apexE', response = '{\"id\":\"price_apexE\",\"livemode\":false}'::jsonb, status = 'sent' where id = '$PR';
   select public.zella_stripe_after_renewal_price(b) from public.billing_outbox b where b.id = '$PR'" > /dev/null
sw=$(q "select body from public.billing_outbox where kind = 'renewal_switch' and local_id = '$CE'")
[ "$(jq -r '[.items[0].id, .items[0].price, .proration_behavior, .billing_cycle_anchor, (has("proration_date")|tostring), (.expand|join(","))] | join("|")' <<< "$sw")|$(q "select count(*) from public.billing_outbox where kind = 'renewal_schedule' and local_id = '$CE'")" = "si_0000a8|price_apexE|always_invoice|now|false|latest_invoice|0" ] \
  && ok "Stripe switches to Apex at once with a new cycle, crediting the unused time as of now (never proration_date with billing_cycle_anchor now: Stripe refuses the pair); no schedule" || bad "upgrade switch: $sw"
# D-350: the switch's answer carries its invoice (expanded); what the owner paid for the plan is Apex less the quoted credit
PAIDP=$(q "select plan_amount_minor - prorate_minor from public.renewal_checkouts where id = '$CE'")
swdone() { q "update public.renewal_checkouts set change_status = 'pending' where id = '$CE';
   update public.billing_outbox set status = 'sent', response = '$1'::jsonb where kind = 'renewal_switch' and local_id = '$CE';
   select public.zella_stripe_after_renewal_switch(b) from public.billing_outbox b where b.kind = 'renewal_switch' and b.local_id = '$CE'" > /dev/null; }
swdone '{"id":"sub_x"}'
[ "$(q "select change_status from public.renewal_checkouts where id = '$CE'")|$(q "select count(*) from public.platform_alerts where kind = 'renewal_switch_unchecked' and business_id = '$E'")" = "done|1" ] \
  && ok "the change is done once Stripe switched; an answer with no invoice to compare is an alert for a person" || bad "change done"
swdone "{\"id\":\"sub_x\",\"latest_invoice\":{\"id\":\"in_big\",\"status\":\"open\",\"total\":$((PAIDP + 5000)),\"amount_remaining\":5000}}"
[ "$(q "select stripe_gap_minor from public.renewal_checkouts where id = '$CE'")|$(q "select count(*) from public.platform_alerts where kind = 'renewal_switch_gap' and business_id = '$E' and severity = 'urgent'")|$(q "select count(*) from public.billing_outbox where kind = 'renewal_rounding' and local_id = '$CE'")" = "5000|1|0" ] \
  && ok "D-350: Stripe's switch invoice far above what the owner paid: an urgent alert, nothing done automatically" || bad "big gap: $(q "select stripe_gap_minor from public.renewal_checkouts where id = '$CE'")"
swdone "{\"id\":\"sub_x\",\"latest_invoice\":{\"id\":\"in_small\",\"status\":\"paid\",\"total\":$((PAIDP - 3)),\"amount_remaining\":0}}"
[ "$(q "select stripe_gap_minor from public.renewal_checkouts where id = '$CE'")|$(q "select count(*) from public.billing_outbox where kind = 'renewal_rounding' and local_id = '$CE'")" = "-3|0" ] \
  && ok "D-350: Stripe's total a few cents lower: nothing to do (the credit left over lowers the next invoice)" || bad "lower gap"
swdone "{\"id\":\"sub_x\",\"latest_invoice\":{\"id\":\"in_small\",\"status\":\"open\",\"total\":$((PAIDP + 47)),\"amount_remaining\":47}}"
[ "$(q "select stripe_gap_minor from public.renewal_checkouts where id = '$CE'")|$(q "select method || ' ' || path || ' ' || body::text from public.billing_outbox where kind = 'renewal_rounding' and local_id = '$CE'")|$(q "select count(*) from public.audit_logs where entity_id = '$CE' and action = 'billing.renewal_rounding_absorbed'")" = '47|POST /v1/invoices/in_small/pay {"paid_out_of_band": true}|1' ] \
  && ok "D-350: the seconds between the quote and the switch left 47 cents open on Stripe's invoice: marked paid outside Stripe, so the owner pays exactly what was shown" || bad "small open gap: $(q "select path, body from public.billing_outbox where kind = 'renewal_rounding' and local_id = '$CE'")"
swdone "{\"id\":\"sub_x\",\"latest_invoice\":{\"id\":\"in_small\",\"status\":\"open\",\"total\":$((PAIDP + 47)),\"amount_remaining\":47}}"
[ "$(q "select count(*) from public.billing_outbox where kind = 'renewal_rounding' and local_id = '$CE'")" = 1 ] && ok "D-350: the same answer twice: one rounding command (its own key)" || bad "rounding twice"
q "delete from public.billing_outbox where kind = 'renewal_rounding' and local_id = '$CE'" > /dev/null
swdone "{\"id\":\"sub_x\",\"latest_invoice\":{\"id\":\"in_bal\",\"status\":\"paid\",\"total\":$((PAIDP + 47)),\"amount_remaining\":0,\"ending_balance\":47}}"
[ "$(q "select path || ' ' || (body ->> 'amount') from public.billing_outbox where kind = 'renewal_rounding' and local_id = '$CE'")" = "/v1/customers/cus_renew8/balance_transactions -47" ] \
  && ok "D-350: the few cents left owing on the customer's balance instead: credited back" || bad "balance gap: $(q "select path, body from public.billing_outbox where kind = 'renewal_rounding' and local_id = '$CE'")"
q "delete from public.billing_outbox where kind = 'renewal_rounding' and local_id = '$CE'" > /dev/null
# CodeAnt on #934 (5005962697): the balance credit only for a proven case; anything else is an urgent alert, never a credit
swdone "{\"id\":\"sub_x\",\"latest_invoice\":{\"id\":\"in_draft\",\"status\":\"draft\",\"total\":$((PAIDP + 6)),\"amount_remaining\":$((PAIDP + 6)),\"ending_balance\":null}}"
[ "$(q "select path || ' ' || (body ->> 'amount') from public.billing_outbox where kind = 'renewal_rounding' and local_id = '$CE'")" = "/v1/customers/cus_renew8/balance_transactions -6" ] \
  && ok "#934: a draft switch invoice (the balance is applied when Stripe finalizes it, sandbox 21 Dec): the 6 cents credited" || bad "draft gap: $(q "select path, body from public.billing_outbox where kind = 'renewal_rounding' and local_id = '$CE'")"
q "delete from public.billing_outbox where kind = 'renewal_rounding' and local_id = '$CE'" > /dev/null
unproven() { swdone "$1"; [ "$(q "select count(*) from public.billing_outbox where kind = 'renewal_rounding' and local_id = '$CE'")|$(q "select count(*) from public.platform_alerts where kind = 'renewal_switch_rounding_unproven' and business_id = '$E' and severity = 'urgent' and resolved_at is null")" = "0|1" ] \
  && ok "$2" || bad "$2: $(q "select count(*) from public.billing_outbox where kind = 'renewal_rounding' and local_id = '$CE'") commands, $(q "select count(*) from public.platform_alerts where kind = 'renewal_switch_rounding_unproven' and business_id = '$E'") alerts"
  q "delete from public.platform_alerts where kind = 'renewal_switch_rounding_unproven' and business_id = '$E'; delete from public.billing_outbox where kind = 'renewal_rounding' and local_id = '$CE'" > /dev/null; }
unproven "{\"id\":\"sub_x\",\"latest_invoice\":{\"id\":\"in_owed\",\"status\":\"open\",\"total\":$((PAIDP + 47)),\"amount_remaining\":$((PAIDP + 47))}}" \
  "#934: an open invoice still owing more than the few cents (the credit not applied): no balance credit (it would count twice), an urgent alert"
unproven "{\"id\":\"sub_x\",\"latest_invoice\":{\"id\":\"in_paid\",\"status\":\"paid\",\"total\":$((PAIDP + 47)),\"amount_remaining\":0,\"ending_balance\":0}}" \
  "#934: paid with nothing left on the balance (the card paid the cents): no credit, an urgent alert"
unproven "{\"id\":\"sub_x\",\"latest_invoice\":{\"id\":\"in_paid\",\"status\":\"paid\",\"total\":$((PAIDP + 47)),\"amount_remaining\":0}}" \
  "#934: paid with no balance shown: no credit, an urgent alert"
unproven "{\"id\":\"sub_x\",\"latest_invoice\":{\"id\":\"in_void\",\"status\":\"void\",\"total\":$((PAIDP + 47)),\"amount_remaining\":0}}" \
  "#934: a void switch invoice: no credit, an urgent alert"
unproven "{\"id\":\"sub_x\",\"latest_invoice\":{\"id\":\"in_bal2\",\"status\":\"paid\",\"total\":$((PAIDP + 47)),\"amount_remaining\":0,\"ending_balance\":30}}" \
  "#934: paid with a balance that isn't the gap: no credit, an urgent alert"
q "update public.renewal_checkouts set change_status = 'done' where id = '$CE'" > /dev/null
E2=$(ev evt_change2 | head -1)
[ "$(pay "$E2" pi_changeE "$AMT" cus_renew8 "$CE")" = applied ] && [ "$(q "select count(*) from public.business_plans where business_id = '$E'")|$(q "select count(*) from public.business_addons where business_id = '$E'")|$(q "select count(*) from public.billing_outbox where kind in ('renewal_price', 'renewal_credit', 'renewal_switch') and local_id = '$CE'")|$(q "select count(*) from public.payments where external_payment_id = 'pi_changeE'")" = "2|1|3|1" ] \
  && ok "the same payment again: nothing charged, credited, granted or switched twice" || bad "upgrade idempotent"
# a downgrade renewing early (Apex to Nova): it starts at the renewal date, through a subscription schedule (D-160)
HG=$(hash 49900)
CG=$(as "$O" "select public.zella_owner_renewal_checkout_start('$G', 'nova', 'monthly', '[]'::jsonb, 'key-downgr-02', '$HG') ->> 'checkout_id'")
[ "$(q "select change_when || '|' || prorate_minor || '|' || amount_minor || '|' || (period_start = (select current_period_end from public.subscriptions where business_id = '$G')) from public.renewal_checkouts where id = '$CG'")" = "renewal|0|49900|true" ] \
  && ok "a downgrade renewing early: Nova's full price for the next period, from the renewal date" || bad "downgrade figures: $(starterr $G nova monthly key-downgr-02 "$HG")"
OG=$(q "select id from public.billing_outbox where local_id = '$CG' and kind = 'renewal_payment'")
q "update public.billing_outbox set stripe_id = 'pi_downG', response = '{\"id\":\"pi_downG\",\"livemode\":false}'::jsonb, status = 'sent' where id = '$OG';
   select public.zella_stripe_after_renewal_payment(b) from public.billing_outbox b where b.id = '$OG'" > /dev/null
EG=$(ev evt_downG | head -1)
[ "$(pay "$EG" pi_downG 49900 cus_renew13 "$CG")" = applied ] && [ "$(q "select tier from public.zella_billing_plan_current('$G')")" = apex ] \
  && ok "paid: Apex stays in effect until the renewal date" || bad "downgrade version $(q "select tier from public.zella_billing_plan_current('$G')")"
PG=$(q "select id from public.billing_outbox where kind = 'renewal_price' and local_id = '$CG'")
q "update public.billing_outbox set stripe_id = 'price_novaG', response = '{\"id\":\"price_novaG\",\"livemode\":false}'::jsonb, status = 'sent' where id = '$PG';
   select public.zella_stripe_after_renewal_price(b) from public.billing_outbox b where b.id = '$PG'" > /dev/null
SC=$(q "select id from public.billing_outbox where kind = 'renewal_schedule' and local_id = '$CG'")
[ -n "$SC" ] && ok "a subscription schedule is asked for" || bad "no schedule"
# (the period as Stripe has it, a month up to the renewal date: our own row already moved to the new period at payment, and
# a phase that ends where it starts is refused since sql/zella_stripe_schedule_phases.sql)
END=$(q "select extract(epoch from period_start - interval '1 month')::bigint || '|' || extract(epoch from period_start)::bigint from public.renewal_checkouts where id = '$CG'")
q "update public.billing_outbox set stripe_id = 'sub_sched_G', status = 'sent', response = jsonb_build_object('id', 'sub_sched_G', 'phases', jsonb_build_array(jsonb_build_object(
     'start_date', ${END%%|*}, 'end_date', ${END##*|}, 'items', jsonb_build_array(jsonb_build_object('price', 'price_old_0000b0'))))) where id = '$SC';
   select public.zella_stripe_after_renewal_schedule(b) from public.billing_outbox b where b.id = '$SC'" > /dev/null
ph=$(q "select body from public.billing_outbox where kind = 'renewal_phases' and local_id = '$CG'")
[ "$(jq -r '[.end_behavior, .proration_behavior, .phases[0].items[0].price, (.phases[0].end_date|tostring), .phases[1].items[0].price, .phases[1].duration.interval, (.phases[1].duration.interval_count|tostring), .phases[1].billing_cycle_anchor, (.phases[1]|has("iterations")|tostring)] | join("|")' <<< "$ph")" = "release|none|price_old_0000b0|${END##*|}|price_novaG|month|1|phase_start|false" ] \
  && ok "the schedule: Apex until the renewal date, then Nova for one month (duration, never phases[iterations]: Stripe refuses it) anchored at the phase's start, no proration, then released" || bad "phases: $ph"
q "update public.billing_outbox set status = 'sent' where kind = 'renewal_phases' and local_id = '$CG';
   select public.zella_stripe_after_renewal_phases(b) from public.billing_outbox b where b.kind = 'renewal_phases' and b.local_id = '$CG'" > /dev/null
[ "$(q "select change_status from public.renewal_checkouts where id = '$CG'")" = done ] && ok "the downgrade is done once the schedule is set" || bad "downgrade done"

# The renewal plan change's paid invoice (sql/zella_renewal_change_invoice.sql; Stripe sandbox re-run, 21 Dec 2026):
# Stripe bills a renewal plan change as billing_reason subscription_update, settled from the renewal credit (amount paid
# 0). Without the file it goes to the plan change grant, which raises BINDING (no billing_plan_changes row).
RMD5=$(q "select md5(pg_get_functiondef('public.zella_stripe_grant_subscription_update(jsonb,jsonb)'::regprocedure))")
q "insert into public.billing_stripe_links (stripe_id, kind, business_id, livemode) values ('sub_0000a8', 'subscription', '$E', false), ('sub_0000b0', 'subscription', '$G', false)
     on conflict do nothing;
   insert into public.billing_stripe_links (stripe_id, kind, business_id, livemode, local_kind, local_id, expected_amount_minor)
     select 'price_old_' || right(b.id::text, 6), 'price', b.id, false, 'plan_price', p.id, p.price_cents from public.businesses b
       join public.business_plans p on p.business_id = b.id and p.version = 1 where b.id in ('$E', '$G') on conflict do nothing" > /dev/null || bad "change invoice links"
inv() { # id, subscription, customer, total, lines (jsonb)
  printf '%s' "jsonb_build_object('id', '$1', 'object', 'invoice', 'status', 'paid', 'currency', 'usd', 'livemode', false, 'billing_reason', 'subscription_update',
    'subscription', '$2', 'customer', '$3', 'total', $4, 'amount_due', 0, 'amount_paid', 0, 'lines', jsonb_build_object('has_more', false, 'data', $5))"; }
line() { printf '%s' "jsonb_build_object('price', jsonb_build_object('id', '$1'), 'amount', $2, 'quantity', 1, 'period', jsonb_build_object('start', extract(epoch from now())::bigint, 'end', extract(epoch from now() + interval '1 month')::bigint))"; }
invev() { q "insert into public.billing_events (provider, external_event_id, type, data, status, event_created_at) values ('stripe', '$1', 'invoice.paid', '{}'::jsonb, 'received', now()) returning id" | head -1; }
paidinv() { q "select public.zella_stripe_on_invoice_paid(e, $2) from public.billing_events e where e.id = '$1'"; }
paidinverr() { "${P[@]}" -c "select public.zella_stripe_on_invoice_paid(e, $2) from public.billing_events e where e.id = '$1'" 2>&1 | code; }
# the schedule's renewal invoice (Apex to Nova at the renewal moment): Nova's price for the period, settled from the credit
GI=$(inv in_changeG1 sub_0000b0 cus_renew13 49900 "jsonb_build_array($(line price_novaG 49900))")
GE=$(invev evt_changeG1)
if ! zown_now; then
[ "$(paidinverr "$GE" "$GI")" = BINDING ] && ok "before the file: a renewal plan change invoice goes to the plan change grant and is refused (BINDING)" || bad "before: $(paidinverr "$GE" "$GI")"
[ "$(PGOPTIONS="-c default_transaction_isolation=repeatable\\ read" "${P[@]}" -f "$F2" 2>&1 | code)" = ISOLATION_REQUIRED ] && ok "change invoice file: refuses repeatable read" || bad "F2 repeatable read"
"${P[@]}" -f "$F2" > /dev/null 2>&1 && ok "change invoice file applies" || bad "F2 apply: $("${P[@]}" -f "$F2" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$F2" > /dev/null 2>&1 && ok "change invoice file applies twice" || bad "F2 second apply: $("${P[@]}" -f "$F2" 2>&1 | grep -m1 ERROR)"
[ "$(q "select md5(pg_get_functiondef('public.zella_stripe_grant_subscription_update(jsonb,jsonb)'::regprocedure))")" = 884a143da2028b0d938fd90c8945fcbb ] && ok "the subscription_update router is this file's version" || bad "router md5"
fi
GPER=$(q "select count(*) from public.billing_periods where business_id = '$G'")
[ "$(paidinv "$GE" "$GI")" = applied ] && ok "the schedule's renewal invoice (subscription_update, settled from the credit) applies" || bad "G invoice: $(paidinverr "$GE" "$GI")"
[ "$(q "select count(*) from public.renewal_change_invoices where stripe_invoice_id = 'in_changeG1' and checkout_id = '$CG'")|$(q "select (select business_plan_id from public.billing_periods where id = (select period_id from public.renewal_change_invoices where stripe_invoice_id = 'in_changeG1')) = to_plan_id from public.renewal_checkouts where id = '$CG'")|$(q "select count(*) from public.allowance_buckets k join public.renewal_change_invoices r on r.period_id = k.period_id where r.stripe_invoice_id = 'in_changeG1' and k.kind = 'plan'")" = "1|t|3" ] \
  && ok "the period the renewal paid for is opened on Nova's version, with its allowances" || bad "G grant: $(q "select * from public.renewal_change_invoices")"
GB=$(q "select count(*) from public.allowance_buckets where business_id = '$G'")
GE2=$(invev evt_changeG2)
[ "$(paidinv "$GE2" "$GI")|$(q "select count(*) from public.allowance_buckets where business_id = '$G'")|$(q "select count(*) from public.renewal_change_invoices where business_id = '$G'")|$(q "select count(*) from public.audit_logs where entity_id = '$CG' and action = 'billing.renewal_change_invoice_paid'")" = "applied|$GB|1|1" ] \
  && ok "the same invoice.paid again: nothing granted twice" || bad "G replay"
# the D-330 switch's invoice: Apex less Stripe's credit (6 cents of drift absorbed), with the old Nova price's credit line
SWT=$((PAIDP + 6))
EI=$(inv in_changeE1 sub_0000a8 cus_renew8 $SWT "jsonb_build_array($(line price_old_0000a8 "-$((109900 - SWT))"), $(line price_apexE 109900))")
EE=$(invev evt_changeE1)
[ "$(paidinv "$EE" "$EI")|$(q "select count(*) from public.renewal_change_invoices where stripe_invoice_id = 'in_changeE1' and checkout_id = '$CE' and total_minor = $SWT")" = "applied|1" ] \
  && ok "the D-330 switch's invoice (the new Price less Stripe's credit for the old one, within the absorbed drift) applies once" || bad "E invoice: $(paidinverr "$EE" "$EI")"
EE2=$(invev evt_changeE2)
[ "$(paidinv "$EE2" "$EI")|$(q "select count(*) from public.renewal_change_invoices where business_id = '$E'")" = "applied|1" ] && ok "the switch's invoice again: nothing twice" || bad "E replay"
# refused: a total outside the drift, a Price that is neither the new nor the old plan's, lines that don't add up
EB=$(inv in_changeE9 sub_0000a8 cus_renew8 $((PAIDP + 5000)) "jsonb_build_array($(line price_old_0000a8 "-$((109900 - PAIDP - 5000))"), $(line price_apexE 109900))")
EBE=$(invev evt_changeE9)
[ "$(paidinverr "$EBE" "$EB")|$(q "select count(*) from public.renewal_change_invoices where stripe_invoice_id = 'in_changeE9'")" = "BINDING|0" ] && ok "a switch invoice far from what the owner paid: BINDING, nothing granted" || bad "wrong amount: $(paidinverr "$EBE" "$EB")"
EP=$(inv in_changeE8 sub_0000a8 cus_renew8 $SWT "jsonb_build_array($(line price_someone_else "-$((109900 - SWT))"), $(line price_apexE 109900))")
EPE=$(invev evt_changeE8)
[ "$(paidinverr "$EPE" "$EP")" = BINDING ] && ok "a line with a Price that is neither the new nor the old plan's: BINDING" || bad "wrong price: $(paidinverr "$EPE" "$EP")"
GW=$(inv in_changeG9 sub_0000b0 cus_renew13 49800 "jsonb_build_array($(line price_novaG 49800))")
GWE=$(invev evt_changeG9)
[ "$(paidinverr "$GWE" "$GW")" = BINDING ] && ok "the schedule's invoice at another amount than the plan paid for: BINDING" || bad "G wrong amount"
GS=$(inv in_changeG8 sub_0000b0 cus_renew13 49900 "jsonb_build_array($(line price_novaG 40000))")
GSE=$(invev evt_changeG8)
[ "$(paidinverr "$GSE" "$GS")" = BINDING ] && ok "lines that don't add up to the total: BINDING" || bad "G sum"
# CodeAnt on #934 (5005962679): a line with no amount made the sum null, so the check never raised; now BINDING
GN=$(inv in_changeG7 sub_0000b0 cus_renew13 49900 "jsonb_build_array($(line price_novaG 49900) - 'amount')")
GNE=$(invev evt_changeG7)
[ "$(paidinverr "$GNE" "$GN")|$(q "select count(*) from public.renewal_change_invoices where stripe_invoice_id = 'in_changeG7'")" = "BINDING|0" ] && ok "#934: a line with no amount: BINDING, nothing granted" || bad "G no amount: $(paidinverr "$GNE" "$GN")"
GN2=$(inv in_changeG6 sub_0000b0 cus_renew13 49900 "jsonb_build_array($(line price_novaG 49900) || jsonb_build_object('amount', null))")
GNE2=$(invev evt_changeG6)
[ "$(paidinverr "$GNE2" "$GN2")|$(q "select count(*) from public.renewal_change_invoices where stripe_invoice_id = 'in_changeG6'")" = "BINDING|0" ] && ok "#934: a line whose amount is null: BINDING, nothing granted" || bad "G null amount: $(paidinverr "$GNE2" "$GN2")"
# a subscription_update with none of a renewal checkout's Prices still goes the old way (the plan change grant)
[ "$(q "select public.zella_renewal_change_invoice($(inv in_other1 sub_0000a8 cus_renew8 100 "jsonb_build_array($(line price_old_0000a8 100))"), jsonb_build_object('business_id', '$E', 'subscription', 'sub_0000a8'))")" = f ] \
  && ok "an update invoice with no renewal Price is not a renewal plan change (the old path decides)" || bad "not ours"
OI=$(inv in_other2 sub_0000a8 cus_renew8 100 "jsonb_build_array($(line price_old_0000a8 100))")
OE=$(invev evt_other2)
[ "$("${P[@]}" -c "select public.zella_stripe_on_invoice_paid(e, $OI) from public.billing_events e where e.id = '$OE'" 2>&1 | grep -c 'a plan change invoice with no confirmed change')" = 1 ] \
  && ok "it reaches the plan change grant, as before (here BINDING: no confirmed change)" || bad "old path: $("${P[@]}" -c "select public.zella_stripe_on_invoice_paid(e, $OI) from public.billing_events e where e.id = '$OE'" 2>&1 | tail -1)"
[ "$(aserr "$O" "select public.zella_renewal_change_invoice('{}'::jsonb, '{}'::jsonb)")" = "" ] && [ "$("${P[@]}" -c "set role authenticated; select public.zella_renewal_change_invoice('{}'::jsonb, '{}'::jsonb)" 2>&1 | grep -c 'permission denied')" = 1 ] \
  && ok "the change invoice grant is the server's only" || bad "change invoice callable"
if ! zown_now; then
# its rollback: refused while an invoice was granted through it, then exact, twice
[ "$(ferr "$RB2")" = ROLLBACK_IN_USE ] && ok "change invoice rollback refused while an invoice was granted through it" || bad "RB2 in use: $(ferr "$RB2")"
q "delete from public.renewal_change_invoices" > /dev/null
"${P[@]}" -f "$RB2" > /dev/null 2>&1 && [ "$(q "select md5(pg_get_functiondef('public.zella_stripe_grant_subscription_update(jsonb,jsonb)'::regprocedure))")" = "$RMD5" ] \
  && [ "$(q "select to_regclass('public.renewal_change_invoices') is null and to_regprocedure('public.zella_renewal_change_invoice(jsonb,jsonb)') is null and not exists (select 1 from public.zella_function_archive where migration = 'zella_renewal_change_invoice')")" = t ] \
  && ok "change invoice rollback is exact: the router back to production's version, the table, function and archive gone" || bad "RB2: $("${P[@]}" -f "$RB2" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$RB2" > /dev/null 2>&1 && ok "change invoice rollback twice" || bad "RB2 twice"
q "create table zz_router as select pg_get_functiondef('public.zella_stripe_grant_subscription_update(jsonb,jsonb)'::regprocedure) d;
   create or replace function public.zella_stripe_grant_subscription_update(o jsonb, b jsonb) returns void language plpgsql security definer set search_path = public as \$x\$ begin null; end \$x\$" > /dev/null
[ "$(ferr "$F2")" = VERSION_MISMATCH ] && ok "change invoice file refuses a changed router" || bad "F2 drift"
q "do \$x\$ begin execute (select d from zz_router); end \$x\$; drop table zz_router" > /dev/null
[ "$(q "select md5(pg_get_functiondef('public.zella_stripe_grant_subscription_update(jsonb,jsonb)'::regprocedure))")" = "$RMD5" ] || bad "router not restored after the drift check"
fi
# stopped: a downgrade (Apex to Core) at once, the stop ends on payment
[ "$(as "$O" "select string_agg(distinct c.value ->> 'starts', ',') || '|' || max((c.value ->> 'unused_credit_minor')::bigint) from jsonb_array_elements(public.zella_owner_renewal_checkout('$D') -> 'plans') p, jsonb_each(p -> 'choices') c")" = "now|0" ] \
  && ok "the offer while stopped: every choice starts at the payment, no credit" || bad "resume choices: $(as "$O" "select public.zella_owner_renewal_checkout('$D') -> 'plans'")"
CD=$(as "$O" "select public.zella_owner_renewal_checkout_start('$D', 'core', 'monthly', '[]'::jsonb, 'key-downgr-01', '$(hash 23900)') ->> 'checkout_id'")
[ -n "$CD" ] && ok "stopped: a downgrade is allowed (D-217)" || bad "downgrade start: $(starterr $D core monthly key-downgr-01 "$(hash 23900)")"
OD=$(q "select id from public.billing_outbox where local_id = '$CD' and kind = 'renewal_payment'")
q "update public.billing_outbox set stripe_id = 'pi_downD', response = '{\"id\":\"pi_downD\",\"livemode\":false}'::jsonb, status = 'sent' where id = '$OD';
   select public.zella_stripe_after_renewal_payment(b) from public.billing_outbox b where b.id = '$OD'" > /dev/null
# a price list published between the start and the payment (Core at another price and allowance) changes nothing that
# was paid for: the version written records the checkout's own version and its values (CodeAnt on #897)
CV=$(q "select catalog_version from public.renewal_checkouts where id = '$CD'")
CMIN=$(q "select value from public.pricing_plan_limits where catalog_version = '$CV' and plan_code = 'plan_core' and limit_key = 'minutes'")
q "insert into public.pricing_catalog_versions (version, is_current, status, based_on) values ('v99', false, 'draft', '$CV');
   insert into public.pricing_plans select (jsonb_populate_record(null::public.pricing_plans,
       to_jsonb(p) || jsonb_build_object('catalog_version', 'v99', 'monthly_price_cents', p.monthly_price_cents + 2000))).*
     from public.pricing_plans p where p.catalog_version = '$CV' and p.tier = 'core';
   insert into public.pricing_plan_limits select (jsonb_populate_record(null::public.pricing_plan_limits,
       to_jsonb(x) || jsonb_build_object('catalog_version', 'v99', 'value', case when x.limit_key = 'minutes' then x.value + 99 else x.value end))).*
     from public.pricing_plan_limits x where x.catalog_version = '$CV' and x.plan_code = 'plan_core';
   select public.zella_pricing_publish_now('v99', null)" > /dev/null || bad "fixture v99"
ED=$(ev evt_down | head -1)
PDOWN=$(pay "$ED" pi_downD 23900 cus_renew9 "$CD")
q "select set_config('zella.pricing_lifecycle', 'on', true);
   update public.pricing_catalog_versions set status = 'superseded', is_current = false, superseded_at = now() where version = 'v99';
   update public.pricing_catalog_versions set status = 'published', is_current = true, superseded_at = null where version = '$CV'" > /dev/null || bad "restore $CV"
[ "$PDOWN" = applied ] && [ "$(q "select price_cents || '|' || minutes || '|' || catalog_version from public.business_plans where business_id = '$D' and idempotency_key = 'renewal:$CD'")" = "23900|$CMIN|$CV" ] \
  && ok "a newer price list between start and payment: the version written keeps the checkout's price list, price and allowances" \
  || bad "pinned version: $PDOWN $(q "select price_cents, minutes, catalog_version from public.business_plans where business_id = '$D' and idempotency_key = 'renewal:$CD'")"
[ "$PDOWN" = applied ] && [ "$(q "select public.zella_payment_stop('$D') ->> 'stopped'")|$(q "select tier from public.zella_billing_plan_current('$D')")" = "false|core" ] \
  && ok "paid: the stop ends and Core is in effect at once" || bad "downgrade pay: $(q "select public.zella_payment_stop('$D')") $(q "select tier from public.zella_billing_plan_current('$D')")"
PD=$(q "select id from public.billing_outbox where kind = 'renewal_price' and local_id = '$CD'")
q "update public.billing_outbox set stripe_id = 'price_coreD', response = '{\"id\":\"price_coreD\",\"livemode\":false}'::jsonb, status = 'sent' where id = '$PD';
   select public.zella_stripe_after_renewal_price(b) from public.billing_outbox b where b.id = '$PD'" > /dev/null
sw=$(q "select body from public.billing_outbox where kind = 'renewal_switch' and local_id = '$CD'")
[ "$(jq -r '[.items[0].id, .items[0].price, .proration_behavior, .billing_cycle_anchor] | join("|")' <<< "$sw")|$(q "select (select created_at from public.billing_outbox where kind = 'renewal_credit' and local_id = '$CD') < (select created_at from public.billing_outbox where kind = 'renewal_switch' and local_id = '$CD')")" = "si_0000a9|price_coreD|none|now|t" ] \
  && ok "the subscription switches to Core at once, no proration, after the credit that settles its invoice" || bad "switch: $sw"
# (a refusal in the worker's own shape, with Stripe's status: without one the outcome is unknown and only held)
q "update public.billing_outbox set response = '{\"status\":400,\"type\":\"invalid_request_error\"}'::jsonb where kind = 'renewal_switch' and local_id = '$CD';
   select public.zella_stripe_failed_renewal_switch(b) from public.billing_outbox b where b.kind = 'renewal_switch' and b.local_id = '$CD'" > /dev/null
[ "$(q "select change_status from public.renewal_checkouts where id = '$CD'")|$(q "select count(*) from public.platform_alerts where kind = 'renewal_plan_change_failed' and business_id = '$D'")" = "failed|1" ] \
  && ok "Stripe refusing the switch: the checkout says so and a person gets one urgent alert" || bad "switch failed"
# CodeAnt on #904: a waiting renew-early downgrade (at the renewal date) is never answered again as a resume (at once):
# the same plan, interval and amount, but another kind and "when", so it is replaced safely and the new one is a resume
HQ=$(hash 23900)
QD1=$(start $QD core monthly key-qd-down-01 "$HQ" checkout_id)
[ "$(q "select kind || '|' || change_when from public.renewal_checkouts where id = '$QD1'")" = "renew_early|renewal" ] && ok "renewing early, a downgrade waits for the renewal date" || bad "QD start: $(starterr $QD core monthly key-qd-down-01 "$HQ")"
q "update public.subscriptions set status = 'past_due', past_due_since = now() - interval '2 days',
     metadata = metadata || '{\"collection_method\":\"charge_automatically\"}'::jsonb where business_id = '$QD'" > /dev/null
QD2=$(start $QD core monthly key-qd-down-02 "$HQ" checkout_id)
[ -n "$QD2" ] && [ "$QD2" != "$QD1" ] && [ "$(q "select kind || '|' || change_when || '|' || status from public.renewal_checkouts where id = '$QD2'")|$(q "select status from public.renewal_checkouts where id = '$QD1'")" = "resume|now|pending|expired" ] \
  && ok "stopped since: the same choice is a resume at once, the old downgrade is never reused with its stale settings" \
  || bad "QD reuse: $QD1 $QD2 $(q "select id, kind, change_when, status from public.renewal_checkouts where business_id = '$QD'")"
# the renewal link, once per period
n1=$(q "select public.zella_renewal_link_due(50)"); n2=$(q "select public.zella_renewal_link_due(50)")
[ "$n1" -ge 1 ] && [ "$n2" = 0 ] && [ "$(q "select count(*) from public.renewal_link_notices where business_id = '$K'")|$(q "select mode from public.renewal_link_notices where business_id = '$K'")" = "1|dry_run" ] && ok "the renewal link: once per period, a dry run while email is off" || bad "link due $n1 $n2"
[ "$(q "select count(*) from public.renewal_link_notices where business_id in ('$N', '$W')")" = 0 ] && ok "not before 7 days, never with auto pay on" || bad "link too early"

# the renewal stop on top (its CHECKOUT_MISSING gate is met by this file)
RS="$REPO/sql/zella_payment_stop_renewal.sql"
if [ "${BEFORE:-0}" = 1 ]; then bad "the renewal stop needs the checkout (skipped before)"; else
  zown_now || { "${P[@]}" -f "$RS" > /dev/null 2>&1 && ok "the renewal stop file applies on top" || bad "renewal stop: $("${P[@]}" -f "$RS" 2>&1 | grep -m1 ERROR)"; }
  [ "$(q "select public.zella_payment_stop('$Z') ->> 'reason'")|$(w $Z kind)" = "renewal_unpaid|resume" ] && ok "an unpaid renewal is stopped, and the checkout is open to resume" || bad "Z stop $(q "select public.zella_payment_stop('$Z')")"
  CZ=$(start $Z nova monthly key-renewZ-01 "$H" checkout_id); OZ=$(q "select id from public.billing_outbox where local_id = '$CZ'")
  q "update public.billing_outbox set stripe_id = 'pi_renewZ', response = '{\"id\":\"pi_renewZ\",\"livemode\":false}'::jsonb, status = 'sent' where id = '$OZ';
     select public.zella_stripe_after_renewal_payment(b) from public.billing_outbox b where b.id = '$OZ'" > /dev/null
  EZ=$(ev evt_rz | head -1)
  [ "$(pay "$EZ" pi_renewZ 49900 cus_renew7 "$CZ")" = applied ] && [ "$(q "select public.zella_payment_stop('$Z') ->> 'stopped'")" = false ] && ok "paying the renewal ends the renewal stop at once" || bad "Z after pay $(q "select public.zella_payment_stop('$Z')")"
  if zown_now; then finish; exit; fi   # production now: only what the files do is checked
  [ "$(ferr "$RB")" = ROLLBACK_IN_USE ] && ok "rollback refused while the renewal stop is applied" || bad "rollback with the stop applied"
  "${P[@]}" -f "$REPO/sql/rollback/zella_payment_stop_renewal_rollback.sql" > /dev/null 2>&1 || bad "renewal stop rollback: $("${P[@]}" -f "$REPO/sql/rollback/zella_payment_stop_renewal_rollback.sql" 2>&1 | grep -m1 ERROR)"
fi
# rollback
[ "$(ferr "$RB")" = ROLLBACK_IN_USE ] && ok "rollback refused while a checkout is paid or waiting" || bad "rollback in use"
# (the test's own rows: the periods the change invoices opened on the renewal plan versions go first)
q "delete from public.allowance_buckets where period_id in (select id from public.billing_periods where business_plan_id in (select id from public.business_plans where idempotency_key like 'renewal:%'));
   delete from public.billing_periods where business_plan_id in (select id from public.business_plans where idempotency_key like 'renewal:%');
   delete from public.business_addons; delete from public.renewal_checkouts; delete from public.business_plans where idempotency_key like 'renewal:%'" > /dev/null
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
[ "$(hmd5)|$(q "select to_regclass('public.renewal_checkouts') is null and to_regprocedure('public.zella_owner_renewal_checkout(uuid)') is null")" = "f48448d764a011c9724e5cfc388415bc|t" ] && ok "rollback is exact: the handler is production's again, nothing of the file is left" || bad "rollback not exact $(hmd5)"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "rollback twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && [ "$(hmd5)" = e23581f356b3bf09c0f116b2cee6b1f3 ] && ok "applies again" || bad "apply again"
q "create or replace function public.zella_owner_renewal_checkout_x() returns int language sql as 'select 1'" > /dev/null
q "comment on function public.zella_stripe_on_payment_intent_succeeded(billing_events,jsonb) is 'x'" > /dev/null
q "select set_config('x.y', '1', false)" > /dev/null
q "do \$\$ begin execute replace(pg_get_functiondef('$HFN'::regprocedure), 'return ''applied'';
end', 'return ''applied''; -- changed
end'); end \$\$" > /dev/null
[ "$(ferr "$RB")" = ROLLBACK_DRIFT ] && ok "rollback refuses a changed handler" || bad "rollback drift not refused"
[ "$(ferr "$F")" = VERSION_MISMATCH ] && ok "apply refuses a changed handler" || bad "apply drift not refused"
finish
