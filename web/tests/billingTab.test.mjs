// The business Billing tab (owner decisions MA5, AA37, AA1, AA24, P2, P9, BIL-6): the pure rules behind the words, from
// the server's reads (sql/zella_billing_tab_reads.sql). The standing word is the server's (never derived here), Needs
// attention comes from the server's states, totals and dates; the bill, usage, payments, extras, timeline, card reminder
// and owner costs are worded, never summed. Nothing here adds money (NN-6, DB-11).
import { test } from "node:test";
import assert from "node:assert/strict";
import {
  standingView, attentionView, billView, nextBillView, usageView, invoiceRow, extraRow, timelineRow, reminderText, costRows,
  SECTION_ERROR, PAYMENT_FILTERS, packRows, rolloverText, spendView, autoReloadText,
  planInfoView, extrasPaging, extrasPageArgs, extrasRows,
} from "../src/business/billingTab.js";

const Z = "America/New_York";

test("the standing word is the server's, with its own dates; no read only stage and no future pause date (D-112, D-63)", () => {
  const s = (standing, o = {}) => standingView({ standing, ...o }, Z);
  // an older server may still send pauses_on: never shown (D-63, no 5 day wait)
  const failed = s({ word: "payment_failed", status: "past_due", days_unpaid: 1, unpaid_since: "2026-12-01T11:02:00Z", pauses_on: "2026-12-06T11:02:00Z", stop_enforced: false });
  assert.equal(failed.word, "Payment failed");
  assert.equal(failed.tone, "danger");
  assert.equal(failed.text, "A bill has been unpaid since Dec 1, 2026 (1 day). Service isn't stopped yet: the failed payment stop isn't switched on.");
  assert.deepEqual(failed.stages.map((x) => [x.word, x.state, x.date]), [["Paid up", "past", ""], ["Payment failed", "now", "Dec 1, 2026"], ["Paused", "", ""]]);
  // the stop in force (payment_stop_live on, D-123): stopped at once, said only when the server says so (UX-1)
  const stopped = s({ word: "payment_failed", status: "past_due", days_unpaid: 1, unpaid_since: "2026-12-01T11:02:00Z", stop_enforced: true });
  assert.equal(stopped.text, "A bill has been unpaid since Dec 1, 2026 (1 day). Calls and automations are stopped until it is paid.");
  // not said either way: the server didn't say (an older server)
  assert.equal(s({ word: "payment_failed", unpaid_since: "2026-12-01T11:02:00Z" }).text, "A bill has been unpaid since Dec 1, 2026.");
  assert.equal(s({ word: "paid_up", status: "active" }).word, "Paid up");
  assert.equal(s({ word: "paid_up", status: "active" }).stages[0].state, "now");
  assert.equal(s({ word: "paid_up", status: "trial" }).text, "On a free trial. Nothing is charged yet.");
  const paused = s({ word: "paused", status: "paused_nonpayment", paused_since: "2026-12-06T11:02:00Z", days_unpaid: 6 });
  assert.equal(paused.word, "Paused");
  assert.equal(paused.text, "Answering has been paused since Dec 6, 2026 because a bill is unpaid (6 days). It resumes when the bill is paid.");
  // suspended by Zella Voice: its own word in the danger tone, never Paused, with the reason and date (UX-1, M4)
  const sus = s({ word: "suspended", suspended_reason: "payment_dispute", suspended_on: "2026-11-26T15:00:00Z" });
  assert.deepEqual([sus.word, sus.tone, sus.text], ["Suspended", "danger", "Suspended by Zella Voice on Nov 26, 2026 because of a payment dispute. Calls and messages are stopped until it is lifted."]);
  assert.equal(sus.stages.length, 0);
  assert.equal(s({ word: "suspended", suspended_reason: "payment_overdue", suspended_on: "2026-11-26T15:00:00Z" }).text, "Suspended by Zella Voice on Nov 26, 2026 because a payment is overdue. Calls and messages are stopped until it is lifted.");
  assert.equal(s({ word: "suspended", suspended_reason: "policy" }).text, "Suspended by Zella Voice for a policy reason. Calls and messages are stopped until it is lifted.");
  // an open dispute never changes the word (MA5): there is no "In dispute" standing
  assert.equal(s({ word: "in_dispute" }).word, "Status not known");
  // no read only stage, even if an older server says one is built (D-112)
  assert.deepEqual(s({ word: "payment_failed", read_only_built: true, read_only_on: "2026-12-04T11:02:00Z" }).stages.map((x) => x.word), ["Paid up", "Payment failed", "Paused"]);
  assert.equal(s({ word: "canceled" }).word, "Canceled");
  assert.equal(s({ word: "canceled" }).stages.length, 0);
  assert.equal(s({ word: "no_subscription" }).word, "New business");
  assert.equal(s({ word: "waiting_for_first_payment" }).word, "Waiting for the first payment");
  // a read only word from an older server is not a standing this page knows (D-112): never "Read only"
  const ro = s({ word: "read_only", read_only_built: true });
  assert.equal(ro.word, "Status not known");
  assert.equal(ro.stages.length, 0);
  assert.equal(s({ word: "something_new" }).word, "Status not known");
  assert.equal(s(null).word, "Status not known");
});

