// What the app says about an invitation email (#169 rebuild R6, D-113, D-145). Only an answer that says it was sent is
// shown as sent (UX-2, NN-11); while invitation emails are off it is saved, not emailed. One action word in both apps:
// Send again (D-168, BRD-4). Pure: web/tests/inviteOutcome.test.mjs.

// The business app's Team page, after staff-invite. A business can't turn the switch on, so it is never named here.
export function inviteOutcome(email, result) {
  if (result?.sent === true) {
    return result.existingAccount
      ? `${email} already has a Zella Voice account. They'll see this workspace the next time they sign in.`
      : `Invitation emailed to ${email}. The link works once and the invitation is valid for 14 days.`;
  }
  if (result?.sent === false && result.emailsOff === true) {
    return `Invitation saved for ${email}, but not emailed yet. They can't join until the email goes out. `
      + "Zella Voice hasn't turned invitation emails on yet. Use Send again later, or contact Zella Voice support if it's urgent.";
  }
  return `Invitation saved for ${email}. It isn't known whether the email went out. Reload the page to check.`;
}

// The Team page's Waiting to join row: an invitation still "pending" was never emailed (staff-invite marks it sent
// only after the email went out); emailed rows keep their words
export const notEmailedYet = (status) => (status === "pending" ? ", not emailed yet" : "");

// The admin pages, the owner's invitation (Send again, Finish setup): the owner's words (D-145)
const SWITCH_PLACE = "Once a Zella Voice owner turns invitation emails on (AI and phone > Switches)";
export const OWNER_EMAILS_OFF = `Saved, not emailed: invitation emails are off. The owner can't sign in until it is emailed. ${SWITCH_PLACE}, use Send again.`;
export function ownerResendOutcome(r) {
  if (r?.emailsOff === true) return OWNER_EMAILS_OFF;
  if (r?.invitationStatus === "sent") {
    const said = r.existingAccount
      ? `${r.email} already has a Zella Voice account, so a sign-in link was emailed instead. Signing in through it adds this business.`
      : `Invitation emailed to ${r.email} again.`;
    // the email went out but something after it didn't (the owner's seat): never hidden
    return r.warning ? `${said} ${r.warning}` : said;
  }
  // the server learns this only after Auth accepted the email, so it may have gone out
  if (r?.invitationStatus === "closed") {
    return "The owner's invitation was canceled or accepted while it was being sent, so the email may have gone out. "
      + "Reload the page and check the invitation before sending it again.";
  }
  return `The invitation wasn't emailed. ${r?.invitationError ?? "Try again."}`;
}

// The admin "Send the owner invitation again?" pop-up: live is the switch as the page read it (true, false, or null
// when it couldn't be read)
export function ownerResendBody(email, live) {
  const who = email ?? "the owner";
  if (live === true) return `A new invitation email goes to ${who}.`;
  if (live === false) return "Invitation emails are off, so nothing is emailed and the invitation stays as it is. Use Send again once they are on.";
  return `A new invitation email goes to ${who} if invitation emails are on. If they're off, nothing is emailed and the invitation stays as it is.`;
}

// The admin Invitations card while the switch is off, and each row's status word (one label per state, BRD-4)
export const INVITATIONS_OFF_NOTE = "Invitation emails are off. Invitations are saved, not emailed.";
const STATUS_WORDS = { pending: "Saved, not emailed", sent: "Sent", accepted: "Accepted", failed: "Not sent", expired: "Expired", revoked: "Canceled" };
export const invitationStatusWord = (status) => STATUS_WORDS[status] ?? status;

// The Create business done screen when the owner's invitation was saved, not emailed
export const WIZARD_HELD = "The workspace is active, but the owner hasn't been emailed yet because invitation emails are off. "
  + `The owner can't sign in until the invitation is emailed. ${SWITCH_PLACE}, select Send again. `
  + "The AI receptionist stays off until its phone number and voice connection are set up.";

// The invitation emails switch from the Live switches answer (zella_live_switches): true or false, or null when the
// answer doesn't say. A switch that was never set is off, as zella_invite_email_gate treats it.
export function inviteEmailsLive(answer) {
  const row = Array.isArray(answer?.switches) ? answer.switches.find((s) => s?.key === "auth_invite_emails_live") : null;
  if (!row) return null;
  if (row.set === false) return false;
  return typeof row.on === "boolean" ? row.on : null;
}

// D-187 (owner, 5 Dec 2026): while invitation emails are off, Send again changes nothing; zella_resend_invitation
// refuses INVITE_EMAILS_OFF and the app shows a pop-up. who: "crm" (a business; the switch is never named, it can't turn
// it on), "owner" (a Zella Voice owner: Open Switches), "admin" (a Zella Voice admin who isn't an owner). expires: the
// invitation's current expiry, already formatted; when missing, that sentence is left out (never "14 days").
export const INVITE_EMAILS_OFF_TEXT = "Invitation emails are off, so nothing was sent and nothing changed.";
export const isEmailsOff = (error) => String(error?.message ?? "").includes("INVITE_EMAILS_OFF");
const NEXT = {
  crm: "Zella Voice turns invitation emails on; your business can't. Once they're on, use Send again, or contact Zella Voice support if it's urgent.",
  owner: "Turn invitation emails on in AI and phone, Switches, then use Send again. Turning them on takes two Zella Voice owners.",
  admin: "Only Zella Voice owners can turn invitation emails on. Ask one, then use Send again.",
};
export function emailsOffPopup(who, expires) {
  const still = expires ? ` The invitation still expires on ${expires}.` : "";
  return {
    title: "Invitation emails are off",
    body: `Nothing was sent and nothing changed.${still} ${NEXT[who] ?? NEXT.admin}`,
    close: "Close",
    ...(who === "owner" ? { open: "Open Switches" } : {}),
  };
}

// What the admin page does with the server's answer to Send again: a held answer (emails off, which the page may not
// have known: an unknown or stale switch read) opens the "Invitation emails are off" pop-up (D-187, CodeAnt on #704);
// anything else is a notice
export const ownerResendNext = (r) => (r?.emailsOff === true ? { popup: true } : { notice: ownerResendOutcome(r) });
