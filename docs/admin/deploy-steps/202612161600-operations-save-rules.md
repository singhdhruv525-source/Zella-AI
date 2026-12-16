## Hours and services rules in the database (owner, 16 Dec 2026, layout B)

Not run. Each step needs the owner's approval of that exact step (`NN-4`, `DEC-1`). Never through the Supabase MCP.

`sql/zella_operations_save_rules.sql` checks the Hours and services step's services (a name, at most 100, no two with
the same name, length limits), each time range (closes after it opens), the short description (up to 3000 characters)
and the booking choices in the database. `owner-provision-business` stops cutting long text and dropping extra
services, puts the refusals in words and names the refused service; deploy it in the same window, after the database
file. The web app's new step goes with the next web release. Apply it after `zella_hours_ranges`.

1. Before (read only), on 16 Dec 2026: `e45c1bba3ccbbe1776b94e8d72c39a92`:
   `select md5(pg_get_functiondef('public.zella_setup_save_operations(uuid,uuid,jsonb,jsonb)'::regprocedure));`
   Saved services the rules would refuse on their next save (16 Dec 2026: 0 of 4):
   `select count(*) from public.ai_agent_configs c, jsonb_array_elements(case when jsonb_typeof(c.knowledge_base->'services') = 'array' then c.knowledge_base->'services' else '[]' end) e where coalesce(btrim(e->>'name'), '') = '' or length(btrim(e->>'name')) > 120 or length(coalesce(e->>'description', '')) > 600 or length(coalesce(e->>'price', '')) > 60 or length(coalesce(e->>'duration', '')) > 60;`
2. Apply `sql/zella_operations_save_rules.sql` at read committed. Verify: the first query gives
   `5c1837beb01f98945fcf9b46531abc66`. Record it in `sql/MANIFEST`, remove
   `docs/admin/deploy-order.d/202612161600-zella_operations_save_rules.txt`, refresh the fingerprint.
3. Deploy `owner-provision-business` (its own approval), and check the deployed version equals the reviewed source.
4. Rollback if needed: redeploy the previous `owner-provision-business`, then run
   `sql/rollback/zella_operations_save_rules_rollback.sql` (read committed): it restores the save exactly and drops the
   rule function; what was saved meanwhile stays. It refuses (`ROLLBACK_DRIFT`) if anything changed since.
