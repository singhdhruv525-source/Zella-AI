# The Tasks board's data (24 Dec 2026)

- The owner approved the Tasks board (24 Dec 2026). `sql/zella_task_board.sql` and the AI text worker's file are built, not applied or deployed. Local tests and a
  fake AI only.
- Staff never take, give away or let go of a task, not even one nobody has (D-91): the board shows them who has it, without a picker.
- A task from a call gets its call by a trigger on `crm_tasks`, not by a change in `zella_save_call_insight`, so anything the receptionist makes from a call is covered.
- Lesson: an erasure updates the task row before its audit row commits, so locking the task and then reading the audit trail is enough to refuse a late note. Locking the
  customer after the task could deadlock with the erasure.
- Known limit: a task about a caller who isn't a customer yet has no customer, so erasing them later, once they are one, doesn't reach that task. It was so before
  this file for the task's words too.

- **Review fixes (24 Dec 2026, #1001).** `zella_complete_task` never asked for the two step code, on production too; the file now adds it. An erased customer's open task can still be closed on purpose: it holds none of their words, and refusing would leave it on the board for good. On the screen: a phone number in a task's own words is hidden on the customer's follow ups and on Next up, the search finds only what the list shows, and staff are no longer offered Approve and Decline on a refund (the database always refused them).
