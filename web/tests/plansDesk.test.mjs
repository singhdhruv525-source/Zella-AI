// The Plans and Offers desks (admin redesign, page 5): the pure rules in src/admin/plans.js. Money is shown exactly
// from integer minor units and a currency (BIL-7); status always has a word (UX-14); a failed load is never "none"
// (UX-1); a refused save says nothing changed (UX-2, NN-11).
//   cd web && node --test tests/plansDesk.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import {
  PLAN_CHIPS, OFFER_CHIPS, chipMove, deskState, moneyText, offerCounts, offerRows, offerStatus, planChips, planCountText, planRows,
  planStatus, readPlansPage, saveRefusal, offerCountText, paymentsNote, PAYMENTS_ON, PAYMENTS_OFF, PAYMENTS_UNKNOWN,
} from "../src/admin/plans.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");
import { headLine } from "../src/admin/plansKit/plansKit.js";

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
    id: "b1", businessId: "b1", name: "Harbor Law Group", plan: "Pro", version: "Version 3", price: "$399.00 a year", businesses: "",
    status: { word: "Active", tone: "success" }, state: "", row: legacy.businesses[0],
  });
  assert.equal(planRows({ ...legacy, businesses: [{ ...legacy.businesses[2], businessState: "suspended" }] })[0].state, "Business suspended");
  assert.equal(rows[1].price, "$49.00 a month, plus $25.00 setup");
  assert.equal(rows[2].plan, "No plan saved");
  assert.equal(rows[2].price, "");
  assert.equal(rows[2].version, "");
});

test("an answer without a list is an error, never 'no plans'", () => {
  assert.throws(() => readPlansPage(null));
  assert.throws(() => readPlansPage({ businesses: "x", total: 1 }));
  assert.throws(() => readPlansPage({ rows: [] }));
  assert.equal(readPlansPage(legacy).mode, "legacy");
  assert.equal(readPlansPage({ rows: [], total: 0, totals: {} }).mode, "page");
});

