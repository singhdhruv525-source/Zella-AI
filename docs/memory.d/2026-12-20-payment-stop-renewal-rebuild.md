# 20 Dec 2026: #691 rebuilt as the renewal stop, held until the renewal checkout, and the packs file on its own

- **Decision (owner, 20 Dec 2026, restating D-218):** from 7 days before renewal a customer can pay early, for the same
  plan or an upgrade. With automatic payment off and no payment by the renewal date, service goes off. So the stop is
  enforced, and the renewal checkout (D-217, D-218) is the only way back; there is no separate plan bill.
- **Built:** `sql/zella_payment_stop_renewal.sql` (R12f) on `claude/payment-stop-renewal-v2`, on our #683 rebuild. Words
  never say "bill" or a failed payment ("Your plan renewal wasn't paid. Your AI receptionist stopped answering on
  <date>. Renew your plan to turn it back on."); the owner's Renew plan and notification open `settings/billing/renew`.
- **No stop without a way back:** the file refuses `CHECKOUT_MISSING` until `public.zella_owner_renewal_checkout(uuid)`
  exists, and its deploy-order entry is held with `skip:`. `scripts/deploy_order.mjs` refuses an `after:` naming a file
  that is neither pending nor applied, so a placeholder `after:` is not possible; the checkout's pull request replaces
  the `skip:` line with `after: <its file>` (and may rename the entry point here, since this file is not applied).
- **The checkout's contract** (what this stop relies on): from 7 days before renewal, the same plan or an upgrade (Custom
  included) and add-ons for the next period, with the emailed link; completing it (Stripe confirms the payment) moves
  `subscriptions.current_period_end` to the end of the period it paid for in the same transaction that records the
  payment, so a renewal paid in time never stops and one paid late ends the stop at once.
- **Packs on its own:** `sql/zella_payment_stop_packs.sql` (D-210) needs nothing pending and can be applied now. Alone it
  changes only the answer for a past_due or paused business (`PAYMENT_REQUIRED` instead of `NO_ACTIVE_PLAN`); with the
  renewal stop it is what keeps an unrenewed business, whose subscription stays active, from buying packs.
- **Production (read only, 20 Dec 2026):** Stripe's `customer.subscription.updated` handler is `f3cc69be...` and records
  `collection_method` in the subscription's metadata (there is no column); the file accepts it. Production has no
  subscriptions yet.
