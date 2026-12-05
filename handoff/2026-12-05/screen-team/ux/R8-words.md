# R8 words: staff invitations from the admin business page (People tab)

For builder a23b205bd6647ae48. Zella Voice admin dashboard (Zella Voice staff read it), business page > People tab.
Rules: BRD-1 to BRD-5, UX-1, UX-2, UX-10, UX-11, D-113, D-145, D-146 (this is a business invitation, so it is behind
the invitation emails switch), D-115 (no owners here). Glossary: screen-team/ux/glossary.md. Placeholders in {braces}.
Same outcome words as #704's CRM Team page, so one state reads the same on both apps (BRD-4).

## A. Card "Invitations"

| Element | Words |
|---|---|
| Card title | Invitations |
| Card description | People invited to this business's workspace who haven't joined yet. |
| Header button | Invite a staff member |
| Permanent line while invitation emails are off (info banner inside the card) | Invitation emails are off. Invitations are saved but not emailed. Use Send again on each one once invitation emails are on. |
| Permanent line, switch state not known | It isn't known whether invitation emails are on. An invitation may be saved without an email. |
| Empty state (no open invitations) | No open invitations. Invite a staff member to give them access to this workspace. |
| Empty state with "Show closed" on and nothing closed either | No invitations yet. |
| Toggle | Show closed invitations (off: "Hide closed invitations") |
| Load failed | Invitations didn't load. Nothing changed. Reload the page to try again. |
| Column headers | Person, Role, Status, Invited by, Actions |

## B. Pop-up "Invite a staff member"

| Element | Words |
|---|---|
| Title | Invite a staff member to {business name} |
| Body line | They get an email with a link to join this workspace. The link works once and is valid for 14 days. |
| Body line while emails are off (replaces the line above) | Invitation emails are off, so the invitation is saved but not emailed. You can send it once they are on. |
| Email label | Email |
| Email hint | The address they'll sign in with. |
| Name label | Name (optional) |
| Name hint | Shown in the invitation and on this page. |
| Role label | Role |
| Role options (label, then one line) | Admin: Settings and the team. / Manager: Money records, transcripts and approvals. / Staff: Daily work on items assigned to them. / Viewer: Read only, no amounts. |
| Role hint | Owners can't be invited here. The owner joins through the owner invitation. |
| Reason label | Reason |
| Reason hint | 10 to 300 characters. Kept in the audit log, which Zella Voice owners and the business's owners can read. |
| Reason placeholder | For example: the owner asked us by phone to add their front desk manager. |
| Reason too short (inline) | Give a reason of at least 10 characters. |
| Confirm button | Send invitation (emails off: "Save invitation") |
| Busy | Sending… (emails off: "Saving…") |
| Dismiss button | Cancel |

Note to builder: check the reason hint is true. If business owners can't read the admin audit log, use "Kept in the
Zella Voice audit log." instead.

## C. Outcomes (notice after the server answers; the row then shows its status)

| Server answer | Words |
|---|---|
| Emailed | Invitation emailed to {email}. The link works once and is valid for 14 days. |
| Existing account, sign-in link sent instead | {email} already has a Zella Voice account, so a sign-in link was emailed instead. Signing in through it adds this business. |
| Saved, not emailed (emails off) | Invitation saved for {email}, not emailed: invitation emails are off. Use Send again once they are on. |
| Saved, email failed | Invitation saved for {email}, but the email didn't go out. Try Send again. If it fails again, check Platform operations. |
| Saved, not known | Invitation saved for {email}. It isn't known whether the email went out. Reload the page to check before sending again. |

## D. Refusals (shown in the pop-up; every one ends with "Nothing was saved.")

| Code | Words |
|---|---|
| ALREADY_A_MEMBER | {email} is already a member of this business. Nothing was saved. |
| ALREADY_INVITED | {email} already has an open invitation. Use Send again on it instead. Nothing was saved. |
| TEAM_LIMIT_REACHED | Every seat on this business's plan is taken. Change the plan or remove someone first. Nothing was saved. |
| TOO_MANY_INVITES | Too many invitations for this business in a short time (20 an hour, 60 a day). Try again later. Nothing was saved. |
| BUSINESS_CLOSED | This business is canceled, so no one can be invited. Nothing was saved. |
| BAD_EMAIL | Enter a full email address, like name@example.com. Nothing was saved. |
| OWNER_NOT_HERE | Owners can't be invited here. The owner joins through the owner invitation. Nothing was saved. |
| NOT_ALLOWED | Your admin role doesn't allow inviting people to a business. Nothing was saved. |
| NOT_FOUND | This business wasn't found. It may have been deleted. Nothing was saved. |
| Network or unknown | The invitation couldn't be checked. It may or may not be saved. Reload the page to check before trying again. |

