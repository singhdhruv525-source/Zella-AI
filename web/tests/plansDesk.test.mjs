// The Plans and Offers desks (admin redesign, page 5): the pure rules in src/admin/plans.js. Money is shown exactly
// from integer minor units and a currency (BIL-7); status always has a word (UX-14); a failed load is never "none"
// (UX-1); a refused save says nothing changed (UX-2, NN-11).
//   cd web && node --test tests/plansDesk.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import {
  PLAN_CHIPS, OFFER_CHIPS, chipMove, deskState, moneyText, offerCounts, offerRows, offerStatus, planChips, planCountText, planRows,
  planStatus, readPlansPage, saveRefusal, offerCountText,
} from "../src/admin/plans.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");

test("money from integer minor units, exactly, with its currency", () => {
  assert.equal(moneyText(1999, "USD"), "$19.99");
  assert.equal(moneyText(39900, "usd"), "$399.00");
  assert.equal(moneyText(0, "USD"), "$0.00");
  assert.equal(moneyText(5, "USD"), "$0.05");
  assert.equal(moneyText(-250, "USD"), "-$2.50");
  // past what a float holds to the cent, the digits still come out exact
  assert.equal(moneyText(900719925474099, "USD"), "$9,007,199,254,740.99");
  // currencies without minor digits
  assert.equal(moneyText(500, "JPY"), "¥500");
});

test("money that isn't a whole number of minor units is never guessed", () => {
  assert.equal(moneyText(19.99, "USD"), "Not set");
  assert.equal(moneyText(null, "USD"), "Not set");
  assert.equal(moneyText("1999", "USD"), "Not set");
  assert.equal(moneyText(1999, ""), "Not set");
  assert.equal(moneyText(1999, "NOT A CODE"), "Not set");
});

test("a plan's status in words: grey for not yet, red only for a failed payment", () => {
  assert.deepEqual(planStatus({ plan: null }), { word: "No plan saved", tone: "neutral" });
  assert.deepEqual(planStatus({ plan: {}, subscription: null }), { word: "No subscription yet", tone: "neutral" });
  assert.deepEqual(planStatus({ plan: {}, subscription: { status: "active" } }), { word: "Active", tone: "success" });
  assert.deepEqual(planStatus({ plan: {}, subscription: { status: "past_due" } }), { word: "Payment failed", tone: "danger" });
  assert.deepEqual(planStatus({ plan: {}, subscription: { status: "cancelled" } }), { word: "Canceled", tone: "neutral" });
  assert.equal(planStatus({ plan: {}, subscription: { status: "brand_new" } }).word, "Brand new");
  for (const s of ["trial", "renewal_due", "grace_period", "expired"]) assert.notEqual(planStatus({ plan: {}, subscription: { status: s } }).tone, "danger", s);
});

const legacy = {
  total: 3, withPlan: 2, offset: 0, limit: 25, businesses: [
    { businessId: "b1", businessName: "Harbor Law Group", plan: { version: 3, versions: 3, tier: "pro", billingInterval: "yearly", priceCents: 39900, setupFeeCents: 0, currency: "USD" }, subscription: { status: "active" } },
    { businessId: "b2", businessName: "Bright Smile Dental", plan: { version: 1, versions: 1, tier: "base", billingInterval: "monthly", priceCents: 4900, setupFeeCents: 2500, currency: "USD" }, subscription: null },
    { businessId: "b3", businessName: "North Plumbing", plan: null, subscription: null },
  ],
};

test("rows from today's business_plans_list: name, plan, price from minor units, version, businesses, status", () => {
  const rows = planRows(legacy);
  assert.equal(rows.length, 3);
  assert.deepEqual(rows[0], {
    id: "b1", businessId: "b1", name: "Harbor Law Group", plan: "Pro", version: "Version 3", price: "$399.00 a year", businesses: "1 business",
    status: { word: "Active", tone: "success" }, state: "", row: legacy.businesses[0],
  });
  assert.equal(planRows({ ...legacy, businesses: [{ ...legacy.businesses[2], businessState: "suspended" }] })[0].state, "Business suspended");
  assert.equal(rows[1].price, "$49.00 a month, plus $25.00 setup");
  assert.equal(rows[2].plan, "No plan saved");
  assert.equal(rows[2].price, "");
  assert.equal(rows[2].version, "");
});

test("rows from the coming plans_page action read the same way", () => {
  const rows = planRows({ rows: [{ id: "p1", name: "Pro", version: 4, price_minor: 9900, currency: "USD", interval: "monthly", businesses: 12, status: "active" }], total: 1 });
  assert.equal(rows[0].name, "Pro");
  assert.equal(rows[0].price, "$99.00 a month");
  assert.equal(rows[0].version, "Version 4");
  assert.equal(rows[0].businesses, "12 businesses");
  assert.deepEqual(rows[0].status, { word: "Active", tone: "success" });
});

