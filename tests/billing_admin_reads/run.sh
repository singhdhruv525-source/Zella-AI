#!/bin/bash
# The billing screens' reads (sql/zella_billing_admin_reads.sql): one business's billing for admins, the Payments list,
# and the card for the business owner. Who may read (billing.view with a two step sign in, the owner and the partner;
# never a business member or an admin without billing.view), can_decide only for the owner or the partner and never on
# their own request, every state, pagination and filters, another business's rows never shown (TEN-7).
# Isolated server only (QA-1); fake businesses, people and cards (SEC-4). Template ZPG_TEMPLATE (default zbill_live).
set -u
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zbill_live}
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
. "$REPO/tests/lib/own_state.sh" zella_billing_admin_reads   # applied (sql/MANIFEST): the state before it, then production now
. "$(dirname "$0")/../locations/lib.sh"
. "$REPO/tests/locations/own_now.sh"
loc_build ${ZT_DB:-zbill_adminreads_$$}
M=zella_billing_admin_reads
loc_people
q "insert into auth.users (id, email, invited_at) values ('${U}12', 'person12@locations.test', now());
   insert into public.platform_admins (user_id, role) values ('${U}12', 'billing_admin');
   delete from public.platform_role_permissions where role = 'billing_admin'; insert into public.platform_role_permissions (role, permission) values ('billing_admin', 'billing.view')" > /dev/null
BA=$(mkbiz 'Test Acme Salons' 'America/Los_Angeles'); BB=$(mkbiz 'Test Other Salon' 'America/Denver'); BC=$(mkbiz 'Test Third Salon' 'America/Chicago')
for b in "$BA" "$BB" "$BC"; do industry "$b" beauty-salon; plan "$b" apex 3 > /dev/null; done
member "$BA" "${U}01" owner > /dev/null; member "$BA" "${U}02" admin > /dev/null; member "$BB" "${U}06" owner > /dev/null
for f in "${LOC_FILES[@]}" zella_location_number_billing zella_email_intents_one_queue zella_billing_email_fixes; do apply $f || { bad "needs $f: $(apply_err $f)"; loc_done; exit 1; }; done
apply_cycle $M
srv "select public.zella_platform_partner_set('${U}07', '${U}10', 'The owner names the partner')" > /dev/null
PLAN=$(q "select id from public.business_plans where business_id = '$BA' order by version desc limit 1")
q "select public.zella_stripe_link_add('price_A', 'price', '$BA', false, 'plan_price', '$PLAN', 109900);
   insert into public.subscriptions (business_id, status, billing_interval, provider, external_subscription_id, current_period_start, current_period_end, metadata)
   values ('$BA', 'active', 'monthly', 'stripe', 'sub_A', now() - interval '10 days', now() + interval '20 days', '{\"stripe_item\":\"si_A\",\"stripe_price\":\"price_A\",\"card_brand\":\"visa\",\"card_last4\":\"4242\"}')" > /dev/null
MAIN=$(q "select id from public.locations where business_id = '$BA' and is_main"); MAINB=$(q "select id from public.locations where business_id = '$BB' and is_main")
MAINC=$(q "select id from public.locations where business_id = '$BC' and is_main")
line() { # business location status requested_by [extra columns sql] [extra values sql]
  q "insert into public.billing_extra_lines (business_id, kind, location_id, catalog_version, price_cents, status, reason, requested_by, requested_as${5:+, $5})
     values ('$1', 'extra_phone_number', '$2', 'v11', 1500, '$3', 'Test line', '$4', 'business_owner'${6:+, $6}) returning id" | head -1
}
L_REQ=$(line "$BA" "$MAIN" requested "${U}01"); L_OWN=$(line "$BA" "$MAIN" requested "${U}07")
L_CONF=$(line "$BC" "$MAINC" previewed "${U}01" "preview_total_minor, preview_expires_at, pay_by" "1000, now() + interval '10 minutes', now() + interval '7 days'")
L_FAIL=$(line "$BA" "$MAIN" payment_failed "${U}01" "failure_code, pay_by" "'PAYMENT_FAILED', now() + interval '6 days'")
L_ACT=$(line "$BA" "$MAIN" active "${U}01" "stripe_price, activated_at" "'price_XN', now()")
L_ACT2=$(line "$BA" "$MAIN" active "${U}01" "stripe_price, activated_at" "'price_XN', now()")
L_END=$(line "$BA" "$MAIN" ending "${U}01" "stripe_price, activated_at, ends_at" "'price_XN', now(), now() + interval '20 days'")
L_EXP=$(line "$BA" "$MAIN" cancelled "${U}01" "failure_code" "'NOT_PAID'")
L_DEC=$(line "$BA" "$MAIN" rejected "${U}01")
L_B=$(line "$BB" "$MAINB" requested "${U}06")
q "insert into public.location_requests (business_id, name, price_cents, reason, requested_by, requested_as) values ('$BA', 'Harbor', 3900, 'Opening soon', '${U}01', 'business_owner')" > /dev/null

