## The plan step shows what each plan sets for the later steps (owner, 15 Dec 2026)

Not run. Each step needs the owner's approval of that exact step (`NN-4`, `DEC-1`). Never through the Supabase MCP.

`sql/zella_plan_step_next_steps.sql` adds one read only function, `zella_plan_step_next_steps()`, that the Plan and
pricing step reads (a signed in admin with `billing.view`). It changes no table and no other function. Until it is
applied, the step says what the plan sets for the next steps couldn't be read, and the plan can still be chosen and saved.

1. Before (read only): `select to_regprocedure('public.zella_plan_step_next_steps()');` gives null, and
   `select version from public.pricing_catalog_versions where is_current;` gives the current price list.
2. Apply the file at read committed. Verify: `select md5(pg_get_functiondef('public.zella_plan_step_next_steps()'::regprocedure));`
   gives `9f65115ef3496aa594a8897f9835040a`. Record it in `sql/MANIFEST`, remove
   `docs/admin/deploy-order.d/202612152000-zella_plan_step_next_steps.txt`, refresh the fingerprint.
3. The web app's new Plan and pricing step goes with the next web release.
4. Rollback if needed: release the previous web app first, then run `sql/rollback/zella_plan_step_next_steps_rollback.sql`
   (read committed). It refuses (`ROLLBACK_DRIFT`) if the function changed since.
