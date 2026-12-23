## Send again and Invite in the same order (owner approved 5 Dec 2026)

`sql/zella_resend_lock_order.sql` makes `zella_staff_invite_resend` count the business's invitation limits hour first,
then day, as `zella_invite_staff` does, so an Invite and a Send again at the same moment can't deadlock. Built, not
applied; needs the owner's approval (`NN-4`).

1. After `sql/zella_invite_email_gate.sql` (above). It accepts only main's version of the function (md5 `315b080e…`).
2. Verify: `select md5(pg_get_functiondef('public.zella_staff_invite_resend(uuid,uuid,jsonb)'::regprocedure));` is
   `f75b284281cd3e9b2abaa5cd0bdd2ec5`. Nothing else changes; no edge function or web change goes with it.
3. Rollback: `sql/rollback/zella_resend_lock_order_rollback.sql` (exact), before rolling back
   `sql/zella_invite_email_gate.sql` (whose rollback refuses the changed function otherwise).
