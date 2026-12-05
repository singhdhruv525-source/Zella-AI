// Paid extra locations and numbers on the billing screens (owner decisions AA1, AA3, AA18, AA24, AA27, P9, MA4;
// docs/PAYMENTS_ARCHITECTURE.md §6.6a). The pure rules behind the words: money from integer cents, dates on the
// business's own clock in American style, each state in words with what happens next, the new monthly total, and who
// may decide, taken from the server's own answer. Nothing here decides anything (NN-6).
import { test } from "node:test";
import assert from "node:assert/strict";
import {
  usdCents, zonedText, newMonthlyTotal, reasonWords, ownerLineView, requestView, numberRequestView, whoMayAct, canDecide,
  invoiceDocuments, PACK_LIFETIME, PAYMENTS_OFF, NOT_BUILT,
} from "../src/lib/extraLines.js";

test("money comes from integer cents, exactly; a missing amount is never $0.00", () => {
  assert.equal(usdCents(3900), "$39.00");
  assert.equal(usdCents("1500"), "$15.00");
  assert.equal(usdCents(2768), "$27.68");
  assert.equal(usdCents(0), "$0.00");
  assert.equal(usdCents(123456789), "$1,234,567.89");
  for (const v of [null, undefined, "", "abc", 12.5, NaN]) assert.equal(usdCents(v), "Not available");
});

test("dates are written on the business's clock in American style (AA21, AA27), like the emails", () => {
  const at = "2026-12-03T20:40:00Z";
  assert.equal(zonedText(at, "America/Chicago"), "Dec 3, 2026");
  assert.equal(zonedText(at, "America/Chicago", { time: true }), "Dec 3, 2026 at 2:40 PM, Chicago time");
  assert.equal(zonedText(at, "America/New_York", { time: true }), "Dec 3, 2026 at 3:40 PM, New York time");
  assert.equal(zonedText("2027-01-01T04:59:00Z", "America/Chicago"), "Dec 31, 2026", "the day is the business's day, not UTC's");
  // no zone, an unknown zone or no time: nothing, so the screen says "Not available" instead of a wrong clock
  assert.equal(zonedText(at, null), "");
  assert.equal(zonedText(at, "Not/AZone"), "");
  assert.equal(zonedText(null, "America/Chicago"), "");
});

test("the new monthly total is plan + extras + this line, in cents; any unknown part makes it unknown", () => {
  assert.equal(newMonthlyTotal(14900, 3900, 1500), 20300);
  assert.equal(newMonthlyTotal(14900, 0, 3900), 18800);
  assert.equal(newMonthlyTotal(null, 0, 3900), null);
  assert.equal(newMonthlyTotal(14900, undefined, 3900), null);
  assert.equal(newMonthlyTotal(14900, 0, "x"), null);
  assert.equal(newMonthlyTotal("14900", "0", "1500"), 16400, "jsonb numbers may arrive as strings");
});

test("every reason code has plain words (UX-14, PAYMENTS 6.6a point 5)", () => {
  for (const code of ["PAYMENT_FAILED", "PAYMENT_NEEDS_ACTION", "PAYMENT_NOT_COMPLETED", "STRIPE_REFUSED", "NOT_PAID", "CANCELLED_BY_OWNER",
    "LATE_PAYMENT_REFUNDED", "LOCATION_NOT_CREATED"]) {
    const w = reasonWords(code, { payBy: "Dec 9, 2026" });
    assert.ok(w.length > 10, code);
    assert.doesNotMatch(w, /[A-Z]{3,}_/, `${code} shows no code`);
  }
  assert.equal(reasonWords("PAYMENT_FAILED"), "The card was declined.");
  assert.equal(reasonWords("PAYMENT_NEEDS_ACTION"), "Your bank needs you to confirm the payment.");
  assert.equal(reasonWords("NOT_PAID", { payBy: "Dec 9, 2026" }), "Nothing was added because it wasn't paid by Dec 9, 2026.");
  assert.equal(reasonWords(null), "");
  assert.equal(reasonWords("SOMETHING_NEW"), "Something went wrong with the payment. Nothing was added.");
});

