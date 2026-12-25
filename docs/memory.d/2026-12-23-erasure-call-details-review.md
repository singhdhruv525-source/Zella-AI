# 23 Dec 2026: what an erased call keeps, and a check without a lock (#690)

- An erased missed call that somebody had marked followed up came back as an open missed call: the mark is in
  `calls.metadata`. Lesson: before a list of kept keys is final, search every reader of the column, not only triggers.
- `zella_reconcile_call` checked the erased mark on a row it read without a lock, so an erasure finishing just after was
  partly written over. Each write now has the check in its own `where`, which PostgreSQL evaluates again on the row as the
  erasure left it, and takes no extra lock.
- #255 (`zella_staff_own_work`) goes before this file: it accepts only production's `zella_record_callback_attempt`.
- A call is linked to its customer only by its report, so an erasure that looks for the customer's calls by link misses the
  call still going on: a late status event then called the erased person back, and a late report made them a new lead. The
  erasure now takes such calls by number, and a call the erasure can't see is caught by its next event, which waits for it.
  Lesson: when rows get their link late, an erasure must also look by what the link will be made from.
