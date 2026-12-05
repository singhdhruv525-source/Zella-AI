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
  assert.deepEqual(receptionistState(live), { label: "Online", tone: "success", live: true });
  assert.deepEqual(receptionistState(live, { paused: false, since: null }), { label: "Online", tone: "success", live: true });
  assert.deepEqual(receptionistState(live, null), { label: "Online", tone: "success", live: true });
  assert.deepEqual(receptionistState({ receptionist: { status: "paused" } }), { label: "Paused", tone: "warning", live: false });
});
