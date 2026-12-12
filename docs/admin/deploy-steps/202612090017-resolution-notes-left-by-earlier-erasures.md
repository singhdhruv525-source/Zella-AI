## Resolution notes left by earlier erasures (branch `claude/erased-notes-cleanup`, 4 Dec 2026)

Built, not applied. Each step needs the owner's approval on its own, with a backup before and proof after (`NN-4`,
`DEC-1`). Owner approved building it on 4 Dec 2026.

1. `sql/zella_erase_customer_resolution_note.sql` (PR #215, merged; built, not applied): future erasures scrub
   `customer_requests.resolution_note`.
2. `sql/zella_erased_notes_cleanup.sql`: the owner only dry run and clean up for customers erased before step 1. It
   refuses to run until step 1 is applied (`VERSION_MISMATCH`); it works with or without
   `sql/zella_customer_erasure_hold.sql` (PR #223, merged on 4 Dec 2026; built, not applied). Applying it changes no
   data.
3. A separate owner action, not a deploy: signed in as a Zella Voice owner, run
   `zella_admin_erased_notes_dry_run()`, take the backup of the affected column written in the file's header (it holds
   the notes, so it goes only to the owner's encrypted backup store), then run
   `zella_admin_erased_notes_clear('<the confirmation the dry run gave>')`. Clearing **cannot be undone** except from
   that backup.
   - Before clearing, check the backup against the dry run: every row's `confirmation` column equals the dry run's
     confirmation, and the number of rows equals its total. The confirmation is a hash of exactly which requests are
     cleared and the words in each, and can be recomputed from the file alone (the header says how). If they differ,
     run a new dry run and a new backup.
   - The clean up refuses (`CONFIRM_MISMATCH`) if any of those rows or words changed after the dry run, so it never
     clears a note that is not in the backup.

Rollback, newest first:

1. `sql/rollback/zella_erased_notes_cleanup_rollback.sql` (drops the four functions only; cleared notes stay cleared).
2. Only if `sql/zella_customer_erasure_hold.sql` (PR #223, merged on 4 Dec 2026) has been applied to production:
   `sql/rollback/zella_customer_erasure_hold_rollback.sql` first. #215's rollback accepts only #215's version of
   `zella_erase_customer` and stops with `ROLLBACK_DRIFT` (changing nothing) while #223 is on top of it. If #223's file
   is not applied, skip this step.
3. `sql/rollback/zella_erase_customer_resolution_note_rollback.sql` (#215), if needed.
