import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { ORDER_STATUS, orderActions, orderDoneWords, ordersBlocked } from "../src/admin/numberOrders.js";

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

// CodeAnt on #823 (providers.ts:324): a purchase approved, or recorded as bought after a check, says what happened to
// its business's messaging profile; anything else says only what happened to the order
test("an order's answer says what happened to the business's messaging profile", () => {
  assert.equal(orderDoneWords({ order: { status: "completed" } }, "Outcome recorded."), "Outcome recorded.");
  assert.equal(orderDoneWords(null, "Order rejected."), "Order rejected.");
  const pending = "The number is bought, but this business's messaging profile wasn't checked or made just now. Open the business's Phone tab: Texting shows what's left to do.";
  assert.equal(orderDoneWords({ messaging: { numbers_pending: true, numbers_error: pending } }, "Outcome recorded."), `Outcome recorded. ${pending}`);
  assert.match(orderDoneWords({ messaging: { status: "failed", error: "Telnyx refused the profile (down)" } }, "Done at the provider."), /^Done at the provider\. This business's messaging profile wasn't made\./);
  assert.match(orderDoneWords({ messaging: { status: "ready", numbers_refused: ["+14155550123"] } }, "Outcome recorded."), /^Outcome recorded\. 1 of the business's numbers wasn't put on its messaging profile\./);
  assert.equal(orderDoneWords({ messaging: { status: "ready" } }, "Outcome recorded."), "Outcome recorded. The business's messaging profile is ready.");
  assert.equal(orderDoneWords({ messaging: { numbers_on_profile: 1 } }, "Done at the provider."), "Done at the provider. The business's messaging profile is ready.");
});

test("the orders page says the messaging profile's outcome after approving and after recording an outcome", () => {
  const src = readFileSync(new URL("../src/admin/ProviderOrders.jsx", import.meta.url), "utf8");
  assert.match(src, /orderDoneWords\(r, r\.order\?\.status === "completed"/);
  assert.match(src, /const r = await callOwnerFunction\("number_order_resolve"/);
  assert.match(src, /onDone\(orderDoneWords\(r, "Outcome recorded\."\)\)/);
  // the dialog no longer says nothing is sent: a bought number's business gets its messaging profile at Telnyx
  assert.doesNotMatch(src, /Nothing is sent to a provider from here/);
  assert.match(src, /this business's messaging profile is then made at Telnyx/);
});

test("a messaging profile Telnyx may still be making is said as still being made after a purchase", () => {
  assert.equal(orderDoneWords({ messaging: { status: "creating", error: "Telnyx didn't answer in time." } }, "Outcome recorded."),
    "Outcome recorded. Telnyx didn't answer in time.");
});

test("CodeAnt on #823: a number that left the business while it was put on the profile is never called ready", () => {
  const one = orderDoneWords({ messaging: { status: "ready", numbers_on_profile: 1, numbers_left_business: ["+14155550102"] } }, "Outcome recorded.");
  assert.doesNotMatch(one, /is ready/);
  assert.match(one, /^Outcome recorded\. 1 of the business's numbers left it while it was being put on its messaging profile\. Put it on a messaging profile from the business that has it now\.$/);
  const two = orderDoneWords({ messaging: { status: "ready", numbers_left_business: ["+14155550102", "+14155550103"] } }, "Done at the provider.");
  assert.match(two, /^Done at the provider\. 2 of the business's numbers left it while they were being put on its messaging profile\. Put them on a messaging profile from the business that has them now\.$/);
  // both kinds at once: the missing numbers first, then the ones that left
  const both = orderDoneWords({ messaging: { status: "ready", numbers_refused: ["+14155550104"], numbers_left_business: ["+14155550102"] } }, "Outcome recorded.");
  assert.match(both, /^Outcome recorded\. 1 of the business's numbers wasn't put on its messaging profile\. Open the business's Phone tab: Texting shows what's left to do\. 1 of the business's numbers left it /);
});

test("a purchase Telnyx didn't confirm says it is being checked and isn't bought twice (D-356)", () => {
  assert.equal(orderDoneWords({ order: { status: "placing" }, checking: true }, "Recorded. Check the order's status."),
    "Telnyx didn't confirm this purchase yet. Zella Voice is checking and won't buy it twice. This order shows the result, and the owners get an alert if a person has to look.");
});
