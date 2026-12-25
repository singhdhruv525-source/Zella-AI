// Paying from inside the CRM (owner decision, 27 Nov 2026: "auto charge plus Pay now"): the new state paths of the glass
// checkout, the invoice and pack answers, the card's issuer as plain text, and the billing stand in's rules. Local and
// pure: nothing loads Stripe or calls a server.
//   cd web && node --test tests/crmPayments.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync as readSrc } from "node:fs";
import { ERROR_WORDS, cardWords, failureKind, fromServer, reduce } from "../src/billing/checkoutMachine.js";
import { invoiceAsPayment, packAnswer } from "../src/billing/payState.js";
import { createFakeBillingApi, FAKE_BUSINESS } from "../src/billing/fakeBillingApi.js";
import { consentHash, consentText } from "../supabase/functions/_shared/paymentConsent.js";

// the owner's agreement as the page sends it: the sha256 of the words for these figures
const agree = async (f) => ({ consentHash: await consentHash(consentText(f)) });
const PLAN = (today, extra = {}) => agree({ kind: "plan", todayMinor: today, autopay: true, renewalMinor: 24900, ...extra });
const PACK = (price) => agree({ kind: "pack", todayMinor: price });

const DASH = /[—–]|[A-Za-z]-[A-Za-z]/;
const OPEN = "00000000-0000-4000-8000-0000000000e2", PAID = "00000000-0000-4000-8000-0000000000e1";

test("an invoice is paid on screen only when OUR record says paid", () => {
  assert.equal(fromServer(invoiceAsPayment({ status: "paid" })).state, "confirmed");
  assert.equal(fromServer(invoiceAsPayment({ status: "open", payable: true })).state, "idle");
  assert.equal(fromServer(invoiceAsPayment({ status: "open", payable: false })).state, "off", "payments off: no Pay now");
  assert.equal(fromServer(invoiceAsPayment({ status: "void", payable: false })).state, "off");
  assert.equal(fromServer(invoiceAsPayment({ status: "open", payable: "true" })).state, "off", "only a real true");
  assert.equal(fromServer(invoiceAsPayment(null)).state, "off");
});

test("a pack: granted is the only confirmed; a failure the owner can finish stops the wait with its kind", () => {
  assert.equal(fromServer(packAnswer({ status: "granted" }).payment).state, "confirmed");
  assert.equal(fromServer(packAnswer({ status: "pending" }).payment).state, "confirming");
  assert.equal(packAnswer({ status: "failed", can_act: true, failure_reason: "authentication_required" }).stopped, "needs_action");
  assert.equal(packAnswer({ status: "failed", can_act: true, failure_reason: "card_declined" }).stopped, "card_declined");
  assert.equal(packAnswer({ status: "failed", can_act: false, failure_reason: "refused" }).stopped, "no_card");
  assert.equal(packAnswer({ status: "failed", can_act: true }).payment.status, "waiting", "never confirmed");
});

test("STOPPED ends a confirming wait with an error kind, never with paid; an action starts over", () => {
  let s = { state: "confirming", attempt: 3 };
  s = reduce(s, { type: "STOPPED", kind: "needs_action" });
  assert.deepEqual(s, { state: "error", kind: "needs_action" });
  assert.equal(reduce(s, { type: "PAY" }).state, "submitting", "Confirm with your bank starts the same flow again");
  assert.equal(reduce({ state: "confirmed" }, { type: "STOPPED", kind: "no_card" }).state, "confirmed");
  assert.deepEqual(reduce({ state: "pending" }, { type: "STOPPED", kind: "nonsense" }), { state: "error", kind: "server" });
  for (const st of ["idle", "submitting", "loading", "ready", "confirming", "pending", "error"]) assert.notEqual(reduce({ state: st }, { type: "STOPPED", kind: "card_declined" }).state, "confirmed");
});

test("the server's refusals map to kinds, with its own words kept for a plain refusal", () => {
  assert.equal(failureKind({ code: "NOT_FOUND" }), "not_found");
  assert.equal(failureKind({ code: "NOT_PAYABLE" }), "not_payable");
  assert.equal(failureKind({ code: "NO_CUSTOMER" }), "no_card");
  assert.equal(failureKind({ code: "NO_SAVED_CARD" }), "no_card");
  assert.equal(failureKind({ code: "NO_ACTIVE_PLAN" }), "refused");
  const s = reduce({ state: "submitting" }, { type: "FAIL", kind: "refused", words: "Packs can be bought once your plan is active." });
  assert.deepEqual(s, { state: "error", kind: "refused", words: "Packs can be bought once your plan is active." });
  for (const k of ["needs_action", "card_declined", "no_card", "not_payable", "not_found", "refused"]) {
    assert.ok(ERROR_WORDS[k]?.label && ERROR_WORDS[k]?.body, k);
    for (const t of [ERROR_WORDS[k].label, ERROR_WORDS[k].body, ERROR_WORDS[k].action].filter(Boolean)) assert.ok(!DASH.test(t), t);
  }
});

test("the card's issuing bank: shown only as the server passed it on, plain text, trimmed and capped; nothing when null", () => {
  assert.deepEqual(cardWords({ brand: "visa", last4: "4242", issuer: "  Test Bank " }), { brand: "Visa", last4: "4242", issuer: "Test Bank" });
  assert.deepEqual(cardWords({ brand: "visa", last4: "4242", issuer: null }), { brand: "Visa", last4: "4242" });
  assert.deepEqual(cardWords({ brand: "visa", last4: "4242" }), { brand: "Visa", last4: "4242" });
  assert.equal(cardWords({ brand: "visa", last4: "4242", issuer: "B".repeat(90) }).issuer.length, 40);
  // text, never markup: the string stays as it is (React escapes it on screen) and control characters go
  assert.equal(cardWords({ brand: "visa", last4: "4242", issuer: "<img src=x onerror=alert(1)>\u0000Bank" }).issuer, "<img src=x onerror=alert(1)>Bank");
  assert.equal(cardWords({ brand: "visa", last4: "4242", issuer: 42 }).issuer, undefined);
});

