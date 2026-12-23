# Managers read settings, owners and admins change them (`sql/zella_permission_matrix.sql`)

Needs the owner's approval (`NN-4`). No row changes and nothing is switched. It works before or after the web app: until the web app
ships, a manager who presses Save is told their role can't change this.

1. Check, read only: `select md5(pg_get_functiondef('public.zella_set_automation(uuid,uuid,boolean,jsonb)'::regprocedure))` is
   `58fb028cdbe6ee462d5138dc3f3f24bd`. The file checks all 38 functions itself and changes nothing when one differs (`VERSION_MISMATCH`).
2. Apply `sql/zella_permission_matrix.sql` at read committed.
3. Check: the same query answers another value, and `select count(*) from public.zella_function_archive where migration =
   'zella_permission_matrix'` is 38.
4. Ship the web app.

Tell the business's managers first if any business is live: they lose the settings listed in the file.

Rollback: `sql/rollback/zella_permission_matrix_rollback.sql` (exact). A manager can then change those settings again.
