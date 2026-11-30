#!/usr/bin/env bash
# sql/zella_stripe_plan_change.sql on an ISOLATED copy of the production schema (never production). Test data only.
# Before: an upgrade's paid invoice (subscription_update) is quarantined. Then: apply, apply again, rollback twice,
# apply again, drift refused; only billing.manage admins start a change, with a reason; one open change per
# subscription; an expired preview can't be confirmed; an upgrade paid at another amount than the preview, or with a
# price that isn't ours, is quarantined with nothing applied; the rollback refuses while changes exist.
# The full flow through the fake Stripe is tests/stripe_plan_change/flow_test.ts.
HERE="$(cd "$(dirname "$0")" && pwd)"; . "$HERE/../stripe_pipeline/lib.sh"
zf_build zlf_t_change zella_stripe_pipeline zella_owner_onboarding zella_stripe_checkout zella_stripe_renewals zella_stripe_packs zella_stripe_refunds zella_stripe_cancel zella_stripe_invoices zella_stripe_disputes zella_stripe_emails zella_stripe_reconcile
q "update public.platform_settings set value = 'true' where key = 'payments_live'" > /dev/null
b=$(zf_business "Change One"); u=$(owner_of "$b"); plan=$(zf_plan "$b" 29900 0); zf_active "$b" "$plan" 29900 PC
q "update public.subscriptions set metadata = metadata || '{\"stripe_item\":\"si_PC\",\"stripe_price\":\"price_PC\"}' where business_id = '$b'; select public.zella_stripe_link_add('prod_PC', 'product', '$b', false)" > /dev/null
v2=$(zf_plan "$b" 59900 0 monthly false 2)
inv() { echo "{\"id\":\"$1\",\"object\":\"invoice\",\"status\":\"paid\",\"currency\":\"usd\",\"amount_paid\":$2,\"amount_due\":$2,\"total\":$2,\"customer\":\"cus_PC\",\"billing_reason\":\"subscription_update\",\"livemode\":false,\"parent\":{\"subscription_details\":{\"subscription\":\"sub_PC\"}},\"lines\":{\"data\":[{\"amount\":$2,\"pricing\":{\"price_details\":{\"price\":\"$3\"}}}],\"has_more\":false}}"; }
[ "$(zf_apply evt_u0 invoice.paid "$(inv in_U0 1000 price_PC)")" = "quarantined" ] && ok "before: an upgrade's invoice can't be granted" || bad "before"
zf_cycle zella_stripe_plan_change zella_stripe_plan_change_rollback 'public.zella_stripe_grant_subscription_update(jsonb,jsonb)' '^zella_(admin_plan_change|plan_change_next|owner_plan_change|stripe_(after_change_price|after_preview|after_schedule|failed_upgrade|grant_subscription_update|on_customer_subscription_updated|on_customer_subscription_pending))'
admin=f5000000-0000-0000-0000-000000000001; ro=f5000000-0000-0000-0000-000000000002
q "insert into auth.users (id, email, email_confirmed_at) values ('$admin', 'owner@change.test', now()), ('$ro', 'ro@change.test', now());
   insert into auth.identities (user_id, provider, email, identity_data)
   select id, 'email', email, jsonb_build_object('email', email, 'email_verified', true) from auth.users where id in ('$admin', '$ro');
   insert into public.platform_admins (user_id, role) values ('$admin', 'zella_owner'), ('$ro', 'read_only_admin')" > /dev/null || exit 1
