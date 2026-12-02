// The business Billing tab (owner decisions MA5, AA37, AA1, AA24, P2, P9, BIL-6): the pure rules behind the words.
// The standing word from the server's subscription status, Needs attention from the server's own states, the monthly
// bill as the server sent it, usage buckets, the invoice rows, open and closed extras. Nothing here adds money: every
// total is the server's (NN-6, DB-11). Missing reads say "Not built yet", never a made up number (NN-11).
import { test } from "node:test";
import assert from "node:assert/strict";
import {
  STAGES, standingView, attentionView, billView, usageView, invoiceRow, extrasSplit, SECTION_ERROR, NOT_BUILT, packRows, autoReloadText,
} from "../src/business/billingTab.js";

const Z = "America/New_York";

test("the standing word follows BIL-6 (AA37), from the server's subscription status", () => {
  assert.deepEqual(STAGES, ["Paid up", "Payment failed", "Read only", "Paused"]);
  const s = (status, o = {}) => standingView({ subscription: status ? { status, ...o } : null }, Z);
  assert.equal(s("active").word, "Paid up");
  assert.equal(s("active").stage, 0);
  assert.equal(s("renewal_due").word, "Paid up");
  assert.equal(s("past_due").word, "Payment failed");
  assert.equal(s("past_due").stage, 1);
  assert.equal(s("grace_period").word, "Payment failed");
  assert.equal(s("paused_nonpayment").word, "Paused");
  assert.equal(s("paused_nonpayment").stage, 3);
  assert.equal(s("cancelled").word, "Canceled");
  assert.equal(s("cancelled").stage, -1);
  assert.equal(s("expired").word, "Canceled");
  const t = s("trial", { trial_end_at: "2026-12-09T05:00:00Z" });
  assert.equal(t.word, "Free trial");
  assert.equal(t.text, "The free trial ends Dec 9, 2026. Nothing is charged before then.");
  assert.equal(s(null).word, "New business");
  assert.equal(s(null).stage, -1);
  assert.match(s(null).text, /starts when it goes live/);
  assert.equal(s("pending_payment").word, "New business");
  assert.equal(s("weird").word, "Status not known");
  assert.equal(s("past_due").tone, "danger");
  // the dates of the next stages need the extended read: never guessed
  assert.match(s("past_due").text, /Not built yet/);
});

const bill = {
  plan: { tier: "nova", version: 3, interval: "monthly", price_minor: 49900, stripe_price_minor: 49900 },
  lines: [{ kind: "extra_location", label: "Extra location", unit_price_minor: 3900, quantity: 1, ending: 0, line_total_minor: 3900 },
    { kind: "extra_phone_number", label: "Extra number", unit_price_minor: 1500, quantity: 2, ending: 1, line_total_minor: 1500 }],
  monthly_total_minor: 54300, card: { has_card: true, words: "Visa ending 4242" },
  requests: [
    { kind: "extra_location", request_id: "r1", what: "Extra location: Riverside", state: "requested", price_minor: 3900, requested_at: "2026-12-02T15:05:00Z", requested_as: "platform_admin", can_decide: true },
    { kind: "extra_phone_number", line_id: "l2", what: "Extra number for Main", state: "requested", price_minor: 1500, requested_at: "2026-12-01T20:40:00Z", requested_as: "business_owner", can_decide: false },
    { kind: "extra_location", line_id: "l3", what: "Extra location: Southside", state: "waiting_for_confirm", price_minor: 3900, amount_today_minor: 3774, pay_by: "2026-12-08T13:15:00Z" },
    { kind: "extra_location", line_id: "l4", what: "Extra location: Northside", state: "failed", reason_code: "PAYMENT_FAILED", price_minor: 3900 },
    { kind: "extra_location", line_id: "l5", what: "Extra location: Bayview", state: "added", price_minor: 3900 },
    { kind: "extra_phone_number", line_id: "l6", what: "Extra number for Bayview", state: "added", price_minor: 1500, ends_at: "2027-01-01T05:00:00Z" },
    { kind: "extra_location", line_id: "l7", what: "Extra location: Lakeside", state: "expired", price_minor: 3900 },
    { kind: "extra_location", request_id: "r8", what: "Extra location: Westside", state: "declined", price_minor: 3900 }],
};

