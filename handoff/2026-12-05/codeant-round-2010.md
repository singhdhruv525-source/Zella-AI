=== #705
2026-12-05T20:01:41Z

### Findings

- **[P2] Keep Send again’s email-switch check and invitation update consistent** — `sql/zella_admin_staff_invite_manage.sql:123–131`  
  This function reopens the invitation, resets its expiry and reminders, consumes the invitation limits, and writes an audit row before the separate `staff-invite` request sends the email. If `auth_invite_emails_live` is switched off after this function commits but before that request reaches its email gate, `sendInvitation` returns `emailsOff` without undoing those changes. The result is a Send again operation that reports no email was sent but still changed the invitation, contrary to the stated D-187 behavior. Coordinate the check and mutation with the dispatch path so a switch-off before dispatch does not leave the resend changes committed.

- **[P2] Reject non-admin-origin invitations before reopening them** — `sql/zella_admin_staff_invite_manage.sql:80–84`  
  The resend function rejects owner and Admin invitations, but otherwise does not check where the invitation was created. For a business-app staff invitation, it can therefore reopen the row and write the resend audit entry; the subsequent platform-admin send path checks `adminMade()` and returns `NOT_ADMIN_INVITATION` without sending an email (`staff-invite/logic.ts:122–127`). Check the invitation’s origin before changing it, or provide an explicitly authorized send path for business-app invitations.


=== #721
2026-12-05T19:57:25Z

- **[P2] Clarify the API node’s read/write behavior** — `docs/ARCHITECTURE.md:2856`  
  “RPCs and row security reads only” can read as though RPCs are read-only. The surrounding requirement allows writes through RPCs and restricts direct table writes. Consider labeling this “RPCs for reads and writes; RLS-protected reads” so the diagram doesn’t obscure the write path.

- **[P3] Remove the duplicate status sentence** — `docs/ARCHITECTURE.md:3151`  
  The new “Built and tested on an isolated copy, not applied” sentence repeats the same status immediately in the existing paragraph at line 3153.