[ "$(as_user_e "$ro" aal2 "select public.zella_admin_plan_change_start('$b', '$v2', 'More minutes needed')")" = "NOT_ALLOWED" ] && ok "an admin without billing.manage can't start a change" || bad "ro"
[ "$(as_user_e "$u" aal2 "select public.zella_admin_plan_change_start('$b', '$v2', 'More minutes needed')")" = "NOT_ALLOWED" ] && ok "a business owner can't start one" || bad "owner start"
[ "$(as_user_e "$admin" aal2 "select public.zella_admin_plan_change_start('$b', '$v2', 'no')")" = "REASON_REQUIRED" ] && ok "a reason is required" || bad "reason"
cid=$(as_user "$admin" aal2 "select public.zella_admin_plan_change_start('$b', '$v2', 'More minutes needed') ->> 'change_id'")
[ "$(q "select idempotency_key from public.billing_outbox where local_id = '$cid'")" = "price:$v2" ] && ok "the new version's Stripe Price comes first" || bad "price first"
[ "$(as_user_e "$admin" aal2 "select public.zella_admin_plan_change_start('$b', '$v2', 'More minutes again')" | head -1)" != "" ] && [ "$(q "select count(*) from public.billing_plan_changes")" = "1" ] && ok "one open change per subscription" || bad "one open"
zf_sent "$b" price_PC2 '{"unit_amount":59900}' > /dev/null
[ "$(q "select (body #>> '{subscription_details,items,0,id}') || ',' || (body #>> '{subscription_details,items,0,price}') || ',' || (body #>> '{subscription_details,proration_behavior}') from public.billing_outbox where kind = 'preview'")" = "si_PC,price_PC2,always_invoice" ] && ok "then Stripe's preview for our item and the new Price" || bad "preview body"
zf_sent "$b" upcoming_PC '{"total":15000}' > /dev/null
[ "$(as_user "$u" aal2 "select public.zella_owner_plan_change('$b') ->> 'amount_today_minor'")" = "15000" ] && ok "the owner sees Stripe's amount" || bad "owner sees"
q "update public.billing_plan_changes set preview_expires_at = now() - interval '1 second'" > /dev/null
[ "$(as_user_e "$u" aal2 "select public.zella_owner_plan_change_confirm('$b', '$cid')")" = "PREVIEW_EXPIRED" ] && ok "a preview older than 15 minutes can't be confirmed" || bad "expired"
q "update public.billing_plan_changes set status = 'confirmed', preview_expires_at = now() + interval '10 minutes'" > /dev/null
[ "$(zf_apply evt_u1 invoice.paid "$(inv in_U1 14000 price_PC2)")" = "quarantined" ] && ok "paid at another amount than the preview: quarantined" || bad "amount"
[ "$(zf_apply evt_u2 invoice.paid "$(inv in_U2 15000 price_OTHER)")" = "quarantined" ] && ok "a price that isn't ours: quarantined" || bad "price"
[ "$(q "select status from public.billing_plan_changes")" = "confirmed" ] && ok "nothing applied from a quarantined invoice" || bad "applied"
credit=$(inv in_U3 15000 price_PC2 | python3 -c "import json,sys; d=json.load(sys.stdin); d['amount_paid']=10000; d['amount_due']=10000; print(json.dumps(d))")
[ "$(zf_apply evt_u3 invoice.paid "$credit")" = "applied" ] && [ "$(q "select status from public.billing_plan_changes")" = "applied" ] && ok "the previewed total with our price, part paid from Stripe credit: applied" || bad "apply: $(q "select error from public.billing_events where external_event_id = 'evt_u3'")"
# a preview past its 15 minutes no longer blocks a new change: the next start expires it
v3=$(zf_plan "$b" 79900 0 monthly false 3)
c2=$(as_user "$admin" aal2 "select public.zella_admin_plan_change_start('$b', '$v3', 'Even more minutes') ->> 'change_id'")
zf_sent "$b" price_PC3 '{"unit_amount":79900}' > /dev/null; zf_sent "$b" upcoming_PC3 '{"total":5000}' > /dev/null
q "update public.billing_plan_changes set preview_expires_at = now() - interval '1 second' where id = '$c2'" > /dev/null
c3=$(as_user "$admin" aal2 "select public.zella_admin_plan_change_start('$b', '$v3', 'Even more minutes, again') ->> 'change_id'")
[ -n "$c3" ] && [ "$c3" != "$c2" ] && [ "$(q "select status from public.billing_plan_changes where id = '$c2'")" = "expired" ] && ok "a stale preview is expired when the next change starts" || bad "stale preview: $c3"
# Stripe drops an unpaid pending upgrade: the confirmed change fails, the plan stays, a new change can start
q "update public.billing_plan_changes set status = 'confirmed' where id = '$c3'" > /dev/null
[ "$(zf_apply evt_pe0 customer.subscription.pending_update_expired '{"id":"sub_PC","object":"subscription","status":"active","livemode":false}')" = "ignored" ] \
  && [ "$(q "select status from public.billing_plan_changes where id = '$c3'")" = "confirmed" ] && ok "an expiry notice never fails a confirmed change whose upgrade wasn't sent to Stripe yet" || bad "unsent upgrade"
q "select public.zella_billing_outbox_add('$b', 'upgrade', 'upgrade:$c3', 'POST', '/v1/subscriptions/sub_PC', '{}', 'plan_change', '$c3')" > /dev/null
q "update public.billing_outbox set status = 'sent', updated_at = now() - interval '1 minute' where idempotency_key = 'upgrade:$c3'" > /dev/null
[ "$(zf_apply evt_pe1 customer.subscription.pending_update_expired '{"id":"sub_PC","object":"subscription","status":"active","livemode":false}')" = "applied" ] \
  && [ "$(q "select status from public.billing_plan_changes where id = '$c3'")" = "failed" ] && ok "an expired pending update fails the confirmed change" || bad "pending update expired"
[ -n "$(as_user "$admin" aal2 "select public.zella_admin_plan_change_start('$b', '$v3', 'Third try for more minutes') ->> 'change_id'")" ] && ok "after that a new change can start" || bad "start after expiry"
# a downgrade already scheduled at Stripe: no other change starts (both are never applied)
q "update public.billing_plan_changes set status = 'cancelled' where status in ('preparing', 'previewed', 'confirmed');
   insert into public.billing_plan_changes (business_id, subscription_id, from_plan_id, to_plan_id, direction, status, reason)
   select '$b', id, '$v2', '$plan', 'down', 'scheduled', 'Fewer minutes' from public.subscriptions where business_id = '$b'" > /dev/null
[ "$(as_user_e "$admin" aal2 "select public.zella_admin_plan_change_start('$b', '$v3', 'Upgrade over a scheduled downgrade')")" = "DOWNGRADE_SCHEDULED" ] && ok "a change over a scheduled downgrade is refused" || bad "scheduled downgrade"
# a person cancels it: Stripe releases the schedule first, then the change is cancelled and changes can start again
dn=$(q "select id from public.billing_plan_changes where status = 'scheduled'"); q "update public.billing_plan_changes set stripe_schedule_id = 'sub_sched_PC' where id = '$dn'" > /dev/null
[ "$(as_user "$admin" aal2 "select public.zella_admin_plan_change_cancel('$dn', 'Owner asked to keep the plan') ->> 'status'")" = "releasing" ] \
  && [ "$(q "select path from public.billing_outbox where idempotency_key = 'release:$dn'")" = "/v1/subscription_schedules/sub_sched_PC/release" ] && ok "a person cancels a scheduled downgrade: Stripe releases the schedule first" || bad "cancel downgrade"
rel=$(q "select id from public.billing_outbox where idempotency_key = 'release:$dn'"); q "select id from public.zella_billing_outbox_claim(1, '$rel')" > /dev/null
q "select public.zella_billing_outbox_result('$rel', true, 'sub_sched_PC', '{\"id\":\"sub_sched_PC\",\"object\":\"subscription_schedule\",\"status\":\"released\",\"livemode\":false}', null, false, false, 1)" > /dev/null
[ "$(q "select status from public.billing_plan_changes where id = '$dn'")" = "cancelled" ] && ok "once released, the downgrade is cancelled" || bad "released: $(q "select status from public.billing_plan_changes where id = '$dn'")"
# a scheduled downgrade that took effect (Stripe now bills its lower Price) is finished and no longer blocks a change
q "insert into public.billing_plan_changes (business_id, subscription_id, from_plan_id, to_plan_id, direction, status, reason)
   select '$b', id, '$v2', '$plan', 'down', 'scheduled', 'Fewer minutes again' from public.subscriptions where business_id = '$b'" > /dev/null
[ "$(zf_apply evt_dn1 customer.subscription.updated '{"id":"sub_PC","object":"subscription","status":"active","livemode":false,"items":{"data":[{"id":"si_PC","price":{"id":"price_PC"}}]}}')" = "applied" ] \
  && [ "$(q "select count(*) from public.billing_plan_changes where status = 'scheduled'")" = "0" ] && ok "the downgrade taking effect ends its block" || bad "downgrade done: $(q "select string_agg(status, ',') from public.billing_plan_changes")"
# Stripe refuses a release: the refusal is recorded, the downgrade stays scheduled, and a new cancel is refused until a person resolves it
dn2=$(q "insert into public.billing_plan_changes (business_id, subscription_id, from_plan_id, to_plan_id, direction, status, reason, stripe_schedule_id)
         select '$b', id, '$v2', '$plan', 'down', 'scheduled', 'Fewer minutes, third time', 'sub_sched_PC2' from public.subscriptions where business_id = '$b' returning id" | head -1)
# twice in one transaction, then once more later: one release command, one audit row
[ "$(as_user "$admin" aal2 "select string_agg(x, ',') from (select public.zella_admin_plan_change_cancel('$dn2', 'Owner asked to keep the plan') ->> 'changed' x union all select public.zella_admin_plan_change_cancel('$dn2', 'Owner asked to keep the plan') ->> 'changed') y")" = "true,false" ] \
  && ok "two cancels in one transaction: the second finds the first's command" || bad "same transaction"
[ "$(as_user "$admin" aal2 "select public.zella_admin_plan_change_cancel('$dn2', 'Owner asked to keep the plan') ->> 'changed'")" = "false" ] \
  && [ "$(q "select count(*) from public.audit_logs where action = 'billing.plan_downgrade_cancelled' and entity_id = '$dn2'")" = "1" ] && ok "asking again while the release is pending sends nothing new and audits once" || bad "cancel twice"
rel2=$(q "select id from public.billing_outbox where idempotency_key = 'release:$dn2'"); q "select id from public.zella_billing_outbox_claim(1, '$rel2')" > /dev/null
q "select public.zella_billing_outbox_result('$rel2', false, null, '{\"type\":\"invalid_request_error\"}', 'schedule already released', false, false, 1)" > /dev/null
[ "$(q "select status || ',' || (release_error is not null) from public.billing_plan_changes where id = '$dn2'")" = "scheduled,true" ] \
  && [ "$(as_user_e "$admin" aal2 "select public.zella_admin_plan_change_cancel('$dn2', 'Owner asked to keep the plan')")" = "RELEASE_REFUSED" ] \
  && ok "a release Stripe refuses is recorded on the change, and cancelling again says so (never a release that won't run)" || bad "release refused"
out=$("${P[@]}" -d "$DB" -f "$ZF_REPO/sql/rollback/zella_stripe_plan_change_rollback.sql" 2>&1); [[ "$out" == *ROLLBACK_HAS_DATA* ]] && ok "the rollback refuses while changes exist" || bad "rollback data"
zf_cycle zella_stripe_plan_save_guard zella_stripe_plan_save_guard_rollback 'public.zella_admin_plan_save(uuid,jsonb,jsonb,text)' '^zella_(admin_plan_(save|get)|stripe_on_checkout_session_completed)$'
"${P[@]}" -d "$DB" -f "$HERE/plan_save_guard.sql" || bad "Stripe plan save guard behavior"
# Checkout has no subscription row to lock yet. Verify it takes the plan save lock for this business on first insert.
checkout_biz=$(zf_business "Checkout Lock"); checkout_plan=$(zf_plan "$checkout_biz" 29900 0)
checkout_id=$(q "insert into public.billing_checkouts (business_id, business_plan_id, mode, first_amount_minor, setup_fee_minor, idempotency_key)
  values ('$checkout_biz', '$checkout_plan', 'pay', 29900, 0, 'checkout-lock-test') returning id")
q "select public.zella_stripe_link_add('cus_LOCK', 'customer', '$checkout_biz', false);
   select public.zella_stripe_link_add('cs_LOCK', 'checkout_session', '$checkout_biz', false, 'checkout', '$checkout_id', 29900)" > /dev/null
lock_result=$(q "begin;
  select public.zella_stripe_on_checkout_session_completed(null, '{\"id\":\"cs_LOCK\",\"customer\":\"cus_LOCK\",\"status\":\"complete\",\"mode\":\"subscription\",\"subscription\":\"sub_LOCK\"}');
  select exists (select from pg_locks, (select hashtextextended('zella_business_plan:$checkout_biz', 0) as k) plan_lock
    where pid = pg_backend_pid() and locktype = 'advisory' and mode = 'ExclusiveLock' and granted and objsubid = 1
      and classid::bigint = ((k >> 32) & 4294967295) and objid::bigint = (k & 4294967295));
  select provider from public.subscriptions where business_id = '$checkout_biz';
  rollback;")
[ "$lock_result" = $'applied\nt\nstripe' ] && ok "Checkout takes the plan save lock when it creates the subscription" || bad "Checkout lock: $lock_result"
# If a newer plan was saved while Checkout was open, the old completion must not bind a subscription.
zf_plan "$checkout_biz" 59900 0 monthly false 2 > /dev/null || exit 1
stale_result=$(zf_apply evt_stale_checkout checkout.session.completed '{"id":"cs_LOCK","object":"checkout.session","customer":"cus_LOCK","status":"complete","mode":"subscription","subscription":"sub_LOCK","livemode":false}')
[ "$stale_result" = "quarantined" ] && [ "$(q "select error like '%checkout plan is no longer current%' from public.billing_events where external_event_id = 'evt_stale_checkout'")" = "t" ] \
  && [ "$(q "select status from public.billing_checkouts where id = '$checkout_id'")" = "preparing" ] \
  && [ "$(q "select not exists (select 1 from public.subscriptions where business_id = '$checkout_biz') and not exists (select 1 from public.billing_stripe_links where stripe_id = 'sub_LOCK')")" = "t" ] \
  && ok "A stale Checkout completion is quarantined before binding the subscription" || bad "Stale Checkout: $stale_result"
echo "$fails failed"; [ "$fails" = 0 ]