# ---- who may read
# sql/zella_billing_tab_reads.sql split the requests in open and closed pages; READ gives them back as one list, read as
# the same person through the same function
READ=public.zella_admin_business_billing
if zown_now; then
  q "create function public.zt_business_billing(p uuid) returns jsonb language sql stable as \$f\$
       select r || jsonb_build_object('requests', (r #> '{extras_open,items}') || (r #> '{extras_closed,items}')) from (select public.zella_admin_business_billing(p, 100, 0) r) x \$f\$;
     grant execute on function public.zt_business_billing(uuid) to authenticated" > /dev/null || bad "reader"
  READ=public.zt_business_billing
fi
rd() { as "$1" "select $READ('$BA') $2" aal2; }
[ "$(rd "${U}12" "->> 'business_id'")" = "$BA" ] && ok "an admin with billing.view reads a business's billing" || bad "billing admin $(rd "${U}12" "->> 'business_id'")"
[ "$(rd "${U}07" "->> 'business_id'")/$(rd "${U}10" "->> 'business_id'")" = "$BA/$BA" ] && ok "the owner and the partner read it (they decide extras)" || bad "approvers"
[ "$(rd "${U}08" "")" = NOT_ALLOWED ] && [ "$(rd "${U}09" "")" = NOT_ALLOWED ] && ok "admins without billing.view can't (support, operations)" || bad "other admins"
[ "$(rd "${U}01" "")" = NOT_ALLOWED ] && [ "$(rd "${U}02" "")" = NOT_ALLOWED ] && ok "the business's own owner and admin can't use the admin read" || bad "members"
[ "$(as "${U}12" "select public.zella_admin_business_billing('$BA')" aal1)" = NOT_ALLOWED ] && ok "a two step sign in is required" || bad "aal1"

# ---- what it shows
STRIPE="-> 'plan' ->> 'stripe_price_minor'"; zown_now && STRIPE="-> 'stripe_price' ->> 'stripe_minor'"
[ "$(rd "${U}12" "-> 'plan' ->> 'tier'")/$(rd "${U}12" "$STRIPE")" = "apex/109900" ] && ok "the plan and the price Stripe bills" || bad "plan"
if ! zown_now; then
[ "$(rd "${U}12" "-> 'lines' -> 0 ->> 'label'")/$(rd "${U}12" "-> 'lines' -> 0 ->> 'quantity'")/$(rd "${U}12" "-> 'lines' -> 0 ->> 'ending'")/$(rd "${U}12" "-> 'lines' -> 0 ->> 'line_total_minor'")" = "Extra number/3/1/3000" ] \
  && ok "the extra numbers: 3 at \$15, 1 ending, \$30 on the next bill" || bad "lines $(rd "${U}12" "-> 'lines'")"
else   # one row a line today, each with its own price and end
LN=$(rd "${U}12" "-> 'lines'" | python3 -c "import json,sys; d=json.load(sys.stdin); print(len(d), {x['kind'] for x in d}, sum(1 for x in d if x['ends_at']), sum(x['price_minor'] for x in d if not x['ends_at']))")
[ "$LN" = "3 {'extra_phone_number'} 1 3000" ] && ok "the extra numbers: 3 at \$15, 1 ending, \$30 on the next bill" || bad "lines $LN"
fi
[ "$(rd "${U}12" "->> 'monthly_total_minor'")" = 112900 ] && ok "the monthly total: plan plus active extras, in cents" || bad "total $(rd "${U}12" "->> 'monthly_total_minor'")"
[ "$(rd "${U}12" "-> 'card' ->> 'words'")" = "Visa ending 4242" ] && ok "the card: brand and last 4 only" || bad "card"
# as() drops a bare "f" line (set_config's result), so booleans are read as text
st() { rd "$1" "-> 'requests' @? '\$[*] ? (@.line_id == \"$2\" && @.state == \"$3\" && @.can_decide == $4)'"; }
[ "$(st "${U}12" "$L_REQ" requested false)/$(as "${U}12" "select $READ('$BC') -> 'requests' @? '\$[*] ? (@.line_id == \"$L_CONF\" && @.state == \"waiting_for_confirm\")'" aal2)/$(st "${U}12" "$L_FAIL" failed false)/$(st "${U}12" "$L_ACT" added false)/$(st "${U}12" "$L_EXP" expired false)/$(st "${U}12" "$L_DEC" declined false)" = "t/t/t/t/t/t" ] \
  && ok "every state: requested, waiting for confirm, failed, added, expired, declined" || bad "states"
[ "$(rd "${U}12" "-> 'requests' @? '\$[*] ? (@.line_id == \"$L_FAIL\" && @.reason_code == \"PAYMENT_FAILED\")'")" = t ] && ok "a failed one carries its reason code" || bad "reason"
[ "$(rd "${U}12" "-> 'requests' @? '\$[*] ? (@.what == \"Extra location: Harbor\" && @.state == \"requested\")'")" = t ] && ok "a paid location still asked for is listed too" || bad "location request"
[ "$(st "${U}07" "$L_REQ" requested true)/$(st "${U}10" "$L_REQ" requested true)" = "t/t" ] && ok "can_decide: the owner and the partner may decide" || bad "can decide approvers"
[ "$(st "${U}12" "$L_REQ" requested false)/$(st "${U}07" "$L_OWN" requested false)" = "t/t" ] && ok "can_decide: never another admin, never on one's own request" || bad "can decide others"
[ "$(as "${U}12" "select ($READ('$BA') -> 'requests' @? '\$[*] ? (@.line_id == \"$L_B\")')::text" aal2)" = false ] && ok "another business's requests never appear (TEN-7)" || bad "cross tenant"

# ---- the Payments list
q "insert into public.billing_invoices (business_id, stripe_invoice_id, kind, status, billing_reason, number, total_minor, amount_due_minor, amount_paid_minor, lines, livemode, stripe_created_at) values
   ('$BA', 'in_1', 'renewal', 'paid', 'subscription_cycle', 'ZV 1', 109900, 109900, 109900, '[{\"amount\":109900,\"description\":\"Apex plan\"}]', false, now() - interval '3 days'),
   ('$BA', 'in_2', 'upgrade', 'payment_failed', 'subscription_update', 'ZV 2', 1000, 1000, 0, '[{\"amount\":1000,\"description\":\"Extra number\"}]', false, now() - interval '2 days'),
   ('$BB', 'in_3', 'renewal', 'paid', 'subscription_cycle', 'ZV 3', 109900, 109900, 109900, '[]', false, now() - interval '1 day')" > /dev/null
pay() { as "$1" "select public.zella_admin_billing_payments($2" aal2; }
[ "$(pay "${U}12" "'$BA', null, 50, 0) ->> 'total'")" = 4 ] && ok "Acme's payments: 2 invoices, 1 waiting for payment, 1 expired with nothing added" || bad "total $(pay "${U}12" "'$BA', null, 50, 0) ->> 'total'")"
[ "$(pay "${U}12" "'$BA', 'waiting_for_payment', 50, 0) ->> 'total'")/$(pay "${U}12" "'$BA', 'expired_nothing_added', 50, 0) -> 'items' -> 0 ->> 'id'")" = "1/$L_EXP" ] && ok "filters by state, with the two new states" || bad "filters"
[ "$(pay "${U}12" "'$BA', 'paid', 50, 0) -> 'items' -> 0 -> 'lines' -> 0 ->> 'description'")" = "Apex plan" ] && ok "invoices carry their lines" || bad "lines"
[ "$(as "${U}12" "select jsonb_array_length(public.zella_admin_billing_payments('$BA', null, 3, 0) -> 'items')" aal2)" = 3 ] \
  && [ "$(as "${U}12" "select jsonb_array_length(public.zella_admin_billing_payments('$BA', null, 3, 3) -> 'items')" aal2)" = 1 ] \
  && [ "$(as "${U}12" "select public.zella_admin_billing_payments('$BA', null, 10000, 0) ->> 'limit'" aal2)" = 200 ] && ok "paginated: 3 a page, the last page has 1; at most 200 a page (SCL-1)" || bad "pages"
