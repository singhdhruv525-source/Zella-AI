## Monthly budgets per outside service and six months of costs (owner, 16 Dec 2026, the Providers page)

Not run. Each step needs the owner's approval of that exact step (`NN-4`, `DEC-1`). Applied through the Supabase connection, only after the owner's approval of that exact batch.
After `sql/zella_provider_checks_more.sql` (`docs/admin/deploy-order.d/202612161830-zella_provider_budgets.txt`).

`sql/zella_provider_budgets.sql` adds the `provider_budgets` table and five functions; it changes nothing that exists.
No business or customer row is written and nothing is sent: a budget alert is a platform alert, emailed only once Zella
Voice emails are live. Nothing is scheduled; the server's `provider_budgets` action runs the check when the page reads.

1. Before (read only):
   `select to_regclass('public.provider_bills'), to_regclass('public.provider_budgets'), to_regprocedure('public.zella_provider_budget_check()');`
   gives `provider_bills`, null and null. Anything else: stop.
2. Apply at read committed. Verify:
   `select md5(pg_get_functiondef(p.oid)), p.oid::regprocedure from pg_proc p where p.proname like 'zella_provider_budget%' or p.proname in ('zella_provider_month_spend', 'zella_provider_cost_history') order by 2;`
   gives `e3895abd1408e7d99b998eaa9a23bd4e` (budget_check), `5939f547993ba44716c7acf362eb143e` (budget_set),
   `a0469d41e0f4899b33ba08add35cb367` (budgets), `5111b176d81f00d7ff74932a785ea0b8` (cost_history) and
   `9b249a6a169b8f0a3709ed4a665688a8` (month_spend). Then record it in `sql/MANIFEST`, remove its deploy order file,
   refresh `sql/live/production.fingerprint` read only.
3. Deploy `owner-provision-business` (owner's approval) with the actions `provider_budgets`, `provider_budget_set` and
   `provider_cost_history`. Before step 2 they answer that the function is missing.
4. Rollback if needed: `sql/rollback/zella_provider_budgets_rollback.sql` drops the five functions; it keeps
   `provider_budgets` and any alerts (DB-4). It refuses (`ROLLBACK_DRIFT`) if a function changed since.
