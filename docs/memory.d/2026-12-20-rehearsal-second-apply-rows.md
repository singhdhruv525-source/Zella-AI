# The release rehearsal's second-apply check was wrong for copies and clock times (20 Dec 2026)

- **The finding:** `tests/release_rehearsal/run.sh --keep-going` on main (202968a79) failed once. On the second apply
  after the rollback, `audit_logs_y2026m12` and `audit_logs_pre_partition` got 55 rows, not 51.
- **The cause: the check, not a migration.** `zella_partition_monthly_1` renames `audit_logs` to
  `audit_logs_pre_partition` and copies every row into the new monthly partitions. So these tables hold all of
  `audit_logs`. Between the two applies, 4 audit rows were added: the fake owner admin (SEED, before the rollbacks) and
  the audited rollbacks (`zella_pricing_v12`'s rollback writes one). `audit_logs` itself gained +1 on each apply, as
  expected. The rehearsal compared each new table's whole contents as if the apply had written every row. No pending
  file was changed.
- **A second finding was hidden behind the first:** the value check never ran. Once it did, it flagged
  `pricing_catalog_versions`. `zella_pricing_v12` sets `superseded_at = now()` and `published_at = now()`, so the second
  apply writes a different time. Nothing else differed (checked on the isolated copy).
- **The fix (rehearsal only):** `explained()` in `run.sh` accepts these two differences, only when they are exact, and
  prints each one as `EXPLAINED`:
  - **copy:** a table the apply made and the rollback dropped. Every extra row must be identical (md5 over the compared
    columns) to a row that appeared between the two applies.
  - **clock:** a table whose rows are the same once each timestamp inside that apply's own clock window is masked.
  - Anything else still fails, and a sequence's state is never explained.
- **Tests (local, isolated test database):** `tests/release_rehearsal/test.sh` cases 23b and 23c, with five new
  fixtures. The two passing cases (`reapply_copy`, `reapply_clock`) failed on the old `run.sh`. The three negative
  cases still fail as they should. The suite passes 160 of 160. The full rehearsal on the isolated copy of production
  passes: 33 checks, 0 failed, security suite 68 checks.
