import { test } from "node:test";
import assert from "node:assert/strict";
import { alertEmailWords, callFromLink } from "./emergencyEmailState.js";

// The call view says what really happened to the emergency email (UX-1, UX-2, NN-11): sent is "emailed", queued is
// "queued", switched off is a dry run (not sent), and nothing is shown for a call that had no emergency.
const at = "Dec 4, 2026 at 8:06 AM";
const st = (emails, over = {}) => ({ alerted: true, waiting: 0, people: 2, emails: { queued: 0, sent: 0, dry_run: 0, failed: 0, suppressed: 0, ...emails }, ...over });

test("no emergency on this call: nothing to say", () => {
  assert.equal(alertEmailWords({ alerted: false }, at), null);
});
test("sent to everyone: emailed, with the time", () => {
  const w = alertEmailWords(st({ sent: 2 }), at);
  assert.equal(w.tone, "success");
  assert.equal(w.label, "Emailed");
  assert.equal(w.text, `Emailed to 2 owners and admins. Last sent ${at}.`);
});
test("queued is queued, never sent", () => {
  const w = alertEmailWords(st({ queued: 2 }), null);
  assert.equal(w.label, "Queued");
  assert.equal(w.text, "Queued for 2 owners and admins. Not sent yet.");
});
test("email switched off: recorded as a dry run, not sent", () => {
  const w = alertEmailWords(st({ dry_run: 2 }), null);
  assert.equal(w.label, "Not sent");
  assert.equal(w.text, "Not sent: email is switched off, so it was recorded as a test (dry run) for 2 owners and admins.");
});
test("waiting to be queued", () => {
  const w = alertEmailWords(st({}, { waiting: 1, people: 0 }), null);
  assert.equal(w.label, "Waiting");
  assert.equal(w.text, "Waiting to be queued. Not sent yet.");
});
test("a mix says each part, and failures are never hidden", () => {
  const w = alertEmailWords(st({ sent: 1, failed: 1 }), at);
  assert.equal(w.tone, "danger");
  assert.equal(w.label, "Partly sent");
  assert.equal(w.text, `Emailed to 1 owner or admin. Last sent ${at}. Couldn't be sent to 1 owner or admin yet.`);
});
test("a link from the emergency email opens its call: a plain id only", () => {
  assert.equal(callFromLink("?call=0C000000-0000-4000-8000-000000000001"), "0c000000-0000-4000-8000-000000000001");
  assert.equal(callFromLink("?business=b&call=x%26y"), null);
  assert.equal(callFromLink(""), null);
});
test("anything still waiting to be handed over is never shown as emailed", () => {
  const w = alertEmailWords(st({ sent: 1 }, { waiting: 1, people: 1 }), at);
  assert.equal(w.label, "Waiting");
  assert.notEqual(w.tone, "success");
  assert.equal(w.text, `Emailed to 1 owner or admin. Last sent ${at}. Still handing the emails over to send.`);
  // every recipient queued, only the hand over's last step left
  const q = alertEmailWords(st({ queued: 2 }, { waiting: 1 }), null);
  assert.equal(q.label, "Waiting");
  assert.equal(q.text, "Queued for 2 owners and admins. Not sent yet. Still handing the emails over to send.");
});
test("still handing over wins the label even when an email failed; the failure stays in the words and the tone", () => {
  const w = alertEmailWords(st({ sent: 1, failed: 1 }, { waiting: 1 }), at);
  assert.equal(w.label, "Waiting");
  assert.equal(w.tone, "danger");
  assert.equal(w.text, `Emailed to 1 owner or admin. Last sent ${at}. Couldn't be sent to 1 owner or admin yet. Still handing the emails over to send.`);
});
