## Step 3's Texting registration details (owner, 14 Dec 2026, D-303)

Not run. Each step needs the owner's approval of that exact step (`NN-4`, `DEC-1`). Never through the Supabase MCP.
Nothing is sent to Telnyx: the Zella Voice team submits approved registrations by hand until part 2 and its switch.

1. Apply `sql/zella_texting_details.sql` at read committed. Verify (read only):
   `select relrowsecurity, has_table_privilege('authenticated', 'public.texting_registration_details', 'select') from pg_class where oid = 'public.texting_registration_details'::regclass;`
   gives `t, f`. Record it in `sql/MANIFEST`, remove `docs/admin/deploy-order.d/202612142300-zella_texting_details.txt`,
   refresh `sql/live/production.fingerprint` read only.
2. Deploy `owner-provision-business` (its own approval), and check the deployed version equals the reviewed source.
3. Rollback if needed: redeploy the previous `owner-provision-business`, then run
   `sql/rollback/zella_texting_details_rollback.sql`. It refuses (`DETAILS_KEPT`) while any business has details saved.
