## A callback belongs to the right customer (owner-approved fix, 6 Dec 2026; D-128)

**Done, 7 Dec 2026 (owner's approval, card 725-2; after #678, D-256; migration log 20261207183111).** Step 1: #678 was
applied first; the pre-check matched (`zella_create_callback` `f9221c13`, `zella_ai_voice` `fa8c1422`, 0 callbacks, 0
calls in progress); the file had no `\u` escapes. Step 2 ran and verified: `callbacks_one_live_customer_idx` in place of
`callbacks_one_live_idx`, `zella_create_callback` `da0bf254`, `zella_ai_voice` `cf2dacc9`, the trigger enabled, grants
unchanged. Step 3 (rollback) not run. Step 4 (the backfill) **skipped** under D-257: production had 0 callbacks at
18:31:51 UTC. #235 and `sql/zella_emergency_alert_email.sql` are to be rebuilt in follow-up pull requests on top of #678 and #725;
their version guards must expect the definitions this step left (see "One tool policy" above; D-256, D-258). On production the file's guards passed (it applied), and the new index's printed text matched the string the file
and its rollback compare against (`fa5a7602`).
**What an operator does now: nothing for steps 2 and 4.** Step 2 (the apply) is kept below as the record, not as an
instruction; step 4 (the backfill) was skipped under D-257 and is not to be run. Step 1's "Now" note, step 3 (the
rollback, its own approval) and step 5 still apply.

`sql/zella_callback_customer.sql` changes no row when applied; afterwards its trigger
`zella_callback_combine` combines two live callbacks of one customer when a customer merge or the end-of-call link
would make them collide. Each step needs the owner's approval (`NN-4`).

1. Order. **Now (since the 7 Dec 2026 apply, D-256, D-258):** this file is applied, and the files that change the same
   functions go on top of it: `sql/zella_contact_window.sql` (#731), `sql/zella_tool_policy_shared.sql` (#733) and
   `sql/zella_emergency_alert_email.sql` (#734) were rebuilt to accept the definitions it left (`zella_create_callback`
   `da0bf254`, `zella_ai_voice` `cf2dacc9`; see the note above and each file's section). Contact window's
   `zella_create_callback` `da0bf254` becomes `3a3e563f`, and this file's rollback refuses while contact window sits on
   top. **As planned before the apply (overtaken):** this file was to come after `sql/zella_contact_window.sql`,
   `sql/zella_tool_policy_shared.sql` (#235), `sql/zella_emergency_alert_email.sql` and
   `sql/zella_message_caller_match.sql` (#678), for whichever of them went in; it accepts their versions of
   `zella_create_callback` and `zella_ai_voice`, and their versions from before the rebuilds refuse with
   `VERSION_MISMATCH` if they come later (tested). **#678 is required first:** without it, `zella_ai_voice`'s message
   path still picks a customer from a number the caller says, so this file refuses (`VERSION_MISMATCH`, tested;
   CodeAnt P1 on #725).
   **Postgres 17 check: overtaken by the 7 Dec 2026 apply.** The guards and the index text (`fa5a7602`) passed on
   production when the file applied, so the check below is no longer needed for this file. As written before: the guards compare exact text built
   on the isolated Postgres 16: the new index's `pg_get_indexdef` (`NULLS NOT DISTINCT`) and the functions' md5s.
   Production runs 17. If 17 prints any of them differently, the file refuses (`VERSION_MISMATCH`, safe, but it blocks
   the deploy). Apply it once on an isolated Postgres 17 copy (never production); if a string differs, add 17's to the
   guard in a reviewed change. Open PRs that change the same functions (#278, #292): the guards list
   main's versions only (conduct 20); whichever of them and this PR merges later adds the others' versions to its own
   guard, in that PR (owner, 6 Dec 2026).
   **#678 (merged first, so this file does it):** #678's message path undoes any merge into a callback with no customer
   (`v_cust is null and cb.created_at <> now()`). This file lets that check keep exactly the owner's case: the existing
   callback is `not contact_unverified` and this call's caller ID is the number (the same unknown caller ID), compared
   null-safely so a withheld caller ID keeps the check strict. Tested:
   two messages from one unknown caller ID, in two transactions, make one callback with the second message. With this
   file applied, #678's cases 16 and 16b change as the owner decided: the earlier callback keeps its words, and the new
   lead (16) or the said number (16b) gets a callback of its own instead of none.
   **Viewers (`TEN-9`):** the viewer fix for Add callback ships with `sql/zella_callback_scheduling_edit.sql` (main's,
   built), not this file (one implementation, `ARC-7`; main, 6 Dec 2026). This file doesn't touch
   `zella_staff_create_callback` or `zella_call_schedule_callback`, so the two apply in either order (tested).
2. **Done 7 Dec 2026 (card 725-2); the record, not to run now.** Apply it at a quiet hour (read committed; it takes the schema change lock; building the new index blocks callback
   writes, the receptionist's included, until it finishes, so the voice path waits: `SCL-4`). Check the size first,
   read only: `select count(*) from public.callbacks;`.
   Verify: `select indexrelid::regclass from pg_index where indrelid = 'public.callbacks'::regclass and indisunique;`
   lists `callbacks_one_live_customer_idx`, not `callbacks_one_live_idx`.
3. Rollback if needed: `sql/rollback/run.sh sql/rollback/zella_callback_customer_rollback.sql`, connected through PGHOST, PGPORT, PGUSER and PGDATABASE (or `-h`, `-p`, `-U`, `-d` after the file). It refuses with
   `CALLBACKS_SPLIT` while two customers have live callbacks on one number and reason (the old index can't hold them):
   a person closes or merges one first. It refuses with `ROLLBACK_DRIFT` if either function changed since.
4. **Skipped 7 Dec 2026 under D-257 (production had 0 callbacks); the record, not to run now.** The one-time backfill (owner decision, 6 Dec 2026; a data change, `DB-5`): only with the owner's approval at deploy,
   right after step 2 in the same quiet-hour window (it builds a unique index on callbacks (business_id, id), which
   blocks callback writes until it finishes), and after a backup of the rows it touches (the read-only query in the
   file's header).
   Apply `sql/zella_callback_customer_backfill.sql` (read committed; the schema change lock; it holds callback writes
   while it marks). It marks `contact_unverified` on live callbacks with no customer whose number isn't their own call's
   caller ID (a number the caller only said, no call, or another business's call; made before the fix), and records each one
   (with its business) in
   `zella_callback_unverified_backfill`, which it lists in the failed payment stop's `payment_stop_tables` as not guarded
   (it applies before or after #676's `sql/zella_payment_stop_writes.sql`; tested both ways). Nothing else changes. Verify: `select count(*) from
   public.zella_callback_unverified_backfill;` equals the backup's row count. Rollback: run
   `sql/rollback/zella_callback_customer_backfill_rollback.sql` before step 3's rollback (that one refuses while the
   record exists); it turns back exactly the recorded rows, and refuses with `BACKFILL_CONFLICT` if one would then share
   its number and reason with another live callback of an unknown caller.
5. Never re-run the pre-baseline bootstrap files `sql/zella_run_all.sql` or `sql/zella_workflows.sql` after this file:
   they would bring the old index back, and a second customer's callback on a shared number would fail. If it happens,
   running this file again drops the old index (tested).

Tests: `tests/callback_customer/run.sh` (isolated Postgres only).
