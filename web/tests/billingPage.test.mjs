// The Billing page (D-379; owner approved 25 Dec 2026): its rules without a browser. Who gets which tab, what the server's answers become on screen, and that nothing is
// shown that the server didn't say (UX-1). The database tests are tests/billing_page/run.sh.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { buildNavigation, flatten } from "../src/navigation/navConfig.js";
import { aging, chargeStatus, count, failedInvoice, filterQuery, invoiceRows, mayAddCharges, mayRecordPayments, mayRefund, methodParts, monthChange, pace, planCard, safeLink, sources, tabsFor, topUps, usageCard, usd } from "../src/billing/crm/billingModel.js";

const read = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), "utf8");
const term = (k) => k, MODS = new Set(["ai-receptionist", "automations", "calendar", "calls", "sms", "email"]);
const pagesOf = (role, money) => flatten(buildNavigation({ role, modules: MODS, recordTypes: [], configured: true, capabilities: { money: { enabled: money } } }, term)).map((p) => p.page).filter((p) => ["billing", "money"].includes(p));

test("Plan and usage is the owner's alone; customer payments are for whoever works with money", () => {
  assert.deepEqual(pagesOf("owner", true), ["billing", "money"]);
  assert.deepEqual(pagesOf("owner", false), ["billing"]);   // an owner always reaches their own bill, with or without the money part
  for (const role of ["admin", "manager", "staff"]) { assert.deepEqual(pagesOf(role, true), ["money"]); assert.deepEqual(pagesOf(role, false), []); }
  assert.deepEqual(pagesOf("viewer", true), []);
  assert.deepEqual(tabsFor(["billing", "money"]).map((t) => t[1]), ["Plan and usage", "Customer payments"]);
  assert.deepEqual(tabsFor(["money"]).map((t) => t[0]), ["money"]);
  assert.deepEqual(tabsFor([]), []);
});

test("the menu says Billing to the owner, and Customer payments to somebody who has only that", () => {
  const item = (role) => buildNavigation({ role, modules: MODS, recordTypes: [], configured: true, capabilities: { money: { enabled: true } } }, term).flatMap((g) => g.items).find((i) => i.id === "money");
  assert.equal(item("owner").label, "Billing"); assert.equal(item("owner").page, "billing"); assert.equal(item("owner").ownTabs, true);
  assert.equal(item("manager").label, "Customer payments"); assert.equal(item("manager").page, "money");
  assert.equal(item("viewer"), undefined);
});

test("who may do what with a charge (the database checks each again)", () => {
  assert.deepEqual(["owner", "admin", "manager", "staff", "viewer"].map(mayAddCharges), [true, true, true, true, false]);
  assert.deepEqual(["owner", "admin", "manager", "staff", "viewer"].map(mayRecordPayments), [true, true, true, false, false]);
  assert.deepEqual(["owner", "admin", "manager", "staff", "viewer"].map(mayRefund), [true, true, false, false, false]);
});

test("money from integer cents, exactly; a missing amount is a dash, never $0", () => {
  assert.equal(usd(53300), "$533"); assert.equal(usd(53350), "$533.50"); assert.equal(usd(53300, { always: true }), "$533.00"); assert.equal(usd(0), "$0"); assert.equal(usd(-3000), "-$30");
  for (const v of [null, undefined, "", "abc"]) assert.equal(usd(v), "–");
  assert.equal(count(1890), "1,890"); assert.equal(count(null), "–");
});

test("a usage card: what is left, the bar, and the warnings at 80% and 100%", () => {
  const u = usageCard("minutes", { configured: true, used: 412, included: 820, remaining: 408, over: 0 });
  assert.deepEqual([u.left, u.included, u.percent, u.badge, u.tint, u.title], [408, 820, 50, null, "info", "Minutes"]);
  assert.deepEqual(usageCard("texts", { configured: true, used: 655, included: 800, remaining: 145 }).badge, ["warning", "82% used"]);
  const out = usageCard("emails", { configured: true, used: 2600, included: 2500, remaining: 0, over: 100 });
  assert.deepEqual([out.badge, out.tint, out.left, out.percent, out.over], [["danger", "Used up"], "danger", 0, 100, 100]);
  const none = usageCard("minutes", { configured: false });
  assert.equal(none.ready, false); assert.equal(none.note, "Starts with your first billing period.");
  assert.equal(usageCard("minutes", undefined).ready, false);
});

