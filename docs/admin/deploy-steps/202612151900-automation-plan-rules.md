## Automations follow the plan (owner, 15 Dec 2026, D-311)

Not run. Each step needs the owner's approval of that exact step (`NN-4`, `DEC-1`). Never through the Supabase MCP.

`sql/zella_automation_plan_rules.sql` lets every writer of automations (Create Business, the CRM's switches and industry
rules, the industry defaults) switch on only what the business's plan includes, gives the Create Business automations step
its plan read, and makes the setup save use the CRM's timing and channel rule. Automations already on stay on.
`owner-provision-business` adds `setup_automation_plan` and puts the refusals in words; deploy it in the same window, after
the database file. The web app's automations step, and Plan and pricing right after Business, go with the next web release.

1. Before (read only), on 15 Dec 2026: `7faa67fef4a15ffaf0f3b40f6ce466bf`, `f75f6089d784c610fa12f5615b58f0be`,
   `34a812614a62d8b42f375dc23a498ec5`, and a published current price list:
   `select md5(pg_get_functiondef(to_regprocedure(s))) from unnest(array['public.zella_apply_industry_automations(uuid)', 'public.zella_apply_industry_defaults(uuid)', 'public.zella_setup_save_automations(uuid, uuid, jsonb, jsonb)']) s;`
   `select version from public.pricing_catalog_versions where is_current;` gives `v11`.
2. Apply `sql/zella_automation_plan_rules.sql` at read committed. Verify: the first query gives
   `8b5228bbae723b50ae170088ac263dc5`, `f7cd462ecd62fce9b783d9d54b68f587`, `5e44ac0ae90eeedf34bcb58748b1588f`, and
   `select tgenabled from pg_trigger where tgname = 'zella_automation_plan_trg';` gives `O`. Record it in `sql/MANIFEST`,
   remove `docs/admin/deploy-order.d/202612151900-zella_automation_plan_rules.txt`, refresh the fingerprint.
3. Deploy `owner-provision-business` (its own approval), and check the deployed version equals the reviewed source.
4. Rollback if needed: redeploy the previous `owner-provision-business`, then run
   `sql/rollback/zella_automation_plan_rules_rollback.sql` (read committed): it restores the three functions exactly and
   drops the trigger and the four new functions; automations saved meanwhile stay. It refuses (`ROLLBACK_DRIFT`) if any
   changed since.
