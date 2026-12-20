# Card A2: apply sql/zella_plan_audit_member_reads.sql (#257, merged 9 Dec; D-72, TEN-9)

Needs: card 0 as expected. Approval covers this card only. No live switch changes.
File md5 `889e82cedf2b63fa11f10e225cfe9b9e`; rollback `sql/rollback/zella_plan_audit_member_reads_rollback.sql`
md5 `a4350716384f11c46772a47c4b4415d5`. Escape scan: 0 `\u`, 0 non-ASCII. Schema change lock; sets its own
`lock_timeout = 2s` on `audit_logs`.

## What changes, in plain words
Inside a business, staff and viewers stop seeing billing rows in the activity history, and nobody in a business sees
the "plan saved" rows (which hold prices, costs and margins). On the admin side nothing changes in the database; the
team screen's security log also leaves out plan save rows. No row is changed or deleted.

**Changes what signed-in business users see** (owner decision of 4 Dec 2026): staff and viewers lose billing activity
rows. No calls, texts, emails or payments change.

## Pre-check (read only)
- `zella_security_log(uuid,integer,timestamp with time zone)` md5 `7a694e75d6baed82cb8760f094db0419` (card 0 E).
- `select polname, polpermissive, md5(coalesce(pg_get_expr(polqual,polrelid),'')) from pg_policy where polrelid='public.audit_logs'::regclass order by 1;`
  expected exactly: `business members can view audit logs | t | 3ecf896c75b3201a2018ca35e5667f76` and
  `zella_mfa_required | f | 14343dacf418f944467bdc25461d02ec` (isolated copy's values; production's must match or the
  file refuses VERSION_MISMATCH and changes nothing).
- `select relrowsecurity from pg_class where oid='public.audit_logs'::regclass;` = t.
- `select count(*) from public.zella_function_archive where migration='zella_plan_audit_member_reads';` = 0.
- Busy check (card 0 G) = 0.

## Apply
`apply_migration`, name `zella_plan_audit_member_reads`, exact file text. If it stops with "canceling statement due to
lock timeout", nothing changed: run it again a minute later.

## Post-check (read only)
- Policies: four rows; `zella_audit_hide_plan_saves | f | 11e1e112d29a2866cb9ef986748e329c` (`(action <> 'billing.plan_saved'::text)`),
  `zella_audit_billing_roles | f | b1b5e9c5d635d4820376182bb4cbec87`, the two from before unchanged.
- `zella_security_log` md5 `ac7e2be9c71daec569586269d39a92d3`, grants as before.
- Archive: one row, signature `public.zella_security_log(uuid,integer,timestamp with time zone)`, definition_md5 `7a694e75…`.

## Rollback (owner approval)
`sql/rollback/zella_plan_audit_member_reads_rollback.sql` (drops both policies, puts the security log back exactly;
refuses on drift). Rolling back reopens the exposure.

## Edge function
Its second step, deploying `owner-provision-business`, is **not** part of this card: main's version also calls
functions from many unapplied files (BLOCKED). DEPLOY_ORDER says the two steps don't depend on each other.

## Risk to live calls / locks
None for calls. It takes ACCESS EXCLUSIVE on `audit_logs` for milliseconds; a held lock (even a long read) makes it give
up after 2 s with nothing changed (tested both).

## What the owner should know
A privacy fix you approved on 4 Dec. Staff and viewers will no longer see billing history rows; owners, admins and
managers still do. Undo is exact.

## Evidence (isolated Postgres 16, 9 Dec pm)
Alone: apply 38 ms, second run unchanged, rollback exact, re-apply identical. Lock test: refused cleanly after 2.0 s
under a held read lock and under a held write lock. Release rehearsal: 4 PASS. Suite `tests/plan_audit_access/run.sh`:
ALL PASSED (23 checks).