## E. Rows

| Element | Words |
|---|---|
| Status: saved, not emailed | Saved, not emailed (neutral) |
| Status: emailed | Emailed {date time} (info) |
| Status: email failed | Email failed (danger); detail under it: "The email didn't go out. Try Send again." |
| Status: expired | Expired (neutral); detail: "Not accepted within 14 days." |
| Status: canceled | Canceled (neutral) |
| Status: accepted | Accepted {date} (success) |
| Invited by | A Zella Voice admin / A business member (with their name when the server gives it: "{name}, Zella Voice admin") |
| Action | Send again |
| Action | Cancel invitation |
| Send again disabled hint | You can send again at {time}. |
| Send again while emails are off (disabled) | Invitation emails are off. |

### Send again pop-up

| Element | Words |
|---|---|
| Title | Send the invitation to {email} again? |
| Body | A new email goes to {email}. The link in the earlier email stops working. |
| Body while emails are off | Invitation emails are off, so nothing is emailed. The invitation stays saved. |
| Confirm | Send again |
| Success | Invitation emailed to {email} again. |
| Success, emails off | Saved, not emailed: invitation emails are off. |
| RESEND_TOO_SOON | An invitation went to {email} less than 10 minutes ago. You can send again at {time}. Nothing was sent. |
| CLOSED | This invitation was accepted or canceled meanwhile. Reload the page to see it. Nothing was sent. |

Builder: confirm "The link in the earlier email stops working" is true (a resend makes a new token). If the old link
still works, use "The earlier link keeps working until the invitation expires." instead.

### Cancel invitation pop-up

| Element | Words |
|---|---|
| Title | Cancel the invitation for {email}? |
| Body | The link in their email stops working and the seat it holds is freed. You can invite them again later. |
| Reason | Same field as B (10 to 300 characters). |
| Confirm | Cancel invitation |
| Dismiss | Keep invitation |
| Success | Invitation for {email} canceled. |
| CLOSED | This invitation was accepted or canceled meanwhile. Reload the page to see it. Nothing changed. |

## F. Additions to match the designer's layout (design/R8.md). Where F and A to E differ, F wins.

