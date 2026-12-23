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
  APPROVERS_MISSING, approvalReasonError, approverRows, reasonNeeded, bigNumbers, decideRefusal, decideText, grantText, planCards, planDetailNav, planBusinessRows,
  readApprovalsPage, waitingCards,
} from "../src/admin/plansHome.js";

// the dates below are days in one zone: the check must not depend on the machine's time zone (UTC+14 or UTC-11)
import { setViewerZone } from "../src/lib/time.js";
const inNewYork = (fn) => () => { setViewerZone("America/New_York"); try { fn(); } finally { setViewerZone(null); } };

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

test("a waiting discount says the percent big, the plan fee only, who asked and that it stays at list price until approved", inNewYork(() => {
  const [c] = waitingCards({ rows: [discount()], can_approve: true });
  assert.equal(c.big, "15% off");
  assert.equal(c.kind, "Setup discount");   // every discount waits for an approver (owner, 20 Dec 2026)
  assert.match(c.line, /plan fee only/);
  assert.match(c.line, /list price until it's approved/);
  assert.match(c.by, /Asked by dana@example\.com on Nov 30, 2026/);
  assert.equal(c.canDecide, true);
  const [o] = waitingCards({ rows: [discount({ detail: { source: "offer", percent_bp: null, amount_off_minor: 10000, currency: "USD" } })] });
  assert.equal(o.big, "$100.00 off");
  assert.equal(o.kind, "Offer claim");
}));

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
  // neither a setup discount nor an offer reaches a Stripe charge yet (docs/admin/OFFERS_BACKEND_MAP.md section 5), so
  // the one message for both says so, and never names an invoice
  assert.equal(decideText({ status: "approved" }, card), "Approved. The 15% discount on Bright Smile Dental's plan fee is recorded but is not currently taken off Stripe charges.");
  const offer = waitingCards({ rows: [discount({ detail: { source: "offer", percent_bp: 2000, currency: "USD" } })] })[0];
  assert.equal(decideText({ status: "approved" }, offer), "Approved. The 20% discount on Bright Smile Dental's plan fee is recorded but is not currently taken off Stripe charges.");
  assert.doesNotMatch(decideText({ status: "approved" }, offer) + decideText({ status: "approved" }, card), /invoice|pending/);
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
  assert.equal(decideRefusal({ status: 409, message: "APPROVAL_EXPIRED" }), "This request passed its deadline, so it can't be approved. It can still be declined. Nothing was changed.");
  assert.equal(decideRefusal({ status: 503, message: "NOT_INSTALLED" }), "Approvals aren't on this server yet. Nothing was changed.");
  // a Custom price: a Stripe Checkout in flight, or below a minimum raised after the request with no written reason
  assert.equal(decideRefusal({ status: 400, message: "CHECKOUT_IN_PROGRESS" }), "A Stripe payment for this business is still in progress, so its plan can't change yet. Try again once it finishes or expires. Nothing was changed.");
  assert.equal(decideRefusal({ status: 409, code: "CUSTOM_REASON_REQUIRED", message: "x" }), "These terms are now below the Custom minimum, so approving them needs a written reason. Write it below, then approve again. Nothing was changed.");
  assert.equal(decideRefusal({ status: 400, message: "STRIPE_PLAN_MANAGED" }), "This business now pays through Stripe, so its plan changes only through Stripe. Nothing was changed.");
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
  assert.deepEqual(cards.map((c) => c.price), ["$239", "$499", "$1,099", "Agreed per business"]);
  assert.equal(cards[3].from, true);
  assert.equal(cards[0].count, "21 businesses");
  assert.equal(cards[0].aria, "Core, $239 a month, 21 businesses");
  assert.equal(cards[3].aria, "Custom, price agreed per business, 3 businesses");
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
    { user_id: "u1", email: "owner@example.com", role: "zella_owner", platform_owner: true, is_active: true, isYou: true },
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
  // unknown is never offered as a grant (admin permissions fail closed)
  assert.equal(rows[3].action, null);
  assert.equal(grantText({ result: "saved", approver: true }, "dana@example.com"), "dana@example.com can now approve.");
  assert.equal(grantText({ result: "saved", approver: false }, "dana@example.com"), "dana@example.com can no longer approve.");
  assert.equal(grantText({ result: "unchanged", approver: true }, "dana@example.com"), "Nothing changed: dana@example.com could already approve.");
});

