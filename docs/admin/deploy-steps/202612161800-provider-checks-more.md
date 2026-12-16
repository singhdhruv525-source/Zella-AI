## Health checks for more services, and typed in monthly bills (owner, 16 Dec 2026, the Providers page)

Not run. Each step needs the owner's approval of that exact step (`NN-4`, `DEC-1`). Applied through the Supabase connection, only after the owner's approval of that exact batch.
Independent of the other pending files (`docs/admin/deploy-order.d/202612161800-zella_provider_checks_more.txt`).

`sql/zella_provider_checks_more.sql` lets the health check functions take four more services and adds the
`provider_bills` table with its two owner only functions. No business or customer row is written, nothing is sent.
Checks only ever run while `provider_checks_live` is on, which is a separate owner decision (AI and phone, Switches).

1. Before (read only):
   `select md5(pg_get_functiondef('public.zella_record_provider_check(text,boolean,text)'::regprocedure)), md5(pg_get_functiondef('public.zella_claim_provider_checks(integer)'::regprocedure)), to_regclass('public.provider_bills');`
   gives `a1e326e19d39c53ea4d742e913afd203`, `42a5d0a4d4b45d42336e8e1865c33dac` and null. Anything else: stop.
2. Apply at read committed. Verify: the same query gives `24b0012d34c008cd332d64cd2a6a2a68`, `76b861f076df11ff157d51748e5b1161`
   and `provider_bills`, and `select count(*) from zella_function_archive where migration = 'zella_provider_checks_more';` is 2.
   Then record it in `sql/MANIFEST`, remove its deploy order file, refresh `sql/live/production.fingerprint` read only.
3. Deploy `owner-provision-business` (owner's approval): it adds the actions `provider_check`, `provider_costs`,
   `provider_bills` and `provider_bill_set` (`provider_check` also checks n8n itself through its API, with `N8N_API_KEY` and `N8N_API_URL`). Before the SQL is applied, `provider_check` would be refused by the database
   (`UNKNOWN_PROVIDER`) and the bills actions answer that the function is missing; deploy after step 2.
4. n8n (owner's approval, by hand): import the rebuilt `n8n/workflows/zella-connection-tests.json` and put the existing
   "Anthropic" credential on its new **Check Anthropic** box (like the Telnyx, Vapi and Resend boxes). Until then the
   workflow is handed anthropic and records "key rejected (401)", which the Providers page shows as Needs attention.
5. Rollback if needed: `sql/rollback/zella_provider_checks_more_rollback.sql` puts both functions back exactly as
   archived and drops the two bill functions; it keeps `provider_bills` and its rows (DB-4). It refuses
   (`ROLLBACK_DRIFT`) if a function changed since.
