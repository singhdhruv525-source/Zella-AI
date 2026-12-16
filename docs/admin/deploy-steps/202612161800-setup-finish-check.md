## What blocks finishing Create Business, in the database (owner, 16 Dec 2026, Review layout A)

Not run. Each step needs the owner's approval of that exact step (`NN-4`, `DEC-1`). Never through the Supabase MCP.

`sql/zella_setup_finish_check.sql` adds `zella_setup_finish_problems`, the one list of what still blocks finishing (the
business name and industry, the owner, opening hours, the fallback number, the saved plan). `owner-provision-business`
shows it on the Review step (`setup_finish_check`) and refuses Finish while it isn't empty; until the function is
applied the edge function keeps its own checks, so nothing is let through that wasn't before. Deploy the edge function
after the database file. The web app's Review step goes with the next web release.

1. Before (read only), on 16 Dec 2026: no such function:
   `select to_regprocedure('public.zella_setup_finish_problems(uuid)');` gives null.
2. Apply `sql/zella_setup_finish_check.sql` at read committed. Verify:
   `select md5(pg_get_functiondef('public.zella_setup_finish_problems(uuid)'::regprocedure));` gives
   `78ba8490da2341f481a11aed45a72480`. Record it in `sql/MANIFEST`, remove
   `docs/admin/deploy-order.d/202612161800-zella_setup_finish_check.txt`, refresh the fingerprint.
3. Deploy `owner-provision-business` (its own approval), and check the deployed version equals the reviewed source.
4. Rollback if needed: redeploy the previous `owner-provision-business`, then run
   `sql/rollback/zella_setup_finish_check_rollback.sql` (read committed). It refuses (`ROLLBACK_DRIFT`) if either
   function changed since.
