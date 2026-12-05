=== #709
Answer:
- **[P2] Don’t treat a missing inbound-SMS handler as a passing F-07 check** — `tests/tenant_isolation/proof_test.sql:112–115`  
  If `zella_handle_inbound_sms_keyword` is removed or renamed, the `exists` condition is false and the test records `PASS`. It also treats any argument named `p_to`, `p_receiving`, or `p_number` as proof of binding, even if that argument is unused or not validated. That can clear this check without demonstrating tenant-safe behavior. Fail when the expected handler is absent, and verify its behavior with a conflicting business and receiving number.

- **[P2] Include UUID-array relationships in the F-10 schema check** — `tests/tenant_isolation/proof_test.sql:215–222`  
  The no-FK scan only considers scalar `uuid` columns whose names end in `_id`. It therefore skips `uuid[]` relationship columns such as `resource_ids` and `crew_staff_ids`; removing their same-business guard would not increase `n_nofk`, so F-10 could pass while those links are unguarded. Extend the check to classify array links and verify their applicable guard, or explicitly test them separately.


=== #711
Answer:
- **[P2] Bound the DDL lock acquisition too** — `sql/zella_record_suggestion_tenant.sql:58–68` (and the rollback). The 10-second `NOWAIT` loop acquires `SHARE ROW EXCLUSIVE`, which is compatible with existing reads. The subsequent trigger DDL needs a stronger table lock and can wait indefinitely for a long-lived read transaction. By then, the migration already holds a lock that blocks appointment writes, so writers can remain stalled while the migration waits; the promised `LOCK_BUSY` timeout won’t help. Bound the lock needed by the DDL as well (and apply the same fix to rollback), so the operation either proceeds or aborts within the documented window.


=== #712
Answer:
- **[P2] Tighten provider-token validation to prevent names being stored** — `sql/zella_tenant_mismatch_log.sql:166-168`  
  The token regex accepts arbitrary text with a separator and at least one digit, so a name with a short numeric suffix bypasses redaction. For example, `Alice-1` matches (`Alice` + `-` + `1`) and is stored verbatim; `john_smith.42` also matches. This can put personal data into the append-only log despite the stated guarantee that names are redacted. Restrict accepted values to specific provider ID formats, and add tests for name-like values with numeric suffixes.


=== #715
Answer:
- **[P2] Don’t treat every `customer_id = NULL` update as a customer deletion** — `sql/zella_dispatch_destination.sql:134`

  The update fast path allows an outgoing row to lose its customer association whenever the destination, business, and direction stay the same. That is broader than the intended exception for `ON DELETE SET NULL`: a caller with `service_role`’s table-update privileges can clear `customer_id` on an existing row, even when its destination is not an active member’s. The row then no longer satisfies either destination rule, and later updates that leave those fields unchanged skip validation too.

  Please distinguish actual customer deletion from an ordinary update that clears the association, or otherwise validate the destination when `customer_id` is cleared. Add a case showing that manually clearing the customer is refused while deleting the customer still preserves the message history.


=== #704
Answer:
## Findings

- **[P1] Require the two-owner approval policy for this switch** — `sql/zella_invite_email_gate.sql:22`  
  The gate migration says it needs only `zella_live_switches.sql`, but that base migration allows an active `can_approve` admin to approve a switch-on request. D-113 requires two Zella Voice owners to turn this switch on. That restriction is provided by `zella_platform_approvers.sql`, which the new migration and deployment section do not require. A deployment following only the stated prerequisite can therefore enable invitation emails without the required two-owner approval. Make the two-owner migration an explicit prerequisite, or enforce that approval policy for this switch.

- **[P2] Check the app URL before consuming email limits** — `web/supabase/functions/staff-invite/logic.ts:89-90`  
  The rate-limit checks run before `appUrlSet()`. When the switch is on but `ZELLA_APP_URL` is missing, each rejected attempt still consumes the invitation and business counters; after the URL is fixed, a valid send may be blocked by limits despite no email having gone out. Keep the gate check first so off-switch dry runs are still recorded, but check the app URL before calling `rateLimit`.

- **[P2] Show the held-invitation popup on the onboarding resend path** — `web/src/settings/panels/Onboarding.jsx:44-47`  
  When `invitation_resend` returns `emailsOff`, this path displays `ownerResendOutcome` as a banner instead of using the held-result popup behavior implemented for BusinessDetails. The user gets no **Open Switches** action from Settings > Business onboarding, despite the PR’s D-187 popup flow for a held resend. Handle `emailsOff` with the shared popup flow here as well.