test("minutes by source: rolled over, the plan, then packs by end date; the reminder reserve is never shown as the business's", () => {
  const o = { plan: { tier: "nova" }, balances: [
    { resource: "minutes", kind: "pack", granted: 100, used: 0, remaining: 100, expires_at: "2027-03-04T05:00:00Z", pack: "min_100" },
    { resource: "minutes", kind: "plan", granted: 600, used: 292, remaining: 308, expires_at: "2027-01-09T05:00:00Z" },
    { resource: "minutes", kind: "rollover", granted: 120, used: 120, remaining: 0, expires_at: "2027-01-09T05:00:00Z" },
    { resource: "texts", kind: "buffer", granted: 50, used: 0, remaining: 50 }, { resource: "texts", kind: "plan", granted: 800, used: 655, remaining: 145 }] };
  const rows = sources(o, "minutes", (v) => v.slice(0, 10));
  assert.deepEqual(rows.map((r) => [r.label, r.note, r.left]), [["Rolled over", "Used first", 0], ["Nova plan", "Renews 2027-01-09", 308], ["Pack of 100", "Expires 2027-03-04", 100]]);
  assert.deepEqual(sources(o, "texts").map((r) => r.kind), ["plan"]);
  assert.deepEqual(sources(null, "minutes"), []); assert.deepEqual(sources({ balances: "x" }, "minutes"), []);
});

test("the pace line is said only with something to go on", () => {
  const days = Array.from({ length: 16 }, () => ({ minutes: 26 }));
  assert.equal(pace(days, 408, 16).text, "At 26 a day, your minutes last about 15 days. This period has 16 days left.");
  assert.equal(pace(days, 408, 16).short, true); assert.equal(pace(days, 800, 16).short, false);
  assert.equal(pace(days.slice(0, 2), 408, 16), null);                       // two days say nothing yet
  assert.equal(pace(days.map(() => ({ minutes: 0 })), 408, 16), null);       // nothing used: no guess
  assert.equal(pace(days, null, 16), null); assert.equal(pace(null, 408, 16), null);
  assert.equal(pace(days, 0, 1).text, "Your minutes are used up. This period has 1 day left.");
  assert.equal(pace(days, 26, null).text, "At 26 a day, your minutes last about 1 day.");
});

test("the plan card: the status in words, and never a date the server didn't give or a deadline that has passed", () => {
  const day = (v) => `D(${v.slice(0, 10)})`;
  const a = planCard({ plan: { tier: "nova", price_cents: 53300, billing_interval: "monthly" }, subscription: { status: "active", current_period_end: "2027-01-09T05:00:00Z" } }, day);
  assert.deepEqual([a.name, a.price, a.per, a.label, a.line, a.overdue], ["Nova plan", "$533", "a month", "Active", "Next payment on D(2027-01-09)", false]);
  const late = planCard({ plan: { tier: "apex", price_cents: 99900, billing_interval: "yearly" }, subscription: { status: "past_due", current_period_end: "2026-12-09T05:00:00Z" } }, day);
  assert.deepEqual([late.label, late.tone, late.line, late.per, late.overdue], ["Payment overdue", "danger", "Payment is due now.", "a year", true]);
  assert.equal(planCard({ plan: { tier: "nova", price_cents: 1 }, subscription: { status: "active" } }, day).line, "");
  assert.equal(planCard({ plan: { tier: "nova", price_cents: 1 }, subscription: null }, day).label, "Not started");
  assert.equal(planCard({ plan: { tier: "nova", price_cents: 1 }, subscription: { status: "trial", trial_end_at: "2027-01-01T00:00:00Z" } }, day).line, "Free until D(2027-01-01)");
  assert.equal(planCard({ plan: { tier: "nova", price_cents: 1 }, subscription: { status: "some_new_state" } }, day).label, "Some new state");
  assert.equal(planCard({ plan: null }), null);
});