const base = { line_id: "l1", kind: "extra_location", what: "Extra location: Bayside", monthly_price_minor: 3900, pay_by: "2026-12-09T20:40:00Z",
  can_confirm: false, can_refresh: false, can_retry: false, can_cancel: false };
const ctx = { zone: "America/Chicago", paymentsLive: true, planMinor: 14900, extrasMinor: 1500 };

test("owner: a previewed line is the confirm card, with Stripe's exact amount and the new monthly total", () => {
  const v = ownerLineView({ ...base, stage: "waiting_for_payment", status: "previewed", amount_today_minor: 2768, confirm_by: "2026-12-02T20:55:00Z", can_confirm: true, can_cancel: true }, ctx);
  assert.equal(v.confirm, true);
  assert.equal(v.label, "Please confirm a charge");
  assert.equal(v.amountToday, "$27.68");
  assert.equal(v.monthly, "$39.00 a month on each bill");
  assert.equal(v.newTotal, "$203.00 a month");
  assert.equal(v.confirmBy, "Dec 2, 2026 at 2:55 PM, Chicago time");
  assert.equal(v.payBy, "Dec 9, 2026");
  assert.deepEqual(v.actions, { confirm: true, refresh: false, retry: false, payUrl: null, cancel: true });
});

test("owner: every stage and status reads in words, with what happens next", () => {
  const view = (o) => ownerLineView({ ...base, ...o }, ctx);
  assert.equal(view({ stage: "waiting_for_approval", status: "requested" }).label, "Waiting for approval");
  assert.equal(view({ stage: "waiting_for_payment", status: "approved", can_refresh: true }).label, "Waiting for payment");
  assert.match(view({ stage: "waiting_for_payment", status: "approved", can_refresh: true }).next, /Get the amount/);
  assert.match(view({ stage: "waiting_for_payment", status: "preparing" }).next, /Getting the exact amount/);
  const expired = view({ stage: "waiting_for_payment", status: "preview_expired", can_refresh: true });
  assert.equal(expired.confirm, false);
  assert.match(expired.next, /Get a new amount/);
  assert.equal(view({ stage: "waiting_for_payment", status: "confirmed" }).next, "Confirmed. We'll add it when the payment goes through.");
  const failed = view({ stage: "waiting_for_payment", status: "payment_failed", reason_code: "PAYMENT_FAILED", can_retry: true });
  assert.equal(failed.label, "Payment failed");
  assert.match(failed.next, /^The card was declined\. Nothing was added\./);
  const bank = view({ stage: "waiting_for_payment", status: "payment_failed", reason_code: "PAYMENT_NEEDS_ACTION", can_retry: true, pay_url: "https://invoice.stripe.com/i/test" });
  assert.equal(bank.actions.payUrl, "https://invoice.stripe.com/i/test");
  assert.equal(view({ stage: "active", status: "active" }).label, "On your plan");
  const ending = view({ stage: "ending", status: "ending", ends_at: "2027-01-01T05:00:00Z" });
  assert.equal(ending.label, "Ends on Dec 31, 2026");
  assert.equal(ending.next, "Ends on Dec 31, 2026. Nothing is refunded for the days left.");
  assert.equal(view({ stage: "ended", status: "ending" }).label, "Ended");
  const notPaid = view({ stage: "cancelled", status: "cancelled", reason_code: "NOT_PAID" });
  assert.equal(notPaid.label, "Canceled, nothing added");
  assert.equal(notPaid.next, "Nothing was added because it wasn't paid by Dec 9, 2026.");
  assert.equal(view({ stage: "cancelling", status: "cancelling" }).label, "Canceling, nothing added");
  assert.equal(view({ stage: "dry_run", status: "dry_run" }).label, "Not added");
  assert.match(view({ stage: "dry_run", status: "dry_run" }).next, /payments are off/i);
  assert.equal(view({ stage: "something_new", status: "x" }).label, "Status not known");
});

