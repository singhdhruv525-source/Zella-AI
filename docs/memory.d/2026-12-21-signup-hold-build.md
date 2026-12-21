# 21 Dec 2026: the sign-up card hold is built (D-340), not applied

- **What:** the owner approved building the redesign ("Build the redesign"). Branch `claude/self-signup-hold` (from the
  design branch `claude/self-signup-redesign`, with main and #928 merged in). One new pending file,
  `sql/zella_signup_hold.sql` (rollback exact), after `zella_signup_approval`; the billing worker and billing-api; the
  sign-up screens and the admin New signups pages.
- **How it works:** payment is a Checkout Session in payment mode with a manual capture (a hold); the hold is recorded
  only from Stripe's `payment_intent.amount_capturable_updated` for our own PaymentIntent; the checklist needs the seven
  Teach Ava cards and a valid hold; Submit tries automatic approval (`signup_auto_approve_live`, off); approval queues the
  capture, `payment_intent.succeeded` grants the first period and queues the subscription (first renewal one period
  later, no proration); decline or the 6 day timeout releases the hold. The sweep runs every 15 minutes.
- **Proven where:** the isolated copy only: `tests/signup_hold/run.sh` 93 passed, the release rehearsal passed; Deno
  tests 85 passed; web tests 2651 passed. Nothing has run against Stripe, Vapi, Telnyx or Resend.
- **Lessons:** the email code must be one letter and one or two digits (`platform_emails.code`), and the billing
  catalogue already uses G4 to G8 and U1 to U4 are business emails, so the hold emails are Y1 to Y5 (Y is used by no
  email catalogue or doc). The sign-up approval emails moved from G1 to G3 to J1 to J3 in the #928 review; a test in
  each suite checks that the sign-up codes reuse no business or billing email code.
- **Still the owner's:** apply the file (NN-4); add `payment_intent.amount_capturable_updated` and
  `payment_intent.canceled` to the live and test webhook destinations; keep Stripe's customer receipt emails off;
  approve the Y1 to Y5 words; prove the hold in a Stripe sandbox (PAYMENTS_ARCHITECTURE §16.8); then, each with its own
  approval, `self_signup_live` and `signup_auto_approve_live`.
