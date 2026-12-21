#!/usr/bin/env bash
# Self sign-up part 3, payment (sql/zella_signup_checkout.sql; ARCHITECTURE §10.21 step 8, D-329, D-323, D-321), on an
# ISOLATED copy of production's schema (tests/lib/build_live.sh plus the pending files it needs, in deploy order), never
# production (QA-1). Made up people, businesses and Stripe ids only (SEC-4); nothing reaches Stripe.
# BEFORE=1 runs the same checks against a file that changes nothing, to show they fail without it.
# Checks: the switches (self_signup_live, payments_live); only the caller's own REVIEWED application (not before, not a
# stale review, never after paid); the agreement (the approved automatic payment words' sha256, required and exact); the
# price from the server only (plan + setup fee + add-ons at the pinned price list, yearly times 12, a free add-on no
# line); never a trial (mode pay, no trial end); automatic payment on; the plan's row from the price list; the consent
# recorded with the refund promise; the same key answers the same checkout; a new choice expires an open session at
# Stripe first; the Stripe commands in order from the outbox (customer, product, plan price, setup fee, each add-on's
# recurring price, the session) with local_kind signup_checkout, the session's body (subscription mode, our page, the
# sign-up return address, every line); the onboarding continue never touches it; a refused command fails the checkout;
# paid ONLY from the first invoice's binding (session completed is not paid; the binding accepts the add-on lines and
# refuses a line that isn't ours; then the application is paid); isolation (another applicant, anon, the tables); the
# rollback is exact, refuses while in use, twice, applies again; drift refused.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433}
DB=${DB:-zsc_run_$$}; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zsc_live_tpl}
. "$REPO/tests/lib/isolated_guard.sh"; zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$DB" || exit 1
trap 'psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -d postgres -c "drop database if exists \"$DB\"" > /dev/null 2>&1' EXIT
"$REPO/tests/lib/build_live.sh" "$DB" > /dev/null || { echo "FAIL build"; exit 1; }
P=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
fails=0; passes=0; ok() { echo "PASS $*"; passes=$((passes + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
q() { "${P[@]}" -c "set client_min_messages = warning" -c "$1"; }
# the pending files this one needs, as a deploy applies them
for f in zella_renewal_checkout zella_autopay_consent zella_self_signup; do
  "${P[@]}" -f "$REPO/sql/$f.sql" > /dev/null 2>&1 || { echo "FAIL prerequisite $f: $("${P[@]}" -f "$REPO/sql/$f.sql" 2>&1 | grep -m1 ERROR)"; exit 1; }
done
F="$REPO/sql/zella_signup_checkout.sql"; RB="$REPO/sql/rollback/zella_signup_checkout_rollback.sql"
if [ "${BEFORE:-}" = 1 ]; then T=$(mktemp); printf 'begin;\ncommit;\n' > "$T"; F="$T"; RB="$T"; fi
pick() { local o; o=$(cat); if grep -q 'ERROR:' <<< "$o"; then grep -m1 'ERROR:' <<< "$o" | sed -E 's/^.*ERROR: +([A-Z_]+)([: ].*)?$/\1/; s/^.*ERROR: +(.*)$/\1/'; else grep -v '^$' <<< "$o" | tail -1; fi; }
as() { "${P[@]}" -c "set client_min_messages = warning" -c "begin" \
  -c "select set_config('request.jwt.claims', json_build_object('sub', '$1', 'role', 'authenticated')::text, true)" \
  -c "set local role authenticated" -c "$2" -c "commit" 2>&1 | pick; }
anon() { "${P[@]}" -c "begin" -c "set local role anon" -c "$1" -c "commit" 2>&1 | sed -E 's/^.*ERROR: +(.*)/\1/' | tail -1; }
srv() { "${P[@]}" -c "set client_min_messages = warning" -c "$1" 2>&1 | pick; }

U=5c000000-0000-0000-0000-0000000000
A1=${U}a1; A2=${U}a2; B1=5c000000-0000-0000-0000-0000000001b1; B2=5c000000-0000-0000-0000-0000000001b2
IND=$(q "select id from public.industries where slug = 'plumbing'")
CAT=$(q "select version from public.pricing_catalog_versions where is_current")
ADDON=$(q "select ad.addon_code from public.pricing_addon_plans ap join public.pricing_addons ad using (catalog_version, addon_code)
            where ap.catalog_version = '$CAT' and ap.plan_code = 'plan_nova' and ap.availability = 'price' and ad.billing = 'monthly'
              and coalesce(ap.price_cents, ad.price_cents) > 0 order by 1 limit 1")
ADDON_PRICE=$(q "select coalesce(ap.price_cents, ad.price_cents) from public.pricing_addon_plans ap join public.pricing_addons ad using (catalog_version, addon_code)
            where ap.catalog_version = '$CAT' and ap.plan_code = 'plan_nova' and ad.addon_code = '$ADDON'")
FREE=$(q "select ad.addon_code from public.pricing_addon_plans ap join public.pricing_addons ad using (catalog_version, addon_code)
            where ap.catalog_version = '$CAT' and ap.plan_code = 'plan_nova' and ap.availability = 'price' and ad.billing = 'monthly'
              and coalesce(ap.price_cents, ad.price_cents) = 0 order by 1 limit 1")
NOVA=$(q "select monthly_price_cents from public.pricing_plans where catalog_version = '$CAT' and tier = 'nova'")
FEE=$(q "select setup_fee_cents from public.pricing_plans where catalog_version = '$CAT' and tier = 'nova'")
EXP=$((NOVA + FEE + ADDON_PRICE))
q "insert into auth.users (id, email, invited_at) values ('$A1','alex@examplepipe.test',now()), ('$A2','sam@otherpipe.test',now());
   insert into public.businesses (id, name, industry_id, onboarding_status, is_active, timezone, origin)
     values ('$B1', 'Example Pipe Pros', '$IND', 'started', false, 'America/Chicago', 'self_signup'),
            ('$B2', 'Other Pipe Co', '$IND', 'started', false, 'America/Chicago', 'self_signup');
   insert into public.signup_applications (user_id, business_id, status, draft, review)
     values ('$A1', '$B1', 'reviewed', jsonb_build_object('plan', jsonb_build_object('catalog_version', '$CAT', 'tier', 'nova', 'plan_code', 'plan_nova',
               'interval', 'monthly', 'addons', jsonb_build_array('$ADDON', '$FREE'))), '{\"stale\": false}'),
            ('$A2', '$B2', 'plan_chosen', jsonb_build_object('plan', jsonb_build_object('catalog_version', '$CAT', 'tier', 'core', 'plan_code', 'plan_core',
               'interval', 'yearly', 'addons', '[]'::jsonb)), null);
   update public.platform_settings set value = '\"https://app.zellavoice.test\"'::jsonb where key = 'app_base_url';
   insert into public.platform_settings (key, value) values ('app_base_url', '\"https://app.zellavoice.test\"'::jsonb) on conflict (key) do nothing" > /dev/null \
  || { echo "FAIL fixtures"; exit 1; }
WORDS=$(q "select public.zella_billing_autopay_consent_text(true)")
H=$(q "select encode(sha256(convert_to(public.zella_billing_autopay_consent_text(true), 'UTF8')), 'hex')")
HOFF=$(q "select encode(sha256(convert_to(public.zella_billing_autopay_consent_text(false), 'UTF8')), 'hex')")

"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies" || bad "applies: $("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR)"
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies again" || bad "second apply"
[ "$(q "select md5(pg_get_functiondef('public.zella_stripe_grant_subscription_create(jsonb,jsonb)'::regprocedure))")" = "9f700502f42e37fcdfd92e5b4995d83a" ] \
  && ok "the first invoice's binding is this file's version" || bad "binding version"
[ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_signup_checkout' and definition_md5 = '29290a1596d10b6e9bd9a83acc886ef9'")" = "1" ] \
  && ok "the original binding is archived" || bad "archive"
[ "$WORDS" = "I agree to the Terms and Privacy Policy and authorize Zella Voice to charge my saved card for my plan on each renewal date, until I turn automatic payment off or cancel." ] \
  && ok "the agreement is the owner's approved words" || bad "words: $WORDS"

START="select public.zella_signup_checkout_start('key-one-123', $EXP)"
AGREE="select public.zella_signup_checkout_agree('$H', $EXP)"
# the switches
r=$(as "$A1" "$START"); [ "$r" = "SELF_SIGNUP_OFF" ] && ok "sign-up off: refused" || bad "signup off: $r"
q "update public.platform_settings set value = 'true'::jsonb where key = 'self_signup_live'" > /dev/null
r=$(as "$A1" "$START"); [ "$r" = "PAYMENTS_NOT_LIVE" ] && ok "payments off: refused" || bad "payments off: $r"
q "update public.platform_settings set value = 'true'::jsonb where key = 'payments_live'" > /dev/null
r=$(as "$A1" "select public.zella_signup_checkout_start('bad key', $EXP)"); [ "$r" = "INVALID_INPUT" ] && ok "a bad key: refused" || bad "bad key: $r"
# only a reviewed application, with a current review
r=$(as "$A2" "$START"); [ "$r" = "STEP_NOT_READY" ] && ok "not reviewed yet: refused" || bad "not reviewed: $r"
q "update public.signup_applications set review = '{\"stale\": true}' where user_id = '$A1'" > /dev/null
r=$(as "$A1" "$START"); [ "$r" = "REVIEW_STALE" ] && ok "a stale review: refused" || bad "stale: $r"
q "update public.signup_applications set review = '{\"stale\": false}' where user_id = '$A1'" > /dev/null
r=$(anon "$START"); [[ "$r" == *"permission denied"* ]] && ok "anon can't start" || bad "anon: $r"

# the price before the checkout: a read only preview, then a start that must match it
PREV="select (x -> 'quote' ->> 'total_minor') || ':' || (x -> 'quote' ->> 'setup_minor') || ':' || jsonb_array_length(x -> 'quote' -> 'addons') || ':' || (x ->> 'refund_promise' like 'No free trial.%') from (select public.zella_signup_checkout_preview() x) s"
r=$(as "$A1" "$PREV"); [ "$r" = "$EXP:$FEE:1:true" ] && ok "the preview: the server's total, setup fee and add-on line, before any checkout" || bad "preview: $r (want $EXP)"
[ "$(q "select count(*) from public.billing_checkouts k join public.signup_checkouts s on s.checkout_id = k.id")" = "0" ] && ok "the preview makes nothing" || bad "preview wrote"
# Review (plan chosen) shows the same server total before the review is confirmed; the checkout itself still waits for it
r=$(as "$A2" "select (public.zella_signup_checkout_preview() -> 'quote' ->> 'total_minor') ~ '^[0-9]+$'"); [ "$r" = "t" ] && ok "the preview at plan chosen: the server's total for Review" || bad "preview plan_chosen: $r"
q "update public.signup_applications set status = 'receptionist_saved' where user_id = '$A2'" > /dev/null
r=$(as "$A2" "select public.zella_signup_checkout_preview()"); [ "$r" = "STEP_NOT_READY" ] && ok "the preview: not before a plan is chosen" || bad "preview no plan: $r"
q "update public.signup_applications set status = 'plan_chosen' where user_id = '$A2'" > /dev/null
r=$(anon "select public.zella_signup_checkout_preview()"); [[ "$r" == *"permission denied"* ]] && ok "anon can't preview" || bad "anon preview: $r"
r=$(as "$A1" "select public.zella_signup_checkout_start('key-one-123', $((EXP + 100)))"); [ "$r" = "PRICE_CHANGED" ] && ok "a total other than the server's now: PRICE_CHANGED" || bad "price changed: $r"
r=$(as "$A1" "select public.zella_signup_checkout_start('key-one-123', null)"); [ "$r" = "PRICE_CHANGED" ] && ok "no total shown: refused" || bad "no total: $r"
[ "$(q "select count(*) from public.billing_checkouts k join public.signup_checkouts s on s.checkout_id = k.id")" = "0" ] && ok "a refused price makes nothing" || bad "price refusal wrote"

# the price from the server only
r=$(as "$A1" "select (x ->> 'status') || ':' || (x ->> 'amount_minor') from (select public.zella_signup_checkout_start('key-one-123', $EXP) x) s")
EXP=$((NOVA + FEE + ADDON_PRICE))
[ "$r" = "preparing:$EXP" ] && ok "starts at the server's total (plan + setup fee + add-on), the free add-on no line" || bad "start: $r (want preparing:$EXP)"
C=$(q "select k.id from public.billing_checkouts k join public.signup_checkouts s on s.checkout_id = k.id order by k.created_at desc limit 1")
r=$(q "select mode || ':' || coalesce(trial_end_at::text, 'none') || ':' || desired_autopay || ':' || setup_fee_minor from public.billing_checkouts where id = '$C'")
[ "$r" = "pay:none:true:$FEE" ] && ok "never a trial, automatic payment on, the setup fee today" || bad "checkout: $r"
r=$(q "select trial_enabled || ':' || price_cents || ':' || setup_fee_cents || ':' || catalog_version || ':' || minutes from public.business_plans
         where id = (select business_plan_id from public.billing_checkouts where id = '$C')")
PM=$(q "select (public.zella_renewal_plan_values('$CAT','nova','monthly') ->> 'minutes')")
[ "$r" = "false:$NOVA:$FEE:$CAT:$PM" ] && ok "the plan's row comes from the price list" || bad "plan row: $r"
r=$(q "select count(*) || ':' || min(addon_code) || ':' || min(unit_minor) from public.billing_checkout_plan_addons where checkout_id = '$C'")
[ "$r" = "1:$ADDON:$ADDON_PRICE" ] && ok "one add-on line, at its price for the plan" || bad "addon lines: $r"
r=$(q "select (select count(*) from public.billing_payment_consents where payment_id = '$C') || ':' || coalesce(consent_sha256, 'none') || ':' || (refund_promise like 'No free trial.%setup fee included.')
        from public.signup_checkouts where checkout_id = '$C'")
[ "$r" = "0:none:true" ] && ok "the form opens with no agreement yet (recorded only at Pay), the refund promise kept" || bad "no consent at start: $r"
r=$(as "$A1" "select public.zella_signup_checkout_start('key-one-123', $EXP) ->> 'checkout_id'"); [ "$r" = "$C" ] && ok "the same key answers the same checkout" || bad "same key: $r"
r=$(as "$A1" "select public.zella_signup_checkout_start('a-reload-9876', $EXP) ->> 'checkout_id'"); [ "$r" = "$C" ] && ok "a reload (a new key, the same choice) reuses the same checkout" || bad "reload: $r"
r=$(as "$A1" "$AGREE"); [ "$r" = "CHECKOUT_NOT_READY" ] && ok "agree before Stripe's session is open: refused" || bad "agree early: $r"
[ "$(q "select count(*) from public.signup_checkouts")" = "1" ] && ok "still one checkout" || bad "count"

# the Stripe commands, in order, from the outbox
send() {   # marks the next command sent with a made up Stripe id and runs its after-hook, like the worker
  local id kind; id=$(q "select public.zella_signup_checkout_continue('$C', false)"); [ -n "$id" ] || { echo "none"; return; }
  kind=$(q "select kind from public.billing_outbox where id = '$id'")
  q "update public.billing_outbox set status = 'sent', stripe_id = '$2', response = coalesce(body, '{}'::jsonb) || jsonb_build_object('id', '$2', 'livemode', false) || '$3'::jsonb where id = '$id'" > /dev/null
  q "select public.zella_stripe_after_$1(o) from public.billing_outbox o where id = '$id'" > /dev/null
  echo "$kind"
}
NX=$(q "select public.zella_signup_checkout_continue('$C', false)"); r=$(q "select local_kind from public.billing_outbox where id = '$NX'"); [ "$r" = "signup_checkout" ] && ok "commands are the sign-up's own (local_kind signup_checkout)" || bad "local kind: $r"
r=$(send customer cus_test1 '{}'); [ "$r" = "customer" ] && ok "1: the customer" || bad "customer: $r"
r=$(send product prod_test1 '{}'); [ "$r" = "product" ] && ok "2: the product" || bad "product: $r"
r=$(send price price_plan1 '{}'); [ "$r" = "price" ] && ok "3: the plan's price" || bad "plan price: $r"
r=$(send price price_fee1 '{}'); [ "$r" = "price" ] && ok "4: the setup fee's price" || bad "fee price: $r"
NX=$(q "select public.zella_signup_checkout_continue('$C', false)")
r=$(q "select body #>> '{recurring,interval}' || ':' || (body ->> 'unit_amount') || ':' || (body #>> '{metadata,kind}') from public.billing_outbox where id = '$NX'")
[ "$r" = "month:$ADDON_PRICE:plan_addon_price" ] && ok "5: the add-on's recurring price at its server price" || bad "addon price body: $r"
r=$(send price price_addon1 '{}'); [ "$r" = "price" ] && ok "5: sent" || bad "addon price: $r"
[ "$(q "select local_kind from public.billing_stripe_links where stripe_id = 'price_addon1'")" = "plan_addon_price" ] && ok "the add-on price is linked to its line" || bad "addon link"
NX=$(q "select public.zella_signup_checkout_continue('$C', false)"); SB=$(q "select body::text from public.billing_outbox where id = '$NX'")
r=$(q "select (b ->> 'mode') || ':' || (b ->> 'ui_mode') || ':' || jsonb_array_length(b -> 'line_items') || ':' || (b ->> 'return_url' like 'https://app.zellavoice.test/signup/pay?checkout=return&session_id=%')
         || ':' || (b #>> '{subscription_data,trial_end}' is null) || ':' || (b #>> '{metadata,signup_application_id}' is not null)
         || ':' || (b -> 'payment_method_types')::text from (select '$SB'::jsonb b) x")
# cards only (wallets carry a card): the approved autopay words say "saved card" (D-329), so no bank account is offered
[ "$r" = 'subscription:custom:3:true:true:true:["card"]' ] && ok "6: the session: subscription, our page, plan + setup fee + add-on, the sign-up return, no trial, cards only" || bad "session body: $r"
r=$(send checkout_session cs_test_signup1 '{"status": "open", "expires_at": 4102444800, "amount_total": '"$EXP"'}'); [ "$r" = "checkout_session" ] && ok "6: sent" || bad "session: $r"
[ "$(q "select status from public.billing_checkouts where id = '$C'")" = "open" ] && ok "the checkout is open" || bad "open"
[ "$(q "select coalesce(public.zella_billing_checkout_continue('$C', false)::text, 'none')")" = "none" ] && ok "the onboarding continue never touches it" || bad "onboarding continue"
r=$(as "$A1" "select public.zella_signup_checkout_status() ->> 'payment'"); [ "$r" = "open" ] && ok "status: open" || bad "status open: $r"

# the agreement, at Pay, before Stripe's confirm
r=$(as "$A1" "select public.zella_signup_checkout_agree(null, $EXP)"); [ "$r" = "CONSENT_REQUIRED" ] && ok "agree: no words, refused" || bad "no consent: $r"
r=$(as "$A1" "select public.zella_signup_checkout_agree('$HOFF', $EXP)"); [ "$r" = "CONSENT_MISMATCH" ] && ok "agree: other words, refused" || bad "other words: $r"
r=$(as "$A1" "select public.zella_signup_checkout_agree('$H', $((EXP - 1)))"); [ "$r" = "PRICE_CHANGED" ] && ok "agree: a total other than the server's, PRICE_CHANGED" || bad "agree price: $r"
q "update public.signup_checkouts set quote = quote || '{\"total_minor\": 1}'::jsonb where checkout_id = '$C'" > /dev/null
r=$(as "$A1" "$AGREE"); [ "$r" = "PRICE_CHANGED" ] && ok "agree: the open checkout priced differently from the server now, PRICE_CHANGED" || bad "agree stale checkout: $r"
q "update public.signup_checkouts set quote = quote || jsonb_build_object('total_minor', $EXP) where checkout_id = '$C'" > /dev/null
[ "$(q "select count(*) from public.billing_payment_consents where payment_id = '$C'")" = "0" ] && ok "a refused agreement records nothing" || bad "refused agree wrote"
r=$(anon "$AGREE"); [[ "$r" == *"permission denied"* ]] && ok "anon can't agree" || bad "anon agree: $r"
r=$(as "$A1" "select public.zella_signup_checkout_agree('$H', $EXP) ->> 'status'"); [ "$r" = "agreed" ] && ok "agree: the approved words and the same total" || bad "agree: $r"
r=$(q "select k.consent_sha256 = '$H' and k.consent_text = public.zella_billing_autopay_consent_text(true) and k.recurring and k.amount_today_minor = $EXP
         and s.consent_sha256 = '$H' and s.agreed_at is not null and s.refund_promise like 'No free trial.%setup fee included.'
         from public.billing_payment_consents k join public.signup_checkouts s on s.checkout_id = k.payment_id
        where k.payment_kind = 'checkout' and k.payment_id = '$C'")
[ "$r" = "t" ] && ok "the agreement is recorded for this checkout, with the refund promise" || bad "consent: $r"
as "$A1" "$AGREE" > /dev/null; [ "$(q "select count(*) from public.billing_payment_consents where payment_id = '$C'")" = "1" ] && ok "agree twice: one record" || bad "agree twice"

# paid only from Stripe's verified first invoice
q "select public.zella_stripe_on_checkout_session_completed(null::public.billing_events, jsonb_build_object('id', 'cs_test_signup1', 'customer', 'cus_test1',
     'status', 'complete', 'mode', 'subscription', 'subscription', 'sub_test1', 'metadata', jsonb_build_object('business_id', '$B1')))" > /dev/null 2>&1
r=$(q "select k.status || ':' || a.status from public.billing_checkouts k, public.signup_applications a where k.id = '$C' and a.user_id = '$A1'")
[ "$r" = "completed:reviewed" ] && ok "session completed is not paid: the application waits for the invoice" || bad "after completed: $r"
r=$(as "$A1" "select public.zella_signup_checkout_status() ->> 'payment'"); [ "$r" = "processing" ] && ok "status: processing" || bad "status processing: $r"
inv() { echo "jsonb_build_object('id', 'in_test1', 'customer', 'cus_test1', 'amount_paid', $1, 'lines', jsonb_build_object('data', jsonb_build_array($2)))"; }
line() { echo "jsonb_build_object('price', jsonb_build_object('id', '$1'), 'period', jsonb_build_object('start', 1767225600, 'end', 1769904000))"; }
BIND="jsonb_build_object('business_id', '$B1', 'link_kind', 'subscription', 'local_kind', 'checkout', 'local_id', '$C', 'subscription', 'sub_test1', 'event_created', now())"
r=$(srv "select public.zella_stripe_grant_subscription_create($(inv "$EXP" "$(line price_plan1), $(line price_fee1), $(line price_other)"), $BIND)")
[[ "$r" == *"BINDING"* ]] && ok "a line that isn't ours is refused" || bad "foreign line: $r"
r=$(srv "select public.zella_stripe_grant_subscription_create($(inv "$EXP" "$(line price_plan1), $(line price_fee1), $(line price_addon1)"), $BIND)")
r2=$(q "select k.status || ':' || a.status from public.billing_checkouts k, public.signup_applications a where k.id = '$C' and a.user_id = '$A1'")
[ "$r2" = "paid:paid" ] && ok "the invoice with the add-on line binds: checkout paid, application paid" || bad "paid: $r2 ($r)"
[ "$(q "select count(*) from public.audit_logs where action = 'signup.paid' and entity_type = 'signup_application'")" = "1" ] && ok "paid is audited" || bad "paid audit"
r=$(as "$A1" "select public.zella_signup_checkout_status() ->> 'payment'"); [ "$r" = "paid" ] && ok "status: paid" || bad "status paid: $r"
r=$(as "$A1" "$START"); [ "$r" = "STEP_CLOSED" ] && ok "after payment the start is closed" || bad "after paid: $r"
r=$(as "$A1" "select public.zella_signup_checkout_preview() -> 'quote' ->> 'total_minor'"); [ "$r" = "$EXP" ] && ok "after payment the preview shows what was paid" || bad "paid preview: $r"

# isolation
r=$(as "$A2" "select coalesce(public.zella_signup_checkout_status() ->> 'checkout_id', 'none')"); [ "$r" = "none" ] && ok "another applicant sees none of it" || bad "other status: $r"
r=$(as "$A2" "select count(*) from public.signup_checkouts"); [[ "$r" == *"permission denied"* ]] && ok "app users can't read the links" || bad "links read: $r"
r=$(as "$A2" "select count(*) from public.billing_checkout_plan_addons"); [[ "$r" == *"permission denied"* ]] && ok "app users can't read the add-on lines" || bad "addons read: $r"
r=$(as "$A1" "select public.zella_signup_checkout_continue('$C', false)"); [[ "$r" == *"permission denied"* ]] && ok "app users can't send commands" || bad "continue: $r"
r=$(anon "select public.zella_signup_checkout_status()"); [[ "$r" == *"permission denied"* ]] && ok "anon can't read status" || bad "anon status: $r"

# a second applicant: yearly, a new choice while open expires the session first, a refused command fails the checkout
q "update public.signup_applications set status = 'reviewed', review = '{\"stale\": false}' where user_id = '$A2'" > /dev/null
r=$(as "$A2" "select public.zella_signup_checkout_start('key-two-123', (public.zella_signup_checkout_preview() -> 'quote' ->> 'total_minor')::bigint) ->> 'amount_minor'")
CY=$(q "select yearly_price_cents + setup_fee_cents from public.pricing_plans where catalog_version = '$CAT' and tier = 'core'")
[ "$r" = "$CY" ] && ok "yearly: the yearly price and the setup fee" || bad "yearly: $r (want $CY)"
C2=$(q "select k.id from public.billing_checkouts k join public.signup_checkouts s on s.checkout_id = k.id where k.business_id = '$B2' order by k.created_at desc limit 1")
q "update public.billing_checkouts set status = 'open', stripe_session_id = 'cs_test_two', expires_at = now() + interval '1 hour' where id = '$C2'" > /dev/null
q "update public.signup_applications set draft = jsonb_set(draft, '{plan,interval}', '\"monthly\"') where user_id = '$A2'" > /dev/null
r=$(as "$A2" "select public.zella_signup_checkout_start('key-three-123', (public.zella_signup_checkout_preview() -> 'quote' ->> 'total_minor')::bigint) ->> 'status'")
r2=$(q "select count(*) from public.billing_outbox where kind = 'checkout_expire' and local_kind = 'signup_checkout' and local_id = '$C2'")
[ "$r:$r2" = "expiring:1" ] && ok "a new choice while a session is open: Stripe expires it first" || bad "expire: $r:$r2"
# CodeAnt on #922 (:355): an expiry Stripe refused for good never leaves the checkout 'expiring' (start would keep
# answering it): it fails, and the next start is a new attempt
q "update public.billing_outbox set status = 'held' where kind = 'checkout_expire' and local_kind = 'signup_checkout' and local_id = '$C2'" > /dev/null
q "select public.zella_signup_checkout_continue('$C2', false)" > /dev/null
r=$(q "select status from public.billing_checkouts where id = '$C2'")
r2=$(as "$A2" "select public.zella_signup_checkout_start('key-three-123', (public.zella_signup_checkout_preview() -> 'quote' ->> 'total_minor')::bigint) ->> 'status'")
[ "$r:$r2" = "failed:preparing" ] && ok "a refused expiry fails the checkout; start opens a new attempt" || bad "held expiry: $r:$r2"
q "delete from public.billing_outbox where local_kind = 'signup_checkout' and local_id in (select k.id from public.billing_checkouts k where k.business_id = '$B2' and k.id <> '$C2'); delete from public.signup_checkouts where checkout_id in (select k.id from public.billing_checkouts k where k.business_id = '$B2' and k.id <> '$C2'); delete from public.billing_checkout_plan_addons where checkout_id in (select k.id from public.billing_checkouts k where k.business_id = '$B2' and k.id <> '$C2'); delete from public.billing_checkouts where business_id = '$B2' and id <> '$C2'" > /dev/null
q "update public.billing_checkouts set status = 'expired' where id = '$C2'; delete from public.billing_outbox where local_id = '$C2'" > /dev/null
r=$(as "$A2" "select public.zella_signup_checkout_start('key-three-123', (public.zella_signup_checkout_preview() -> 'quote' ->> 'total_minor')::bigint) ->> 'status'"); C3=$(q "select k.id from public.billing_checkouts k where k.business_id = '$B2' order by k.created_at desc limit 1")
OB=$(q "select public.zella_signup_checkout_continue('$C3', false)")
q "update public.billing_outbox set status = 'held' where id = '$OB'" > /dev/null
q "select public.zella_signup_checkout_continue('$C3', false)" > /dev/null
[ "$r:$(q "select status from public.billing_checkouts where id = '$C3'")" = "preparing:failed" ] && ok "a command Stripe refused for good fails the checkout" || bad "held: $r"

# paid at Stripe without a recorded agreement: held, alerted, never paid
q "update public.billing_checkouts set status = 'paid' where id = '$C3'" > /dev/null
r=$(q "select a.status || ':' || s.held_reason || ':' || (s.held_at is not null) from public.signup_applications a join public.signup_checkouts s on s.application_id = a.id where s.checkout_id = '$C3'")
[ "$r" = "reviewed:no_agreement:true" ] && ok "paid without the agreement: the application is held, not paid" || bad "held: $r"
[ "$(q "select count(*) from public.platform_alerts where kind = 'signup_payment_review'")" = "1" ] && ok "Zella Voice's owners are alerted" || bad "alert"
[ "$(q "select count(*) from public.audit_logs where action = 'signup.payment_held'")" = "1" ] && ok "the hold is audited" || bad "held audit"
r=$(as "$A2" "select public.zella_signup_checkout_status() ->> 'payment'"); [ "$r" = "needs_review" ] && ok "status: needs review (never the checklist)" || bad "held status: $r"
r=$(as "$A2" "select public.zella_signup_checkout_start('key-four-123', (public.zella_signup_checkout_preview() -> 'quote' ->> 'total_minor')::bigint)"); [ "$r" = "PAYMENT_HELD" ] && ok "a held payment: no second checkout" || bad "held start: $r"

# rollback
r=$("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR | sed -E 's/^.*ERROR: +([A-Z_]+).*/\1/'); [ "$r" = "ROLLBACK_IN_USE" ] && ok "the rollback refuses while sign-up checkouts exist" || bad "rollback in use: $r"
q "update public.platform_settings set value = 'false'::jsonb where key = 'self_signup_live';
   delete from public.billing_payment_consents where payment_id in (select checkout_id from public.signup_checkouts);
   delete from public.billing_outbox where local_kind = 'signup_checkout';
   delete from public.signup_checkouts" > /dev/null
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "the rollback runs" || bad "rollback: $("${P[@]}" -f "$RB" 2>&1 | grep -m1 ERROR)"
r=$(q "select md5(pg_get_functiondef('public.zella_stripe_grant_subscription_create(jsonb,jsonb)'::regprocedure)) || ':' || coalesce(to_regclass('public.signup_checkouts')::text, 'gone')
         || ':' || coalesce(to_regprocedure('public.zella_signup_checkout_start(text,text,bigint)')::text, 'gone') || ':' || coalesce(to_regprocedure('public.zella_signup_checkout_preview()')::text, 'gone') || ':' || (select count(*) from public.zella_function_archive where migration = 'zella_signup_checkout')")
[ "$r" = "29290a1596d10b6e9bd9a83acc886ef9:gone:gone:gone:0" ] && ok "the rollback is exact" || bad "rollback state: $r"
"${P[@]}" -f "$RB" > /dev/null 2>&1 && ok "the rollback runs twice" || bad "second rollback"
"${P[@]}" -f "$F" > /dev/null 2>&1 && ok "applies again after the rollback" || bad "reapply"
q "create or replace function public.zella_signup_checkout_status() returns jsonb language sql as \$\$ select '{}'::jsonb \$\$" > /dev/null
r=$("${P[@]}" -f "$F" 2>&1 | grep -m1 ERROR | sed -E 's/^.*ERROR: +([A-Z_]+).*/\1/'); [ "$r" = "VERSION_MISMATCH" ] && ok "a drifted function is refused" || bad "drift: $r"

echo "signup_checkout: $passes passed, $fails failed"
[ "$fails" = 0 ]
