## Purpose

Tenant isolation audit finding **F-05** (Sev2, fix group G5; owner direction 5 Dec 2026, D-166, D-167). `zella_log_outbound_sms` and `zella_log_outbound_email`, the last database step before the provider, checked that the customer belongs to the business but recorded whatever destination the worker passed in. The worker then sends to that same value. So Business A's reminder for A's customer could be logged, and sent, to Business B's customer's number or address. A log call with no customer accepted any destination (`TEN-3`, `TEN-5`, `TEN-13`, REQ-AUT-ISO-02, REQ-COM-ISO-02).

## What changed

- `sql/zella_dispatch_destination.sql` (new, **built, not applied**):
  - `zella_sms_destination(text)`: the one +E.164 rule that `zella_prepare_sms` and `zella_claim_staff_sms` use (`ARC-7`).
  - `zella_dispatch_destination_ok(business, customer, channel, to)`.
  - The guard `zella_dispatch_destination`, before insert or update on `sms_messages` and `email_messages`, for outgoing rows of every status (dry runs too). With a customer, the destination must be that customer's own phone or email in the same business. An email destination must be exactly one valid address (production's `zella_valid_email`, the rule prepare and the owner email claim use), so a stored value holding two addresses never passes. With no customer, it must belong to an active member of the row's business: `profiles.phone` for team alert texts, sign-in email for owner emails. Otherwise it raises `DESTINATION_MISMATCH` (errcode 23514, `DB-12`): nothing is logged or sent. The worker records it on its item like any failed database call (`AUT-4`): a reminder is tried again in 10 minutes, then failed with a notice to the business; a follow-up task is retried up to its attempts, then failed; an owner email is marked failed. No growing delay or dead letter queue is claimed.
  - On update it checks only when the destination, the business, the direction or the customer changes. Status updates, receipts and erasure (clearing the destination) still work. A customer deleted later keeps its history: `customer_id` set to null by the foreign key (the customer row is already gone) passes, while clearing it by hand while the customer exists is checked like a new destination and refused unless the destination is an active member's.
  - A stored message keeps its direction, and an outgoing one keeps its business: no update may change either (no writer does). So an outgoing row can't be flipped to inbound, moved to another business and flipped back, and it can't be moved to a business whose member or customer shares its number.
  - A stored message keeps its recipient: no update may point it at another destination or another customer, even one that would pass on its own (this covers a retry by update, as `sql/zella_business_email_send.sql` writes `to_email = p_to` on a failed email). Only clearing a destination (erasure) and the foreign key's cleanup of a deleted customer are allowed; the same destination in another form is fine. That cleanup also turns a message still `queued` into `blocked` (`metadata.blocked_reason = 'customer_deleted'`, destination kept); sent and other history stays as it was, and a requeue of it is refused.
  - A retry under an existing dedupe key must name exactly that row's customer and destination (same +E.164 or address). The log functions requeue the stored row and the worker sends to the value it passed, so another customer, no customer, or another member's number is refused and the stored row is unchanged.
  - A row moving to `queued` (the one status a worker sends) from any other status is always checked, so a row written before the guard, or a failed text whose customer has since changed number, can't be made sendable again unless its destination passes. The row is never rewritten (DB-5); receipts and history updates are not checked.
  - The history is counted (NOTICE) before any table lock, so that full scan blocks no writes. Then both message tables are locked against writes (reads go on). While any outgoing row already `queued` would not pass, the file stops with `QUEUED_MISMATCH` (with the count) and changes nothing; the owner reviews those rows with the read-only listing in DEPLOY_ORDER, and they are never rewritten (DB-5). The triggers are then created under the lock no reader may hold. Each lock waits at most 10 s (NOWAIT in a loop), else `LOCK_BUSY` and nothing changes. The rollback's trigger drop is bounded the same way.
  - It changes **no function**, so it holds under every version of the log functions (production's, `zella_texting_sender.sql`'s, `zella_texting_range_guard.sql`'s, `zella_business_email_send.sql`'s). Their md5 guards are untouched, and they apply before or after it.
  - Read committed, `zella_schema_change` lock, version guard (`DB-3`), safe to run twice (`DB-2`). Existing rows are only counted (NOTICE), never checked or rewritten (`DB-5`).
- `sql/rollback/zella_dispatch_destination_rollback.sql`: exact, refuses on drift, changes no rows (`DB-4`, `NN-10`).
- Every outgoing writer with no customer was listed from the function bodies on a production-structure copy, from the pending sql files and from the n8n sources: team alert texts (`zella_claim_staff_sms` and its pending versions) and owner emails (n8n Owner Emails). Every customer message names its customer, because `zella_prepare_sms` and `zella_prepare_email` refuse without one. No path answers an inbound row with no customer.
- Opt-out is untouched and still wins (`NN-8`). The guard only ever refuses; inbound rows are not checked.
- Docs: ARCHITECTURE (REQ-COM-ISO-02, REQ-AUT-ISO-02), SCHEMA_STATUS, MEMORY, DEPLOY_ORDER (pre-apply read-only check, apply, verify, rollback), TEXTING_SENDER.

