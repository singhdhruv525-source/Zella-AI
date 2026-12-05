Replaces #204.

## Purpose

Only people allowed to change a business's data can schedule callbacks. Viewers are read only (TEN-9), but both staff callback scheduling functions checked membership only, so an active viewer could create callbacks and their staff notifications.

This is a copy of #204 (opened by CodeRabbit) on our own branch so CodeRabbit reviews it. CodeRabbit does not review pull requests it opened itself. The four commits are cherry picked with `-x`; the first keeps its original author (coderabbitai[bot]).

## What changed

- `sql/zella_callback_scheduling_edit.sql` (from #204): `zella_staff_create_callback` and `zella_call_schedule_callback` also need `zella_can_edit` for the business (owner, admin, manager, staff) before the shared writer runs. Changed in place by one exact text replacement; md5(prosrc) version guard (DB-3); safe to run twice (DB-2); grants unchanged.
- `sql/rollback/zella_callback_scheduling_edit_rollback.sql` (from #204): restores both functions exactly; refuses a drifted function.
- `tests/security/callback_scheduling_test.sql` and its line in `tests/security/run.sh` (from #204): staff can schedule and a matching callback is reused; a viewer, another business's staff and a server caller with no signed in member get NOT_ALLOWED; notifications only for the allowed actions. The `MIGRATIONS` line also names `zella_owner_invitation_acceptance` (#218); the runner skips a file that is not there, so this is a no op until #218 merges.
- `docs/SCHEMA_STATUS.md` row and a `docs/MEMORY.md` lesson (from #204).
- **New here:** `tests/callback_scheduling_edit/run.sh`. #204 tested only the forward change. DB-4 asks for a tested rollback, so this test builds an isolated copy of production's schema (`tests/lib/build_live.sh`) in a database named per run (`zpr_callback_edit_<pid>`, checked by `tests/lib/isolated_guard.sh`), and checks that:
  - the role test fails without the migration (a viewer's callback goes through);
  - the migration applies twice and the role test passes;
  - the rollback, run twice through `sql/rollback/run.sh`, restores both functions, their grants and owner, and the structure fingerprint exactly;
  - the migration and the rollback both refuse a drifted function (VERSION_MISMATCH);
  - the migration applies again after the rollback.
  The migration header and the schema status row now name this test. Nothing else changed from #204.

`docs/BACKEND_SCHEMA.md` is not regenerated, because the migration is not applied (owner decision, 4 Dec 2026). No deploy order entry is needed: the file depends only on `zella_viewer_read_only.sql`, which is already applied.

## Tests and results

Run on the isolated test server only (socket `/var/lib/postgresql/zella-sec`, port 55433), never production:

- `tests/callback_scheduling_edit/run.sh`: 5 passed, 0 failed. Red first: with the migration and rollback files moved away, it stops with exit 1.
- `tests/security/run.sh` (22 test files, this migration applied): ALL PASSED, 59 PASS lines, 0 FAIL.
- `git diff --check`: clean.

## Production impact

None. Nothing was applied or deployed. Applying the migration needs the owner's separate approval (NN-4, DEC-1), with a backup of both function definitions before and the verify query after.

## Rollback

`sql/rollback/zella_callback_scheduling_edit_rollback.sql` through `sql/rollback/run.sh`. It restores both functions exactly, changes no data, and refuses (VERSION_MISMATCH) if either function changed since.

## Rules

TEN-9, TEN-3, TEN-7, SEC-9, DB-1, DB-2, DB-3, DB-4, DB-14, QA-1, QA-3, ARC-11.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
