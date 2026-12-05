## What changed

CodeAnt flagged two blocks copied between n8n workers (ARC-7):
- The follow-up kinds list (template key and purpose for each kind) was in both `sms-task-plan.js` and `email-task-plan.js`. If someone changed one copy and not the other, a kind could be marketing in texts and transactional in emails. The list now lives once, in `n8n/src/followup-kinds.js`. The text worker still adds its own text-only kinds after the shared list (the `reply_*` replies and `waitlist_offer`).
- The appointment date and time lines were in both `sms-plan.js` and `email-plan.js`. They now live once, in `n8n/src/appointment-when.js`.

`n8n/src/load.mjs` swaps each placeholder line (`__FOLLOWUP_KINDS__`, `__APPOINTMENT_WHEN__`) for its part, the same way it already inlines `mailbox-result.js`. n8n Code nodes cannot import files, so each part is copied into the node at build time.

**The shipped code is unchanged.** `node n8n/src/build.mjs` gives byte-identical `n8n/workflows/*.json` (all 30 files match their md5 on origin/main). Nothing needs to be redeployed, and the live workflows stay equal to the source (AUT-6, AUT-8).

Addresses #327
Addresses #330

Not in this PR: #332 and #336 are now addressed by #673 (one copy of the Decide result), and #334 by #672 (owner decision D-129: reminder emails retry like follow-ups, then one copy of the provider result).

## Tests

- Test first: two new tests in `n8n/test.mjs` check that each worker ships the shared part and has no placeholder left, and that the reminder text and email give the same date and time. Before the change: 479 passed, 2 failed (the parts did not exist). After: **481 passed, 0 failed**.
- `node n8n/src/build.mjs` gives no diff in `n8n/workflows/` (byte-identical).
- No database, edge function or web change, so no other suite applies.

## Production impact and rollback

None. The generated workflows are identical, so nothing is deployed. To roll back, revert this commit.

Rules: ARC-7, AUT-6, AUT-8, QA-2, QA-3.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
