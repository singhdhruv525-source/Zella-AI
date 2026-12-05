// #169 rebuild R6 (D-113): the business app's Team page says what really happened to an invitation email (UX-2, NN-11).
import test from "node:test";
import assert from "node:assert/strict";
import { OWNER_EMAILS_OFF, inviteOutcome, ownerResendOutcome } from "../src/copy/inviteOutcome.js";

test("emailed: a new person, or an existing account", () => {
  assert.equal(inviteOutcome("pat@example.com", { sent: true, existingAccount: false }),
    "Invitation emailed to pat@example.com. The link works once and the invitation is valid for 14 days.");
  assert.equal(inviteOutcome("pat@example.com", { sent: true, existingAccount: true }),
    "pat@example.com already has a Zella Voice account. They'll see this workspace the next time they sign in.");
});

test("emails switched off: saved, never called sent", () => {
  const m = inviteOutcome("pat@example.com", { sent: false, emailsOff: true });
  assert.equal(m, "Saved, not emailed: invitation emails are switched off. Use Send again once they are on.");
  assert.doesNotMatch(m, /emailed to/);
});

test("an answer that doesn't say it was sent is never shown as sent", () => {
  for (const r of [undefined, null, {}, { sent: "yes" }]) {
    assert.equal(inviteOutcome("pat@example.com", r), "Invitation saved for pat@example.com. It isn't known whether the email went out. Reload the page to check.");
  }
});

// D-145 (owner, 5 Dec 2026): the owner's invitation on the admin pages (Resend invitation, Finish setup)
test("owner resend: emails off says saved, not emailed, in the owner's words", () => {
  assert.equal(OWNER_EMAILS_OFF, "Saved, not emailed: invitation emails are switched off. Use Resend invitation once they are on.");
  assert.equal(ownerResendOutcome({ emailsOff: true, invitationStatus: "pending", email: "o@example.com" }), OWNER_EMAILS_OFF);
});

test("owner resend: sent, existing account, failed, and an unclear answer", () => {
  assert.equal(ownerResendOutcome({ invitationStatus: "sent", email: "o@example.com" }), "Invitation resent to o@example.com.");
  assert.equal(ownerResendOutcome({ invitationStatus: "sent", existingAccount: true, email: "o@example.com" }),
    "o@example.com already has a Zella Voice account, so a sign in link was sent instead. Signing in through it adds this business.");
  assert.equal(ownerResendOutcome({ invitationStatus: "failed", invitationError: "Mailbox full." }), "The invitation wasn't sent. Mailbox full.");
  for (const r of [undefined, {}, { invitationStatus: "closed" }]) assert.equal(ownerResendOutcome(r), `The invitation wasn't sent. ${r?.invitationError ?? "Try again."}`);
});

test("a second open invitation refused by the database's unique index reads as already invited, never as SQL (#705, SEC-14)", async () => {
  const { readFile } = await import("node:fs/promises");
  const src = await readFile(new URL("../src/BusinessAccess.jsx", import.meta.url), "utf8");
  const errors = src.slice(src.indexOf("const ERRORS = {"), src.indexOf("};", src.indexOf("const ERRORS = {")));
  assert.match(errors, /business_invitations_one_open_staff: "That person already has an invitation waiting\.",/);
});