test("stand in: owner only, Pay now confirms only on the server's later look, a paid invoice is refused", async () => {
  const api = createFakeBillingApi({ scenario: "", delay: 0 });
  await assert.rejects(api.invoices("someone-else"), (e) => e.code === "NOT_ALLOWED");
  const list = await api.invoices(FAKE_BUSINESS);
  assert.deepEqual(list.map((i) => [i.number, i.status, i.payable]), [["ZV-0042", "open", true], ["ZV-0031", "paid", false]]);
  await assert.rejects(api.invoiceStart(PAID), (e) => e.code === "ALREADY_PAID");
  await assert.rejects(api.invoiceStatus("00000000-0000-4000-8000-00000000ffff"), (e) => e.code === "NOT_FOUND");
  const a = await api.invoiceStart(OPEN, await PLAN(24900)), b = await api.invoiceStart(OPEN, await PLAN(24900));
  assert.equal(a.client_secret, b.client_secret, "a double start: the same intent");
  assert.equal(a.amount_minor, 24900);
  assert.equal((await api.invoiceReturn(OPEN)).invoice.status, "open", "nothing happened yet");
  let done = false;
  const doc = { createElement: () => ({ setAttribute() {}, classList: { remove() {} }, textContent: "" }) };
  const slot = () => ({ ownerDocument: doc, replaceChildren() {} });
  const slots = { number: slot(), expiry: slot(), cvc: slot() };
  const events = [];
  const h = await api.mountPayment(slots, { clientSecret: a.client_secret, invoiceId: OPEN, onEvent: (e) => events.push(e), onComplete: () => { done = true; } });
  await assert.rejects(h.submit(), (e) => e.code === "LOCAL_CHECK", "nothing to pay with before the fields are complete");
  await h.demo();
  // the events Stripe's fields would send: the brand while typing, the card turned over for the security code, then the preview
  assert.ok(events.some((e) => e.type === "change" && e.field === "number" && e.brand === "visa"));
  assert.ok(events.some((e) => e.type === "focus" && e.field === "cvc"));
  assert.deepEqual(events.at(-1), { type: "preview", card: { brand: "visa", last4: "4242", exp: "12/28" } });
  assert.ok(!JSON.stringify(events).match(/\d{5,}|4242 4242/), "no event ever carries more than the last 4");
  await h.submit();
  assert.ok(done);
  assert.deepEqual(await api.invoiceStart(OPEN, await PLAN(24900)), { status: "processing" }, "Stripe has it: no second form");
  assert.equal((await api.invoiceReturn(OPEN)).invoice.status, "open", "the first look after paying: not yet");
  const paid = await api.invoiceReturn(OPEN);
  assert.equal(paid.invoice.status, "paid");
  assert.deepEqual(paid.card, { brand: "visa", last4: "4242", issuer: "Test Bank" });
  await assert.rejects(api.invoiceStart(OPEN), (e) => e.code === "ALREADY_PAID", "never paid twice");
});

test("stand in: a pack the bank wants to confirm is finished on the same intent; no card and payments off refuse", async () => {
  const api = createFakeBillingApi({ scenario: "packauth", delay: 0 });
  const r1 = await api.packBuy(FAKE_BUSINESS, "minutes_100", "pack-key-0001", await PACK(2900)), r2 = await api.packBuy(FAKE_BUSINESS, "minutes_100", "pack-key-0001", await PACK(2900));
  assert.equal(r1.purchase_id, r2.purchase_id, "the same key: the same purchase");
  assert.equal((await api.packStatus(FAKE_BUSINESS, r1.purchase_id)).purchase.status, "pending");
  const failed = (await api.packStatus(FAKE_BUSINESS, r1.purchase_id)).purchase;
  assert.equal(packAnswer(failed).stopped, "needs_action");
  const act = await api.packActStart(FAKE_BUSINESS, r1.purchase_id, await PACK(2900));
  assert.equal(act.amount_minor, 2900);
  await api.packStatus(FAKE_BUSINESS, r1.purchase_id);
  const done = await api.packStatus(FAKE_BUSINESS, r1.purchase_id);
  assert.equal(done.purchase.status, "granted");
  await assert.rejects(api.packActStart(FAKE_BUSINESS, r1.purchase_id), (e) => e.code === "ALREADY_PAID");
  const none = createFakeBillingApi({ scenario: "nocard", delay: 0 });
  await assert.rejects(none.packBuy(FAKE_BUSINESS, "minutes_100", "pack-key-0002", await PACK(2900)), (e) => failureKind(e) === "no_card");
  await assert.rejects(none.cardUpdateStart(FAKE_BUSINESS, "card-key-0001"), (e) => failureKind(e) === "no_card");
  assert.equal(await none.cardSummary(FAKE_BUSINESS), null);
  // the saved card as card_summary answers it: brand, last four and the end date, nothing else (D-379)
  assert.deepEqual(await api.cardSummary(FAKE_BUSINESS), { brand: "visa", last4: "4242", exp_month: 12, exp_year: 2028 });
  const off = createFakeBillingApi({ scenario: "off", delay: 0 });
  assert.ok((await off.invoices(FAKE_BUSINESS)).every((i) => i.payable === false));
  await assert.rejects(off.packBuy(FAKE_BUSINESS, "minutes_100", "pack-key-0003", await PACK(2900)), (e) => e.code === "PAYMENTS_NOT_LIVE");
});

test("billing emails: Pay now opens the invoice's own page when the data names it, else the business's Payments page", async () => {
  const { renderEmail } = await import("../src/emails/businessEmails.js");
  const inv = "11111111-2222-4333-8444-555555555555", biz = "00000000-0000-4000-8000-0000000000b1";
  assert.ok(renderEmail("D1", { invoiceId: inv, businessId: biz }).html.includes(`/pay/invoice/${inv}`));
  const byBiz = renderEmail("D1", { businessId: biz }).html;
  assert.ok(byBiz.includes(`/pay?business=${biz}`) && !byBiz.includes("/settings/billing"), "Update card goes to the Payments page too");
  assert.ok(!renderEmail("D1", { invoiceId: "<script>", businessId: "x" }).html.includes("<script>"), "only real ids make it into a link");
});