| Element | Words |
|---|---|
| Card description | People invited to this business's workspace. |
| Email-off banner (banner-info, only while off) | Invitation emails are off. Invitations are saved, not emailed. Use Send again on each one once they are on. |
| Columns | Person, Role, Status, Invited by, Sent, Expires (actions column: no header text, aria-label "Actions") |
| Person cell | {name} on line 1, {email} on line 2. No name: the email on line 1 only. |
| Owner row, Role cell | Owner |
| Owner row, Person cell suffix | none (the Role cell says Owner; don't add "(owner)" to the name) |
| Sent, never emailed | Not emailed |
| Expires, closed rows | none (empty cell; Accepted/Canceled/Expired show no expiry) |
| Show closed line | Showing open invitations. / Showing all invitations. |
| Show closed button | Show closed ({n}) / Hide closed |
| Empty (open view) | No open invitations. Use Invite a staff member to add someone. |
| Empty (all view) | No invitations yet. Use Invite a staff member to add someone. |
| Invited by | Zella Voice admin / {member name} with line 2 "{role}, business member" |
| Wait line under the row buttons | You can send again at {time}. |
| Seats line in the pop-up | Seats on the plan: {used} of {limit} |
| Seats line, every seat taken (danger text) | Seats on the plan: {used} of {limit}. Every seat is taken, so this invitation will be refused unless a seat is freed or the plan changes. |
| Seats line, no limit | Seats on the plan: {used} in use, no limit set |
| Role choice default | Staff |
| Role fieldset legend | Role |
| Canceled business banner (no header button) | This business is canceled, so no one can be invited. |
| No permission (no actions shown) | (no extra text; the table alone) |
| Email failed reason line | The email didn't go out. Use Send again. |
| Expired tone | warning (designer); words stay "Expired" + "Not accepted within 14 days." |

Owner row actions (Send again, Cancel invitation on the owner's invitation) reuse the existing owner invitation words
on main: "Resend the owner invitation?" / "Resend invitation" and "Cancel invitation". On the owner row, use those
exact labels so the owner invitation reads the same as on the Overview tab (BRD-4):
- Send again on the owner row: button "Resend invitation"; pop-up "Resend the owner invitation?"; body
  "A new invitation email goes to {email}." (emails off: "Invitation emails are off, so nothing is emailed. The
  invitation stays saved.")
- Success texts: as #704 ownerResendOutcome after its fixes (ux/704.md).

Success notices (designer's four), final:
1. Invitation emailed to {email}. The link works once and is valid for 14 days.
2. {email} already has a Zella Voice account, so a sign-in link was emailed instead. Signing in through it adds this business.
3. Invitation saved for {email}, not emailed: invitation emails are off. Use Send again on the row once they are on.
4. Invitation saved for {email}, but the email didn't go out. Use Send again on the row.
(Plus the "not known" line from C, which must stay: it is a real fifth server answer.)

## G. Final answers after the builder's facts (wins over A to F)

- Reason hint: "10 to 300 characters. Kept in the audit log, which the business's owners and admins can read."
  Placeholder: "For example: the owner asked us by phone to add their front desk manager."
- Send again body (the earlier link keeps working): "A new email goes to {email}. The invitation is open for 14 more
  days, and the link in the earlier email keeps working too."
- Edge refusals without the address: replace "{email}" with "This email" / "This email address" as the server says;
  the page may put the address back in. Keep "Nothing was saved." at the end.
- D-151 owner notification (no name or email): title "Zella Voice invited someone to your team"; body
  "A Zella Voice admin invited a new {role, lowercase: admin, manager, staff member, viewer}. Open Team access to see who and why."

## H. After main's answers and the owner-reviewer (wins over A to G)

- Every "Send again" in this file becomes "Resend invitation" (button, disabled hint "You can resend at {time}.",
  pop-up title "Resend the invitation to {email}?", confirm "Resend invitation", outcomes "...Use Resend invitation
  on the row once they are on." / "...Use Resend invitation on the row."). Owner and staff rows now read the same.
- Role is "Viewer" (decided).
- D-150 refusal (business paused for payment), code as the builder names it: "This business is paused for payment,
  so no one can be invited until its plan bill is paid. Nothing was saved."
  Header button while paused: hidden, with the card line "This business is paused for payment. Invitations are
  available again once its plan bill is paid."
- D-151 owner notice: as in G.

## I. After the designer's mock-up check (design/R8-mockup-check.md); wins over A to H

- Status pill for an emailed invitation: "Emailed" (no time; the Sent column has it).
- Email failed reason line: emails on "The email didn't go out. Use Resend invitation."; emails off "The email didn't
  go out. Resend it once invitation emails are on."
- No "Invitation emails are off." line under each row: the banner is the one place; disabled Resend buttons point to
  it with aria-describedby.
- Card order: Members, then Invitations.

## J. Per the current DESIGN_SYSTEM.md (wins over A to I; flagged to main where it reverses a decision)
- Resending is "Send again" (DESIGN_SYSTEM: "Send again for a message"). Busy "Sending again…". Wait hint "You can
  send again at {time}." Pop-up title "Send the invitation to {email} again?". Owner row the same words.
- Dismiss button "Cancel"; the cancel pop-up: title "Cancel the invitation for {email}?", confirm "Cancel invitation"
  (repeats the verb), dismiss per designer v2 ("Back" is allowed by the pop-up rule and avoids two "Cancel" buttons).
- Status column: DotText words, unchanged; Sent column for a never emailed invite: "Never".
- Dates: "Dec 5, 2026 at 2:31 PM" or relative with exact time on hover.
- Row actions: one small "Send again" button plus the overflow menu holding "Cancel invitation" (red text).

## K. Correction (wins over everything above): owners can't read the reason
zella_security_log (the CRM's Security log) returns the action, time and who, never the reason. So:
- Reason hint: "10 to 300 characters. Kept in the audit log." (drop "which the business's owners and admins can read").
- D-151 owner notice body: "A Zella Voice admin invited a new {role}. Open Team access to see who." (drop "and why").
