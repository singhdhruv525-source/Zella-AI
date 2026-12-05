## What and why

The files of a whole business export sit in the private `business-exports` bucket under `<job id>/`. When an export expired after 7 days, failed, or was ended by a customer erasure (#692), its download links stopped, but nothing deleted the files. They stayed forever, with every customer's data in them. That breaks PRV-4 and D-139.

This PR is stacked on #698.

## Change

The work follows the queue pattern of ARC-4 and `provider_deletions`: the database decides, the worker deletes and reports.

`sql/zella_export_file_purge.sql` adds:
- **`export_file_purges`**: one queue row per export whose files must go. It is server only: row security on, no policies, no grants to `anon` or `authenticated`.
- **`export_file_purge_live`**: a platform setting, added **off** (ARC-8, NN-3). While it is off, nothing is queued or handed out; the claim only reports how many exports are due.
- **`zella_export_files_purge_claim(limit)`** (server only). It:
  - marks ready exports that are past their end as expired;
  - queues every expired or failed export;
  - hands out at most `limit` due items (1 to 50), oldest first, with `SKIP LOCKED`;
  - gives each item a claim token and the exact paths to delete: that export's own objects in `business-exports`, at most 1000 per item;
  - never hands out a ready export, one being made, or one of a business on a legal hold (PRV-4).
- **`zella_export_files_purge_result(job, token, ok, error)`** (server only). It needs the right claim token.
  - The database checks storage itself: no file left means done, audited as `export.files_deleted` with no paths. Files left means the export is queued again for the next batch.
  - A failure is retried after 5 minutes, doubling up to a day. After 10 tries it stops and raises a platform alert.

The worker is `web/supabase/functions/business-export/purge.ts`, run by `index.ts` after the export step, on the existing timed job (which is off):
- it deletes only the paths it was handed, with one Storage bulk delete per export;
- it never deletes a path outside the export it was handed out for;
- it reports every export.

**Known gap:** an export restarted by an erasure (#692) can leave stale table parts beyond its new page count. They are deleted with the rest of the export's files when that export ends.

**Deploy:** the database first, then the edge function, each with the owner's approval (NN-4). The switch stays off until the owner turns it on. The rollback is refused while the switch is on.

## Tests

- `tests/export_file_purge/run.sh` (isolated Postgres): **10 passed, 0 failed**.
  - Without the file the flow fails.
  - With the switch off, nothing changes.
  - With it on:
    - the batch limit holds;
    - exactly the expired, failed, past-end and other business's expired exports are handed out;
    - ready exports and the one on legal hold are not;
    - every path is inside its own export;
    - a same-named file in another bucket is never touched;
    - a wrong token changes nothing;
    - "done" with a file left is queued again;
    - done is audited once, with no paths;
    - a failure waits before the retry, and after 10 there is an alert and no more tries;
    - the other business's files stay until its own item;
    - `anon` and `authenticated` can't use the queue, and `service_role` can.
  - The file applies twice. The rollback is refused while the switch is on, then removes everything twice. The guards refuse another definition and any isolation level other than read committed.
- `business-export` deno tests: **14 passed, 0 failed**. The 7 new purge tests cover:
  - off;
  - exact paths;
  - no files;
  - a path outside the export;
  - a storage failure;
  - a claim failure;
  - the handler sending the bucket's bulk delete with the server key.

  The existing handler test now also expects the `purge` result in the response.
- `web/supabase/functions/check.sh`: business-export ok.

Rules: PRV-4, PRV-5, ARC-4, ARC-8, SCL-2, AUT-2, AUT-5, TEN-1, SEC-7, DB-1 to DB-4, DB-13, QA-1 to QA-3. Owner decision: D-139.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
