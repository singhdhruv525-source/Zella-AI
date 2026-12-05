## What and why

This is D-139 follow-up 1 (PRV-5). It is stacked on #686: merge #680, then #684, then #686, then this PR.

`calls.metadata` holds what the voice provider sent about a call, such as the caller's name, number and the call analysis. #686 left it alone because the billing, usage and integrity triggers on `calls` read it.

While building the test I found a second problem, and it exists in production's erasure today:
- The erasure clears a call's transcript and summary.
- `zella_call_integrity_trg` then sees a short answered call (up to `missed_call_max_seconds`) with no transcript and no summary, and turns it into a **missed call**.
- `zella_calls_to_callbacks` then opens a **missed-call callback** for the erased customer.

## Change

`sql/zella_erase_customer_call_metadata.sql` makes two changes:
- `zella_erase_customer_records`: `calls.metadata` keeps only the keys the triggers read. Everything else is removed.
  - `ended_reason`, `awaiting_report`, `ai_failure_handled`: read by `zella_call_integrity_trg`.
  - `awaiting_report`, `ended_at_source`: read by `zella_calls_usage_trg` and `zella_process_call_usage`.
  - `spam`, `is_spam`: read by `zella_billing_call_trg` and `zella_billing_charge_call`.
- `zella_erase_customer`: the call summary becomes `'[removed]'` instead of null, so the integrity trigger never takes an erased call for a missed one.

The file has the read committed check, the `zella_schema_change` lock and md5 guards on #686's versions. The rollback restores both functions exactly. Built, not applied (NN-4).

## Tests (isolated Postgres only)

`tests/erase_customer_call_metadata/run.sh`: **36 passed, 0 failed**. It runs on production's version and on #215, #223 and both, each with #680, #684 and #686 applied first.
- Without the file the flow fails: the short answered call becomes missed.
- With the file:
  - no new callback, and no call changes status;
  - `usage_charges`, `usage_records`, `usage_processing_issues` and `platform_alerts` are unchanged;
  - `zella_billing_charge_call` answers `unchanged` for a spam call (still free) and for a call already billed at two minutes;
  - no personal data is left in metadata, and only the trigger keys are kept;
  - the neighbour's call and another business's call are unchanged;
  - staff are refused, and so is another business's customer.
- #686's erasure flow still passes in every case.
- The file and the rollback each run twice, the rollback is exact, and the guards refuse a missing base, an unknown version and any isolation level other than read committed.

Rules: PRV-5, BIL-3, BIL-4, COM-13, DB-1 to DB-4, QA-1 to QA-3. Owner decision: D-139.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
