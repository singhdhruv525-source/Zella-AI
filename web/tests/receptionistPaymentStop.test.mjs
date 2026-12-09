// R12e (UX-1, NN-11): while the failed payment stop is enforced, the receptionist is never shown as "Online" or
// "Handling calls 24/7": it reads as paused for the payment, and says calls go to the business's own phone.
import test from "node:test";
import assert from "node:assert/strict";
import { receptionistState } from "../src/businessWorkspace.js";

const live = { receptionist: { status: "active" }, phone_connected: true };

test("stopped for payment: paused, not live, says where calls go", () => {
  const a = receptionistState(live, { paused: true, since: "2026-12-05T10:00:00Z" });
  assert.equal(a.live, false);
  assert.equal(a.label, "Paused for payment");
  assert.equal(a.tone, "warning");
  assert.match(a.note, /forwarded to your own phone until the plan is paid/);
});

test("otherwise unchanged", () => {
  assert.deepEqual(receptionistState(live, { paused: false, since: null }), { label: "Online", tone: "success", live: true });
  assert.deepEqual(receptionistState({ receptionist: { status: "paused" } }), { label: "Paused", tone: "warning", live: false });
  assert.deepEqual(receptionistState({ receptionist: { status: "paused" } }, { unknown: true, paused: false }), { label: "Paused", tone: "warning", live: false });
});

// CodeAnt on #683 (businessWorkspace.js:17), wording chosen by the coordinator (option A, 9 Dec): with no answer yet,
// or one that couldn't be read, the receptionist is never claimed Online: "Checking…" while loading (no note), "Status
// unknown" with the banner's sentence when the read failed or is out of date; neutral, no live dot
test("payment stop not known: never Online", () => {
  const checking = { label: "Checking…", tone: "", live: false, note: "" };
  assert.deepEqual(receptionistState(live), checking);
  assert.deepEqual(receptionistState(live, null), checking);
  const unknown = { label: "Status unknown", tone: "", live: false, note: "We couldn't check the payment status." };
  assert.deepEqual(receptionistState(live, { paused: false, since: null, unknown: true }), unknown);
  assert.deepEqual(receptionistState(live, { paused: false, since: null, stale: true }), unknown);
  // an out of date "paused" answer still reads as paused for payment
  assert.equal(receptionistState(live, { paused: true, since: null, stale: true }).label, "Paused for payment");
});
