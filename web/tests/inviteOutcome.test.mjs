// #169 rebuild R6 (D-113): the business app's Team page says what really happened to an invitation email (UX-2, NN-11).
import test from "node:test";
import assert from "node:assert/strict";
import { inviteOutcome } from "../src/copy/inviteOutcome.js";

test("emailed: a new person, or an existing account", () => {
  assert.equal(inviteOutcome("pat@example.com", { sent: true, existingAccount: false }),
    "Invitation emailed to pat@example.com. The link works once and the invitation is valid for 14 days.");
  assert.equal(inviteOutcome("pat@example.com", { sent: true, existingAccount: true }),
    "pat@example.com already has a Zella Voice account. They'll see this workspace the next time they sign in.");
});

test("emails switched off: saved, never called sent", () => {
  const m = inviteOutcome("pat@example.com", { sent: false, emailsOff: true });
  assert.equal(m, "Invitation saved for pat@example.com, but not emailed: Zella Voice invitation emails are switched off for now. Choose Send again later.");
  assert.doesNotMatch(m, /emailed to/);
});

test("an answer that doesn't say it was sent is never shown as sent", () => {
  for (const r of [undefined, null, {}, { sent: "yes" }]) {
    assert.equal(inviteOutcome("pat@example.com", r), "Invitation saved for pat@example.com. It isn't known whether the email went out. Reload the page to check.");
  }
});
