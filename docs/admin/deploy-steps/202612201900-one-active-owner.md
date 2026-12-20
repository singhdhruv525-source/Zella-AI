# Deploy steps: one active owner per business (`sql/zella_one_active_owner.sql`)

Owner, 20 Dec 2026 (one business page in the UI Kit, "Only one owner"): a business has one active owner; ownership moves
only by an ownership transfer.

Each step needs the owner's approval for that step (NN-4). Nothing here sends a message or switches anything on.

1. **Check first (read only):** how many businesses already have more than one active owner:
   `select count(*) from (select business_id from public.business_members where role = 'owner' and status = 'active' group by 1 having count(*) > 1) x;`
   It gave 1 on 20 Dec 2026 (a test business). The file applies over it either way.
2. **Apply** `sql/zella_one_active_owner.sql`. It adds one function and two triggers and changes no row; it prints the
   count from step 1 as a WARNING. Verify:
   `select md5(pg_get_functiondef('public.zella_one_active_owner_check()'::regprocedure));` gives
   `b20908a9bc955664a8776f4c8cd3fdc1`, and
   `select count(*) from pg_trigger where tgrelid = 'public.business_members'::regclass and tgname like 'zella_one_active_owner_%';` gives 2.
3. **Web app:** the business page's People tab already says an owner is changed only by an ownership transfer; nothing
   else to deploy.

**What changes:** adding or accepting a second active owner, promoting someone to owner, bringing back a suspended
owner while another is active, or moving an owner's membership into a business with an owner is refused
(`ONE_OWNER_ONLY`). On the business that already has two active owners, nothing changes until one of them is made an
admin (or removed); until then a transfer there is refused too. **That fix is a separate step that needs the owner's
approval** (which person stays owner).

**Rollback:** `sql/rollback/zella_one_active_owner_rollback.sql` drops both triggers and the function. No row changes.
