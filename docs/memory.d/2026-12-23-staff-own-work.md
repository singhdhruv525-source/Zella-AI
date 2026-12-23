# 23 Dec 2026: staff could assign and close other people's leads and callbacks (finding R1-1)

- The matrix in ARCHITECTURE §27 was enforced for records only. `sql/zella_staff_own_work.sql` (#255, built, not applied) enforces it for
  leads, callbacks and tasks, in every function a signed-in person can call and for direct writes to `customers`.
- An item nobody has: staff can't work a callback (they never claim, D-91), but can finish a task and close a lead nobody has. The owner
  has not been asked about that last part.
- Still open: appointments and dispatch jobs name a `staff_members` entry, which has no link to a sign-in, so "their own job" can't be
  checked, and staff can still assign jobs on the dispatch board.
- **Lesson:** a rule in the matrix needs a test per row that signs in as each role; the screens hid nothing here and the server didn't refuse.
