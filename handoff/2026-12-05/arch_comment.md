Architecture notes from CodeRabbit review 6191911547, handled in 8bba9bd9:

- **The confirmation now covers the exact rows and their text, not just counts.** The fingerprint hashes each candidate request's id, its business and the md5 of its note. The dry run computes it in a single snapshot. The clear function recomputes it from the locked rows and refuses with `CONFIRM_MISMATCH` on any difference: a count-preserving swap, an edited note, or a row added or removed. The caller only ever sees the hash.
- **The backup can be checked against the dry run.** The `\copy` query in the header exports each row's `note_md5` and the same `confirmation`. The owner checks that the confirmation equals the dry run's, and that the row count equals the dry run's total, before clearing. The header explains how to recompute the confirmation from the file alone. Since the clear function refuses if anything changed, it never overwrites a note the backup lacks. The test runs that exact header query and recomputes the confirmation from the CSV.
- **Rollback order** (DEPLOY_ORDER): this file's rollback first. If #223 is applied, run `sql/rollback/zella_customer_erasure_hold_rollback.sql` next, before #215's rollback. Otherwise skip that step.

Tests: `tests/erased_notes_cleanup/run.sh` 35 passed, 0 failed, on the isolated server. The three new tests are the swap, the edited note and the backup check.

Still open: this branch has not been merged with `main` (#215 is already merged there), so the diff still shows #215's commits. That needs the owner's go-ahead.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