const bill = {
  payments_live: true, owed_minor: 51810,
  standing: { word: "payment_failed" },
  plan: { tier: "nova", version: 3, interval: "monthly", price_minor: 49900, discount_percent_bp: 1000, discount_minor: 4990, price_after_discount_minor: 44910 },
  stripe_price: { stripe_minor: 44910, expected_minor: 44910, match: true },
  lines: [{ line_id: "l1", kind: "extra_location", what: "Extra location: Bayview", price_minor: 3900, since: "2026-11-20T10:00:00Z", ends_at: null },
    { line_id: "l2", kind: "extra_phone_number", what: "Extra number for Bayview", price_minor: 1500, since: "2026-11-20T10:00:00Z", ends_at: "2027-01-01T05:00:00Z" }],
  monthly_total_minor: 50310,
  card: { has_card: true, brand: "Visa", words: "Visa ending 4242" },
  extras_open: { total: 3, items: [
    { kind: "extra_location", request_id: "r1", what: "Extra location: Riverside", state: "requested", price_minor: 3900, requested_at: "2026-12-02T15:05:00Z", requested_as: "platform_admin", can_decide: true },
    { kind: "extra_phone_number", line_id: "l3", what: "Extra number for Main", state: "requested", price_minor: 1500, requested_at: "2026-12-01T20:40:00Z", requested_as: "business_owner", can_decide: false },
    { kind: "extra_location", line_id: "l4", what: "Extra location: Southside", state: "waiting_for_confirm", price_minor: 3900, amount_today_minor: 3774, pay_by: "2026-12-08T13:15:00Z" }] },
  extras_closed: { total: 1, items: [{ kind: "extra_location", line_id: "l5", what: "Extra location: Lakeside", state: "expired", price_minor: 3900 }] },
};

test("Needs attention: owed bills, card, disputes, a Stripe price that differs, decisions and what waits on the business", () => {
  const owed = [{ kind: "invoice", id: "i1", number: "ZV-2026-0501", state: "payment_failed", total_minor: 51810, amount_paid_minor: 0, at: "2026-12-01T11:02:00Z" }];
  const disputes = [{ id: "d1", amount_minor: 50310, outcome: "open", respond_by_text: "Dec 9, 2026 at 6:00 PM, New York time", days_left: 7 },
    { id: "d2", amount_minor: 100, outcome: "won" }];
  const a = attentionView({ bill, owed, disputes, zone: Z });
  assert.deepEqual(a.problems.map((p) => p.title), ["Bill ZV-2026-0501 declined: $518.10", "Dispute: $503.10"]);
  assert.equal(a.problems[1].text, "Respond in Stripe by Dec 9, 2026 at 6:00 PM, New York time (7 days left). Until it's settled, Stripe holds the money.");
  // a declined bill offers the "update your card" reminder; the card itself is brand and last 4 only (NN-9), no expiry
  assert.deepEqual(a.problems.map((p) => Boolean(p.reminder)), [true, false]);
  assert.deepEqual(a.decide.map((d) => [d.title, d.canDecide, d.who]), [["Extra location: Riverside: $39.00 a month", true, ""],
    ["Extra number for Main: $15.00 a month", false, "Only a Zella Voice owner decides this."]]);
  assert.deepEqual(a.waiting.map((w) => w.title), ["Extra location: Southside, $37.74 to confirm"]);
  assert.equal(a.count, 5);
  const b2 = { ...bill, card: { has_card: false, words: "No card on file" }, stripe_price: { stripe_minor: 49900, expected_minor: 44910, match: false }, extras_open: { total: 0, items: [] } };
  const a2 = attentionView({ bill: b2, owed: [], disputes: [], zone: Z });
  assert.deepEqual(a2.problems.map((p) => [p.title, p.text]), [["No card on file", "The business owner adds a card in Billing settings. Stripe can't take the next bill without one."],
    ["Stripe bills a different plan price", "Stripe bills $499.00 a month; the plan after its discount is $449.10."]]);
  // expiry fields are never read, even if a read sent them: brand and last 4 only (NN-9)
  assert.deepEqual(attentionView({ bill: { ...bill, card: { ...bill.card, expires: "12/2026", expired: true, expires_this_month: true } }, owed: [], disputes: [], zone: Z }).problems, []);
});

