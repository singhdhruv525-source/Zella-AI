## Released numbers (owner decision D-89, 4 Dec 2026)

`sql/zella_released_number_moves.sql` needs `sql/zella_phone_routing_identity.sql` applied first (it stops with
VERSION_MISMATCH otherwise). Apply it at read committed, then deploy `owner-provision-business` (it answers the
refusal with a plain 409). Each step needs the owner's approval (`NN-4`).

- Verify: `select tgname from pg_trigger where tgname like 'zella_released_number_%';` returns three rows (the
  release record, the TRUNCATE record and the assignment guard).
- A released number then goes to a different business only through a number move: assign it back to the business it
  left, then prepare the move. If that business is at its plan's number limit, assigning it back is refused: pause
  another of its numbers or raise its plan first (D-127). `sql/zella_number_moves.sql` (built, not applied) must be applied for that path; until
  it is, a released number can only go back to the business it left.
- The voice provider phone ID of a released number is recorded too and is refused for any other business, on a new
  number or as the first voice link of an existing one: calls are routed by that ID alone. That refusal has its own code,
  `PHONE_ID_RELEASED_ELSEWHERE`, and its own words on the admin page ("This voice line ID belongs to a number another
  business released..."), since the number on that row may never have been released.
- Known behavior, by design: a number removed together with its whole business is not recorded, so it is free at once,
  and whoever is given it next receives the removed business's callers. The owner decides whether that should change.
- Numbers released before the apply are not recorded (the release audit rows don't reliably say which business a
  number left), so the database can't stop one of them going straight to another business. The owner decides how
  those are handled.
- Rollback: deploy the previous `owner-provision-business`, then run
  `sql/rollback/zella_released_number_moves_rollback.sql` through `sql/rollback/run.sh`, before rolling back the
  routing identity file (whose rollback refuses while this file's triggers or functions remain). It refuses
  (`ROLLBACK_DRIFT`) while `sql/zella_admin_number_assign.sql` (#607) has a trigger or function installed, so roll that
  back first. It removes the triggers
  and functions only: `released_phone_numbers` and `released_phone_ids` stay with every record (DB-4, declared
  `keeps:` in the deploy order (`docs/admin/deploy-order.d/`)), still server only, and are used again if the file is applied again.
