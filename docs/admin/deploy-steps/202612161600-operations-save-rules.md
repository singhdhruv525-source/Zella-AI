## Hours and services rules in the database (owner, 16 Dec 2026, layout B)

Not run. Each step needs the owner's approval of that exact step (`NN-4`, `DEC-1`). Never through the Supabase MCP.

`sql/zella_operations_save_rules.sql` checks the Hours and services step's services (a name, at most 100, no two with
the same name, length limits), each time range (closes after it opens), the short description (up to 3000 characters)
and the booking choices (only the step's own, each a number) in the database. `owner-provision-business` stops cutting long text and dropping extra
services, puts the refusals in words and names the refused service; deploy it in the same window, after the database
file. The web app's new step goes with the next web release. Apply it after `zella_hours_ranges`.

1. Before (read only), on 16 Dec 2026: `e45c1bba3ccbbe1776b94e8d72c39a92`:
   `select md5(pg_get_functiondef('public.zella_setup_save_operations(uuid,uuid,jsonb,jsonb)'::regprocedure));`
   Receptionists whose saved services the rules would refuse on their next save (over 100 services, a service the
   rule refuses, or two with the same name; 16 Dec 2026: 0 of 2 with a services list):
   `select count(*) filter (where bad), count(*) from (select jsonb_array_length(c.knowledge_base->'services') > 100 or exists (select 1 from jsonb_array_elements(c.knowledge_base->'services') e where jsonb_typeof(e) <> 'object' or coalesce(btrim(e->>'name', E' \t\n\r\f\x0b'), '') = '' or length(btrim(e->>'name', E' \t\n\r\f\x0b')) > 120 or length(coalesce(e->>'description', '')) > 600 or length(coalesce(e->>'price', '')) > 60 or length(coalesce(e->>'duration', '')) > 60) or (select count(*) <> count(distinct lower(btrim(e->>'name', E' \t\n\r\f\x0b'))) from jsonb_array_elements(c.knowledge_base->'services') e) as bad from public.ai_agent_configs c where jsonb_typeof(c.knowledge_base->'services') = 'array') x;`
   Saved booking choices (16 Dec 2026: none saved; any found must each be one of the step's choices, as the file's
   BOOKING_INVALID lists them):
   `select id, setup_data #> '{operations,booking}' from public.businesses where jsonb_typeof(setup_data #> '{operations,booking}') = 'object';`
   If either finds one, fix it with the business before applying, or its next Hours and services save is refused.
2. Apply `sql/zella_operations_save_rules.sql` at read committed. Verify: the first query gives
   `8190a660a6b95b4ec9f16a13afd08384`. Record it in `sql/MANIFEST`, remove
   `docs/admin/deploy-order.d/202612161600-zella_operations_save_rules.txt`, refresh the fingerprint.
3. Deploy `owner-provision-business` (its own approval), and check the deployed version equals the reviewed source.
4. Rollback if needed: redeploy the previous `owner-provision-business`, then run
   `sql/rollback/zella_operations_save_rules_rollback.sql` (read committed): it restores the save exactly and drops the
   rule function; what was saved meanwhile stays. It refuses (`ROLLBACK_DRIFT`) if anything changed since.
