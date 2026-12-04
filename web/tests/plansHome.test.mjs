// The Plans home (admin redesign, owner-approved mock-up, 2 Dec 2026): "Waiting for you" from the approvers' queue
// (approvals_page, owner decision R1), the four big numbers, the plan cards with their identity tints and the plan
// detail's rail. Every amount is the server's integer minor units through lib/money.js. Pure rules in
// src/admin/plansHome.js.
//   cd web && node --test tests/plansHome.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { priceCatalog } from "./fixtures/priceCatalog.mjs";
import {
  APPROVERS_MISSING, approverRows, bigNumbers, decideRefusal, decideText, grantText, planCards, planDetailNav, planBusinessRows,
  readApprovalsPage, waitingCards,
} from "../src/admin/plansHome.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");
const discount = (o = {}) => ({ kind: "discount", id: "a1", business_id: "b1", business_name: "Bright Smile Dental", requested_at: "2026-11-30T15:00:00Z",
  expires_at: "2026-12-14T15:00:00Z", requested_by: { id: "u2", email: "dana@example.com" }, mine: false, can_decide: true,
  detail: { source: "setup", percent_bp: 1500, amount_off_minor: null, currency: "USD" }, ...o });
const custom = (o = {}) => ({ kind: "custom_plan", id: "c1", business_id: "b2", business_name: "Harbor Law Group", requested_at: "2026-12-01T15:00:00Z",
  expires_at: null, requested_by: { id: "u3", email: "sam@example.com" }, mine: false, can_decide: true,
  detail: { tier: "custom", price_cents: 320000, setup_fee_cents: 199900, currency: "USD", billing_interval: "monthly", estimate: { margin_bp: 4000 } }, ...o });

