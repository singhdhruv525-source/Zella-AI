# Deploy steps: erasing a customer clears the call details too (`sql/zella_erase_customer_call_metadata.sql`)

Built, not applied. Each step needs the owner's approval of that step (NN-3, NN-4).

1. Rehearse: `tests/release_rehearsal/run.sh --keep-going`.
2. Apply at read committed. `sql/zella_staff_own_work.sql` (#255), which it follows, is applied (23 Dec 2026). It changes eight functions, adds two and refuses any other
   version (`VERSION_MISMATCH`), changing nothing. Staff own work refuses this file's version, so it can't go after it.
   **#728 (`sql/zella_merge_keeps_opt_out.sql`) goes before it.** This file takes `zella_erase_customer` as production has it or
   as #728 leaves it, keeps #728's lock, and rolls back to whichever it met. #728 refuses this file's version
   (`VERSION_MISMATCH`, nothing changed), and this file can't be rolled back once a customer was erased: so if it ever went
   first, #728 would need the pair `a278daab` to `e41f3d8b` added before it could be applied.
3. Only then publish the regenerated Call Results workflow, once #951 (`sql/zella_send_unknown.sql`) is applied too: this
   file is the last that changes two functions it calls (`zella_record_call_result` and `zella_record_call_status`).
   Without #951 no workflow changes, and there is nothing to publish.

Rollback: `sql/rollback/zella_erase_customer_call_metadata_rollback.sql`, before the rollback of `zella_staff_own_work`. It
refuses (`ROLLBACK_BLOCKED`) while any erased call or customer exists: roll forward instead.
