import { test } from "node:test";
import assert from "node:assert/strict";
import { businessNumberProgress } from "../src/admin/numberOrders.js";

const BIZ = "b1", OTHER = "b2";
const order = (status, extra = {}) => ({ id: `o-${status}`, kind: "purchase", business_id: BIZ, e164: "+14155550142", status, created_at: "2026-12-14T10:00:00Z", ...extra });
const states = (p) => p.steps.map((s) => s[2]);

test("no number and no order: pick one and ask (the first step is now)", () => {
  const p = businessNumberProgress({ businessId: BIZ, orders: [], numbers: [] });
  assert.equal(p.stage, "none"); assert.equal(p.canAsk, true);
  assert.deepEqual(states(p), ["current", "todo", "todo"]);
});

test("another business's order and a release don't count", () => {
  const p = businessNumberProgress({ businessId: BIZ, orders: [order("requested", { business_id: OTHER }), order("requested", { kind: "release" })], numbers: [] });
  assert.equal(p.stage, "none"); assert.equal(p.canAsk, true);
});

test("asked: waiting for a second owner; nothing more can be asked meanwhile", () => {
  const p = businessNumberProgress({ businessId: BIZ, orders: [order("requested")], numbers: [] });
  assert.equal(p.stage, "waiting"); assert.equal(p.canAsk, false);
  assert.deepEqual(states(p), ["done", "current", "todo"]);
  assert.match(p.steps[0][1], /\(415\) 555 0142/);
});

test("approved or being placed: being bought", () => {
  for (const s of ["approved", "placing"]) {
    const p = businessNumberProgress({ businessId: BIZ, orders: [order(s)], numbers: [] });
    assert.equal(p.stage, "buying", s); assert.deepEqual(states(p), ["done", "done", "current"], s); assert.equal(p.canAsk, false, s);
  }
});

test("needs a check at Telnyx, or bought but not assigned: needs a person, never shown as done", () => {
  const c = businessNumberProgress({ businessId: BIZ, orders: [order("needs_check")], numbers: [] });
  assert.equal(c.stage, "attention"); assert.deepEqual(states(c), ["done", "done", "attention"]); assert.equal(c.canAsk, false);
  const b = businessNumberProgress({ businessId: BIZ, orders: [order("completed")], numbers: [] });
  assert.equal(b.stage, "attention"); assert.deepEqual(states(b), ["done", "done", "attention"]);
});

test("rejected, canceled or failed: can be asked again, and says what happened", () => {
  for (const s of ["rejected", "cancelled", "failed"]) {
    const p = businessNumberProgress({ businessId: BIZ, orders: [order(s)], numbers: [] });
    assert.equal(p.stage, "none", s); assert.equal(p.canAsk, true, s); assert.ok(p.note, s);
  }
});

test("an active number: done, whatever the orders say; the newest order counts", () => {
  const p = businessNumberProgress({ businessId: BIZ, orders: [order("completed")], numbers: [{ e164: "+14155550142", status: "active" }] });
  assert.equal(p.stage, "assigned"); assert.deepEqual(states(p), ["done", "done", "done"]); assert.equal(p.canAsk, false);
  const newest = businessNumberProgress({ businessId: BIZ, numbers: [], orders: [
    order("requested", { id: "new", created_at: "2026-12-14T12:00:00Z" }), order("failed", { id: "old", created_at: "2026-12-13T12:00:00Z" })] });
  assert.equal(newest.stage, "waiting");
});

test("a paused number is not counted as ready", () => {
  const p = businessNumberProgress({ businessId: BIZ, orders: [], numbers: [{ e164: "+14155550142", status: "paused" }] });
  assert.notEqual(p.stage, "assigned");
});

test("where the business's numbers aren't loaded (setup), a completed purchase is never shown as assigned (CodeAnt on #821)", () => {
  // the assignment can fail after the purchase (#820: assign_error, an alert); only the business's own numbers prove it
  const p = businessNumberProgress({ businessId: BIZ, orders: [order("completed")] });
  assert.equal(p.stage, "bought"); assert.deepEqual(states(p), ["done", "done", "current"]);
  assert.match(p.steps[2][1], /Phone tab/);
  assert.equal(p.canAsk, false);
  assert.equal(businessNumberProgress({ businessId: BIZ, orders: [] }).stage, "none");
});

test("a number an admin assigned by hand (no order): says so, never 'pick a number'", () => {
  const p = businessNumberProgress({ businessId: BIZ, orders: [], numbers: [{ e164: "+14155550142", status: "active" }] });
  assert.equal(p.stage, "assigned");
  assert.doesNotMatch(p.steps.map((s) => s[1]).join(" "), /Pick a free number/);
  assert.match(p.steps[0][1], /assigned on Numbers/i);
});

// Call forwarding (owner, 14 Dec 2026: the approved mock-up create-phone-forward; named Call forwarding by the owner): the forwarding steps, the first one
// following the number's own progress, the others "Not yet" until the forwarding check is built
test("forwarding shows the mock-up's four steps; the first follows the number", async () => {
  const { forwardingSteps } = await import("../src/admin/numberOrders.js");
  const titles = (s) => s.map(([t]) => t);
  const none = forwardingSteps(businessNumberProgress({ businessId: "b1", orders: [] }));
  assert.deepEqual(titles(none), ["Zella Voice number", "Instructions to the owner", "Owner turns on forwarding", "Test call passed"]);
  assert.deepEqual(none.map(([, , st]) => st), ["current", "todo", "todo", "todo"]);
  assert.equal(none[0][1], "Pick a free number above and ask to buy it");
  const waiting = forwardingSteps(businessNumberProgress({ businessId: "b1", orders: [{ kind: "purchase", business_id: "b1", status: "requested", e164: "+14155550142", created_at: "2026-12-14" }] }));
  assert.equal(waiting[0][1], "(415) 555 0142 picked, waiting for approval");
  assert.equal(waiting[0][2], "current");
  const done = forwardingSteps(businessNumberProgress({ businessId: "b1", orders: [], numbers: [{ status: "active", e164: "+14155550142" }] }));
  assert.equal(done[0][2], "done");
});

