## The number order list for one business (owner, 14 Dec 2026)

Not run. Each step needs the owner's approval of that exact step (`NN-4`, `DEC-1`). Never through the Supabase MCP.

`sql/zella_number_orders_per_business.sql` lets the number order list be read for one business: the setup panel
(Create Business, Phone and integrations) then sees the business's own open purchase however many newer orders other
businesses have, and never offers "Pick a free number and ask" again while one is open. Without a business the list is
exactly as before (the AI and phone pages). No row is written. The `owner-provision-business` edge function passes the
business only when the panel gives one (`provider_overview`); deploy it in the same window, after the database file.

1. Before (read only): the list is production's version:
   `select md5(pg_get_functiondef('public.zella_number_orders_list(uuid,integer)'::regprocedure));` gives
   `c25a1977dc4dad1a8457a033e24baa96`.
2. Apply at read committed. Verify:
   `select md5(pg_get_functiondef('public.zella_number_orders_list(uuid,integer,uuid)'::regprocedure)), to_regprocedure('public.zella_number_orders_list(uuid,integer)') is null;`
   gives `bfe9ce746fdbb21758d62ba4bfa5bacc` and `t`. Then record it in `sql/MANIFEST`, remove
   `docs/admin/deploy-order.d/202612142100-zella_number_orders_per_business.txt`, refresh
   `sql/live/production.fingerprint` read only.
3. Deploy `owner-provision-business` (its own approval), and check the deployed version equals the reviewed source.
4. Rollback if needed: redeploy the previous `owner-provision-business` first (the old list doesn't take a business),
   then run `sql/rollback/zella_number_orders_per_business_rollback.sql`, which restores the old list and its grants
   exactly. It refuses (`ROLLBACK_DRIFT`) if the list changed or was dropped since.