test("Needs attention: problems, decisions and what waits on the business, from the server's states", () => {
  const owed = [{ kind: "invoice", id: "i1", number: "ZV-2026-0501", state: "payment_failed", total_minor: 51810, amount_paid_minor: 0, at: "2026-12-01T11:02:00Z" },
    { kind: "invoice", id: "i2", number: "ZV-2026-0499", state: "open", total_minor: 550, at: "2026-11-20T11:02:00Z" }];
  const a = attentionView({ bill, owed, zone: Z });
  assert.deepEqual(a.problems.map((p) => p.title), ["Bill ZV-2026-0501 declined: $518.10", "Bill ZV-2026-0499 not paid yet: $5.50"]);
  assert.equal(a.problems[0].tone, "danger");
  assert.match(a.problems[0].text, /Dec 1, 2026/);
  assert.deepEqual(a.decide.map((d) => [d.title, d.canDecide]), [["Extra location: Riverside: $39.00 a month", true], ["Extra number for Main: $15.00 a month", false]]);
  assert.equal(a.decide[1].who, "Only the owner or the partner decides this.");
  assert.equal(a.decide[0].asked, "Asked Dec 2, 2026 by a platform admin");
  assert.equal(a.decide[1].asked, "Asked Dec 1, 2026 by the business owner");
  assert.deepEqual(a.waiting.map((w) => w.title), ["Extra location: Southside, $37.74 to confirm", "Extra location: Northside: payment failed"]);
  assert.equal(a.count, 6);
  // no card is a problem; a price Stripe bills differently is a problem (AA37: visible to every billing admin)
  const b2 = { ...bill, card: { has_card: false, words: "No card on file" }, plan: { ...bill.plan, stripe_price_minor: 44910 } };
  const a2 = attentionView({ bill: b2, owed: [], zone: Z });
  assert.deepEqual(a2.problems.map((p) => p.title), ["No card on file", "Stripe bills a different plan price"]);
  assert.equal(a2.problems[1].text, "Stripe bills $449.10 a month; the saved plan is $499.00.");
  assert.equal(attentionView({ bill: { ...bill, requests: [] }, owed: [], zone: Z }).count, 0);
});

test("the monthly bill: the server's lines and total, never summed here", () => {
  const v = billView(bill, Z);
  assert.equal(v.total, "$543.00");
  assert.deepEqual(v.lines.map((l) => [l.title, l.amount, l.note]), [
    ["Nova plan", "$499.00", "Monthly, version 3"],
    ["Extra location", "$39.00", "1 × $39.00 a month"],
    ["Extra number", "$15.00", "2 × $15.00 a month, 1 ends at the period end"]]);
  assert.equal(v.stripe, "Stripe bills the plan at the saved price.");
  assert.equal(v.stripeTone, "ok");
  assert.equal(v.endingNote, "1 extra number ends at the period end.");
  assert.equal(billView({ ...bill, plan: { ...bill.plan, stripe_price_minor: null } }, Z).stripe, "Not linked to a Stripe price yet.");
  assert.equal(billView({ ...bill, plan: null }, Z).lines[0].title, "No plan saved yet");
  assert.equal(billView({ ...bill, monthly_total_minor: null }, Z).total, "Not available");
});

const overview = {
  plan: { tier: "nova", minutes: 600, texts: 800, emails: 2500 },
  period: { from: "2026-12-01T05:00:00Z", to: "2027-01-01T05:00:00Z", days_left: 29 },
  balances: [
    { resource: "minutes", kind: "rollover", granted: 38, used: 38, remaining: 0, expires_at: "2027-01-01T05:00:00Z" },
    { resource: "minutes", kind: "plan", granted: 600, used: 14, remaining: 586, expires_at: "2027-01-01T05:00:00Z" },
    { resource: "minutes", kind: "pack", pack: "minutes_250", granted: 250, used: 70, remaining: 180, expires_at: "2027-01-18T05:00:00Z" },
    { resource: "texts", kind: "plan", granted: 800, used: 41, remaining: 759 },
    { resource: "texts", kind: "buffer", granted: 40, used: 0, remaining: 40 },
    { resource: "emails", kind: "plan", granted: 2500, used: 212, remaining: 2288 }],
  auto_reload: [{ resource: "minutes", enabled: true, threshold: 50, pack: "minutes_250", monthly_cap_cents: 30000 }],
  packs: [{ code: "minutes_250", resource: "minutes", quantity: 250, price_cents: 7000 }],
};

