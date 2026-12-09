## Undoing a security rule needs an owner's approval (owner decision D-119, 5 Dec 2026)

`sql/zella_rollback_approvals.sql` is built, not applied. Each step needs the owner's approval (`NN-4`).

1. Apply `sql/zella_rollback_approvals.sql` (read committed; it takes the schema change lock), before
   `sql/zella_admin_mfa_enrollment.sql` and `sql/zella_platform_approvers.sql`. Deploy `owner-provision-business` with
   its `rollback_approve` action (it answers "This isn't installed on the database yet" until then).
2. To run a guarded rollback (`sql/rollback/zella_admin_mfa_enrollment_rollback.sql` and
   `sql/rollback/zella_platform_approvers_rollback.sql`): a Zella Voice owner (the owner or the partner) first approves
   that rollback through owner-provision-business's `rollback_approve` action (a fresh code and a reason; there is no
   screen for it yet). The approval lasts 24 hours (checked at the moment the rollback uses it, so one that expires
   while the rollback waits for its locks doesn't count) and is used once. Then the rollback runs as usual; without an approval it refuses with ROLLBACK_NOT_APPROVED and changes
   nothing. With nothing left to undo it needs no approval. Verify: `select migration, approved_by, used_at, used_by from
   public.rollback_approvals order by approved_at desc limit 1;`, and the audit rows `platform.rollback_approved` and
   `platform.rollback_run`.
3. Rollback of this file: `sql/rollback/zella_rollback_approvals_rollback.sql`. It refuses while a guarded file, or any part
   of one, is still installed (roll those back first, each with an owner's approval).
