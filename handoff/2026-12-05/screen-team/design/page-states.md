# Design review: branch claude/fe-pay-page-states (no PR yet), head c0b8a05c

Screens (CRM, function and truth only, plus main's 44px decision): Settings > Billing and subscription > Invoices and
payments (Payments panel targets), the pay page / glass checkout (confirming card position, Pay, Start again, Try
again, Stripe fallback link, Auto pay switch), the expired checkout state. Read: `screen-team/owner/page-states.md`
(no MUST). Verdict: **pass (0 must)**, 3 should.

## How it was checked
- Diff at c0b8a05c (fresh-context pass): `billing/payments.css`, `billing/glassCheckout.css`, `onboarding/fakeApi.js`,
  tests. All new values are tokens (`--zella-tap-min`, `--zella-space-*`).
- The switch's tap layer: `.ba-switch` is `position: relative` and uses a `span` for the knob, so the new `::after`
  layer doesn't replace anything; the track stays 44x26 and the tap area is 44x44.
- Scope: every rule is under `.zpay` or `.zgc`, so shared `.ba-btn` sizes elsewhere don't change (as stated).
- Shots (real CRM page with app CSS, stand-in API, 2x): `scratchpad/payments/shots/fe2-panel-targets-zella-360.png`
  (Update card, Pay now, View all 44 tall), `fe2-processing-360.png` (the card now sits right under the status, not
  under the tab bar), `fe-pay-expired-360.png`. Also listed: `fe2-panel-*-{glass,zella}-{360,1280}`,
  `fe2-stripe-load-*`, `fe2-702-*`.
- Truth of the expired state: "You weren't charged" comes from billing-api's CHECKOUT_EXPIRED answer (Stripe expired
  the session), not a client timer. OK.

## Should fix
1. **"Confirming your payment" is said twice** on the confirming state at 360 (the status box and again under the
   spinner, `fe2-processing-360.png`). Keep the status box; under the spinner show nothing, or only the time hint.
2. **Expired heading words differ**: the screen says "This card form expired", the stand-in's server text says "This
   payment form expired". One wording, from the UX writer (BRD-4).
3. The spinner on the confirming card: confirm it stops under `prefers-reduced-motion` (UX-19 motion); not visible in a
   still shot, so not checked.

## Checklist (CRM scope)
UX-1 pass; UX-2 pass; UX-4 pass; UX-13 pass (tokens only); UX-17 pass (focus ring unchanged, tap layer doesn't take
focus); UX-19 44px PASS (was the fail in #702's list); motion: should 3; UX-21 pass (no sideways scroll in shots);
UX-24 pass (card no longer under the tab bar); BRD-4 should 2.