test("owner: no zone means no made up clock; payments off says nothing is charged", () => {
  const v = ownerLineView({ ...base, stage: "waiting_for_payment", status: "previewed", amount_today_minor: 2768, confirm_by: "2026-12-02T20:55:00Z", can_confirm: true },
    { ...ctx, zone: null, planMinor: null });
  assert.equal(v.confirmBy, "Not available");
  assert.equal(v.newTotal, "Not available");
  assert.equal(PAYMENTS_OFF, "Nothing is charged yet: payments are off.");
});

test("admin: a location request reads in words, with what happens next", () => {
  const r = { id: "r1", name: "Bayside", price_cents: 3900, status: "requested", can_decide: true };
  assert.deepEqual(requestView(r, { paymentsLive: true }).label, "Waiting for either Zella Voice owner");
  assert.equal(requestView({ ...r, status: "approved", location_id: null }, { paymentsLive: true }).label, "Waiting for the business owner");
  assert.match(requestView({ ...r, status: "approved", location_id: null }, { paymentsLive: true }).next, /confirm the exact charge/);
  assert.equal(requestView({ ...r, status: "approved", location_id: null }, { paymentsLive: false }).label, "Not added: payments are off");
  assert.equal(requestView({ ...r, status: "approved", location_id: "loc1" }, { paymentsLive: true }).label, "Added");
  assert.equal(requestView({ ...r, status: "rejected" }).label, "Declined");
  assert.equal(requestView({ ...r, status: "expired" }).label, "Expired, nothing added");
  assert.equal(requestView({ ...r, status: "cancelled" }).label, "Canceled, nothing added");
  assert.equal(requestView({ ...r, status: "approved", location_id: null }, { paymentsLive: null }).label, "Approved, not added yet");
  assert.equal(requestView(r).what, "Extra location: Bayside");
  assert.equal(requestView(r).price, "$39.00 a month");
  assert.equal(numberRequestView({ what: "Extra number for Main", price_cents: 1500 }).label, "Waiting for either Zella Voice owner");
});

test("who may decide comes from the server's own answer (AA1): never the person who asked", () => {
  assert.equal(canDecide({ can_decide: true }), true);
  assert.equal(canDecide({ can_decide: false }), false);
  assert.equal(canDecide({ own_request: false }), true, "the numbers list is answered to approvers only");
  assert.equal(canDecide({ own_request: true }), false);
  assert.equal(canDecide({}), false, "unknown: no buttons (SEC-9)");
  assert.equal(whoMayAct({ can_decide: true }), "");
  assert.equal(whoMayAct({ own_request: true }), "You asked for this, so the other approver decides.");
  assert.equal(whoMayAct({ can_decide: false, status: "requested" }), "Only a Zella Voice owner decides this.");
  assert.equal(whoMayAct({ can_decide: false, status: "approved" }), "");
});

test("documents: Stripe's PDF for an invoice; our receipt page is not built yet (MA4)", () => {
  assert.deepEqual(invoiceDocuments({ invoice_pdf: "https://pay.stripe.com/invoice/acct/test/pdf", hosted_invoice_url: "https://invoice.stripe.com/i/x" }),
    { pdf: "https://pay.stripe.com/invoice/acct/test/pdf", page: "https://invoice.stripe.com/i/x", receipt: null });
  assert.deepEqual(invoiceDocuments({ invoice_pdf: "javascript:alert(1)", hosted_invoice_url: null }), { pdf: null, page: null, receipt: null });
  assert.equal(NOT_BUILT, "Not built yet");
});

test("packs last 90 days and never roll over (owner decision P9)", () => {
  assert.equal(PACK_LIFETIME, "Packs last 90 days from purchase and never roll over.");
  assert.doesNotMatch(PACK_LIFETIME, /end of the month/);
});

