=== #671
Answer:
## Findings

- **[P2] Serialize rollback with payment-stop switch requests and approvals** — `sql/rollback/zella_payment_stop_rollback.sql:15`  
  The rollback takes `zella_schema_change` but not the switch’s advisory lock. A concurrent `zella_live_switch_request_on` can therefore pass the catalog check and create a request after the rollback checks for waiting requests. The rollback may then remove the catalog row while leaving that request open; a later approval can recreate `payment_stop_live = true` even though its catalog entry has been removed. Acquire the same per-switch lock used by the live-switch functions before checking the setting and requests, and hold it through commit, so a request or approval either finishes before the checks or sees the switch is gone.


=== #676
Answer:
## Findings

- **[P1] Check the destination business when an update moves a row** — `sql/zella_payment_stop_writes.sql:284–290`  
  The guard checks only the row’s old `business_id` on updates. A user who is an active member of both business A and business B can therefore move a row from A to stopped B: the guard checks A, while row-level security allows the update because the user belongs to both businesses. This lets data be added to the stopped business despite the guard. When `business_id` changes, also check the destination business—but only after confirming the caller is a member of it, so a non-member cannot use the error to probe payment status.


=== #679
Answer:
### Findings

- **[P2] Prevent a second urgent alert after the first is resolved** — `sql/zella_payment_stop_calls.sql:190–192`  
  The date-based `dedupe_key` only deduplicates alerts while an alert is open: `zella_platform_alert`’s conflict handling uses the partial unique index for rows where `status <> 'resolved'`. If staff resolve the alert and calls continue to arrive that day, a later call creates another urgent alert for the same business and date. That conflicts with the stated “once a day per business” behavior. Check for an existing alert for that business/date including resolved alerts, or use persistent daily deduplication; add a test that resolves the alert and triggers another call the same day.

- **[P3] Remove the stale “Open for build” statement** — `docs/ARCHITECTURE.md` (REQ-BIL-33)  
  The updated paragraph still says what callers hear is “Open for build (D-76),” then immediately specifies that calls forward to the business’s fallback number. Since this PR implements that decision, update the earlier wording to avoid contradicting the new behavior.


=== #682
Answer:
## Findings

- **[P2] Count payment-stop checks even when message-only is already active** — `sql/zella_payment_stop_automations.sql:62`  
  This early return skips `zella_payment_stop_note` for a business that is both in `business_message_only` and stopped for non-payment. Its automations are still blocked, but those checks are absent from `payment_stop_events`, contrary to the requirement that every check for a stopped business be counted. Record the payment-stop check before returning the combined result, and add a test for a business in both states.

- **[P2] Show the pause label in the mobile callback queue** — `web/src/BusinessCallbacks.jsx:300`  
  The new label is applied in the desktop table branch, but the phone-specific branch renders callback rows separately and never uses it. A payment-stopped callback therefore remains unlabeled in the mobile queue unless the user opens its details. Render the pause label in that branch as well.


=== #683
Answer:
- **[P2] Gate page-level write actions while the payment stop is active** — `web/src/BusinessApp.jsx:185`  
  The new `!stopped` condition gates shared actions, but the Calendar and Tables pages still expose their own write controls. For example, Calendar still offers **New appointment** and lets users book from an empty time slot; Tables still offers **Walk in** and seating actions based on the user’s role alone. R12b will reject guarded writes, so users encounter failed actions instead of the promised read-only experience. Pass the stop state to these pages and hide or disable their write controls while stopped.


=== #691
Answer:
## Findings

- **[P2] Verify that the Stripe handler actually persists `collection_method`** — `sql/zella_payment_stop_renewal.sql:62–64`  
  The prerequisite check only searches the handler definition for the text `'collection_method'`. A future or incompatible handler could contain that text in a comment or read-only expression without writing the value to subscription metadata. The migration would then apply, but `zella_payment_stop` would never detect automatic payment off. Fail closed by checking an exact supported handler version or a specific metadata-write pattern.


