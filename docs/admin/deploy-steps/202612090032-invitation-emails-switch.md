## Invitation emails switch (#169 rebuild R6; D-113, D-145, D-146)

1. `sql/zella_live_switches.sql` and `sql/zella_platform_approvers.sql` first (Admin safety steps 2 and 2a: the second
   makes turning a switch on take the two Zella Voice owners, D-113; without it the file refuses), then
   `sql/zella_invite_email_gate.sql`. Approval needed
   (`NN-4`). The switch `auth_invite_emails_live` is added off; the senders still in production keep emailing until
   step 2. The file also changes `zella_resend_invitation` in place (D-187: while off, Send again is refused with
   `INVITE_EMAILS_OFF` and changes nothing). It accepts production's version and the versions `zella_date_cosmetics.sql`
   and `zella_invitation_resend_authorization.sql` make (alone or both), so apply those two first when they are approved;
   applied after this file they refuse (VERSION_MISMATCH, nothing changes) until their guards are rebuilt. From this step
   `zella_resend_invitation` changes nothing (D-199): Send again's checks, limits and re-dating move to the new server
   only `zella_staff_invite_resend`, which the new `staff-invite` calls. So deploy `staff-invite` (step 2) and the web
   build (step 3) right after: until then the old Team page's Send again re-dates nothing.
   `zella_staff_invite_resend` counts the day limit on the business's own day once `zella_date_cosmetics.sql` gives
   `zella_rate_limit_day` (as that file's `zella_resend_invitation` does), and on a rolling day until then.
2. Deploy `staff-invite` and `owner-provision-business` together. From then on no business invitation is emailed while
   the switch is off: Finish setup still switches the business on, the invitation is saved, not emailed, and a dry run
   is recorded (D-145). Deployed before step 1, every business invitation answers that the switch couldn't be checked
   and sends nothing. Zella Voice admin invitations are not affected (D-146).
3. The web build (the "Saved, not emailed" words on the Team page, Create business, the business page and Settings,
   Business onboarding).
4. The switch stays off until launch (D-145): production may be sending owner invitations today, and from step 2 they
   are saved, not emailed. At launch the owner turns it on once (two owners, Live switches), its own approval.

Verify: `select value from platform_settings where key = 'auth_invite_emails_live';` (false). Rollback: the previous
`staff-invite` and `owner-provision-business` first, then `sql/rollback/zella_invite_email_gate_rollback.sql` (refuses
while the switch is on or a request waits; keeps the dry run records; puts `zella_resend_invitation` back exactly as it
archived it, refusing if it was changed since). Roll this file back before rolling back `zella_date_cosmetics.sql` or
`zella_invitation_resend_authorization.sql`.
