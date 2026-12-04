// A business page's one "Go live readiness" list (src/business/goLiveReadiness.js), from the server's two reports.
import test from "node:test";
import assert from "node:assert/strict";
import { GROUPS, goLiveRows, goLiveSummary } from "../src/business/goLiveReadiness.js";

// the shapes zella_business_readiness and zella_activation_report return (checked on the production copy, 30 Nov 2026)
const ladder = { state: "saved", checks: [
  { key: "owner", ok: true, detail: "Owner active or invited" }, { key: "steps", ok: true, detail: "Setup steps saved" },
  { key: "hours", ok: false, detail: "Add opening hours so times can be offered" }, { key: "records", ok: false, detail: "No industry records switched on yet" },
  { key: "phone", ok: true, detail: "Number assigned" }, { key: "voice", ok: false, detail: "Voice connection not active" },
  { key: "capabilities", ok: true, detail: "All set up" }, { key: "receptionist", ok: true, detail: "AI receptionist ready" },
  { key: "live", ok: false, detail: "Business active, but calls aren't answered yet" },
] };
const list = { live: true, ready: false, checks: [
  { key: "owner", ok: true, label: "An owner has accepted their invitation" }, { key: "phone", ok: false, label: "Phone line connected" },
  { key: "assistant", ok: false, label: "AI assistant connected" }, { key: "agent", ok: false, label: "AI receptionist has instructions" },
  { key: "transfer", ok: false, label: "A way for callers to reach a person" }, { key: "knowledge", ok: false, label: "At least one approved answer is ready" },
  { key: "automations", ok: false, label: "At least one automation switched on" }, { key: "test_call", ok: false, label: "A test call passed" },
  { key: "identity", ok: false, label: "Owner identity verified" }, { key: "payment", ok: true, label: "First payment confirmed" },
] };

test("one row per thing checked: 19 server checks become 14 rows, in three groups", () => {
  const g = goLiveRows(ladder, list);
  assert.equal(g.total, 14);
  assert.deepEqual(GROUPS.map(([k]) => k), ["setup", "phone", "calls"]);
  assert.deepEqual([...new Set(g.rows.map((r) => r.group))], ["setup", "phone", "calls"]);
});

test("a row is done only when every server answer for it is, and says which part isn't", () => {
  const g = goLiveRows(ladder, list);
  const row = (k) => g.rows.find((r) => r.key === k);
  assert.equal(row("owner").ok, true);                  // both say yes
  assert.equal(row("phone").ok, false);                 // number assigned, line not connected
  assert.equal(row("phone").detail, "Not yet");
  assert.equal(row("receptionist").ok, false);           // exists, but no instructions
  assert.equal(row("hours").detail, "Add opening hours so times can be offered");
  assert.equal(row("steps").detail, "Setup steps saved");
});

test("honest summary: marked live with open checks says so", () => {
  const g = goLiveRows(ladder, list);
  assert.equal(g.live, true);
  assert.equal(goLiveSummary(g), `Marked live, but ${g.total - g.done} checks aren't done yet.`);
  assert.equal(goLiveSummary({ live: false, done: 3, total: 3 }), "Everything needed to go live is in place.");
  assert.equal(goLiveSummary({ live: false, done: 1, total: 3 }), "1 of 3 done. These are left before this business can take calls.");
  assert.equal(goLiveSummary({ live: true, done: 2, total: 3 }), "Marked live, but 1 check isn't done yet.");
});

test("works with either report alone, keeps checks it doesn't know, and returns null with neither", () => {
  assert.equal(goLiveRows(null, null), null);
  assert.equal(goLiveRows(undefined, { checks: [] }), null);
  assert.equal(goLiveRows(ladder, null).rows.some((r) => r.key === "transfer"), false);
  const extra = goLiveRows(null, { checks: [{ key: "new_check", ok: false, label: "Something new" }] });
  assert.deepEqual(extra.rows, [{ key: "new_check", title: "Something new", group: "calls", ok: false, detail: "Not yet" }]);
});

test("a check passed without the thing happening shows the server's words, as not needed, never as done", () => {
  const g = goLiveRows(null, { checks: [{ key: "payment", ok: true, not_needed: true, label: "First payment: not needed until payments are live" }] });
  assert.deepEqual(g.rows[0], { key: "payment", title: "First payment", group: "calls", ok: true, detail: "Not needed until payments are live", notNeeded: true });
  const paid = goLiveRows(null, { checks: [{ key: "payment", ok: true, label: "First payment confirmed" }] });
  assert.equal(paid.rows[0].notNeeded, undefined);
  assert.equal(paid.rows[0].detail, "Done");
});
