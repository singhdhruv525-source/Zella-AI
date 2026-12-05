=== #689
Answer:
## Findings

- **[P1] Reconcile the prepaid credit when the old bill was already paid** — `docs/PAYMENTS_ARCHITECTURE.md:401–403`  
  In this race branch, the design keeps the old bill’s credit but also creates a bill for the plan-price difference. At renewal, the new subscription price is offset only by the old credit, leaving that same difference due again. For a downgrade, the unchanged credit could instead create excess Stripe credit while a separate refund is also requested. Update the pending credit to match the new plan total, or otherwise define a flow that avoids charging or crediting the difference twice. Add sandbox tests for both an upgrade and a downgrade when the old bill wins the race.

- **[P2] Remove the stale pause countdown from D3** — `docs/BILLING_EMAILS.md:84`  
  The updated D4 says the old pause language is retired, but the D3 row immediately above still promises “days left before pause.” Under the new policy, service stops on the first failed charge (or on the renewal date with auto payment off), so that copy can mislead owners about whether service is still running. Revise D3 to describe the remaining retries and payment action without implying a later pause.


=== #693
Answer:
- **[P2] Correct the contact-limits status** — `docs/PRODUCT.md:978`  
  The row says the changes are “Built on open PRs,” but D-103 and D-192 are recorded as built in **merged** PR #286; D-104 is in open PR #285. This misstates where the work stands. Please split the status, e.g. “D-103/D-192 built in merged #286, not applied; D-104 in open #285.”

- **[P2] Include D-197 in the rulebook proposals** — `docs/DECISIONS.md:1085`  
  D-197 is tagged with `BIL-6`, `COM-3`, and `PRV-6`, but it is absent from the BIL-6 decisions list and proposed wording. No COM-3 or PRV-6 proposal covers it either. As written, the proposed rulebook updates omit the decision to keep the D4 email and text before the last Stripe retry, only when automatic payment is on. Add that wording to the appropriate proposal(s), or point to existing rule text that already captures it.

- **Complete the PRV-3 proposal for D-177** — `docs/DECISIONS.md:1093`  
  The proposal cites D-177 but leaves out several of its requirements: transcripts and recordings must be excluded, with the screens saying so, until the plan setting exists; exports are one file per table, not a ZIP; and the owner sees each download, with a notice on the first. Please include these details so the proposed wording fully reflects the decision.


=== #699
Answer:
## Findings

- **[P2] Prevent already-queued D5 emails from being sent** — `sql/zella_billing_stop_words.sql:74-85`  
  Removing the D5 branch from the subscription trigger prevents *new* D5 intents, but it does not handle D5 intents already pending in `billing_email_intents`. The worker can still claim and send those, and the catalogue still renders D5 with the old “service is paused” wording. Hold or otherwise suppress existing pending D5 intents during rollout, or make the renderer refuse D5, so retirement applies to queued messages too.

- **[P2] Pass the call-gate number through with `callsForwarded`** — `sql/zella_billing_stop_words.sql:122-127`  
  The SQL records whether the call gate’s action is `forward`, but it does not copy the gate’s `number` into the D1/D2 intent. The renderer only says where calls go when both `callsForwarded: true` and `fallbackPhone` are present; the invoice trigger does not otherwise provide `fallbackPhone`. Consequently, real emails will omit the forwarding destination even when the gate confirms calls are forwarded. Capture the gate number and include it in the intent when the action is `forward`.


=== #704
Answer:
- **[P2] Restore the owner invitation’s full state when undoing the claim** — `web/supabase/functions/owner-provision-business/index.ts:881–885`  
  The claim at line 874 clears `last_error` and changes `updated_at`. If the final gate finds the switch off or unreadable, `unclaim` restores only the prior status and sets a new timestamp, so a previously failed invitation loses its error details even though this attempt says nothing changed. Preserve the pre-claim fields when unclaiming, and test that a failed invitation’s `last_error` is retained.