test("the monthly bill: the server's plan, discount, lines and total; After is Stripe's preview", () => {
  const v = billView(bill, Z);
  assert.equal(v.total, "$503.10");
  assert.deepEqual(v.lines.map((l) => [l.title, l.amount, l.note, l.tone]), [
    ["Nova plan", "$499.00", "Monthly, version 3", ""],
    ["Discount, 10%", "−$49.90", "On the plan fee only", "discount"],
    ["Extra location: Bayview", "$39.00", "$39.00 a month since Nov 20, 2026", ""],
    ["Extra number for Bayview", "$15.00", "$15.00 a month. Ends Jan 1, 2027", "ending"]]);
  assert.equal(v.stripe, "Stripe bills the same plan price Zella Voice saved.");
  assert.equal(v.stripeTone, "ok");
  assert.equal(billView({ ...bill, stripe_price: { match: false, stripe_minor: 49900, expected_minor: 44910 } }, Z).stripe, "Stripe bills $499.00, not the saved $449.10.");
  assert.equal(billView({ ...bill, stripe_price: { match: null } }, Z).stripe, "Not linked to a Stripe price yet.");
  assert.equal(billView({ ...bill, plan: null, lines: [], monthly_total_minor: null }, Z).lines[0].title, "No plan saved yet");
  assert.equal(billView({ ...bill, monthly_total_minor: null }, Z).total, "Not available");
});

test("next bill: Stripe's preview with its time, or why there is none", () => {
  const ready = nextBillView({ preview: "ready", fetched_at: "2026-12-02T15:12:00Z", stale: false, total_minor: 50310, period_start: "2027-01-01T05:00:00Z" }, Z);
  assert.equal(ready.amount, "$503.10");
  assert.equal(ready.note, "Stripe's preview, Dec 2, 2026 at 10:12 AM, New York time");
  assert.equal(ready.canFetch, false);
  assert.equal(nextBillView({ preview: "ready", stale: true, total_minor: 1, fetched_at: "2026-12-02T15:12:00Z" }, Z).canFetch, true);
  assert.deepEqual(nextBillView({ preview: "none", reason: "payments_off" }, Z), { amount: "No preview", note: "Payments are off, so Stripe isn't asked.", canFetch: false });
  assert.deepEqual(nextBillView({ preview: "none", reason: "no_subscription" }, Z), { amount: "No preview", note: "No Stripe subscription yet.", canFetch: false });
  assert.deepEqual(nextBillView({ preview: "none", reason: "not_fetched" }, Z), { amount: "Not fetched yet", note: "Ask Stripe for the preview.", canFetch: true });
});

