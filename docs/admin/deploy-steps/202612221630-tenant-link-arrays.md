# Lists of ids and newer links stay in one business (audit F-10 (in part); 22 Dec 2026): deploy steps

Built, not applied: `sql/zella_tenant_link_arrays.sql` (rollback `sql/rollback/zella_tenant_link_arrays_rollback.sql`). It needs the owner's approval of that exact step
(NN-4). It switches nothing on and sends nothing.

1. **Rehearse** with `tests/release_rehearsal/run.sh --keep-going`, then **apply the file**, after `zella_tenant_writer_links`.
2. **Check after applying** (read only): `select count(*) from pg_trigger where tgname = 'zz_tenant_arrays'` (3).
3. **Rollback** (only if needed), with `sql/rollback/run.sh`: exact.
