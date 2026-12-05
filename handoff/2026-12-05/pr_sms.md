## What changed

D-129 now covers texts too. The main session relayed the owner's standing "fix what CodeAnt finds" on 5 Dec 2026. Reminder texts now match follow-up texts:

- A **429** from Telnyx is recorded as "Rate limited (429); trying again later." and the reminder **waits 30 minutes**. It uses `zella_complete_reminder`'s `p_retry_in_minutes`, added by `sql/zella_reminder_retry_wait.sql` in #672.
- **No answer** is recorded as "No answer from the provider (timed out); trying again later."
- **Any other refusal** keeps its wording ("Telnyx returned 500 (code 10007).") and sends the same database request as before, with the usual 10 minute wait.

| File | Change |
|---|---|
| `n8n/src/sms-after-send.js` | the wording; `p_retry_in_minutes: 30` only after a 429 |
| `n8n/workflows/zella-sms-sender.json` | rebuilt. **Only** `/nodes/After send/parameters/jsCode` changes (checked by comparing the JSON trees of every workflow) |
| `sql/zella_reminder_retry_wait.sql`, its rollback | comments only: they now name both workers. Function bodies and md5s are unchanged. |
| `docs/MEMORY.md` (D-129), `docs/admin/DEPLOY_ORDER.md`, `docs/SCHEMA_STATUS.md`, `docs/ARCHITECTURE.md` | D-129 covers texts. The deploy order gets its own step for the SMS Sender's `After send` node, and the rollback rolls back both nodes before the SQL. |

**Stacked on #672** (base branch `claude/reminder-email-failure-wording`), because it needs #672's database function. Merge #672 first; GitHub then moves this PR's base to `main`.

Addresses #334

## Tests

- Test first in `n8n/test.mjs`, three new tests. A 429 is worded as a rate limit with `p_retry_in_minutes: 30`. A timeout is named, with the usual request. Reminder and follow-up texts word 429, timeout, 503 and 422 the same way. With only the tests added: 485 passed, 3 failed. After the change: **488 passed, 0 failed**. A fourth new test (any other refusal sends the same request as before) passed before and after.
- `tests/reminder_retry_wait/run.sh` was run again on an isolated copy of production's structure: **11 passed, 0 failed** (the SQL comments changed, not the code).
- This branch merges cleanly with #608 and #673.

## Production impact and order

Nothing is applied or deployed by this PR. The deploy approvals stay with the owner, one step at a time (`docs/admin/DEPLOY_ORDER.md`, "Reminder email retry wait (D-129)"):
1. Check the live md5.
2. Apply the SQL file.
3. Update the Email Sender's `After send` node.
4. Update the SMS Sender's `After send` node.

To roll back: both nodes first, then the SQL rollback. Until the SQL file is applied, the new SMS Sender node must not be deployed: a 429 would ask for a function that doesn't exist yet.

Rules: ARC-4, ARC-7, AUT-5, AUT-6, AUT-7, AUT-8, VEN-4, NN-4, QA-3.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