test("the home reads the approvers' queue and decides with the two decide actions", () => {
  // the Plans and offers page in the UI Kit (admin/plansKit, owner, 20 Dec 2026)
  const page = src("admin/plansKit/PlansOffersPage.jsx"), s = src("admin/plansKit/PlansTabs.jsx");
  // the first page is page 0; later pages are reached with Next
  assert.match(page, /maybe\("approvals_page", \{ page: approvalsPage, size: 25 \}\)/);
  assert.match(page, /const \[approvalsPage, setApprovalsPage\] = useState\(0\)/);
  assert.match(s, /callOwnerFunction\(item\.type === "custom_plan" \? "custom_plan_decide" : "discount_decide"/);
  assert.match(s, /callOwnerFunction\("approver_grant"/);
  assert.doesNotMatch(page + s, /estimate|margin/);
});

// PR 177 review fixes
import { approverCount, nextWaiting, readPlanBusinesses } from "../src/admin/plansHome.js";

test("approvers: the count is unknown while any admin's status is unknown, never zero", () => {
  const known = approverRows({ admins: [{ user_id: "u1", role: "zella_owner", platform_owner: true }, { user_id: "u2", role: "billing", approver: true }, { user_id: "u3", role: "billing", approver: false }] });
  // another active owner approves as an owner, so it counts; you never count for your own request
  assert.equal(approverCount(known), 2);
  const some = approverRows({ admins: [{ user_id: "u2", role: "billing", approver: false }, { user_id: "u3", role: "billing" }] });
  assert.equal(approverCount(some), null);
  assert.equal(approverCount(null), null);
  // a valid list always holds the signed-in owner: an empty one (an answer without admins) is unknown, never zero
  assert.equal(approverCount([]), null);
  assert.equal(approverCount(approverRows({})), null);
  const h = src("admin/plansKit/PlansTabs.jsx");
  assert.match(h, /approverCount\(/);
});

test("plans overview: a malformed price list answer is an error in its own place; the queue and the rest still show", () => {
  const page = src("admin/plansKit/PlansOffersPage.jsx"), h = src("admin/plansKit/PlansTabs.jsx");
  // every read is settled on its own; the catalog is checked inside its own try, so a malformed one is an error in its
  // own place and the approvals, offers and the rest still show
  assert.match(page, /Promise\.allSettled/);
  assert.match(page, /try \{\s*const v = settled\(c\);\s*setCatalog\(c\.status === "rejected" \? \{ state: "error"[^\n]*readPriceList\(v\)[^\n]*\{ state: "empty", value: null \}\);\s*\} catch \{ setCatalog\(\{ state: "error", value: null \}\); \}/);
  // only no answer at all is "not on this server"; an admins list with nobody in it is shown as not loaded
  assert.match(h, /catalogState === "empty" \? "The price list isn't on this server yet"/);
  assert.match(h, /!rows\.length \? <StateView state="error" title="The list of admins didn't load"/);
});

test("a yearly fee says a year", () => {
  const rows = planBusinessRows([{ business_id: "b1", business_name: "Nova Yearly", pricing: { amount_minor: 499000, currency: "USD", billing_interval: "yearly" } },
    { business_id: "b2", business_name: "Nova Monthly", pricing: { amount_minor: 49900, currency: "USD", billing_interval: "monthly" } }]);
  assert.equal(rows[0].fee, "$4,990.00 a year");
  assert.equal(rows[1].fee, "$499.00 a month");
});

test("the plan's businesses: an answer without a rows list is an error; pages go past 25", () => {
  assert.throws(() => readPlanBusinesses({ total: 3 }), /didn't load/);
  assert.throws(() => readPlanBusinesses(null), /didn't load/);
  assert.deepEqual(readPlanBusinesses({ rows: [], total: 0, page: 0, size: 25 }), { rows: [], total: 0, page: 0, size: 25 });
  // the Businesses tab pages through plans_page with its filter; an answer without rows is an error (readPlansPage)
  const h = src("admin/plansKit/PlansTabs.jsx");
  assert.match(h, /maybe\("plans_page", \{ view: "business", search: query, page, size: PAGE, \.\.\.planChipFilter\(chip\) \}\)/);
  assert.match(h, /readPlansPage\(a\)/);
});

test("waiting for you: the next card is found by request id, skipped and decided ones are passed", () => {
  const items = [{ id: "a" }, { id: "b" }, { id: "c" }];
  assert.deepEqual(nextWaiting(items, []), { item: items[0], index: 0 });
  assert.deepEqual(nextWaiting(items, ["a"]), { item: items[1], index: 1 });
  assert.deepEqual(nextWaiting(items, ["a", "b", "c"]), { item: null, index: -1 });
  const page = src("admin/plansKit/PlansOffersPage.jsx"), h = src("admin/plansKit/PlansTabs.jsx");
  // the queue is read on its own, so a refused pricing read doesn't hide it; and it pages
  assert.match(page, /Promise\.allSettled/);
  assert.match(page, /maybe\("approvals_page", \{ page: approvalsPage, size: 25 \}\)/);
  // a decision refreshes the queue
  assert.match(h, /onDecided\(\);\s*\} catch/);
  assert.match(h, /onPage\(page \+ 1\)/);
  // the reason is cleared when the confirmation's target changes, and row actions wait while one runs
  assert.match(h, /setAsk\(\{ row: r, grant: r\.action === "grant" \}\); setNote\(""\)/);
  assert.match(h, /disabled=\{busy\} onClick=\{\(\) => \{ setAsk/);
});

test("approvers: another owner counts as an approver for your request; you and inactive owners don't", () => {
  const rows = approverRows({ admins: [
    { user_id: "u1", role: "zella_owner", platform_owner: true, isYou: true },
    { user_id: "u2", role: "zella_owner", platform_owner: true },
    { user_id: "u3", role: "zella_owner", platform_owner: false, is_active: false },
    { user_id: "u4", role: "billing", approver: false },
  ] });
  assert.equal(approverCount(rows), 1);
  const alone = approverRows({ admins: [{ user_id: "u1", role: "zella_owner", platform_owner: true, isYou: true }, { user_id: "u4", role: "billing", approver: false }] });
  assert.equal(approverCount(alone), 0);
  // the owner's own request waits for that other owner, so it never says nobody can approve it
  const mine = waitingCards({ rows: [discount({ mine: true, can_decide: false })] }, { isOwner: true, approvers: approverCount(rows) })[0];
  assert.notEqual(mine.note, APPROVERS_MISSING);
  const none = waitingCards({ rows: [discount({ mine: true, can_decide: false })] }, { isOwner: true, approvers: approverCount(alone) })[0];
  assert.equal(none.note, APPROVERS_MISSING);
});

import { staleApprovers } from "../src/admin/plansHome.js";

test("approvers: when the list doesn't refresh after a change, status is shown as not known and nothing is offered", () => {
  const list = { admins: [
    { user_id: "u1", email: "owner@example.com", role: "zella_owner", platform_owner: true, isYou: true },
    { user_id: "u2", email: "dana@example.com", role: "billing", approver: true },
    { user_id: "u3", email: "sam@example.com", role: "billing", approver: false },
  ] };
  const rows = approverRows(staleApprovers(list));
  assert.equal(rows[0].state, "Approves as an owner");
  assert.deepEqual(rows.slice(1).map((r) => [r.state, r.action]), [["Not known: the list didn't refresh", null], ["Not known: the list didn't refresh", null]]);
  assert.equal(approverCount(rows), null);
  assert.equal(staleApprovers(null), null);
  const h = src("admin/plansKit/PlansTabs.jsx");
  // a refresh that fails after a grant or revoke marks the list stale, never keeps the old status
  assert.match(h, /refresh\(\(\) => callOwnerFunction\("admins_list"\), setList\)/);
  assert.match(h, /list\?\.stale && !list\?\.checking/);
});

import { approversRefresher } from "../src/admin/plansHome.js";

test("approvers: while the refresh after a change is on its way, status is checking and nothing is offered; only a reply restores it", async () => {
  const before = { admins: [
    { user_id: "u1", email: "owner@example.com", role: "zella_owner", platform_owner: true, isYou: true },
    { user_id: "u3", email: "sam@example.com", role: "billing", approver: false },
  ] };
  const after = { admins: [before.admins[0], { ...before.admins[1], approver: true }] };
  let list = before;
  const set = (v) => { list = typeof v === "function" ? v(list) : v; };
  const refresh = approversRefresher();
  let answer;
  const slow = refresh(() => new Promise((r) => { answer = r; }), set);
  // the refresh has started, not finished: the old status, action and count are not shown
  let rows = approverRows(list);
  assert.deepEqual([rows[1].state, rows[1].action], ["Checking…", null]);
  assert.equal(approverCount(rows), null);
  answer(after);
  assert.equal(await slow, true);
  rows = approverRows(list);
  assert.deepEqual([rows[1].state, rows[1].action], ["Approver", "revoke"]);
  assert.equal(approverCount(rows), 1);
  // a failed refresh leaves it stale, never the old status
  assert.equal(await refresh(async () => { throw new Error("down"); }, set), false);
  assert.equal(approverRows(list)[1].state, "Not known: the list didn't refresh");
  // an earlier refresh answering after a newer one started changes nothing
  let old;
  const first = refresh(() => new Promise((r) => { old = r; }), set);
  const second = refresh(async () => after, set);
  await second;
  old(before);
  assert.equal(await first, false);
  assert.equal(approverRows(list)[1].state, "Approver");
  const h = src("admin/plansKit/PlansTabs.jsx");
  assert.match(h, /useState\(approversRefresher\)/);
  assert.match(h, /grantText\(a, ask\.row\.email\)[^]*await load\(\)/);
});

test("the approver's written reason (owner, 4 Dec 2026, option A): asked for only when the server says so, 5 to 500 characters", () => {
  assert.equal(reasonNeeded({ status: 409, code: "CUSTOM_REASON_REQUIRED", message: "words" }), true);
  assert.equal(reasonNeeded({ status: 409, message: "CUSTOM_REASON_REQUIRED" }), true);
  for (const e of [{ status: 409, code: "NOT_PENDING" }, { status: 403, message: "APPROVER_ONLY" }, new TypeError("Failed to fetch"), null]) assert.equal(reasonNeeded(e), false);
  assert.equal(approvalReasonError(""), "Write a reason of at least 5 characters.");
  assert.equal(approvalReasonError("   abcd   "), "Write a reason of at least 5 characters.");
  assert.equal(approvalReasonError("  Agreed with the owner  "), "");
  assert.equal(approvalReasonError("x".repeat(500)), "");
  assert.equal(approvalReasonError("x".repeat(501)), "Keep the reason to 500 characters.");
});

test("approvers (D-80): the partner is an owner by the server's flag, whatever their role; a role alone isn't", () => {
  const rows = approverRows({ admins: [
    { user_id: "p1", email: "partner@example.com", role: "security_admin", platform_owner: true },
    { user_id: "o1", email: "old@example.com", role: "zella_owner" },
  ] });
  assert.equal(rows[0].owner, true);
  assert.equal(rows[0].state, "Approves as an owner");
  assert.equal(rows[0].action, null);
  assert.equal(rows[1].owner, false);   // no flag from the server: not shown as an owner (fails closed)
});

// CodeRabbit on #227 (review 6201866631): the approver's reason belongs to one Custom request. When the refusal is for
// another request than the one the field was opened for (the queue moved on), the field opens empty; for the same
// request the reason typed stays
import { reasonPromptFor } from "../src/admin/plansHome.js";
test("the approval reason field never carries one request's reason to another", () => {
  const typed = { reasonFor: "B", reason: "Fake: agreed for B", reasonError: "" };
  assert.deepEqual(reasonPromptFor(typed, "C"), { reasonFor: "C", reason: "", reasonError: "" });
  assert.deepEqual(reasonPromptFor(typed, "B"), typed);
  assert.deepEqual(reasonPromptFor({ reasonFor: null, reason: "", reasonError: "" }, "B"), { reasonFor: "B", reason: "", reasonError: "" });
  const s = src("admin/plansKit/PlansTabs.jsx");
  assert.match(s, /reasonPromptFor\(\{ reasonFor, reason, reasonError: reasonErr \}, item\.id\)/);
});

// CodeAnt on #227: the reason is counted in characters as the database counts them (length()), not UTF-16 units
test("the approver's reason is counted in characters, as the database counts it", () => {
  assert.equal(approvalReasonError("\u{1F600}\u{1F600}\u{1F600}"), "Write a reason of at least 5 characters.");
  assert.equal(approvalReasonError("\u{1F600}".repeat(5)), "");
  assert.equal(approvalReasonError("\u{1F600}".repeat(501)), "Keep the reason to 500 characters.");
  assert.equal(approvalReasonError("\u{1F600}".repeat(500)), "");
});

