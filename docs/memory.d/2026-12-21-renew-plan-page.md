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
- **Merged with backend part 4** (`claude/renewal-checkout-backend-4`), the same day:
  - The cards list each plan's limits from the server.
  - The summary takes when each choice starts, the unused days' credit and the next due date from the server's
    `choices`. An upgrade starts today, less "Unused days of <plan>".
  - The add-ons a business has start switched on. One that runs on past the new period is shown on, and is neither
    charged nor sent again: the server refuses it with ADDON_ACTIVE.
  - Changing automatic payment goes through `autopayChangeWithConsent` with the exact words of `autopayConsentText(on)`
    (D-329).
  - An earlier checkout still closing ("replacing", CHECKOUT_REPLACING) is asked again three times, then said in words
    with Try again.
- **Open question for the server:** how an add-on that runs on is charged for the new period while automatic payment
  is off. This page doesn't charge it again; the server decides.
- **Preview:** `/dev/mockups/renew-built?s=renew|custom|paused|bill|autopay|notyet|error|owned|replacing|stuck&role=...&outcome=paid|failed` and `/dev/mockups/paynow-built`,
  answered by a stand-in (`web/src/dev/renewFake.js`). It is dev only and never in a production build.
