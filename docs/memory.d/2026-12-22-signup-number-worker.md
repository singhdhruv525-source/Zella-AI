# Signup number search and automatic approval identity (22 Dec 2026, D-356)

- Built, not applied (in `sql/zella_signup_provision.sql`, pending): the number search worker `signup-number-worker`
  (edge function, fake Telnyx in tests) and the system actor "Zella Voice automatic approval" for automatic approvals.
- Design: the permission identity stays the owner who switched `signup_auto_approve_live` on, so the applied checks
  (`telephony.manage`, `zella_platform_is_approver`) keep working. The audit row keeps that owner in `user_id`; a trigger
  adds the label "Zella Voice automatic approval" and `enabled_by`, only inside the job's own transaction.
- Lesson: the first version trusted a session setting and emptied `user_id`; a test showed that anyone able to set it
  could hide their own action. A setting may point at a record, never prove anything: the proof is the transaction id on
  the job's row, which only server functions write.
- Lesson: the applied `zella_number_order_finish` already assigns the number, so the signup's finish assigns only when
  the number isn't on the business yet (a second assign is ALREADY_ASSIGNED).
- Lesson: the Telnyx purchase code moved to `web/supabase/functions/_shared/telnyxNumbers.ts`, shared by
  owner-provision-business and the worker, so there is one purchase path.
- Lesson: "a unique order key" protects our own records, not the provider. Telnyx's `POST /number_orders` has no
  idempotency key (their documentation, read 22 Dec 2026), so a lost answer is reconciled by `customer_reference` before
  anything is sent again (`number_order_attempts`; `_shared/telnyxNumbers.ts`, both callers).
- This was a documentation check with fakes that answer as documented. Nothing was tested against the real Telnyx. Not
  documented, so handled either way: whether a state comes back as "TX" or "Texas", and how soon a new order is listed.
- `owner-provision-business` is deployed with the older purchase code (version 40, checked read only 22 Dec 2026): it never
  repeats a purchase by itself, but leaves a lost answer to a person and a crash unnoticed. `number_orders_enabled` is
  off and `number_orders` is empty, so nothing was ever bought through it. Redeploy it before turning the switch on.
- Tests: `tests/signup_provision/run.sh` (isolated DB): the number and audit checks were written first and failed first.
  The worker's own Deno tests (`signup-number-worker/index_test.ts`, a fake Telnyx) were written **after** the worker's code.
  The purchase safety tests (one order for one purchase, both callers and the database) were written first and failed first.
