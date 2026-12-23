# 21 Dec 2026: renewal checkout upgrades, safe replacement, automatic payment consent

- D-327: the renewal stop reads a paid renewal checkout covering now as paid (`zella_payment_stop` now `36a01986…`: in every branch, a late past_due included, CodeAnt on #904).
- D-330: an upgrade renewing early starts at the payment with a new period; the unused whole days (a part day counts)
  are credited at the old plan's price; Stripe is told the same moment (`proration_date`), so its one invoice equals
  our charge less the credit and the customer credit settles it. To check in Stripe's test mode (PAYMENTS_ARCHITECTURE
  §6.3 items 8 to 11), including the allowances on that invoice.
- A waiting checkout is replaced only safely: never sent, expired at once; sent, cancelled with Stripe first; a refused
  cancel (already paid) waits again and the payment applies. Lesson: never expire a checkout whose PaymentIntent Stripe
  may still complete; only Stripe's confirmed cancel ends it.
- D-329: automatic payment is on by default; off or on only through the consent pop up (words in `paymentConsent.js`
  and the database, recorded in the audit log). The old no-words switch is revoked from signed in people. The words are a
  draft for the owner. The Pay now page's Auto pay change sends its own pop up's hash; its screen should show those words.
- CodeAnt on #897: `>` kept for the add-on re-buy check (the period now ending always stops exactly when the next starts;
  `>=` would refuse every add-on renewal); the real fault was at payment, where the one current row per add-on now runs on.
- PL/pgSQL lesson: a `case ... then ... end` inside an `if` condition must be in parentheses, or the `then` ends the
  condition (a "syntax error at end of input" at the function's end).
