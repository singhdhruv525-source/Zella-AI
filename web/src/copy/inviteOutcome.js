// What the business app's Team page says after asking staff-invite to email an invitation (#169 rebuild R6, D-113).
// Only an answer that says it was sent is shown as sent (UX-2, NN-11). Pure: web/tests/inviteOutcome.test.mjs.
export function inviteOutcome(email, result) {
  if (result?.sent === true) {
    return result.existingAccount
      ? `${email} already has a Zella Voice account. They'll see this workspace the next time they sign in.`
      : `Invitation emailed to ${email}. The link works once and the invitation is valid for 14 days.`;
  }
  if (result?.sent === false && result.emailsOff === true) {
    return `Invitation saved for ${email}, but not emailed: Zella Voice invitation emails are switched off for now. Choose Send again later.`;
  }
  return `Invitation saved for ${email}. It isn't known whether the email went out. Reload the page to check.`;
}