test("an answer without a list is an error, never 'no plans'", () => {
  assert.throws(() => readPlansPage(null));
  assert.throws(() => readPlansPage({ businesses: "x", total: 1 }));
  assert.throws(() => readPlansPage({ rows: [] }));
  assert.equal(readPlansPage(legacy).mode, "legacy");
  assert.equal(readPlansPage({ rows: [], total: 0, counts: {} }).mode, "page");
});

test("chips only when the server counted them; the head count in words", () => {
  assert.deepEqual(planChips(null), []);
  const chips = planChips({ all: 9, active: 4, trial: 1, attention: 2, no_plan: 2 });
  assert.deepEqual(chips.map((c) => [c.key, c.count]), PLAN_CHIPS.map(([k]) => [k, { all: 9, active: 4, trial: 1, attention: 2, no_plan: 2 }[k]]));
  assert.equal(planCountText(legacy), "3 businesses, 2 with a plan");
  assert.equal(planCountText({ total: 1, withPlan: null }), "1 business");
  assert.equal(planCountText(null), "");
});

const offers = [
  { id: "o1", name: "Spring offer", status: "active", summary: "10% off for 3 months", claims: 4, max_redemptions: 100, confirmed: 1 },
  { id: "o2", name: "Dental intro", status: "pending_approval", summary: "$20.00 off once", claims: 0, max_redemptions: null, confirmed: 0 },
  { id: "o3", name: "Old deal", status: "expired", summary: "5% off", claims: 2, confirmed: 2 },
  { id: "o4", name: "Idea", status: "draft", summary: "", claims: 0, confirmed: 0 },
];

test("offer status in words: grey for not yet, never red", () => {
  assert.deepEqual(offerStatus("active"), { word: "Active", tone: "success" });
  assert.deepEqual(offerStatus("pending_approval"), { word: "Waiting for approval", tone: "warning" });
  assert.deepEqual(offerStatus("scheduled"), { word: "Scheduled", tone: "neutral" });
  assert.deepEqual(offerStatus("expired"), { word: "Ended", tone: "neutral" });
  for (const s of ["draft", "pending_approval", "scheduled", "active", "paused", "expired", "archived"]) assert.notEqual(offerStatus(s).tone, "danger");
});

test("offer chips count the whole list; a chip filters it; rows carry claims in words", () => {
  const counts = offerCounts(offers);
  assert.equal(counts.open, 3);
  assert.equal(counts.all, 4);
  assert.equal(counts.pending_approval, 1);
  assert.deepEqual(offerRows(offers, "open").map((r) => r.id), ["o1", "o2", "o4"]);
  assert.deepEqual(offerRows(offers, "expired").map((r) => r.id), ["o3"]);
  const r = offerRows(offers, "all")[0];
  assert.equal(r.claims, "4 of 100 claimed, 1 paid");
  assert.equal(offerRows(offers, "all")[1].claims, "No claims yet");
  assert.equal(offerRows(offers, "all")[3].summary, "No terms yet");
  assert.equal(OFFER_CHIPS[0][0], "open");
  assert.equal(offerCountText(offers), "4 offers, 1 waiting for approval");
  assert.equal(offerCountText([]), "No offers yet");
});

test("arrow keys move through chips and wrap", () => {
  assert.equal(chipMove(0, 5, "ArrowRight"), 1);
  assert.equal(chipMove(4, 5, "ArrowRight"), 0);
  assert.equal(chipMove(0, 5, "ArrowLeft"), 4);
  assert.equal(chipMove(2, 5, "Home"), 0);
  assert.equal(chipMove(2, 5, "End"), 4);
  assert.equal(chipMove(2, 5, "Enter"), null);
});

test("what the list shows: loading, error, empty, ready and stale are different", () => {
  assert.equal(deskState({ rows: null, error: "", loading: true }), "loading");
  assert.equal(deskState({ rows: null, error: "x", loading: false }), "error");
  assert.equal(deskState({ rows: [], error: "", loading: false }), "empty");
  assert.equal(deskState({ rows: [1], error: "", loading: false }), "ready");
  assert.equal(deskState({ rows: [1], error: "x", loading: false }), "stale");
});

