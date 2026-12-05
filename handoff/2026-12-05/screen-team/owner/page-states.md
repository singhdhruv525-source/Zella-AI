# Owner review: claude/fe-pay-page-states (payment page states, 44 px targets), head `c0b8a05c`, no PR yet

Reviewer: owner-reviewer. Looked at: `payments/shots/fe2-panel-targets-{zella,glass}-{360,1280}`,
`fe2-panel-rows-*`, `fe2-processing-{360,1280}`, `fe2-stripe-load-{360,1280}`, `fe-pay-expired-{360,1280}`; diff stat
(`glassCheckout.css`, `payments.css`, `onboarding/fakeApi.js`, `tests/browser/crm-payments.cjs`,
`web/tests/addonsConsent.test.mjs`).

## Docs read for this review

- Rulebook: UX-1, UX-2, UX-4, UX-19, UX-21, NN-9, BIZ-7, BIL-1, BIL-3.
- `docs/PRODUCT.md` §13 rows "Paying inside the CRM on its own page", "Card problems in every pay flow", "Add-on
  packs" (catalog v11 prices: minutes $30/100, $70/250, $130/500, $250/1,000; texts $18/500).
- Payments architecture v2 (`scratchpad/payments/arch-v2.md`) A9 (Pay now confirms the bill's own PaymentIntent,
  never a second charge).
- `docs/DECISIONS.md`: D-136, D-141, D-148 (CRM: functional and truthfulness fixes only).

Scope check: this is a fix pass (tap sizes, card position while confirming, a test scenario). No new screen, no new
words. That fits D-148.

## MUST (blocks merge)

- None from the owner's side. The 44 px fixes close a known UX-19 fail (noted in #702), and moving the card out from
  under the tab bar at 360 fixes a real "can't see what's happening while my money moves" problem.

## SHOULD

1. **The stand-in prices aren't the owner's price list.** The Add ons shots show 100 AI minutes $29 and 250 AI
   minutes $89. PRODUCT §13 (catalog v11) says $30 and $70. These screenshots go to the owner and reviewers. Prices
   that look real but are wrong get copied (BIZ-7, BIL-1). Make the stand-in read the catalog, or use prices that are
   obviously fake. No change to the product code.
2. **"Confirming your payment" is said twice** at 360: in the status box and again under the card. One is enough.
   Keep the status box, which says "This usually takes a few seconds."
3. **Confirm the slow path exists and has words.** If confirming goes past the usual few seconds (for example the
   webhook is late), the page must say so: "This is taking longer than usual. You won't be charged twice. You can
   leave this page; Invoices shows it once it's confirmed." (UX-1, BIL-3). If it already exists, add its screenshot
   to the PR. If it doesn't, list it as a gap for the UX writer; don't build new words in this PR.

## Remove

- Nothing.

## Fine

- Expired card form: "This card form expired. You weren't charged. Start again to get a new one." It is honest and
  says what to do.
- "We never see your full card number." and "Secured by Stripe": true (NN-9).
- Inline links in the consent sentence exempt from 44 px (WCAG 2.5.8): agreed.
- Pay now is the only filled button in the invoice list. View and Buy are outlined.

## LATER

- None.
