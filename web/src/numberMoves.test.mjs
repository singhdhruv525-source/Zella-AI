import { readFileSync } from "node:fs";
import { test } from "node:test";
import assert from "node:assert/strict";
import { canStopMove, moveLoadProblem, moveStage, stopError, stoppedMessage } from "./numberMoves.js";

// M8 "Stop the move" (D-93): owners and admins stop a move of their own number until Zella Voice completes it. Never
// say it stopped unless the server did; a failed load is never "no move".
test("owners and admins may stop a move; nobody else is offered the button", () => {
  assert.equal(canStopMove("owner"), true);
  assert.equal(canStopMove("admin"), true);
  for (const r of ["manager", "staff", "viewer", "", null, undefined]) assert.equal(canStopMove(r), false);
});
test("each stage of a move has words; the hold end is the earliest it can move", () => {
  const now = new Date("2026-12-05T12:00:00Z");
  assert.deepEqual(moveStage({ status: "prepared" }, now), { label: "Waiting for Zella Voice to approve", when: null });
  assert.deepEqual(moveStage({ status: "approved", hold_until: "2026-12-06T12:00:00Z" }, now), { label: "Approved: on hold", when: "2026-12-06T12:00:00Z" });
  assert.deepEqual(moveStage({ status: "approved", hold_until: "2026-12-05T11:00:00Z" }, now), { label: "Approved: can move at any time now", when: "2026-12-05T11:00:00Z" });
  assert.equal(moveStage({ status: "odd" }, now).label, "Unknown");
});
test("success words follow what the server changed (UX-2, NN-11)", () => {
  assert.equal(stoppedMessage({ changed: true }), "Move stopped. The number stays with your business. Zella Voice will contact you.");
  assert.equal(stoppedMessage({ changed: false }), "This move was already stopped. Nothing changed.");
  assert.throws(() => stoppedMessage(null));
  assert.throws(() => stoppedMessage({ status: "cancelled" }));
});
test("refusals say what happened and that nothing changed (UX-10)", () => {
  assert.match(stopError({ message: "NOT_ALLOWED" }), /owner or admin.*Nothing changed/);
  assert.match(stopError({ message: "NOT_STOPPABLE" }), /already completed or closed.*Nothing changed/);
  assert.match(stopError({ message: "MFA_REQUIRED" }), /authenticator app.*Nothing changed/);
  assert.match(stopError({ message: "NOT_FOUND" }), /couldn't find.*Nothing changed/);
  assert.match(stopError({ message: "Failed to fetch" }), /don't know whether the move stopped/);
});
test("a failed load is never 'no move'", () => {
  assert.equal(moveLoadProblem({ code: "PGRST202" }).kind, "not_applied");
  assert.equal(moveLoadProblem({ message: "MFA_REQUIRED" }).kind, "mfa");
  assert.equal(moveLoadProblem({ message: "boom" }).kind, "error");
  assert.match(moveLoadProblem({ message: "boom" }).text, /can't say whether a number move is waiting/);
});

// CodeAnt (PR #275): a device clock ahead of the database must not say the move can go ahead while the server still
// holds it (completing it then fails with ON_HOLD). The server's on_hold decides; the device's clock only when it is
// missing (an older server).
test("the server's on_hold decides the hold, not the device's clock", () => {
  const ahead = new Date("2026-12-06T13:00:00Z");   // the device thinks the hold is over
  assert.equal(moveStage({ status: "approved", hold_until: "2026-12-06T12:00:00Z", on_hold: true }, ahead).label, "Approved: on hold");
  const behind = new Date("2026-12-06T11:00:00Z");
  assert.equal(moveStage({ status: "approved", hold_until: "2026-12-06T12:00:00Z", on_hold: false }, behind).label, "Approved: can move at any time now");
});

// The action is a 44 px touch target (UX-19, D-82) whatever order the stylesheets load in: the shared .zs-btn rules
// (styles/components.css, settings/settings.css) set a smaller min-height with one class, so the 44 px rule needs two
// (CodeAnt nitpick, PR #275).
test("the zs-move-action button keeps its 44 px height over the shared button rules", () => {
  const css = readFileSync(new URL("./settings/settings.css", import.meta.url), "utf8");
  assert.match(css, /\.zs-btn\.zs-move-action\s*\{[^}]*min-height:\s*44px/);
});
