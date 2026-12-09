// #169 rebuild R5: the number and seat limits on the business page say what the database enforces, and "Not known" when
// the read failed, never 0 (UX-1, NN-11).
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { numbersSummary, seatsSummary, requestsLine, LIMITS_NOT_KNOWN } from "../src/business/limits.js";

const plan = { available: true, status: "plan", numbers: { limit: 2, used: 1 }, seats: { limit: 5, used: 4, invitations: 2 }, openNumberRequests: 2, openInvitations: 3 };

test("a failed or missing read is Not known, never 0", () => {
  for (const l of [undefined, null, { available: false }]) {
    assert.deepEqual(numbersSummary(l), { value: "Not known", detail: LIMITS_NOT_KNOWN, full: false });
    assert.deepEqual(seatsSummary(l), { value: "Not known", detail: LIMITS_NOT_KNOWN, full: false });
    assert.equal(requestsLine(l), null);
  }
  assert.doesNotMatch(LIMITS_NOT_KNOWN, /\b0\b/);
});

test("a saved plan: N of M, and full at the limit", () => {
  assert.deepEqual(numbersSummary(plan), { value: "1 of 2", detail: "Numbers in use on the plan. Paused numbers don't count.", full: false });
  const full = numbersSummary({ ...plan, numbers: { limit: 2, used: 2 } });
  assert.equal(full.value, "2 of 2");
  assert.equal(full.full, true);
  assert.match(full.detail, /Assigning another number is refused/);
  assert.deepEqual(seatsSummary(plan), { value: "4 of 5", detail: "Seats in use, including 2 invitations still holding a seat.", full: false });
  assert.equal(seatsSummary({ ...plan, seats: { limit: 5, used: 1, invitations: 0 } }).detail, "Seats in use.");
  assert.equal(seatsSummary({ ...plan, seats: { limit: 5, used: 2, invitations: 1 } }).detail, "Seats in use, including 1 invitation still holding a seat.");
  assert.equal(seatsSummary({ ...plan, seats: { limit: 2, used: 2, invitations: 0 } }).full, true);
});

test("a saved plan that allows none says so (0 is a real limit here)", () => {
  const z = numbersSummary({ ...plan, numbers: { limit: 0, used: 0 } });
  assert.equal(z.value, "0 of 0");
  assert.equal(z.full, true);
});

test("no limit enforced: the count only, and why", () => {
  const none = { ...plan, status: "no_plan", numbers: { limit: null, used: 1 }, seats: { limit: null, used: 3, invitations: 0 } };
  assert.deepEqual(numbersSummary(none), { value: "1 in use", detail: "No plan is saved, so no number limit is enforced.", full: false });
  assert.deepEqual(seatsSummary(none), { value: "3 in use", detail: "No plan is saved, so no seat limit is enforced.", full: false });
  const shared = { ...none, status: "shared_plan" };
  assert.equal(numbersSummary(shared).detail, "The plan sets no number limit, so none is enforced.");
});

test("open number requests", () => {
  assert.deepEqual(requestsLine(plan), { value: "2 open", detail: "Waiting for an owner, approved, being placed or needing a check at Telnyx. They are on AI and phone, Numbers, Orders and moves." });
  assert.deepEqual(requestsLine({ ...plan, openNumberRequests: 1 }), { value: "1 open", detail: "Waiting for an owner, approved, being placed or needing a check at Telnyx. It is on AI and phone, Numbers, Orders and moves." });
  assert.deepEqual(requestsLine({ ...plan, openNumberRequests: 0 }), { value: "None open", detail: null });
});

// one name for one action (BRD-4, #688 UX M1): the Phone tab's button opens "Ask to buy a number" and says so
test("the Phone tab's button is named like the dialog it opens: Ask to buy a number", async () => {
  const { readFileSync } = await import("node:fs");
  const card = readFileSync(new URL("../src/business/OverviewCards.jsx", import.meta.url), "utf8");
  assert.match(card, />Ask to buy a number<\/button>/);
  assert.doesNotMatch(card, /Request a number/);
});

