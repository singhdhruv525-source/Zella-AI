# Self sign-up card hold (D-340; ARCHITECTURE §10.21.15; 21 Dec 2026): owner settings

Built, not applied: `sql/zella_signup_hold.sql` (rollback `sql/rollback/zella_signup_hold_rollback.sql`; order
`docs/admin/deploy-order.d/202612212100-zella_signup_hold.txt`, after `zella_signup_approval`). Applying it needs the
owner's approval (NN-4) and changes nothing anyone sees: `self_signup_live` and the new `signup_auto_approve_live` stay
off. Then the owner's settings at Stripe, each with its own approval, done before `self_signup_live` goes on:

1. **Webhook events:** add `payment_intent.amount_capturable_updated` and `payment_intent.canceled` to the live
   destination for billing-webhook (Stripe Dashboard, Developers, Webhooks), and to the test-mode destination.
2. **Stripe's receipt emails stay off:** Stripe Dashboard, Settings, Customer emails: "Successful payments" and
   "Refunds" off (PAYMENTS_ARCHITECTURE §16.6). Zella Voice sends its own A1 "Welcome, payment received" with our
   receipt document when the hold is captured, so Stripe's receipt would be a duplicate. Our PaymentIntent never sets
   `receipt_email`. Check in test mode that a captured hold sends no Stripe email.
3. **The hold email templates** (Y1 held, Y2 finish the checklist, Y3 released after 6 days, Y4 declined, Y5 pay again)
   are in the file as plain text, like J1 to J3; the owner approves their words (and the designed versions, if any)
   before the switch goes on. While `email_live` is off they are recorded, not sent.
4. **Prove it in a sandbox first** (PAYMENTS_ARCHITECTURE §16.8): a held session, the capture, the subscription with its
   anchor and no first invoice, a release, and Stripe's own expiry, on 2026-02-25.clover, before any live sign-up.
5. **Automatic approval** (`signup_auto_approve_live`): its own approval, after the hold works in the sandbox.
