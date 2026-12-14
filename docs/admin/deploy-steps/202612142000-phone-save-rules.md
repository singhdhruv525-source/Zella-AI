## Create Business step 3 checks its phone choices (owner, 14 Dec 2026, D-300)

Not run. Each step needs the owner's approval of that exact step (`NN-4`, `DEC-1`). Never through the Supabase MCP.

`sql/zella_phone_save_rules.sql` makes `zella_setup_save_integrations` refuse step 3 choices the screen never offers,
numbers outside the US, a fallback that is the forwarded line, and forwarding without the business's number. No row is
written. `owner-provision-business` puts the refusals in words; deploy it in the same window, after the database file.

1. Before (read only): saved choices the rule would refuse on their next save (0 on 14 Dec 2026):
   `select count(*) from public.businesses where jsonb_typeof(setup_data->'integrations') = 'object' and (coalesce(setup_data#>>'{integrations,phone,mode}','') not in ('new_number','call_forwarding') or coalesce(setup_data->'integrations'->>'fallback_number','') !~ '^(\+1[2-9][0-9]{2}[2-9][0-9]{6})?$' or coalesce(setup_data->'integrations'->>'transfer_number','') !~ '^(\+1[2-9][0-9]{2}[2-9][0-9]{6})?$');`
2. Apply at read committed. Verify:
   `select md5(pg_get_functiondef('public.zella_setup_save_integrations(uuid, uuid, jsonb, jsonb)'::regprocedure));`
   gives `2e8c418f68676b895e9e9cd1d2454524`. Then record it in `sql/MANIFEST`, remove
   `docs/admin/deploy-order.d/202612142000-zella_phone_save_rules.txt`, refresh `sql/live/production.fingerprint` read only.
3. Deploy `owner-provision-business` (its own approval), and check the deployed version equals the reviewed source.
4. Rollback if needed: run `sql/rollback/zella_phone_save_rules_rollback.sql`, which restores the save exactly. It
   refuses (`ROLLBACK_DRIFT`) if the save changed since.