=== #697
Answer:
- **[P2] Don’t block a suspended member’s role change for an invitation that won’t overwrite it** — `sql/zella_admin_member_role.sql:69–71`  
  This returns `OPEN_INVITATION` when a non-active member has a pending or sent invitation. But `zella_accept_staff_invitations()` inserts with `ON CONFLICT DO NOTHING` (`sql/zella_staff_invite_binding.sql:30–32`), so accepting an invitation for an existing suspended member does not restore the invitation’s role or change that membership. As a result, a supported state—an invitation to a suspended member—prevents the admin from changing that member’s role until the invitation is canceled, without preventing the stated overwrite risk. Consider removing or narrowing this guard, and updating the test that currently requires the refusal.


=== #286
Answer:
- **[P2] Don’t disable callbacks while their final allowed attempt is in progress** — `sql/zella_call_attempts_cap.sql:161–162`  
  The trigger sets `auto_call = false` as soon as a claim increments `attempts` to `max_attempts`, including while the callback is `in_progress`. If that call is then released by `zella_release_call`—for example, in a dry run or when call settings are missing—it decrements `attempts` and reschedules the callback, but leaves `auto_call` false. The callback is therefore stranded even though it still has an attempt available. Avoid disabling auto-calls for `in_progress` rows, or otherwise restore `auto_call` when a claimed attempt is released. Add a test for releasing the final claimed attempt.


=== #705
Answer:
## Findings

- **[P1] Prevent invitations from changing an inactive owner’s or admin’s role** — `sql/zella_admin_staff_invite.sql:91–93`  
  The membership check only rejects an **active** member. A suspended owner or admin can therefore be invited as a manager, staff member, or viewer. The finalizer has the same active-only check, and the acceptance function reactivates an inactive membership while replacing its role with the invitation’s role. Accepting that invitation can demote an owner without an ownership transfer or change an Admin’s role without the business owner’s approval, contrary to D-115 and D-173. Reject invitations for existing owner/admin memberships regardless of status, and enforce the restriction again when finalizing or accepting.

- **[P2] Don’t mutate an invitation when invitation emails are off** — `sql/zella_admin_staff_invite_manage.sql:82–96`  
  Resend resets the invitation to pending, clears its error/reminder fields, extends its expiry by 14 days, increments the business rate limits, and writes an audit row without checking `auth_invite_emails_live`. The later `staff-invite` email-gate check can return “emails off,” but it cannot undo those changes. This conflicts with D-187, which says Send again while the switch is off changes nothing and does not count against invitation limits. Check the switch before the rate-limit calls and update; add a test verifying that the invitation, audit rows, and limits remain unchanged when the switch is off.

## Deployment note

`docs/admin/DEPLOY_ORDER.md` also correctly marks D-150 as a hold: these functions check whether a business is canceled, but not whether it is stopped for non-payment. Keep the documented hold in place until the follow-up guard is applied.


=== #275
Answer:
## Findings

- **[P1] Apply the expanded receiver-name filter to M8 emails too** — `sql/zella_business_number_moves.sql:88-93`  
  This helper hides consent notes that name the receiving business using normalized matching, but the existing `zella_email_number_moves` trigger still uses its older, narrower check and sends `new.consent_note` as `consentBy`. For example, with a receiving business named **“Test Hart & Bloom”** and a note saying **“Test Hart and Bloom agreed on a call,”** this helper suppresses the note from the business page, while the email trigger’s raw-name check fails and queues the note for the losing business’s owners. That exposes the receiving business’s name despite the TEN-8 guarantee. Update the M8 email filter in the same change to use equivalent matching and suppress the email or note when it detects a match.


=== #689
Answer:
## Findings

- **[P1] Reconcile the no-automatic-refunds decision with the refund policy and email copy.** `docs/ARCHITECTURE.md:3368` still says a payment on a voided early bill “is refunded automatically,” while the new decision at `:3376` says no refunds are automatic. `docs/BILLING_EMAILS.md:105` also promises that a late payment “is refunded” and says nothing is owed. Under the new owner-run rule, an alert and retention call precede an owner’s decision, so that email could promise a refund before one is approved or issued. Update the D-143 wording and E13’s trigger/copy to reflect the owner decision; report a refund as issued only after Stripe confirms it.

- **[P2] Make H1 consistent with the owner-only auto-pay permission.** `docs/BILLING_EMAILS.md:24` now says only the business owner can change auto-pay, but H1 at `:140` still says “the owner or a billing admin changes it.” Update H1 so the email design does not imply that billing admins can make a change the backend refuses.