// CodeAnt on #688 (OverviewCards.jsx): the Phone numbers card's actions ("Ask to buy a number", "Assign a number") are
// 44 px targets on a phone (UX-19, --zella-tap-min), with the same rule as Orders and moves (po-actions)
test("the Phone numbers card's action buttons are 44 px targets on a phone (UX-19)", () => {
  const cards = readFileSync(new URL("../src/business/OverviewCards.jsx", import.meta.url), "utf8");
  const numbersCard = cards.slice(cards.indexOf("export function NumbersCard"));
  assert.match(numbersCard, /<div className="bd-row-actions po-actions">/);
  const css = readFileSync(new URL("../src/OwnerPages.css", import.meta.url), "utf8");
  assert.match(css, /@media \(max-width: 760px\) \{ \.po-actions > button \{[^}]*min-height: var\(--zella-tap-min\);/);
});

// CodeAnt on #688 (PhoneTab.jsx): "Ask to buy a number" on the Phone tab opens the Orders and moves dialog, whose answer
// is read by requestOutcome, so a retry that returns the order already decided reads as saved (numberOrders.test.mjs)
test("the Phone tab's Ask to buy a number reads the answer with requestOutcome", () => {
  const tab = readFileSync(new URL("../src/business/PhoneTab.jsx", import.meta.url), "utf8");
  assert.match(tab, /import \{ OrderDialog, newKey \} from "\.\.\/admin\/ProviderOrders";/);
  const orders = readFileSync(new URL("../src/admin/ProviderOrders.jsx", import.meta.url), "utf8");
  assert.match(orders, /onDone\(requestOutcome\(await callOwnerFunction\("number_order_request"/);
});

// CodeAnt on #688 (OverviewCards.jsx:141): when the plan is full the database refuses another active number, so the
// card's "Assign a number" is disabled and says why in plain words (aria-describedby); a read that failed or a plan
// with no number limit never blocks it (the database still decides)
test("Assign a number is off when the plan is full, with the reason; never off on a failed read or with no limit", async () => {
  const { assignBlockedReason, ASSIGN_FULL } = await import("../src/business/limits.js");
  assert.equal(ASSIGN_FULL, "This plan's number limit is reached. Change the plan to assign another number.");
  assert.equal(assignBlockedReason({ ...plan, numbers: { limit: 2, used: 2 } }), ASSIGN_FULL);
  assert.equal(assignBlockedReason({ ...plan, numbers: { limit: 2, used: 3 } }), ASSIGN_FULL);
  assert.equal(assignBlockedReason(plan), null);
  for (const l of [undefined, null, { available: false }, { ...plan, status: "no_plan", numbers: { limit: null, used: 4 } }]) assert.equal(assignBlockedReason(l), null);
  const cards = readFileSync(new URL("../src/business/OverviewCards.jsx", import.meta.url), "utf8");
  const numbersCard = cards.slice(cards.indexOf("export function NumbersCard"), cards.indexOf("export function AlertsCard"));
  assert.match(numbersCard, /const blocked = limits === undefined \? null : assignBlockedReason\(limits\);/);
  assert.match(numbersCard, /disabled=\{Boolean\(blocked\)\} aria-describedby=\{blocked \? `bd-assign-why-\$\{businessId\}` : undefined\}>Assign a number<\/button>/);
  assert.match(numbersCard, /\{canAssign && blocked && <p id=\{`bd-assign-why-\$\{businessId\}`\} className="bd-limit-detail">\{blocked\}<\/p>\}/);
});

// CodeAnt design nitpick on #688: an invitation holds its seat while pending or sent, even past its expiry, so the seat
// line never calls them "open" (the open invitations count leaves expired ones out)
test("the seat line counts invitations holding a seat, never as open invitations", () => {
  const s = seatsSummary({ ...plan, seats: { limit: 3, used: 3, invitations: 2 } });
  assert.equal(s.detail, "Every seat is taken, including 2 invitations still holding a seat. Inviting another person is refused until the plan allows more.");
  assert.doesNotMatch(JSON.stringify(s), /open invitation/);
});
