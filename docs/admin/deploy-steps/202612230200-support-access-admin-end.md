# Owners and admins can end support access (D-93): deploy steps

## End support access: owners and admins (owner decision D-93, 4 Dec 2026)

`sql/zella_support_access_admin_end.sql` lets an admin of the business end Zella Voice support access, not only an
owner (M14 "End it now"). Each step needs the owner's approval (`NN-4`):

1. Needs `sql/zella_email_must.sql`, then `sql/zella_support_access.sql`, applied first (both are on production).
2. Apply `sql/zella_support_access_admin_end.sql` (read committed; it takes the schema change lock). Verify:
   `select md5(pg_get_functiondef('public.zella_support_access_close(uuid,text)'::regprocedure));` is
   `ed4631f412fdd4d27f59a1334757fa34`, and `select md5(pg_get_functiondef('public.zella_support_access_list(uuid)'::regprocedure));`
   is `01c23ad6a731d8c30ace7c6def8d4502` (up to 51 open grants, open first, then the 50 newest).
3. Deploy the web app (the Support access card on Audit history).
4. Rollback if needed: the web app first, then `sql/rollback/zella_support_access_admin_end_rollback.sql` (exact; grants
   and audit rows are kept). Roll this file back before `sql/zella_support_access.sql`.
