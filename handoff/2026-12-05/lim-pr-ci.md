## What

At most one after-visit check-in per visit, for every business (owner decision PL7, 5 Dec 2026, D-104; `COM-4`).
Fixes `docs/admin/PLAN_LIMITS_AUDIT.md` (PR #280) section 4 row 3.

`sql/zella_checkins_one_per_visit.sql` changes three functions, each by exact text replacement, md5 guarded (`DB-3`)
and archived in `zella_function_archive`:

- `zella_set_message_policy`: `after_visit` accepts only `one`. `all` is refused with `BAD_POLICY: after_visit`.
- `zella_message_policy_for`: the ceiling is applied last, so the policy always reads `after_visit` = `one`.
- `zella_message_policy_trg`: a check-in is skipped (outcome `policy`, the existing reason) when the same appointment
  already had one (pending, in progress or done) at any time. The per customer `check_in_hours` window still applies
  on top. The trigger no longer reads `after_visit`. Before, two check-ins for one visit could go when they were
  further apart than the window (for example, feedback after 3 hours and a follow-up after 72 hours).

No screen offers `after_visit`, so there is no web change.

## Data (`DB-5`)

No row is rewritten. A business that saved `all` keeps that value, and it has no effect. The read only count is in
`docs/admin/DEPLOY_ORDER.md` ("Check-ins: at most 1 per visit"). Proposed: tell those businesses before applying.

## Tests (isolated Postgres only)

- `tests/checkins_one_per_visit/run.sh`: 11 PASS, exit 0. Without the migration, the behavior checks fail (watched
  failing first: "an owner can no longer choose a check-in after every visit (all)"). The run also checks: second
  apply changes nothing; rollback twice restores the functions, grants and production fingerprint exactly; drift is
  refused (`VERSION_MISMATCH`, `ROLLBACK_DRIFT`); `ISOLATION_REQUIRED` outside read committed; the
  `zella_schema_change` lock; re-apply after rollback. A cross-business owner gets `NOT_ALLOWED`.
- Security suite (`tests/security/run.sh`, renamed database copies): 59 PASS, ALL PASSED. The suite builds the
  baseline, not this file, so this file's own cases are in the test above.
- Not run: a two-session race on the lock (the lock line is checked; the race proof is in
  `tests/callback_scheduling_edit/run.sh`).

## Production impact and rollback

Built, not applied. Needs the owner's approval (`NN-4`). Once texting is live, customers get fewer check-in texts,
never more. Rollback: `sql/rollback/zella_checkins_one_per_visit_rollback.sql` (exact, refuses on drift).

Docs: SCHEMA_STATUS, DEPLOY_ORDER, MEMORY, ARCHITECTURE §9.3, D-104 and §23.1f.

Rules: `COM-4`, `AUT-4`, `DB-2`, `DB-3`, `DB-4`, `DB-5`, `TEN-3`, `QA-3`.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
