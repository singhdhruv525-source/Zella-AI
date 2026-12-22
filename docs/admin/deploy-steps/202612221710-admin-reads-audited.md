# Zella Voice staff reading one business's data leaves an audit entry (audit F-19; 22 Dec 2026): deploy steps

Built, not applied: `sql/zella_admin_reads_audited.sql` (rollback `sql/rollback/zella_admin_reads_audited_rollback.sql`). It needs the owner's approval of that exact step
(NN-4). It switches nothing on and sends nothing.

1. **Rehearse** with `tests/release_rehearsal/run.sh --keep-going`, then **apply the file**.
2. **Check after applying** (read only): open one business's Calls tab, then `select count(*) from public.audit_logs where action = 'platform.business_data_viewed'` (1 more; a second look the same day adds none).
3. **Rollback** (only if needed), with `sql/rollback/run.sh`: exact; entries already written stay.
