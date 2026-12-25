# Deleting the stored files of ended business exports

`sql/zella_export_file_purge.sql` (#700, PRV-4, D-139, D-229, D-264), with the owner's approval (NN-4), at read committed, right after
follow-up 4 (`zella_erase_customer_other_refs.sql`) and after `zella_export_list.sql`. Then deploy the `business-export` edge function (it also runs `purge.ts` now).

- Until now nothing deleted the files of an export that had expired, failed or ended for an erasure. A queue in the database does: a batch
  limit, businesses on a legal hold skipped, retries with a growing delay, an alert after 10 failures, an audit record per export.
- The worker deletes only the files the database hands it, and only after asking again right before. A hold placed after that raises an
  urgent alert. A deleted business's exports are included.
- Exports that held an erased customer go first, also one that had expired or failed before, or was waiting for its next try.
- The switch `export_file_purge_live` is added off. Until the owner turns it on (its own approval, NN-3, D-193) the worker only counts what
  is due, no file is deleted; the link emailed to the owner stops at once all the same, since it is checked at each use (D-368). It runs on the export worker's timed call, which the owner creates; every 5 minutes is recommended, 10 exports a run.
- Before the business purge switch (`retention_purge_enabled`) is turned on, this file must be applied: `zella_business_purge_complete`
  keeps a deleted business's exports for this queue.
- Check: `select public.zella_export_files_purge_claim(1);` answers `"live": false`; the md5 of `pg_get_functiondef` is
  `4a55fad628e24aad1ead306114751c44` for `zella_erase_customer_records` and `d982c04ffb9871bcf33f56aa5596ef98` for the claim.

Rollback: `sql/rollback/zella_export_file_purge_rollback.sql`, before follow-up 4's. It refuses (`ROLLBACK_BLOCKED`) while the switch is on
or an erased customer's export still has files. So first let the worker finish with the switch on
(`select count(*) from public.export_file_purges where erased and status <> 'done';` must be 0), then turn it off and run it, with the edge
function redeployed without `purge.ts`.