test("a refused save says nothing changed; a lost answer claims neither", () => {
  assert.equal(saveRefusal({ status: 403, message: "Forbidden" }), "Your role can't save this. Nothing was changed.");
  assert.equal(saveRefusal({ code: "42501", message: "permission denied" }), "Your role can't save this. Nothing was changed.");
  assert.equal(saveRefusal({ message: "NOT_ALLOWED" }), "Your role can't save this. Nothing was changed.");
  assert.equal(saveRefusal({ status: 400, message: "Plan name is required" }), "Plan name is required. Nothing was changed.");
  assert.match(saveRefusal(new TypeError("Failed to fetch")), /may or may not have been saved/);
  assert.match(saveRefusal({ status: 502 }), /may or may not have been saved/);
});

test("the desks: plans_page and offers_page first, today's reads as the fallback, guarded editors", () => {
  const p = src("PlansPage.jsx");
  assert.match(p, /callOwnerFunction\("plans_page"/);
  assert.match(p, /isUnknownAction\(/);
  assert.match(p, /callOwnerFunction\("business_plans_list"/);
  assert.match(p, /callOwnerFunction\("plan_save", editing\)/);
  assert.match(p, /addLeaveGuard\(/);
  assert.match(p, /canEditCatalog && \(/);
  const o = src("OffersPage.jsx");
  assert.match(o, /callOwnerFunction\("offers_page"/);
  assert.match(o, /rpc\("zella_offers_list"\)/);
  assert.match(o, /addLeaveGuard\(/);
  // applying an offer to a business asks a second time (SEC-18)
  assert.match(o, /confirmApply/);
  // no floating point money on either page
  assert.doesNotMatch(o, /cents \/ 100/);
  assert.doesNotMatch(src("businessPlans.js"), /cents \/ 100/);
});

// owner controls audit (supervisor, 1 Dec 2026): E8, BIL-8, BIL-5, BIL-1
import { NOT_BUILT, planFactRows, usageAlerts } from "../src/admin/plans.js";

test("E8: a plan's locations stay hidden until Locations is built", () => {
  const rows = planFactRows({ version: 1, versions: 1, tier: "pro", billingInterval: "monthly", priceCents: 4900, currency: "USD", locations: 3 });
  assert.equal(rows.some(([k]) => /location/i.test(k)), false);
  assert.deepEqual(planFactRows(null), []);
});

test("BIL-8: each limit a plan doesn't have yet shows as not built, never unlimited or 0", () => {
  const rows = Object.fromEntries(planFactRows({ version: 1, versions: 1, tier: "base", billingInterval: "monthly", priceCents: 4900, currency: "USD" }));
  for (const k of ["Callbacks per period", "Lead call sequences per period", "AI messaging conversations", "AI drafts", "Premium features"]) assert.equal(rows[k], NOT_BUILT, k);
  assert.equal(NOT_BUILT, "Not built yet");
});

test("BIL-5: usage at 80% and 100% from this period's balances, in words and whole percents", () => {
  const alerts = usageAlerts([
    { resource: "minutes", kind: "plan", granted: 500, used: 400 },
    { resource: "minutes", kind: "pack", granted: 100, used: 90 },
    { resource: "texts", kind: "plan", granted: 200, used: 200 },
    { resource: "emails", kind: "plan", granted: 1000, used: 10 },
    { resource: "emails", kind: "plan", granted: "x", used: 1 },
  ]);
  assert.deepEqual(alerts, [
    { resource: "Minutes", percent: 81, word: "At 80%", tone: "warning", used: "490 used of 600" },
    { resource: "Texts", percent: 100, word: "At 100%", tone: "warning", used: "200 used of 200" },
    { resource: "Emails", percent: 1, word: "Under 80%", tone: "neutral", used: "10 used of 1,000" },
  ]);
  assert.deepEqual(usageAlerts(undefined), []);
  assert.deepEqual(usageAlerts([{ resource: "minutes", granted: 0, used: 0 }]), [{ resource: "Minutes", percent: null, word: "None granted", tone: "neutral", used: "0 used of 0" }]);
});

test("BIL-1: offer actions show only to a Zella Voice owner (the server refuses others too)", () => {
  const o = src("OffersPage.jsx");
  assert.match(o, /isOwner && \(/);
  assert.match(o, /const mayChange = isOwner/);
});

// UX and content review (supervisor, 1 Dec 2026): one page "Plans and offers", M1 to M10
import { blankOffer, offerReady } from "../src/admin/plans.js";
import { ADMIN_SECTIONS } from "../src/navigation/adminSections.js";

test("one page, Plans and offers, with a Plans area and an Offers area", () => {
  assert.ok(ADMIN_SECTIONS.some((s) => s.key === "Plans and offers" && s.pages.join() === "Plans & subscriptions,Offers & promotions"));
  const d = src("OwnerDashboard.jsx");
  assert.match(d, /path: "\/plans", title: "Plans"/);
  assert.match(d, /path: "\/offers", title: "Offers"/);
  for (const f of ["PlansPage.jsx", "OffersPage.jsx"]) assert.match(src(f), /<h1 className="sp-bpage-title">Plans and offers<\/h1>/, f);
  // one payments line, the same words in both areas
  assert.match(src("admin/plans.js"), /Payments are off\. Nothing is charged, and every amount here is what a business would pay\./);
});

test("M1 (BIZ-7): a new offer starts with every amount and limit empty, and can't be saved until each is typed", () => {
  const f = blankOffer();
  assert.equal(f.percent, "");
  assert.equal(f.amount, "");
  assert.equal(f.max_redemptions, "");
  assert.equal(f.max_per_business, "");
  assert.equal(offerReady(f), false);
  assert.equal(offerReady({ ...f, name: "Spring", percent: "10" }), false);
  assert.equal(offerReady({ ...f, name: "Spring", percent: "10", max_per_business: "1" }), true);
  assert.equal(offerReady({ ...f, name: "Spring", discount_kind: "fixed", amount: "", max_per_business: "1" }), false);
  assert.doesNotMatch(src("OffersPage.jsx"), /percent: "10"|max_redemptions: "100"|max_per_business: "1"/);
});

test("M2 (SEC-18): a reversal is recorded in a dialog with a reason and a second step, never a browser prompt, never 'refunded'", () => {
  const o = src("OffersPage.jsx");
  assert.doesNotMatch(o, /window\.prompt/);
  assert.doesNotMatch(o, /Mark reversed/);
  assert.match(o, /Record a reversal from Stripe/);
  assert.match(o, /This records a refund or dispute that already happened at Stripe\. It doesn't refund anyone\./);
  assert.match(o, /Cancel this claim\?/);
});

test("M3: Approve is hidden from the person who submitted the offer", () => {
  const o = src("OffersPage.jsx");
  assert.match(o, /const canApprove = mayChange && s === "pending_approval" && !ownSubmission;/);
  assert.match(o, /Waiting for another Zella Voice owner to approve this offer\./);
});

test("M4 to M6: no locations in the plan step's review, the real setup fee, the trial length from settings", () => {
  const p = src("PlanStep.jsx");
  assert.doesNotMatch(p, /On \(5 days\)/);
  assert.doesNotMatch(p, /num\("Locations"/);
  assert.doesNotMatch(p, /Users, numbers, locations/);
  assert.match(p, /trialDays/);
  const page = src("PlansPage.jsx");
  assert.doesNotMatch(page, /setupFeeCents: 0/);
  assert.match(page, /money\(v\.setup_fee_cents, /);
});

test("M7, M8: reports say payments are off instead of $0.00; offer settings have an empty state that teaches", () => {
  const o = src("OffersPage.jsx");
  assert.match(o, /Payments are off, so there's nothing to report yet\./);
  assert.match(o, /No offer settings found\. Nothing was changed\. Reload, and if this stays empty, report it\./);
});

test("M9: one money formatter from minor units and currency, one empty word, no hard dollar sign", () => {
  for (const f of ["PlanStep.jsx", "OffersPage.jsx", "businessPlans.js", "PlansPage.jsx"]) {
    const s = src(f);
    assert.doesNotMatch(s, /\/ 100\)/, f);
    assert.doesNotMatch(s, /`\$\$\{/, f);
    assert.doesNotMatch(s, /"Not known"/, f);
  }
});

test("M10: selection is a soft tint and New offer is the house primary button", () => {
  const css = readFileSync(new URL("../src/PlansPage.css", import.meta.url), "utf8");
  assert.match(css, /\.pd-desk \.pd-row\[aria-current="true"\] \{[^}]*var\(--zella-primary-soft\)/);
  assert.match(src("OffersPage.jsx"), /className="owner-primary-button" onClick=\{\(\) => setEditing\(\{\}\)\}/);
});

test("the CSV gets plain amounts in the currency's own minor units (JPY has none)", async () => {
  const { decimalText } = await import("../src/lib/money.js");
  assert.equal(decimalText(1999, "USD"), "19.99");
  assert.equal(decimalText(0, "USD"), "0.00");
  assert.equal(decimalText(30000, "JPY"), "30000");
  assert.equal(decimalText(-5, "USD"), "-0.05");
  assert.equal(decimalText(null, "USD"), "");
  assert.doesNotMatch(src("OffersPage.jsx"), /toFixed\(2\)/);
  assert.match(src("OffersPage.jsx"), /zella-voice-offers-/);
});