const overview = {
  plan: { tier: "nova", minutes: 600 },
  period: { from: "2026-12-01T05:00:00Z", to: "2027-01-01T05:00:00Z", days_left: 29 },
  balances: [
    { resource: "minutes", kind: "rollover", granted: 38, used: 38, remaining: 0 },
    { resource: "minutes", kind: "plan", granted: 600, used: 14, remaining: 586 },
    { resource: "minutes", kind: "pack", granted: 250, used: 70, remaining: 180, expires_at: "2027-01-18T05:00:00Z" },
    { resource: "texts", kind: "plan", granted: 800, used: 41, remaining: 759 }],
  packs_bought: [{ pack: "minutes_250", resource: "minutes", quantity: 250, price_minor: 7000, source: "purchase", bought_at: "2026-10-20T14:00:00Z", expires_at: "2027-01-18T05:00:00Z", used: 70, left: 180, live: true },
    { pack: "minutes_100", resource: "minutes", quantity: 100, price_minor: 3000, source: "grant", bought_at: "2026-06-22T14:00:00Z", expires_at: "2026-09-20T04:00:00Z", used: 70, left: 30, live: false }],
  rollover: { carried_in: 38, used: 38, cap: 120 },
  spend: { minutes_over: 0, rate_minor: 40, spent_above_plan_minor: 0, spend_cap_minor: 30000, cap_left_minor: 30000 },
  auto_reload: [{ resource: "minutes", enabled: true, threshold: 50, pack: "minutes_250", monthly_cap_cents: 30000 }],
  packs: [{ code: "minutes_250", resource: "minutes", quantity: 250, price_cents: 7000 }],
};

test("usage: buckets in the order they are used, the 80% mark, rollover with its cap, spend against the cap, packs with expiry", () => {
  const u = usageView(overview, Z);
  assert.equal(u.period, "Dec 1, 2026 to Jan 1, 2027, 29 days left");
  assert.deepEqual(u.resources[0].bars.map((b) => [b.label, b.note, b.pct, b.mark]), [["Carried over", "38 of 38 used", 100, null], ["Nova plan", "14 of 600 used", 2, 80], ["Pack, 250 minutes", "180 left, expires Jan 18, 2027", 28, null]]);
  assert.equal(rolloverText(overview), "38 minutes carried in, up to 120 on this plan.");
  assert.deepEqual(spendView(overview), { above: "$0.00", aboveNote: "$0.40 a minute after the plan and packs", cap: "$0.00 of $300.00", capNote: "$300.00 left this period" });
  assert.deepEqual(spendView({ ...overview, spend: { ...overview.spend, spend_cap_minor: null, cap_left_minor: null } }).cap, "No cap set");
  assert.deepEqual(packRows(overview, Z), [
    { label: "250 minutes, bought Oct 20, 2026", note: "70 used, 180 left", tag: "Expires Jan 18, 2027", tone: "warning", live: true },
    { label: "100 minutes, granted Jun 22, 2026", note: "70 used, 30 expired unused", tag: "Expired Sep 20, 2026", tone: "", live: false }]);
  assert.equal(autoReloadText(overview, "minutes"), "On: buys 250 minutes for $70.00 when 50 are left, up to $300.00 a month.");
  assert.equal(usageView({ ...overview, period: null }, Z).period, "No billing period yet. Usage starts when the business goes live.");
});

test("invoices and payments: one row each, and only the documents that exist", () => {
  assert.deepEqual(PAYMENT_FILTERS.map(([k]) => k), [null, "payment_failed", "open", "paid", "waiting_for_payment", "expired_nothing_added"]);
  const r = invoiceRow({ kind: "invoice", id: "i1", number: "ZV-2026-0501", state: "payment_failed", billing_reason: "subscription_cycle", total_minor: 51810, amount_paid_minor: 0, at: "2026-12-01T11:02:00Z",
    documents: [{ kind: "stripe_pdf", url: "https://pay.stripe.com/x/pdf" }, { kind: "stripe_page", url: "https://invoice.stripe.com/i/x" }, { kind: "plan_change", document_id: "doc1", ref: "PC 2026 0001" }] }, Z);
  assert.deepEqual([r.what, r.ref, r.date, r.status, r.tone, r.amount, r.paid], ["Monthly bill", "ZV-2026-0501", "Dec 1, 2026", "Payment failed", "danger", "$518.10", "$0.00 paid"]);
  assert.deepEqual(r.docs, [{ label: "Stripe PDF", url: "https://pay.stripe.com/x/pdf" }, { label: "Confirmation", documentId: "doc1", ref: "PC 2026 0001" }]);
  assert.deepEqual(invoiceRow({ kind: "invoice", state: "paid", documents: [{ kind: "stripe_page", url: "https://invoice.stripe.com/i/x" }] }, Z).docs, [{ label: "Stripe invoice", url: "https://invoice.stripe.com/i/x" }]);
  assert.deepEqual(invoiceRow({ kind: "invoice", state: "paid", documents: [{ kind: "stripe_pdf", url: "javascript:x" }] }, Z).docs, []);
  assert.deepEqual(invoiceRow({ kind: "invoice", state: "paid", documents: [{ kind: "receipt", document_id: "d", ref: "RC 1" }] }, Z).docs, [{ label: "Receipt", documentId: "d", ref: "RC 1" }]);
  assert.equal(invoiceRow({ kind: "extra_line", what: "Extra location: Eastgate", state: "waiting_for_payment", total_minor: 1820 }, Z).status, "Waiting for payment");
});

