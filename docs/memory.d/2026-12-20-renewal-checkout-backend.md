# The renewal checkout, server side, part 1 (20 Dec 2026)

- **Owner decisions:** the checkout screen waits for the CRM rebuild ("we are not yet moved to building crm screens"); build
  the server side now. Custom shows no price anywhere ("only show for enterprise contact zella voice"), and a business
  already on Custom renews at its agreed amount (D-318). Monthly or yearly. Owner only.
- **Built:** `sql/zella_renewal_checkout.sql` (key 202612202340), its exact rollback and `tests/renewal_checkout/run.sh`
  (65 passed, 0 failed; 8 passed, 55 failed with `BEFORE=1`, after the CodeAnt fixes on #894). It creates `zella_owner_renewal_checkout(uuid)`, the entry
  point the renewal stop's `CHECKOUT_MISSING` gate needs; the renewal stop is now ordered after it but still held (`skip:`)
  until owners can pay.
- **Where a Custom business's agreed price lives:** `business_plans` (latest version for the business, tier `custom`):
  `price_cents` and `billing_interval`. Production had no rows on 20 Dec 2026.
- **Not done yet (part 2):** billing-api actions, a plan change or add-ons inside the checkout, the invoice.paid handler's
  check for a credit settled invoice, a Stripe test mode check, the renewal link's schedule, the CRM screen. The first
  mock-up of the screen is kept on branch `claude/renewal-checkout-kit` (`web/src/dev/KitRenewalCheckout.jsx`, not pushed) for the CRM rebuild.
- **Lesson:** a deploy-order key is a real date and time: 2026122025xx is refused (hour 25); 202612202340 was used.

## Part 2 and the Custom minimum (later the same day)

- **Owner:** "Remove the minimum": an admin can agree any Custom price (D-318). `sql/zella_custom_no_minimum.sql` removes the
  floor from `zella_plan_evaluate_internal` and `zella_plan_catalog_differences`; the admin's Custom hints and the docs no
  longer give a starting price.
- **Part 2 built:** `sql/zella_renewal_checkout_part2.sql` and billing-api's three renewal actions (tests:
  `tests/renewal_checkout_part2/run.sh`, `billing-api/renewal_test.ts`); the renewal link's job created off.
- **invoice.paid:** no change needed: production's handler posts cash only from `amount_paid`, 0 for an invoice paid from
  the customer's balance (read, not run end to end).
- **Not built:** a plan or interval change and add-ons inside the checkout. Doing it right needs the Stripe price changed at
  the renewal moment through the plan change path (`zella_plan_change_begin` and its subscription schedule, which allows
  only owner, phone or admin origins and Core, Nova or Apex targets) and each add-on's grant; a half change would bill the
  wrong price next period, so the refusals `PLAN_CHANGE_SEPARATE` and `ADDONS_NOT_YET` stay.

## Part 3: plan change and add-ons (D-326, later the same day)

- **Owner:** a different plan or interval starts at the renewal date (new plan's price for the next period, no proration,
  nothing charged twice); while stopped it starts at once, a downgrade included.
- **Built, in `sql/zella_renewal_checkout.sql` (changed in place: it is not applied):** a renewal-specific path, not the plan
  change path (that one prorates an upgrade at once and allows only Core, Nova or Apex from owner, phone or admin). The
  version is written at payment in effect from the period paid for; Stripe moves through `renewal_price`, then
  `renewal_schedule` and `renewal_phases` (renewing early) or `renewal_switch` (stopped). Add-ons are charged and granted for
  the period. The credit is the plan's part only. `zella_renewal_catalog` now reads the price list in force
  (`pricing_catalog_versions.is_current`), and the current plan is `zella_billing_plan_current`.
- **Stripe test mode checks before go-live:** listed in `docs/PAYMENTS_ARCHITECTURE.md` (the renewal checkout, part 3).