test("a refused action says why in words and that nothing changed (UX-10)", async () => {
  const { refusalWords } = await import("../src/lib/extraLines.js");
  assert.equal(refusalWords("PAYMENTS_NOT_LIVE"), "Nothing is charged yet: payments are off. Nothing changed.");
  assert.equal(refusalWords("PREVIEW_EXPIRED"), "The amount expired. Get a new amount, then confirm. Nothing changed.");
  assert.equal(refusalWords("MFA_REQUIRED"), "Sign in again with your verification code, then try again. Nothing changed.");
  assert.equal(refusalWords("NOT_ALLOWED"), "Only the business owner can do this. Nothing changed.");
  for (const c of ["PLAN_CHANGE_OPEN", "LINE_CHANGE_OPEN", "REQUEST_EXPIRED", "INVALID_INPUT", "BUSINESS_NOT_AVAILABLE", "NOT_FOUND"]) {
    assert.match(refusalWords(c), /Nothing changed\.$/, c);
    assert.doesNotMatch(refusalWords(c), /[A-Z]{3,}_/, c);
  }
  assert.equal(refusalWords("something else"), null, "not a known code: the caller shows its own words");
});

test("an approver's refused decision says why in words (AA1)", async () => {
  const { decisionRefusal } = await import("../src/lib/extraLines.js");
  assert.equal(decisionRefusal("OWN_REQUEST"), "You asked for this, so the other approver decides. Nothing changed.");
  assert.equal(decisionRefusal("APPROVER_REQUIRED"), "Only a Zella Voice owner decides this, with two step sign in. Nothing changed.");
  for (const c of ["NOT_REQUESTED", "REQUEST_EXPIRED", "LOCATION_LIMIT_REACHED", "LOCATIONS_NOT_ENABLED", "REASON_REQUIRED", "NOT_FOUND"]) {
    assert.match(decisionRefusal(c), /Nothing changed\.$/, c);
    assert.doesNotMatch(decisionRefusal(c), /[A-Z]{3,}_/, c);
  }
  assert.equal(decisionRefusal("other"), null);
});

test("admin: every state of zella_admin_business_billing reads in words, with what happens next", async () => {
  const { adminRequestView } = await import("../src/lib/extraLines.js");
  const z = "America/Chicago";
  const r = (o) => adminRequestView({ kind: "extra_location", what: "Extra location: Bayside", price_minor: 3900, pay_by: "2026-12-09T20:40:00Z", ...o }, z);
  assert.equal(r({ state: "requested" }).label, "Waiting for either Zella Voice owner");
  assert.equal(r({ state: "waiting_for_confirm" }).label, "Waiting for the business owner to confirm");
  assert.equal(r({ state: "waiting_for_payment" }).label, "Waiting for payment");
  assert.match(r({ state: "waiting_for_payment" }).next, /Not paid by Dec 9, 2026, nothing is added\./);
  const f = r({ state: "failed", reason_code: "PAYMENT_NEEDS_ACTION" });
  assert.equal(f.label, "Payment failed");
  assert.equal(f.next, "The bank needs the business owner to confirm the payment. Nothing was added.");
  assert.equal(r({ state: "failed", reason_code: "PAYMENT_FAILED" }).next, "The card was declined. Nothing was added.");
  assert.equal(r({ state: "added" }).label, "Added");
  assert.equal(r({ state: "added", ends_at: "2027-01-01T05:00:00Z" }).label, "Added, ends on Dec 31, 2026");
  assert.equal(r({ state: "expired" }).label, "Expired, nothing added");
  assert.equal(r({ state: "declined" }).label, "Declined");
  assert.equal(r({ state: "cancelled", reason_code: "CANCELLED_BY_OWNER" }).next, "The business owner canceled it. Nothing was added.");
  assert.equal(r({ state: "dry_run" }).label, "Not added: payments were off");
  assert.equal(r({ state: "new_state" }).label, "Status not known");
  assert.equal(r({ state: "requested" }).price, "$39.00 a month");
  for (const s of ["requested", "waiting_for_confirm", "waiting_for_payment", "failed", "added", "expired", "declined", "cancelled", "dry_run"]) {
    assert.doesNotMatch(r({ state: s, reason_code: "PAYMENT_FAILED" }).next, /[A-Z]{3,}_/, s);
  }
});