- **[P2] Undo the team resend mutation if the final gate holds the email** — `web/supabase/functions/staff-invite/logic.ts:113–118`  
  The Team flow calls `zella_resend_invitation` before this edge function. That SQL function updates the invitation’s status, expiry, invite time, and reminder fields while the switch is on. If the switch turns off before this final gate, this code returns `emailsOff` without restoring those changes. The user is then told the email was held even though the invitation was renewed. Preserve the original row state across the resend, or defer those mutations until the dispatch check succeeds; add a test for a switch-off between the RPC and this gate.


=== #705
Answer:
- **[P2] Serialize seat checks with business-app invitations** — `sql/zella_admin_staff_invite_manage.sql:78-79`  
  This lock serializes the new admin invite/resend functions with each other, but the existing business-app `zella_invite_staff` path does not take the business-row lock. Its insert trigger checks seat usage without that lock, so a business-app invitation and an admin resend of a failed or expired invitation can both see the last seat as available and exceed the plan limit. Make all invitation writers use the same serialization mechanism (or reserve/check seats atomically), and test the race across the two paths.

- **[P2] Reject Admin invitations before reopening them** — `sql/zella_admin_staff_invite_manage.sql:83`  
  Resend rejects owner invitations but permits an `admin` invitation created in the business app. The staff-invite platform-admin path later refuses that role with `ADMIN_OWNER_ONLY`, so Send again can reset the invitation, consume limits, and record an audit entry, yet fail to send the email. Reject Admin invitations in this RPC before changing the row, consistent with D-173, and test that the invitation remains unchanged.


=== #709
Answer:
- **[P2] Fail if proof cases are missing** — `tests/tenant_isolation/run.sh:21`  
  The runner treats `open=0` as success without checking that the expected result rows were produced. If a case is removed or stops inserting into `zti_result` while the SQL still exits successfully, the script can report `0 passed, 0 known failures` and exit 0. Assert the expected case inventory or count before calculating the final status (including the two F-07 checks).

- **[P2] Verify admin-read auditing behavior, not just source text** — `tests/tenant_isolation/proof_test.sql` (F-19 check)  
  F-19 passes when the function definitions contain a matching audit-writer call anywhere; it does not establish that the call runs when staff reads business data or that an audit row is written. A call in an unreachable branch could satisfy the check. Add a behavioral case that invokes the admin reads and asserts the resulting audit records, alongside the masking assertion.


=== #712
Answer:
- **[P2] Include function privileges in the drift check** — `sql/zella_tenant_mismatch_log.sql:72-79` and `sql/rollback/zella_tenant_mismatch_log_rollback.sql:25-32` compare only function definitions. A grant change leaves `pg_get_functiondef` unchanged, so the rollback can drop a function whose permissions have drifted without raising `ROLLBACK_DRIFT`. This matters especially for the `SECURITY DEFINER` record and refusal functions: an added `EXECUTE` grant can change who may invoke them. Fingerprint or explicitly verify each function’s ACL, and add a test that changes a function grant and confirms rollback refuses.


=== #715
Answer:
- **[P1] Prevent already-queued mismatches from being sent after deployment** — `sql/zella_dispatch_destination.sql:180-197`  
  The migration counts invalid historical rows but leaves them unchanged, then installs triggers that only run on later inserts or updates. An invalid outbound row already in `queued` status is therefore still available to the worker after the guard is installed; it can be sent without this trigger validating it. The test fixture uses an old mismatched row in `sent` status, so it does not cover this case. Before enabling dispatch, either block/resolve invalid rows in sendable states or make the migration refuse to apply until they are handled.

- **[P2] Make the pre-trigger history count safe against concurrent writes** — `sql/zella_dispatch_destination.sql:180-197`  
  Because the count runs before the trigger DDL, a concurrent transaction can insert an invalid queued row after the scan but before the triggers take effect. That row is neither counted nor checked on insertion, and may then be sent after deployment. Coordinate the scan and trigger installation so writes cannot slip through this gap, or otherwise ensure any rows created in the gap are found and blocked.


