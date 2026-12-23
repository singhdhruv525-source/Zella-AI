#!/bin/bash
# The business Billing tab's reads and its card reminder (sql/zella_billing_tab_reads.sql, mock-up MA5): who may read
# (billing admins with a two step sign in, the owner and the partner; never support, never a business member), what
# each read says (standing per BIL-6, owed, discount, Stripe price match, lines with end dates, the card as brand and
# last 4 only (never its expiry, NN-9), paged extras with a stable order, documents, disputes, a timeline of roles,
# packs, rollover and spend), the next bill preview behind payments (ARC-8) with its truncation flag, the reminder
# queued once a day (never "sent"), and the owner-only cost read (O3). Both starting versions of zella_billing_overview
# apply, reapply and roll back exactly. Another business's rows never appear (TEN-7).
# Isolated server only (QA-1); fake businesses, people, cards and numbers (SEC-4). Template ZPG_TEMPLATE (zbill_live).
set -u
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zbill_live}
REPO="$(cd "$(dirname "$0")/../.." && pwd)"
. "$REPO/tests/lib/own_state.sh" zella_billing_tab_reads   # applied (sql/MANIFEST): the state before it, then production now
. "$(dirname "$0")/../locations/lib.sh"
. "$REPO/tests/locations/own_now.sh"
loc_build ${ZT_DB:-zbill_tabreads_$$}
M=zella_billing_tab_reads
loc_people
q "insert into auth.users (id, email, invited_at) values ('${U}12', 'person12@locations.test', now()), ('${U}13', 'person13@locations.test', now());
   insert into public.platform_admins (user_id, role) values ('${U}12', 'billing_admin'), ('${U}13', 'security_admin');
   delete from public.platform_role_permissions where role in ('billing_admin', 'security_admin');
   insert into public.platform_role_permissions (role, permission) values ('billing_admin', 'billing.view'), ('billing_admin', 'billing.manage'), ('security_admin', 'billing.view')" > /dev/null
BA=$(mkbiz 'Test Acme Salons' 'America/Los_Angeles'); BB=$(mkbiz 'Test Other Salon' 'America/Denver'); BN=$(mkbiz 'Test New Salon' 'America/Chicago')
for b in "$BA" "$BB" "$BN"; do industry "$b" beauty-salon; plan "$b" apex 3 > /dev/null; done
member "$BA" "${U}01" owner > /dev/null; member "$BA" "${U}02" admin > /dev/null; member "$BB" "${U}06" owner > /dev/null
for f in "${LOC_FILES[@]}" zella_location_number_billing zella_email_intents_one_queue zella_billing_email_fixes zella_billing_admin_reads zella_email_must zella_email_documents zella_email_purge_notice; do
  apply $f || { bad "needs $f: $(apply_err $f)"; loc_done; exit 1; }