## Tests (isolated Postgres only, `QA-1`; fake values, `SEC-4`)

- `tests/dispatch_destination/run.sh`: **28 checks, ALL PASSED**. The cases fail before the file (F-05 open). The history counts run before the trigger DDL (checked in the file). An old mismatched queued row stops the file (`QUEUED_MISMATCH: 1`) with nothing changed, and the DEPLOY_ORDER listing shows it. An open write stops the file within 10 s (`LOCK_BUSY`), an open read stops its trigger step within 10 s, and an open read stops the rollback within 10 s, each with nothing changed. An old mismatched text or email set to queued is refused and left unchanged, an old valid one is allowed, and a receipt on an old mismatched row still records. The read-only pre-apply check in DEPLOY_ORDER (run straight from the doc) and the migration's own count agree on the seeded existing rows (1 text, 2 emails; rows with and without a customer, and one to a stored two-address email). The file applies, leaves those rows unchanged (a status update on one still works), and runs twice. `cases.sql` passes **64 cases**: 16 refusals including dry run and live to B's customer, no customer to B's owner or a suspended member, no destination, repointing or moving a logged row, a retry under the same key to another destination, and B's customer under A. It also checks accepted destinations (a phone stored as `(555) 555-0101` or `1-555-555-0103` and an email with capitals and spaces, each as prepare hands them out), inbox replies, team alerts, customer deletion and erasure. **Opt-out cases (NN-8):** STOP is recorded; A may no longer text the customer; B's customer with the same number is untouched; prepare refuses after STOP; the inbox reply is refused `OPTED_OUT`; do not contact stops email. Another version stops the file and the rollback. The rollback (through `sql/rollback/run.sh`) removes exactly what the file made and is safe to run twice, after which F-05 is open again, and the file reapplies. Retry binding (cases 45 to 50): a retry under an existing key for another customer, with no customer, or to another member is refused with the stored row unchanged, the same for email; the exact retry in another number format is requeued. Clearing a customer by hand is refused, and deleting a customer keeps the history (cases 41 to 44). The file works in both orders with the texting sender chain and with the business email send files (`chain_cases.sql`, including an email retry).
- `tests/tenant_isolation/suite.sh` (`ZTI_SUITE_DB=zt5_suite`): **ALL PASSED**. `dispatch_destination_test.sql` refuses 18 mixed sends across Businesses A, B and C (2 of them to a stored two-address email), including a row of A with no customer sent to B's owner's phone. Each business's own sends are logged, and a STOP to A stops A only. It fails before the file.
- `tests/security/run.sh` (all 23 test files, run under my own database names `zt5_sec_*`, each dropped after): **ALL PASSED**, 60 PASS lines, 0 FAIL. `dispatch_destination` passes 64 cases.
- Audit proof `tests/tenant_isolation/proof_test.sql` (branch `claude/tenant-isolation-audit`): F-05 is `KNOWN FAIL` before the file and `PASS` after it.
- Not run: lint, web build, edge function and n8n tests (no web, edge function or n8n file changed).

## Production impact

**Not applied; owner approval needed (`NN-4`).** Database only: no edge function, web or n8n change. Once applied, a text or email to any destination other than the verified one is refused. The read-only check in DEPLOY_ORDER counts existing rows that would not pass; they are never changed.

## Rollback

`sql/rollback/run.sh sql/rollback/zella_dispatch_destination_rollback.sql ...` drops the two triggers and the three functions. No rows change.

## Not done here

- The consent row lock of the dispatch boundary (REQ-AUT-06), named as not done.
- A structured mismatch record (REC, G6). If `zella_record_tenant_mismatch` lands, a follow-up records each refusal.
- The sender identity is REQ-COM-ISO-06 (`sql/zella_texting_sender.sql`, built, not applied). This file covers the destination only.

## Surprises

- `sql/zella_business_email_send.sql` cannot apply to today's production copy (`tests/lib/build_live.sh`). Its guard accepts `zella_prepare_email` versions `169dc4af...`/`d0d67a38...`, but the copy has `4e6e89a8...`. That's out of this PR's scope (passed to main by the tenant isolation specialist). This PR's email chain test runs on the schema baseline with `tests/business_email/prod_prepare_email.sql`, as that file's own test does.
- `tests/tenant_isolation/suite.sh` and `suite/fixture.sql` are copied byte for byte from `claude/tenant-record-suggestion` (F-03), so this PR's suite test runs before that one merges.

Rules: `NN-1`, `NN-4`, `NN-8`, `NN-10`, `TEN-3`, `TEN-5`, `TEN-13`, `TEN-15`, `SEC-5`, `SEC-7`, `SEC-9`, `DB-1` to `DB-5`, `DB-8`, `DB-12`, `AUT-4`, `ARC-7`, `QA-3`.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
