# Auto pay off words (#702, D-137, D-138, D-218): deploy steps

Web only; no SQL. The Payments panel (Settings, Billing and subscription) stops saying "An unpaid bill pauses your AI
receptionist 5 days after it's due", and says "paused" only from the server (`zella_payment_stop_state`).

1. Deploy it only with or after the Renew plan page works (D-218: renewing from 7 days before the renewal date), because the
   dialog says the owner can pay for the next month from then (`NN-11`). No switch gates the words, so this order is the gate.
2. The paused words say "Calls go to your own phone." That is true only when the business has a fallback number, so don't turn
   `payment_stop_live` on before `sql/zella_fallback_number_required.sql` (#681, D-131) is applied.
3. Turn `payment_stop_live` on only while `payments_live` is on, or the paused owner has no way to pay.

Verify: with Auto pay off, open "Turn Auto pay off?" on a test business: it names the renewal date, never "5 days".
Rollback: the previous web build.
