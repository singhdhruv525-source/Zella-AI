# 25 Dec 2026: a dead letter's retry could run an event twice, "Mark as reviewed" failed, and Health counted every dead letter

**What was wrong.** Three applied functions, found by an audit on isolated copies of production.

- `zella_retry_dead_letter` (a business's owner, admin or manager) looked only at the dead letter's own status. It set the event
  back to `received` whatever the event and its runs said. A dead letter stays open when an admin sends its event back
  (`zella_retry_event`, `zella_admin_run_retry`), so an event that then ran and sent a message still had an open dead letter, and a
  retry of it ran the event again: the message twice. `zella_retry_event` had refused exactly that since
  `sql/zella_retry_event_safe.sql`; the dead letter's retry was never given the same rule.
- `zella_admin_run_reviewed` ("Mark as reviewed" on Operations, Automations) set a dead letter's status to `resolved`. The table
  allows `open`, `retried` and `dismissed`, so the call failed for every run that has a dead letter, and showed the database's raw
  words.
- `zella_admin_automation_overview` counted `dead_letters_open` as every dead letter whose status is not `resolved`. None ever is,
  so the Health tab's "Unresolved dead letters" was every dead letter there has been, the retried and dismissed ones too.

**What changed** (`sql/zella_dead_letter_retry.sql`, built, not applied; its own pull request).

- The dead letter's retry sends the event back only when `zella_retry_event` would: the event is failed, and no run of it is
  running, succeeded, did a step or reached a provider. Otherwise `NOT_RETRYABLE` with the same words, and nothing changes. The
  event is locked for the checks, after the dead letter. The event must belong to the dead letter's business.
- The rule is copied, not called: `zella_retry_event` is for Zella Voice admins with `integrations.manage` and a reason; this one
  is for the business's managers, takes no reason and writes its own audit action. The file stops unless `zella_retry_event` is
  the version the rule came from, and `tests/dead_letter_retry/run.sh` compares the two texts and that version, so a file that
  changes one fails until it changes the other.
- "Mark as reviewed" dismisses the run's open dead letters, with who and when, as `zella_dismiss_dead_letter` does. `dismissed`
  already means "closed by a person without a retry", the "Needs you" count reads `open`, and no reader knows a fourth state, so
  the table's check was not widened. A dead letter that was retried or dismissed before keeps its own who and when.
- The Health tab's count is the open dead letters. Its words, "Unresolved dead letters", were already right for that: a dead
  letter is resolved (`resolved_by`, `resolved_at`) when someone retries, dismisses or reviews it. Only the number was wrong.
- The same dead letter pressed after an admin's retry is refused at each moment: while the event waits again, while its new run
  is going, and after it ran. Nothing changes and the text goes out once (checked through the real functions).
- The admin page showed "Mark as reviewed" while the dead letter was not `resolved`, which is always. It now shows it while the
  dead letter is open, there is none, or the run still needs a person (`mayReviewRun`, `web/src/admin/opsKit/opsWords.js`).
- `sql/zella_erase_customer_unkeyed_copies.sql` (pull request #696, on main, pending) replaces none of the three functions and
  not `zella_retry_event`. It adds a trigger on `automation_events` that refuses a change to an erased customer's event. No
  pending file changes any of the four, so this file needs no `after:` and applies in either order. Run on copies, 25 Dec
  2026: this suite with every other pending file applied first (the deploy order); this file first and the seventeen others
  after it, then its rollback and a second apply; and that file's suite with this one applied before it.

**Not changed, still open.**

- No screen calls `zella_retry_dead_letter` or `zella_dismiss_dead_letter`. A business has no page for its dead letters yet.
- An admin's retry (`zella_retry_event`, `zella_admin_run_retry`) leaves the event's dead letter open. It stays in "Needs you"
  until a manager dismisses it or an admin marks the run reviewed. Closing it on the admin's retry is a later change.
- No other function reads or writes `resolved` on `automation_dead_letters` (every function body on the copy of production was
  searched, 25 Dec 2026).

**Lesson.** When one way back into a queue gets a safety rule, every other way back gets it in the same change: list the
functions that set the row to its starting state (`grep` for the status) before closing the finding. And a status a function
writes or filters on is checked against the table's own list by a test that calls the function on a row that takes that path:
neither function was ever called by a test with a dead letter present, and a filter on a state that does not exist fails silently.
