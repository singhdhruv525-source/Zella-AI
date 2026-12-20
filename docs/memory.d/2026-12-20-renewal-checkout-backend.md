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
