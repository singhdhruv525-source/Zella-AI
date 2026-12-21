// Self sign-up, step 8 Payment (ARCHITECTURE §10.21 step 8; D-329, D-323, D-321; sql/zella_signup_checkout.sql): the
// words, the server's quote on screen, the states, the decline words, and the wiring read from the source.
// node --test web/tests/selfSignupPay.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { AUTOPAY_WORDS, REFUND_PROMISE, decidePage, paymentState, quoteLines, signupError } from "../src/signup/signupModel.js";
import { autopayConsentText } from "../supabase/functions/_shared/paymentConsent.js";
import { confirmError, confirmResult, signupAppearance } from "../src/signup/signupStripe.js";
import { fieldAppearance } from "../src/billing/stripeEmbedded.js";
import { declineOf } from "../src/billing/declines.js";

const src = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), "utf8");
const pay = src("signup/SignupPay.jsx"), stripe = src("signup/signupStripe.js"), api = src("signup/signupApi.js"), app = src("signup/SignupApp.jsx");

test("the agreement is the owner's approved automatic payment words, the same text the server checks", () => {
  assert.equal(AUTOPAY_WORDS, "I agree to the Terms and Privacy Policy and authorize Zella Voice to charge my saved card for my plan on each renewal date, until I turn automatic payment off or cancel.");
  assert.equal(AUTOPAY_WORDS, autopayConsentText(true));
  // D-340: a card hold, charged only at approval; the same words as zella_signup_refund_promise() in sql/zella_signup_hold.sql
  assert.equal(REFUND_PROMISE, "No free trial. We hold this amount on your card and charge it only when Zella Voice approves your business. If we can't approve it, we release the hold and you aren't charged.");
  assert.ok(readFileSync(new URL("../../sql/zella_signup_hold.sql", import.meta.url), "utf8").includes(REFUND_PROMISE.replace("can't", "can''t").replace("aren't", "aren''t")), "the server's words");
  assert.match(pay, /\{AUTOPAY_WORDS\}/);
  assert.match(pay, /consentHash\(AUTOPAY_WORDS\)/);
});

test("the summary is the server's quote: plan, setup fee, each add-on, the total and the renewal", () => {
  const q = quoteLines({ tier: "nova", interval: "monthly", plan_minor: 49900, setup_minor: 34900, total_minor: 86300, renewal_minor: 51400,
    addons: [{ code: "extra_user", name: "Extra user", amount_minor: 1500 }] }, "Nova");
  assert.deepEqual(q.lines, [["Nova, monthly", "$499"], ["One time setup", "$349"], ["Extra user", "+$15/mo"]]);
  assert.equal(q.total, "$863");
  assert.equal(q.renewal, "$514/mo");
  const y = quoteLines({ tier: "core", interval: "yearly", plan_minor: 239000, setup_minor: 19900, total_minor: 258900, renewal_minor: 239000, addons: [] }, "Core");
  assert.equal(y.lines[0][0], "Core, yearly");
  assert.equal(y.renewal, "$2,390/yr");
  assert.equal(quoteLines(null), null);
  assert.equal(quoteLines({ total_minor: "x" }), null);
});

test("paid only when the server says paid", () => {
  assert.equal(paymentState({ payment: "paid" }), "paid");
  assert.equal(paymentState({ payment: "processing" }), "checking");
  assert.equal(paymentState({ payment: "open" }), "open");
  assert.equal(paymentState({ payment: "preparing" }), "open");
  assert.equal(paymentState({}), "not_started");
  assert.equal(paymentState(null), "not_started");
  // the page's own confirm only starts checking; paid comes from the server's answer
  assert.match(pay, /type === "confirmed"\) check\(\)/);
  const st = pay.slice(pay.indexOf("const st = paymentState(r?.signup);"), pay.indexOf("const st = paymentState(r?.signup);") + 400);
  assert.match(st, /st === "paid"/);
  // paid at Stripe without the agreement: held by the server, shown in words, never the checklist
  assert.equal(paymentState({ payment: "needs_review" }), "held");
  assert.match(st, /st === "held"\) \{ setProblem\(\{ title: "Your payment needs a quick check", body: signupError\("PAYMENT_HELD"\) \}\); setPhase\("held"\); return; \}/);
  assert.match(signupError(new Error("PAYMENT_HELD")), /don't pay again/);
});