[ "$(as "${U}12" "select (public.zella_admin_billing_payments('$BA', null, 50, 0) -> 'items' @? '\$[*] ? (@.business_id == \"$BB\")')::text" aal2)" = false ] && ok "one business's list never shows another's" || bad "cross list"
# a line bound to its own business's invoice is that invoice in the list, never also a waiting row (review of #188)
q "update public.billing_extra_lines set stripe_invoice_id = 'in_2' where id = '$L_FAIL'" > /dev/null
[ "$(pay "${U}12" "'$BA', null, 50, 0) ->> 'total'")/$(pay "${U}12" "'$BA', 'waiting_for_payment', 50, 0) ->> 'total'")/$(pay "${U}12" "'$BA', 'payment_failed', 50, 0) -> 'items' -> 0 ->> 'number'")" = "3/0/ZV 2" ] \
  && ok "a waiting line with its invoice in the list shows once, as that invoice" || bad "bound line twice: $(pay "${U}12" "'$BA', null, 50, 0) ->> 'total'")"
q "update public.billing_extra_lines set stripe_invoice_id = 'in_3' where id = '$L_FAIL'" > /dev/null
[ "$(pay "${U}12" "'$BA', 'waiting_for_payment', 50, 0) ->> 'total'")" = 1 ] && ok "an invoice of another business never stands in for the line" || bad "cross bind"
q "update public.billing_extra_lines set stripe_invoice_id = null where id = '$L_FAIL'" > /dev/null
[ "$(pay "${U}12" "null, 'paid', 50, 0) ->> 'total'")" = 2 ] && ok "all businesses together, for a billing admin" || bad "all"
q "insert into public.billing_invoices (business_id, stripe_invoice_id, kind, status, billing_reason, number, total_minor, amount_due_minor, amount_paid_minor, lines, livemode, stripe_created_at)
   select '$BC', 'in_tie_' || n, 'renewal', 'open', 'subscription_cycle', 'ZV T' || n, 100, 100, 0, '[]', false, '2026-11-01 12:00Z' from generate_series(1, 5) n" > /dev/null
