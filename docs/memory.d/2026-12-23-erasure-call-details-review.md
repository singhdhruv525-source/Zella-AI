# 23 Dec 2026: what an erased call keeps, and a check without a lock (#690)

- An erased missed call that somebody had marked followed up came back as an open missed call: the mark is in
  `calls.metadata`. Lesson: before a list of kept keys is final, search every reader of the column, not only triggers.
- `zella_reconcile_call` checked the erased mark on a row it read without a lock, so an erasure finishing just after was
  partly written over. Each write now has the check in its own `where`, which PostgreSQL evaluates again on the row as the
  erasure left it, and takes no extra lock.
- #255 (`zella_staff_own_work`) goes before this file: it accepts only production's `zella_record_callback_attempt`.
