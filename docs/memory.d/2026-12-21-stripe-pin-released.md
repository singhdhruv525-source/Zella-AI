# 21 Dec 2026: the Stripe API pin 2026-02-25.clover released on the billing functions (owner approved)

The owner deployed `billing-webhook` (v20), `billing-api` (v14) and `billing-worker` (v14) from the release branch
`claude/release-stripe-pin` (`446c85639`). That branch is `7e87a0635` (the commit `owner-provision-business` v34 came
from) plus only #924's `_shared/stripe.ts`. Main wasn't used because it also carries held work: #889's email words, and
the renewal and consent changes in billing-api. The branch stays as the record of what is live and is not merged.

**Checked read only after:**
- billing-api: all 11 files equal `446c85639`.
- billing-worker: all 6 files equal `446c85639`.
- billing-webhook: the tool returned it inline, so it was checked by content only: its files and the pin line
  `STRIPE_API_VERSION = "2026-02-25.clover"`.
- verify_jwt unchanged: true for billing-api, false for the other two.
- Before (rollback): billing-api and billing-worker v12, billing-webhook v18, all 12 Dec, pin 2025-09-30.clover.

**Tests (local):** `_shared/stripe_test.ts` 11 passed with the new pin; the billing tests 26 passed.

**Open item:** the live check in PAYMENTS_ARCHITECTURE §16.8(b) on the first real `invoice.paid` under the new pin. No
business pays yet.