test("invoices: words for every status, Pay now only where the server says payable, and only Stripe's links are opened", () => {
  const rows = invoiceRows([{ id: "a", number: "1051", status: "payment_failed", total_minor: 53300, amount_due_minor: 53300, created_at: "2027-01-09", payable: true, invoice_pdf: "https://pay.stripe.com/invoice/x/pdf" },
    { id: "b", number: null, status: "paid", total_minor: 3000, created_at: "2026-12-04", payable: false, invoice_pdf: "https://evil.example/x.pdf" }, { id: "c", number: "9", status: "weird", total_minor: null, created_at: "2026-11-01" }],
  [{ id: "a", description: "Nova plan and add ons" }, { id: "b", description: "100 minutes" }]);
  assert.deepEqual(rows.map((r) => [r.number, r.description, r.label, r.tone, r.amount, r.payable, r.pdf]), [["1051", "Nova plan and add ons", "Payment failed", "danger", "$533.00", true, "https://pay.stripe.com/invoice/x/pdf"],
    ["–", "100 minutes", "Paid", "success", "$30.00", false, null], ["9", "–", "weird", "plain", "–", false, null]]);
  assert.deepEqual(invoiceRows(null, null), []);
  assert.equal(safeLink("javascript:alert(1)"), null); assert.equal(safeLink("http://pay.stripe.com/x"), null); assert.equal(safeLink("https://stripe.com.evil.example/x"), null);
  assert.equal(failedInvoice([{ status: "paid" }, { id: "f", status: "payment_failed", amount_due_minor: 100 }]).id, "f");
  assert.equal(failedInvoice([{ status: "payment_failed", amount_due_minor: 0 }]), null); assert.equal(failedInvoice(undefined), null);
});

test("automatic top up: each kind with its own limit, and only this month's automatic packs count against it", () => {
  const o = { packs: [{ code: "min_100", resource: "minutes", quantity: 100, price_cents: 3000 }, { code: "txt_500", resource: "texts", quantity: 500, price_cents: 1500 }],
    auto_reload: [{ resource: "minutes", enabled: true, threshold: 50, pack: "min_100", monthly_cap_cents: 9000 }, { resource: "texts", enabled: false, threshold: 50, pack: "txt_500", monthly_cap_cents: 3000 }],
    packs_bought: [{ resource: "minutes", source: "auto_reload", price_minor: 3000, bought_at: "2026-12-04T10:00:00Z" }, { resource: "minutes", source: "owner_purchase", price_minor: 3000, bought_at: "2026-12-05T10:00:00Z" },
      { resource: "minutes", source: "auto_reload", price_minor: 3000, bought_at: "2026-11-28T10:00:00Z" }] };
  const [m, t, e] = topUps(o, { monthOf: (v) => new Date(v).toISOString().slice(0, 7), now: "2026-12-24T12:00:00Z" });
  assert.deepEqual([m.on, m.note, m.cap, m.spent], [true, "At 50 left, buys 100 for $30", 9000, 3000]);
  assert.deepEqual([t.on, t.note, t.spent, t.canOffer], [false, "No automatic top up", null, true]);
  assert.deepEqual([e.on, e.canOffer], [false, false]);
  assert.equal(topUps({ ...o, packs_bought: undefined }, { monthOf: () => "x", now: "y" })[0].spent, null);   // the server didn't say: no "$0 of $90"
  assert.equal(topUps({ ...o, packs: [] })[0].on, false);                                                    // a pack that is no longer on offer can't be bought
  assert.equal(topUps(null).length, 3);
});

test("a charge's status: Overdue is an unpaid charge past its due date on the business's own day, never a gift card or an estimate", () => {
  assert.deepEqual(chargeStatus({ status: "open", kind: "invoice", due_on: "2026-12-15" }, "2026-12-24"), ["danger", "Overdue"]);
  assert.deepEqual(chargeStatus({ status: "partially_paid", kind: "deposit", due_on: "2026-12-23" }, "2026-12-24"), ["danger", "Overdue"]);
  assert.deepEqual(chargeStatus({ status: "open", kind: "invoice", due_on: "2026-12-24" }, "2026-12-24"), ["warning", "Unpaid"]);      // due today is not late
  assert.deepEqual(chargeStatus({ status: "open", kind: "invoice", due_on: null }, "2026-12-24"), ["warning", "Unpaid"]);
  assert.deepEqual(chargeStatus({ status: "open", kind: "gift_card", due_on: "2026-01-01" }, "2026-12-24"), ["warning", "Unpaid"]);
  assert.deepEqual(chargeStatus({ status: "paid", kind: "invoice", due_on: "2026-01-01" }, "2026-12-24"), ["success", "Paid"]);
  assert.deepEqual(chargeStatus({ status: "proposed", kind: "estimate", due_on: "2026-01-01" }, "2026-12-24"), ["plain", "Proposed"]);
  assert.deepEqual(chargeStatus({ status: "open", kind: "invoice", due_on: "2026-12-15" }, null), ["warning", "Unpaid"]);            // no known today: nothing is called late
  for (const s of ["accepted", "declined", "partially_paid", "refunded", "void"]) assert.ok(chargeStatus({ status: s, kind: "invoice" }, "2026-12-24")[1]);
});

