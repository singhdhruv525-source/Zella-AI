## Assigning a number is a database rule (#169 rebuild R4)

1. `sql/zella_admin_number_assign.sql`, after `sql/zella_number_moves.sql`, and after `sql/zella_phone_routing_identity.sql`
   (#263) and `sql/zella_released_number_moves.sql` (#266) once those are approved (owner decision, 6 Dec 2026, one
   implementation per concern, `ARC-7`). This file refuses a direct write that changes a number's business: only
   `zella_number_move_complete` passes its guard (the move's row locked by the same transaction, the number moved
   paused), so a direct update by the server key or by the database owner is refused, also after the move's hold. It
   can't stop the database owner locking the move's row first or switching the trigger off. #263 also refuses a
   business change made by the server key or a signed-in session outside a database function, and keeps a number and its saved voice id from changing in place, which
   this file's edit now follows too (`PHONE_ROUTING_ID_IMMUTABLE`); #266 records every release, so a number deleted and
   inserted again for another business is refused. The file also checks that `sql/zella_number_orders.sql`'s
   `zella_number_assign_guard` (applied) is enabled and its version, as the assign relies on it for `NUMBER_RELEASE_OPEN`,
   and that the plan limit trigger `zella_phone_capacity_trg` is enabled and production's version,
   `sql/zella_plan_limits_closed.sql`'s or #288's (`VERSION_MISMATCH` otherwise): this file's capacity lock only makes
   two changes to one business wait for each other, the limit is that trigger's. The function is now
   `zella_admin_number_assign(uuid,uuid,text,text,text,uuid,text,text,text)` (the request's IP address and user agent
   last, both optional, kept in the audit row) and refuses a reason under 3 characters (`REASON_REQUIRED`). Approval
   needed (`NN-4`).
   It also adds a trigger on `number_orders` (`zella_number_release_order_lock`): an open release order takes the
   number's lock and looks again, so a release request made while an assign of that number is open waits and is
   refused (`RELEASE_IN_USE`; CodeAnt Major on #607); the rollback drops it with the rest.
2. Deploy `owner-provision-business` (`settings.ts` `number_assign` calls the function and passes the request's IP
   address and user agent). Deployed before step 1, Assign a
   number answers that it needs the database update and changes nothing (it never falls back to a direct write).

3. `sql/zella_number_move_closed_destination.sql` (D-272), right after step 1: `zella_number_move_complete` cancels a
   move whose receiving business was canceled or paused after approval, leaves the number where it is, audits both
   businesses and raises an admin alert (`number_move_destination_closed`). It replaces only that function, and only
   `sql/zella_number_moves.sql`'s version (`4ab99e2a`) or its own (`50ef298c`), `VERSION_MISMATCH` otherwise. Deploy
   the web app with it or after it (the Numbers view says "Not moved..." for that answer; before it, an old page would
   say "Moved" for a move the database canceled). Approval needed (`NN-4`). Verify: `tests/number_move_closed_destination/run.sh`.

Web: the Numbers view's completion message (step 3). Rollback: the previous edge function first, then
`sql/rollback/zella_number_move_closed_destination_rollback.sql` (puts `4ab99e2a` back exactly; before
`sql/rollback/zella_number_moves_rollback.sql`, which refuses this file's version), then `sql/rollback/zella_admin_number_assign_rollback.sql`.
It checks both triggers as made (definition md5 and enabled) besides the functions, and refuses any change
(`ROLLBACK_DRIFT`); roll it back before `sql/rollback/zella_released_number_moves_rollback.sql`, which refuses while this
file's triggers or functions remain.
