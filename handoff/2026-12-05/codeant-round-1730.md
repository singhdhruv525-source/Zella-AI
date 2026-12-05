=== #689
Answer:
- **[P1] Separate cancellation handling for paid and unpaid early bills** — `docs/PAYMENTS_ARCHITECTURE.md:356–359`  
  This says to void the early bill when the owner cancels, then notes that a paid bill is for a period that never starts. Stripe won’t void an invoice that has already been paid, so that path cannot complete as written. Specify separate branches: void an **unpaid** invoice and remove its pending credit; for a **paid** invoice, keep the paid invoice intact, remove the unused credit, and create the owner-reviewed refund obligation under the retention-call policy.


=== #693
Answer:
## Findings

- **[P2] Propose a rulebook update for D-190** — `docs/DECISIONS.md:1088–1108`  
  D-190 requires that refunds are never automatic, that Zella Voice first calls the business, and that a Zella Voice owner processes every refund. But the proposed updates contain no wording for `BIL-10`, which currently says refunds run through the payment provider once payments are enabled without requiring manual owner processing. Please add proposed wording so the owner can approve the rulebook change; the log also notes an existing automatic refund path that must change before payments go live.

- **[P2] Include the review-process decisions in the `REL-4` proposal** — `docs/DECISIONS.md:1108`  
  The proposed `REL-4` wording covers D-122 (CodeAnt is the reviewer), but not D-171, D-189 or D-194: review each changed head, accept CodeAnt’s post-push chat answer as the final review, and resolve or verify every P1/P2 before merge. Those decisions cite `REL-4` and related review rules, but the proposed text leaves the rulebook’s process incomplete.

- **[P3] Add D-197 to the Product billing summary** — `docs/PRODUCT.md:999`  
  The “Automatic payment” row summarizes the billing decisions but omits D-197, which changes customer-facing billing communications: the D4 final notice email and text remain, sent the day before Stripe’s last automatic retry when automatic payment is on; only D5 is retired. Since this section already includes decisions later than D-167, please add D-197 to the row.


=== #705
Answer:
- **[P2] Reject active owners and Admins during acceptance** — `sql/zella_staff_joined_owners.sql:68-70`  
  The protection check excludes active memberships (`m.status <> 'active'`), despite the rule that owners and Admins are protected regardless of status. If a person becomes an active owner or Admin after an admin-page invitation is sent, acceptance proceeds: the upsert leaves their active membership unchanged, but the invitation is marked accepted and owners are notified that they joined. Reject any owner/Admin membership here, regardless of status, and add a test for that case.

- **[P2] Enforce resend controls on the platform email endpoint** — `web/supabase/functions/staff-invite/logic.ts:85-93`  
  With `asPlatformAdmin: true`, the endpoint checks `businesses.manage` and the invitation role, but does not require a fresh invite/resend operation. The later shared status check permits `sent` invitations, so an authorized admin can POST the same invitation directly to `staff-invite` and send it again without `zella_admin_staff_invite_resend` enforcing its 10-minute cooldown or shared business invitation counters. Make the email dispatch depend on a server-validated invite/resend operation, or enforce those controls on this path too.


=== #709
Answer:
## Findings

- **[P2] Verify the audit rows despite RLS — `tests/tenant_isolation/proof_test.sql:347-356`**  
  The test reads `audit_logs` as the authenticated platform admin, but the fixture does not make that user a member of Business A. The table’s SELECT policy is for business members, so RLS can hide correctly written audit rows and keep this case failing after the fix. Verify the rows under a role that can see them, and assert they name both this admin and Business A; the current count also accepts unrelated audit rows for the same user.

- **[P2] Cover the other export leaks in the F-18 proof — `tests/tenant_isolation/proof_test.sql:324-330`**  
  This assertion checks only five platform tables. It does not cover the audit’s other identified export leaks: staff entries in `audit_logs` and `owner_onboarding_sections.admin_note`. An exporter could include those records and still pass this case. Add fixtures for those leaks and assert the exported data excludes or appropriately filters them.


=== #712
Answer:
- **[P2] Include the full trigger definition in the table fingerprint** — `sql/zella_tenant_mismatch_log.sql:97-98` (and the matching check in the rollback). The fingerprint records the trigger name, enabled state, event flags and function, but not its `UPDATE OF` column list or `WHEN` condition. Replacing the append-only trigger with `BEFORE UPDATE OF alert_id OR DELETE` can therefore leave the fingerprint unchanged while allowing updates to other columns to bypass the trigger. Reapplying the migration could silently repair that drift, and the rollback could accept and drop the altered table. Include `pg_get_triggerdef(...)` or equivalent trigger-column and condition details in both checks.


Answer:
## Findings

- **[P2] Retire D5 emails already handed to the platform outbox** — `sql/zella_billing_stop_words.sql:159–160`  
  This update holds only pending intents and stale claims. Once the email worker has successfully queued a copy, the billing intent is marked `queued`, and the copy is independently eligible for delivery from `platform_emails`; neither is changed here. A fresh claim already being processed can also finish and enqueue a D5 during the migration. Those old “service is paused” emails can therefore still be sent after this change. Suppress existing queued D5 outbox rows and prevent in-flight claims from enqueueing them.

- **[P3] Remove the obsolete day-five pause test requirement** — `docs/BILLING_EMAILS.md:230`  
  The test checklist still says “pause on day 5,” contradicting this PR’s retirement of the pause and D5. Update it to describe the stop-at-once behavior.


