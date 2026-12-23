// CodeAnt nitpicks on #682: the profile's follow up words. A follow up says how it goes out (call, text or email); a
// callback or follow up skipped during a payment pause says so in the timeline and the Follow ups list, never "Done";
// a canceled follow up is placed at the time it changed, not its planned date (UX-1, NN-11).
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { PAYMENT_PAUSED } from "../src/paymentStop.js";
import { PAUSED_STATUS, callbackAt, callbackLine, followAt, followLabel, followStatus } from "../src/followUps.js";

const stop = { paused: true, since: "2026-12-05T10:00:00Z" };

test("a pending or running follow up names its channel", () => {
  assert.equal(followLabel({ status: "pending", channel: "call" }), "Zella Voice will call to offer a new time");
  assert.equal(followLabel({ status: "pending" }), "Zella Voice will call to offer a new time", "call is the column's default");
  assert.equal(followLabel({ status: "pending", channel: "sms" }), "Zella Voice will text to offer a new time");
  assert.equal(followLabel({ status: "pending", channel: "email" }), "Zella Voice will email to offer a new time");
  assert.equal(followLabel({ status: "in_progress", channel: "call" }), "Zella Voice is calling to offer a new time");
  assert.equal(followLabel({ status: "in_progress", channel: "sms" }), "Zella Voice is texting to offer a new time");
  assert.equal(followLabel({ status: "in_progress", channel: "email" }), "Zella Voice is emailing to offer a new time");
  assert.equal(followLabel({ status: "unknown", channel: "sms", outcome: "unknown" }), "Text may have been sent: no answer came back");
  assert.equal(followLabel({ status: "unknown", channel: "call" }), "Call may have been made: no answer came back");
  assert.equal(followLabel({ status: "done", channel: "call", outcome: "call_made" }), "Follow up call made");
  assert.equal(followLabel({ status: "unknown", channel: "email" }), "Email may have been sent: no answer came back");
  assert.deepEqual(followStatus({ status: "unknown", outcome: "unknown" }, null, true), ["Being checked", "warning"], "never Done: nobody knows yet");
  assert.match(readFileSync(new URL("../src/BookingMessages.jsx", import.meta.url), "utf8"), /row\.status === "unknown"\) return \{ tone: "warning"/, "the booking's messages never call an unknown one Not sent");
  assert.equal(followLabel({ status: "cancelled", channel: "call" }), "Follow up call canceled");
  assert.equal(followLabel({ status: "cancelled", channel: "sms" }), "Follow up text canceled");
  assert.equal(followLabel({ status: "cancelled", channel: "email" }), "Follow up email canceled");
});

test("a finished follow up's outcome follows its channel (reviewer P3 on #682)", () => {
  const done = (channel, outcome) => followLabel({ status: "done", channel, outcome, attempts: 2, max_attempts: 2 });
  assert.equal(done("call", "failed"), "Call failed after 2 of 2 tries");
  assert.equal(done("sms", "failed"), "Text failed after 2 of 2 tries");
  assert.equal(done("email", "failed"), "Email failed after 2 of 2 tries");
  assert.equal(done(undefined, "failed"), "Call failed after 2 of 2 tries", "call is the column's default");
  assert.equal(done("call", "rescheduled"), "Rebooked after the follow up call");
  assert.equal(done("sms", "rescheduled"), "Rebooked after the follow up text");
  assert.equal(done("email", "rescheduled"), "Rebooked after the follow up email");
  assert.equal(done("sms", "sms_sent"), "Follow up text sent");
  assert.equal(done("email", "email_sent"), "Follow up email sent");
});

test("a follow up skipped during the pause reads paused, with a pause status, not Done", () => {
  const f = { status: "skipped", outcome: "message_only", channel: "sms", completed_at: "2026-12-05T11:00:00Z" };
  assert.equal(followLabel(f, stop), PAYMENT_PAUSED);
  assert.deepEqual(followStatus(f, stop, true), [PAUSED_STATUS, "warning"]);
  assert.equal(PAUSED_STATUS, "Paused");
  assert.deepEqual(followStatus(f, null, true), ["Done", "success"], "state not loaded yet: today's words");
  // a failed read (CodeAnt design review on #682, wording A): a message_only skip is "Not sent", never "Done"
  assert.deepEqual(followStatus(f, { unknown: true }, true), ["Not sent", ""]);
  assert.deepEqual(followStatus({ ...f, outcome: "rescheduled" }, { unknown: true }, true), ["Done", "success"], "another outcome: today's words");
  assert.deepEqual(followStatus({ status: "pending" }, stop, false), ["Open", "warning"]);
});

