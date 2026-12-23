// #169 rebuild R6 (D-113, D-145, D-168): the Team page and the admin pages say what really happened to an invitation
// email (UX-1, UX-2, NN-11), with one action word, Send again (D-168, BRD-4).
import test from "node:test";
import assert from "node:assert/strict";
import {
  INVITATIONS_OFF_NOTE, OWNER_EMAILS_OFF, WIZARD_HELD, invitationStatusWord, inviteEmailsLive, inviteOutcome, notEmailedYet, ownerResendBody,
  ownerResendOutcome, emailsOffPopup, INVITE_EMAILS_OFF_TEXT, isEmailsOff, ownerResendNext,
} from "../src/copy/inviteOutcome.js";
import { actionLabel } from "../src/copy/auditActions.js";

test("emailed: a new person, or an existing account", () => {
  assert.equal(inviteOutcome("pat@example.com", { sent: true, existingAccount: false }),
    "Invitation emailed to pat@example.com. The link works once and the invitation is valid for 14 days.");
  assert.equal(inviteOutcome("pat@example.com", { sent: true, existingAccount: true }),
    "pat@example.com already has a Zella Voice account. They'll see this workspace the next time they sign in.");
});

// screen team on #704: a business owner can't turn the switch on, so the words never name it (UX-10, BIZ-3)
test("emails switched off: saved, not emailed yet, and what the business can do", () => {
  const m = inviteOutcome("pat@example.com", { sent: false, emailsOff: true });
  assert.equal(m, "Invitation saved for pat@example.com, but not emailed yet. They can't join until the email goes out. "
    + "Zella Voice hasn't turned invitation emails on yet. Use Send again later, or contact Zella Voice support if it's urgent.");
  assert.doesNotMatch(m, /emailed to|switched off|Resend/);
});

test("an answer that doesn't say it was sent is never shown as sent", () => {
  for (const r of [undefined, null, {}, { sent: "yes" }]) {
    assert.equal(inviteOutcome("pat@example.com", r), "Invitation saved for pat@example.com. It isn't known whether the email went out. Reload the page to check.");
  }
});

test("a row that was never emailed says so on the Team page; emailed rows keep their words", () => {
  assert.equal(notEmailedYet("pending"), ", not emailed yet");
  for (const s of ["sent", "failed", "expired", "accepted", undefined]) assert.equal(notEmailedYet(s), "");
});

// D-145 (owner, 5 Dec 2026): the owner's invitation on the admin pages (Send again, Finish setup)
test("owner, emails off: saved, not emailed, who turns them on and where, and Send again (D-168)", () => {
  assert.equal(OWNER_EMAILS_OFF, "Saved, not emailed: invitation emails are off. The owner can't sign in until it is emailed. "
    + "Once a Zella Voice owner turns invitation emails on (AI and phone > Switches), use Send again.");
  assert.equal(ownerResendOutcome({ emailsOff: true, invitationStatus: "pending", email: "o@example.com" }), OWNER_EMAILS_OFF);
  assert.doesNotMatch(OWNER_EMAILS_OFF, /Resend/);
});

test("owner send again: emailed, existing account, failed, and an unclear answer", () => {
  assert.equal(ownerResendOutcome({ invitationStatus: "sent", email: "o@example.com" }), "Invitation emailed to o@example.com again.");
  assert.equal(ownerResendOutcome({ invitationStatus: "sent", existingAccount: true, email: "o@example.com" }),
    "o@example.com already has a Zella Voice account, so a sign-in link was emailed instead. Signing in through it adds this business.");
  assert.equal(ownerResendOutcome({ invitationStatus: "failed", invitationError: "Mailbox full." }), "The invitation wasn't emailed. Mailbox full.");
  for (const r of [undefined, {}]) assert.equal(ownerResendOutcome(r), "The invitation wasn't emailed. Try again.");
});

// CodeAnt on #704: the email went out but the owner's seat couldn't be made; the warning is never hidden
test("owner send again: a warning that comes with a sent answer is shown with it", () => {
  const w = "The invitation was sent, but the owner's seat could not be created. Check the invitation before they sign in.";
  assert.equal(ownerResendOutcome({ invitationStatus: "sent", email: "o@example.com", warning: w }), `Invitation emailed to o@example.com again. ${w}`);
});

