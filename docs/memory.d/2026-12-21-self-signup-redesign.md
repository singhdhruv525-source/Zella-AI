# 21 Dec 2026: self sign-up redesign designed (D-340), not built

- The owner approved three changes: a quick Teach Ava before payment (the seven cards move to the checklist), a card
  hold captured only at approval instead of charge and refund (released on decline, or after 6 days without a
  decision, with the owner told and able to pay again), and automatic approval of clean sign-ups. Design in
  ARCHITECTURE §10.21.15; PAYMENTS_ARCHITECTURE §16.5 and §16.8; PRODUCT §8.10; decision D-340.
- Stripe pattern, from Stripe's documentation read through the Stripe connector (read only): a Checkout Session in
  payment mode with `payment_intent_data.capture_method: manual` and `setup_future_usage: off_session`; at approval the
  capture, then a subscription with the saved card, `billing_cycle_anchor` one interval after the capture and
  `proration_behavior: none` (no invoice until the first renewal). The first period is paid by the captured
  PaymentIntent and recorded by a new binding, `zella_stripe_grant_signup_capture`.
- Lesson: Stripe doesn't support separate authorization and capture on subscriptions or invoices, so a held first
  payment must be a one-time PaymentIntent. An online card hold usually lasts 7 days; the charge's `capture_before` is
  the real deadline. Extended holds (30 days) need IC+ pricing and are meant for amounts not known in advance.
- Owner task before it ships: add `payment_intent.amount_capturable_updated` and `payment_intent.canceled` to the live
  webhook destination (it has 25 events and neither of these).
- Owner's answers the same day: a free email domain doesn't block automatic approval (a low note for the admin); the
  first period's receipt is Zella Voice's own A1 email with our receipt document, Stripe's receipt emails stay off.
  Five hold emails have no template yet (held, finish the checklist, released after 6 days, declined, pay again).
- Nothing was built, applied, deployed or changed at Stripe; every Stripe behaviour is from the documentation and is
  listed for test mode in PAYMENTS_ARCHITECTURE §16.8.
