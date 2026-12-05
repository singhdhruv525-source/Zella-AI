import { test } from "node:test";
import assert from "node:assert/strict";
import { canSendAgain, registrationLoadProblem, registrationView, sendAgainError, sentAgainMessage } from "./textingRegistration.js";

// M10 "Fix the registration" (D-93): the business sees what the carriers said and taps "Send it again"; the Zella Voice
// team resubmits by hand. Never say it was resubmitted or approved unless Zella Voice recorded it.
test("owners and admins may ask; nobody else is offered the button", () => {
  assert.equal(canSendAgain("owner"), true);
  assert.equal(canSendAgain("admin"), true);
  for (const r of ["manager", "staff", "viewer", "", null, undefined]) assert.equal(canSendAgain(r), false);
});
test("every state has words; no row means not started", () => {
  assert.equal(registrationView(null).label, "Not started");
  assert.equal(registrationView({ status: "not_started" }).label, "Not started");
  assert.equal(registrationView({ status: "submitted", submitted_at: "2026-12-01T10:00:00Z" }).label, "Waiting for the carriers");
  assert.equal(registrationView({ status: "approved", approved_at: "2026-12-02T10:00:00Z" }).label, "Approved");
  assert.equal(registrationView({ status: "weird" }).label, "Unknown");
});
test("needs a change: the carriers' words, and whether a request is already with Zella Voice", () => {
  const open = registrationView({ status: "rejected", rejected_at: "2026-12-03T10:00:00Z", rejection_reason: "Add opt out wording", fix_requested_at: "2026-12-04T10:00:00Z" });
  assert.deepEqual([open.label, open.carriersSaid, open.requestOpen], ["Needs a change", "Add opt out wording", true]);
  const older = registrationView({ status: "rejected", rejected_at: "2026-12-05T10:00:00Z", rejection_reason: "Still missing", fix_requested_at: "2026-12-04T10:00:00Z" });
  assert.equal(older.requestOpen, false);
  assert.equal(registrationView({ status: "rejected", rejected_at: "2026-12-05T10:00:00Z", rejection_reason: "x" }).requestOpen, false);
});
test("success words follow what the server changed; never 'resubmitted' (UX-2, NN-11)", () => {
  assert.equal(sentAgainMessage({ changed: true }), "Sent to Zella Voice. The team will resubmit it to the carriers. The result shows here.");
  assert.equal(sentAgainMessage({ changed: false }), "Zella Voice already has your request. Nothing changed.");
  for (const r of [sentAgainMessage({ changed: true }), sentAgainMessage({ changed: false })]) assert.doesNotMatch(r, /resubmitted|approved/i);
  assert.throws(() => sentAgainMessage(null));
});
test("refusals say what happened and that nothing changed (UX-10)", () => {
  assert.match(sendAgainError({ message: "NOT_ALLOWED" }), /owner or admin.*Nothing changed/);
  assert.match(sendAgainError({ message: "NOT_REJECTED" }), /doesn't need a change.*Nothing changed/);
  assert.match(sendAgainError({ message: "MFA_REQUIRED" }), /authenticator app.*Nothing changed/);
  assert.match(sendAgainError({ message: "Failed to fetch" }), /don't know whether your request reached/);
});
test("a failed load is never 'not started'", () => {
  assert.equal(registrationLoadProblem({ code: "42P01" }).kind, "not_applied");
  assert.equal(registrationLoadProblem({ code: "PGRST205" }).kind, "not_applied");
  assert.equal(registrationLoadProblem({ code: "42703", message: "column texting_registrations.fix_requested_at does not exist" }).kind, "not_applied");
  assert.equal(registrationLoadProblem({ message: "boom" }).kind, "error");
  assert.match(registrationLoadProblem({ message: "boom" }).text, /can't say where your texting registration is/);
});

// CodeAnt (PR #276): the database keeps microseconds; JavaScript dates keep milliseconds. A request a few microseconds
// before the rejection, in the same millisecond, is not an answer to it, so Send it again stays offered.
test("a request is open only when it is at or after the rejection, to the microsecond", () => {
  const view = (fix, rej) => registrationView({ status: "rejected", rejection_reason: "x", rejected_at: rej, fix_requested_at: fix }).requestOpen;
  assert.equal(view("2026-12-05T10:00:00.123400+00:00", "2026-12-05T10:00:00.123456+00:00"), false);
  assert.equal(view("2026-12-05T10:00:00.123456+00:00", "2026-12-05T10:00:00.123456+00:00"), true);
  assert.equal(view("2026-12-05T10:00:00.1235+00:00", "2026-12-05T10:00:00.123456+00:00"), true);
  assert.equal(view("2026-12-05T11:00:00+01:00", "2026-12-05T10:00:00.000001+00:00"), false, "time zones are compared as instants");
  assert.equal(view(null, "2026-12-05T10:00:00Z"), false);
});
