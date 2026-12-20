# Card 725-3 (OWNER-ONLY, a data change, DB-5): sql/zella_callback_customer_backfill.sql

Needs: 725-2 done and verified, in the same quiet window.
What changes: marks contact_unverified on live callbacks with no customer whose number is not their own call's caller
ID, and records each in a new table zella_callback_unverified_backfill (plus a unique index on callbacks
(business_id, id) and a payment_stop_tables list in #676's shape, which production does not have yet).
Read-only count today: 0 rows would be marked (production has 0 callbacks).
Owner decision D-257: right before (after 725-2), re-run select count(*) from public.callbacks; read only.
- 0: SKIP this step. Nothing is run; I record "skipped, 0 callbacks" with the time.
- above 0: STOP and ask the owner. Nothing is run without a new approval.
New callbacks after 725-2 get the flag correctly, so the need cannot grow. If the owner later approves a run:
Risk: callbacks locked against writes (share row exclusive) while it marks; rehearsal 79 ms.
Backup first: the read-only query in the file header, rows saved to scratchpad/deploy/backup/725-3/ (count noted).
Command: Supabase apply_migration, name zella_callback_customer_backfill, exact file (md5 38706851cc6c8912f4154929c5b78090).
Verify: select count(*) from public.zella_callback_unverified_backfill; equals the backup count.
Rollback: sql/rollback/zella_callback_customer_backfill_rollback.sql (md5 3b6ba1a81b0678c5d1098a06deb6665a), before
  725-2's rollback. Rehearsed: twice, every callback row and the structure exactly as before.
