## What and why

This is D-139 follow-up 3 (PRV-5). It is stacked on #692.

Some tables hold a customer's words or numbers without a `customer_id` column: staff alerts, the older notifications, event payloads, workflow run steps, Meta events, usage problems and audit records. #686 left them.

## Change

`sql/zella_erase_customer_unkeyed_copies.sql` changes `zella_erase_customer_records`. The new step runs first and only in the erasing business. It touches a row only when the row carries one of the customer's ids: the customer, their calls, conversations, appointments, records, callbacks, charges, messages, requests, tasks and similar rows.

| Table | How it is tied | What happens |
|---|---|---|
| `staff_notifications` | `entity_id` | title `[removed]`, body cleared; an alert not yet sent is skipped |
| `notifications` | an id in `metadata` or in `action_url` | title `[removed]`, message cleared, metadata redacted |
| `automation_events` | an id key in `payload` | payload redacted; an event not yet processed is `rejected` |
| `workflow_executions` | started by those events | steps redacted, error cleared |
| `meta_events` | the customer's Meta sender id (read before #686 replaces it) | payload redacted; a pending event is `ignored` |
| `usage_processing_issues` | `call_id` | detail redacted, last error cleared |
| `audit_logs` | `entity_id` | `user_id`, `action`, entity and `created_at` kept; old and new data redacted |

"Redacted" means the new server-internal function `zella_erase_redact_json` (no grants):
- the JSON keeps the same shape and keys;
- ids, times, statuses and kinds are kept;
- every other value becomes `[removed]`, including a sender's or recipient's id.

For audit records this keeps which field changed, but not what was in it (DB-13).

**Not guessed at (listed in DEPLOY_ORDER):** rows that carry only a number, an email or words, Meta lead events, public reviews, and the platform's own alerts and emails.

The file has the read committed check, the schema change lock, and md5 guards on follow-up 2's function and on the new function. The rollback restores the function exactly and drops `zella_erase_redact_json`. Built, not applied (NN-4).

## Tests (isolated Postgres only)

`tests/erase_customer_unkeyed_copies/run.sh`: **40 passed, 0 failed**. It runs on production's version and on #215, #223 and both, with the whole stack applied first.
- Without the file the flow fails: the alerts, notifications, events and audit values still hold the target's name and number.
- With the file:
  - no tied target row holds the marker or the number;
  - the audit row keeps who, what and when, and has `[removed]` values with its statuses kept;
  - the event keeps its ids and status key, and its words are removed;
  - pending alerts and events are stopped;
  - an untied event, every neighbour row and every row of the other business are unchanged;
  - staff are refused, and so is another business's customer.
- No role other than its owner (anon, authenticated, service_role) can call `zella_erase_redact_json`.
- #686's erasure flow still passes.
- The file and the rollback each run twice, the rollback is exact, and the guards hold.

Rules: PRV-5, PRV-7, DB-13, TEN-7, SEC-7, DB-1 to DB-4, QA-1 to QA-3. Owner decision: D-139.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
