=== #721
2026-12-05T19:22:32Z

- **[P2] Show the live-switch branch before the provider call** — `docs/ARCHITECTURE.md:597`  
  The sequence diagram unconditionally shows n8n sending to the provider, with “dry run when the switch is off” only as a parenthetical. That suggests a provider call can still happen with the switch off, contrary to §8.2’s `dry_run` state. Show separate paths: when off, record the dry run and complete without contacting the provider; when on, send and await the provider result.

- **[P2] Keep caller routing open for payment failures** — `docs/ARCHITECTURE.md:2771`  
  The diagram says calls go to the fallback number when service is stopped, but REQ-BIL-33 immediately below leaves what callers hear while service is stopped open for build, including whether calls go to the fallback or go unanswered. Remove the fallback claim or mark routing as undecided until that decision is made.


=== #676
2026-12-05T19:18:30Z

## Findings

- **[P1] Refuse to roll back the guard while the stop switch is on** — `sql/rollback/zella_payment_stop_writes_rollback.sql:13`  
  This rollback takes only the schema-change lock; it neither checks `payment_stop_live` nor takes the switch’s lock. If run while the switch is on, it removes the write guard but leaves the switch enabled, so members can write to stopped businesses while the system still reports enforcement as active. Require the switch to be off under the same lock used by switch changes before dropping the guard. The test switches it off before rollback, so this case is not covered.

- **[P2] Don’t expect enforced write attempts to persist in the event counter** — `sql/zella_payment_stop_writes.sql:305-307`  
  The trigger calls `zella_payment_stop_note` and then raises `PAYMENT_REQUIRED`. That exception rolls back the transaction, including the event-counter update, so refused writes won’t appear in `payment_stop_events` as stopped writes. If stopped writes are meant to be counted, record them through a mechanism that survives the rejected transaction; otherwise, clarify that the counter only records dry runs.

- **[P2] Validate existing triggers instead of silently skipping them** — `sql/zella_payment_stop_writes.sql:329-332`  
  The apply loop skips any trigger with this name, even if it is disabled or points to a different function. A rerun can therefore succeed while one or more tables lack an effective guard. Verify the existing trigger’s function, enabled state, and events—or fail with `VERSION_MISMATCH`—before treating it as installed.


