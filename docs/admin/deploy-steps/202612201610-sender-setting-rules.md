## The sender number and address change with a reason, by an owner (owner, 20 Dec 2026)

Not run. Each step needs the owner's approval of that exact step (`NN-4`, `DEC-1`). Never through the Supabase MCP.

`sql/zella_sender_setting_rules.sql` adds `zella_admin_sender_setting_save` and a trigger that refuses any other write (a rename too) of
`sms_from_number` and `email_from_address`. `owner-provision-business` sends those two keys to the new save with the
reason; deploy it right after the database file (between the two, an owner's save of a sender is refused, nothing else).
The Providers page of the web release asks for the reason.

1. Before (read only): `select to_regprocedure('public.zella_admin_sender_setting_save(uuid,text,text,text)');` gives null.
2. Apply `sql/zella_sender_setting_rules.sql` at read committed. Verify
   `select md5(pg_get_functiondef('public.zella_admin_sender_setting_save(uuid,text,text,text)'::regprocedure));` gives
   `ad6c7efdb3cf7cba784fac5a6d8be754` and `select tgenabled from pg_trigger where tgname = 'zella_sender_setting_guard';`
   gives `O`. Record it in `sql/MANIFEST`, remove `docs/admin/deploy-order.d/202612201610-zella_sender_setting_rules.txt`,
   refresh the fingerprint.
3. Deploy `owner-provision-business` (its own approval), and check the deployed version equals the reviewed source.
4. Rollback if needed: redeploy the previous `owner-provision-business`, then run
   `sql/rollback/zella_sender_setting_rules_rollback.sql` (read committed). Values and audit rows written meanwhile stay.