test("the approvers' queue is read strictly: not on this server is null, a broken answer is an error, never 'nothing waiting'", () => {
  assert.equal(readApprovalsPage({ available: false }), null);
  assert.throws(() => readApprovalsPage({ total: 1 }), /didn't load/);
  assert.throws(() => readApprovalsPage(null), /didn't load/);
  const r = readApprovalsPage({ page: 0, size: 25, total: 2, can_approve: true, rows: [discount(), custom()] });
  assert.equal(r.rows.length, 2);
});

test("a waiting discount says the percent big, the plan fee only, who asked and that it stays at list price until approved", () => {
  const [c] = waitingCards({ rows: [discount()], can_approve: true });
  assert.equal(c.big, "15% off");
  assert.equal(c.kind, "Setup discount above 10%");
  assert.match(c.line, /plan fee only/);
  assert.match(c.line, /list price until it's approved/);
  assert.match(c.by, /Asked by dana@example\.com on Nov 30, 2026/);
  assert.equal(c.canDecide, true);
  const [o] = waitingCards({ rows: [discount({ detail: { source: "offer", percent_bp: null, amount_off_minor: 10000, currency: "USD" } })] });
  assert.equal(o.big, "$100.00 off");
  assert.equal(o.kind, "Offer claim above 10%");
});

test("a waiting Custom price shows the price from cents and never the owner's estimate (O3 stays off this card)", () => {
  const [c] = waitingCards({ rows: [custom()], can_approve: true });
  assert.equal(c.big, "$3,200.00 a month");
  assert.equal(c.kind, "Custom price");
  assert.match(c.line, /setup fee \$1,999\.00/i);
  assert.doesNotMatch(JSON.stringify(c), /margin|estimate|cost/i);
});

test("Approve and Decline show only where the server allows: never on my own request, the owner included", () => {
  const mine = waitingCards({ rows: [discount({ mine: true, can_decide: false })], can_approve: true })[0];
  assert.equal(mine.canDecide, false);
  assert.equal(mine.note, "You asked for this, so another approver decides it.");
  const noRight = waitingCards({ rows: [discount({ can_decide: false })], can_approve: false })[0];
  assert.equal(noRight.canDecide, false);
  assert.equal(noRight.note, "Only an approver can decide this.");
  // the owner's own request, with nobody else able to approve it
  const alone = waitingCards({ rows: [discount({ mine: true, can_decide: false })], can_approve: true }, { isOwner: true, approvers: 0 })[0];
  assert.equal(alone.note, APPROVERS_MISSING);
  assert.equal(APPROVERS_MISSING, "Waiting for an approver. Add one in Approvers.");
});

test("a decision is described only from the server's answer, in the past tense (UX-2)", () => {
  const card = waitingCards({ rows: [discount()] })[0];
  assert.equal(decideText({ status: "approved" }, card), "Approved. 15% comes off Bright Smile Dental's plan fee. Payments are off, so nothing is charged yet.");
  assert.equal(decideText({ status: "declined" }, card), "Declined. Bright Smile Dental's plan fee stays at list price.");
  const cc = waitingCards({ rows: [custom()] })[0];
  assert.equal(decideText({ status: "approved", version: 2 }, cc), "Approved. Harbor Law Group's Custom price is saved as plan version 2.");
  assert.equal(decideText({ status: "declined" }, cc), "Declined. Harbor Law Group has no new Custom price.");
  assert.equal(decideText({}, card), "");
});

test("refusals in words: a second person, not an approver, already decided, a lost answer", () => {
  assert.equal(decideRefusal({ status: 403, message: "SECOND_PERSON_REQUIRED" }), "Someone else has to decide this: nobody approves their own request. Nothing was changed.");
  assert.equal(decideRefusal({ status: 403, message: "APPROVER_ONLY" }), "Only an approver can decide this. Nothing was changed.");
  assert.equal(decideRefusal({ status: 403, message: "Not allowed" }), "Your role can't decide this. Nothing was changed.");
  assert.equal(decideRefusal({ status: 409, message: "NOT_PENDING" }), "This was already decided or has expired. Nothing was changed.");
  assert.equal(decideRefusal({ status: 503, message: "NOT_INSTALLED" }), "Approvals aren't on this server yet. Nothing was changed.");
  assert.match(decideRefusal(new TypeError("Failed to fetch")), /may or may not have been saved/);
});

test("four big numbers from the server's totals; a missing total says so, never 0", () => {
  const n = bigNumbers({ totals: { businesses: 48, with_plan: 44, no_plan: 4, differs: 3 } }, { total: 2 },
    { available: true, monthly_value_at_list: { amount_minor: 478000, currency: "USD" }, label: "Discounts at list price, a month. Not charged: payments are off." });
  assert.deepEqual(n.map((x) => x.label), ["Businesses on a plan", "Discounts a month", "Waiting for you", "Differ from the price list"]);
  assert.deepEqual(n.map((x) => x.value), ["44", "$4,780", "2", "3"]);
  assert.equal(n[0].note, "4 have no plan yet");
  assert.equal(n[1].note, "Discounts at list price, a month. Not charged: payments are off.");
  assert.equal(n[2].need, true);
  const empty = bigNumbers(null, null, null);
  assert.deepEqual(empty.map((x) => x.value), ["Not shown", "Not shown", "Not shown", "Not shown"]);
});

test("plan cards: Core, Nova, Apex and Custom in order with their tints, price from cents and business counts", () => {
  const cards = planCards(priceCatalog, { by_tier: { core: 21, nova: 14, apex: 6, custom: 3 } }, { approvals: { rows: [discount(), custom()] } });
  assert.deepEqual(cards.map((c) => c.tier), ["core", "nova", "apex", "custom"]);
  assert.deepEqual(cards.map((c) => c.price), ["$239", "$499", "$1,099", "$2,499"]);
  assert.equal(cards[3].from, true);
  assert.equal(cards[0].count, "21 businesses");
  assert.equal(cards[0].aria, "Core, $239 a month, 21 businesses");
  assert.equal(cards[3].aria, "Custom, from $2,499 a month, 3 businesses");
  assert.deepEqual(cards[3].flags, [{ text: "1 price waiting", need: true }]);
  const none = planCards(priceCatalog, null);
  assert.equal(none[0].count, "Count not shown");
});

test("the plan detail rail: Overview, What's included, Limits with the not built count, Businesses", () => {
  const nav = planDetailNav(priceCatalog, "core");
  assert.deepEqual(nav.map((n) => n.key), ["overview", "included", "limits", "businesses"]);
  assert.match(nav[2].hint, /^\d+ not built yet$/);
});

test("businesses on a plan: fee after the discount in force, waiting shows list price, differs says so", () => {
  const rows = planBusinessRows([
    { business_id: "b1", business_name: "Blue Fern Salon", pricing: { list_price: { amount_minor: 49900, currency: "USD" }, setup_discount: { percent_bp: 1000 }, pending_setup_discount: null, amount_minor: 44910, currency: "USD", differs_from_price_list: false, offer: null } },
    { business_id: "b2", business_name: "Bright Smile Dental", pricing: { list_price: { amount_minor: 49900, currency: "USD" }, setup_discount: null, pending_setup_discount: { percent_bp: 1500 }, amount_minor: 49900, currency: "USD", differs_from_price_list: false, offer: null } },
    { business_id: "b3", business_name: "Ace Pipe and Drain", pricing: { list_price: { amount_minor: 49900, currency: "USD" }, setup_discount: null, pending_setup_discount: null, amount_minor: 44900, currency: "USD", differs_from_price_list: true, offer: null } },
    { business_id: "b4", business_name: "No Pricing Yet" },
  ]);
  assert.equal(rows[0].fee, "$449.10 a month");
  assert.equal(rows[0].discount, "Discount: 10%");
  assert.equal(rows[1].fee, "$499.00 a month");
  assert.equal(rows[1].tag, "Waiting for approval");
  assert.match(rows[1].discount, /15% waiting/);
  assert.equal(rows[2].tag, "Differs from the price list");
  assert.equal(rows[3].fee, "Price not shown");
  assert.equal(rows[0].initials, "BF");
});

test("Approvers: owners approve as owners, granted admins are listed, others can be granted", () => {
  const rows = approverRows({ admins: [
    { user_id: "u1", email: "owner@example.com", role: "zella_owner", is_active: true, isYou: true },
    { user_id: "u2", email: "dana@example.com", role: "super_admin", is_active: true, approver: true },
    { user_id: "u3", email: "sam@example.com", role: "support", is_active: true, approver: false },
    { user_id: "u4", email: "old@example.com", role: "support", is_active: false },
    { user_id: "u5", email: "nolist@example.com", role: "billing", is_active: true },
  ] });
  assert.deepEqual(rows.map((r) => r.email), ["owner@example.com", "dana@example.com", "sam@example.com", "nolist@example.com"]);
  assert.equal(rows[0].state, "Approves as an owner");
  assert.equal(rows[0].action, null);
  assert.equal(rows[1].state, "Approver");
  assert.equal(rows[1].action, "revoke");
  assert.equal(rows[2].state, "Not an approver");
  assert.equal(rows[2].action, "grant");
  assert.equal(rows[3].state, "Not shown by this server");
  assert.equal(rows[3].action, "grant");
  assert.equal(grantText({ result: "saved", approver: true }, "dana@example.com"), "dana@example.com can now approve.");
  assert.equal(grantText({ result: "saved", approver: false }, "dana@example.com"), "dana@example.com can no longer approve.");
  assert.equal(grantText({ result: "unchanged", approver: true }, "dana@example.com"), "Nothing changed: dana@example.com could already approve.");
});

test("the home reads the approvers' queue and decides with the two decide actions", () => {
  const s = src("admin/PlansHome.jsx");
  assert.match(s, /maybe\("approvals_page", \{ page: 0, size: 25 \}\)/);
  assert.match(s, /callOwnerFunction\(item\.type === "custom_plan" \? "custom_plan_decide" : "discount_decide"/);
  assert.match(s, /callOwnerFunction\("approver_grant"/);
  assert.doesNotMatch(s, /estimate|margin/);
});
