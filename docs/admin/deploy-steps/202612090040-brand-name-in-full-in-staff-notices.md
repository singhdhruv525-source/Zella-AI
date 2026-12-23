## Brand name in full in staff notices (BRD-1)

`sql/zella_brand_name_full.sql` is built, not applied. Database only; no workflow, edge function or web change goes
with it. Each step needs the owner's approval on its own, with a backup before and proof after (`NN-4`, `DEC-1`):

1. Order: if `sql/zella_transfer_numbers_us.sql`, `sql/zella_contact_window.sql` or `sql/zella_business_clock.sql` is
   going in soon, apply it first. This file accepts their versions, but their guards accept only production's, so
   after this file they would refuse (VERSION_MISMATCH, nothing changed) until rebuilt on this version.
2. Read only, before applying: the md5 of `pg_get_functiondef` for each of the 16 functions listed in the file must be
   one of the versions it accepts. Any other value: stop and report (the file refuses anyway).
3. Apply `sql/zella_brand_name_full.sql` (read committed; it takes the `zella_schema_change` lock). Verify: each
   function is at the result md5 the file records, and no function's code says "Zella" alone except the two left to
   open PRs #267 and #270.
4. Rollback if needed: `sql/rollback/run.sh sql/rollback/zella_brand_name_full_rollback.sql`, connected through PGHOST, PGPORT, PGUSER and PGDATABASE (or `-h`, `-p`, `-U`, `-d` after the file; refuses if a function
   changed since; restores every archived body exactly and removes the archive rows).
