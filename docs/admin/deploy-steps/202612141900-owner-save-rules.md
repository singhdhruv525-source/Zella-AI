## Create Business step 2 checks the owner's email and phone (owner, 14 Dec 2026, D-299)

Not run. Each step needs the owner's approval of that exact step (`NN-4`, `DEC-1`). Never through the Supabase MCP.

`sql/zella_owner_save_rules.sql` makes `zella_setup_save_owner` refuse an owner email that isn't an email address and
an owner phone that isn't empty or a US number. No row is written; a phone saved before stays until someone changes it.
`owner-provision-business` puts the two refusals in words; deploy it in the same window, after the database file.

1. Before (read only): saved owner phones that the rule would refuse if they were changed to again:
   `select count(*) from public.businesses where coalesce(setup_data #>> '{owner,phone}', '') not in ('') and setup_data #>> '{owner,phone}' !~ '^\+1[2-9][0-9]{2}[2-9][0-9]{6}$';`
2. Apply at read committed. Verify:
   `select md5(pg_get_functiondef('public.zella_setup_save_owner(uuid, uuid, jsonb, jsonb)'::regprocedure));`
   gives `79b6850563a39bcdb7168b7f9ce2ed32`. Then record it in `sql/MANIFEST`, remove
   `docs/admin/deploy-order.d/202612141900-zella_owner_save_rules.txt`, refresh `sql/live/production.fingerprint` read only.
3. Deploy `owner-provision-business` (its own approval), and check the deployed version equals the reviewed source.
4. Rollback if needed: run `sql/rollback/zella_owner_save_rules_rollback.sql`, which restores the save exactly. It
   refuses (`ROLLBACK_DRIFT`) if the save changed since, and stops (`ROLLBACK_ARCHIVE_MISSING`, `ROLLBACK_ARCHIVE_CHANGED`)
   if the archived original is missing or its text was changed; nothing is undone in either case.
