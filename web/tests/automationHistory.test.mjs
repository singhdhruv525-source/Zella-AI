import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { changedBy, loadAutomationHistory, statusChange } from "../src/automationHistory.js";

const client = (rpc, table) => {
  const asked = [];
  const q = { select: () => q, eq: () => q, order: () => q, limit: async () => table };
  return { asked, rpc: async (name, args) => { asked.push([name, args]); return rpc; }, from: (t) => { asked.push([t]); return q; } };
};

test("a change by Zella Voice reads Zella Voice, a teammate's their name, a former one's A team member (D-363)", () => {
  assert.equal(changedBy({ by_zella: true, user_id: null }, { u1: "Olive Owner" }), "Zella Voice");
  assert.equal(changedBy({ by_zella: false, user_id: "u1" }, { u1: "Olive Owner" }), "Olive Owner");
  assert.equal(changedBy({ by_zella: false, user_id: "u2" }, { u1: "Olive Owner" }), "A team member");
});

test("a status change in words, nothing when it didn't change", () => {
  assert.equal(statusChange({ from: "active", to: "paused" }), ", active to paused");
  assert.equal(statusChange({ from: null, to: "active" }), ", None to active");
  assert.equal(statusChange({ from: "active", to: "active" }), "");
  assert.equal(statusChange({ from: "active", to: null }), "");
});

test("the history comes from the server function and the table is never read once it exists", async () => {
  const row = { id: "a", automation_id: "x", by_zella: true, user_id: null };
  const c = client({ data: [row], error: null });
  assert.deepEqual(await loadAutomationHistory(c, "b1"), { rows: [row], failed: false });
  assert.deepEqual(c.asked, [["zella_automation_history", { p_business_id: "b1" }]]);
});

test("any other failure says so and never falls back to the table", async () => {
  const c = client({ data: null, error: { code: "P0001", message: "NOT_ALLOWED" } });
  assert.deepEqual(await loadAutomationHistory(c, "b1"), { rows: [], failed: true });
  assert.equal(c.asked.length, 1);
  assert.deepEqual(await loadAutomationHistory(client({ data: null, error: null }), "b1"), { rows: [], failed: true });
});

test("before the update is applied: the table, in the same shape; a missing table is no failure, any other error is", async () => {
  const gone = { data: null, error: { code: "PGRST202" } };
  const t = { data: [{ id: "a", entity_id: "x", action: "automation.paused", created_at: "2026-12-23T10:00:00Z", user_id: "u1", old_data: { status: "active" }, new_data: { status: "paused" } }], error: null };
  assert.deepEqual(await loadAutomationHistory(client(gone, t), "b1"), { rows: [{ id: "a", automation_id: "x", action: "automation.paused", at: "2026-12-23T10:00:00Z", user_id: "u1", by_zella: false, from: "active", to: "paused" }], failed: false });
  assert.deepEqual(await loadAutomationHistory(client(gone, { data: null, error: { code: "42P01" } }), "b1"), { rows: [], failed: false });
  assert.deepEqual(await loadAutomationHistory(client(gone, { data: null, error: { code: "42501" } }), "b1"), { rows: [], failed: true });
});

test("no page reads the audit or support access tables itself: only the fallback names audit_logs", () => {
  for (const f of ["BusinessControls.jsx", "BusinessAutomationRuns.jsx", "BusinessAccess.jsx"]) {
    assert.doesNotMatch(readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8"), /from\("(audit_logs|support_access_grants)"\)/, f);
  }
});
