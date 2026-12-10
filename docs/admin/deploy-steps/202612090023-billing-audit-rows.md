## Billing audit rows (pull request #257, replacing #211)

**Done, 9 Dec 2026 pm (owner's approval, card A2; migration log 20261209103428).** Step 1 is applied: both policies
as below (`f`), `zella_security_log` `ac7e2be9…` with its grants unchanged, one archive row (`7a694e75…`). Step 2, the
`owner-provision-business` deploy, is not done (it needs other unapplied files).

`sql/zella_plan_audit_member_reads.sql` was built, and the `owner-provision-business` change is not
deployed. Owner decisions of 4 Dec 2026: on the admin pages only a Zella Voice owner (the owner or the
partner, D-80) sees plan save rows (D-72);
inside a business, staff and viewers see no billing row. Each step needs the owner's approval on its own, with a backup
before and proof after (`NN-4`, `DEC-1`). The two steps don't depend on each other.

1. Apply `sql/zella_plan_audit_member_reads.sql` (two row security policies, and the team screen's security log
   `zella_security_log` leaves out plan save rows too; no data change). Verify:
   `select polname, pg_get_expr(polqual, polrelid), polpermissive from pg_policy where polrelid = 'public.audit_logs'::regclass and polname like 'zella_audit_%';`
   returns `zella_audit_hide_plan_saves` with `(action <> 'billing.plan_saved'::text)` and `zella_audit_billing_roles`
   with the `starts_with` and `zella_has_role` expression, both `f`; and
   `select md5(pg_get_functiondef('public.zella_security_log(uuid,integer,timestamp with time zone)'::regprocedure));`
   returns `ac7e2be9c71daec569586269d39a92d3`. The file and its rollback wait at most 2 seconds for the ACCESS EXCLUSIVE
   lock on `audit_logs` (`lock_timeout`): a lock held elsewhere stops them with nothing changed; run them again.
2. Deploy `owner-provision-business`. Verify with a harmless read: signed in as an admin who isn't a Zella Voice
   owner, Audit logs filtered to the action `billing.plan_saved` shows no rows; as a Zella Voice owner it shows them.
3. Rollback if needed: `sql/rollback/run.sh sql/rollback/zella_plan_audit_member_reads_rollback.sql`, connected through PGHOST, PGPORT, PGUSER and PGDATABASE (or `-h`, `-p`, `-U`, `-d` after the file; reopens the
   exposure and puts production's security log back exactly), and redeploy the previous `owner-provision-business`. It
   refuses, changing nothing, with `ROLLBACK_DRIFT` if either policy or the security log changed since or the security
   log is gone, if the archived text isn't production's (stored md5 and text md5 both `7a694e75`; checked whenever the row is there,
   even when the security log is already production's), or if an archive row
   under this file's name belongs to another function (that row is kept); and with `ROLLBACK_ARCHIVE_MISSING` if the
   security log is this file's version but its archive row is gone. It deletes only its own archive row. The file
   itself refuses an archive row under its name for another function.

Its place in the deploy order (`docs/admin/deploy-order.d/`): at the end (it needs only production).
