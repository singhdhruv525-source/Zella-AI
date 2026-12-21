# Renew plan page built (21 Dec 2026)

- **Owner approval:** the owner approved the Renew plan screen mock-up on 21 Dec 2026, after one change the same day.
  The add-ons are no longer large cards. They are a compact list: one row each, with an icon, the name, one line, the
  price on the right and a switch. The add-ons the chosen plan already includes sit on one line under the list
  ("Included in Nova: ...").
- **Built:** `web/src/billing/RenewPlanPage.jsx`, with its rules in `renewalModel.js` and tests in
  `web/tests/renewPlanPage.test.mjs`. It opens at `/app/settings/billing/renew`, where the renewal stop's Renew plan
  button leads.
  - Every price is the server's (billing-api `renewal_checkout`).
  - Pay sends codes only (`renewal_checkout_start`) and opens the usual glass checkout.
  - The status comes from `renewal_checkout_status`.
- **Waiting on the server:**
  1. The instant upgrade with a new due date and the credit for unused days (backend part 4). Until then, the page
     shows the start date the server gives.
  2. Plan limits in the checkout answer.
  3. The add-ons a business already has (today the server refuses them with ADDON_ACTIVE).
  4. The consent-recording endpoint for automatic payment (D-329). Until it exists, the pop-up says changing it here
     isn't available yet, and nothing changes.
- **Preview:** `/dev/mockups/renew-built?s=renew|custom|paused|bill|autopay|notyet|error&role=...&outcome=paid|failed`,
  answered by a stand-in (`web/src/dev/renewFake.js`). It is dev only and never in a production build.
