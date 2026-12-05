## Purpose

CodeRabbit Deep Scan finding, **high** (CWE-863): "Staff self-assignment unlocks private record data". Replaces CodeRabbit PR #229.

Assigned staff read a record's private values (gate codes, member IDs) and private files while the record is assigned to them, or while an open job assigned to them links to it and is undated or due between yesterday and two days from now. `zella_save_record` and `zella_set_record_status` let any staff member set those inputs. **Confirmed real on current main** (isolated copy of production's schema): a staff member assigned the property to themselves and `zella_record_secrets` returned `{"allowed": true, "values": {"access": "Gate 4321"}}`. Assigning a unit to themselves also showed its private `alarm-code.jpg`.

## What changed

- `sql/zella_private_record_access.sql` (new, built, not applied): a `BEFORE INSERT OR UPDATE` trigger on `crm_records` refuses with `PRIVATE_ACCESS_GRANT` any write by a signed-in person below manager that gives an assignee access they did not already have. Covered: assigning a record, creating or taking a job that links to it, adding a link, a new or removed due date, and reopening a closed job (through either RPC).
  - Only records that can hold private details count: a stored sensitive value, a private file that isn't removed or rejected, or a type with a sensitive field. The last one means a code added later can't reach an assignment a staff member gave themselves.
  - `zella_record_private_grants(crm_records)` (server only) lists what a row grants. It matches `zella_can_read_record_secrets`.
  - Owners, admins, managers and server code (no signed-in person) grant access as before.
  - Staff still assign ordinary records to themselves and others, edit their own jobs (same date and link), add notes, close, unlink, unassign and give a job a date.
- Version guard on production's `zella_can_read_record_secrets` and `zella_can_see_record_file`. Nothing is replaced. The migration checks for read committed (`ISOLATION_REQUIRED`) and takes the `zella_schema_change` lock first.
- `web/src/BusinessShared.jsx`: plain words for `PRIVATE_ACCESS_GRANT`. `web/src/BusinessRecords.jsx`: an unchanged due time is sent back exactly as stored (the input drops seconds), so a plain edit never trips the guard.
- Docs: SCHEMA_STATUS, DEPLOY_ORDER (with a read-only pre-apply count), ARCHITECTURE §27 (new row), PRODUCT, MEMORY.

**Compared with #229:** same idea (a database guard at the write boundary), but #229 refused every staff assignment change on every record. This one refuses only writes that grant new private access. Ordinary staff work and its current product behavior stay as they are.

## Tests

- `tests/private_record_access/run.sh`: **10 of 10 passed**. It fails without the migration. It applies twice, then the behavior test runs. The new functions are server only. Rollback twice restores production's structure exactly (fingerprint). Both files refuse drift (`VERSION_MISMATCH`), and the migration applies again after rollback. The schema lock wait and `ISOLATION_REQUIRED` are checked too.
- `tests/security/private_record_access_test.sql`: 11 ways staff could grant access are refused, plus 2 reopen paths and a moved time. Cross-tenant and viewer refusals are checked. Owner, admin, manager and server grants are allowed, as are staff ordinary work, edits, closing and narrowing.
- `tests/security/run.sh` with this migration added: **58 PASS lines, 2 FAIL lines, both in `mfa`**. The failure was `tuple concurrently updated` while 2 other agents' security suites ran on the same server. Rerunning `mfa_test.sql` alone passed 4 of 4, on this branch and on main. Every other test file passed, including `record_links_secrets` and `record_files` with the trigger in place.
- Web: lint passed, build passed, 13 of 13 `web/src/*.test.mjs` passed, and `web/tests` passed 1086 of 1086 (2 new in `privateRecordAccess.test.mjs`, which failed before the fix).
- Not run: browser checks (no screen layout changed, only an error message and the value sent for an unchanged date).

## Production impact

Built, not applied. Needs the owner's approval (`NN-4`). Existing assignments are kept. Run the read-only count in DEPLOY_ORDER first.

## Rollback

`sql/rollback/zella_private_record_access_rollback.sql` drops the trigger and both functions. It refuses if any of them changed. It reopens the gap, and no data changes.

## For the owner

The §27 matrix has no row for assigning industry records. This PR doesn't decide it: staff keep assigning ordinary records. Should staff assign records at all, or claim unassigned work? That decision is yours.

Rules: `TEN-9`, `PRV-3`, `ARC-2`, `NN-6`, `SEC-5`, `DB-1` to `DB-4`, `DB-12`, `QA-3`.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
