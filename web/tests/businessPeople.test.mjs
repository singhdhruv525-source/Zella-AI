// BIZ-21: the page shows when Resend can go again, from the server's rule.
import test from "node:test";
import assert from "node:assert/strict";
import { RESEND_COOLDOWN_MINUTES, resendAt } from "../src/business/people.js";

test("resend cooldown mirrors the server's five minutes", () => {
  const now = new Date("2026-11-16T12:00:00Z");
  assert.equal(RESEND_COOLDOWN_MINUTES, 5);
  assert.equal(resendAt(null, now), null);
  assert.equal(resendAt("2026-11-16T11:50:00Z", now), null);
  assert.equal(resendAt("2026-11-16T11:58:00Z", now).toISOString(), "2026-11-16T12:03:00.000Z");
});

// #169 rebuild R7 (D-115): the roles an admin may give a member from the business page
import { ROLE_CHOICES, roleChoices, roleLabel } from "../src/business/people.js";

test("role choices: admin, manager, staff and viewer, never owner, never the role they have", () => {
  assert.deepEqual(ROLE_CHOICES.map(([v]) => v), ["admin", "manager", "staff", "viewer"]);
  assert.deepEqual(roleChoices({ role: "staff", status: "active" }).map(([v]) => v), ["admin", "manager", "viewer"]);
  assert.deepEqual(roleChoices({ role: "owner", status: "active" }), []);   // owners change only by ownership transfer
  assert.deepEqual(roleChoices({ role: "viewer", status: "suspended" }).map(([v]) => v), ["admin", "manager", "staff"]);
  assert.deepEqual(roleChoices(null), []);
  assert.equal(roleLabel("manager"), "Manager");
  assert.equal(roleLabel("owner"), "Owner");
});
