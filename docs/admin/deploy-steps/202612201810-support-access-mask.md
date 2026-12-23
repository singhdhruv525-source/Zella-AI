## Support access shows only the last 4 digits of a phone number (owner, 20 Dec 2026)

Not run. Each step needs the owner's approval of that exact step (`NN-4`, `DEC-1`). Never through the Supabase MCP.

`sql/zella_support_access_mask.sql` changes `zella_support_access_read` so a customer's phone number in Customer contact
details comes back as its last 4 digits (`zella_admin_mask`, for example `…0123`). Names and emails are unchanged, and
so are call transcripts, the grant checks, the 50 row limit and the audit of every view. The web release masks the
number to its last 4 digits itself as well (`phoneLast4`), so the page never shows a full number, whichever ships first;
this file makes sure the full number never leaves the database.

1. Before (read only), on 20 Dec 2026: `5cbb085c944643888cf14931070fd6c0`:
   `select md5(pg_get_functiondef('public.zella_support_access_read(uuid,text,integer,integer)'::regprocedure));`
2. Apply `sql/zella_support_access_mask.sql` at read committed. Verify the query gives
   `779b9cf0be6dae75f560882d8bbfe276`. Record it in `sql/MANIFEST`, remove
   `docs/admin/deploy-order.d/202612201810-zella_support_access_mask.txt`, refresh the fingerprint.
3. Rollback if needed: `sql/rollback/zella_support_access_mask_rollback.sql` (read committed) restores the function
   exactly from the archive. It refuses (`ROLLBACK_DRIFT`) if the function changed since.
