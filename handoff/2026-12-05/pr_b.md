## What and why

This is D-139 follow-up 2 (PRV-5). It is stacked on #690.

A whole business export (`sql/zella_business_export.sql`) works like this:
- while the export is being made, every table is copied into `business_export_rows`;
- the files are written into the private `business-exports` bucket and can be downloaded for 7 days.

An erased customer stayed in both places.

## Change

`sql/zella_erase_customer_export_copies.sql` changes `zella_erase_customer_records` only. It acts on the business's exports made after the customer existed:
- **A ready export ends now.** Its status becomes `expired` and `expires_at` becomes now, so its signed download links stop. It is audited as `export.ended_for_erasure`.
- **An export being made starts again from the erased data.**
  - It drops its table copies: `business_export_tables`, and `business_export_rows` by cascade.
  - It goes back to `approved`, with no claim and no progress.
  - A worker still running gets `NOT_THIS_CLAIM` on its next call and stops.
  - It is audited as `export.restarted_for_erasure`.
- The audit records hold no personal data.

**Not done, follow-up:** deleting the files already stored in the `business-exports` bucket. No cleanup exists for that bucket. Expired exports keep their files today too. It needs a small worker step, for the owner to approve. It is listed in DEPLOY_ORDER.

The file has the read committed check, the schema change lock and an md5 guard on follow-up 1's version. The rollback is exact. Built, not applied (NN-4).

## Tests (isolated Postgres only)

`tests/erase_customer_export_copies/run.sh`: **36 passed, 0 failed**. It runs on production's version and on #215, #223 and both, with #680, #684, #686 and #690 applied first.
- Without the file the flow fails.
- With the file:
  - the ready export is expired and the export being made is restarted, each with one audit row and no personal data;
  - an export finished before the customer existed is unchanged;
  - the other business's ready export and its export being made (with its copy) are unchanged;
  - staff are refused and nothing changes; another business's customer is refused.
- #686's erasure flow still passes.
- The file and the rollback each run twice, the rollback is exact, and the guards hold.

Rules: PRV-5, TEN-7, DB-1 to DB-4, DB-13, QA-1 to QA-3. Owner decision: D-139.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