done
apply_cycle $M
srv "select public.zella_platform_partner_set('${U}07', '${U}10', 'The owner names the partner')" > /dev/null
q "insert into public.business_plan_discounts (business_id, percent_bp, entered_by, idempotency_key) values ('$BA', 1000, '${U}07', 'discount-key-0001')" > /dev/null
sub() { # business n status
  local plan_id; plan_id=$(q "select id from public.business_plans where business_id = '$1' order by version desc limit 1")
  q "select public.zella_stripe_link_add('cus_$2', 'customer', '$1', false); select public.zella_stripe_link_add('sub_$2', 'subscription', '$1', false, 'checkout', null, null);
     select public.zella_stripe_link_add('price_$2', 'price', '$1', false, 'plan_price', '$plan_id', 109900);
     insert into public.subscriptions (business_id, status, billing_interval, provider, external_subscription_id, current_period_start, current_period_end, metadata)
     values ('$1', '$3', 'monthly', 'stripe', 'sub_$2', now() - interval '10 days', now() + interval '20 days', '{\"stripe_item\":\"si_$2\",\"stripe_price\":\"price_$2\"}');
     select public.zella_billing_open_period('$1', now())" > /dev/null
}
sub "$BA" A active; sub "$BB" B active
MAIN=$(q "select id from public.locations where business_id = '$BA' and is_main"); MAINB=$(q "select id from public.locations where business_id = '$BB' and is_main")
line() { q "insert into public.billing_extra_lines (business_id, kind, location_id, catalog_version, price_cents, status, reason, requested_by, requested_as${5:+, $5})
            values ('$1', 'extra_phone_number', '$2', 'v11', 1500, '$3', 'Test line', '$4', 'business_owner'${6:+, $6}) returning id" | head -1; }
L1=$(line "$BA" "$MAIN" active "${U}01" "stripe_price, activated_at, stripe_invoice_id" "'price_XN', now() - interval '5 days', 'in_X1'")
L2=$(line "$BA" "$MAIN" ending "${U}01" "stripe_price, activated_at, ends_at" "'price_XN', now() - interval '3 days', now() + interval '20 days'")
for i in 1 2 3; do line "$BA" "$MAIN" rejected "${U}01" > /dev/null; done
L3=$(line "$BA" "$MAIN" requested "${U}01"); LB=$(line "$BB" "$MAINB" requested "${U}06")
rd() { as "$1" "select public.zella_admin_business_billing('$2'${4:+, $4}) $3" aal2; }

# ---- 1. one business's billing: who, and what it says
[ "$(rd "${U}12" "$BA" "->> 'business_id'")/$(rd "${U}07" "$BA" "->> 'business_id'")/$(rd "${U}10" "$BA" "->> 'business_id'")" = "$BA/$BA/$BA" ] && ok "a billing admin, the owner and the partner read it" || bad "readers"
[ "$(rd "${U}08" "$BA" "")/$(rd "${U}01" "$BA" "")/$(rd "${U}02" "$BA" "")" = "NOT_ALLOWED/NOT_ALLOWED/NOT_ALLOWED" ] && ok "support, the business owner and a business admin can't" || bad "refused"
[ "$(as "${U}12" "select public.zella_admin_business_billing('$BA')" aal1)" = NOT_ALLOWED ] && ok "a two step sign in is required" || bad "aal1"
[ "$(rd "${U}12" "$BA" "-> 'standing' ->> 'word'")/$(rd "${U}12" "$BN" "-> 'standing' ->> 'word'")" = "paid_up/no_subscription" ] && ok "standing: paid up; a new business with no subscription says so" || bad "standing"
q "update public.subscriptions set status = 'past_due' where business_id = '$BA'; update public.subscriptions set past_due_since = now() - interval '3 days' where business_id = '$BA'" > /dev/null
[ "$(rd "${U}12" "$BA" "-> 'standing' ->> 'word'")/$(rd "${U}12" "$BA" "-> 'standing' ->> 'days_unpaid'")/$(rd "${U}12" "$BA" "-> 'standing' ->> 'pauses_on'")" \
  = "payment_failed/3/$(q "select to_json(past_due_since + interval '5 days') #>> '{}' from public.subscriptions where business_id = '$BA'")" ] && ok "payment failed, 3 days unpaid, pauses on day 5 (BIL-6)" || bad "past due $(rd "${U}12" "$BA" "-> 'standing'")"
q "update public.subscriptions set status = 'paused_nonpayment' where business_id = '$BA'" > /dev/null
[ "$(rd "${U}12" "$BA" "-> 'standing' ->> 'word'")/$(rd "${U}12" "$BA" "-> 'standing' ->> 'read_only_built'")" = "paused/false" ] && ok "paused; read only is never claimed (that stage is not built)" || bad "paused"
q "update public.subscriptions set status = 'suspended_dispute' where business_id = '$BA'" > /dev/null
[ "$(rd "${U}12" "$BA" "-> 'standing' ->> 'word'")/$(rd "${U}12" "$BA" "-> 'standing' ->> 'suspended_reason'")" = "suspended/payment_dispute" ] && ok "suspended over a payment dispute reads Suspended, never Paused (UX-1, M4)" || bad "suspended dispute $(rd "${U}12" "$BA" "-> 'standing'")"
q "update public.subscriptions set status = 'active' where business_id = '$BA'; update public.businesses set suspended_at = '2026-11-30 18:00Z', suspension_reason = 'Abuse of service' where id = '$BA'" > /dev/null
[ "$(rd "${U}12" "$BA" "-> 'standing' ->> 'word'")/$(rd "${U}12" "$BA" "-> 'standing' ->> 'suspended_reason'")/$(rd "${U}12" "$BA" "-> 'standing' ->> 'suspended_on'")" = "suspended/policy/2026-11-30T18:00:00+00:00" ] \
  && ok "suspended by Zella Voice for policy: Suspended, its reason category and date" || bad "suspended policy $(rd "${U}12" "$BA" "-> 'standing'")"
q "update public.businesses set suspended_at = null, suspension_reason = null where id = '$BA'" > /dev/null
q "update public.subscriptions set status = 'active', past_due_since = null where business_id = '$BA'" > /dev/null
q "insert into public.billing_invoices (business_id, stripe_invoice_id, kind, status, billing_reason, number, total_minor, amount_due_minor, amount_paid_minor, invoice_pdf, hosted_invoice_url, lines, livemode, stripe_created_at, paid_at) values
   ('$BA', 'in_X1', 'upgrade', 'paid', 'subscription_update', 'ZV 1', 1000, 1000, 1000, 'https://pay.example.test/in_X1.pdf', 'https://pay.example.test/in_X1', '[]', false, now() - interval '5 days', now() - interval '5 days'),
   ('$BA', 'in_X2', 'renewal', 'payment_failed', 'subscription_cycle', 'ZV 2', 113800, 113800, 0, null, null, '[]', false, now() - interval '1 day', null),
   ('$BB', 'in_Y1', 'renewal', 'open', 'subscription_cycle', 'ZV 3', 109900, 109900, 0, null, null, '[]', false, now(), null)" > /dev/null
[ "$(rd "${U}12" "$BA" "->> 'owed_minor'")" = 113800 ] && ok "the owed total: Acme's own unpaid invoices only" || bad "owed $(rd "${U}12" "$BA" "->> 'owed_minor'")"
[ "$(rd "${U}12" "$BA" "-> 'plan' ->> 'discount_minor'")/$(rd "${U}12" "$BA" "-> 'plan' ->> 'price_after_discount_minor'")/$(rd "${U}12" "$BA" "-> 'stripe_price' ->> 'match'")" = "10990/98910/false" ] \
  && ok "the plan's 10% discount, and Stripe's price (\$1,099.00) doesn't match the discounted fee: said so" || bad "discount $(rd "${U}12" "$BA" "-> 'stripe_price'")"
[ "$(rd "${U}12" "$BA" "-> 'lines' -> 1 ->> 'line_id'")/$(rd "${U}12" "$BA" "-> 'lines' -> 1 ->> 'ends_at'")" = "$L2/$(q "select to_json(ends_at) #>> '{}' from public.billing_extra_lines where id = '$L2'")" ] \
  && ok "every line, with its end date" || bad "lines"
q "update public.subscriptions set metadata = metadata || '{\"card_brand\":\"visa\",\"card_last4\":\"4242\",\"card_exp_month\":12,\"card_exp_year\":2030}' where business_id = '$BA'" > /dev/null
[ "$(rd "${U}12" "$BA" "-> 'card' ->> 'words'")/$(rd "${U}12" "$BA" "-> 'card' ->> 'last4'")/$(rd "${U}12" "$BB" "-> 'card' ->> 'words'")" = "Visa ending 4242/4242/No card on file" ] \
  && ok "the card: brand and last 4; no card says so" || bad "card"
[ "$(as "${U}12" "select (public.zella_admin_business_billing('$BA') -> 'card' ?| array['exp_month', 'exp_year', 'expires', 'expired', 'expires_this_month'])::text" aal2)" = false ] \
  && ok "the card's expiry is never returned, even when a row holds one (NN-9: brand and last 4 only)" || bad "card expiry returned $(rd "${U}12" "$BA" "-> 'card'")"
[ "$(rd "${U}12" "$BA" "-> 'extras_open' ->> 'total'")/$(rd "${U}12" "$BA" "-> 'extras_closed' ->> 'total'")/$(as "${U}12" "select jsonb_array_length(public.zella_admin_business_billing('$BA', 2, 4) -> 'extras_closed' -> 'items')" aal2)" = "1/5/1" ] \
  && ok "extras split into open (1) and closed (5), paged (2 a page: the third page has 1)" || bad "extras $(rd "${U}12" "$BA" "-> 'extras_closed' ->> 'total'")"
[ "$(as "${U}12" "select (public.zella_admin_business_billing('$BA') -> 'extras_open' -> 'items' @? '\$[*] ? (@.line_id == \"$LB\")')::text" aal2)" = false ] && ok "another business's extras never appear" || bad "cross extras"
# more than 100 open extras: a page holds at most 100, and the offset reaches one beyond them (SCL-1, review of #188)
q "insert into public.billing_extra_lines (business_id, kind, location_id, catalog_version, price_cents, status, reason, requested_by, requested_as, created_at)
   select '$BB', 'extra_phone_number', '$MAINB', 'v11', 1500, 'requested', 'Test line', '${U}06', 'business_owner', now() - interval '1 day' + g * interval '1 second' from generate_series(1, 104) g" > /dev/null
LFAR=$(q "insert into public.billing_extra_lines (business_id, kind, location_id, catalog_version, price_cents, status, reason, requested_by, requested_as, created_at)
          values ('$BB', 'extra_phone_number', '$MAINB', 'v11', 1500, 'requested', 'The oldest request', '${U}06', 'business_owner', now() - interval '2 days') returning id" | head -1)
pg() { as "${U}12" "select (public.zella_admin_business_billing('$BB', $1, $2) -> 'extras_open' $3)::text" aal2; }
[ "$(pg 500 0 "->> 'total'")/$(pg 500 0 "-> 'items'" | python3 -c 'import json,sys; print(len(json.load(sys.stdin)))')/$(pg 100 0 "-> 'items' @? '\$[*] ? (@.line_id == \"$LFAR\")'")/$(pg 100 100 "-> 'items' @? '\$[*] ? (@.line_id == \"$LFAR\")'")" = "106/100/false/true" ] \
  && ok "106 open extras: a page holds at most 100; the oldest request is on the page at offset 100" || bad "extras past 100: $(pg 500 0 "->> 'total'")"
q "delete from public.billing_extra_lines where business_id = '$BB' and id <> '$LB'" > /dev/null
q "update public.billing_extra_lines set created_at = '2026-11-01 12:00Z' where business_id = '$BA'" > /dev/null   # five closed extras, one time
XP=""; for o in 0 1 2 3 4; do XP="$XP,$(as "${U}12" "select public.zella_admin_business_billing('$BA', 1, $o) -> 'extras_closed' -> 'items' -> 0 ->> 'line_id'" aal2)"; done
[ "$XP" = ",$(as "${U}12" "select string_agg(i ->> 'line_id', ',' order by n) from jsonb_array_elements(public.zella_admin_business_billing('$BA', 100, 0) -> 'extras_closed' -> 'items') with ordinality t(i, n)" aal2)" ] \
  && [ "$(echo "$XP" | tr ',' '\n' | sed '/^$/d' | sort -u | wc -l)" = 5 ] && ok "extras with the same time page in one fixed order: every one once, none repeated" || bad "extras ties $XP"

# ---- 2. Stripe's subscription with an expanded card: nothing of the card beyond brand and last 4 is kept (NN-9)
evt() { q "select public.zella_stripe_event_store(jsonb_build_object('id', '$1', 'type', 'customer.subscription.updated', 'livemode', false, 'created', extract(epoch from now())::bigint, 'data', jsonb_build_object('object', jsonb_build_object('id', 'sub_B', 'object', 'subscription'))), false)" > /dev/null
  q "update public.billing_events set next_attempt_at = now() where external_event_id = '$1'" > /dev/null
  q "select public.zella_stripe_apply_event((select id from public.billing_events where external_event_id = '$1'), \$j\$$2\$j\$::jsonb, false)"; }
q "update public.platform_settings set value = 'true' where key = 'payments_live'" > /dev/null
[ "$(evt evt_c1 '{"id":"sub_B","object":"subscription","status":"active","livemode":false,"items":{"data":[{"id":"si_B","price":{"id":"price_B"}}]},"default_payment_method":{"id":"pm_1","card":{"brand":"mastercard","last4":"5454","exp_month":3,"exp_year":2027,"fingerprint":"fp_x"}}}')" = applied ] \
  && [ "$(q "select metadata ?| array['card_exp_month', 'card_exp_year'] or metadata::text like '%fp_x%' from public.subscriptions where business_id = '$BB'")/$(as "${U}12" "select (public.zella_admin_business_billing('$BB') -> 'card' ?| array['exp_month', 'exp_year', 'expires'])::text" aal2)" = "f/false" ] \
  && ok "an expanded card from Stripe: its expiry and fingerprint are never stored or returned" || bad "card stored $(q "select metadata from public.subscriptions where business_id = '$BB'")"

# ---- 3. the next bill preview: behind payments_live (ARC-8), cached, bound to our customer and subscription
q "update public.platform_settings set value = 'false' where key = 'payments_live'" > /dev/null
[ "$(as "${U}12" "select public.zella_admin_billing_next_bill('$BA') ->> 'reason'" aal2)/$(as "${U}12" "select public.zella_admin_billing_next_bill_target('$BA') ->> 'fetch'" aal2)" = "payments_off/" ] \
  && ok "payments off: no preview, and nothing to fetch" || bad "payments off"
q "update public.platform_settings set value = 'true' where key = 'payments_live'" > /dev/null
[ "$(as "${U}12" "select public.zella_admin_billing_next_bill('$BN') ->> 'reason'" aal2)/$(as "${U}12" "select public.zella_admin_billing_next_bill('$BA') ->> 'reason'" aal2)" = "no_subscription/not_fetched" ] \
  && ok "a new business has no preview; Acme's isn't fetched yet" || bad "none states"
[ "$(as "${U}12" "select concat_ws(',', t ->> 'fetch', t ->> 'customer', t ->> 'subscription') from public.zella_admin_billing_next_bill_target('$BA') t" aal2)" = "true,cus_A,sub_A" ] && ok "the target names only Acme's own customer and subscription" || bad "target"
[ "$(srv "select public.zella_billing_next_bill_store('$BA', '{\"customer\":\"cus_B\",\"subscription\":\"sub_A\",\"currency\":\"usd\",\"total\":1}')")" = BINDING ] && ok "a preview for another customer is refused" || bad "binding"
srv "select public.zella_billing_next_bill_store('$BA', '{\"customer\":\"cus_A\",\"subscription\":\"sub_A\",\"currency\":\"usd\",\"total\":112900,\"amount_due\":112900,\"lines\":{\"data\":[{\"description\":\"Apex plan\",\"amount\":109900}]}}')" > /dev/null
[ "$(as "${U}12" "select public.zella_admin_billing_next_bill('$BA') ->> 'total_minor'" aal2)/$(as "${U}12" "select public.zella_admin_billing_next_bill_target('$BA') ->> 'preview'" aal2)" = "112900/ready" ] \
  && ok "stored with its time, read back; while fresh nothing is fetched again" || bad "cache"
[ "$(as "${U}12" "select public.zella_admin_billing_next_bill('$BA') ->> 'lines_truncated'" aal2)" = false ] && ok "every line Stripe sent: not marked as partial" || bad "lines complete"
srv "select public.zella_billing_next_bill_store('$BA', '{\"customer\":\"cus_A\",\"subscription\":\"sub_A\",\"currency\":\"usd\",\"total\":112900,\"amount_due\":112900,\"lines\":{\"has_more\":true,\"data\":[{\"description\":\"Apex plan\",\"amount\":109900}]}}')" > /dev/null
[ "$(as "${U}12" "select concat_ws('/', p ->> 'lines_truncated', jsonb_array_length(p -> 'lines'), p ->> 'total_minor') from public.zella_admin_billing_next_bill('$BA') p" aal2)" = "true/1/112900" ] \
  && ok "Stripe said more lines exist: the breakdown is marked partial, the total stays Stripe's" || bad "lines truncated $(as "${U}12" "select public.zella_admin_billing_next_bill('$BA')" aal2)"
[ "$(as "${U}01" "select public.zella_admin_billing_next_bill('$BA')" aal2)" = NOT_ALLOWED ] && [ -n "$(as "${U}12" "select public.zella_billing_next_bill_store('$BA', '{}')" aal2 | grep -i 'permission denied')" ] \
  && ok "business members can't read it; nobody signed in can store one" || bad "preview who"

# ---- 4. payments: owed and in dispute totals, documents; an admin's fresh document link
PAY=$(q "insert into public.payments (business_id, amount, amount_minor, currency, status, provider, external_payment_id, paid_at) values ('$BA', 10, 1000, 'usd', 'succeeded', 'stripe', 'pi_D1', now()) returning id" | head -1)
q "insert into public.billing_disputes (business_id, payment_id, stripe_dispute_id, amount_minor, outcome, respond_by) values ('$BA', '$PAY', 'dp_1', 1000, 'open', '2026-12-20 16:00Z')" > /dev/null
[ "$(rd "${U}12" "$BA" "-> 'standing' ->> 'word'")/$(rd "${U}12" "$BA" "-> 'standing' ->> 'dispute_open'")/$(rd "${U}12" "$BA" "-> 'standing' ->> 'in_dispute_minor'")" = "paid_up/true/1000" ] \
  && ok "an open dispute with nothing unpaid: the standing stays Paid up; the dispute is its own field (MA5)" || bad "dispute standing $(rd "${U}12" "$BA" "-> 'standing'")"
DOC=$(q "select public.zella_document_create('$BA', 'plan_change', 'extra_line:$L1', '{\"what\":\"Extra number\"}')")
pays() { as "$1" "select public.zella_admin_billing_payments('$BA', null, 50, 0) $2" aal2; }
[ "$(pays "${U}12" "->> 'owed_minor'")/$(pays "${U}12" "->> 'in_dispute_minor'")" = "113800/1000" ] && ok "owed and in dispute totals" || bad "totals"
[ "$(as "${U}12" "select string_agg(d ->> 'kind', ',' order by d ->> 'kind') from jsonb_array_elements(public.zella_admin_billing_payments('$BA', 'paid', 50, 0) -> 'items' -> 0 -> 'documents') d" aal2)" = "plan_change,stripe_page,stripe_pdf" ] \
  && ok "each invoice carries Stripe's PDF and page and our own document" || bad "documents"
[ "$(as "${U}12" "select public.zella_admin_document_link('$DOC', 'no')" aal2)" = REASON_REQUIRED ] && [ "$(as "${U}08" "select public.zella_admin_document_link('$DOC', 'Owner asked by phone')" aal2)" = NOT_ALLOWED ] \
  && ok "a fresh document link needs a billing reader and a reason" || bad "doc link who"
[ "$(as "${U}12" "select concat_ws('/', r ->> 'document_id', r ->> 'link_ready', coalesce(r ->> 'url', 'no url')) from public.zella_admin_document_link('$DOC', 'Owner asked by phone') r" aal2)/$(q "select count(*) from public.audit_logs where action = 'billing.document_link_made'")" = "$DOC/false/no url/1" ] \
  && ok "with no link address set: no link is claimed (link_ready false, no url); the ask is audited" || bad "doc link unset"
q "insert into public.platform_settings (key, value) values ('document_link_base_url', '\"https://app.example.test/documents\"') on conflict (key) do update set value = excluded.value" > /dev/null
DL=$(as "${U}12" "select concat_ws('|', r ->> 'document_id', r ->> 'link_ready', r ->> 'url') from public.zella_admin_document_link('$DOC', 'Owner asked by phone') r" aal2)
[ "$(echo "$DL" | cut -d'|' -f1-2)" = "$DOC|true" ] && [[ "$(echo "$DL" | cut -d'|' -f3)" == "https://app.example.test/documents?d=$DOC&t="?* ]] \
  && [ "$(q "select count(*) from public.audit_logs where action = 'billing.document_link_made'")/$(q "select count(*) from public.business_document_links where document_id = '$DOC'")" = "2/1" ] \
  && ok "with the link address set: link_ready, a signed url for this document, audited" || bad "doc link $DL"

# ---- 5. disputes for one business, respond by on its clock
[ "$(as "${U}12" "select jsonb_array_length(public.zella_admin_disputes('$BB'::uuid, 50))" aal2)/$(as "${U}12" "select public.zella_admin_disputes('$BA'::uuid, 50) -> 0 ->> 'respond_by_text'" aal2)" = "0/Dec 20, 2026 at 8:00 AM, Los Angeles time" ] \
  && ok "disputes filtered by business, the respond-by date on its own clock" || bad "disputes $(as "${U}12" "select public.zella_admin_disputes('$BA'::uuid, 50)" aal2)"
[ "$(as "${U}08" "select public.zella_admin_disputes('$BA'::uuid, 50)" aal2)" = NOT_ALLOWED ] && ok "support can't read disputes" || bad "disputes who"

# ---- 6. the timeline: roles, never names
q "insert into public.audit_logs (business_id, user_id, action, entity_type) values ('$BA', '${U}07', 'billing.plan_discount_set', 'x'), ('$BA', '${U}10', 'location.extra_approved', 'x'),
   ('$BA', '${U}12', 'billing.extra_line_retried', 'x'), ('$BA', null, 'billing.plan_upgraded', 'x'), ('$BA', '${U}01', 'billing.extra_line_confirmed', 'x'), ('$BB', '${U}06', 'billing.extra_line_confirmed', 'x')" > /dev/null
TL=$(as "${U}12" "select string_agg(distinct i ->> 'by', ',') from jsonb_array_elements(public.zella_admin_billing_timeline('$BA', 100, 0) -> 'items') i" aal2)
# (since sql/zella_partner_equal_owner.sql, D-80, the owner and the partner act under one name)
ROLES="Owner of Zella Voice,Partner,Zella Voice"; zown_now && ROLES="Zella Voice owner,Zella Voice"
[ "$TL" = "Billing Admin,Business owner,$ROLES, automatic" ] && ok "each row says the role that acted, never a name (B4)" || bad "roles $TL"
[ "$(as "${U}12" "select string_agg(distinct i ->> 'by', ',') from jsonb_array_elements(public.zella_admin_billing_timeline('$BB', 100, 0) -> 'items') i where i ->> 'source' = 'stripe'" aal2)" = Stripe ] \
  && ok "Stripe's own events are in the other business's timeline, by Stripe, never in Acme's" || bad "stripe events"
[ "$(as "${U}12" "select (public.zella_admin_billing_timeline('$BA', 100, 0)::text ~ 'person[0-9]+@|${U}')::text" aal2)" = false ] && ok "no email or person id in the timeline" || bad "names"
[ "$(as "${U}12" "select jsonb_array_length(public.zella_admin_billing_timeline('$BA', 2, 0) -> 'items')" aal2)/$(as "${U}12" "select (public.zella_admin_billing_timeline('$BA', 100, 0) ->> 'total')::int > 2" aal2)" = "2/t" ] \
  && ok "paged" || bad "timeline pages"
TN=$(as "${U}12" "select public.zella_admin_billing_timeline('$BA', 100, 0) ->> 'total'" aal2); TP=""
for o in $(seq 0 $((TN - 1))); do TP="$TP,$(as "${U}12" "select i ->> 'what' || ':' || (i ->> 'by') from jsonb_array_elements(public.zella_admin_billing_timeline('$BA', 1, $o) -> 'items') i" aal2)"; done
[ "$TP" = ",$(as "${U}12" "select string_agg(i ->> 'what' || ':' || (i ->> 'by'), ',' order by n) from jsonb_array_elements(public.zella_admin_billing_timeline('$BA', 100, 0) -> 'items') with ordinality t(i, n)" aal2)" ] \
  && ok "rows written at the same time page in one fixed order, one at a time ($TN rows)" || bad "timeline ties $TP"
[ "$(as "${U}02" "select public.zella_admin_billing_timeline('$BA', 10, 0)" aal2)" = NOT_ALLOWED ] && ok "a business admin can't read it" || bad "timeline who"

# ---- 7. the overview: packs, rollover with its cap, spend above the plan
PER=$(q "select id from public.billing_periods where business_id = '$BA' order by period_start desc limit 1")
q "insert into public.pack_purchases (business_id, pack_code, resource, quantity, price_cents, status, source, reason, period_id, idempotency_key) values
     ('$BA', 'minutes_250', 'minutes', 250, 7000, 'granted', 'owner_purchase', 'Bought minutes', '$PER', 'pack-ov-0001');
   insert into public.allowance_buckets (business_id, period_id, resource, kind, granted, used, expires_at, pack_purchase_id)
     select '$BA', '$PER', 'minutes', 'pack', 250, 70, now() + interval '47 days', id from public.pack_purchases where idempotency_key = 'pack-ov-0001';
   insert into public.allowance_buckets (business_id, period_id, resource, kind, granted, used, expires_at) values ('$BA', '$PER', 'minutes', 'rollover', 20, 5, now() + interval '20 days');
   insert into public.business_usage_preferences (business_id, overage_mode, spend_limit_cents) values ('$BA', 'pay_as_you_go', 30000);
   insert into public.usage_charges (business_id, period_id, resource, idempotency_key, quantity, over_quantity, source_kind, occurred_at) values ('$BA', '$PER', 'minutes', 'call-ov-00001', 30, 10, 'call', now())" > /dev/null
ov() { as "$1" "select public.zella_billing_overview('$BA') $2" aal2; }
[ "$(ov "${U}01" "-> 'packs_bought' -> 0 ->> 'left'")/$(ov "${U}01" "-> 'rollover' ->> 'carried_in'")/$(ov "${U}01" "-> 'rollover' ->> 'cap'")" = "180/20/20" ] \
  && ok "packs with what is left and when they expire; rollover carried in (20) against its cap (20% of 100 minutes)" || bad "overview $(ov "${U}01" "-> 'rollover'")"
[ "$(ov "${U}12" "-> 'spend' ->> 'spent_above_plan_minor'")/$(ov "${U}12" "-> 'spend' ->> 'spend_cap_minor'")" = "$(( 10 * $(q "select coalesce(overage_cents_per_minute, 0) from public.business_plans where business_id = '$BA' order by version desc limit 1") ))/30000" ] \
  && ok "spend above the plan against the spend cap" || bad "spend $(ov "${U}12" "-> 'spend'")"
[ "$(ov "${U}02" "")" = NOT_ALLOWED ] && ok "the overview stays owner and billing only" || bad "overview who"

# ---- 8. the card reminder: once a day, audited
[ "$(as "${U}13" "select public.zella_admin_card_reminder('$BA', 'Card expires soon')" aal2)/$(as "${U}08" "select public.zella_admin_card_reminder('$BA')" aal2)/$(as "${U}01" "select public.zella_admin_card_reminder('$BA')" aal2)" = "NOT_ALLOWED/NOT_ALLOWED/NOT_ALLOWED" ] \
  && ok "only billing admins who can manage, and the owner or the partner, may send it" || bad "reminder who"
[ "$(as "${U}12" "select concat_ws(',', r ->> 'queued', r ->> 'email', r ? 'sent') from public.zella_admin_card_reminder('$BA', 'Card expires soon') r" aal2)/$(q "select count(*) from public.billing_email_intents where code = 'B2' and business_id = '$BA'")" = "true,B2,f/1" ] \
  && [ "$(q "select count(*) from public.audit_logs where action = 'billing.card_reminder_queued'")/$(q "select count(*) from public.audit_logs where action = 'billing.card_reminder_sent'")" = 1/0 ] \
  && ok "a billing admin queues the existing card email (B2) once; audited as queued, never as sent (NN-11)" || bad "reminder"
[ "$(as "${U}10" "select concat_ws(',', r ->> 'queued', r ->> 'last_queued_at' is not null) from public.zella_admin_card_reminder('$BA') r" aal2)/$(q "select count(*) from public.billing_email_intents where code = 'B2' and business_id = '$BA'")" = "false,t/1" ] \
  && ok "again the same day (even by the partner): nothing queued, it says when the last one was queued" || bad "reminder twice"
q "update public.billing_email_intents set status = 'held', error = 'test: the outbox held it' where code = 'B2' and business_id = '$BA'" > /dev/null
[ "$(as "${U}12" "select r ->> 'queued' from public.zella_admin_card_reminder('$BA', 'The first one was held') r" aal2)/$(q "select string_agg(status, ',' order by created_at) from public.billing_email_intents where code = 'B2' and business_id = '$BA'")" = "true/held,pending" ] \
  && [ "$(as "${U}12" "select r ->> 'queued' from public.zella_admin_card_reminder('$BA') r" aal2)" = false ] \
  && ok "a reminder the outbox held does not count: a further one is queued that day, then no more" || bad "reminder after held $(q "select string_agg(status || ' ' || dedupe_key, ',') from public.billing_email_intents where code = 'B2' and business_id = '$BA'")"
q "update public.platform_admins set is_active = false where user_id = '${U}12'" > /dev/null
[ "$(as "${U}10" "select string_agg(distinct i ->> 'by', ',') from jsonb_array_elements(public.zella_admin_billing_timeline('$BA', 100, 0) -> 'items') i where i ->> 'what' = 'billing.card_reminder_queued'" aal2)" = "Billing Admin" ] \
  && ok "after the billing admin leaves, their reminders still say the role recorded at the time" || bad "recorded role"
q "update public.platform_admins set is_active = true where user_id = '${U}12'" > /dev/null
[ "$(as "${U}07" "select public.zella_admin_card_reminder('$BN')" aal2)" = NO_SUBSCRIPTION ] && ok "a business with no subscription has no card to remind about" || bad "reminder new"

# ---- 9. cost and margin: the owner and the partner only (O3)
q "insert into public.voice_pricing (provider, unit_cost, effective_from) values ('other', 0.05, now() - interval '30 days');
   insert into public.platform_settings (key, value) values ('billing_rules', '{\"unit_costs\":{\"sms_part\":1}}') on conflict (key) do update set value = excluded.value;
   insert into public.usage_charges (business_id, period_id, resource, idempotency_key, quantity, source_kind, occurred_at) values ('$BA', '$PER', 'texts', 'sms-cost-00001', 10, 'sms', now())" > /dev/null
q "update public.billing_invoices set paid_at = now() where stripe_invoice_id = 'in_X1'" > /dev/null
C=$(as "${U}07" "select concat_ws('/', c -> 'periods' -> 0 ->> 'cost_minor', c -> 'periods' -> 0 ->> 'paid_minor', c -> 'periods' -> 0 ->> 'margin_minor', c ->> 'costs_complete', c -> 'missing_costs' ->> 0) from public.zella_owner_billing_costs('$BA', 6) c" aal2)
[ "$C" = "160/1000/840/false/email" ] && ok "cost from the usage ledger (30 minutes at 5 cents, 10 texts at 1 cent), margin after what was paid; a missing cost is named" || bad "costs $C"
# a period that used something whose cost isn't set has no cost and no margin (never a margin from part of the costs)
q "insert into public.usage_charges (business_id, period_id, resource, idempotency_key, quantity, source_kind, occurred_at) values ('$BA', '$PER', 'emails', 'email-cost-00001', 5, 'email', now())" > /dev/null
C=$(as "${U}07" "select concat_ws('/', coalesce(c -> 'periods' -> 0 ->> 'cost_minor', 'null'), c -> 'periods' -> 0 ->> 'paid_minor', coalesce(c -> 'periods' -> 0 ->> 'margin_minor', 'null'), coalesce(c -> 'periods' -> 0 ->> 'margin_percent', 'null'), (c -> 'periods' -> 0 ->> 'emails')::numeric::int::text, c -> 'missing_costs' ->> 0) from public.zella_owner_billing_costs('$BA', 6) c" aal2)
[ "$C" = "null/1000/null/null/5/email" ] && ok "emails used without an email cost set: cost and margin are null (not worked out from part of the costs), the usage still shown" || bad "partial costs $C"
[ "$(as "${U}10" "select public.zella_owner_billing_costs('$BA', 6) ->> 'business_id'" aal2)/$(as "${U}12" "select public.zella_owner_billing_costs('$BA', 6)" aal2)/$(as "${U}01" "select public.zella_owner_billing_costs('$BA', 6)" aal2)" = "$BA/NOT_ALLOWED/NOT_ALLOWED" ] \
  && ok "the partner reads it; a billing admin and the business owner can't" || bad "costs who"
if ! zown_now; then   # (what follows applies and rolls back files: never on production now)
# ---- 10. with the read only stage applied: payment failed until day 3, read only from then (BIL-6). The stage file is
# sql/zella_billing_read_only.sql from claude/business-manage-backend (commit ed54cc14), never merged here. The fixture
# is pinned by its git blob id, so a later tip of that branch can never change what this suite applies. Prerequisite:
# that blob in the local object store (fetched once from that branch if missing). Everything above runs without it.
RO_BLOB=5982a833ce639e48fd062e974bbece5da27374e7
RO="$(mktemp -d)/zella_billing_read_only.sql"
git -C "$REPO" cat-file -e "$RO_BLOB" 2>/dev/null || git -C "$REPO" fetch -q origin claude/business-manage-backend 2>/dev/null
if git -C "$REPO" cat-file blob "$RO_BLOB" > "$RO" 2>/dev/null; then
  "${P[@]}" -f "$RO" > /dev/null 2>&1 && ok "the read only stage applies on top" || bad "read only file: $("${P[@]}" -f "$RO" 2>&1 | grep -m1 ERROR)"
  q "update public.subscriptions set status = 'past_due' where business_id = '$BA'; update public.subscriptions set past_due_since = now() - interval '2 days' where business_id = '$BA'" > /dev/null
  [ "$(rd "${U}12" "$BA" "-> 'standing' ->> 'word'")/$(rd "${U}12" "$BA" "-> 'standing' ->> 'read_only_built'")" = "payment_failed/true" ] && ok "2 days unpaid: payment failed, read only on its date" || bad "ro day 2 $(rd "${U}12" "$BA" "-> 'standing'")"
  q "update public.subscriptions set past_due_since = now() - interval '4 days' where business_id = '$BA'" > /dev/null
  [ "$(rd "${U}12" "$BA" "-> 'standing' ->> 'word'")/$(rd "${U}12" "$BA" "-> 'standing' ->> 'read_only_on'")" = "read_only/$(q "select to_json(public.zella_billing_read_only_at('$BA')) #>> '{}'")" ] \
    && ok "4 days unpaid: Read only, with the date it began" || bad "ro day 4 $(rd "${U}12" "$BA" "-> 'standing'")"
  q "update public.subscriptions set status = 'active', past_due_since = null where business_id = '$BA'" > /dev/null
else bad "prerequisite missing: the pinned read only stage file (git blob $RO_BLOB from claude/business-manage-backend)"; fi
[ "$(rollback_try $M)" = ROLLBACK_HAS_DATA ] && ok "the rollback refuses while a cached preview exists" || bad "rollback data: $(rollback_err $M)"
# ---- 11. the other starting version of zella_billing_overview (after sql/zella_pack_90_days.sql): applies, applies
# again, rolls back exactly and twice, applies again (DB-2, DB-4)
md() { q "select md5(pg_get_functiondef('$1'::regprocedure))"; }
q "delete from public.billing_next_bill_previews" > /dev/null
rollback $M && [ "$(md 'public.zella_billing_overview(uuid)')" = 60ff47ecb6c23b6bd7b82f0009096b34 ] && ok "rolled back to the first starting version of the overview" || bad "rollback to A: $(rollback_err $M)"
# zella_pack_90_days.sql comes after sql/zella_stripe_owner_pay.sql (owner decision, 4 Dec 2026), which needs the embedded checkout
for f in zella_stripe_embedded_checkout zella_stripe_owner_pay zella_rollover_minutes_cap; do apply $f || { bad "needs $f: $(apply_err $f)"; loc_done; exit 1; }; done
# the second starting version is main's zella_pack_90_days.sql applied before this file. The deploy queue repair (15 Dec
# 2026) rebased the pending pack file onto production, where this file is applied: it now changes
# zella_billing_overview_v1, after this file (section 12). So main's version of it, and of its rollback, is read from
# main's commit (git show, never the working tree, never into this branch)
MAIN_SRC=c2613a7e915e2c29f14fb536825ed1dcd9d00c89
main_sql() { git -C "$REPO" show "$MAIN_SRC:sql/$1" | "${P[@]}" -f - > "$ZLOG/main_$(basename "$1")" 2>&1; }
main_sql zella_pack_90_days.sql || { bad "needs main's zella_pack_90_days: $(grep -m1 ERROR "$ZLOG/main_zella_pack_90_days.sql")"; loc_done; exit 1; }
[ "$(md 'public.zella_billing_overview(uuid)')" = 60ace1d47f5cf0701d64447deef81b87 ] && ok "the overview is now the second starting version" || bad "version B $(md 'public.zella_billing_overview(uuid)')"
apply_cycle $M
[ "$(md 'public.zella_billing_overview_v1(uuid)')/$(ov "${U}01" "-> 'rollover' ? 'cap'")" = "dc9219c92f0ca789f53315f0b3733035/t" ] && ok "from the second version: renamed with its own md5, and the wrapper reads through it" || bad "version B renamed"
rollback $M && [ "$(md 'public.zella_billing_overview(uuid)')" = 60ace1d47f5cf0701d64447deef81b87 ] && ok "rolled back: the second version is restored exactly" || bad "rollback to B: $(rollback_err $M)"
# ---- 12. the deploy order now (deploy queue repair, 15 Dec 2026): this file is in production and sql/zella_pack_90_days.sql
# (pending) changes the body the wrapper reads, zella_billing_overview_v1. From the first starting version: this file,
# then the pack file, gives the same body as the other order (dc9219c9...), and each rolls back exactly in turn
main_sql rollback/zella_pack_90_days_rollback.sql && [ "$(md 'public.zella_billing_overview(uuid)')" = 60ff47ecb6c23b6bd7b82f0009096b34 ] \
  || { bad "main's pack rollback back to the first version: $(grep -m1 ERROR "$ZLOG/main_zella_pack_90_days_rollback.sql")"; loc_done; exit 1; }
apply $M && [ "$(md 'public.zella_billing_overview_v1(uuid)')" = 0e78b95288b7580650f14fc542509f9f ] && ok "current order: this file on the first version gives production's body (0e78b952...)" || bad "current order apply: $(apply_err $M)"
apply zella_pack_90_days && [ "$(md 'public.zella_billing_overview_v1(uuid)')" = dc9219c92f0ca789f53315f0b3733035 ] && [ "$(ov "${U}01" "-> 'rollover' ? 'cap'")" = t ] \
  && ok "current order: the pack file then changes that body to the same md5 as the other order, and the wrapper reads through it" || bad "current order pack: $(apply_err zella_pack_90_days) $(md 'public.zella_billing_overview_v1(uuid)')"
apply zella_pack_90_days && [ "$(md 'public.zella_billing_overview_v1(uuid)')" = dc9219c92f0ca789f53315f0b3733035 ] && ok "current order: the pack file applies again with no change" || bad "current order pack twice: $(apply_err zella_pack_90_days)"
"${P[@]}" -f "$REPO/sql/rollback/zella_pack_90_days_rollback.sql" > "$ZLOG/rollback_pack" 2>&1 && [ "$(md 'public.zella_billing_overview_v1(uuid)')" = 0e78b95288b7580650f14fc542509f9f ] \
  && ok "current order: the pack file's rollback restores production's body exactly" || bad "current order pack rollback: $(grep -m1 ERROR "$ZLOG/rollback_pack")"
rollback $M && [ "$(md 'public.zella_billing_overview(uuid)')" = 60ff47ecb6c23b6bd7b82f0009096b34 ] && ok "current order: then this file's rollback restores the first version exactly" || bad "current order rollback: $(rollback_err $M)"
fi
loc_done
