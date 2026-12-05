// R12e (UX-1, NN-11): while the failed payment stop is enforced, the receptionist is never shown as "Online" or
// "Handling calls 24/7": it reads as paused for the payment, and says calls go to the business's own phone.
import test from "node:test";
import assert from "node:assert/strict";
import { receptionistState } from "../src/businessWorkspace.js";

const live = { receptionist: { status: "active" }, phone_connected: true };

test("stopped for payment: paused, not live, says where calls go (D-76: the fallback number)", () => {
  for (const role of ["owner", "admin"]) {
    const a = receptionistState({ ...live, role }, { paused: true, since: "2026-12-05T10:00:00Z" });
    assert.equal(a.live, false);
    assert.equal(a.label, "Paused for payment");
    assert.equal(a.tone, "warning");
    assert.equal(a.note, "Calls are going to your fallback number until the plan bill is paid.");
  }
});

test("managers, staff and viewers: no money or billing words (D-152)", () => {
  for (const role of ["manager", "staff", "viewer", undefined]) {
    const a = receptionistState({ ...live, role }, { paused: true, since: "2026-12-05T10:00:00Z" });
    assert.equal(a.live, false);
    assert.equal(a.label, "Service paused");
    assert.equal(a.note, "Calls are going to the business's fallback number.");
    assert.doesNotMatch(`${a.label} ${a.note}`, /\b(bill|billing|payment|card|pay|paid|plan)\b/i, String(role));
  }
});

test("otherwise unchanged", () => {
  assert.deepEqual(receptionistState(live), { label: "Online", tone: "success", live: true });
  assert.deepEqual(receptionistState(live, { paused: false, since: null }), { label: "Online", tone: "success", live: true });
  assert.deepEqual(receptionistState(live, null), { label: "Online", tone: "success", live: true });
  assert.deepEqual(receptionistState({ receptionist: { status: "paused" } }), { label: "Paused", tone: "warning", live: false });
});
