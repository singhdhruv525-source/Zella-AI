## Create Business step 4 checks the receptionist's choices (owner, 14 Dec 2026, D-301)

Not run. Each step needs the owner's approval of that exact step (`NN-4`, `DEC-1`). Never through the Supabase MCP.

`sql/zella_receptionist_save_rules.sql` makes `zella_setup_save_receptionist` refuse a bad name, choices the screen
never offers, and "Reply to text messages" newly turned on. No row is written. `owner-provision-business` puts the
refusals in words and adds the greeting preview to `setup_load`; deploy it in the same window, after the database file.

1. Before (read only): saved receptionists the rule would refuse on their next save (0 on 14 Dec 2026; one has
   "Reply to text messages" and keeps it while it stays on):
   `select count(*) from public.ai_agent_configs where personality not in ('professional','friendly','warm','casual','premium');`
2. Apply at read committed. Verify:
   `select md5(pg_get_functiondef('public.zella_setup_save_receptionist(uuid, uuid, jsonb, jsonb)'::regprocedure));`
   gives `6149bb30edd2741db54425a83354cae9`. Then record it in `sql/MANIFEST`, remove
   `docs/admin/deploy-order.d/202612142100-zella_receptionist_save_rules.txt`, refresh `sql/live/production.fingerprint` read only.
3. Deploy `owner-provision-business` (its own approval), and check the deployed version equals the reviewed source.
4. Rollback if needed: run `sql/rollback/zella_receptionist_save_rules_rollback.sql`, which restores the save exactly.
   It refuses (`ROLLBACK_DRIFT`) if the save changed since.
