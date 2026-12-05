## What and why

On production's schema, `customers.qualification` is `jsonb NOT NULL DEFAULT '{}'` (`sql/baseline/01_tables.sql`, captured read only from production). The live `zella_erase_customer` (from `sql/zella_privacy_retention.sql`, md5 `cb3dea72734a983fefb44551d09f95fe`) sets it to `null`. The update fails with a not-null violation and rolls the whole erasure back, so no customer erasure can complete, either directly or through `zella_fulfil_data_rights_request` (PRV-5). I reproduced this on the isolated build of production's schema (`tests/lib/build_live.sh`).

The column holds the customer's answers to the business's lead questions (`zella_save_qualification`), which is personal data (PRV-2). So the erasure has to clear it, not keep it.

## Change

- `sql/zella_erase_customer_qualification.sql`: in `zella_erase_customer` only, `qualification = null` becomes `qualification = '{}'::jsonb`, the column's own default (no answers). Nothing else changes. It includes:
  - the read committed check;
  - the `zella_schema_change` lock;
  - an md5 guard that accepts production's version and main's pending versions (#215, #223, and both together; listed in the header);
  - a DB-1 header.
- `sql/rollback/zella_erase_customer_qualification_rollback.sql`: restores the function exactly. It refuses with ROLLBACK_DRIFT if the function changed since.
- Docs: SCHEMA_STATUS (new row), DEPLOY_ORDER (new section), MEMORY (open problem and a lesson), ARCHITECTURE (one row).

**Status:** built, not applied. Applying it needs the owner's approval (NN-4).

**Order:** if #215, #231 or #223 ship in the same deploy, apply them first and this file last. Their guards accept only the versions without this fix.

## Tests (isolated Postgres only, QA-1)

- `tests/erase_customer_qualification/run.sh`: **31 passed, 0 failed**. It runs on production's version and on the #215, #223 and #215 + #223 versions:
  - without the file, the flow fails with the not-null violation (QA-3);
  - the file applies, and applies again with no change;
  - after it, the erasure request completes and a direct erasure returns `erased`;
  - every personal field is cleared, and `qualification` becomes `'{}'`;
  - the audit records are written;
  - another customer of the same business and another business's customer are untouched;
  - staff and manager are refused (NOT_ALLOWED);
  - an owner naming the other business is refused (NOT_ALLOWED), and so is an owner naming the other business's customer under their own business (NOT_FOUND);
  - the rollback runs twice and restores the definition, owner and grants exactly;
  - the guards refuse an unknown version (VERSION_MISMATCH, ROLLBACK_DRIFT) and any isolation level other than read committed.
- Existing suites that cover this function:
  - `tests/erase_customer_resolution_note/run.sh`: PASS.
  - `tests/erased_notes_cleanup/run.sh`: 35 passed, 0 failed.
  - `tests/security_fixes/customer_erasure_hold.sh`: ALL PASSED.
- Not run:
  - `tests/security_fixes/privacy_retention.sh`, `account_deletion.sh` and `account_deletion_rollback_order.sh`: their shared template stops at `sql/zella_writing_cleanup.sql` on the stale `zprod3` base (VERSION_MISMATCH). This happens before this file is reached and is not caused by this change.
  - `tests/security/run.sh`: none of its tests covers `zella_erase_customer`.

## Notes for the owner

- Four existing erasure test files run `alter column qualification drop not null`, because their comments say production allows null. That hid this bug. `sql/live/fingerprint.sql` does not compare nullability. I left those tests unchanged.
- Owner-approved read only checks on production, not done by me:
  - the nullability of `customers.qualification`;
  - erasure requests (`data_rights_requests` with kind `erase`) still `open` that failed and need retrying after the apply.
- Not changed, for the owner to decide: `customers.lost_reason` is free text written by staff and is not cleared on erasure.

Rules: PRV-2, PRV-5, TEN-3, TEN-7, DB-1 to DB-4, DB-7, QA-1 to QA-3, NN-4.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
