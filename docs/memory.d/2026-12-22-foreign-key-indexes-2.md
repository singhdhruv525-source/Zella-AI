# Newer foreign keys get their indexes (22 Dec 2026)

- 24 foreign keys had no full index (`DB-15`). Built, **not applied**: `sql/zella_fk_indexes_2.sql` (23 indexes). Three of the 24
  need none. `sql/zella_review_brand_name.sql`, also not applied, fixes the last two functions that said "Zella" alone (`NN-12`).
- **When a partial index counts:** only when its whole condition is "one of the key's own columns is not null". A status or another
  column doesn't count. `tests/db_index_brand_fixes/unindexed.sql` is that check, and the suite asks Postgres's planner too.
- **One index can serve two keys:** (`column`, `business_id`) serves the key on the column and the one on both.
- **Lesson:** a file that adds a foreign key adds its index in the same file. Run the suite with `PENDING=1` to see every pending
  file's keys.
