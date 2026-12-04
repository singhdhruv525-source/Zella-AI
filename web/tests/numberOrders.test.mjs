import { test } from "node:test";
import { readFileSync } from "node:fs";
import assert from "node:assert/strict";
import { ORDER_STATUS, orderActions, ordersBlocked } from "../src/admin/numberOrders.js";

test("ordering is off until both keys are added, then until the owner switches it on", () => {
  assert.match(ordersBlocked({ telnyx: false, vapi: true, enabled: true }), /^Not connected yet/);
  assert.match(ordersBlocked({ telnyx: true, vapi: false, enabled: true }), /^Not connected yet/);
  assert.match(ordersBlocked({ telnyx: true, vapi: true, enabled: false }), /switched off/);
  assert.equal(ordersBlocked({ telnyx: true, vapi: true, enabled: true }), "");
  assert.equal(ordersBlocked(null), "");
});

test("only an owner who didn't ask is offered Approve, and only while ordering is on", () => {
  const row = { status: "requested", requested_by: "a" };
  assert.deepEqual(orderActions(row, { you: "a", owner: true, manage: true, blocked: "" }), { approve: false, reject: false, cancel: true, resolve: false });
  assert.deepEqual(orderActions(row, { you: "b", owner: true, manage: true, blocked: "" }), { approve: true, reject: true, cancel: true, resolve: false });
  assert.deepEqual(orderActions(row, { you: "b", owner: true, manage: true, blocked: "off" }), { approve: false, reject: true, cancel: true, resolve: false });
  assert.deepEqual(orderActions(row, { you: "b", owner: false, manage: true, blocked: "" }), { approve: false, reject: false, cancel: false, resolve: false });
  assert.deepEqual(orderActions({ ...row, status: "approved" }, { you: "b", owner: true, manage: true, blocked: "" }), { approve: false, reject: false, cancel: false, resolve: false });
});

test("only an owner is offered recording what the provider shows for an order that needs a check", () => {
  const row = { status: "needs_check", requested_by: "a" };
  assert.equal(orderActions(row, { you: "a", owner: true, manage: true, blocked: "off" }).resolve, true);
  assert.equal(orderActions(row, { you: "b", owner: false, manage: true, blocked: "" }).resolve, false);
  assert.equal(orderActions({ ...row, status: "failed" }, { you: "a", owner: true, manage: true, blocked: "" }).resolve, false);
});

test("every state has words without dashes", () => {
  for (const k of ["requested", "approved", "placing", "completed", "failed", "needs_check", "rejected", "cancelled"]) {
    assert.ok(ORDER_STATUS[k]); assert.doesNotMatch(ORDER_STATUS[k][0], /[-–—]/);
  }
});

// owner decisions of 3 Dec 2026 (PR #169 review)
test("an approved order that wasn't claimed is offered Cancel to any Zella Voice owner, never once claimed or sent", async () => {
  const { canCancelApproved, cancelReasonProblem } = await import("../src/admin/numberOrders.js");
  const row = { status: "approved", requested_by: "a", decided_by_email: "owner@example.com" };
  assert.equal(canCancelApproved(row, { owner: true }), true);
  assert.equal(canCancelApproved(row, { owner: false }), false);
  for (const s of ["requested", "placing", "completed", "failed", "needs_check", "rejected", "cancelled"]) assert.equal(canCancelApproved({ ...row, status: s }, { owner: true }), false, s);
  assert.match(cancelReasonProblem("too short"), /10 to 300 characters/);
  assert.match(cancelReasonProblem("x".repeat(301)), /10 to 300 characters/);
  assert.equal(cancelReasonProblem("  Ordering was switched off  "), "");
  const page = readFileSync(new URL("../src/admin/ProviderOrders.jsx", import.meta.url), "utf8");
  assert.match(page, /canCancelApproved\(r, \{ owner \}\)/);
  assert.match(page, /callOwnerFunction\("number_order_cancel_approved", \{ id: dialog\.cancelApproved\.id, reason \}\)/);   // checked below
  assert.match(page, /cancelReasonProblem\(reason\)/);
});

test("a release request that expired says so, with no person as decider", async () => {
  const { decidedBy, EXPIRED_REASON } = await import("../src/admin/numberOrders.js");
  assert.equal(EXPIRED_REASON, "Expired: not decided within 7 days while number ordering wasn't live.");
  assert.equal(decidedBy({ status: "cancelled", decided_by_email: null, decision_reason: EXPIRED_REASON }), "Expired after 7 days");
  assert.equal(decidedBy({ status: "cancelled", decided_by_email: "owner@example.com", decision_reason: "Wrong number" }), "owner@example.com");
  assert.equal(decidedBy({ status: "approved", decided_by_email: null, decision_reason: "x" }), "Unknown");
  const sql = readFileSync(new URL("../../sql/zella_number_release_expiry.sql", import.meta.url), "utf8");
  assert.ok(sql.includes(`'${EXPIRED_REASON.replace(/'/g, "''")}'`), "the page and the database use the same words (SQL doubles the apostrophe)");
});

test("a cancel of an approved order is reported only from an answer that names this order as cancelled", async () => {
  const { cancelledOrder } = await import("../src/admin/numberOrders.js");
  assert.deepEqual(cancelledOrder({ order: { id: "o1", status: "cancelled" } }, "o1"), { id: "o1", status: "cancelled" });
  for (const bad of [{}, null, { order: {} }, { order: { id: "o2", status: "cancelled" } }, { order: { id: "o1", status: "approved" } }]) {
    assert.throws(() => cancelledOrder(bad, "o1"), /isn't known whether the order was canceled/, JSON.stringify(bad));
  }
  const page = readFileSync(new URL("../src/admin/ProviderOrders.jsx", import.meta.url), "utf8");
  assert.match(page, /cancelledOrder\(await callOwnerFunction\("number_order_cancel_approved", \{ id: dialog\.cancelApproved\.id, reason \}\), dialog\.cancelApproved\.id\)/);
});
