# Stripe sandbox findings fixed (21 Dec 2026)

- **Renewal schedule (checks 3, 4):** the new phase is `duration: {interval, interval_count: 1}` with
  `billing_cycle_anchor: phase_start`. Stripe refuses `phases[iterations]` on the pinned version, and without the anchor
  a monthly to yearly change stretched the old period and billed nothing. Re-proved in the sandbox: one invoice at the
  renewal moment, settled from the credit.
- **D-350, an upgrade renewing early (check 8):** the owner chose "Stripe's exact total". billing-api's `renewal_quote`
  asks Stripe's invoice preview, the database records it (`renewal_upgrade_quotes`), the screen shows it, and the start
  charges it (a quote at most 10 minutes old, else `QUOTE_REQUIRED`). The switch sends no `proration_date` (Stripe
  refuses it with `billing_cycle_anchor: now`). Up to $1 or 1% of drift is absorbed; more is an urgent alert. Re-proved:
  the preview and the switch match to the cent on the same moment, and an hour apart they differed by 6 cents, absorbed.
- **Automatic payment off (check 11):** Stripe refuses `send_invoice` for a customer with no email. billing-api sets the
  billing email (the active owner's sign in email) on the customer first.
- **Lesson:** a renewal's plan change invoice is `billing_reason: subscription_update`, which our `invoice.paid` sends
  to the plan change grant. That path raises BINDING for a renewal; the renewal stack has no `invoice.paid` handler for a
  credit settled renewal invoice yet. Fixed the same day by `sql/zella_renewal_change_invoice.sql` (built, not applied):
  the router tries the renewal path first, binds the invoice to the checkout and grants the paid period once. Proven
  end to end: a real sandbox invoice.paid event through the local webhook and worker into the isolated database.
- **Decision number:** D-350 (D-349 went to the Help assistant page, #931).
- **Kind of test:** Stripe's sandbox API with our bodies (not our worker running against it); the isolated database
  suites and the billing-api unit tests cover our side.
