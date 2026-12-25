# 25 Dec 2026: the Billing page is built (D-379), not applied or deployed

- The owner refused the first drawing ("too plain. There is a billing in shadcn ui kit") and approved the second, drawn from the UI Kit's Finance Dashboard and Settings, Billing page.
- Built on `claude/crm-billing`: `web/src/billing/crm/` (the page), `sql/zella_billing_page.sql` (three reads, functions only), the card's end date in `billing-api` `card_summary`.
  Money in the menu is Billing; `/app/billing` is the owner's, `/app/money` keeps its address as Customer payments.
- Apply the database file before the web app that shows the page: without it Minutes used, Charges this period and the Customer payments figures say they didn't load (the rest works).
- A payment made with a gift card isn't counted in Payments received or Paid by: the money came in when the gift card was sold, so counting its use would show it twice.
- **Found:** `payments_live` is on in production (read only, 25 Dec 2026), so Pay now and Buy more would charge real cards once the app is hosted. The owner knows; it is theirs to decide before hosting.
- **Not built, said to the owner:** usage within seconds (REQ-BIL-05), Download all, Export, choosing several rows, search by a customer's name (waits for D-381), canceling without
  the team (stays a request).
- **Lesson:** for a page the UI Kit has in more than one place, look at all of them before drawing (Settings, Billing was the plain one; the Finance Dashboard had the look the owner wanted).
- **Checked (25 Dec 2026, local, isolated copy of production on PostgreSQL 17.6):** the release rehearsal passed with this file in the order (apply, second run, exact rollback, second apply); 6 files skipped with their stated reasons. Not run: staging, real Stripe, the deployed payment function.
