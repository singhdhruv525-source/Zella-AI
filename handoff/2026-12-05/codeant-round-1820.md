=== #689
Answer:
## Findings

- **[P1] Add the prepaid-bill case to the detailed `invoice.paid` routing** — `docs/PAYMENTS_ARCHITECTURE.md:351`  
  A7.2 says an `invoice.paid` event with `billing_reason: manual` for the early bill opens the new plan period. But §16.5’s routing at line 2787 maps `manual` only to final pay-as-you-go invoices and says other reasons are quarantined. Without an explicit prepaid-bill exception in the detailed reference, an owner who pays the early bill could remain stopped. Please update the §16.5 mapping and identify this Part A/Part B disagreement in A17.

- **[P2] Don’t rely on Stripe idempotency keys for the credit-item `DELETE`** — `docs/PAYMENTS_ARCHITECTURE.md:360`  
  Stripe’s idempotency-key mechanism applies to `POST` requests, not `DELETE`. The design describes `prepay_credit_delete:{item}` as protecting this deletion during retries, but that key won’t provide Stripe-side deduplication. Please specify how the worker reconciles a lost delete response—such as retrieving the item and treating an already-absent/deleted item as success—and avoid presenting the DELETE key as Stripe idempotency protection.

- **[P2] Remove or qualify the stale five-day trial-failure rule** — `docs/PAYMENTS_ARCHITECTURE.md:1422`  
  The retained §6.2 flow says a failed trial-end charge follows the “same retries and 5-day pause as §6.3.” That conflicts with the new A6/A8 design and D-63, which say service stops at the first failed plan payment. Please update this line or clearly mark it as historical behavior, as §6.3 does.

- **[P2] Complete the email catalogue for the new early-bill flow** — `docs/BILLING_EMAILS.md:233`  
  The new test text requires early-bill reminders, while A7.2 also specifies a 3-day reminder, a “Paid in advance” notice, and a renewal-date stop notice. The email catalogue still has no explicit 3-day early-bill trigger or entries specifying those messages’ conditions and content. Please add them to the catalogue (or explicitly map them to existing email types) so the design and implementation tests have a single source of truth.


=== #699
Answer:
- **[P2] Evaluate the payment-stop check once** — `sql/zella_billing_stop_words.sql:127`  
  This expression calls `zella_payment_stop($1)` twice, then combines `stopped` from one result with `enforced` from the other. If the check is volatile or its underlying state changes between evaluations, the combined result could claim a stop that no single check result reported as both stopped and enforced. Store the JSON result once, then derive `v_stopped` from that result.


=== #703
Answer:
- **[P1] Use a supported parameter to set the invoice due date** — `sql/zella_prepaid_bills.sql:271`  
  The outbox sends `due_date` in the `POST /v1/invoices` create request. Stripe’s invoice-create API uses `days_until_due`; `due_date` is not a create parameter. The fake Stripe accepts `due_date`, so the tests won’t catch a rejection by the real API. If Stripe rejects the request, the bill is left `held` and won’t be reissued for that period, so the early-billing flow never reaches the invoice, item, or credit steps. Use the supported create parameter and, if the due date must match the renewal timestamp exactly, add an invoice-update step before finalizing; also make the fake validate the real API contract.


=== #704
Answer:
- **[P2] Preserve the business-local daily resend limit** — `sql/zella_invite_email_gate.sql:158–160`  
  This migration accepts the `zella_resend_invitation` version from `zella_date_cosmetics.sql`, whose daily cap uses `zella_rate_limit_day(..., business_id)` and therefore follows the business’s local day. The new `zella_staff_invite_resend` instead always uses `zella_rate_limit(..., 60, 86400)`, a rolling 24-hour window. After migrating from that supported version, Send again silently changes the daily-limit behavior. Preserve the local-day helper for that version, or otherwise ensure the server step applies the same daily-limit rule.


=== #705
Answer:
- **[P2] Verify the invitation was created through the admin flow before sending in platform-admin mode** — `web/supabase/functions/staff-invite/logic.ts:118`

  The `pending` status does not identify an admin-page invitation: the business app also creates invitations in `pending` status before calling `staff-invite`. As a result, a caller with `businesses.manage` can submit one of those business-app invitation IDs with `asPlatformAdmin: true`; this branch accepts it without the admin invite’s reason or its `staff_invited` audit record, then finalizes it as a platform-admin send. That can misattribute the send and bypass the intended admin-flow provenance checks. Check for a durable admin-origin marker (for example, the matching `staff_invited` audit row with `by = 'platform_admin'`) before dispatching, rather than treating `pending` as proof of origin.


=== #709
Answer:
- **[P2] F-03 can pass on a lost function grant — `tests/tenant_isolation/proof_test.sql:194`**  
  The exception handler covers both the `record_suggested_id` update and the later call to `zella_appointments_needing_record`. `v_control` only proves that the manager can update `title`; it does not prove that a `42501` came from the protected-column update. If the suggestion update is still allowed and saves Business B’s ID, but execution of the read function is denied, this handler classifies that permission error as a tenant refusal and records a **PASS** without checking the saved ID. Handle the update’s permission error separately, and only accept it when it identifies the protected column; then require the read function to execute and verify its result.


=== #712
Answer:
- **[P1] Handle `PUBLIC` as an ACL grantee, not a role name** — `sql/zella_tenant_mismatch_log.sql:84–86` (and the table-grant check at lines 119–124). `PUBLIC` is a pseudo-role, not an ordinary database role, so passing `'public'` to `has_function_privilege` or `has_table_privilege` can fail with `role "public" does not exist`. Once the migration has been applied, this check runs on the next apply; the table fingerprint uses the same approach, so the pre-apply check and rollback are affected too. As a result, the advertised second apply and rollback can fail. Inspect the ACL entries for the `PUBLIC` grantee separately (for example, grantee OID `0`) and use the privilege helpers only for actual roles.


=== #715
Answer:
- **[P1] Make queued messages unsendable when customer deletion clears their customer ID** — `sql/zella_dispatch_destination.sql:150–157`

  When the customer FK uses `ON DELETE SET NULL`, this branch treats the cleared `customer_id` as an allowed cleanup. For a message already in `queued`, the status condition at line 155 also passes; because the destination is unchanged, line 156 returns before `zella_dispatch_destination_ok` checks whether that now-customerless destination belongs to an active member. The row therefore remains `queued` and can still be sent to a destination that is no longer verified for it—including a number or address belonging to another business’s customer.

  Preserve the history, but make a queued row non-sendable on this cleanup (or otherwise revalidate it before dispatch). The test around customer deletion should also assert that the queued message cannot remain sendable; case 44 currently checks only that its history and destination remain.


