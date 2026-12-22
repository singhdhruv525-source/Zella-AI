# Signup number search and automatic approval identity (22 Dec 2026, D-356)

- Built, not applied (in `sql/zella_signup_provision.sql`, pending): the number search worker `signup-number-worker`
  (edge function, fake Telnyx in tests) and the system actor "Zella Voice automatic approval" for automatic approvals.
- Design: the permission identity stays the owner who switched `signup_auto_approve_live` on, so the applied checks
  (`telephony.manage`, `zella_platform_is_approver`) keep working; a transaction-local setting plus a trigger on
  `audit_logs` records that person's rows as the system actor. Known limit: `number_orders.requested_by`/`decided_by`
  still hold that owner's id.
- Lesson: the applied `zella_number_order_finish` already assigns the number, so the signup's finish assigns only when
  the number isn't on the business yet (a second assign is ALREADY_ASSIGNED).
- Lesson: the Telnyx purchase code moved to `web/supabase/functions/_shared/telnyxNumbers.ts`, shared by
  owner-provision-business and the worker, so there is one purchase path.
- Tests: `tests/signup_provision/run.sh` 113/0 (isolated DB; the 29 new checks failed first against the old file);
  Deno `signup-number-worker` 9/0, owner-provision-business 574/0; release rehearsal passed.