PP=""; for o in 0 1 2 3 4; do PP="$PP,$(as "${U}12" "select public.zella_admin_billing_payments('$BC', 'open', 1, $o) -> 'items' -> 0 ->> 'id'" aal2)"; done
[ "$PP" = ",$(as "${U}12" "select string_agg(i ->> 'id', ',' order by n) from jsonb_array_elements(public.zella_admin_billing_payments('$BC', 'open', 50, 0) -> 'items') with ordinality t(i, n)" aal2)" ] \
  && [ "$(echo "$PP" | tr ',' '\n' | sed '/^$/d' | sort -u | wc -l)" = 5 ] && ok "payments with the same time page in one fixed order: every one once, none repeated" || bad "payment ties $PP"
[ "$(pay "${U}12" "'$BA', 'bogus', 50, 0)")" = INVALID_INPUT ] && ok "an unknown state is refused" || bad "bogus"
[ "$(pay "${U}08" "'$BA', null, 50, 0)")" = NOT_ALLOWED ] && [ "$(pay "${U}01" "'$BA', null, 50, 0)")" = NOT_ALLOWED ] && ok "no billing.view, or a business member: refused" || bad "payments who"

# ---- the business owner's card
[ "$(as "${U}01" "select public.zella_owner_billing_card('$BA') ->> 'words'" aal2)" = "Visa ending 4242" ] && ok "the business owner sees their card" || bad "owner card"
[ "$(as "${U}06" "select public.zella_owner_billing_card('$BB') ->> 'words'" aal2)/$(as "${U}06" "select (public.zella_owner_billing_card('$BB') ? 'last4')::text" aal2)" = "No card on file/false" ] && ok "no card: \"No card on file\", nothing made up" || bad "no card"
[ "$(as "${U}02" "select public.zella_owner_billing_card('$BA')" aal2)" = NOT_ALLOWED ] && [ "$(as "${U}06" "select public.zella_owner_billing_card('$BA')" aal2)" = NOT_ALLOWED ] \
  && ok "a business admin or another business's owner can't read it" || bad "card who"
[ "$(q "select has_function_privilege('authenticated', 'public.zella_extra_line_state(public.billing_extra_lines)', 'execute')")" = f ] \
  && [ -n "$(as "${U}12" "select public.zella_extra_line_state(null::public.billing_extra_lines)" aal2 | grep -i 'permission denied for function zella_extra_line_state')" ] \
  && [ -n "$(as "${U}12" "select public.zella_admin_billing_reader()" aal2 | grep -i 'permission denied for function zella_admin_billing_reader')" ] \
  && ok "the helpers are server only (the function itself is refused, not a table)" || bad "helpers"
loc_done