test("the payment step opens for a reviewed signup and stays there until paid", () => {
  const reviewed = { available: true, application: { status: "reviewed" }, next: "payment" };
  assert.deepEqual(decidePage("pay", { signedIn: true, status: reviewed }), { page: "pay" });
  assert.equal(decidePage("review", { signedIn: true, status: reviewed }).page, "review");
  const paid = { available: true, application: { status: "paid" }, next: "wait" };
  assert.deepEqual(decidePage("pay", { signedIn: true, status: paid }), { page: "pay" });
  assert.match(app, /case "pay": return <SignupPay/);
});

test("a declined card says so in words, and an unknown result never invites a second payment", () => {
  const d = declineOf(confirmError({ code: "paymentFailed", paymentFailed: { declineCode: "insufficient_funds" } }));
  assert.equal(d.kind, "declined");
  assert.match(d.body, /You weren't charged/);
  assert.equal(declineOf(confirmError({ code: "payment_intent_authentication_failure" })).kind, "bank_failed");
  assert.equal(declineOf(confirmError({ type: "api_connection_error" })).kind, "unknown");
  assert.match(declineOf(confirmError(null)).body, /don't pay again/);
  assert.equal(confirmError({ type: "validation_error", message: "Your card number is incomplete." }).code, "LOCAL_CHECK");
  for (const code of ["REVIEW_STALE", "PAYMENTS_NOT_LIVE", "CONSENT_MISMATCH", "PLAN_CHANGED", "PRICE_CHANGED", "CHECKOUT_NOT_READY", "CHECKOUT_EXPIRED"]) {
    const words = signupError(new Error(code));
    assert.match(words, /You weren't charged|Wait a minute/, code);
    assert.doesNotMatch(words, /[A-Z]{2,}_[A-Z]/, code);
  }
  assert.match(pay, /Try again/);
});

test("card details never reach Zella Voice: Stripe's own frames, brand only, last 4 only from the server", () => {
  assert.match(stripe, /createPaymentElement/);
  assert.match(stripe, /createExpressCheckoutElement/);
  assert.match(stripe, /loadStripeJs/);   // from js.stripe.com only, never bundled
  assert.doesNotMatch(stripe + pay, /\bcardNumber\b|exp_month|\.number\b/);
  assert.match(pay, /card\?\.last4/);     // the server's card summary after payment
  assert.doesNotMatch(pay, /localStorage|sessionStorage|console\./);
  assert.doesNotMatch(stripe, /localStorage|sessionStorage|console\./);
});

test("the form opens with the server's total and no agreement; the agreement goes at Pay, before Stripe's confirm", () => {
  assert.match(api, /billing\("signup_checkout_start", \{ idempotency_key: key, expected_total_minor: shownTotal \}\)/);
  assert.match(api, /billing\("signup_checkout_agree", \{ consent: true, consent_hash: consentHash, expected_total_minor: shownTotal \}\)/);
  const payPart = api.slice(api.indexOf("// Payment (§10.21 step 8)"));
  assert.ok(payPart.length > 100);
  assert.doesNotMatch(payPart.replace(/\/\/.*$/gm, ""), /amount|price_cents|business_id|plan_minor|setup_minor/);
  // the total sent is the server's own preview total, never one the page worked out
  assert.match(pay, /signupPayStart\(key\.current, Number\(q\.total_minor\)\)/);
  // Pay (or a wallet) records the approved words first; a refusal stops Stripe's confirm
  assert.match(pay, /beforeConfirm: async \(\) => \{\n\s+if \(!agreedNow\.current\) throw/);
  assert.match(pay, /await signupPayAgree\(await consentHash\(AUTOPAY_WORDS\), shown\.current\)/);
  const confirmFn = stripe.slice(stripe.indexOf("const confirm = async"), stripe.indexOf("express.mount"));
  assert.ok(confirmFn.indexOf("beforeConfirm") < confirmFn.indexOf("loadActions"), "the agreement before Stripe's confirm");
  // a wallet's sheet opens only once I agree is ticked
  assert.match(stripe, /express\.on\("click", \(event\) => \{\n\s+if \(canPay && !canPay\(\)\) \{ onEvent\?\.\(\{ type: "blocked" \}\); return; \}\n\s+event\?\.resolve\?\.\(\);/);
});

test("the total shows on arrival, from the server's read only preview, then the form for that total", () => {
  assert.match(api, /export const signupPayPreview = \(\) => rpc\("zella_signup_checkout_preview"\)/);
  const openFn = pay.slice(pay.indexOf("const open = useCallback("), pay.indexOf("const open = useCallback(") + 500);
  assert.ok(openFn.indexOf("signupPayPreview()") > 0 && openFn.indexOf("signupPayPreview()") < openFn.indexOf("signupPayStart("));
  assert.match(pay, /setTimeout\(\(\) => \(returned \? check\(\) : open\(\)\), 0\)/);
});

test("a price that moved: the new total in words, the agreement given again, a new form, nothing paid", () => {
  const branch = pay.slice(pay.indexOf("priceMoved.current = (q) =>"), pay.indexOf("priceMoved.current = (q) =>") + 500);
  assert.match(branch, /Your total today is now \$\{now\}/);
  assert.match(branch, /You weren't charged/);
  assert.match(branch, /setAgreed\(false\)/);
  assert.match(branch, /open\(q \?\? undefined\)/);
  assert.match(pay, /if \(e\.error\.code === "PRICE_CHANGED"\) \{ priceMoved\.current\?\.\(e\.error\.quote\); return; \}/);
  assert.match(api, /quote: body\?\.quote && typeof body\.quote === "object" \? body\.quote : null/);
});

test("the layout: one Payment card (picture left, wallets and card fields right, then Automatic payment with I agree), the summary with Pay on the right", () => {
  const body = pay.slice(pay.indexOf("const q = quoteLines(quote, planName);"));
  const at = (needle) => { const i = body.indexOf(needle); assert.ok(i > 0, needle); return i; };
  const folded = at("<SummaryFolded q={q} />");
  const picture = at("<CardPicture name={name}");
  const express = at("<div ref={expressSlot} />");
  const stripeForm = at("ref={paymentSlot}");
  const auto = at(">Automatic payment</h3>");
  const agree = at('id="autopay-consent"');
  const summary = at("<Summary q={q} action={payButton(false)} />");
  const sticky = at("{payButton(true)}");
  assert.ok(folded < picture && picture < express && express < stripeForm && stripeForm < auto && auto < agree && agree < summary && summary < sticky);
  assert.match(body, /md:grid-cols-\[300px_minmax\(0,1fr\)\]/);      // the picture's fixed column on the left
  assert.match(body, /lg:grid-cols-\[minmax\(0,1fr\)_22rem\]/);       // the summary column
  assert.match(body, /Back to review/);
  assert.doesNotMatch(body, /border-dashed|FieldDescription/);          // no stray dashed boxes, no helper under the name
  // Pay waits for the agreement and Stripe's complete form, and says why
  assert.match(pay, /const canPay = phase === "ready" && complete && agreed;/);
  assert.match(pay, /Tick I agree to authorize\./);   // D-340: a hold, Authorize
});

test("never a trial, automatic payment on and the refund promise on the page", () => {
  assert.doesNotMatch(pay, /trial_with_card|trial_end/);
  assert.match(pay, /\{REFUND_PROMISE\}/);
  assert.match(pay, /<Switch checked disabled aria-label="Automatic payment, on"/);
});

test("Stripe's form follows our tokens through the Appearance API", () => {
  const a = signupAppearance(null);
  assert.equal(a.variables.colorPrimary, "#0B0F1A");   // midnight primary, as the existing Checkout (coral is never text)
  assert.equal(a.variables.colorText, "#0B0F1A");      // midnight
  assert.match(a.variables.fontFamily, /^Geist/);
  assert.ok(a.rules[".Input:focus"].borderColor);
});

// CodeAnt on #922, round 2
test("after the last check the page stops checking: words and Check again, never a second payment", () => {
  assert.match(pay, /setPhase\("unconfirmed"\)/, "the checks running out move the page out of checking");
  assert.match(pay, /phase === "unconfirmed" \? <Button[^>]*onClick=\{check\}/, "Check again asks the server again");
  assert.doesNotMatch(pay, /phase === "unconfirmed"[^\n]*onClick=\{tryAgain\}/, "never a new checkout while a payment may be on its way");
});
test("Stripe's slots are never display none: the skeleton sits over them", () => {
  assert.doesNotMatch(pay, /hidden=\{phase === "opening"\}/);
  assert.doesNotMatch(pay, /"tw:hidden" : "tw:grid tw:gap-3"/);
  assert.match(pay, /aria-busy=\{phase === "opening" \|\| undefined\}/);
  assert.match(pay, /tw:absolute tw:inset-0/);
});
test("Pay stays focusable when it can't pay yet (aria-disabled, as in GlassCheckout) and says why", () => {
  assert.match(pay, /aria-disabled=\{!canPay && !busy \? "true" : undefined\}/);
  assert.match(pay, /disabled=\{busy\}/);
  assert.match(pay, /if \(!canPay\) \{ setNudge\(true\); return; \}/);
});

// CodeAnt on #922, round 3
test("only a confirm that says success is a success; anything else is not taken as paid", () => {
  assert.equal(confirmResult({ type: "success" }), "success");
  assert.equal(confirmError({ code: "paymentFailed", paymentFailed: { declineCode: "x" } }).code, "DECLINED");
  for (const r of [undefined, null, {}, { type: "pending" }, { type: "something_new" }, { type: "error", error: null }]) {
    let code;
    try { confirmResult(r); code = "success"; } catch (e) { code = e.code; }
    assert.notEqual(code, "success", `${JSON.stringify(r)} is not a success`);
  }
  try { confirmResult({ type: "something_new" }); } catch (e) { assert.equal(e.code, "UNKNOWN_OUTCOME", "an unknown answer is unconfirmed, never paid"); }
  assert.doesNotMatch(stripe, /if \(r\?\.type === "error"\) throw confirmError/, "no success by default");
});
test("Stripe's form uses the same Appearance base as the existing Checkout, never coral for its primary", () => {
  const a = signupAppearance(null), base = fieldAppearance(null);
  assert.equal(a.variables.colorPrimary, base.variables.colorPrimary);
  assert.doesNotMatch(stripe, /colorPrimary: v\("--zella-live"/);
  assert.match(stripe, /fieldAppearance\(root\)/, "built on the shared helper");
});

test("D-340: the page holds the card (Authorize), and only the server's word moves it on", async () => {
  assert.equal(paymentState({ payment: "held" }), "authorized");
  assert.equal(paymentState({ payment: "released" }), "released");
  assert.equal(paymentState({ payment: "needs_review" }), "held", "a payment needing a check is still its own state");
  assert.match(pay, /`Authorize \$\{q\.total\}`/);
  assert.match(pay, /Held today/);
  assert.match(pay, /Card held\. Thank you\./);
  assert.match(pay, /if \(st === "paid" \|\| st === "authorized"\)/);
  assert.match(pay, /The earlier hold ended/);
  assert.doesNotMatch(pay, /`Pay \$\{q\.total\}`/);
});

test("D-340: the quick Teach Ava step is the top questions, one to three, each with its answer", async () => {
  const m = await import("../src/signup/signupModel.js");
  assert.equal(m.TOP_QUESTIONS.key, "top_questions");
  assert.equal(m.TOP_QUESTIONS.max, 3);
  assert.equal(m.TOP_QUESTIONS.both, true);
  assert.equal(m.quickDone({ top_questions: { confirmed: true } }), true);
  assert.equal(m.quickDone({ services: { confirmed: true } }), false);
  assert.equal(m.teachSummary(m.TOP_QUESTIONS, { items: [{ question: "Do you fix heaters?", answer: "Yes" }] }), "1 question");
  const teach = readFileSync(new URL("../src/signup/SignupTeach.jsx", import.meta.url), "utf8");
  assert.match(teach, /export function TeachCardsPanel/);
  assert.match(teach, /useTeach\(\[TOP_QUESTIONS\], stored\)/);
  assert.match(teach, /useTeach\(TEACH, teachSeed\(status, saved\), onSaved\)/);
  const ck = readFileSync(new URL("../src/signup/SignupChecklist.jsx", import.meta.url), "utf8");
  assert.match(ck, /<TeachCardsPanel status=\{status\}/);
});
