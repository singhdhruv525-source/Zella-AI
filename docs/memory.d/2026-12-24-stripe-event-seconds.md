# 24 Dec 2026: Stripe's whole seconds against our exact clock

- Stripe's event times are whole seconds. Two suites failed now and then because an event recorded in the same second looked older than a time our
  database had just written. Proved by making every event one second older: the same checks fail each time.
- **Open (small, billing; payments are not live):** the first payment writes our own `now()` in `subscriptions.billing_event_at`
  (`sql/zella_stripe_checkout.sql`), and later subscription events older than it are skipped. An event Stripe made between the payment and the moment
  we handled it is then skipped though it is newer. It needs its own file: keep the event's time there, not ours.
- An upgrade's higher limits start on a whole second, at most one second after the payment.