test("Auto pay words: say only what will happen, no promise of an email, no dashes", async () => {
  const { autopayWords } = await import("../src/billing/payState.js");
  const held = autopayWords(false), live = autopayWords(true, "your saved card");
  assert.equal(held.onText, "We'll charge this card on each renewal date.");
  assert.equal(held.offText, "You'll pay each bill yourself.");
  assert.doesNotMatch(held.offText, /email/i, "no promise of an email");
  assert.equal(live.offText, "You'll pay each bill yourself.");
  assert.equal(live.onText, "We'll charge your saved card on each renewal date.");
  for (const w of [held.onText, held.offText, live.offText]) assert.doesNotMatch(w, DASH);
});

test("stand in Auto pay: owner only, on by default, a double submit changes nothing, Stripe's event (when it lands) changes it, no card refuses on", async () => {
  // Stripe's event lands only when the test says so (review round 4): no reliance on elapsed time
  const landing = [];
  const schedule = (fn) => { landing.push(fn); };
  const land = () => { while (landing.length) landing.shift()(); };
  const api = createFakeBillingApi({ delay: 0, schedule });
  assert.equal((await api.autopayStatus(FAKE_BUSINESS)).on, true);
  await assert.rejects(api.autopaySet("00000000-0000-4000-8000-00000000ffff", false, "autopay-key-1"), { code: "NOT_ALLOWED" });
  const a = await api.autopaySet(FAKE_BUSINESS, false, "autopay-key-1");
  assert.deepEqual([a.on, a.desired, a.pending], [true, false, true], "still on until Stripe's event");
  const b = await api.autopaySet(FAKE_BUSINESS, false, "autopay-key-1");
  assert.deepEqual([b.on, b.pending, landing.length], [true, true, 1], "the duplicate changes nothing and schedules nothing more");
  land();
  const c = await api.autopayStatus(FAKE_BUSINESS);
  assert.deepEqual([c.on, c.pending, c.days_until_due], [false, false, 3]);
  const nocard = createFakeBillingApi({ scenario: "nocard", delay: 0, schedule });
  await nocard.autopaySet(FAKE_BUSINESS, false, "autopay-key-2");
  land();
  await assert.rejects(nocard.autopaySet(FAKE_BUSINESS, true, "autopay-key-3"), { code: "NO_SAVED_CARD" });
  await assert.rejects(api.autopaySet(FAKE_BUSINESS, "yes", "autopay-key-4"), { code: "INVALID_INPUT" });
});

test("the old /pay addresses redirect into the CRM's own payment pages, keeping only the stand in scenario and the card flag", async () => {
  const { payRedirect } = await import("../src/billing/payRedirect.js");
  assert.equal(payRedirect(`/pay/invoice/${OPEN}`, ""), `/app/settings/billing/pay/${OPEN}`);
  assert.equal(payRedirect(`/pay/invoice/${OPEN}/`, "?scenario=paid&x=1"), `/app/settings/billing/pay/${OPEN}?scenario=paid`);
  // the business goes through the redirect (an owner of several opens the right workspace; the server still checks the owner)
  assert.equal(payRedirect("/pay", `?business=${FAKE_BUSINESS}&card=updated`), `/app/settings/billing/invoices?card=updated&business=${FAKE_BUSINESS}`);
  assert.equal(payRedirect(`/pay/invoice/${OPEN}`, `?business=${FAKE_BUSINESS}`), `/app/settings/billing/pay/${OPEN}?business=${FAKE_BUSINESS}`);
  assert.equal(payRedirect(`/pay/invoice/${OPEN}`, "?business=not-a-business"), `/app/settings/billing/pay/${OPEN}`, "only a real business id");
  // a malformed escape: the invoices page, never a page stuck loading (review)
  assert.equal(payRedirect("/pay/invoice/%E0%A4%A", ""), "/app/settings/billing/invoices");
  assert.equal(payRedirect("/pay/invoice/a%2Fb", ""), "/app/settings/billing/pay/a%2Fb", "an odd id stays one path part (the page refuses it)");
});

