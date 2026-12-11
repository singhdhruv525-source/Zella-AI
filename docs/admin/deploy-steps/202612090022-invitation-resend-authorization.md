## Invitation resend authorization (pull request #239)

`sql/zella_invitation_resend_authorization.sql` is built, not applied. Each step needs the owner's approval on its own,
with a backup before and proof after (`NN-4`, `DEC-1`).

1. `sql/zella_date_cosmetics.sql` first (built, not applied; with the files it needs). It replaces
   `zella_resend_invitation` and accepts only production's current version of it, so applied after this fix it
   refuses (`VERSION_MISMATCH`, nothing changes) and the date cosmetics could not go out without rebuilding its guard.
2. `sql/zella_invitation_resend_authorization.sql`. It accepts production's version or the date cosmetics version, so it
   also applies if step 1 is postponed; then step 1's guard must be rebuilt to keep this check before step 1 is applied.

Both files and both rollbacks run only at read committed (`ISOLATION_REQUIRED` otherwise) and take the project's
schema change lock (`hashtextextended('zella_schema_change', 0)`) before their version checks, so two run at the same
time queue and the second sees the first's result. If this file's archive row is left while the function was
replaced, the file and its rollback refuse and give the recovery: one transaction that takes that lock and removes the
row only while the function is still an earlier version (run late, after someone repaired it, it removes nothing).

Rollback: either file on its own. `sql/rollback/zella_invitation_resend_authorization_rollback.sql` puts back the
version it replaced. `sql/rollback/zella_date_cosmetics_rollback.sql` with the check on top restores its own changes
and keeps the check (production's version plus it), so rolling back the date fixes never removes this security fix.
The date cosmetics rollback decides that from this file's archive row (under the lock), never from a session setting,
and refuses if that row is left over a function without the check.

`sql/zella_invitation_limits.sql` also replaces `zella_resend_invitation`. It is applied, so it is not changed
(DB-7) and does not take the lock: never run it, or anything else that replaces that function without the lock, in the
same window as these files. One person runs these changes, one at a time, from backup to verify. Its rollback,
`sql/rollback/zella_invitation_limits_rollback.sql`, takes the lock (never applied, so it could change), so run with
these files it waits and then refuses (`ROLLBACK_DRIFT`) rather than remove the check.
