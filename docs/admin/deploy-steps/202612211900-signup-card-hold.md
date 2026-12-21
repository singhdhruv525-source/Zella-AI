# Self sign-up card hold (D-340; ARCHITECTURE §10.21.15; 21 Dec 2026): owner settings

Designed, not built: there is no migration for this yet. These are the owner's settings at Stripe, each with its own
approval (NN-4), done before the card hold ships and before `self_signup_live` goes on.

1. **Webhook events:** add `payment_intent.amount_capturable_updated` and `payment_intent.canceled` to the live
   destination for billing-webhook (Stripe Dashboard, Developers, Webhooks), and to the test-mode destination.
2. **Stripe's receipt emails stay off:** Stripe Dashboard, Settings, Customer emails: "Successful payments" and
   "Refunds" off (PAYMENTS_ARCHITECTURE §16.6). Zella Voice sends its own A1 "Welcome, payment received" with our
   receipt document when the hold is captured, so Stripe's receipt would be a duplicate. Our PaymentIntent never sets
   `receipt_email`. Check in test mode that a captured hold sends no Stripe email.
3. **The hold email templates** (held, finish the checklist, released after 6 days, declined, pay again) are added and
   approved before the switch goes on; while `email_live` is off they are recorded, not sent.