test("extras rows: what, a short line, and the state in words", () => {
  const x = extraRow(bill.extras_open.items[2], Z);
  assert.equal(x.what, "Extra location: Southside");
  assert.equal(x.label, "Waiting for the business owner to confirm");
  assert.equal(extraRow(bill.extras_closed.items[0], Z).label, "Expired, nothing added");
});

test("the timeline: what happened in words, who acted as a role (B4)", () => {
  assert.deepEqual(timelineRow({ source: "audit", what: "billing.card_reminder_queued", by: "Billing Admin", at: "2026-12-01T14:20:00Z" }, Z),
    { what: "Queued a card reminder email to the business owner", by: "Billing Admin", when: "Dec 1, 2026 at 9:20 AM", tone: "" });
  assert.deepEqual(timelineRow({ source: "stripe", what: "invoice.payment_failed", by: "Stripe", outcome: "processed", at: "2026-12-01T11:02:00Z" }, Z),
    { what: "Payment failed", by: "Stripe", when: "Dec 1, 2026 at 6:02 AM", tone: "bad" });
  assert.equal(timelineRow({ source: "stripe", what: "invoice.paid", by: "Stripe", at: "2026-12-01T11:02:00Z" }, Z).tone, "good");
  assert.equal(timelineRow({ source: "stripe", what: "customer.subscription.created", by: "Stripe", at: "2026-12-01T11:02:00Z" }, Z).what, "Customer subscription created");
});

test("the card reminder: the server's answer and its once a day refusal, in words", () => {
  // the server queues the email; delivery happens later, so the words say queued, never sent (NN-11, UX-2)
  assert.equal(reminderText({ queued: true, last_queued_text: "Dec 2, 2026 at 10:15 AM, New York time" }), "Queued. The business owner gets the \"update your card\" email from the email queue. Last queued Dec 2, 2026 at 10:15 AM, New York time.");
  assert.equal(reminderText({ queued: false, last_queued_text: "Dec 2, 2026 at 9:20 AM, New York time" }), "Not queued: one was already queued today, Dec 2, 2026 at 9:20 AM, New York time. At most one a day.");
  assert.equal(reminderText({ sent: true, last_sent_text: "x" }), "At most once a day.");
  assert.equal(reminderText(null, { last: "Dec 1, 2026 at 9:20 AM, New York time" }), "At most once a day. Last queued Dec 1, 2026 at 9:20 AM, New York time.");
  assert.equal(reminderText(null, {}), "At most once a day.");
});

test("owner only costs: paid, cost and margin per period from the server; unset costs are named", () => {
  const c = costRows({ costs_complete: false, missing_costs: ["sms_part"], periods: [{ from: "2026-11-01T04:00:00Z", to: "2026-12-01T05:00:00Z", paid_minor: 50860, cost_minor: 9620, margin_minor: 41240, margin_percent: 81.1 }] }, Z);
  assert.deepEqual(c.rows, [{ period: "Nov 1, 2026 to Dec 1, 2026", paid: "$508.60", cost: "$96.20", margin: "$412.40, 81.1%" }]);
  assert.equal(c.note, "Not counted until the owner sets their cost: texts.");
  assert.equal(costRows({ costs_complete: true, missing_costs: [], periods: [] }, Z).note, "");
});

test("a failed section says so without server text", () => {
  assert.equal(SECTION_ERROR, "This part didn't load. Nothing changed.");
});