test("the list's filters ask the database, so the count and the pages are its own", () => {
  assert.deepEqual(filterQuery("all", "2026-12-24"), {});
  assert.deepEqual(filterQuery("unpaid", "2026-12-24"), { status: ["open", "partially_paid"], notKind: "gift_card" });
  assert.deepEqual(filterQuery("overdue", "2026-12-24"), { status: ["open", "partially_paid"], notKind: "gift_card", dueBefore: "2026-12-24" });
  assert.deepEqual(filterQuery("estimates"), { kind: "estimate" }); assert.deepEqual(filterQuery("paid"), { status: ["paid"] });
});

test("balance due by due date, how clients paid, and the month's change", () => {
  const m = (v) => `$${v / 100}`;
  const rows = aging({ aging: [{ bucket: "not_due", minor: 85500, count: 3 }, { bucket: "1_7", minor: 20000, count: 1 }, { bucket: "8_30", minor: 18500, count: 1 }] }, m);
  assert.deepEqual(rows.map((r) => [r.label, r.note, r.amount, r.tint]), [["Not due yet", "3 items", "$855", "info"], ["1 to 7 days overdue", "1 item", "$200", "warning"], ["8 to 30 days overdue", "1 item", "$185", "danger"], ["Over 30 days overdue", "None", "$0", "plain"]]);
  assert.equal(aging(null, m).length, 4);
  const parts = methodParts({ methods: [{ method: "cash", minor: 142000 }, { method: "card_terminal", minor: 389000 }, { method: "check", minor: 0 }, { method: "something_new", minor: 1000 }] }, m);
  assert.deepEqual(parts.map((p) => [p.label, p.share]), [["Card terminal", "73%"], ["Cash", "27%"], ["Other", "0%"]]);
  assert.deepEqual(methodParts(null, m), []);
  assert.deepEqual(monthChange(648000, 576000, "November"), { up: true, strong: "12.5% more", rest: " than November" });
  assert.deepEqual(monthChange(500, 1000, "November"), { up: false, strong: "50% less", rest: " than November" });
  assert.equal(monthChange(500, 0, "November"), null); assert.equal(monthChange(500, null, "November"), null);   // never a percentage of nothing
  assert.equal(monthChange(700, 700, "November").strong, "The same");
});

test("the page keeps its promises in code: no card numbers, payments on their own pages, the old Money page is gone", () => {
  const plan = read("billing/crm/PlanUsage.jsx"), panels = read("billing/crm/Panels.jsx"), pay = read("billing/crm/CustomerPayments.jsx"), hub = read("billing/crm/BillingHub.jsx"), app = read("BusinessApp.jsx");
  // buying and paying leave for the payment pages (their own Content Security Policy, the server's price, the words agreed to): nothing here sends an amount to Zella Voice's billing
  assert.match(plan, /payPageAddress\(`\$\{base\}\/settings\/billing\/\$\{path\}`/); assert.doesNotMatch(plan + panels, /packBuy|invoiceStart|pack_buy|invoice_pay_start/);
  // Auto pay changes only through the agreement's own words (D-329)
  assert.match(plan, /autopayConsentText\(ask\.on\)/); assert.match(plan, /api\.autopaySet\(workspace\.id, on, key\.current\)/);
  // the card shows brand, last four and end date only
  assert.doesNotMatch(plan, /card\.data\.(name|number|cvc|fingerprint)|c\.(name|number|cvc|fingerprint)/);
  assert.match(panels, /Never type card numbers here/);
  // the summary and the list are the database's (no sums over a part of the list)
  assert.match(pay, /call\("zella_charges_summary"/); assert.match(pay, /count: "exact"/); assert.doesNotMatch(pay, /\.limit\(500\)/);
  assert.match(hub, /tabsFor\(pages\)/);
  assert.match(app, /BILLING_PAGES\.includes\(key\) && <BillingSection/); assert.doesNotMatch(app, /MoneyPage/);
  assert.doesNotMatch(read("BusinessMoney.jsx"), /export function MoneyPage/);
});
