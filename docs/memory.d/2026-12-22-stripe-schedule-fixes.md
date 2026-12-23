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
- **Cancelling with a schedule attached** was refused by Stripe, so the owner went on being charged: fixed in its own file,
  `sql/zella_stripe_cancel_with_schedule.sql` (built, not applied). The sandbox also showed that a schedule made on a
  cancelling plan takes the cancelling off, so a switch is refused then.
- **Still open:** Sign-up add-ons are billed by Stripe but never written to `business_addons`, and nothing lets
  the owner remove one.
- **Lesson:** Stripe replaces a schedule's phases with what is sent. Build them from its answer, never from our rows, and
  prove the body in the sandbox through our own functions, not a copy of the body.
