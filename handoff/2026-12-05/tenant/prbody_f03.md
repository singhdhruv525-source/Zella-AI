## Purpose

Fix tenant isolation finding **F-03 (Sev1)** from the audit (PR #709): a signed in member of Business A could set A's booking's `record_suggested_id` to a record of Business B, then read that record's ID and title through `zella_appointments_needing_record`. The owner ordered the full fix (5 Dec 2026, D-169).

## What changes

- `sql/zella_record_suggestion_tenant.sql` (built, not applied):
  - `zella_appointment_record_trg` alone sets the suggestion. A value written by a person, the API or server code is ignored; it is cleared when the customer, the linked record or the business changes. The trigger now also runs on `record_suggested_id` and `business_id`, so moving a booking to another business checks its linked record again (`BAD_RECORD`).
  - `zella_appointments_needing_record` reads the suggestion only from the booking's own business.
  - Guards: read committed, the `zella_schema_change` lock, md5 guards on both functions (production's versions from `sql/zella_appointment_records.sql`, or this file's), and a stop with `SUGGESTION_MISMATCH` if any booking already suggests another business's record (no rows rewritten, DB-5).
- `sql/rollback/zella_record_suggestion_tenant_rollback.sql`: restores both functions and the trigger exactly; refuses drift.
- `tests/tenant_isolation/suite.sh`: the three business suite (TEN-15, ARCHITECTURE §6.12), Businesses A, B and C with five roles each. Each fix group adds its own `suite/<group>_test.sql` and names its migrations in an `-- applies:` header line, so groups never edit a shared line. First case: F-03.
- Docs: SCHEMA_STATUS, DEPLOY_ORDER (read only checks first), MEMORY, ARCHITECTURE §6.12.

**Why not a column revoke:** signed in users hold table wide INSERT and UPDATE on `appointments`; a column level revoke does not remove a table grant, and narrowing the table grant would change every other column (and every future one). The trigger covers every writer, the service credential included.

## Tests (isolated Postgres only)

- `tests/record_suggestion_tenant/run.sh`: **9 passed, 0 failed** (the cases fail before the file; apply; second run; cases pass; rollback exact; rollback twice; an existing mismatch stops the file; another version stops it; applies again after rollback).
- `tests/tenant_isolation/suite.sh`: **1 passed** (F-03 with A, B and C).
- `tests/security/appointment_records_test.sql` on the security suite's build: PASS without and with this file.
- Not run: the full `tests/security/run.sh` (it creates fixed `zsec_*` databases shared with other work and the test server had under 4 GB free); this file is not added to its MIGRATIONS list to avoid a conflicting edit with PR #710.

## Rules

NN-1, NN-4, NN-10, TEN-3, TEN-5, TEN-15, SEC-5, SEC-9, DB-1 to DB-5, DB-7, DB-14, QA-1, QA-3.

## Production

No production change. Applying needs the owner's approval for each step in DEPLOY_ORDER (NN-4).

## Rollback

`sql/rollback/zella_record_suggestion_tenant_rollback.sql` (no rows change).

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
