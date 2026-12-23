# Deletes that don't depend on key numbers (23 Dec 2026)

One file, `sql/zella_fk_delete_order.sql`, with the owner's approval (NN-4). No data, permission or function changes, and no app or edge function
deploy goes with it. Apply it after the other pending files: it covers every link that exists when it runs.

1. Pick a quiet moment. It holds about 100 tables at once: it waits at most 3 seconds for any of them and 20 seconds in all, then nothing has
   changed: run it again. On the isolated copy, with empty tables, it takes about a quarter of a second. If `calls`, `sms_messages` or
   `conversation_messages` have grown past about a million rows, ask first: each key reads its table once.
2. Before (a read): `tests/fk_delete_order/order.sql` gives how many keys are in the wrong order (2 on 23 Dec 2026).
3. Apply the file at read committed.
4. Check (reads): `tests/fk_delete_order/depends.sql` answers no rows, and
   `select count(*) from pg_constraint where obj_description(oid, 'pg_constraint') like 'Same delete rule as %'` is 120.
5. Record it: the row to `docs/SCHEMA_STATUS.md`, the name to `sql/MANIFEST`, and production's fingerprint captured again.

Rollback: `sql/rollback/zella_fk_delete_order_rollback.sql` (exact). It brings the fault back, so run `order.sql` after it.
