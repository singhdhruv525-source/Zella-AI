# Zella Voice: deploy order and steps

How pending migrations and deploys reach production. Each step needs the owner's approval on its own, with a backup
before and proof after (`NN-4`, `DEC-1`).

- **The order** (machine readable): `docs/admin/deploy-order.d/`, one file per pending migration, assembled by
  `node scripts/deploy_order.mjs` (format: `docs/admin/deploy-order.d/README.md`). The release rehearsal reads it (`QA-5`).
- **The steps in words**: `docs/admin/deploy-steps/`, one file per change, read in file name order
  (`<YYYYMMDDHHMM>-<topic>.md`, the time being when its pull request added it). A reference to a section of this file
  by its heading (`DEPLOY_ORDER.md`, "Texting sender") is the step file with that heading. A pull request adds or
  changes its own step file, never this one, so open pull requests don't edit the same lines (owner, 9 Dec 2026).

## One schema change at a time (convention for every migration and rollback)

A migration or rollback that checks a definition and then replaces it starts, right after `begin`, by refusing to run
unless the transaction is read committed (`ISOLATION_REQUIRED`), then takes
`select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));` before its version check. Two such files
run at once then queue, and the second checks what the first committed, so nothing slips in between a check and its
change. The lock is held to the end of the transaction. First used by `sql/zella_callback_scheduling_edit.sql` (#238).

The lock orders transactions; it does not decide what the release should be. So one person owns each production change
from start to finish (`NN-4`): the same person runs the migration or its rollback, never both at once and never
alongside someone else's run of the same file, then checks the result (the file's VERIFY query and the function md5s)
and only then records it in `sql/MANIFEST` and `docs/SCHEMA_STATUS.md`. A rollback that ends with "already rolled
back, nothing to do" while an apply of the same file may still be running is not a result: wait for that run to end,
check the md5s again, and record what is there.