test("admin: the monthly bill lines from the server, quantity times price, never recomputed", async () => {
  const { billLineWords } = await import("../src/lib/extraLines.js");
  assert.deepEqual(billLineWords({ label: "Extra location", quantity: 2, unit_price_minor: 3900, line_total_minor: 7800, ending: 0 }),
    { what: "Extra location", detail: "2 × $39.00 a month", total: "$78.00 a month" });
  assert.deepEqual(billLineWords({ label: "Extra number", quantity: 1, unit_price_minor: 1500, line_total_minor: 0, ending: 1 }),
    { what: "Extra number", detail: "1 × $15.00 a month, 1 ends at the period end", total: "$0.00 a month" });
});

test("Payments: an item is an invoice with its lines or a paid extra, each state in words", async () => {
  const { paymentItemView, PAYMENT_STATES } = await import("../src/lib/extraLines.js");
  assert.deepEqual(PAYMENT_STATES.map(([k]) => k), ["waiting_for_payment", "expired_nothing_added", "draft", "open", "paid", "payment_failed", "void", "uncollectible"]);
  assert.equal(PAYMENT_STATES.find(([k]) => k === "expired_nothing_added")[1], "Expired, nothing added");
  const inv = paymentItemView({ kind: "invoice", number: "ZV-1", state: "paid", total_minor: 16610,
    lines: [{ description: "Nova plan", amount: 14900, quantity: 1 }, { description: "Extra location", amount: 7800, quantity: 2 }, { amount: -6090 }] });
  assert.equal(inv.what, "Invoice ZV-1");
  assert.equal(inv.label, "Paid");
  assert.deepEqual(inv.lines, ["Nova plan: $149.00", "Extra location × 2: $78.00", "Line: -$60.90"]);
  assert.equal(inv.amount, "$166.10");
  const x = paymentItemView({ kind: "extra_line", what: "Extra location: Bayside", state: "expired_nothing_added", total_minor: 1820, monthly_minor: 3900 });
  assert.equal(x.label, "Expired, nothing added");
  assert.deepEqual(x.lines, ["$39.00 a month once added"]);
  assert.equal(paymentItemView({ kind: "invoice", state: "open", lines: null }).what, "Invoice (draft)");
});

test("documents: our own documents' kinds read with the shared labels (BRD-4)", async () => {
  const { documentTitle } = await import("../src/lib/extraLines.js");
  assert.equal(documentTitle({ kind: "plan_change", ref: "PC 2026 0001" }), "Plan change confirmation PC 2026 0001");
  assert.equal(documentTitle({ kind: "receipt", ref: "RC 2026 0002" }), "Receipt RC 2026 0002");
  assert.equal(documentTitle({ kind: "x", ref: "Z" }), "Document Z");
});

test("the owner's line carries the quote it shows, sent back with the confirm (R3, review of #188)", async () => {
  const { refusalWords } = await import("../src/lib/extraLines.js");
  const v = ownerLineView({ line_id: "l1", stage: "waiting_for_payment", status: "previewed", amount_today_minor: 2768, quote_id: 1764700000, can_confirm: true }, {});
  assert.equal(v.quoteId, 1764700000);
  assert.equal(ownerLineView({ line_id: "l2", stage: "waiting_for_approval" }, {}).quoteId, null);
  assert.equal(refusalWords("QUOTE_CHANGED"), "The amount changed since this page loaded. Reload to see the new amount, then confirm. Nothing changed.");
  assert.equal(refusalWords("AUTO_DEBIT_OFF"), "Turn on automatic payment to add an extra. Nothing changed.");
});
