# No minimum price for a Custom plan (D-318, 20 Dec 2026)

Needs the owner's approval (NN-4).

1. Apply `sql/zella_custom_no_minimum.sql` at read committed (it refuses otherwise).
2. Check: `select md5(pg_get_functiondef('public.zella_plan_evaluate_internal(jsonb)'::regprocedure));` is
   `1229601b108cc3cbae68fa522407e6ad` and `select md5(pg_get_functiondef('public.zella_plan_catalog_differences(business_plans)'::regprocedure));`
   is `088d1e84cd1b24d3a4c129be295214ba`.

Rollback: `sql/rollback/zella_custom_no_minimum_rollback.sql` (exact; a Custom plan saved below the old floor meanwhile
stays saved and is only flagged again).
