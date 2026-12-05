## What and why

This PR records owner decision **D-135**: erasing a customer (PRV-5) also clears `customers.lost_reason`. Staff write this free text when they mark a lead lost (`zella_set_lead_stage`), so it can hold personal details (PRV-2). `zella_erase_customer` left it in place.

It is stacked on #680, which changes the same function. Merge #680 first.

## Change

- `sql/zella_erase_customer_lost_reason.sql` adds `lost_reason = null` to the `customers` update in `zella_erase_customer`. Nothing else changes: `lost_at`, `lead_stage` and every other column stay as they are. The file has:
  - the read committed check;
  - the `zella_schema_change` lock;
  - an md5 guard that accepts only #680's four versions (listed in the header);
  - a DB-1 header.
- `sql/rollback/zella_erase_customer_lost_reason_rollback.sql` restores #680's version exactly. It refuses with ROLLBACK_DRIFT if the function changed since.
- Docs: SCHEMA_STATUS, DEPLOY_ORDER (step 4 of the erasure section), MEMORY (D-135 in Decisions, open problem updated) and ARCHITECTURE.

Built, not applied. Applying it needs the owner's approval (NN-4). Customers erased before it keep their `lost_reason`. Clearing those would be a separate change, approved by the owner.

## Tests (isolated Postgres only, QA-1)

- `tests/erase_customer_lost_reason/run.sh`: **32 passed, 0 failed**. Each case applies #680's file first, on production's version and on #215, #223 and #215 + #223. It checks:
  - without this file, the flow fails because `lost_reason` is left (QA-3);
  - after the file, the erasure request and a direct erasure both clear `lost_reason`, and the rest of the erasure is unchanged;
  - another customer of the same business and another business's customer keep theirs;
  - staff and manager are refused (NOT_ALLOWED);
  - an owner naming the other business is refused (NOT_ALLOWED), and so is an owner naming the other business's customer under their own business (NOT_FOUND);
  - the file applies twice and the rollback runs twice, restoring the definition, owner and grants exactly;
  - it refuses production's version without #680 first, an unknown version, and any isolation level other than read committed.
- `tests/erase_customer_qualification/run.sh` (#680): 31 passed, 0 failed.
- `tests/erase_customer_resolution_note/run.sh`: PASS.
- `tests/erased_notes_cleanup/run.sh`: 35 passed, 0 failed.
- `tests/security_fixes/customer_erasure_hold.sh`: ALL PASSED.

## Free text that erasure still leaves (not changed; waiting for the owner)

I found these from the catalog of the isolated production build: the text and jsonb columns of `customers` and of every table with a `customer_id`, minus what `zella_erase_customer` clears. "Writer" means a writer I found in the SQL by grep or in the web app; I did not trace each one end to end.

**Written by staff:**
- `appointments`: `title`, `internal_notes`, `location`, `cancel_reason`, `conflict_note`, `attendance_note`, `metadata`. Erasure clears only `description`.
- `calls`: `outcome_note` and `escalation_reason`. Erasure clears transcript, recording, summary and numbers.
- `callbacks`: `outcome` and `reason`. Erasure clears `contact_number`, `summary` and `note`.
- `followup_tasks`: `outcome_notes` and `vars`. Erasure only cancels open tasks.
- `crm_records` (industry records): `title` and `data`.
- `customer_relationships`: `note` and `revoke_reason`.
- `customer_consents`: `evidence` and `revoke_reason`.
- `recurring_plans`: `title` and `notes`.
- `waitlist_entries`: `title`, `notes` and `preferences`.
- `message_drafts`: `body`.
- `customer_charges`: `description`.
- `quotes`: `title`.
- `data_rights_requests`: `requester_name`, `requester_contact` and `note`. These may need to stay as proof the request was handled.

**Written by callers, the AI or the system (personal, but not staff free text):**
- `call_messages`: `caller_name`, `caller_phone` and `message`.
- `email_messages`: `from_email`, `to_email`, `cc` and `bcc`.
- `sms_messages`: `from_number` and `to_number`.
- `customer_pending_changes`: `new_value`.
- `lead_submissions`: `summary` and `source`.
- `knowledge_gaps`: `question`.
- `meta_contacts`: `display_name`.
- `duplicate_reviews`: `incoming`.
- `conversations`: `subject`.
- `automation_runs`: `trigger_data` and `execution_log`.
- `calls`: `metadata` and `failure_context`.
- `spam_incidents`: `sender` and `sender_display`.

`contact_consents` (`phone_digits`, `email_lower`) is kept on purpose so opt-outs keep working (NN-8).

Rules: PRV-2, PRV-5, TEN-3, TEN-7, DB-1 to DB-4, DB-7, QA-1 to QA-3, NN-4. Owner decision: D-135.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
