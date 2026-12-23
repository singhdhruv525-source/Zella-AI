# Indexes for newer foreign keys, and the brand in two review notices (22 Dec 2026)

Two files, each with the owner's approval (NN-4), one at a time. The indexes
may go before or after any other pending file. The brand file goes after `zella_brand_name_full` (applied) and before
`zella_send_unknown`. No data changes and
nothing in the database waits for them. The brand file has the earlier key (12:25), so that it goes before `zella_send_unknown`, whose
steps publish the Review Replies workflow that calls both functions.

1. Apply `sql/zella_fk_indexes_2.sql` at read committed. It blocks writes to 14 small tables for milliseconds, never reads, and
   waits at most 3 seconds for a lock (then nothing has changed: run it again). If the tables have grown a lot since 22 Dec 2026,
   ask first.
2. Check: `tests/db_index_brand_fixes/unindexed.sql` (a read) answers no rows.
3. Apply `sql/zella_review_brand_name.sql` at read committed.
4. Check: the md5 of `pg_get_functiondef` is `68a20cbc260f8672091f7f826465579b` for `zella_review_ingest` and
   `03f2987bcf4586cc04b4775e10f5ce74` for `zella_review_post_result`.

Rollback: `sql/rollback/zella_fk_indexes_2_rollback.sql` and `sql/rollback/zella_review_brand_name_rollback.sql` (both exact).

Pull requests #267 and #270 replace the two functions. They were written for the versions before this file, so rebuild them on it.
