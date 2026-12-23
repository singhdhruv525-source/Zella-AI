## Closed days in Create Business (owner, 14 Dec 2026, D-297)

Not run. Each step needs the owner's approval of that exact step (`NN-4`, `DEC-1`). Never through the Supabase MCP.

`sql/zella_setup_closures.sql` lets a Zella Voice admin add and remove a business's closed days while creating it, through
audited admin functions (`businesses.manage`; listing needs `businesses.view`), and keeps one copy of the rules for
admins and the business's own owner, admins and managers. No row is written by the file. `owner-provision-business`
gains the actions `setup_closures`, `setup_closure_add` and `setup_closure_delete` (`closures.ts`) and accepts opening
hours with breaks (`cleanHours`); deploy it in the same window, after the database file.

1. Before (read only): the two members' functions are the versions this file was written against:
   `select md5(pg_get_functiondef('public.zella_add_business_closure(uuid,date,date,text,time,time)'::regprocedure)), md5(pg_get_functiondef('public.zella_delete_business_closure(uuid)'::regprocedure));`
   gives `ed6cfe5082aa4d29542120f3b367eafa`, `95d41f0d14420b6890103e3d907d91ed`: production's member functions after
   `sql/zella_business_clock.sql` (applied before this file; it makes the closed day check use the business's own date,
   which this file keeps in `zella_closure_insert`). Production alone gives `f11db8217743a29ff1892c6dbf9ea6b9` first.
2. Apply at read committed. Verify: the same query gives `176b27dd818f638265fef6da9cbc1df2`,
   `e89da8dc57bdc01ec8aa16d974da6dcf`, and `select to_regprocedure('public.zella_setup_closure_add(uuid,uuid,date,date,text,time,time)') is not null;`
   is true. Then record it in `sql/MANIFEST`, remove `docs/admin/deploy-order.d/202612141700-zella_setup_closures.txt`,
   refresh `sql/live/production.fingerprint` read only.
3. Deploy `owner-provision-business` (its own approval), and check the deployed version equals the reviewed source.
4. Rollback if needed: redeploy the previous `owner-provision-business`, then run
   `sql/rollback/zella_setup_closures_rollback.sql` (read committed), which restores the two functions exactly and drops
   the five new ones; closed days added meanwhile stay. It refuses (`ROLLBACK_DRIFT`) if a function changed since.
