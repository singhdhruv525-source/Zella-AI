## What and why

This PR implements owner decision **D-139** (PRV-5): when a customer asks to be deleted, we erase everything about them. Only three things are kept:
- the opt-out record (`contact_consents`, NN-8);
- a minimal "deletion done" record (`data_rights_requests` without the requester's name, contact or note);
- money records: amounts, currencies and invoice numbers stay; descriptions, notes and titles are removed.

It is stacked on #684, which is stacked on #680. Merge #680, then #684, then this PR.

## Change

`sql/zella_erase_customer_everything.sql`:
- Adds the server-internal `zella_erase_customer_records(business, customer)`: no grants, security invoker, `search_path` pinned, every statement limited to the one business.
- `zella_erase_customer` calls it just before clearing the customer row, after the existing role, approval and legal hold checks.

The new function clears every free text, name, number, address and copied message of the customer in 47 tables:
- **The customer's own rows (25 tables):** appointment_reminders, appointments, automation_runs, call_messages, calls, conversations, crm_records, customer_charges, customer_consents, customer_pending_changes, customer_relationships, customer_requests, data_rights_requests, duplicate_reviews, email_messages, followup_tasks, knowledge_gaps, lead_submissions, message_drafts, meta_contacts, quotes, recurring_plans, sms_messages, spam_incidents, waitlist_entries.
- **Their child rows (22 tables):** conversation_messages, conversation_notes, meta_outbox, social_flows, call_insights, ai_answer_reports, ai_response_samples, store_lookup_guards, callback_attempts, crm_record_events, crm_record_secrets (rows deleted), crm_record_files, record_approvals, record_milestones, record_inspections (item notes removed; labels and results kept), record_exceptions, record_credits, job_dispatch, recurring_visits, customer_charge_payments, spam_incident_events, email_events.

How values are cleared:
- text becomes null, or `'[removed]'` where the column needs a value;
- jsonb goes back to its empty default;
- unique identifiers become `'erased:<row id>'`.

What is kept: keys, links, statuses, times, amounts, and provider references (needed to find and delete the provider copies).

So that nothing erased is sent later:
- pending message drafts become `dismissed`;
- pending contact changes become `rejected`;
- queued or failed Meta messages become `cancelled`;
- the record's files become `removed`, so the existing `zella_record_file_cleanup` deletes the stored objects.

The file also has:
- the read committed check and the `zella_schema_change` lock;
- an md5 guard that accepts only #684's four versions, plus a guard on the new function;
- a DB-1 header.

`sql/rollback/zella_erase_customer_everything_rollback.sql` restores #684's version exactly and drops the new function. It refuses with ROLLBACK_DRIFT if either function changed since.

Built, not applied. Applying it needs the owner's approval (NN-4).

Before building, I rechecked every table on the production build (all tables with `customer_id`, their child tables through foreign keys, and columns that look personal elsewhere). I also checked the update triggers on every table this touches:
- the `calls.metadata` triggers are why that column is left out (see below);
- changing an appointment title queues a calendar sync, which only updates the provider's title;
- no other trigger fires on the changed columns.

## Tests (isolated Postgres only, QA-1)

`tests/erase_customer_everything/run.sh`: **40 passed, 0 failed**. It runs on production's version and on #215, #223 and #215 + #223, each with #680 and #684 applied first.

The flow builds the same full set of rows in every covered table (plus `customers`, `callbacks`, `crm_tasks` and `contact_consents`) for three customers: the target, a neighbour in the same business, and a customer of another business. Personal text carries a marker word.
- Without this file the flow fails (QA-3).
- After the erasure request is fulfilled:
  - none of the 52 target rows holds the target's marker, number or email, except the opt-out record, which is unchanged;
  - all 102 rows of the neighbour and the other business are byte-for-byte unchanged (TEN-7).
- The request record is minimal and `done`. Amounts and invoice numbers are kept. Files are handed to the clean up. The Vapi deletion is queued. Drafts, pending changes and outgoing messages are stopped. Inspection items keep their order and results.
- Staff and a manager are refused (NOT_ALLOWED). An owner naming the other business is refused (NOT_ALLOWED), and so is an owner naming the other business's customer under their own business (NOT_FOUND).
- No role other than its owner (anon, authenticated, service_role) can call `zella_erase_customer_records`.
- The file applies twice and the rollback runs twice. The rollback restores `zella_erase_customer` exactly (definition, owner, grants) and drops the new function.
- It refuses a version without #680 and #684, an unknown version, and any isolation level other than read committed.

Also run on this branch:
- `tests/erase_customer_lost_reason/run.sh`: 32 passed.
- `tests/erase_customer_qualification/run.sh`: 31 passed.
- `tests/erase_customer_resolution_note/run.sh`: PASS.
- `tests/erased_notes_cleanup/run.sh`: 35 passed.
- `tests/security_fixes/customer_erasure_hold.sh`: ALL PASSED.

## Not erased by this change (follow-ups for the owner, also in DEPLOY_ORDER)

1. **Stored files:** the record files are deleted by the existing clean up when it runs. Copies of the customer inside earlier business exports (`business_export_rows` and the `business-exports` bucket) are not touched.
2. **Provider copies:**
   - Vapi recordings and transcripts are queued (sent only while `vapi_deletion_live` is on).
   - Not covered: Telnyx (texts, call records), the email provider (sent emails and their events), Meta (Messenger, Instagram and WhatsApp threads), Google and Microsoft calendar events (only the title change is queued), n8n run data, and database backups (they expire on rotation).
3. **`calls.metadata`:** the billing and usage triggers read it (`zella_billing_call_trg`, `zella_calls_usage_trg`, `zella_call_integrity_trg`). Clearing it could charge a call again or mark it missed, so it needs a list of keys that are safe to remove.
4. **No key to the customer:** `audit_logs` old and new data, `notifications` and `staff_notifications` text, `automation_events`, `meta_events` and `workflow_executions` payloads, `usage_processing_issues.detail`, and `reviews`.
5. **Other customers' rows that point to this customer:** `customer_relationships.related_customer_id`, `customer_consents.given_by_customer_id`, `record_approvals.approver_customer_id`, and appointments of another customer on this customer's record.
6. **Kept on purpose, owner to confirm:** `contact_consents` with its `evidence` (NN-8), and `spam_list_entries` (a blocked number stays blocked).
7. **Question for counsel:** does any law require keeping the requester's name and contact on `data_rights_requests`? They are cleared now.

Rules: PRV-2, PRV-4, PRV-5, NN-8, TEN-1, TEN-3, TEN-7, SEC-5, SEC-7, DB-1 to DB-4, DB-7, DB-11, QA-1 to QA-3, NN-4. Owner decision: D-139.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
