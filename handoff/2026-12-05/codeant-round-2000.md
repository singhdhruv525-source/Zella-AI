=== #705
2026-12-05T19:29:45Z

### Findings

- **[P2] Keep the shared invitation-counter lock order consistent** — `sql/zella_admin_staff_invite_manage.sql:114-115`  
  Admin Send again acquires the hourly counter before the daily one. The existing business-app `zella_staff_invite_resend` acquires the daily counter first and then the hourly counter (`sql/zella_invite_email_gate.sql:160-166`). If both paths resend invitations for the same business concurrently while using the same daily counter, each can hold one counter while waiting for the other; PostgreSQL will abort one request with a deadlock. Use the same order in both paths and add a cross-path concurrency test.

- **[P2] Check that an existing index is valid before accepting it** — `sql/zella_admin_staff_invite.sql:80-87`  
  The preflight compares `pg_get_indexdef`, but that does not establish that the index is valid and ready. If an invalid index with this name and definition exists—for example, after a failed concurrent index build—the duplicate scan is skipped and `CREATE UNIQUE INDEX IF NOT EXISTS` will skip rebuilding it. The migration can therefore succeed without enforcing the one-open-invitation rule. Check the corresponding `pg_index` validity/readiness flags and refuse or repair an invalid index.


=== #715
2026-12-05T19:29:09Z

## Findings

- **[P1] Revalidate queued destinations when they are dispatched** — `sql/zella_dispatch_destination.sql:192`  
  This validates a destination when a message row is inserted or updated, but the customer’s phone/email or a member’s contact details and membership status can change while the message remains `queued`. Those changes do not touch `sms_messages` or `email_messages`, so the guard does not run again; the worker can still send to the now-stale destination. For example, a customer’s old number could be reassigned to another business’s customer before the queued reminder is sent. Revalidate against the current customer/member record at the final claim/send boundary, or otherwise ensure source-record changes make affected queued rows unsendable. Add a test that queues a valid message, changes the destination owner or deactivates the member, and verifies it cannot be dispatched.


=== #721
2026-12-05T19:30:11Z

- **[P2] Show the direct owner switch-off path** — `docs/ARCHITECTURE.md:3142`  
  The diagram routes switch-off through “Another admin asks to stop,” an alert, and then the owner’s typed `OFF`. But the prose below says an owner can switch it off directly; the ask-and-alert process applies to other admins. Add a separate owner-start path so the diagram doesn’t imply that an admin request is required before an owner can turn a switch off.


=== #689
2026-12-05T19:38:09Z

- **[P1] Remove or mark the 30-day nonpayment cancellation as historical** — `docs/PAYMENTS_ARCHITECTURE.md:2274`  
  The new A8 state machine says that after 30 days unpaid, a person is alerted and **nothing is cancelled or deleted automatically**; G-20 repeats that policy. Part B’s state machine still says `paused_nonpayment --> cancelled: 30 days unpaid`, and the conflict is not identified in A17. That leaves the detailed reference instructing an automatic cancellation contrary to the stated policy. Please remove the transition or clearly label it as retired.

- **[P1] Apply the $0 renewal email exception throughout the event rules** — `docs/PAYMENTS_ARCHITECTURE.md:2820`  
  A7.2 and `docs/BILLING_EMAILS.md:69, 83–84` say a $0 renewal invoice carrying the early-bill credit sends neither C1 nor C3, even if the early bill is unpaid. But the new `invoice.paid` mapping ends with “then the Paid email,” and §6.11 at `docs/PAYMENTS_ARCHITECTURE.md:1991–1992` also describes invoice-finalized and invoice-paid emails generally. As written, someone implementing the detailed event table could send a “Paid” email for the $0 renewal while the actual plan bill remains unpaid. Add an explicit C3 suppression for that renewal case in the event mapping and §6.11.


=== #699
2026-12-05T19:38:55Z

## Findings

- **[P1] Don’t promise another retry after Stripe has exhausted its retries** — `sql/zella_billing_stop_words.sql:156`  
  This message is shown whenever automatic payment is on, even if the invoice has no `next_payment_attempt`. On the final failed attempt, Stripe can leave that field null; the notification would still tell the owner, “We will try your card again over the next few days,” potentially delaying payment while service remains stopped. Check that Stripe has scheduled another attempt as well as checking `v_on`, and direct the owner to pay in Settings > Billing when no attempt is scheduled. Add a test for an automatic-payment failure with no `next_payment_attempt`.


=== #671
2026-12-05T19:39:39Z

- **[P1] Fail closed if the switch setting already exists as `true`** — `sql/zella_payment_stop.sql:56–57`  
  If `platform_settings` already contains `payment_stop_live = true` before this migration adds the key to `live_switch_catalog`, both `ON CONFLICT DO NOTHING` clauses preserve that value. The catalog insertion then makes the switch visible to the stop check, which will enforce it without the two-owner approval. Before adding the catalog entry, distinguish a first install from a rerun: on first install, reject or reset a pre-existing `true` value; preserve an approved value only when the switch was already installed.


=== #676
2026-12-05T19:39:05Z

- **[P1] Preserve the authenticated offboarding path while the stop is active** — `sql/zella_payment_stop_writes.sql:294–296`

  This exception only allows a `business_members` update when `status` is the sole changed field. The existing authenticated `zella_offboard_member` RPC updates both `status = 'suspended'` and `accepts_work = false`, so this guard raises `PAYMENT_REQUIRED` and prevents the member from being removed. Its subsequent reassignment or cleanup writes to guarded tables would also be refused. That conflicts with the stated D-132 exception and can leave access in place during a payment stop.

  Add a narrowly scoped exception for the validated offboarding operation and its cleanup writes, or otherwise ensure the actual RPC can complete safely. The current test checks only a direct status-only update, so it misses this path.


=== #679
2026-12-05T19:39:29Z

- **[P2] Use one payment-stop result for both accounting and routing** — `sql/zella_payment_stop_calls.sql:179–180`  
  `zella_payment_stop_note` already checks the stop and returns that result, but its return value is discarded; `zella_call_gate` then checks again. If the subscription status or live switch changes between those reads, the call can be enforced by the gate without being recorded as stopped (or recorded as a dry run while the gate enforces it). Reuse one payment-stop result for both the call decision and its event count so the audit record matches the routing decision.