test("the plan box: a plan read that failed says so with a retry; unknown permissions show nothing (review of #188)", () => {
  assert.deepEqual(planInfoView({ unavailable: true }), { kind: "unavailable" });
  assert.deepEqual(planInfoView(null), { kind: "loading" });
  assert.deepEqual(planInfoView({ denied: true }), { kind: "hidden" });
  assert.deepEqual(planInfoView({ stripe_managed: true }), { kind: "stripe" });
  assert.deepEqual(planInfoView({ can_edit: true }), { kind: "hidden" });
  assert.deepEqual(planInfoView({ stripe_managed: false, can_edit: true }), { kind: "edit" });
  assert.deepEqual(planInfoView({ stripe_managed: false, can_edit: false }), { kind: "hidden" });
});

test("extras paging: open and closed each offer more when the server has more (review of #188)", () => {
  const b = { extras_open: { total: 25, items: Array(20).fill({}) }, extras_closed: { total: 3, items: Array(3).fill({}) } };
  assert.deepEqual(extrasPaging(b), { open: { shown: 20, total: 25, more: true }, closed: { shown: 3, total: 3, more: false } });
  assert.deepEqual(extrasPaging({}), { open: { shown: 0, total: 0, more: false }, closed: { shown: 0, total: 0, more: false } });
});

test("extras pages beyond the first: each list asks for its next page by offset and counts what it added (SCL-1, review of #188)", () => {
  const b = { extras_open: { total: 106, items: Array(20).fill({}) }, extras_closed: { total: 2, items: Array(2).fill({}) } };
  assert.deepEqual(extrasPageArgs("b1", "open", b, { open: Array(80).fill({}) }), { p_business_id: "b1", p_limit: 100, p_offset: 100 });
  assert.deepEqual(extrasPaging(b, { open: Array(80).fill({}) }).open, { shown: 100, total: 106, more: true });
  assert.deepEqual(extrasPaging(b, { open: Array(86).fill({}) }).open, { shown: 106, total: 106, more: false });
  assert.deepEqual(extrasPageArgs("b1", "closed", b, {}), { p_business_id: "b1", p_limit: 100, p_offset: 2 });
});

test("a requested extra on a later page can be decided where it shows: beyond the first 20 and beyond 100 (review of #188)", () => {
  const req = (n, can) => ({ kind: "extra_phone_number", line_id: `l${n}`, what: `Extra number ${n}`, state: "requested", price_minor: 1500,
    requested_at: "2026-12-01T15:00:00Z", requested_as: "business_owner", can_decide: can });
  const other = (n) => ({ kind: "extra_phone_number", line_id: `l${n}`, what: `Extra number ${n}`, state: "added", price_minor: 1500 });
  const first = Array.from({ length: 20 }, (_, i) => other(i));
  const later = Array.from({ length: 86 }, (_, i) => (i + 20 === 25 ? req(25, true) : i + 20 === 105 ? req(105, false) : other(i + 20)));
  const b = { extras_open: { total: 106, items: first }, extras_closed: { total: 0, items: [] } };
  const { open } = extrasRows(b, { open: later }, "America/Chicago");
  assert.equal(open.length, 106);
  const r25 = open.find((r) => r.key === "l25"), r105 = open.find((r) => r.key === "l105");
  assert.equal(r25.decide.canDecide, true);
  assert.deepEqual(r25.decide.row, { kind: "number", raw: { ...later[5], status: "requested" }, view: { what: "Extra number 25" } });
  assert.equal(r105.decide.canDecide, false);
  assert.equal(r105.decide.who, "Only a Zella Voice owner decides this.");
  assert.equal(open.find((r) => r.key === "l3").decide, null);
});

// Impeccable Design Review nitpick on #701 (billingTab.js:25): with the read only stage gone the bar has three stages,
// so the desktop grid has three columns (four left an empty one)
test("the stage bar's desktop grid has one column per stage", async () => {
  const { readFileSync: rf } = await import("node:fs");
  const css = rf(new URL("../src/business/billingTab.css", import.meta.url), "utf8");
  const stages = standingView({ standing: { word: "paid_up" } }, "UTC").stages.length;
  assert.equal(stages, 3);
  assert.match(css, new RegExp(`\\.bt \\.bt-stages \\{ display: grid; grid-template-columns: repeat\\(${stages}, minmax\\(0, 1fr\\)\\);`));
});