// CodeAnt on #829: a number of another location (main: false from business_detail) is not this business's own number
test("a number that belongs to another location doesn't make the business's own number done", () => {
  const p = businessNumberProgress({ businessId: BIZ, orders: [], numbers: [{ e164: "+14155550199", status: "active", main: false }] });
  assert.equal(p.stage, "none"); assert.equal(p.canAsk, true);
  const own = businessNumberProgress({ businessId: BIZ, orders: [], numbers: [{ e164: "+14155550100", status: "active", main: true }] });
  assert.equal(own.stage, "assigned");
  // an older server sends no main flag: counted as before
  assert.equal(businessNumberProgress({ businessId: BIZ, orders: [], numbers: [{ e164: "+14155550100", status: "active" }] }).stage, "assigned");
});

// Owner, 14 Dec 2026 (CodeAnt on #832): the business's own number follows its newest MAIN purchase; a newer extra
// (add-on) or location number order never stands in for it. An order from before purpose existed counts as main.
test("the newest main purchase is followed, never a newer extra or location one", () => {
  const main = order("requested", { id: "m1", purpose: "main", created_at: "2026-12-14T10:00:00Z" });
  const extra = order("rejected", { id: "x1", purpose: "extra", created_at: "2026-12-14T11:00:00Z" });
  const loc = order("approved", { id: "l1", purpose: "location", created_at: "2026-12-14T12:00:00Z" });
  const p = businessNumberProgress({ businessId: BIZ, orders: [loc, extra, main], numbers: [] });
  assert.equal(p.order.id, "m1");
  assert.equal(p.stage, "waiting");
  assert.equal(p.canAsk, false);
});

test("with only extra or location orders the main number can still be asked for", () => {
  const p = businessNumberProgress({ businessId: BIZ, orders: [order("requested", { purpose: "extra" }), order("approved", { purpose: "location" })], numbers: [] });
  assert.equal(p.order, null);
  assert.equal(p.canAsk, true);
});

test("an order without a purpose (listed before the database change) counts as main, as before", () => {
  const p = businessNumberProgress({ businessId: BIZ, orders: [order("requested")], numbers: [] });
  assert.equal(p.stage, "waiting");
});

// CodeAnt on #832: a business id in capitals is the same business as the database's lowercase one
test("the business is matched whatever the letter case of its id", () => {
  const id = "b1000000-0000-4000-8000-00000000abcd";
  const p = businessNumberProgress({ businessId: id.toUpperCase(), orders: [order("requested", { business_id: id })], numbers: [] });
  assert.equal(p.stage, "waiting");
  const q = businessNumberProgress({ businessId: id, orders: [order("requested", { business_id: id.toUpperCase() })], numbers: [] });
  assert.equal(q.stage, "waiting");
});

// CodeAnt on #832: an active number on the main location that an extra (add-on) or location order bought is not the
// business's own number, so the main number can still be asked for
test("an active add-on or location number on the main location is not the business's own number", () => {
  const extra = order("completed", { id: "x1", e164: "+14155550177", purpose: "extra" });
  const loc = order("completed", { id: "l1", e164: "+14155550178", purpose: "location" });
  const nums = [{ e164: "+14155550177", status: "active", main: true }, { e164: "+14155550178", status: "active", main: true }];
  const p = businessNumberProgress({ businessId: BIZ, orders: [extra, loc], numbers: nums });
  assert.equal(p.stage, "none");
  assert.equal(p.canAsk, true);
});

test("a number its main order bought, or one assigned by hand, is still the business's own number", () => {
  const main = order("completed", { id: "m1", e164: "+14155550179", purpose: "main" });
  const p = businessNumberProgress({ businessId: BIZ, orders: [main], numbers: [{ e164: "+14155550179", status: "active", main: true }] });
  assert.equal(p.stage, "assigned");
  const q = businessNumberProgress({ businessId: BIZ, orders: [order("completed", { id: "x2", e164: "+14155550180", purpose: "extra" })],
    numbers: [{ e164: "+14155550181", status: "active", main: true }] });
  assert.equal(q.stage, "assigned");
});

// CodeAnt (numberOrders ~46): with an active number and a newer purchase for a different number, the steps named the
// purchase's number as the one asked for while the assigned number is another. The steps speak of the active number:
// its own purchase when there is one, else assigned by hand.
test("an active number's steps name it, not a purchase for another number", () => {
  const other = order("failed", { id: "other", e164: "+14155550199", created_at: "2026-12-14T12:00:00Z" });
  const p = businessNumberProgress({ businessId: BIZ, orders: [other], numbers: [{ e164: "+14155550142", status: "active" }] });
  assert.equal(p.stage, "assigned");
  assert.doesNotMatch(p.steps.map((s) => s[1]).join(" "), /0199/);
  assert.match(p.steps[0][1], /assigned on Numbers/i);
  assert.equal(p.order, null);
  // its own purchase, older than the other one, is the one named
  const own = order("completed", { id: "own", created_at: "2026-12-13T12:00:00Z" });
  const q = businessNumberProgress({ businessId: BIZ, orders: [other, own], numbers: [{ e164: "+14155550142", status: "active" }] });
  assert.match(q.steps[0][1], /\(415\) 555 0142 asked for/);
  assert.equal(q.order.id, "own");
});
