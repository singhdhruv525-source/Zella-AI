## Change a member's role from the admin business page (#169 rebuild R7, D-115)

**Done, 8 Dec 2026 (owner's approval, card 06; migration log 20261208185125).** `sql/zella_admin_member_role.sql` is applied (database part only): 0d66fadd. Checked read only afterwards; every value is in `docs/archive/admin/handoff/deploy-8dec/evidence/deploy-log.md`. **What an operator does now: nothing.** The steps below are kept as the record of the apply, not as instructions: their pre-checks describe production before it. A rollback needs the owner's approval.

1. `sql/zella_admin_member_role.sql` (no other file needed). Approval needed (`NN-4`).
2. Deploy `owner-provision-business` (`detail.ts` `member_set_role`). After step 1 (if it is deployed before step 1 by mistake,
   Change role answers that it needs the database update and changes nothing).
3. The web build (People tab: Change role).

Rollback: the previous web build and edge function, then `sql/rollback/zella_admin_member_role_rollback.sql` (roles
already changed stay as they are).
