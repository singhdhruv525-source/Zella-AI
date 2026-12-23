# No minimum price for a Custom plan (D-318, 20 Dec 2026)

Needs the owner's approval (NN-4).

1. Only after `sql/zella_ai_texting.sql` is applied (it changes `zella_plan_evaluate_internal` first; this file refuses
   production's older version, md5 `8374ce32…`). Apply `sql/zella_custom_no_minimum.sql` at read committed (it refuses
   otherwise).
2. Check: `select md5(pg_get_functiondef('public.zella_plan_evaluate_internal(jsonb)'::regprocedure));` is
   `6ef5d2c8affbaf5f5cb1afba956a4891` and `select md5(pg_get_functiondef('public.zella_plan_catalog_differences(business_plans)'::regprocedure));`
   is `088d1e84cd1b24d3a4c129be295214ba`.

Rollback: `sql/rollback/zella_custom_no_minimum_rollback.sql` (exact, back to ai_texting's `d31217fb…`; run it before
ai_texting's rollback; a Custom plan saved below the old floor meanwhile
stays saved and is only flagged again).
