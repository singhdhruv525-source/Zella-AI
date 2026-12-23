| File | What it does | Changes tables? |
| --- | --- | --- |
| `zella_review_brand_name.sql` | **Built, not applied.** 22 Dec 2026 (NN-12): the notices of `zella_review_ingest` (`6a30e27a` to `68a20cbc`) and `zella_review_post_result` (`1d925f2b` to `03f2987b`) say "Zella Voice", never "Zella" alone; the last two functions that did. Archived; exact rollback. Tests `tests/db_index_brand_fixes/run.sh` | No |