- **[P2] Remove the retired D4/D5 SMS expectations.** D4 and D5 are described at `docs/BILLING_EMAILS.md:82–83` as built but retired with the old day-4/day-5 pause path. Yet the SMS test at `:221` still requires D4 and D5 messages (and the SMS-copy description at `:156` does too). Retaining those requirements risks sending obsolete warnings after service now stops at the failed charge or renewal date. Remove or explicitly scope the D4/D5 SMS requirements to the legacy behavior.


=== #699
Answer:
- **[P1] Base `stopped` on the actual stop, not just enforcement being enabled** — `sql/zella_billing_stop_words.sql:111–112`  
  This reads only `enforced` from `zella_payment_stop` and writes it into the email’s `stopped` field. If enforcement is live but this business is not actually stopped (`enforced: true, stopped: false`), D1 can falsely say service has stopped and that paying will turn everything back on. Set the email fact only when the check reports both an actual stop and that it is enforced. The test currently covers only the absent-function case and a stub where both values are true.

- **[P2] Check whether the call gate actually forwards calls** — `sql/zella_billing_stop_words.sql:115–116`  
  A non-null `number` does not mean calls are being forwarded. `zella_call_gate` can return a number while its `action` is `answer`—for example, when call enforcement is off. This code would still set `callsForwarded: true`, causing the email to claim callers go to the fallback number when they do not. Check the gate’s forwarding action (and its enforcement state), not just the presence of a number.

- **[P2] Require explicit automatic-payment confirmation for retry promises** — `web/supabase/functions/_shared/businessEmails.js:743–745, 760–764`  
  D1 suppresses retry language only when `autoPayOn` is explicitly false, so a missing fact is treated as automatic payment being on. D3 and D4 do not check `autoPayOn` at all. Since the renderer treats these facts as optional, an older queued D1 with a retry date but no `autoPayOn` can promise a retry, and D3/D4 can do so when passed with automatic payment off. Require `autoPayOn === true` for retry claims; otherwise omit or hold that wording. The new “unknown” D1 test should also assert that no retry is promised.

- **[P2] Use the new stop fact in D2’s email** — `sql/zella_billing_stop_words.sql:118–122`  
  The migration adds `stopped` to D2’s intent, but the D2 template still renders only the bank-confirmation text and never reads that fact. As a result, a stopped business’s D2 email does not tell the owner that service has stopped, despite the PR’s stated goal that D1 and D2 say the same thing. Include the conditional stop wording in D2 and cover it in a rendering test.

- **[P2] Remove the retired pause date from the billing view** — `sql/zella_billing_stop_words.sql:57–70`  
  This retires the sweep’s pause transition, but the existing billing-read function still returns `pauses_on` from `pause_after_days` (`sql/zella_billing_tab_reads.sql:110, 147`), and the business billing tab still tells owners that answering will pause on that date (`web/src/business/billingTab.js:36–37`). After this migration, that message describes a pause that will no longer happen. Update the read API and its displayed wording along with the sweep, or clearly separate this remaining behavior from the claimed retirement.


=== #702
Answer:
- **[P2] Don’t treat a non-payable listed invoice as absent** — `web/src/billing/PaymentsPanel.jsx:107-109`  
  `hasOpenBill` is derived from `invoices.filter(i => i.payable)`. But an invoice can still appear in the Invoices list with `payable: false`—for example, the owner-invoices query sets `payable` to false when payments are not live. In that case, both the paused alert and the Auto pay off copy can say “Your bill will appear under Invoices shortly” even though the bill is already listed. Track whether an open bill is listed separately from whether it can be paid, and use copy appropriate to a listed but non-payable bill.


=== #693
Answer:
- **[P2] Include the export boundary from D-185 in the proposed PRV-3 wording** — `docs/DECISIONS.md:1073`  
  D-185 requires exports to use an explicit, closed-by-default table list, exclude Zella Voice’s internal records, and fail a test when a table has not been classified. The proposed PRV-3 wording covers sensitive data and who can request or receive an export, but not those limits. As written, approving this proposal would leave the key export-scope safeguard uncodified. Add D-185 and its requirements to the proposal.

- **[P2] Record D-182’s failed upgrade-payment behavior in the proposed billing rules** — `docs/DECISIONS.md:1067`  
  D-182 says that if Stripe permanently refuses an upgrade’s prorated top-up, the business stays on its already-paid plan with service on, and a person is alerted to the exact amount. The BIL-8 proposal references D-159 to D-162 but omits D-182; “the plan changes only when it is paid” does not specify what happens to service when payment fails. This matters alongside the proposed BIL-6 rule, which stops service for an unpaid plan invoice. Add the D-182 exception explicitly to the relevant billing rule proposal.