test("usage: buckets in the order they are used, with the 80% mark on the plan (BIL-5)", () => {
  const u = usageView(overview, Z);
  assert.equal(u.period, "Dec 1, 2026 to Jan 1, 2027, 29 days left");
  const m = u.resources.find((r) => r.key === "minutes");
  assert.deepEqual(m.bars.map((b) => [b.label, b.note, b.pct, b.mark]), [
    ["Carried over", "38 of 38 used", 100, null],
    ["Nova plan", "14 of 600 used", 2, 80],
    ["Pack, 250 minutes", "180 left, expires Jan 18, 2027", 28, null]]);
  const t = u.resources.find((r) => r.key === "texts");
  assert.deepEqual(t.bars.map((b) => b.label), ["Nova plan", "Reminder buffer"]);
  assert.equal(usageView({ ...overview, period: null }, Z).period, "No billing period yet. Usage starts when the business goes live.");
});

test("packs from the server's buckets: each lasts 90 days (P9); auto reload in words", () => {
  assert.deepEqual(packRows(overview, Z), [{ label: "250 minutes", note: "70 used, 180 left", expires: "Expires Jan 18, 2027" }]);
  assert.equal(autoReloadText(overview, "minutes"), "On: buys 250 minutes for $70.00 when 50 are left, up to $300.00 a month.");
  assert.equal(autoReloadText(overview, "texts"), "Off");
  assert.equal(autoReloadText({ ...overview, auto_reload: [{ resource: "minutes", enabled: false }] }, "minutes"), "Off");
});

test("an invoice row: what, number, date, status in words, amounts and only the documents that exist", () => {
  const r = invoiceRow({ kind: "invoice", number: "ZV-2026-0501", state: "payment_failed", total_minor: 51810, amount_paid_minor: 0, at: "2026-12-01T11:02:00Z",
    billing_reason: "subscription_cycle", hosted_invoice_url: "https://invoice.stripe.com/i/x", lines: [{ description: "Nova plan", amount: 49900 }] }, Z);
  assert.equal(r.what, "Monthly bill");
  assert.equal(r.ref, "ZV-2026-0501");
  assert.equal(r.date, "Dec 1, 2026");
  assert.equal(r.status, "Payment failed");
  assert.equal(r.tone, "danger");
  assert.equal(r.amount, "$518.10");
  assert.equal(r.paid, "$0.00 paid");
  assert.deepEqual(r.docs, [{ label: "Stripe invoice", url: "https://invoice.stripe.com/i/x" }]);
  assert.equal(invoiceRow({ kind: "invoice", state: "paid", billing_reason: "subscription_update", total_minor: 550, amount_paid_minor: 550 }, Z).what, "Plan or extras change");
  assert.equal(invoiceRow({ kind: "invoice", state: "paid", total_minor: 550, amount_paid_minor: 550 }, Z).paid, "");
  const x = invoiceRow({ kind: "extra_line", what: "Extra location: Eastgate", state: "waiting_for_payment", total_minor: 1820, at: "2026-12-01T11:02:00Z" }, Z);
  assert.equal(x.what, "Extra location: Eastgate");
  assert.equal(x.status, "Waiting for payment");
  assert.deepEqual(x.docs, []);
  assert.deepEqual(invoiceRow({ kind: "invoice", state: "paid", hosted_invoice_url: "javascript:x" }, Z).docs, []);
});

test("extras: open and closed apart; decisions live in Needs attention", () => {
  const { open, closed } = extrasSplit(bill.requests, Z);
  assert.deepEqual(open.map((x) => x.what), ["Extra location: Riverside", "Extra number for Main", "Extra location: Southside", "Extra location: Northside"]);
  assert.deepEqual(closed.map((x) => [x.what, x.label]), [["Extra location: Bayview", "Added"], ["Extra number for Bayview", "Added, ends on Jan 1, 2027"],
    ["Extra location: Lakeside", "Expired, nothing added"], ["Extra location: Westside", "Declined"]]);
});

test("a failed section says so without server text, and missing reads say Not built yet", () => {
  assert.equal(SECTION_ERROR, "This part didn't load. Nothing changed.");
  assert.equal(NOT_BUILT, "Not built yet");
});
