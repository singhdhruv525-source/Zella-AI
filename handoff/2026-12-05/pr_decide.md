## What changed

The owner asked to recheck CodeAnt #336 and #332 against "fix it". Both can be one copy without changing behavior.

The reminder and follow-up Decide steps (texts: `sms-decide.js` / `sms-task-decide.js`; emails: `email-decide.js` / `email-task-decide.js`) built the same result. They differed only in:
- the id (`reminder_id` or `task_id`);
- its dedupe key (`reminder:` or `task:`);
- for follow-up emails, the unsubscribe link.

Each result now lives once, in `n8n/src/sms-decide-result.js` and `n8n/src/email-decide-result.js` (ARC-7). `load.mjs` inlines it where `__SMS_DECIDE_RESULT__` / `__EMAIL_DECIDE_RESULT__` stands, as it does for `mailbox-result.js`. Each worker names its own `ids`, `dedupeKey` and, for emails, `extra` (the follow-up's unsubscribe link; nothing for reminders). The skip, fail and pacing steps before the result stay in each file, because they call different database functions.

Addresses #332
Addresses #336

## No behavior change, and how that was checked

- `n8n/fixtures/decide-results.json` holds what all four Decide nodes returned on main (ca00ac9b) for 32 database answers: dry run, live with and without a sender, refused with and without a reason, a 500, a non-object body, mailbox and odd transports and routes, https and http unsubscribe links, and pacing.
- Four new tests compare every output with the pinned one as JSON text, so the key order must match too. They passed on main before the change and pass after.
- A fifth new test checks that each worker ships its part. It failed before the change.
- `node n8n/test.mjs`: before the change, 483 passed and 1 failed (the new part test). After: **484 passed, 0 failed**.
- Rebuilt workflows: only the `Decide` node's code changes, in `zella-sms-sender.json`, `zella-followup-texts.json`, `zella-email-sender.json` and `zella-followup-emails.json`. This was checked by comparing the JSON trees: one path differs in each file.
- This branch merges cleanly with #608 and #672 (all three change `n8n/src/load.mjs`). With all three merged: 491 passed, 0 failed, and the rebuilt workflows match the merged files.

## Production impact and rollback

The four live workflows give the same results, but their `Decide` code now differs from the repository. To keep live equal to source (AUT-6, REL-7), the owner would update only the `Decide` node of each workflow, one at a time, keeping credentials, webhook ids and published state (AUT-7). Nothing is deployed by this PR. To roll back, revert the commit.

Rules: ARC-7, AUT-6, AUT-7, AUT-8, QA-2, QA-3.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
