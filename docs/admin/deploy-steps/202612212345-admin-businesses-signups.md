# The admin Businesses list and self signups (D-348 layout; ARCHITECTURE §10.21.16; 21 Dec 2026): deploy steps

Built, not applied: `sql/zella_admin_businesses_signups.sql` (rollback
`sql/rollback/zella_admin_businesses_signups_rollback.sql`; order
`docs/admin/deploy-order.d/202612212345-zella_admin_businesses_signups.txt`, after `zella_self_signup`). Each step needs
the owner's approval of that step (NN-4):

1. **Rehearse** with `tests/release_rehearsal/run.sh --keep-going`, then **apply the file** (it needs
   `businesses.origin` and `signup_applications` from `zella_self_signup`). It replaces the Businesses list function
   (the 9 Dec 2026 version is archived first) and adds one small helper. No table or data changes.
2. **What changes on screen:** All businesses leaves out a business still signing up (it is under Businesses, Signups)
   and shows a "Came from" column. While `self_signup_live` is off there are no self signups, so the list shows the
   same businesses as today, each "Created by Zella Voice".
3. **Check after applying** (read only): `select md5(pg_get_functiondef('public.zella_admin_businesses_page(jsonb)'::regprocedure))`
   is this file's version (in its header guard); the Businesses page loads and its total is unchanged.
4. **Rollback** (only if needed): brings the 9 Dec 2026 list back exactly; refuses if either function changed since.