// CodeAnt on #704 (design): "closed" comes back after Auth accepted the email, so it may have gone out
test("owner send again: canceled or accepted meanwhile never says it wasn't sent", () => {
  const m = ownerResendOutcome({ invitationStatus: "closed", invitationError: "The owner invitation was cancelled or accepted while it was being sent." });
  assert.equal(m, "The owner's invitation was canceled or accepted while it was being sent, so the email may have gone out. "
    + "Reload the page and check the invitation before sending it again.");
  assert.doesNotMatch(m, /wasn't/);
});

// owner review M2 and design should 1 on #704: the dialog says one definite thing when the page knows the switch
test("owner Send again dialog: definite words when the switch is known, both outcomes when it isn't", () => {
  assert.equal(ownerResendBody("o@example.com", true), "A new invitation email goes to o@example.com.");
  assert.equal(ownerResendBody("o@example.com", false),
    "Invitation emails are off, so nothing is emailed and the invitation stays as it is. Use Send again once they are on.");
  assert.equal(ownerResendBody("o@example.com", null),
    "A new invitation email goes to o@example.com if invitation emails are on. If they're off, nothing is emailed and the invitation stays as it is.");
  assert.equal(ownerResendBody(undefined, true), "A new invitation email goes to the owner.");
});

test("the Invitations card says the switch is off, and a saved invitation reads Saved, not emailed", () => {
  assert.equal(INVITATIONS_OFF_NOTE, "Invitation emails are off. Invitations are saved, not emailed.");
  assert.equal(invitationStatusWord("pending"), "Saved, not emailed");
  assert.equal(invitationStatusWord("sent"), "Sent");
  assert.equal(invitationStatusWord("accepted"), "Accepted");
  assert.equal(invitationStatusWord("failed"), "Not sent");
  assert.equal(invitationStatusWord("expired"), "Expired");
  assert.equal(invitationStatusWord("revoked"), "Canceled");
  assert.equal(invitationStatusWord("odd"), "odd");
});

// UX writer M3, M4 and designer 4 on #704: the done screen never reads as all done while the owner can't get in
test("Create business done screen, emails off: one paragraph that says the owner hasn't been emailed", () => {
  assert.equal(WIZARD_HELD, "The workspace is active, but the owner hasn't been emailed yet because invitation emails are off. "
    + "The owner can't sign in until the invitation is emailed. Once a Zella Voice owner turns invitation emails on "
    + "(AI and phone > Switches), select Send again. The AI receptionist stays off until its phone number and voice connection are set up.");
});

// the business page reads the switch from the Live switches answer (zella_live_switches); anything unclear is unknown
test("the invitation emails switch as the business page reads it: on, off, or not known", () => {
  const read = (on, set = true) => ({ switches: [{ key: "number_orders_enabled", on: true, set: true }, { key: "auth_invite_emails_live", on, set }] });
  assert.equal(inviteEmailsLive(read(true)), true);
  assert.equal(inviteEmailsLive(read(false)), false);
  assert.equal(inviteEmailsLive(read(null, false)), false);   // never set (zella_live_switches sends on: null): the gate treats it as off
  for (const a of [null, undefined, {}, { switches: [] }, { switches: [{ key: "auth_invite_emails_live", on: "yes" }] }]) assert.equal(inviteEmailsLive(a), null);
});

// UX writer S8 on #704: the activity labels for a held invitation use the same words (BRD-4), "not emailed"
test("activity labels for an invitation saved while emails are off", () => {
  assert.equal(actionLabel("invitation.email_dry_run"), "Invitation saved, not emailed (invitation emails off)");
  assert.equal(actionLabel("invitation.resend_held"), "Send again held, not emailed (invitation emails off)");
});

// D-187 (owner, 5 Dec 2026): while invitation emails are off, Send again changes nothing (the server refuses
// INVITE_EMAILS_OFF) and a pop-up says so. Words from the UX writer (screen-team/ux/704.md); never "14 days", and the
// expiry sentence is left out when the date is missing.
test("D-187: the CRM pop-up never names the switch and says the business can't turn emails on", () => {
  const p = emailsOffPopup("crm", "Dec 19, 2026");
  assert.equal(p.title, "Invitation emails are off");
  assert.equal(p.body, "Nothing was sent and nothing changed. The invitation still expires on Dec 19, 2026. "
    + "Zella Voice turns invitation emails on; your business can't. Once they're on, use Send again, or contact Zella Voice support if it's urgent.");
  assert.equal(p.close, "Close");
  assert.equal(p.open, undefined);
  assert.doesNotMatch(p.body, /14 days|Switches|auth_invite/);
});

test("D-187: the admin pop-up, for a Zella Voice owner (Open Switches) and for an admin who isn't one", () => {
  const owner = emailsOffPopup("owner", "Dec 19, 2026");
  assert.equal(owner.title, "Invitation emails are off");
  assert.equal(owner.body, "Nothing was sent and nothing changed. The invitation still expires on Dec 19, 2026. "
    + "Turn invitation emails on in AI and phone, Switches, then use Send again. Turning them on takes two Zella Voice owners.");
  assert.equal(owner.open, "Open Switches");
  assert.equal(owner.close, "Close");
  const admin = emailsOffPopup("admin", "Dec 19, 2026");
  assert.equal(admin.body, "Nothing was sent and nothing changed. The invitation still expires on Dec 19, 2026. "
    + "Only Zella Voice owners can turn invitation emails on. Ask one, then use Send again.");
  assert.equal(admin.open, undefined);
  assert.equal(admin.close, "Close");
});

test("D-187: with no expiry date the sentence is left out, never a blank or 14 days", () => {
  for (const missing of [undefined, null, ""]) {
    assert.equal(emailsOffPopup("crm", missing).body,
      "Nothing was sent and nothing changed. Zella Voice turns invitation emails on; your business can't. Once they're on, use Send again, or contact Zella Voice support if it's urgent.");
    assert.doesNotMatch(emailsOffPopup("owner", missing).body, /expires|14 days|undefined|null/);
  }
});

test("D-187: the server's refusal, anywhere else it shows", () => {
  assert.equal(INVITE_EMAILS_OFF_TEXT, "Invitation emails are off, so nothing was sent and nothing changed.");
  assert.equal(isEmailsOff({ message: "INVITE_EMAILS_OFF" }), true);
  assert.equal(isEmailsOff({ message: "NOT_ALLOWED" }), false);
  assert.equal(isEmailsOff(null), false);
});

// CodeAnt on #704 (P2): when the page's switch read was unknown or stale and the server answers that the resend was held
// (emailsOff), the admin page shows the same "Invitation emails are off" pop-up (D-187), not a notice
test("D-187: a held answer from the server opens the off pop-up; any other answer is a notice", () => {
  assert.deepEqual(ownerResendNext({ emailsOff: true, invitationStatus: "pending" }), { popup: true });
  assert.deepEqual(ownerResendNext({ invitationStatus: "sent", email: "o@example.com" }), { notice: "Invitation emailed to o@example.com again." });
  assert.deepEqual(ownerResendNext({ invitationStatus: "failed", invitationError: "Refused." }), { notice: "The invitation wasn't emailed. Refused." });
});

// CodeAnt on #704 (P2): Settings > Business onboarding's Send owner invite takes the same path as the business page:
// a held answer opens the one shared "Invitation emails are off" pop-up (D-187, ARC-7), never a banner
test("D-187: Business onboarding opens the shared off pop-up for a held answer", async () => {
  const { readFileSync } = await import("node:fs");
  const read = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");
  const onboarding = read("settings/panels/Onboarding.jsx");
  assert.match(onboarding, /ownerResendNext\(r\)/);
  assert.match(onboarding, /<EmailsOffPopup /);
  assert.doesNotMatch(onboarding, /r\?\.emailsOff === true \|\|/, "a held answer is no longer a success banner");
  assert.match(read("business/PeopleTab.jsx"), /<EmailsOffPopup /);
  assert.match(read("business/EmailsOffPopup.jsx"), /emailsOffPopup\(/);
});

test("a second open invitation refused by the database's unique index reads as already invited, never as SQL (#705, SEC-14)", async () => {
  const { readFile } = await import("node:fs/promises");
  const src = await readFile(new URL("../src/BusinessAccess.jsx", import.meta.url), "utf8");
  const errors = src.slice(src.indexOf("const ERRORS = {"), src.indexOf("};", src.indexOf("const ERRORS = {")));
  assert.match(errors, /business_invitations_one_open_staff: "That person already has an invitation waiting\.",/);
});

// D-199 (owner, 5 Dec 2026): the Team page's Send again is one request to staff-invite (resend: true); its checks,
// limits and re-dating run on the server right before the email, and a held answer opens the off pop-up
test("D-199: Team page Send again calls only staff-invite, and a held answer opens the pop-up", async () => {
  const { readFileSync } = await import("node:fs");
  const page = readFileSync(new URL("../src/BusinessAccess.jsx", import.meta.url), "utf8");
  assert.doesNotMatch(page, /rpc\("zella_resend_invitation"/);
  assert.match(page, /sendInvitationEmail\(invite\.id, true\)/);
  assert.match(page, /resend: true/);
  assert.match(page, /result\?\.emailsOff === true\) \{ setModal\(\{ kind: "emailsOff", invite \}\)/);
});
