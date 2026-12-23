# Staff invitations from the admin business page (D-150, D-151, D-173; #705): deploy steps

## Where this stands (23 Dec 2026): read this first

The payment stop, the invitation emails switch and the resend order are all in production now, so the gates below are met. Left, in this
order, each with its own approval: `sql/zella_admin_staff_invite.sql`, `sql/zella_admin_staff_invite_manage.sql`, then
`sql/zella_staff_joined_owners.sql`. The last goes after `sql/zella_invitation_keeps_role.sql` (pending), which refuses once it is applied.
`sql/zella_date_cosmetics.sql` is applied, so step 4 below is done: both files count the 60 a day on the business's own day
(`zella_rate_limit_day`), the counter the business app uses. No screen uses any of this yet: the People tab part needs the owner's
approval of a mock-up.

## Staff invitations from the admin business page (#169 rebuild R8; D-113, D-115, D-150, D-151)

**Gate (D-150, owner-reviewer and CodeAnt, 5 Dec 2026): nothing in this section is applied or deployed before
`sql/zella_payment_stop.sql` (R12a, #671) is applied.** The payment stop write guard (#676) lets Zella Voice admins
and the server key through on purpose, so the R8 functions check the stop themselves: invite and Send again refuse
`PAUSED_FOR_PAYMENT` while the stop is enforced (nothing saved, no notice, no limit counted) and record a dry run while
it isn't. `sql/zella_admin_staff_invite.sql` and `sql/zella_admin_staff_invite_manage.sql` stop with
`PAYMENT_STOP_MISSING`, changing nothing, until `zella_payment_stop` and `zella_payment_stop_note` exist, so the gate
can't be skipped. staff-invite's admin path asks `zella_payment_stop_note` again right before Auth and sends nothing
while the stop is enforced or can't be read.

1. `sql/zella_invite_email_gate.sql` (R6) first, then `sql/zella_resend_lock_order.sql` (#722: the business app's Send
   again counts hour then day; `sql/zella_admin_staff_invite_manage.sql` stops with `RESEND_ORDER_MISSING` until it is
   applied), then `sql/zella_admin_staff_invite.sql`, then
   `sql/zella_admin_staff_invite_manage.sql`, then `sql/zella_staff_joined_owners.sql` (changes only who is told
   "joined your team"). Approval needed for each (`NN-4`). The first file stops with
   `OPEN_DUPLICATES` if a business already has two open staff invitations for one email: a person resolves them first.
2. Deploy `owner-provision-business` (`member_invite`, `member_invite_cancel`) and `staff-invite` (`asPlatformAdmin`, and
   its Send again: `resend` with a reason runs `zella_admin_staff_invite_resend` right before the email, D-199, D-187; the first send counts its email limits in `zella_admin_staff_invite_send_step`). Deployed before step 1, the actions answer that the database update is needed and save nothing.
3. The web build (People tab).
4. When `sql/zella_date_cosmetics.sql` is applied it moves the business app's 60 a day counter to the business's own day
   (`zella_rate_limit_day`); the admin functions still count a rolling day on the old key, so update them in the same
   release.

Rollback: the previous web build and edge functions, then `sql/rollback/zella_staff_joined_owners_rollback.sql`,
`sql/rollback/zella_admin_staff_invite_manage_rollback.sql`, then `sql/rollback/zella_admin_staff_invite_rollback.sql` (which refuses, `ROLLBACK_IN_USE`, while Send again is still there)
(every invitation, notice and audit row stays; it puts production's `zella_team_capacity_trg` back exactly; the reasons
table `staff_invitation_admin_reasons` is dropped only while it is empty).