test("a callback skipped during the pause says so in the timeline", () => {
  const cb = { reason: "missed_call", status: "needs_review", outcome: "message_only", updated_at: "2026-12-05T11:00:00Z", due_at: "2026-12-05T09:00:00Z" };
  assert.equal(callbackLine("Call back", cb, stop, ", due Dec 5"), "Call back, paused for payment");
  assert.equal(callbackLine("Call back", { ...cb, outcome: "no_answer" }, stop, ", due Dec 5"), "Call back, due Dec 5");
  assert.equal(callbackLine("Call back", cb, null, ", due Dec 5"), "Call back, due Dec 5", "state unknown: nothing claimed");
});

// CodeAnt nitpick 5 on #682: a callback paused for payment sits in the timeline when it was skipped, never at its old
// due time, so the pause never looks earlier than it was; every other callback keeps the place it is given
test("a callback paused for payment is placed when it was skipped, not at its old due time", () => {
  const cb = { reason: "missed_call", status: "needs_review", outcome: "message_only", updated_at: "2026-12-05T11:00:00Z", due_at: "2026-12-01T09:00:00Z", created_at: "2026-11-30T09:00:00Z" };
  assert.equal(callbackAt(cb, stop, cb.due_at), "2026-12-05T11:00:00Z");
  assert.equal(callbackAt({ ...cb, completed_at: "2026-12-05T10:30:00Z" }, stop, cb.due_at), "2026-12-05T10:30:00Z");
  assert.equal(callbackAt({ ...cb, outcome: "no_answer" }, stop, cb.due_at), cb.due_at, "not paused: the place given");
  assert.equal(callbackAt(cb, null, cb.due_at), cb.due_at, "state not loaded: the place given");
  assert.equal(callbackAt(cb, { unknown: true }, cb.due_at), cb.due_at, "state unknown: nothing claimed");
});

test("a canceled follow up without completed_at is placed when it changed", () => {
  assert.equal(followAt({ status: "cancelled", due_at: "2026-12-20T09:00:00Z", updated_at: "2026-12-05T11:00:00Z" }), "2026-12-05T11:00:00Z");
  assert.equal(followAt({ status: "pending", due_at: "2026-12-20T09:00:00Z", updated_at: "2026-12-05T11:00:00Z" }), "2026-12-20T09:00:00Z");
  assert.equal(followAt({ status: "skipped", completed_at: "2026-12-06T08:00:00Z", due_at: "2026-12-20T09:00:00Z" }), "2026-12-06T08:00:00Z");
});

test("the profile uses them in the timeline and the Follow ups list", () => {
  const profile = readFileSync(new URL("../src/BusinessProfile.jsx", import.meta.url), "utf8");
  assert.doesNotMatch(profile, /function followLabel/, "one definition, in followUps.js");
  assert.match(profile, /callbackLine\(/);
  assert.equal((profile.match(/callbackAt\(/g) ?? []).length, 2, "the timeline and the Follow ups list place a callback the same way");
  assert.doesNotMatch(profile, /at: c\.completed_at \?\? c\.due_at \?\? c\.created_at, kind: "cb"/, "the timeline asks callbackAt");
  assert.match(profile, /followStatus\(/);
  assert.doesNotMatch(profile, /f\.completed_at \?\? f\.due_at\)/, "the list places a follow up as the timeline does");
});

// CodeAnt design review on #887 (followUps.js:24): with the stop's state unknown, a message_only skip reads "Not sent"
// in the label too, as followStatus and paymentStopStatus do, never the finished wording
test("with the state unknown a skipped follow up's label reads Not sent", () => {
  const f = { status: "skipped", outcome: "message_only", channel: "call", completed_at: "2026-12-05T11:00:00Z" };
  assert.equal(followLabel(f, { unknown: true }), "Not sent");
  assert.equal(followLabel(f, { paused: false }), "Follow up finished", "known not paused: today's words");
  assert.equal(followLabel({ status: "skipped", outcome: "no_answer", channel: "call" }, { unknown: true }), "No answer after 0 of 2 tries", "another outcome: today's words");
});
