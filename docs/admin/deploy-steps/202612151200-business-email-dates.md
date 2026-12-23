## American dates in the business email setup (owner, 15 Dec 2026, AA27)

Not run. Each step needs the owner's approval of that exact step (`NN-4`, `DEC-1`). Applied through the Supabase connection, only after the owner's approval of that exact batch.
Independent of the other pending files; the deploy order puts it last (`docs/admin/deploy-order.d/202612151200-zella_business_email_dates.txt`).

`sql/zella_business_email_dates.sql` changes only the date format of three functions applied on 13 Dec 2026
(`sql/zella_business_email_send.sql`): "15 Dec 2026" becomes "Dec 15, 2026" in the mailbox link's and the pending
domain's end dates the business email setup shows and emails. The only rows written are the three earlier
definitions it archives in `zella_function_archive` (for the exact rollback); no business or customer row is
written, nothing is sent, no edge function deploy is needed.

1. Before (read only): `select count(*) from pg_proc where proname like 'zella_business_email_%' and prosrc like '%FMDD Mon YYYY%';` is 3.
2. Apply at read committed. Verify: the same query is 0, and
   `select md5(pg_get_functiondef(p.oid)) from pg_proc p where p.oid in ('public.zella_business_email_mailbox_link_issue(uuid,uuid,text)'::regprocedure, 'public.zella_business_email_pending_domains_run()'::regprocedure, 'public.zella_business_email_status(uuid)'::regprocedure) order by p.oid::regprocedure::text;`
   gives `ba2e9029fc285455064b09c915be1ce2`, `b01f062d1248fe2d425d243d2f1403d9`, `1a81a6d6ce0f866d84ae3fdee30d19c9`.
   Then record it in `sql/MANIFEST`, remove its deploy order file, refresh `sql/live/production.fingerprint` read only.
3. Rollback if needed: `sql/rollback/zella_business_email_dates_rollback.sql` puts the three back exactly as archived.
   It refuses (`ROLLBACK_DRIFT`) if a function changed since.
