=== #689
Answer:
- **[P2] Scope the outbox guarantee to server-initiated Stripe writes** — `docs/PAYMENTS_ARCHITECTURE.md:41–45`  
  The overview says *every* command that can move money goes through the outbox, but the payment flows confirm an existing Checkout Session or PaymentIntent directly from the browser using Stripe.js (for example, A5 and A9). Those confirmations are not outbox rows and do not use the outbox idempotency key. Clarify that server-initiated Stripe mutations use the outbox, while the browser may only confirm a server-created, amount-bound payment object; explain that retries reuse that same object.

- **[P3] Make the zero-dollar renewal email exception explicit** — `docs/PAYMENTS_ARCHITECTURE.md:356–359`; `docs/BILLING_EMAILS.md:67`  
  A7.2 says not to send an invoice or paid email for the $0 renewal invoice, but the email catalog says C1 is sent whenever an invoice is finalized. Add an explicit exception to the catalog and the trigger/test requirements; otherwise an implementation following the general C1 rule could send the email the new flow says to suppress.


=== #693
Answer:
- **[P2] Mark the export-purge switch as dependent on its implementation** — `docs/GO_LIVE.md:11`  
  D-193 says the switch is being built in #700, which the log marks open. The go-live checklist currently lists it alongside switches that are already built, while its introduction says everything is built. If this documentation lands before #700, the checklist may tell the operator to enable a setting that is not yet available. Mark it as pending #700 or make that prerequisite explicit.

- **[P2] Reconcile the rulebook-alignment statement with the pending proposals** — `docs/ARCHITECTURE.md:3516`  
  This adds D-164 through D-196 to the architecture decision table, but the rulebook is intentionally unchanged and the new log says its proposed updates are not in force until the owner approves them. Section 23.3 still says the architecture and rulebook are aligned and that a change to one updates the other in the same PR. Qualify that statement to distinguish pending proposals from approved rules, so the docs do not contradict each other.

- **[P2] Make the tenant-isolation proposal’s rule targets match its wording** — `docs/DECISIONS.md:1085`  
  The row lists `TEN-3 / TEN-4 / TEN-11`, but its proposed text says to add wording to `TEN-3` and `TEN-15`. The separate `TEN-13` row also omits D-167, although D-167 is mapped to TEN-13 elsewhere in the log. Please align the listed targets and proposed wording so the owner can approve the intended rule changes unambiguously.


=== #699
Answer:
## Findings

- **[P2] Don’t infer automatic payment is on when there is no subscription row** — `sql/zella_billing_stop_words.sql:111`  
  If the `SELECT ... INTO s` above finds no subscription, `s.metadata` is null, so the `COALESCE` defaults to `charge_automatically` and sets `v_on` to true. The function then stores `autoPayOn: true` and may tell the owner that the card will be retried, despite lacking that subscription fact. Require a matching subscription before setting `v_on` true, and add a regression test for an invoice with no matching subscription.

- **[P3] Bring the billing-email catalogue table into line with the new policy** — `docs/BILLING_EMAILS.md`  
  The new guidance says D3 and D4 no longer promise a pause and D5 is retired, but the existing catalogue table still describes D3 as leading up to a pause, D4 as the day before a pause, and D5 as a day-5 email. Update those entries so the document doesn’t give contradictory instructions.


=== #704
Answer:
- **[P1] Keep the switch check effective through the email send** — `sql/zella_invite_email_gate.sql:104-105`  
  The shared lock protects only the `zella_resend_invitation` database transaction; it is released before the client makes its separate `staff-invite` request. For example, if the switch is on when that RPC runs, it can reset the invitation’s status and expiry; the switch can then be turned off before `staff-invite` checks the gate. The gate will hold the email, but the invitation has already changed, despite the off-switch pop-up saying nothing changed. Similarly, both senders check the gate once, then do more work before calling Auth, so a switch-off after that check can still be followed by an email. Coordinate the resend mutation and send outcome, and ensure a switch-off cannot be followed by a send authorized only by a stale check. Add a test that switches off between the resend RPC and the email request.


=== #705
Answer:
- **[P1] Keep D-150 as a hard deployment gate** — `sql/zella_admin_staff_invite.sql:89-92`  
  The invite path checks `cancelled_at`, but does not refuse a business stopped for non-payment. The resend path has the same gap (`sql/zella_admin_staff_invite_manage.sql:75`). As written, an admin can create an invitation—and the email flow can send it—for a payment-stopped business, contrary to D-150. The deployment docs correctly say to hold R8 until the follow-up guard lands; keep that hold in force, or add the guarded checks and stopped-business tests before treating this as deployable.

