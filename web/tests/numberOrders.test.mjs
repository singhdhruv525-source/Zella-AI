import { test } from "node:test";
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

test("the server's can_decide wins: the partner approves, the owner who asked doesn't (AA1, sql/zella_number_order_approvers.sql)", () => {
  const row = { status: "requested", requested_by: "a" };
  assert.equal(orderActions({ ...row, can_decide: true }, { you: "p", owner: false, manage: true, blocked: "" }).approve, true);
  assert.equal(orderActions({ ...row, can_decide: false }, { you: "b", owner: true, manage: true, blocked: "" }).reject, false);
  assert.equal(orderActions({ ...row, can_decide: true }, { you: "p", owner: false, manage: true, blocked: "off" }).approve, false);
});

test("the server's can_resolve wins: the partner records an outcome too, not only an owner (AA1, CodeRabbit on PR #181)", () => {
  const row = { status: "needs_check", requested_by: "a" };
  assert.equal(orderActions({ ...row, can_resolve: true }, { you: "p", owner: false, manage: true, blocked: "" }).resolve, true);
  assert.equal(orderActions({ ...row, can_resolve: false }, { you: "o", owner: true, manage: true, blocked: "" }).resolve, false);
});
