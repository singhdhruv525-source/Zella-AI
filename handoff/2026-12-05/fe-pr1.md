## What changed

With Auto pay off, the CRM's Payments panel told owners things that are no longer true (architecture v2, G-05, frontend part):

| Where | Before | After |
|---|---|---|
| Auto pay off dialog | "An unpaid bill pauses your AI receptionist 5 days after it's due." | "Your bill is ready 7 days before your renewal date. Service stops on your renewal date until the bill is paid." (D-137, D-138) |
| How you pay, Auto pay off | "Your next invoice is due <renewal + 3 days>." | Before the renewal date: "Your plan renews on <date>. Pay your bill by then to keep your service on." Once the renewal date has passed (even while the subscription still reads active, #691's renewal_unpaid): "Your bill wasn't paid by your renewal date, so service is stopped. Pay it now to switch it back on." and no Next payment line. Past due before renewal: no deadline; the existing alert says what to do. |
| Next payment line, Auto pay off | "...so you'll pay it here by <renewal + 3 days>." | "...Auto pay is off. Pay it by <renewal date> to keep your service on." |

The page no longer adds Stripe's `days_until_due` to the renewal date (a rule in the UI, `ARC-2`). The deadline is said once: in the lead, or in the Next payment line when that shows.

Files: `web/src/billing/payState.js` (`autopayOffRule`, `autopayOffLead`, `nextPaymentLine`), `web/src/billing/PaymentsPanel.jsx`, tests.

## Depends on (release order)

The words describe the owner's decisions. They become true for live businesses only with the backend's G-01 (stop on the renewal date) and G-03 (the 7-day bill). Payments are off (`payments_live` false), so nothing live changes now. Ship this with or after those.

## Tests

- New unit tests (written first, seen failing): `web/tests/crmPayments.test.mjs`, 3 tests.
- Changed expectation: `web/tests/addonsConsent.test.mjs` expected the old renewal + 3 days deadline; it now expects D-137's renewal date (same strictness).
- Lead review fix (08caad33): unit test for active + renewal date passed, the renewal moment, past due before renewal, an unreadable date.
- `node --test web/tests/*.test.mjs web/src/*.test.mjs`: 1222 passed, 0 failed.
- `npm run lint`: pass. `npm run build`: pass.
- Browser `tests/browser/crm-payments.cjs` against the stand-in (no Stripe, no money), 4 looks x 1440/390/320: at 140c588e 1968 passed, 0 failed; at 08caad33 1967 passed, 0 failed, but the run hit my 25 minute limit before its last check and summary (not a complete run). The Auto pay checks now read the new dialog words, "no 5 days", and the past-due lead.

## Screenshots

Real CRM page (`/app/settings/billing/invoices`) with the app's CSS and tokens, stand-in billing API, deviceScaleFactor 2, Zella Voice look (scratchpad `payments/shots/`):
`fe-g05-autopay-off-dialog-{1280,360}.png`, `fe-g05-stopped-autopay-off-{1280,360}.png` (renewal date passed), `fe-g05-ahead-autopay-off-{1280,360}.png` (clock set to 25 Nov 2026), `fe-g05-pastdue-ahead-autopay-off-{1280,360}.png`, `fe-g05-autopay-on-{1280,360}.png`.

Known limit: the page decides "stopped" from the renewal date, as the stop check does (G-01). In the about one hour between a paid early bill and Stripe's $0 renewal invoice it would say "stopped" while service runs. billing-api's overview doesn't carry `zella_payment_stop_state`'s reason yet (backend: not decided); when it does, the page should read it instead.

**G-27 (go-live blocker, lead's decision 5 Dec 2026):** the screen must read the server's answer, not infer "stopped" from a date (`NN-6`). Once #691 is on `main`, switch the Payments panel's stopped and past due words to `zella_payment_stop_state` (stopped, reason, since), called directly; when the RPC is missing, show nothing rather than guess. Until then this PR keeps the date rule, since #691 and #703 aren't merged and this branch is based on `main`.

## Design checklist

| Rule | Result |
|---|---|
| Tokens only (UX-13) | pass: no CSS changed |
| Existing components (UX-15) | pass: same Modal, buttons, switch |
| Truthful states (UX-1, NN-11) | pass: no promise of an email; no past deadline; words wait on G-01, G-03 (above) |
| No sideways scroll at 360 and 1280 (UX-21) | pass (measured) |
| Contrast (UX-19) | pass at 1x in the browser run (the pixel check assumes 1x) |
| 44 px targets (UX-19) | **fail, existing, not changed here**: the Auto pay switch (44x26), Update card (36 high), Pay now, View, Buy (32 high). Fixed in the payment-page polish PR. |
| Words (BRD-2, BRD-3), "Zella Voice" in full | pass; no dashes (check-dashes 0) |

## Rollback

Revert this commit. No data, no migration.

Rules: UX-1, NN-11, ARC-2, BRD-2. Gaps: G-05 (frontend part of the dialog and Payments panel). Not in this PR: G-21 reason field, G-22, G-03/G-23 screens.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