- **[P2] Check protected membership before sending the invitation email** — `web/supabase/functions/staff-invite/logic.ts:136-140`  
  In platform-admin mode, the email is sent at lines 117-127 before `finalizeAsPlatformAdmin` checks whether the recipient has become an owner or Admin. The earlier membership check only rejects active members; a suspended or invited owner/Admin can therefore receive the email, after which the finalizer returns `MEMBER_ROLE_PROTECTED` and leaves the invitation unsent in the database. Check the target’s protected role before the external send, while retaining the finalizer check as the race-condition safeguard; add a test asserting no email is sent for a protected target.


=== #709
Answer:
- **[P1] Require an actual refusal for F-03 to pass** — `tests/tenant_isolation/proof_test.sql:171–172`  
  This branch reports `PASS` whenever the B record’s ID was not saved and its title was not returned. A trigger that silently clears or ignores the cross-business suggestion would therefore pass without refusing or recording the mismatch, despite the test’s stated acceptance rule. Require the expected tenant error (or a specifically authorized permission denial) rather than treating an unchanged value as proof of refusal.

- **[P2] Verify the routing-conflict alert in F-08** — `tests/tenant_isolation/proof_test.sql:136–138`  
  A `NULL` result is treated as proof that this conflict was refused, but `NULL` can also result from a lookup failure, and the case never checks for the alert required by the scenario. A broken implementation that returns `NULL` for all calls—or one that refuses this conflict but fails to alert—could pass. Verify that both fixture mappings resolve to their separate businesses, then assert the conflict-specific alert as well as refusal.

- **[P2] Don’t pass F-20 on any status other than `error`** — `tests/tenant_isolation/proof_test.sql:144–146`  
  The success branch checks only that B’s status is not `error`; a change to another status would be reported as “unchanged.” It also treats a silent no-op as success, although the test’s stated contract requires a refusal. Compare the relevant integration state before and after, and require the documented mismatch refusal or the explicitly permitted function-revocation error.

- **[P2] Align F-16’s “link cleared” success case with the refusal requirement** — `tests/tenant_isolation/proof_test.sql:206–208`  
  Clearing `gap_id` silently is reported as `PASS`, even though the file says cases pass only on a real tenant refusal and the stated target requires refusing and recording mismatches. Either require that refusal, or explicitly revise the target and assert that silent clearing is an approved behavior with an appropriate audit record.

- **[P2] Don’t count a disabled trigger as an F-10 guard** — `tests/tenant_isolation/proof_test.sql:238–240`  
  This guard-detection query doesn’t check `pg_trigger.tgenabled`. A disabled `zella_tenant_link_guard` still satisfies the `NOT EXISTS` test, so the schema check can report zero unguarded links even though the trigger won’t enforce isolation. Require a trigger state that fires for ordinary writes (for example, `O` or `A`); the UUID-array check already checks trigger enablement.


=== #715
Answer:
- **[P1] Revalidate legacy destinations before making a row sendable** — `sql/zella_dispatch_destination.sql:141-143`. These early returns skip destination validation whenever the destination, customer, business, and direction are unchanged. The migration deliberately leaves existing rows untouched, so a pre-migration outbound row with a mismatched destination can still pass a status-only update—such as requeuing it—and remain eligible for dispatch. For example, an old queued message for Customer A addressed to Customer B’s number would not be rejected by `UPDATE sms_messages SET status = 'queued' ...`. Validate rows when they transition into a sendable state (or otherwise ensure invalid legacy rows cannot be dispatched), while continuing to allow ordinary receipt and history updates.


=== #717
Answer:
- **[P2] Validate the model list when the function reads it** — `sql/zella_voice_model_list.sql:43`  
  `jsonb_array_elements_text` coerces non-string array elements to text, and the function only filters blanks. If the setting is later changed to a malformed list such as `["bad id!"]` (or `[42]` with `voice_llm_model` set to `"42"`), the function can treat that value as allowed and report the assistant ready. The migration validates the setting only when it is first applied; it does not protect subsequent setting changes. Validate the array’s element types and ID format in the function itself, and add runtime tests for malformed arrays.

- **[P3] Make the pre-apply check reject non-string array elements** — `tests/voice_model_list/pre_apply_check.sql:9-13`  
  This check also uses `jsonb_array_elements_text`, so a list like `[42]` becomes the text `"42"` and passes the ID regex. The migration correctly rejects non-string elements, meaning the pre-apply check can report every column as true even though applying the migration fails with `SETTING_MISSING`. Check each element’s JSON type before converting it to text, consistent with the migration’s validation.


