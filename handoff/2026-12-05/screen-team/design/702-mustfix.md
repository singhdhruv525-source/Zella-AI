# Design review: PR #702 Auto pay off words (G-05), head 08caad33

Screen: CRM > Settings > Billing and subscription > Invoices and payments (`PaymentsPanel.jsx`, `payState.js`).
CRM screen: function and truthfulness only (conduct 16); visual issues go to `crm-redesign-notes.md`.
Owner-reviewer file `screen-team/owner/702.md`: not written yet when this review was made.
Verdict: **must fix (4)**.

## How it was checked
- Built PR head 08caad33 (`VITE_ONBOARDING_FAKE=1`, stand-in billing API, no Stripe, no money), served on localhost:5161.
  Real CRM page `/app/settings/billing/invoices` with the app's global CSS and tokens (main.jsx order), Zella Voice look,
  deviceScaleFactor 2, 1280x800 and 360x780. Light only (the CRM has no dark theme).
- States driven: Auto pay off ahead of renewal (browser clock 25 Nov 2026), Auto pay off after renewal (clock 2 Dec 2026,
  the "stopped" lead), past due with Auto pay on, turning it off, the off and on confirm dialogs (opened with Space from
  the keyboard; Escape returns focus to the switch).
- Shots: `scratchpad/screen-team/design/shots/702/crm-zella-sr-{ahead-off,stopped-off,confirm-off,confirm-on}-{1280,360}.png`
  and the card crops `crm-zella-sr-{ahead-off,stopped-off,pastdue-off,pastdue-on}-card-{1280,360}.png`.
- The engineer's shots `scratchpad/payments/shots/fe-g05-*.png` match what I saw at 08caad33. The PR body still names
  older shot names (`fe-g05-autopay-off-*.png`) that don't exist; update the body.
- Fresh-context code pass (superpowers requesting-code-review template; no subagent tool in this seat, so done here
  against the diff only, without session history).
- UXKIN (phone): looked at DailyArt and Vocabulary "Canceling subscription" and Airbnb / REKKI "Add a payment card"
  journeys. Same job on a phone: one status line at the top of the billing screen, in a tinted alert with an icon and
  one action, never as plain body text.

