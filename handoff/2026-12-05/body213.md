Replaces #213.

## Purpose

Only people allowed to send a team invitation can resend it. `zella_resend_invitation` checked only owner or admin, so an admin could renew an expired admin invitation (only owners may invite admins) or an owner invitation (members never invite owners). Renewing reopens the invitation for 14 days (TEN-9, REQ-LC-06).

This is a copy of #213 (opened by CodeRabbit) on our own branch so CodeRabbit reviews it. CodeRabbit does not review pull requests it opened itself. The three commits are cherry picked with `-x`; the first keeps its original author (coderabbitai[bot]).

## What changed

- `sql/zella_invitation_resend_authorization.sql` (from #213): owner invitations are refused (NOT_ALLOWED) and only owners renew admin invitations (ONLY_OWNER_CAN_INVITE_ADMIN). The function is archived first and changed in place by one exact text insertion. The md5 version guard accepts production's version (`zella_invitation_limits.sql`) or the `zella_date_cosmetics.sql` version (DB-3). It is safe to run twice, and grants, rate limits and cooldown are unchanged.
- `sql/rollback/zella_invitation_resend_authorization_rollback.sql` (from #213): restores the archived definition exactly; refuses drift (ROLLBACK_DRIFT).
- `tests/security_fixes/invitation_resend_authorization.sh` (from #213): owner, admin, staff and another business's owner, on both supported versions.
- `docs/SCHEMA_STATUS.md` row (from #213).
- **New here, in that test only:**
  - The test database is named per run (`zpr_invitation_resend_<pid>`), and `tests/lib/isolated_guard.sh` checks it before anything is built. It was a fixed name, checked only after the build.
  - The role cases run first without the migration and must fail. They do: an admin renews an admin invitation.
  - The rollback runs through `sql/rollback/run.sh`, which stops at the first error. It used a bare `psql -f`.
  - The migration (VERSION_MISMATCH) and the rollback (ROLLBACK_DRIFT) must refuse a drifted function, on both versions.

  The schema status row names these checks. The migration and rollback are unchanged from #213.

`docs/BACKEND_SCHEMA.md` is not regenerated, because the migration is not applied (owner decision, 4 Dec 2026).

**Apply order:** `sql/zella_date_cosmetics.sql` (built, not applied) pins production's md5 of this function. Once this file is applied, date cosmetics refuses (VERSION_MISMATCH, nothing changes). So the owner applies date cosmetics first, or its guard is rebuilt before it is applied. This is written in the migration header and the schema status row. It is not in `docs/admin/DEPLOY_ORDER.md` yet: the owner decides whether it belongs there.

## Tests and results

Run on the isolated test server only (socket `/var/lib/postgresql/zella-sec`, port 55433), never production:

- `tests/security_fixes/invitation_resend_authorization.sh`: 2 passed, 0 failed (one block per schema version: production's, and date cosmetics). Red first: with the migration file moved away, it stops with exit 1.
- `tests/security/run.sh` (21 test files): ALL PASSED, 58 PASS lines, 0 FAIL. This runner restores `sql/baseline`, which has no `zella_function_archive` table, so it cannot apply this migration (tried: every restore stops there). The migration is covered by the test above, on the full production build (`tests/lib/build_live.sh`). The suite run here checks nothing else regressed.
- `git diff --check`: clean.

## Production impact

None. Nothing was applied or deployed. Applying the migration needs the owner's separate approval (NN-4, DEC-1), with a backup of the function before and the verify query after.

## Rollback

`sql/rollback/zella_invitation_resend_authorization_rollback.sql` through `sql/rollback/run.sh`. It restores the archived function exactly, changes no data, and refuses (ROLLBACK_DRIFT) if the function changed since.

## Rules

TEN-9, TEN-7, SEC-19, DB-1, DB-2, DB-3, DB-4, DB-14, QA-1, QA-3, ARC-11.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
