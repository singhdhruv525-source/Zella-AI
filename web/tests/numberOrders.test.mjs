import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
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

// #169 rebuild R1: owner decisions A1 and A4 (1 Dec 2026)
test("asking for a number is typed as REQUEST, a release as RELEASE (A1)", async () => {
  const { REQUEST_WORD } = await import("../src/admin/numberOrders.js");
  assert.deepEqual(REQUEST_WORD, { purchase: "REQUEST", release: "RELEASE" });
  const page = readFileSync(new URL("../src/admin/ProviderOrders.jsx", import.meta.url), "utf8");
  assert.doesNotMatch(page, /"BUY"/);
  assert.match(page, /word=\{REQUEST_WORD\[dialog\.kind\]\}/);
  assert.match(page, /confirm: REQUEST_WORD\[dialog\.kind\]/);
});

test("a request while ordering is off says it was recorded and nothing is bought; only a readable answer counts (A4)", async () => {
  const { requestOutcome } = await import("../src/admin/numberOrders.js");
  const off = "Recorded as a request. Number ordering isn't on, so nothing is bought or released until it is on and a Zella Voice owner approves it.";
  assert.equal(requestOutcome({ order: { status: "requested" }, ordering: { live: false, message: off } }), off);
  assert.match(requestOutcome({ order: { status: "requested" }, ordering: { live: true, message: null } }), /^Sent\. Either Zella Voice owner approves it/);
  // an older server without `ordering`: never claims ordering is on or off
  assert.match(requestOutcome({ order: { status: "requested" } }), /^Sent\. Either Zella Voice owner approves it/);
  for (const bad of [null, {}, { order: {} }, { order: { status: "cancelled" } }]) {
    assert.throws(() => requestOutcome(bad), /isn't known whether the request was recorded/, JSON.stringify(bad));
  }
});

test("while ordering is off an admin can still ask, typing the number; approving stays off (A4)", async () => {
  const { typedNumber } = await import("../src/admin/numberOrders.js");
  assert.equal(typedNumber(" +1 (415) 555-0123 "), "+14155550123");
  assert.equal(typedNumber("4155550123"), "");
  const page = readFileSync(new URL("../src/admin/ProviderOrders.jsx", import.meta.url), "utf8");
  // the two ask buttons no longer wait for ordering to be on; Approve still does (orderActions' approve)
  assert.doesNotMatch(page, /disabled=\{Boolean\(blocked\)\} onClick=\{\(\) => setDialog\(\{ kind:/);
  assert.match(page, /requestOutcome\(await callOwnerFunction\("number_order_request"/);
  assert.match(page, /typedNumber\(f\.e164\)/);
});

// #169 rebuild R2 (owner decision, 3 Dec 2026): an approved order that was never claimed
test("an approved order that wasn't claimed is offered Cancel to either Zella Voice owner, never once claimed or sent", async () => {
  const { canCancelApproved, cancelReasonProblem } = await import("../src/admin/numberOrders.js");
  const row = { status: "approved", requested_by: "a", decided_by_email: "owner@example.com" };
  assert.equal(canCancelApproved(row, { owner: true }), true);
  assert.equal(canCancelApproved(row, { owner: false }), false);
  for (const s of ["requested", "placing", "completed", "failed", "needs_check", "rejected", "cancelled"]) assert.equal(canCancelApproved({ ...row, status: s }, { owner: true }), false, s);
  assert.match(cancelReasonProblem("too short"), /10 to 300 characters/);
  assert.match(cancelReasonProblem("x".repeat(301)), /10 to 300 characters/);
  assert.equal(cancelReasonProblem("  Ordering was switched off  "), "");
  const page = readFileSync(new URL("../src/admin/ProviderOrders.jsx", import.meta.url), "utf8");
  assert.match(page, /canCancelApproved\(r, \{ owner \}\)/);   // owner is isPlatformOwner(me): the owner or the partner (D-80)
  assert.match(page, /cancelReasonProblem\(reason\)/);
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

// #169 rebuild R3 (D-114): a release request that expired while ordering was off
test("a release request that expired says so, with no person as decider", async () => {
  const { decidedBy, EXPIRED_REASON } = await import("../src/admin/numberOrders.js");
  assert.equal(EXPIRED_REASON, "Expired: not decided within 7 days while number ordering was off.");
  assert.equal(decidedBy({ status: "cancelled", decided_by_email: null, decision_reason: EXPIRED_REASON }), "Expired after 7 days");
  assert.equal(decidedBy({ status: "cancelled", decided_by_email: "owner@example.com", decision_reason: "Wrong number" }), "owner@example.com");
  assert.equal(decidedBy({ status: "approved", decided_by_email: null, decision_reason: "x" }), "Unknown");
  const sql = readFileSync(new URL("../../sql/zella_number_release_expiry.sql", import.meta.url), "utf8");
  assert.ok(sql.includes(`'${EXPIRED_REASON}'`), "the page and the database use the same words");
  const page = readFileSync(new URL("../src/admin/ProviderOrders.jsx", import.meta.url), "utf8");
  assert.match(page, /\{decidedBy\(r\)\}, \{when\(r\.decided_at\)\}/);
});
