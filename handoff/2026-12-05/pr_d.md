## What and why

This is D-139 follow-up 4 (PRV-5). It is stacked on #696.

Other customers' rows in the same business can point to the erased customer or to the erased customer's records:
- an approval the erased customer gave;
- a relationship that names them;
- a consent they gave for someone else;
- an appointment, charge or plan linked to their record.

The other customer's own data must stay.

## Change

`sql/zella_erase_customer_other_refs.sql` changes `zella_erase_customer_records`. The new step runs last and only in the erasing business:
- **Approvals:** `record_approvals.approver_customer_id` becomes null. The approval itself stays.
- **Record links:** another customer's `appointments.record_id` and `record_suggested_id`, `customer_charges.record_id` and `recurring_plans.record_id` that point at one of the erased customer's records become null. Amounts, times and titles stay.
- **Relationships:** a `customer_relationships` row that names the erased customer is revoked, with reason `The related person was erased.`, and its note is cleared.
  - Its `related_customer_id` is NOT NULL, so it can't be emptied. It now points at the erased, empty customer row.
  - The permission it gave (pickup, book, approve) ends.
- **Consents, kept (owner decision, 5 Dec 2026):** `customer_consents.given_by_customer_id` is NOT NULL. A consent the erased person gave for someone else stays valid and points at the emptied customer row, which holds no personal data. Revoking another customer's consent would harm that customer.

**Test fixture change in #686's flow:** the neighbour's relationship now names a different customer. A link to the target is now ended by design, and the new flow covers that case with exact assertions. No assertion was removed (QA-2).

The file has the read committed check, the schema change lock and an md5 guard on follow-up 3's version. The rollback is exact. Built, not applied (NN-4).

## Tests (isolated Postgres only)

`tests/erase_customer_other_refs/run.sh`: **36 passed, 0 failed**. It runs on production's version and on #215, #223 and both, with the whole stack applied first.
- Without the file the flow fails.
- With the file:
  - the approver is null and the approval is unchanged otherwise;
  - the child's appointment, charge and plan lose only their record link;
  - the relationship is revoked and its note cleared;
  - the consent, the child's own row, and the other business's relationship, approval and customer are unchanged;
  - staff are refused, and so is another business's customer.
- #686's erasure flow still passes.
- The file and the rollback each run twice, the rollback is exact, and the guards hold.

Also run on this branch: #686's suite, 40 passed; follow-up 3's suite, 40 passed.

## Design note: provider copies (not built; for the owner)

Each provider needs its own deletion queue (like `provider_deletions` for Vapi) and its own live switch: off by default, a dry run when off (ARC-8), turned on one at a time and for one business first. What each provider allows must be confirmed against its current documentation before building.

1. **Calendars (Google, Microsoft), first.** This is the simplest, and the business sees these events most. Both APIs delete an event by id, and `calendar_sync_queue` already has a `delete` action. Erasure would queue a delete for each erased appointment that has an `external_event_id`. Switch: the existing calendar sync switch.
2. **Telnyx, second.** Call recordings can be deleted by id. Message and call detail records are Telnyx's own records; whether message text can be removed must be confirmed (it may be an account retention setting). Switch: `telnyx_deletion_live`.
3. **n8n run data, third.** Don't keep successful runs (AUT-10): set a short pruning age, and delete failed runs that hold personal data through the n8n API. No switch is needed; it is a setting change the owner approves.
4. **Resend (email), fourth.** Sent emails stay in Resend's logs for its retention period. Confirm whether one email's content can be deleted; if not, shorten the account's retention. Switch: `email_deletion_live`.
5. **Meta (Messenger, Instagram, WhatsApp), last.** A business generally can't delete what a person sent in their own conversation. WhatsApp media can be deleted by id. Most of this is a disclosure rather than a deletion. Switch: `meta_deletion_live`, for the parts that can be deleted.

**Question for counsel (also in DEPLOY_ORDER):** does any law require keeping the requester's name and contact on `data_rights_requests`? D-139 clears them.

Rules: PRV-5, TEN-5, TEN-7, DB-1 to DB-4, QA-1 to QA-3. Owner decision: D-139.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
