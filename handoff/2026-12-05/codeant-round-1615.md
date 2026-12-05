=== #286
Answer:
- **[P1] Disable already-exhausted open callbacks in the backfill** — `sql/zella_call_attempts_cap.sql:267`  
  The callback backfill only updates rows whose `max_attempts > 2`. An already-open callback with `attempts >= max_attempts` and `max_attempts <= 2` is left unchanged, including its `auto_call = true`. The callback claim query does not check `attempts < max_attempts`, so a scheduled or retry-scheduled row in that state can still be claimed for another AI call after this migration—potentially a third call in the sequence. This can happen when staff reopened an exhausted callback before the migration.

  Normalize open, exhausted callbacks during the migration by turning off `auto_call` (while preserving callbacks whose final attempt is in progress), and add a test for an already-open callback with `attempts = 2`, `max_attempts = 2`, and `auto_call = true`.


=== #689
Answer:
- **[P2] Distinguish the refund policy from what the code currently does** — `docs/PAYMENTS_ARCHITECTURE.md:610-612` says “Nothing in the code refunds automatically,” but the audit later identifies two built paths that do: `zella_extra_line_refund_payment` and `zella_extra_line_refund_late` queue Stripe refund commands (G-39, around line 853). Please clarify that automatic refunds are excluded from the *target design* but still exist in the built, off code until G-39 is fixed. As written, the owner could mistake the desired policy for the current implementation.

- **[P2] Reconcile the “only the worker talks to Stripe” claim with the checkout flow** — `docs/PAYMENTS_ARCHITECTURE.md:41-42` says only the billing worker talks to Stripe, while the first-payment diagram at lines 207-208 has `billing-api` send stored commands and retrieve the session. The code does this too: `billing-api` calls `sendOutboxNow` for checkout commands and uses Stripe reads. Please describe the actual boundary—for example, that checkout synchronously dispatches stored outbox commands through the shared helper, while the worker handles asynchronous work—rather than claiming Stripe access is worker-only.


=== #693
Answer:
- **[P2] Correct the invitation resend wording** — `docs/ARCHITECTURE.md:3539`  
  “Send again” is described as extending the invitation while emails are off. That reverses D-187: the decision log says it **extends nothing and changes nothing** (and the Product summary agrees). Please change this to “extends nothing and changes nothing”; otherwise the architecture doc suggests an invitation’s expiry can be extended while sending is disabled.

- **[P2] Preserve D-185’s counsel exception in the export summary** — `docs/PRODUCT.md:984`  
  This says Zella Voice’s internal records are *never* included in an export, but D-185 and the proposed PRV-3 wording allow a record to be included if counsel says it must be. Please carry that exception into the summary so it doesn’t promise an absolute exclusion that conflicts with the decision.


=== #703
Answer:
- **[P1] Reconcile an unknown invoice item before deleting its draft** — `sql/zella_prepaid_bills.sql:292-307`  
  If Stripe creates the `prepay_item` but its reply is lost, the bill is failed while `stripe_item_id` is still null. Cleanup can then delete the known draft without waiting for the held item command or learning the item’s ID. As the migration and fake both note, deleting a draft can return its item to pending. That untracked positive item may be included in the subscription renewal, creating a full-price renewal plus the extra early-bill amount; the renewal binding can then quarantine the invoice. Please reconcile the item by its idempotency key/metadata before deleting the draft, or keep cleanup held until a person can establish whether it exists and remove it. The lost-item test should model Stripe having created the item before the reply was lost.

- **[P2] Verify and handle Stripe’s actual “already invoiced” error code** — `sql/zella_prepaid_bills.sql:589-599`  
  The cleanup proceeds as though the credit was used only when the error matches `invoice_not_editable`. The PR comments and test fake explicitly say Stripe’s real refusal code is not verified; if Stripe returns a different code, this path treats the credit as unresolved and stops cleanup instead of recording it as applied and continuing. Please verify the response in Stripe test mode and classify the actual code/message in both the handler and fake test before relying on this recovery path.


=== #708
Answer:
- **[P2] Clear an owed top-up when a later change removes the difference** — `sql/zella_prepaid_changes.sql:199-203`  
  `zella_prepaid_topup_unneeded` excludes `topup_state = 'owed'`. As a result, if the early bill was paid, an upgrade creates a $200 top-up, Stripe refuses it and marks it owed, and a later scheduled downgrade brings the next-period total back to the amount already paid, the owed state and amount remain. The renewal path will still raise `prepaid_topup_owed_renewal`, and a future G-38 implementation could try to bill a difference that is no longer due. Treat an owed top-up as removable when the corrected total is no greater than the amount paid, while preserving the audit trail for the original refusal.


