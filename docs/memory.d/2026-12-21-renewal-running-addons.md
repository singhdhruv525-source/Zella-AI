# 21 Dec 2026: running add-ons paid in the renewal (D-331)

- Owner decision D-331: with automatic payment off, an add-on that keeps running is paid in the renewal with the plan,
  switched on by default (one payment, one bill); switched off, it stops at the end of the period already paid for,
  only once the renewal is paid.
- Built in `sql/zella_renewal_checkout.sql` (pending, changed in place): `zella_renewal_running_addons`,
  `zella_renewal_addon_on_plan` (renewing at the price it was chosen at, O5; included; or ending, `not_offered`), the
  offer's `running_addons`, the start's renewing lines and `addon_stops`, and at payment the one row runs on (or the
  switched off one stops). `ADDON_ACTIVE` no longer refuses a running add-on.
- The Renew plan page shows running add-ons switched on, charged as their own lines, with "Stops on <date>" when switched
  off, "Now included in <plan>" or an ending note.
- Lesson: a PL/pgSQL variable named like a table alias in the same function (`ba`) makes `ba.column` ambiguous; name
  variables with a `v_` prefix.
