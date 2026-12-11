## Change a member's role from the admin business page (#169 rebuild R7, D-115)

1. `sql/zella_admin_member_role.sql` (no other file needed). Approval needed (`NN-4`).
2. Deploy `owner-provision-business` (`detail.ts` `member_set_role`). After step 1 (if it is deployed before step 1 by mistake,
   Change role answers that it needs the database update and changes nothing).
3. The web build (People tab: Change role).

Rollback: the previous web build and edge function, then `sql/rollback/zella_admin_member_role_rollback.sql` (roles
already changed stay as they are).
