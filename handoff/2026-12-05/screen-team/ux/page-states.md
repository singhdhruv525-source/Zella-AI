# claude/fe-pay-page-states (head c0b8a05c): words review

Screens: CRM "Pay for your plan" (GlassCheckout), onboarding step 6 pay page; shots scratchpad/payments/shots/fe2-*
and fe-pay-expired-*. The branch adds no new words. Owner-reviewer 0 MUST, designer PASS. Glossary: ux/glossary.md.

## Answers to the three questions

| # | Question | Answer | Why |
|---|---|---|---|
| (a) | "Confirming your payment" shows twice at 360 (status box and spinner caption) | Keep the box as the one place for the state. Spinner caption becomes "Keep this page open." (pending: same). The spinner keeps role/aria from the box, so a screen reader hears the state once. | BRD-2; one label per state shown once (BRD-4). |
| (b) | "This card form expired" vs server "This payment form expired" | "This payment form expired" everywhere (checkoutMachine.js expired.label). Body stays "You weren't charged. Start again to get a new one." Button "Start again". | BRD-4: the server's words (billing-api CHECKOUT_EXPIRED) and the page must match; "payment form" is the owner's word for the thing. |
| (c) | An honest slow-confirmation line | Use the existing pending state, reworded: label "Still confirming"; body "This is taking longer than usual. Your bank may still be approving it. Don't pay again: this page updates on its own." Do NOT add "you won't be charged twice". | BRD-5, NN-11: that is a promise the page can't check (a second payment through another tab or card would charge). "Don't pay again" is the true, useful instruction. Not a gap. |

## Must fix

None in this branch's own changes.

## Should fix

| # | Where | Current | Proposed | Why |
|---|---|---|---|---|
| S1 | pending body | "Your bank may still be approving it. Please don't pay again; we'll update this page." | As (c). | Says it's slow, no semicolon, no "please" filler. |
| S2 | confirming body | "This usually takes a few seconds." | Keep. | |
| S3 | Card picture note | "We never see your full card number." | Keep. | True (NN-9, Stripe Elements). |
| S4 | Stand-in banner in the CRM shot | "Couldn't check whether any callers are waiting for a person." | Not this PR (stand-in data). | |

## Unknown payment state (follow up, f3369e2e): final words (option A)
- Label: "Checking your payment…" (unchanged)
- Body: "We couldn't confirm your payment yet. Don't pay again: this page updates on its own."
- Caption under the ring: "Keep this page open." (same as Confirming; no repeat of the label)
Why: one wording for "don't pay again" across pending and unknown (BRD-4), no "Please" filler, and it never says
charged, not charged or failed (UX-1, NN-11).

## Pack purchase, network error (PaymentsPanel.jsx, d22ed1c9): final words
- Label: "We couldn't confirm your purchase yet"
- Body: "Don't pay again. Check again in a moment to see whether it went through."
- Action: "Check again" (re-reads the purchase's state; never sends the purchase again).
- "Try again" must not sit next to "Don't pay again" (UX-1, BIL-3): if the button re-sends the purchase, remove it
  from this state; if it only re-reads, name it "Check again".
- UPDATE (the button re-sends the same purchase with the same idempotency key): keep the button.
  - Label: "We couldn't confirm your purchase yet"
  - Body: "Don't start a new purchase. Check again to see whether it went through. If it didn't, this finishes the same purchase."
  - Action: "Check again"
  No "won't charge you twice" promise on screen (BRD-5); the idempotency key keeps that true underneath (BIL-3).
- CORRECTION (DESIGN_SYSTEM: "Try again for a failed load or step"): the pack button is "Try again" (busy "Trying
  again…"), and the body reads "Don't start a new purchase. Try again to see whether it went through. If it didn't,
  this finishes the same purchase."