// D-137, D-138 and D-218 (owner, 5 Dec 2026; wording, owner, 8 Dec 2026): with Auto pay off the next period can be paid
// from 7 days before the renewal date (the D-218 early checkout, "Pay for next month"), and service pauses on the renewal
// date if it is unpaid. No screen may say "5 days after it's due" or "due 3 days after renewal" (architecture v2, G-05).
// #702 ships only with or after that checkout, so this is never shown before paying early works.
test("Auto pay off words: pay early from 7 days before; unpaid on the renewal date, the AI receptionist and automations pause (D-137, D-138, D-218; owner's wording, 8 Dec)", async () => {
  const { autopayOffRule, nextPaymentLine } = await import("../src/billing/payState.js");
  const TAIL = " If it isn't paid by your renewal date, your AI receptionist and automations pause until it is. While they're paused, calls go to your own phone.";
  assert.equal(autopayOffRule("monthly"), `You can pay for your next month from 7 days before your renewal date.${TAIL}`, "the owner's words");
  assert.equal(autopayOffRule("yearly"), `You can pay for your next year from 7 days before your renewal date.${TAIL}`, "true for a yearly plan");
  for (const unknown of [undefined, null, "weekly"]) {
    assert.equal(autopayOffRule(unknown), `You can pay for your plan from 7 days before your renewal date.${TAIL}`, `${unknown}: no period claimed`);
  }
  const rule = autopayOffRule("monthly");
  assert.doesNotMatch(rule, /5 days|after it's due|stops/);
  assert.doesNotMatch(rule, /email/i, "no promise of an email while billing emails are held");
  assert.doesNotMatch(rule, DASH);
  const off = nextPaymentLine({ amount: "$249.00", date: "Jan 5, 2027", apKnown: true, apOn: false });
  assert.equal(off, "Next payment: $249.00. Auto pay is off, so pay it by your renewal date.", "the date is said once, in the lead");
  assert.equal(nextPaymentLine({ amount: "$249.00", date: "Jan 5, 2027", apKnown: true, apOn: true }), "Next payment: $249.00 on Jan 5, 2027. Auto pay is on.");
  assert.equal(nextPaymentLine({ amount: "$249.00", date: "Jan 5, 2027", apKnown: false }), "Next payment: $249.00 on Jan 5, 2027.", "not known: amount and date only");
  for (const w of [off]) assert.doesNotMatch(w, DASH);
  // CodeAnt on #702 (payState.js:28): past due (the server's subscription status), the renewal date has gone by, so no
  // "Next payment" line, no deadline and no passed date, whatever Auto pay says; the lead or the alert says what to do (UX-1)
  for (const ap of [{ apKnown: true, apOn: false }, { apKnown: true, apOn: true }, { apKnown: false }]) {
    assert.equal(nextPaymentLine({ amount: "$249.00", date: "Nov 30, 2026", ...ap, pastDue: true }), null, `past due, ${JSON.stringify(ap)}`);
  }
});

test("the Payments panel tells the Next payment line when the subscription is past due (server status, never the date)", async () => {
  const { readFileSync } = await import("node:fs");
  const src = readFileSync(new URL("../src/billing/PaymentsPanel.jsx", import.meta.url), "utf8");
  assert.match(src, /nextPaymentLine\(\{[^}]*pastDue: sub\?\.status === "past_due"/);
});

test("the Payments panel shows the D-137 rule, never a due date the page adds days to, nor the old 5 day pause", async () => {
  const { readFileSync } = await import("node:fs");
  const src = readFileSync(new URL("../src/billing/PaymentsPanel.jsx", import.meta.url), "utf8");
  assert.doesNotMatch(src, /5 days after it's due/);
  assert.doesNotMatch(src, /days_until_due/, "the page never computes a due date from Stripe's days_until_due");
  assert.doesNotMatch(src, /Your next invoice is due/);
  assert.match(src, /autopayOffRule\(overview\?\.plan\?\.billing_interval\)/, "the Auto pay off dialog states the rule for the plan's own period");
  assert.match(src, /autopayOffView\(\{[^}]*interval: overview\?\.plan\?\.billing_interval \}\)/, "the ahead line names the same period as the dialog");
});

// Main's ruling on #702 (5 Dec 2026; designer, owner-reviewer and UX writer must-fix lists): "paused" comes only from the
// server's payment stop (zella_payment_stop_state, NN-6, UX-1), never from the browser clock; it is an alert, not the
// lead; "pay it" only when a payable bill is listed; a bill not issued yet is never asked for. Lead's review of #702:
// the alert shows for EVERY server stop reason, and wherever the receptionist is paused, calls go to the business's own
// phone (D-76).
const CALLS = "Calls go to your own phone.";
test("paused alert: one per server stop reason, each saying where calls go (lead's review of #702, D-76, NN-11)", async () => {
  const { stopAlert } = await import("../src/billing/payState.js");
  const at = "2026-11-30T00:00:00Z";
  // Auto pay off, renewal date passed unpaid (D-137)
  assert.equal(stopAlert({ paused: true, since: at, reason: "renewal_unpaid" }, { hasOpenBill: true }),
    `Your bill wasn't paid by your renewal date, so your AI receptionist and automations are paused. ${CALLS} Pay the bill under Invoices to turn them back on.`);
  assert.equal(stopAlert({ paused: true, since: at, reason: "renewal_unpaid" }, { hasOpenBill: false }),
    `Your bill wasn't paid by your renewal date, so your AI receptionist and automations are paused. ${CALLS} Your bill will appear under Invoices shortly.`, "no listed bill: never 'pay'");
  // Auto pay on, the charge failed (D-142): past_due, and older rows' paused_nonpayment
  for (const reason of ["past_due", "paused_nonpayment"]) {
    assert.equal(stopAlert({ paused: true, since: at, reason }, { hasOpenBill: true }),
      `Your payment didn't go through, so your AI receptionist and automations are paused. ${CALLS} Pay the bill or update your card to turn them back on.`, reason);
    assert.equal(stopAlert({ paused: true, since: at, reason }, { hasOpenBill: false }),
      `Your payment didn't go through, so your AI receptionist and automations are paused. ${CALLS} Your bill will appear under Invoices shortly.`, `${reason}, no listed bill`);
  }
  // an older backend without a reason: paused, but no claim about why (never "didn't go through" when nothing was charged)
  assert.equal(stopAlert({ paused: true, since: at }, { hasOpenBill: true }),
    `Your AI receptionist and automations are paused until your plan bill is paid. ${CALLS} Pay the bill under Invoices to turn them back on.`);
  // not paused, or not known: no alert
  for (const stop of [{ paused: false, since: null, reason: null }, null, undefined]) assert.equal(stopAlert(stop, { hasOpenBill: true }), null);
  // the no fallback number words ("Calls aren't being answered") never show: the server doesn't say there's none (glossary)
  for (const reason of ["renewal_unpaid", "past_due", "paused_nonpayment", undefined]) {
    const w = stopAlert({ paused: true, since: at, reason }, { hasOpenBill: true });
    assert.match(w, /Calls go to your own phone\./); assert.doesNotMatch(w, /aren't being answered|isn't answering/); assert.doesNotMatch(w, DASH);
  }
});

test("Auto pay off view: paused only when the server says so; 'past due' only from the server's status; never 'pay' without a listed bill (NN-6, UX-1, UX-10)", async () => {
  const { autopayOffView, stopAlert } = await import("../src/billing/payState.js");
  const now = Date.parse("2027-01-06T12:00:00Z"), passed = "2027-01-05T12:00:00Z", ahead = "2027-01-09T12:00:00Z";
  const paused = { paused: true, since: passed, reason: "renewal_unpaid" };
  for (const hasOpenBill of [true, false]) {
    assert.deepEqual(autopayOffView({ stop: paused, status: "active", periodEnd: passed, now, hasOpenBill }),
      { kind: "paused", alert: stopAlert(paused, { hasOpenBill }), text: null });
  }
  // paused for a failed charge with Auto pay since turned off: still the paused alert, with the server's reason
  const failed = { paused: true, since: passed, reason: "past_due" };
  assert.deepEqual(autopayOffView({ stop: failed, status: "past_due", periodEnd: ahead, now, hasOpenBill: true }),
    { kind: "paused", alert: stopAlert(failed, { hasOpenBill: true }), text: null });
  // the browser's date alone never says paused: the stop not in force, or not known
  for (const stop of [{ paused: false, since: null, reason: null }, null]) {
    assert.deepEqual(autopayOffView({ stop, status: "active", periodEnd: passed, now, hasOpenBill: true }),
      { kind: "passed", alert: null, text: "Your renewal date has passed and your bill isn't paid yet. Pay it under Invoices to keep your AI receptionist and automations on." });
  }
  assert.equal(autopayOffView({ stop: { paused: false }, status: "active", periodEnd: passed, now, hasOpenBill: false }).text,
    "Your renewal date has passed. Your new bill will appear under Invoices shortly. Nothing is paused.");
  assert.equal(autopayOffView({ stop: null, status: "active", periodEnd: passed, now, hasOpenBill: false }).text,
    "Your renewal date has passed. Your new bill will appear under Invoices shortly.", "stop not known: no claim either way");
  // ahead of the renewal date
  assert.deepEqual(autopayOffView({ stop: null, status: "active", periodEnd: ahead, now, hasOpenBill: true }),
    { kind: "ahead", alert: null, text: "Pay your bill by then to keep your AI receptionist and automations on." });
  assert.deepEqual(autopayOffView({ stop: null, status: "active", periodEnd: ahead, now, hasOpenBill: false, interval: "monthly" }),
    { kind: "ahead", alert: null, text: "You can pay for your next month from 7 days before then." }, "not issued yet: in step with the dialog (owner, 8 Dec)");
  assert.equal(autopayOffView({ stop: null, status: "active", periodEnd: ahead, now, hasOpenBill: false, interval: "yearly" }).text,
    "You can pay for your next year from 7 days before then.");
  assert.equal(autopayOffView({ stop: null, status: "active", periodEnd: ahead, now, hasOpenBill: false }).text,
    "You can pay for your plan from 7 days before then.", "period not known: none claimed");
  // past due (the server's subscription status, lead's review): the same words whatever the browser's date says, and
  // they replace the lead (no "renews on" a date that may have passed)
  for (const periodEnd of [ahead, passed, "not a date"]) {
    assert.deepEqual(autopayOffView({ stop: null, status: "past_due", periodEnd, now, hasOpenBill: true }),
      { kind: "pastdue", alert: null, text: "Your bill is past due. Pay it under Invoices to keep your AI receptionist and automations on." }, periodEnd);
    assert.deepEqual(autopayOffView({ stop: { paused: false }, status: "past_due", periodEnd, now, hasOpenBill: false }),
      { kind: "pastdue", alert: null, text: "Your bill is past due. It will appear under Invoices shortly." }, `${periodEnd}: no listed bill, never 'pay'`);
  }
  assert.deepEqual(autopayOffView({ stop: paused, status: "active", periodEnd: "not a date", now, hasOpenBill: true }).kind, "paused", "the server's answer wins over an unreadable date");
  assert.deepEqual(autopayOffView({ stop: null, status: "active", periodEnd: "not a date", now, hasOpenBill: true }), { kind: "none", alert: null, text: null });
});

test("stand in: the unpaid renewal's open bill is the NEW period (Nov 30 to Dec 30), Auto pay off, subscription not past due (lead's review of #702)", async () => {
  const api = createFakeBillingApi({ scenario: "renewalunpaid", delay: 0 });
  const [overview, invoices, autopay] = await Promise.all([api.overview(FAKE_BUSINESS), api.invoices(FAKE_BUSINESS), api.autopayStatus(FAKE_BUSINESS)]);
  assert.equal(autopay.on, false);
  assert.equal(overview.subscription.status, "active");
  assert.equal(overview.subscription.current_period_end, "2026-11-30T00:00:00.000Z", "only a paid plan bill moves the period (zella_payment_stop_renewal.sql)");
  const open = invoices.filter((i) => i.payable);
  assert.equal(open.length, 1);
  assert.deepEqual([open[0].period_start, open[0].period_end], ["2026-11-30T00:00:00.000Z", "2026-12-30T00:00:00.000Z"]);
  // the other scenarios keep their data
  const base = (await createFakeBillingApi({ scenario: "", delay: 0 }).invoices(FAKE_BUSINESS)).find((i) => i.payable);
  assert.deepEqual([base.period_start, base.period_end], ["2026-11-20T00:00:00.000Z", "2026-11-30T00:00:00.000Z"]);
});

test("the Payments panel reads the server's stop and shows one alert: paused, or a failed card charge only with Auto pay on (owner MUST 3)", async () => {
  const { readFileSync } = await import("node:fs");
  const src = readFileSync(new URL("../src/billing/PaymentsPanel.jsx", import.meta.url), "utf8");
  const wiring = readFileSync(new URL("../src/settings/BillingPanels.jsx", import.meta.url), "utf8");
  assert.match(wiring, /loadStop=\{\(\) => loadPaymentStop\(supabase, w\.id\)\}/, "zella_payment_stop_state, the one stop answer (#683)");
  // read after the payments, through the queued reader, where a throw is a failed read: 'not known', never 'not paused'
  assert.match(src, /readStop\(loadStop, showStop\)/, "a failed read is 'not known', never 'not paused'");
  assert.doesNotMatch(src, /autopayOffLead|now: Date\.now\(\) \}\)\.stopped/);
  assert.match(src, /className="zpay-alert is-danger" role="status"/, "paused: the alert pattern, danger tone");
  assert.match(src, /Your card payment didn't go through\. Pay the bill below, or update your card\./);
  assert.match(src, /past_due" && !paused && !\(apKnown && !apOn\)/, "nothing was charged with Auto pay off: no 'payment didn't go through'");
  assert.match(src, /const paused = stopAlert\(stop, \{ hasOpenBill: openInvoices\.length > 0, billListed: bill === "listed" \|\| bill === "uncollectible", billUncollectible: bill === "uncollectible" \}\)/, "the paused alert for every server reason, Auto pay on, off or not known (lead's review)");
  // CodeAnt review chat on #702: "Pay ... below" only when Pay now is there; otherwise the failed charge, said once
  assert.match(src, /bill === "payable" \? \(apOn\s*\? "Your card payment didn't go through\. Pay the bill below, or update your card\."/);
  assert.match(src, /: apOn \? "Your card payment didn't go through\." : "A payment didn't go through\."/);
  assert.doesNotMatch(src, /offView\.alert/, "one paused alert, not one per Auto pay state");
  // paused for any reason, Auto pay on or off: the lead keeps the fact, never "renews on" a passed date or "We'll charge"
  // the card that just failed (only a paid plan bill moves the period end, sql/zella_payment_stop_renewal.sql; NN-11)
  assert.match(src, /: paused \? <>Your renewal date was <strong>\{renews\}<\/strong>\.<\/>/);
  assert.ok(src.indexOf(": paused ? <>Your renewal date was") < src.indexOf(": apOn ? <>Your plan renews on"), "paused is decided before the Auto pay words");
  assert.match(src, /Keep Auto pay on/); assert.match(src, /Turn Auto pay off/); assert.match(src, /Keep Auto pay off/); assert.match(src, /Turn Auto pay on/);
  assert.doesNotMatch(src, />Cancel</, "a billing switch's dialog never says Cancel (reads as cancelling the plan)");
});

// CodeAnt review chat on #702 (5 Dec 2026), finding 1: a paid plan near or past its renewal (renewal_due, set by the
// business clock in the 3 days before; older paused_nonpayment rows) still has its renewal date. Only a plan with no
// confirmed payment yet (trial, pending) reads "appears here once your first payment is confirmed" (UX-1, NN-11).
test("the renewal date shows for every paid plan status, renewal_due and paused_nonpayment included", async () => {
  const { hasRenewalDate } = await import("../src/billing/payState.js");
  // grace_period: the old daily policy job's step after 7 days past due, still unpaid; the server stops it as past_due
  // (R12a), so a paused panel keeps its renewal date (CodeAnt on #702)
  for (const status of ["active", "past_due", "renewal_due", "paused_nonpayment", "grace_period"]) assert.equal(hasRenewalDate({ status, current_period_end: "2026-11-30T00:00:00Z" }), true, status);
  for (const status of ["trial", "pending_payment", "cancelled", "expired", undefined]) assert.equal(hasRenewalDate({ status, current_period_end: "2026-11-30T00:00:00Z" }), false, String(status));
  assert.equal(hasRenewalDate({ status: "active", current_period_end: null }), false, "no date, nothing to show");
  assert.equal(hasRenewalDate(null), false);
});

// Finding 2: past due (the server's subscription status) and not paused, whatever Auto pay says: never "renews on" a date
// that has gone by, never "We'll charge" the card that just failed. The renewal date was <date> once it has gone by;
// a bill past due inside the period keeps "Your plan renews on <date>." with no promise of a charge (NN-11, UX-1).
test("past due, not paused: the lead never says 'renews on' a passed date or 'We'll charge'", async () => {
  const { pastDueLead } = await import("../src/billing/payState.js");
  const now = Date.parse("2026-12-05T12:00:00Z");
  assert.equal(pastDueLead({ periodEnd: "2026-11-30T00:00:00Z", now }), "was");
  assert.equal(pastDueLead({ periodEnd: "2026-12-30T00:00:00Z", now }), "renews");
  assert.equal(pastDueLead({ periodEnd: "not a date", now }), "none");
  const { readFileSync } = await import("node:fs");
  const src = readFileSync(new URL("../src/billing/PaymentsPanel.jsx", import.meta.url), "utf8");
  assert.match(src, /hasRenewalDate\(sub\)/, "the panel asks the one rule for the date");
  assert.match(src, /sub\?\.status === "past_due" && !\(apKnown && !apOn\)/, "past due with Auto pay on or not known gets its own lead before the 'We'll charge' one");
});

// CodeAnt review chat on #702 (at d3f2a5d6): a bill can be LISTED under Invoices but not payable here (payable is false
// while payments aren't live, zella_stripe_owner_pay.sql). Then the words never say it "will appear" (it's there) and
// never ask to pay it here (no Pay now): the sentence about the bill is left out (UX-1, UX-10). No new words.
test("a listed bill that can't be paid here: never 'will appear' and never 'pay' (CodeAnt review chat)", async () => {
  const { stopAlert, autopayOffView, openBillState } = await import("../src/billing/payState.js");
  assert.equal(openBillState([{ status: "open", amount_due_minor: 23900, payable: true }]), "payable");
  assert.equal(openBillState([{ status: "payment_failed", amount_due_minor: 23900, payable: false }]), "listed");
  assert.equal(openBillState([{ status: "open", amount_due_minor: 0, payable: false }, { status: "paid", amount_due_minor: 0 }]), "none");
  assert.equal(openBillState([]), "none");
  const at = "2026-11-30T00:00:00Z", opts = { hasOpenBill: false, billListed: true };
  assert.equal(stopAlert({ paused: true, since: at, reason: "renewal_unpaid" }, opts),
    `Your bill wasn't paid by your renewal date, so your AI receptionist and automations are paused. ${CALLS}`);
  assert.equal(stopAlert({ paused: true, since: at, reason: "past_due" }, opts),
    `Your payment didn't go through, so your AI receptionist and automations are paused. ${CALLS}`);
  assert.equal(stopAlert({ paused: true, since: at }, opts), `Your AI receptionist and automations are paused until your plan bill is paid. ${CALLS}`);
  const now = Date.parse("2027-01-06T12:00:00Z"), passed = "2027-01-05T12:00:00Z", ahead = "2027-01-09T12:00:00Z";
  assert.equal(autopayOffView({ stop: null, status: "past_due", periodEnd: passed, now, ...opts }).text, "Your bill is past due.");
  assert.equal(autopayOffView({ stop: { paused: false }, status: "active", periodEnd: passed, now, ...opts }).text, "Your renewal date has passed and your bill isn't paid yet.");
  assert.equal(autopayOffView({ stop: null, status: "active", periodEnd: ahead, now, ...opts }).text, null, "ahead: only 'Your plan renews on <date>.'");
  for (const w of [stopAlert({ paused: true, since: at, reason: "renewal_unpaid" }, opts), autopayOffView({ stop: null, status: "past_due", periodEnd: passed, now, ...opts }).text]) {
    assert.doesNotMatch(w, /appear under Invoices|Pay (it|the bill)/);
  }
  const { readFileSync } = await import("node:fs");
  const src = readFileSync(new URL("../src/billing/PaymentsPanel.jsx", import.meta.url), "utf8");
  assert.match(src, /billListed: bill === "listed"/, "the panel tells both the alert and the Auto pay off words");
});

// Lead's check on the listed-bill fix: every paused alert an owner can reach while payments are live gives a next step
// (pay the listed bill, or where the bill will appear). The "listed" bill without a next step exists only while
// payments_live is off (payable needs zella_payments_live(), zella_stripe_owner_pay.sql).
test("paused alert: a next step in every state an owner reaches while payments are live", async () => {
  const { stopAlert, openBillState } = await import("../src/billing/payState.js");
  const live = [[{ status: "open", amount_due_minor: 23900, payable: true }], [{ status: "payment_failed", amount_due_minor: 23900, payable: true }], [], [{ status: "paid", amount_due_minor: 0, payable: false }],
    [{ status: "uncollectible", amount_due_minor: 23900, payable: false }]];   // CodeAnt round 12: never payable, support is the next step
  for (const invoices of live) {
    const bill = openBillState(invoices);
    assert.notEqual(bill, "listed", "with payments live, an open bill with an amount due is payable");
    for (const reason of ["renewal_unpaid", "past_due", "paused_nonpayment", undefined]) {
      const w = stopAlert({ paused: true, since: "2026-11-30T00:00:00Z", reason }, { hasOpenBill: bill === "payable", billListed: bill === "listed" || bill === "uncollectible", billUncollectible: bill === "uncollectible" });
      assert.match(w, /(Pay the bill|appear under Invoices|Contact Zella Voice support)/, `${reason} with ${bill}: a next step`);
    }
  }
});

// CodeAnt on #702 (6 Dec, P2, PaymentsPanel.jsx refreshStop): a read asked for while another is in flight was dropped, so
// the read after an Auto pay change could be lost behind a timer's read that started before the change. Now it is
// queued: one more read follows the one in flight, and the older answer (asked before the newer request) is never shown.
test("payment stop refresh: a read asked for during another is queued; the older answer is dropped, never shown", async () => {
  const { stopReader } = await import("../src/billing/payState.js");
  const pending = []; const shown = []; const busy = [];
  const load = () => new Promise((resolve, reject) => pending.push({ resolve, reject }));
  const refresh = stopReader(load, { onResult: (next) => shown.push(next), onBusy: (b) => busy.push(b) });
  const tick = () => new Promise((r) => setTimeout(r, 0));
  const paused = { paused: true }, clear = { paused: false };
  const first = refresh();                    // the timer's read
  refresh(); refresh();                       // an Auto pay change, then focus, while it is in flight
  assert.equal(pending.length, 1, "one read at a time");
  pending[0].resolve(clear); await tick();
  assert.deepEqual(shown, [], "the answer asked before the newer request is never shown");
  assert.equal(pending.length, 2, "the queued requests become exactly one more read");
  pending[1].resolve(paused); await first;
  assert.deepEqual(shown, [paused], "the newer read's answer is shown");
  assert.deepEqual(busy, [true, false], "busy for the whole run");
  const again = refresh();                    // nothing in flight: a read at once
  assert.equal(pending.length, 3);
  pending[2].reject(new Error("offline")); await again;
  assert.deepEqual(shown, [paused, null], "a failed read hands on null (refreshedStop keeps the last answer, stale)");
  const { readFileSync } = await import("node:fs");
  const src = readFileSync(new URL("../src/billing/PaymentsPanel.jsx", import.meta.url), "utf8");
  assert.match(src, /stopReader\(/, "the panel reads the stop through the queued reader");
  assert.doesNotMatch(src, /stopReading\.current\) return/, "a read asked for during another is never dropped");
});

// CodeAnt round 5 on #702 (PaymentsPanel.jsx:38): the server's stop is read again while the panel is open (focus, a
// visible tab every minute, after an Auto pay change). A read that fails keeps the last answer and marks it stale; it
// never turns "paused" into "not paused" (UX-1, NN-6).
const src0 = () => readSrc(new URL("../src/billing/PaymentsPanel.jsx", import.meta.url), "utf8");
test("payment stop refresh: a new answer replaces the old; a failed read keeps the last answer, marked stale", async () => {
  const { refreshedStop } = await import("../src/billing/payState.js");
  const paused = { paused: true, since: "2026-11-30T00:00:00Z", reason: "renewal_unpaid" }, clear = { paused: false, since: null, reason: null };
  assert.deepEqual(refreshedStop(clear, paused), { stop: paused, stale: false }, "the renewal passed unpaid while the panel was open");
  assert.deepEqual(refreshedStop(paused, clear), { stop: clear, stale: false }, "paid in another tab");
  assert.deepEqual(refreshedStop(paused, null), { stop: paused, stale: true }, "a failed read keeps paused");
  // a failed first read is said, with Try again, never swallowed (Impeccable Design Review on #702, PaymentsPanel.jsx:40):
  // nothing is claimed (stop stays null), but the panel says it couldn't check
  assert.deepEqual(refreshedStop(null, null), { stop: null, stale: true }, "never known stays not known, and the failed check is said");
  // #682's loadPaymentStop answers a failed read with { unknown: true } (reviewer, 9 Dec 2026): the same as a failed read
  // here, so the last answer is kept and marked stale (the panel's "may be out of date" line and Try again), never "not
  // paused"; never known stays not known, and the alert claims nothing from it
  assert.deepEqual(refreshedStop(paused, { unknown: true }), { stop: paused, stale: true }, "an unknown read keeps paused, stale");
  assert.deepEqual(refreshedStop(clear, { unknown: true }), { stop: clear, stale: true }, "an unknown read keeps not paused, stale");
  assert.deepEqual(refreshedStop(null, { unknown: true }), { stop: null, stale: true }, "never known stays not known, the failed check said");
  const { stopAlert } = await import("../src/billing/payState.js");
  assert.equal(stopAlert({ unknown: true }, { hasOpenBill: true }), null, "an unknown answer claims no pause");
  assert.match(src0(), /const staleLine = stopStale \? /, "the stale line (may be out of date, Try again) follows stale");
  const { readFileSync } = await import("node:fs");
  const src = readFileSync(new URL("../src/billing/PaymentsPanel.jsx", import.meta.url), "utf8");
  assert.match(src, /addEventListener\("visibilitychange", onVisible\)/);
  assert.match(src, /addEventListener\("focus", onVisible\)/);
  assert.match(src, /setInterval\(\(\) => \{ if \(document\.visibilityState === "visible"\) refreshStop\(\); \}, STOP_REFRESH_MS\)/);
  assert.match(src, /const STOP_REFRESH_MS = 60_000;/);
  assert.match(src, /finally \{ setApBusy\(false\); refreshStop\(\); \}/, "after an Auto pay change, the stop is read again");
  // the UX writer's words (5 Dec 2026, item 13): stale data carries a warning (UX-1)
  assert.ok(src.includes("We couldn't check just now whether your AI receptionist and automations are paused{stop ? \", so this may be out of date.\" : \".\"}"));
  // DESIGN_SYSTEM.md (writing, Buttons): one name per action, "Try again" for a failed load or step, "Trying again…" while it
  // works (writing, Buttons and working states); designer's recheck of #702
  assert.match(src, /\{stopBusy \? "Trying again…" : "Try again"\}/);
  // the same action on the same panel has the same name: Auto pay's failed lookups say Try again too (UX writer)
  assert.doesNotMatch(src, />Check again</);
  // the stale line sits right under the paused alert it qualifies; with no alert, under the lead (designer's recheck)
  assert.match(src, /\{paused && <p className="zpay-alert is-danger" role="status"><Icon name="warning" size="sm" \/> \{paused\}<\/p>\}\s*\{paused && staleLine\}/);
  assert.match(src, /\{!paused && \(staleLine \?\? checkingLine\)\}\s*<div className="zpay-autopay">/);
});

// CodeAnt round 12 on #702 (payState.js:46): zella_owner_invoices lists uncollectible bills (the "Unpaid" chip) and never
// makes them payable. With an amount due, that bill is listed: never "will appear" (it's there), never "pay" here (UX-1).
test("an uncollectible bill with an amount due is listed, never 'will appear'", async () => {
  const { openBillState, stopAlert } = await import("../src/billing/payState.js");
  assert.equal(openBillState([{ status: "uncollectible", amount_due_minor: 23900, payable: false }]), "uncollectible");
  assert.equal(openBillState([{ status: "uncollectible", amount_due_minor: 0, payable: false }]), "none", "nothing due: nothing listed to pay");
  assert.equal(openBillState([{ status: "uncollectible", amount_due_minor: 23900, payable: false }, { status: "open", amount_due_minor: 23900, payable: true }]), "payable", "a payable bill wins");
  assert.equal(openBillState([{ status: "uncollectible", amount_due_minor: 23900, payable: false }, { status: "open", amount_due_minor: 23900, payable: false }]), "listed", "payments not live");
  const w = stopAlert({ paused: true, since: "2026-11-30T00:00:00Z", reason: "renewal_unpaid" }, { hasOpenBill: false, billListed: true });
  assert.doesNotMatch(w, /appear under Invoices|Pay the bill/);
  // the owner's own words (D-202; CodeAnt on #702): support works it through, with no promise that support takes the
  // payment or turns anything back on; Pay to resume for such a bill comes with D-220's payments PR
  const SUPPORT = "This bill can't be paid here. Contact Zella Voice support and we'll sort it out with you.";
  for (const reason of ["renewal_unpaid", "past_due", "paused_nonpayment", undefined]) {
    const u = stopAlert({ paused: true, since: "2026-11-30T00:00:00Z", reason }, { hasOpenBill: false, billListed: true, billUncollectible: true });
    assert.ok(u.endsWith(`Calls go to your own phone. ${SUPPORT}`), `${reason}: ${u}`);
    assert.doesNotMatch(u, /support to pay|back on\.$/, reason);
  }
  const { readFileSync } = await import("node:fs");
  const src = readFileSync(new URL("../src/billing/PaymentsPanel.jsx", import.meta.url), "utf8");
  assert.match(src, /billListed: bill === "listed" \|\| bill === "uncollectible"/);
});

// CodeAnt on #702 (PaymentsPanel.jsx:40): the stop is optional status, so a slow or hanging read of it never holds the
// panel on Loading: invoices and Pay now load on their own, and the stop is read after, through the queued reader. A
// failed first read says the check failed (with Try again) without "may be out of date", as nothing was shown yet
test("payment stop: never awaited with the payments, read after them; a failed first read is said", () => {
  const p = src0();
  const all = p.slice(p.indexOf("const fetchAll"), p.indexOf(".then(([", p.indexOf("const fetchAll")));
  assert.doesNotMatch(all, /loadStop/, "the stop isn't in the payments' Promise.all");
  assert.match(p, /fetchAll\(\)\.then\(\(d\) => \{ if \(alive\) \{ setData\(d\); refreshStop\(\); \} \}\)/, "read once the payments are shown");
  assert.match(p, /function load\(\) \{ setStopStale\(false\); setData\(\{ status: "loading" \}\); fetchAll\(\)\.then\(\(d\) => \{ setData\(d\); refreshStop\(\); \}\); \}/);
  assert.match(p, /are paused\{stop \? ", so this may be out of date\." : "\."\}/, "with no answer yet it doesn't say out of date");
});

// Reviewer P3 on #702 (67e69557): while the first stop read is out (payments shown, no answer yet) the panel says it is
// checking, in a neutral status line, until the answer (or a failed read's line) replaces it
test("payment stop: a neutral checking line until the first answer", () => {
  const p = src0();
  assert.match(p, /const checkingLine = loadStop && stop === null && !stopStale \? <p className="zpay-checking" role="status">Checking whether your AI receptionist and automations are paused…<\/p> : null;/);
  assert.match(p, /\{!paused && \(staleLine \?\? checkingLine\)\}/);
});

// reviewer P2 on #702 (3f2a9a91): before the SQL is applied the state function isn't installed; loadPaymentStop (#682)
// answers "not paused", so once answered the panel shows neither the out of date line nor the checking line
test("payment stop not installed yet: answered, no stale or checking line", async () => {
  const { loadPaymentStop } = await import("../src/paymentStop.js");
  const { refreshedStop } = await import("../src/billing/payState.js");
  for (const code of ["PGRST202", "42883"]) {
    const next = await loadPaymentStop({ rpc: async () => ({ data: null, error: { code, message: "not found" } }) }, "b");
    const r = refreshedStop(null, next);
    assert.equal(r.stale, false, `${code}: no "couldn't check" line`);
    assert.notEqual(r.stop, null, `${code}: answered, so no checking line (it shows only while stop is null)`);
    assert.equal(r.stop.paused, false);
  }
});
