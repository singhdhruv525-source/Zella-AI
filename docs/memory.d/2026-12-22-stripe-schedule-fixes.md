# Stripe schedules keep every item (audit S1, 22 Dec 2026)

- **Found in production (read only):** `payments_live` is on since 12 Dec 2026 and one live function still sent
  `phases[iterations]`: `zella_extra_schedule_phases`, used by the scheduled downgrade and by an extra released while one
  waits. The sandbox proof: 400 `parameter_unknown`; the change stayed "preparing", the owner was told nothing, and every
  later change was refused. The audit named the dropped items but not this. Nothing was touched: 0 subscriptions.
- **Why the 21 Dec fix missed it:** it was found and fixed in the renewal's file only; the same body had a second builder.
  The guard is now on the database, not a file: no live function and no command in the suite may contain it.
- **Fixed** in `sql/zella_stripe_schedule_phases.sql` (built, not applied): one builder, from the phase Stripe gave.
- **Found on the way, same file:** a schedule left attached makes Stripe refuse cancelling and any new schedule for the
  next month (now released when its work is done); a monthly bill with a sign-up add-on was quarantined after the customer
  paid; the renewal checkout charged for the plan alone while Stripe billed the add-ons and extras too.
- **Rule to confirm with the owner:** while a business has add-ons or extras billed through Stripe, the renewal page
  doesn't offer the other billing interval (monthly or yearly), because extras are sold monthly only.
- **Still open, not in this file:** (1) an owner who cancels while a downgrade is scheduled: Stripe refuses
  `cancel_at_period_end` on a scheduled subscription (sandbox), so the cancel is held with an alert and a person must
  release the schedule. (2) Sign-up add-ons are billed by Stripe but never written to `business_addons`, and nothing lets
  the owner remove one.
- **Lesson:** Stripe replaces a schedule's phases with what is sent. Build them from its answer, never from our rows, and
  prove the body in the sandbox through our own functions, not a copy of the body.