test("chips only when the server counted them; the head count in words", () => {
  assert.deepEqual(planChips(null), []);
  assert.equal(PLAN_CHIPS[0][0], "all");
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
  // the Plans and offers page in the UI Kit (admin/plansKit, owner, 20 Dec 2026): plans_page and offers_page, and an
  // action this server hasn't got is "not on this server", never an error or an empty list (io.js maybe). The shared
  // plans editor (plan_save) is gone: plans come only from the published price list (owner, 20 Dec 2026).
  const page = src("admin/plansKit/PlansOffersPage.jsx"), tabs = src("admin/plansKit/PlansTabs.jsx"), io = src("admin/plansKit/io.js");
  assert.match(tabs, /maybe\("plans_page"/);
  assert.match(page, /maybe\("offers_page"/);
  assert.match(io, /isUnknownAction\(e\)/);
  assert.doesNotMatch(page + tabs, /plan_save/);
  const offers = src("admin/plansKit/OffersTabs.jsx"), o = src("OffersPage.jsx");
  assert.match(offers, /addLeaveGuard\(/);
  assert.match(o, /addLeaveGuard\(/);
  // applying an offer to a business asks a second time (SEC-18)
  assert.match(o, /confirmApply/);
  // no floating point money
  assert.doesNotMatch(o + offers, /cents \/ 100/);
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
  assert.match(src("admin/plansKit/OffersTabs.jsx"), /isOwner && <Button className=\{TAP\} onClick=\{\(\) => onNew\(true\)\}>/);
  assert.match(src("admin/plansKit/PlansOffersPage.jsx"), /isOwner && tab === "offers" && !newOffer && !openOffer && <Button/);
  assert.match(src("OffersPage.jsx"), /const mayChange = isOwner/);
});

// UX and content review (supervisor, 1 Dec 2026): one page "Plans and offers", M1 to M10
import { blankOffer, offerReady } from "../src/admin/plans.js";
import { ADMIN_SECTIONS } from "../src/navigation/adminSections.js";

test("one page, Plans and offers, with a Plans area and an Offers area", () => {
  // one screen with seven tabs (owner, 20 Dec 2026): /plans and /offers both open it, with no row of links on top
  assert.ok(ADMIN_SECTIONS.some((s) => s.key === "Plans and offers" && s.pages.join() === "Plans & subscriptions,Offers & promotions" && s.oneScreen === true));
  const d = src("OwnerDashboard.jsx");
  assert.match(d, /path: "\/plans", title: "Plans"/);
  assert.match(d, /path: "\/offers", title: "Offers"/);
  assert.match(d, /activePage === "Plans & subscriptions" \|\| activePage === "Offers & promotions" \? \(\s*<PlansOffersPage/);
  assert.match(src("admin/plansKit/PlansOffersPage.jsx"), />Plans and offers<\/h1>/);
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
  // the pop-up system shows these as a what happens list, one line each
  assert.match(o, /"This records a refund or dispute that already happened at Stripe"/);
  assert.match(o, /"It doesn't refund anyone"/);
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
  // the plan cards show the price list's own setup fee (planCards), never a made up 0
  assert.match(src("admin/plansKit/PlansTabs.jsx"), /c\.setup \? `Setup \$\{c\.setup\}` : ""/);
  // Custom shows no setup fee: its price is agreed per business (D-318, #896)
  assert.match(src("admin/plansHome.js"), /setup: !from && isAmount\(p\.setup_fee\) \? amountText\(p\.setup_fee, \{ whole: true \}\) : ""/);
});

test("M7, M8: reports say payments are off instead of $0.00; offer settings have an empty state that teaches", () => {
  const o = src("admin/plansKit/OffersTabs.jsx");
  assert.match(o, /Payments are off, so there's nothing to report yet\./);
  assert.match(o, /No offer settings found\. Nothing was changed\. Reload, and if this stays empty, report it\./);
});

test("M9: one money formatter from minor units and currency, one empty word, no hard dollar sign", () => {
  for (const f of ["PlanStep.jsx", "OffersPage.jsx", "businessPlans.js", "admin/plansKit/PlansTabs.jsx", "admin/plansKit/OffersTabs.jsx", "admin/plansKit/PlansOffersPage.jsx"]) {
    const s = src(f);
    assert.doesNotMatch(s, /\/ 100\)/, f);
    assert.doesNotMatch(s, /`\$\$\{/, f);
    assert.doesNotMatch(s, /"Not known"/, f);
  }
});

test("M10: selection is a soft tint and New offer is the house primary button", () => {
  const css = readFileSync(new URL("../src/PlansPage.css", import.meta.url), "utf8");
  assert.match(css, /\.pd-desk \.pd-row\[aria-current="true"\] \{[^}]*var\(--zella-primary-soft\)/);
  // New offer is the kit's primary button (the default variant), in the head and in the empty state
  assert.match(src("admin/plansKit/PlansOffersPage.jsx"), /<Button className=\{TAP\} onClick=\{\(\) => setNewOffer\(true\)\}>/);
});

test("the CSV gets plain amounts in the currency's own minor units (JPY has none)", async () => {
  const { decimalText } = await import("../src/lib/money.js");
  assert.equal(decimalText(1999, "USD"), "19.99");
  assert.equal(decimalText(0, "USD"), "0.00");
  assert.equal(decimalText(30000, "JPY"), "30000");
  assert.equal(decimalText(-5, "USD"), "-0.05");
  assert.equal(decimalText(null, "USD"), "");
  const o = src("admin/plansKit/OffersTabs.jsx");
  assert.doesNotMatch(o, /toFixed\(2\)/);
  assert.match(o, /zella-voice-offers-/);
  assert.match(o, /decimalText\(r\.gross_paid_cents, cur\)/);
});

// the backend contract (docs/admin/PLANS_BACKEND.md, branch claude/plans-backend)
import { offerCountsFrom, planChipFilter, readOffersPage } from "../src/admin/plans.js";

const pageAnswer = {
  available: true, view: "business", page: 0, size: 25, total: 2,
  totals: { businesses: 1240, with_plan: 1012, without_plan: 228, by_tier: { core: 400, nova: 500, apex: 100, custom: 12 }, by_version: {}, subscriptions_by_status: { active: 900, trial: 50, past_due: 3 } },
  rows: [
    { business_id: "b1", business_name: "Alpha Plumbing", business_state: "active",
      plan: { id: "p", name: "Pro", tier: "pro", current_version: 3, versions: 3, in_force_version: 2, status: "next_period",
        price: { amount_minor: 23456, currency: "USD", interval: "monthly" }, setup_fee: { amount_minor: 0, currency: "USD" }, overage_per_minute: null,
        limits: { minutes: 600, texts: 500, emails: 1000, team_seats: 3, phone_numbers: 1, locations: 1, languages: ["en"], trial_enabled: false } },
      subscription: { status: "past_due" } },
    { business_id: "b2", business_name: "Beta Salon", business_state: "cancelled", plan: null, subscription: null },
  ],
};

test("plans_page: unavailable means the older read; rows read like today's, with the version in force", () => {
  assert.equal(readPlansPage({ available: false }), null);
  const a = readPlansPage(pageAnswer);
  assert.equal(a.mode, "page");
  const rows = planRows(a);
  assert.equal(rows[0].name, "Alpha Plumbing");
  assert.equal(rows[0].price, "$234.56 a month");
  assert.equal(rows[0].version, "Version 3, from the next billing date (version 2 now)");
  assert.deepEqual(rows[0].status, { word: "Payment failed", tone: "danger" });
  assert.equal(rows[0].row.plan.minutes, 600);
  assert.equal(rows[1].plan, "No plan saved");
  assert.equal(rows[1].state, "Business canceled");
  assert.equal(planCountText(a), "1,240 businesses, 1,012 with a plan");
});

test("plans_page chips: counts from the server's totals; each chip asks the server for its filter", () => {
  const chips = planChips(readPlansPage(pageAnswer).totals);
  assert.deepEqual(chips.map((c) => [c.key, c.label, c.count]), [["all", "All", 1240], ["no_plan", "No plan", 228], ["core", "Core", 400], ["nova", "Nova", 500], ["apex", "Apex", 100], ["custom", "Custom", 12], ["trial", "Trial", 50], ["past_due", "Past due", 3], ["grace_period", "Grace period", 0]]);
  assert.deepEqual(planChipFilter("no_plan"), { plan: "none" });
  assert.deepEqual(planChipFilter("apex"), { tier: "apex" });
  // Base and Pro are gone (owner's price list, 2 Dec 2026): no chip asks for them
  assert.deepEqual(planChipFilter("pro"), {});
  assert.deepEqual(planChipFilter("past_due"), { subscription: "past_due" });
  assert.deepEqual(planChipFilter("all"), {});
});

test("a business without a plan has no limit, in words, never a number", () => {
  const rows = Object.fromEntries(planFactRows(null, { noPlan: true }));
  assert.equal(rows.Limits, "No plan saved, so no limit is enforced");
});

test("offers_page: unavailable means the older read; rows and counts from the server", () => {
  assert.equal(readOffersPage({ available: false }), null);
  const a = readOffersPage({ available: true, total: 1, totals: { all: 3, draft: 1, pending_approval: 0, scheduled: 0, active: 1, paused: 0, expired: 1, archived: 0 },
    rows: [{ id: "o1", name: "Spring", status: "active", summary: "15% off", code: "SPRING", max_redemptions: 100, redemptions: { pending: 1, confirmed: 1, total: 3 } }] });
  assert.equal(a.offers[0].claims, 2);
  assert.equal(offerRows(a.offers, "all")[0].claims, "2 of 100 claimed, 1 paid");
  assert.equal(offerCountsFrom(a.totals).open, 2);
  assert.throws(() => readOffersPage({ rows: "x" }));
});

test("owner only and one discount a year, in words", () => {
  assert.equal(saveRefusal({ code: "P0001", message: "OWNER_ONLY" }, "Only a Zella Voice owner can create or change offers."), "Only a Zella Voice owner can create or change offers. Nothing was changed.");
  const o = src("OffersPage.jsx");
  assert.match(o, /OWNER_ONLY: "Only a Zella Voice owner can create or change offers\."/);
  assert.match(o, /one_per_year/);
  // billing admins keep pause, end and archive
  assert.match(o, /const mayRun = mayChange \|\| canManageBilling/);
});

test("on a phone the detail takes focus once when it opens, not on every render", () => {
  for (const f of ["OffersPage.jsx", "admin/plansKit/OffersTabs.jsx"]) assert.doesNotMatch(src(f), /\}, \[onBack\]\);/, f);
  // an opened offer moves focus to its title once, when it opens
  assert.match(src("admin/plansKit/OffersTabs.jsx"), /useEffect\(\(\) => \{ head\.current\?\.focus\(\); \}, \[\]\);/);
  assert.match(src("OffersPage.jsx"), /useEffect\(\(\) => \{ if \(phone\) titleRef\.current\?\.focus\(\); \}, \[phone\]\);/);
  assert.match(src("useDialogFocus.js"), /focus\?\.\(\);\n[\s\S]*?\n {2}\}, \[\]\);/);
});

test("the payments note says on or off only when the server said so; otherwise it says it isn't known here", () => {
  assert.equal(paymentsNote("on"), PAYMENTS_ON);
  assert.equal(paymentsNote("off"), PAYMENTS_OFF);
  assert.equal(paymentsNote(undefined), PAYMENTS_UNKNOWN);
  assert.equal(paymentsNote(null), PAYMENTS_UNKNOWN);
  assert.doesNotMatch(PAYMENTS_UNKNOWN, /off|on\b/i);
  // the page's head says on or off only from the server's word (headLine); anything else isn't shown
  assert.equal(headLine({ version: "v11", payments: "on" }), "Price list v11. Payments are on.");
  assert.equal(headLine({ payments: undefined }), "Payments status isn't shown.");
});


// review fixes (PR #172)
import { keyedAnswer, paymentsState, readAllOffers, readOfferRules } from "../src/admin/plans.js";

test("offers: every page is read, so an offer past the first 100 is reachable", async () => {
  const all = Array.from({ length: 250 }, (_, i) => ({ id: `o${i}`, name: `Offer ${i}`, status: "active", redemptions: {} }));
  const asked = [];
  const fetchPage = async (page, size) => {
    asked.push(page);
    const at = Math.min(page, Math.ceil(all.length / size) - 1);   // a page past the end is the last page
    return { available: true, page: at, size, total: all.length, totals: { all: all.length }, rows: all.slice(at * size, at * size + size) };
  };
  const a = await readAllOffers(fetchPage);
  assert.equal(a.offers.length, 250);
  assert.deepEqual(asked, [0, 1, 2]);
  assert.equal(a.offers[249].id, "o249");
  // capped: the answer keeps the total so the page can say the list is partial
  const capped = await readAllOffers(fetchPage, { maxPages: 1 });
  assert.equal(capped.offers.length, 100);
  assert.equal(offerCountText(capped.offers, { total: capped.total, waiting: 0 }), "Showing the first 100 of 250 offers");
  assert.equal(await readAllOffers(async () => ({ available: false })), null);
  await assert.rejects(readAllOffers(async (page) => (page ? { available: false } : { available: true, page: 0, total: 150, rows: all.slice(0, 100) })));
});

test("the offers count never shows fewer than the server's total as if it were all of them", () => {
  const two = [{ status: "active" }, { status: "pending_approval" }];
  assert.equal(offerCountText(two, { total: 2 }), "2 offers, 1 waiting for approval");
  assert.equal(offerCountText(two, { total: 5, waiting: 3 }), "Showing the first 2 of 5 offers, 3 waiting for approval");
});

test("payments: on and off only from the server's true or false; anything else is unknown, never off", () => {
  assert.equal(paymentsState(true), "on");
  assert.equal(paymentsState(false), "off");
  assert.equal(paymentsState(undefined), "unknown");
  assert.equal(paymentsState(null), "unknown");
  const o = src("admin/plansKit/PlansOffersPage.jsx");
  assert.doesNotMatch(o, /billing === true/);
  assert.match(o, /<ReportsTab payments=\{payments\} \/>/);
});

test("offer settings: an answer without its rules, schedule state or owner flag is an error; no rules is empty", () => {
  assert.throws(() => readOfferRules({}));
  assert.throws(() => readOfferRules(null));
  assert.throws(() => readOfferRules({ rules: [], scheduler_on: "no", is_owner: true }));
  assert.deepEqual(readOfferRules({ rules: [], scheduler_on: false, is_owner: true }).rules, []);
});

test("a paged desk shows rows only from the answer to the read it asked for", () => {
  const alpha = { key: "0|alpha|all", rows: [] };
  assert.equal(keyedAnswer(alpha, "0|beta|all"), null);
  assert.equal(keyedAnswer(alpha, "0|alpha|all"), alpha);
  assert.equal(keyedAnswer(null, "x"), null);
  // the page's reads: an answer to a refresh that a newer one overtook is dropped
  assert.match(src("admin/plansKit/PlansOffersPage.jsx"), /if \(mine !== request\.current\) return;/);
});

test("offers desk: a refused change survives the detail's reload; a new business needs a new confirmation", () => {
  const o = src("OffersPage.jsx");
  // the detail's read keeps its own error; it never clears the reason a change was refused
  assert.match(o, /setData\(d\); setReadError\(""\);/);
  assert.doesNotMatch(o, /setData\(d\); setError\(""\);/);
  assert.match(o, /setApplyTo\(e\.target\.value\); setConfirmApply\(false\);/);
  // the settings read clears its own error once it works
  assert.match(src("admin/plansKit/OffersTabs.jsx"), /setData\(readOfferRules\(await rpc\("zella_offer_rules_list"\)\)\); setLoadError\(""\);/);
});


// review fixes, second pass (PR #172)
import { offerViews } from "../src/admin/plans.js";

test("offers past 1,000 are reached a view at a time with Previous and Next", async () => {
  const all = Array.from({ length: 2350 }, (_, i) => ({ id: `o${i}`, name: `Offer ${i}`, status: "active", redemptions: {} }));
  const fetchPage = async (page, size) => {
    const at = Math.min(page, Math.ceil(all.length / size) - 1);
    return { available: true, page: at, size, total: all.length, totals: { all: all.length }, rows: all.slice(at * size, at * size + size) };
  };
  const first = await readAllOffers(fetchPage);
  assert.deepEqual([first.offers.length, first.from], [1000, 0]);
  assert.deepEqual(offerViews(first), { view: 0, previous: null, next: 1 });
  const last = await readAllOffers(fetchPage, { view: 2 });
  assert.deepEqual([last.offers.length, last.from, last.offers[0].id, last.offers.at(-1).id], [350, 2000, "o2000", "o2349"]);
  assert.deepEqual(offerViews(last), { view: 2, previous: 1, next: null });
  assert.equal(offerCountText(last.offers, { total: last.total, from: last.from, waiting: 0 }), "Showing offers 2,001 to 2,350 of 2,350");
  // a view past the end starts at the server's last page
  const past = await readAllOffers(fetchPage, { view: 9 });
  assert.equal(past.offers[0].id, "o2300");
  // 1,000 or fewer: no Previous and Next
  assert.equal(offerViews({ total: 1000, from: 0, viewSize: 1000 }), null);
  assert.match(src("admin/plansKit/PlansOffersPage.jsx"), /readAllOffers\([^\n]*\{ view \}\)/);
  assert.match(src("admin/plansKit/OffersTabs.jsx"), /onClick=\{\(\) => onView\(views\.next\)\}>Next</);
});

test("after a failed refresh, payments are not known on every tab, never the last on or off", () => {
  assert.equal(paymentsState(true, { stale: true }), "unknown");
  assert.equal(paymentsState(false, { stale: true }), "unknown");
  assert.equal(paymentsState(false, { stale: false }), "off");
  const o = src("admin/plansKit/PlansOffersPage.jsx");
  assert.match(o, /paymentsState\(offers\.value\?\.capabilities\?\.billing, \{ stale: offers\.state === "stale" \}\)/);
  // one state for the head, Reports and the offer's charges note
  assert.match(o, /<ReportsTab payments=\{payments\} \/>/);
  assert.match(src("admin/plansKit/OffersTabs.jsx"), /canManage=\{canManage\} payments=\{payments\}/);
});

// owner decision on PR #177 (3 Dec 2026): discounts are only recorded today, so giving an offer always says so,
// whatever the payments state; the button says Give, not Apply
test("an offer that was given says it was recorded and taken off no charge, whatever the payments state", () => {
  const o = src("OffersPage.jsx");
  assert.match(o, /setResult\(res\.repeat \? "This was already given\. Nothing new was recorded\." : "Given and recorded\. No offer is taken off any charge yet\."\)/);
  assert.match(o, /"Yes, give the offer"/);
  assert.doesNotMatch(o, /appliedText|It waits for the business's next payment|Yes, apply it/);
  // the result is stored once; no payments words are worked out from a state that may change or be unknown
  assert.doesNotMatch(o, /setApplied/);
});
