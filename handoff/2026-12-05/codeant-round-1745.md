=== #689
Answer:
- **[P1] Don’t gate the prepaid plan-period grant on payment of the usage invoice** — `docs/PAYMENTS_ARCHITECTURE.md:345-347`  
  A7.2 says the renewal invoice can include pay-as-you-go charges in addition to the plan credit (`:328`). With automatic payment off, any positive usage balance leaves that `send_invoice` invoice open, so Stripe won’t emit `invoice.paid` until the owner pays it. The early plan bill may already be paid, yet this grant rule would delay the new period and its allowances. Grant the plan period based on the verified early-bill payment and renewal boundary, independently of whether the usage balance is paid, or separate the usage invoice.

- **[P2] Make the G-03 outbox order match A7.2** — `docs/PAYMENTS_ARCHITECTURE.md:850`  
  G-03 lists the chain as “item, invoice, finalize, credit item,” but A7.2 requires creating the draft invoice with pending items excluded, attaching the plan item, creating the credit, and only then finalizing (`:320-323`, `:338-342`). Following G-03 could leave the early invoice without its plan item or finalize it before the credit exists, contradicting the safety rule. Correct the sequence in G-03.


=== #703
Answer:
1. **[P2] Let a refused credit step proceed through withdrawal cleanup** — `sql/zella_prepaid_bills.sql:292-295`  
   When a `prepay_credit` request is in flight as a bill is withdrawn, a non-retryable Stripe refusal leaves its outbox row `held`; the failure handler then calls `zella_prepaid_bill_advance`. This check treats *any* held credit command as unresolved, so advance returns without deleting the draft. The sweep only revisits held rows whose error indicates a lost reply, so this known refusal is never processed again and the bill remains stuck in `voiding`. Limit this held-row check to lost replies; a refusal confirms the credit was not created and should allow cleanup to continue.

2. **[P2] Restrict extra-line prices to those accepted by the renewal binder** — `sql/zella_prepaid_bills.sql:230-238`  
   The sweep treats an extra-line price as known whenever a same-business `price` link with a non-null amount exists. But the renewal binder accepts extra-line prices only when `local_kind` is `extra_location_price` or `extra_phone_number_price`. A stale or mismatched link with another `local_kind` can therefore be billed early, then cause the renewal invoice to fail binding, leaving the paid bill unmatched and the period unopened. Validate the extra-line link’s `local_kind` against the binder’s accepted set and raise the blocked alert otherwise.


=== #708
Answer:
- **[P2] Re-check whether a top-up is still owed when its Stripe step fails** — `sql/zella_prepaid_changes.sql:765–780` (failure handler at `855–856`). A downgrade can make a top-up unnecessary while its Stripe command is already `sending`. The correction tick deliberately waits for that command, then finishes the swap and clears `correct_due`. If Stripe subsequently refuses the top-up command, `zella_prepaid_topup_owed` unconditionally marks it `owed` without checking whether the new total is now at or below the amount already paid, and it does not advance the bill tick. The bill is then `paid` with no pending correction or held changes, so the sweep will not revisit it; the false debt and renewal alert can persist. Re-evaluate `zella_prepaid_topup_unneeded` in the failure path and clear/resolve the owed state when the top-up is no longer needed.


=== #715
Answer:
- **[P2] Enforce the dedupe binding on email retry updates** — `sql/zella_dispatch_destination.sql:163-176`  
  The retry binding is checked only when `tg_op = 'INSERT'`. But `sql/zella_business_email_send.sql` changes failed-email retries to **UPDATE** the existing row, including `to_email = p_to`, then set it back to `queued`. The guard checks that the new address is currently valid for the customer or an active member, but never compares it with the row’s original destination. A retry using the same dedupe key can therefore redirect a failed email to a different valid recipient—for example, another active member for a customerless owner email—despite the stated invariant that retries stay bound to the first destination. Apply the binding check to requeue updates as well, and add a test that retries a failed row to a different otherwise-valid destination.


