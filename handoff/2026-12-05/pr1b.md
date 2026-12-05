## Purpose

1. CodeRabbit Deep Scan finding, **high** (CWE-863): "Staff self-assignment unlocks private record data". Replaces CodeRabbit PR #229.
2. **Owner decision D-91 (4 Dec 2026):** only owners, admins and managers assign records. Staff never assign or claim any record, ordinary or private. Staff still work on, update and close what is assigned to them.

**The finding is real on current main** (isolated copy of production's schema): a staff member assigned a property to themselves with `zella_save_record`, then `zella_record_secrets` returned `{"allowed": true, "values": {"access": "Gate 4321"}}`. Assigning a unit to themselves also showed its private `alarm-code.jpg`.

## What changed

- `sql/zella_private_record_access.sql` (built, not applied): a `BEFORE INSERT OR UPDATE` trigger on `crm_records` refuses two kinds of write by a signed-in person below manager.
  - `ASSIGN_NOT_ALLOWED` (D-91): a record, ordinary or private, created with an assignee, or any change of a record's assignee: assigning, claiming, reassigning or unassigning.
  - `PRIVATE_ACCESS_GRANT`: a write that keeps the assignee but widens their access to private details, such as a new link, a new or removed due date, or reopening a closed job (through either RPC). Only records that can hold private details count: a stored sensitive value, a private file that isn't removed or rejected, or a type with a sensitive field. `zella_record_private_grants(crm_records)` (server only) lists what a row grants, matching `zella_can_read_record_secrets`.
  - Owners, admins, managers and server code (no signed-in person) assign and grant as before. Staff still create unassigned records, and edit, update and close their own work.
  - The migration has a version guard on production's `zella_can_read_record_secrets` and `zella_can_see_record_file`, and replaces nothing. It checks for read committed (`ISOLATION_REQUIRED`) and takes the `zella_schema_change` lock first.
- Record screen (`web/src/BusinessRecords.jsx`): staff see the assignee as text, "An owner, admin or manager assigns work.", and no picker. A save from staff sends the stored assignee back. The server refuses anyway (`UX-3`). `BusinessShared.jsx` gives plain words for both refusals. An unchanged due time is sent back exactly as stored.
- Docs: the ARCHITECTURE §27 matrix (row for assigning records, row for private linked work), PRODUCT, MEMORY, SCHEMA_STATUS, DEPLOY_ORDER (with a read-only pre-apply count) and the browser README.

## Phone layout (D-82)

The only change is one field in the record dialog: a picker becomes the assignee's avatar and name, with a one-line hint. I checked these UXKIN references:
- Asana, "Create a task";
- Todoist, "Create and edit";
- Superlist, "Manage a task and its comments";
- Structured, "Adjusting task time".

They show the assignee as a read-only avatar plus name in the task's details. The existing `Assignee` component already does that, so no new layout was needed.

## Screenshots (deviceScaleFactor 2)

| | 360 | 1280 |
|---|---|---|
| Staff (assignee as text) | `docs/screenshots/pr255/record-assign-staff-360.png` | `docs/screenshots/pr255/record-assign-staff-1280.png` |
| Manager (picker) | `docs/screenshots/pr255/record-assign-manager-360.png` | `docs/screenshots/pr255/record-assign-manager-1280.png` |

The "Couldn't check whether any callers are waiting" banner in the screenshots comes from the local test stand-in, not this change.

## Tests

- `tests/security/private_record_access_test.sql` was written first. It failed against the earlier version of the migration ("assign the property to themselves: expected ASSIGN_NOT_ALLOWED, got PRIVATE_ACCESS_GRANT") and passes now.
  - 14 refusals of staff assigning, claiming, reassigning or unassigning, ordinary and private: assign an ordinary record to themselves or to another person, claim unassigned work, take another person's work, take someone off.
  - 5 widening attempts and 2 reopen paths refused.
  - Staff create unassigned work, and edit and close their own ordinary task and job.
  - A manager assigns. A viewer is refused. Another business is refused.
- `tests/private_record_access/run.sh`: **10 of 10 passed**. It fails without the migration. It applies twice, the new functions are server only, rollback twice restores production's structure exactly (fingerprint), and both files refuse drift. The migration applies again after rollback. The schema lock wait and `ISOLATION_REQUIRED` are checked too.
- `tests/security/run.sh`, one run under my own database names while no other suite was running: **ALL PASSED, 59 PASS lines, 0 failures**.
- `tests/browser/record-assign.cjs` (real row security through the local stand-in): **18 passed, 0 failed** at 360 and 1280.
  - The manager gets the picker. Staff get text and no picker.
  - Staff save an edit to their own job.
  - The server refuses a staff member's direct claim (`ASSIGN_NOT_ALLOWED`).
  - No sideways scroll and no page errors.
- Web: lint passed, build passed, 13 of 13 `web/src/*.test.mjs` passed, and `web/tests` passed **1088 of 1088** (4 in `privateRecordAccess.test.mjs`, written first and failing before the change).
- Not run: the axe accessibility crawl.

## Production impact

Built, not applied. Needs the owner's approval (`NN-4`). Deploy the web app with the migration or right after. Until then, a staff member's save that changes the old picker is refused with a general error and nothing is saved. Existing assignments are kept. Run the read-only count in DEPLOY_ORDER first.

## Rollback

`sql/rollback/zella_private_record_access_rollback.sql` drops the trigger and both functions. It refuses if any of them changed, and no data changes. The web app can stay: staff then still see text only, but the server no longer refuses.

Rules: `TEN-9`, `PRV-3`, `NN-6`, `ARC-2`, `UX-3`, `SEC-5`, `DB-1` to `DB-4`, `DB-12`, `QA-3`.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