## Must fix
1. **"Service is stopped" is decided by the browser clock** (`payState.js autopayOffLead`, `end <= now`).
   Why: NN-6, ARC-2, UX-1, NN-11. The page says service is stopped because the device clock passed `current_period_end`,
   not because the database stopped it. It lies when: the device clock is wrong; the bill was paid at the renewal time
   and Stripe's event hasn't moved the period yet; or G-01 (stop on the renewal date) isn't live, which is today.
   The server already answers this question: `zella_payment_stop_state` (`loadPaymentStop` / `usePaymentStop`,
   PR #683, reason `renewal_unpaid`).
   Fix: say "stopped" only when the server's payment stop is in force (`paused` with its reason). Until #683 is merged
   into this branch, a passed renewal date with an open bill gets a neutral line with no claim about service
   (wording from the UX writer), and the PR lists #683 as a dependency.
2. **The stopped state looks like ordinary text** (`PaymentsPanel.jsx`, `.zpay-lead`).
   Why: UX-8, UX-14, DESIGN_SYSTEM "status always carries a word". "Service is stopped" is the most urgent fact on the
   page, but it has the same weight as "Your plan renews on ...". The past due case right under it already uses the
   alert pattern.
   Fix: keep the lead factual ("Your renewal date was <date>."). Put the stop in the existing `.zpay-alert` (Icon
   `warning`, role=status) in the same place as the past due alert, using the danger tone tokens
   (`--zella-danger-bg` / `-border`, text `--zella-text`). One alert only: when stopped, it replaces the past due
   alert. Point it at the Pay now in the Invoices list ("Pay it below").
3. **"Pay it now" can point at nothing.** The stopped text shows whenever the date has passed, even when `openInvoices`
   is empty (the bill isn't listed yet or the invoices read failed). Why: UX-1, UX-10 (what to do next must be possible).
   Fix: say "Pay it below" only when a payable invoice is listed; otherwise a line that says the bill will appear here,
   with the existing Try again when the invoices read failed.
4. **Release order isn't recorded in the repo.** The dialog says "Service stops on your renewal date" and "ready 7 days
   before"; both become true only with G-01 and G-03. The PR body says so, but no doc does, and nothing stops this
   merging first. Why: NN-11, conduct 11. Fix: add the dependency to `docs/admin/DEPLOY_ORDER.md` (and the G-05 row),
   and mark the PR "merge after G-01 and G-03".

## Should fix
1. **The date is said three times** at 1280 ahead of renewal with no open bill: lead "renews on Nov 30, 2026", then
   "Next payment: $249 on Nov 30, 2026 ... Pay it by Nov 30, 2026". UX writer: one date per line, for example
   "... Auto pay is off, so pay it by then to keep your service on." (copy to the UX writer, not decided here).
2. **"7 days" is hard-coded in the UI** (`autopayOffRule`). ARC-6, ARC-7: if the owner changes the bill lead time the
   dialog drifts. Read the number from the autopay answer the server already sends (it sends `days_until_due` today; it
   needs a `bill_ready_days` field), and fall back to a sentence without a number.
3. **"Service" is vague.** An owner reads "service" and doesn't know what stops: calls, texts, the CRM? Name what stops,
   per D-138 (copy to the UX writer).
4. The off-confirm dialog has no focus on a control at open (focus is on the dialog section). Acceptable for UX-17, but
   start on Cancel for a money action, like the other confirm dialogs.

## Nice to have
1. The stopped alert could offer "Turn Auto pay on" as a second action once the bill is paid (owner-reviewer to decide).

## Existing, not changed here (logged to crm-redesign-notes.md, fixed in the payment polish PR per the engineer)
- 44px targets fail: Auto pay switch 44x26, Update card 133x36, Pay now 79x32, View 57x32, Buy 50x32 (measured at 360 and 1280).
- Confirm dialog body text sits right under the header divider at 1280 (no top padding).
- "Couldn't check whether any callers are waiting" banner text 3.68:1 (stub answer made it show; amber on amber).

## Checklist (DESIGN_SYSTEM, conduct 14, UX-1 to UX-24, BRD-1 to BRD-5)
| Rule | Result |
|---|---|
| UX-1 truthful states | FAIL (must 1, 3) |
| UX-2 success only after server confirms | pass (switch waits for the server; "Turning Auto pay off..." while saving) |
| UX-3 hidden is also refused | n/a (no new action) |
| UX-4 no double actions | pass (switch disabled while saving) |
| UX-5 no lost work | n/a |
| UX-6 destructive confirm | pass (confirm dialog says the consequence) |
| UX-7 one primary action | pass |
| UX-8 urgent first | FAIL (must 2) |
| UX-9 business's own words | pass |
| UX-10 errors say what to do | FAIL (must 3) |
| UX-11 empty states teach | n/a |
| UX-12 safe defaults | pass |
| UX-13 tokens only | pass (no CSS changed) |
| UX-14 status has a word | FAIL for the stopped state (must 2) |
| UX-15 one dialog, one button hierarchy | pass (same Modal) |
| UX-16 theme tokens resolve | pass |
| UX-17 keyboard and focus | pass (Space opens, Escape returns focus to the switch); should 4 |
| UX-18 accessible names | pass (switch labelled by "Auto pay") |
| UX-19 contrast / 44px | contrast pass on changed text; 44px FAIL, existing (above) |
| UX-20 automated a11y | axe: no serious finding on the card in any state |
| UX-21 360 and 1280, no sideways scroll | pass (measured) |
| UX-22 performance | n/a (words only) |
| UX-23 long lists | n/a |
| UX-24 phone layout | pass (same layout; UXKIN refs above) |
| BRD-1 "Zella Voice" in full | pass (no brand text changed) |
| BRD-2 plain, calm | pass; should 3 |
| BRD-3 American English | pass |
| BRD-4 one label per state | should 1 (date repeated) |
| BRD-5 no promises we can't keep | FAIL until G-01/G-03 ship (must 4) |
