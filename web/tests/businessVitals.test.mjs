// A business page's vital tiles (src/business/vitals.js).
import test from "node:test";
import assert from "node:assert/strict";
import { callsTile, goLiveTile, initials, numberTile, ownerTile, planTile, vitalTiles } from "../src/business/vitals.js";

test("owner: the active owner member first, then the invitation, then none", () => {
  assert.deepEqual(ownerTile({ members: [{ role: "staff", status: "active", email: "s***@x.test" }, { role: "owner", status: "active", name: "Ana Diaz", email: "a***@x.test" }] }),
    { label: "Owner", value: "Ana Diaz", note: "a***@x.test" });
  assert.equal(ownerTile({ members: [{ role: "owner", status: "removed", email: "o" }], invitation: { email: "b***@x.test", status: "expired" } }).tone, "warning");
  assert.equal(ownerTile({ invitation: { email: "b***@x.test", status: "sent" } }).note, "Invitation sent");
  assert.deepEqual(ownerTile({}), { label: "Owner", value: "No owner yet", note: "Invite one from People", tone: "warning" });
});

test("plan, number and calls never show a made-up value", () => {
  assert.equal(planTile({}).value, "Not available");
  assert.equal(planTile({ plan: { available: false } }).value, "Not available");
  assert.equal(planTile({ plan: { available: true, plan: null } }).value, "No plan");
  assert.deepEqual(planTile({ plan: { available: true, plan: { tier: "growth", billing_interval: "monthly", version: 3 } } }), { label: "Plan", value: "Growth", note: "Monthly, version 3" });
  assert.equal(numberTile({ numbers: { available: true, rows: [] } }).value, "None yet");
  assert.deepEqual(numberTile({ numbers: { available: true, rows: [{ e164: "+15555550100", status: "active" }, { e164: "+15555550101" }] } }),
    { label: "Phone number", value: "+15555550100", note: "and 1 more" });
  assert.equal(callsTile({}).value, "Not available");
  assert.equal(callsTile({ callCount: 1234 }).value, "1,234");
});

test("go live: progress from the server's reports, or not available", () => {
  assert.equal(goLiveTile({}).value, "Not available");
  const t = goLiveTile({ activation: { available: true, report: { checks: [{ key: "phone", ok: true }, { key: "test_call", ok: false }] } } });
  assert.deepEqual([t.value, t.note, t.progress, t.tone], ["1 of 2", "1 still to do", 0.5, "warning"]);
  assert.equal(vitalTiles({}).length, 5);
});

test("initials for the badge", () => {
  assert.equal(initials("Glow Studio"), "GS");
  assert.equal(initials("bright smile dental"), "BS");
  assert.equal(initials(""), "?");
});