=== #709
Answer:
## Findings

- **[P2] Don’t treat generic `NOT_ALLOWED` as proof of a tenant mismatch** — `tests/tenant_isolation/proof_test.sql:19–20`  
  `NOT_ALLOWED` can mean an ordinary authorization or setup failure, not that the supplied linked record belongs to another business. Since the helper accepts it for every case, a writer that starts rejecting all requests with `NOT_ALLOWED` could make cases such as F-01, F-02, F-04, and F-05 pass without verifying the cross-tenant link. Prefer mismatch-specific error codes or require a successful same-business control operation before accepting a generic denial.

- **[P2] Require an explicit refusal in the first F-07 case** — `tests/tenant_isolation/proof_test.sql:119–123`  
  Any successful handler response that leaves no opted-out consent for B is counted as `PASS`. A regression that silently drops the STOP, or a handler that no longer processes it, would therefore pass despite the audit’s requirement to refuse and record the mismatch. Assert an explicit refusal (and the expected mismatch record/alert), in addition to checking that B’s consent was not changed.

- **[P2] Run F-09 as the manager described by the case** — `tests/tenant_isolation/proof_test.sql:147, 174–178`  
  `RESET ROLE` returns the test to the database connection role, and F-09 runs before the later authenticated-role setup and JWT claims. It therefore does not exercise the A manager’s authorized path described in the case; it runs with the privileged database context instead. Set the authenticated role and A manager claims for this case, as F-03 does, so the proof demonstrates the member-accessible path.

- **[P2] Check the existing platform-table export leaks in F-18** — `tests/tenant_isolation/proof_test.sql:269–276`  
  F-18 passes as soon as the probe table is absent from `zella_export_tables()`. An explicit export list could satisfy that condition while still exporting the platform-only tables the audit names, such as `billing_quarantine` or `platform_alerts`. Assert those known exclusions directly, alongside the probe check.


=== #711
Answer:
- **[P2] Treat a disabled trigger as rollback drift** — `sql/rollback/zella_record_suggestion_tenant_rollback.sql:53–56`  
  `pg_get_triggerdef` does not include the trigger’s enabled/disabled state. If `zella_appointment_record` is disabled after this migration, the definition still matches the whitelist; the rollback then drops it and recreates it enabled. That silently changes database behavior despite the rollback’s “refuses drift” guarantee. Check `pg_trigger.tgenabled` before replacing the trigger; the apply script should also guard against unexpected trigger state.


=== #712
Answer:
### Finding

- **[P2] Preserve the full mismatch context for authenticated entry-point handlers** — `sql/zella_tenant_mismatch_log.sql:209–211`  
  When `auth.uid()` is set, `zella_refuse_tenant_mismatch` removes `other_business_id` and `ids` from the exception detail. That protects the error shown to the member, but an authenticated entry point that catches the refusal and records the detail—as in the documented pattern—will also lose those fields from the investigation record. This can happen inside a `SECURITY DEFINER` RPC too: `auth.uid()` still reflects the caller’s JWT. Preserve the full trusted context separately for the handler to pass to `zella_record_tenant_mismatch`, while keeping the exception detail redacted; add a test for an authenticated entry-point catch-and-record path.


=== #715
Answer:
- **[P1] Bind retries to the existing message’s recipient** — `sql/zella_dispatch_destination.sql:113-115`  
  The guard validates the proposed `(customer_id, destination)` pair, but does not compare it with an existing row using the same dedupe key. For example, a failed text logged for Customer A can be retried with the same key, Customer B’s ID (in the same business), and B’s phone; this passes the guard. The SMS log function then requeues the existing A row without changing its recipient, while the worker sends to the retry’s `p_to`. A retry with no customer and an active member’s number can pass for the same reason. Bind a retry’s customer and destination to the existing deduped row—or have the worker send only the destination validated and persisted for that row—and add tests for changed customer IDs and the no-customer retry case.

- **[P2] Avoid holding message-table write locks during the historical counts** — `sql/zella_dispatch_destination.sql:165-168`  
  These full-table counts run after the triggers are created, inside the same transaction. PostgreSQL holds the trigger DDL locks until commit, so writes to both message tables can be blocked for the duration of scans over all outgoing history and their per-row destination checks. That duration grows with table size and conflicts with the deployment note that writes wait only for a short transaction. Run the counts before creating the triggers (or otherwise outside the period those locks are held).


