=== #689
Answer:
- **[P1] Preserve the prepaid credit if payment wins the void race** — `docs/PAYMENTS_ARCHITECTURE.md:394-403`. The replacement flow queues deletion of the subscription’s credit alongside voiding the old invoice. If the owner’s payment completes first, Stripe refuses the void, but the credit may already be deleted. The paid-invoice branch handles only the price difference and doesn’t restore the credit, so the renewal invoice can charge the full plan price again even though the early bill was paid. Void first, then delete the credit only after Stripe confirms the invoice was voided; if Stripe reports it paid, retain or recreate the appropriate credit and reconcile the difference.


=== #702
Answer:
- **[P2] Refresh the payment-stop state while the panel is open** — `web/src/billing/PaymentsPanel.jsx:38`  
  `loadStop()` is only called by the initial `fetchAll()` and explicit `load()`; changing Auto pay refreshes only the Auto pay status. If the server’s stop state changes while this panel remains mounted—for example, the renewal passes unpaid, or the owner pays from another tab—the alert and renewal-date wording can remain stale. Refresh the stop state after relevant actions and when the page regains focus (or periodically), so the panel reflects the server’s current answer.


=== #703
Answer:
- **[P2] Continue withdrawal cleanup when an in-flight issue step fails** — `sql/zella_prepaid_bills.sql:638-640`  
  If the subscription changes to auto-pay or cancellation while `prepay_invoice` or `prepay_item` is sending, the trigger moves the bill to `voiding`. If Stripe then refuses the request, this handler only changes bills still in `issuing`; it does not call `zella_prepaid_bill_advance` for the already-`voiding` bill. The bill can remain stuck, leaving a draft behind if the invoice was created. A lost `prepay_invoice` reply has the same gap: the sweep’s lost-issuance branch requires `p.status = 'issuing'`, so it won’t reconcile or clean up that withdrawn bill. Please advance cleanup from this failure path for `voiding` bills and handle lost invoice replies in that state.


=== #704
Answer:
- **[P1] Re-check the switch at the owner-email dispatch boundary** — `web/supabase/functions/owner-provision-business/owner_invite.ts:126`  
  Finish setup checks the switch before claiming the invitation, then later calls `sendInvite`. If a Zella Voice owner turns the switch off during that gap, the owner invitation is still emailed while the switch is off. The admin resend path has the same gap: it checks at `index.ts:2844`, then claims the invitation and calls `sendOwnerEmail` at `index.ts:2878`. Unlike the staff-invite path, neither owner path checks again just before handing the email to Auth. Re-check there and ensure an off result leaves the invitation unchanged.


=== #705
Answer:
- **[P1] Recheck the payment stop before sending the invitation email** — `web/supabase/functions/staff-invite/logic.ts:82-90`  
  The new platform-admin path checks permission and invitation role, but it does not check the business’s payment-stop state before the later email dispatch. The SQL invite and resend functions check the stop when they write; that does not protect this endpoint if the stop is enabled after the invitation is saved, or if the endpoint is called directly for an existing open invitation. The email can still be sent while the business is paused. Check the stop at the dispatch boundary and refuse before calling Auth.

- **[P2] Serialize seat checks when reopening invitations** — `sql/zella_admin_staff_invite_manage.sql:95-97`  
  Reopening a failed or expired invitation checks capacity, then updates the invitation, but holds no business-level lock. Two concurrent resends for different addresses can both see the same available seat and both reopen; the capacity trigger checks inserts, not these updates. Lock the business while checking capacity and reopening, so parallel resends cannot exceed the plan’s seat limit.


=== #708
Answer:
- **[P1] Treat an unknown credit as live at the change gate** — `sql/zella_prepaid_changes.sql:210-212`  
  G-03 marks a credit `unknown` when Stripe’s reply is lost past its idempotency window. If that happens while an initial bill is being issued, the bill can become `failed`; neither `unknown` nor `failed` matches this predicate. A later confirm therefore queues the upgrade or extra-line update directly, even though the credit may still exist at Stripe and be swept into its invoice. Include unresolved credits in the gate’s live-bill handling and keep the change held until the credit is reconciled.

- **[P2] Don’t release held changes after a bill is withdrawn** — `sql/zella_prepaid_changes.sql:407-418`  
  `zella_prepaid_bill_withdraw` changes the bill to `voiding` but leaves `waiting_changes` intact. Once the credit deletion is answered, `v_free` can still be true for a `voiding` bill, so this loop releases a held subscription update. That contradicts the withdrawal path’s stated behavior that held commands are never sent, and can cause a change to be applied after cancellation. Discard or otherwise resolve the held changes on withdrawal, and prevent the tick from releasing changes for voiding or void bills.


=== #709
Answer:
## Findings

- **[P2] F-10 can pass without verifying that UUID-array guards enforce tenant ownership** — `tests/tenant_isolation/proof_test.sql:265-269`  
  The array check accepts any enabled trigger whose function source merely mentions the column name. A no-op trigger that reads `new.resource_ids` or `new.table_ids` would satisfy this check without validating that the referenced rows belong to the same business. Since F-10 is intended to close this class of gap, please verify the guard’s actual behavior with mixed-business array values, or check for a specific, validated guard implementation.

- **[P2] F-19 can mistake a commented-out audit call for an audit write** — `tests/tenant_isolation/proof_test.sql:312-318`  
  The source regex searches `pg_get_functiondef` for audit-writer names but does not distinguish executable code from comments. A comment such as `-- perform zella_actor_audit(...)` could therefore satisfy the audit-write check. Strip comments before matching, or assert the relevant audit behavior directly.

- **[P2] F-16 can pass when the inserted knowledge item is not visible to the follow-up SELECT** — `tests/tenant_isolation/proof_test.sql:224-230`  
  If the `INSERT ... RETURNING id` succeeds but the subsequent `SELECT gap_id` returns no row (for example, because a policy hides it), the scalar subquery evaluates to `NULL` and the case reports a pass. Check that the row is actually visible/present before interpreting a null `gap_id` as the database’s intended value.


=== #715
Answer:
- **[P1] Revalidate destinations if contact or membership data changes before dispatch** — `sql/zella_dispatch_destination.sql:145–148`  
  The guard validates a message when it is written, but it does not run when the referenced customer’s phone/email changes or a no-customer recipient’s membership is suspended. A queued message can therefore pass this guard, have its destination cease to match the current customer or active member, and still be sent by the worker using the original `p_to`. Revalidate at the actual dispatch boundary or invalidate pending messages when their destination source changes; add a test that changes the contact or membership after logging but before sending.


=== #717
Answer:
- **[P2] Alert when the model setting is missing before claiming work** — `n8n/src/knowledge-draft-plan.js:7-8` (same issue in the review and call-intelligence planners). The existing claim functions return no work when their model setting is absent (`sql/zella_model_defaults.sql`), so the planner never receives an item and this new error—and therefore the Failure Alert—never runs. The work can remain pending without the alert described in the PR. Add a configuration check or an explicit claim-result path that raises an alert, and test the workflow with a missing setting rather than only calling the planner directly.

- **[P2] Move the transcriber model list too, or narrow the stated scope** — `sql/zella_voice_model_list.sql:42-49`. This migration removes the hard-coded LLM list, but the resulting `zella_assistant_config` still contains the hard-coded transcriber model catalog (`v_deepgram_models` in `sql/zella_voice_assistant.sql`). That leaves model IDs in the function after the migration, contrary to the PR’s broad AI-19/REL-11 claims. Move that catalog to settings as well, or explicitly scope and qualify the policy and documentation.


