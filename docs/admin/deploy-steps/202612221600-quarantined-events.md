# Provider events that map to no business, or to two, are kept and alerted (audit F-11; 22 Dec 2026): deploy steps

Built, not applied: `sql/zella_quarantined_events.sql` (rollback `sql/rollback/zella_quarantined_events_rollback.sql`). It needs the owner's approval of that exact step
(NN-4). It switches nothing on and sends nothing. It schedules one daily job, `zella_quarantine_sweep` (4:29), that deletes kept events
older than 90 days unless their business is on a legal hold.

1. **Rehearse** with `tests/release_rehearsal/run.sh --keep-going`, then **apply the file**.
2. **Check after applying** (read only): `select count(*) from public.quarantined_events` (0 on a quiet day) and `select relrowsecurity from pg_class where relname = 'quarantined_events'` (true).
3. **Rollback** (only if needed), with `sql/rollback/run.sh`: refuses with `QUARANTINE_NOT_EMPTY` while the table holds events, and with `IN_USE` until the text binding is rolled back.
