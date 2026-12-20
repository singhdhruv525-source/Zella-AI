## A customer's email address is masked on the admin dashboard (owner, 20 Dec 2026)

Not run. Each step needs the owner's approval of that exact step (`NN-4`, `DEC-1`). Never through the Supabase MCP.

`sql/zella_admin_email_mask.sql` makes the two message reads of the admin Messaging page return an email's sender
address masked, as they already return its recipient. The web release of the same pull request needs nothing more.

1. Before (read only), on 20 Dec 2026: `7c56b4760c327f354b240c6b6057dc6d` and `6ec257ac84400ea3af7626c1f5d66ced`:
   `select md5(pg_get_functiondef('public.zella_admin_messages(text,timestamp with time zone,timestamp with time zone,uuid,text,text,text,text,integer,integer)'::regprocedure));`
   `select md5(pg_get_functiondef('public.zella_admin_message_detail(text,uuid,boolean)'::regprocedure));`
2. Apply `sql/zella_admin_email_mask.sql` at read committed. Verify the two queries give
   `635312e6c2838ac061b2db52b80e503a` and `f137128d2c4311eb4955df23c86edbf0`. Record it in `sql/MANIFEST`, remove
   `docs/admin/deploy-order.d/202612201600-zella_admin_email_mask.txt`, refresh the fingerprint.
3. Rollback if needed: `sql/rollback/zella_admin_email_mask_rollback.sql` (read committed) restores both reads exactly.
   It refuses (`ROLLBACK_DRIFT`) if either changed since.
