// Self sign-up, step 8 Payment (ARCHITECTURE §10.21 step 8; D-329, D-323, D-321; sql/zella_signup_checkout.sql): the
// words, the server's quote on screen, the states, the decline words, and the wiring read from the source.
// node --test web/tests/selfSignupPay.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { AUTOPAY_WORDS, REFUND_PROMISE, decidePage, paymentState, quoteLines, signupError } from "../src/signup/signupModel.js";
import { autopayConsentText } from "../supabase/functions/_shared/paymentConsent.js";
import { confirmError, signupAppearance } from "../src/signup/signupStripe.js";
import { declineOf } from "../src/billing/declines.js";

const src = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), "utf8");
const pay = src("signup/SignupPay.jsx"), stripe = src("signup/signupStripe.js"), api = src("signup/signupApi.js"), app = src("signup/SignupApp.jsx");

test("the agreement is the owner's approved automatic payment words, the same text the server checks", () => {
  assert.equal(AUTOPAY_WORDS, "I agree to the Terms and Privacy Policy and authorize Zella Voice to charge my saved card for my plan on each renewal date, until I turn automatic payment off or cancel.");
  assert.equal(AUTOPAY_WORDS, autopayConsentText(true));
  assert.equal(REFUND_PROMISE, "No free trial. If Zella Voice can't approve your business, you get everything back, setup fee included.");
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
  assert.match(pay, /paymentState\(r\?\.signup\) === "paid"/);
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
  for (const code of ["REVIEW_STALE", "PAYMENTS_NOT_LIVE", "CONSENT_MISMATCH", "PLAN_CHANGED", "CHECKOUT_NOT_READY", "CHECKOUT_EXPIRED"]) {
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

test("the browser never sends an amount, only the key and the agreement's sha256", () => {
  assert.match(api, /billing\("signup_checkout_start", \{ idempotency_key: key, consent: true, consent_hash: consentHash \}\)/);
  const payPart = api.slice(api.indexOf("// Payment (§10.21 step 8)"));
  assert.ok(payPart.length > 100);
  assert.doesNotMatch(payPart.replace(/\/\/.*$/gm, ""), /amount|price_cents|total_minor|business_id/);
});

test("never a trial, automatic payment on and the refund promise on the page", () => {
  assert.doesNotMatch(pay, /trial_with_card|trial_end/);
  assert.match(pay, /\{REFUND_PROMISE\}/);
  assert.match(pay, /<Switch checked disabled aria-label="Automatic payment, on"/);
});

test("Stripe's form follows our tokens through the Appearance API", () => {
  const a = signupAppearance(null);
  assert.equal(a.variables.colorPrimary, "#FF4F2E");   // coral focus
  assert.equal(a.variables.colorText, "#0B0F1A");      // midnight
  assert.match(a.variables.fontFamily, /^Geist/);
  assert.ok(a.rules[".Input:focus"].borderColor);
});
