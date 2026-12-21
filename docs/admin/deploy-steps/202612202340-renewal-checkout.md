# The prepaid renewal checkout, server side, part 1 (D-217, D-218, D-219, D-318; 20 Dec 2026)

Needs the owner's approval (NN-4). Applying it charges nobody: nothing calls the start until part 2 (billing-api's
actions) and the CRM screen exist.

1. Apply `sql/zella_renewal_checkout.sql` at read committed (it refuses otherwise). It needs only applied files.
2. Check:
   - `select md5(pg_get_functiondef('public.zella_stripe_on_payment_intent_succeeded(billing_events,jsonb)'::regprocedure));`
     is `e23581f356b3bf09c0f116b2cee6b1f3`;
   - `select to_regclass('public.renewal_checkouts') is not null and to_regprocedure('public.zella_owner_renewal_checkout(uuid)') is not null;` is true.
3. The renewal link job is NOT scheduled. Scheduling `select public.zella_renewal_link_due(50);` (for example every hour)
   is its own owner approval, together with the renewal stop.
4. The renewal stop (`sql/zella_payment_stop_renewal.sql`, 202612202200) now has its entry point but stays held
   (`skip:`) until owners can pay (part 2 and the CRM screen).

Rollback: `sql/rollback/zella_renewal_checkout_rollback.sql` (exact; refuses while a checkout is paid or waiting, or while
the renewal stop is applied: roll that back first).

**D-349 (21 Dec 2026, after the Stripe sandbox checks).** The same file now also makes `renewal_upgrade_quotes` and two
server-only functions (`zella_renewal_upgrade_need`, `zella_renewal_quote_record`); deploy billing-api together with it
(its new `renewal_quote` action, and the start's `QUOTE_REQUIRED` handling), or an upgrade renewing early is refused
(`QUOTE_REQUIRED`, nothing charged). `sql/zella_autopay_consent.sql` adds `zella_billing_customer_email`: billing-api
sets the billing email on the Stripe customer before automatic payment goes off.
