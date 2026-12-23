# Price list v12 refused in production: sort order of text (21 Dec 2026)

- **What happened:** production refused `sql/zella_pricing_v12.sql` with `VERSION_MISMATCH: the v11 rows are not the
  ones this file was written against`. Nothing changed. The v11 rows were the right ones: all 40 `pricing_addons` rows
  had the same per-row md5 in production and in the test copy, but the aggregate differed.
- **Why:** the guard's content text sorted rows with `order by <text>` and no `collate`. Production's database sorts
  text with an ICU-like collation; the isolated test server sorts with `C` (byte order). The md5 constants were
  computed under `C`, so every test passed and production refused.
- **The fix:** the file and its rollback sort with `collate "C"`. The md5 constants stay; no function changed (only
  the `pg_temp` helper). The two text sorts in `zella_callback_customer_backfill` (a skipped file) got `collate "C"`
  too. The other pending files' md5 guards hash function definitions, which don't depend on sort order.
- **The test that catches it now:** `ZPG_COLLATION=icu:und` (`sql/baseline/restore.sh`, `tests/lib/build_live.sh`,
  `tests/release_rehearsal/run.sh`, `tests/pricing_v12/run.sh`) builds the isolated copy with ICU's root collation.
  Under it, the file before the fix refuses with production's exact error, and the fixed file passes its suite.
- **Lesson:** a guard that hashes rows or catalog text with an `order by` on text needs `collate "C"`. Run the release
  rehearsal under `ZPG_COLLATION=icu:und` as well as the default before a release.
