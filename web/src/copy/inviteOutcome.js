// What the app says after asking for an invitation email (#169 rebuild R6, D-113, D-145). Only an answer that says it was
// sent is shown as sent (UX-2, NN-11); while invitation emails are switched off it is saved, not emailed.
// Pure: web/tests/inviteOutcome.test.mjs.

// The business app's Team page, after staff-invite
export function inviteOutcome(email, result) {
  if (result?.sent === true) {
    return result.existingAccount
      ? `${email} already has a Zella Voice account. They'll see this workspace the next time they sign in.`
      : `Invitation emailed to ${email}. The link works once and the invitation is valid for 14 days.`;
  }
  if (result?.sent === false && result.emailsOff === true) {
    return "Saved, not emailed: invitation emails are switched off. Use Send again once they are on.";
  }
  return `Invitation saved for ${email}. It isn't known whether the email went out. Reload the page to check.`;
}

// The admin pages, the owner's invitation (Resend invitation, Finish setup): the owner's words (D-145)
export const OWNER_EMAILS_OFF = "Saved, not emailed: invitation emails are switched off. Use Resend invitation once they are on.";
export function ownerResendOutcome(r) {
  if (r?.emailsOff === true) return OWNER_EMAILS_OFF;
  if (r?.invitationStatus === "sent") {
    return r.existingAccount
      ? `${r.email} already has a Zella Voice account, so a sign in link was sent instead. Signing in through it adds this business.`
      : `Invitation resent to ${r.email}.`;
  }
  return `The invitation wasn't sent. ${r?.invitationError ?? "Try again."}`;
}
