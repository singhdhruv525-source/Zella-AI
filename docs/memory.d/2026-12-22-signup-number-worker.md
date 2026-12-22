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
- Tests: `tests/signup_provision/run.sh` (isolated DB): the number and audit checks were written first and failed first.
  The worker's own Deno tests (`signup-number-worker/index_test.ts`, a fake Telnyx) were written **after** the worker's code.
