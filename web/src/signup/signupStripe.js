// Stripe's Express Checkout (Apple Pay, Google Pay) and Payment Element on the self sign-up's Payment step (ARCHITECTURE
// §10.21 step 8; owner approved mock-ups, D-333), on the Checkout Session billing-api made (ui_mode custom; Stripe's
// docs, read through the Stripe connector on 21 Dec 2026: "Build a payment page with multiple Elements").
//
// Stripe.js is loaded once from js.stripe.com only (billing/stripeEmbedded.js loadStripeJs), never bundled. Card details
// are typed only into Stripe's own frames, which this page can't read (NN-9). What the page learns comes only from
// Stripe: the Payment Element's change event (the card brand once known, whether the form is complete), and the result
// of confirm. The client secret stays in memory: never in the address bar, storage, logs or error reports.
// OUR server decides the payment: a successful confirm only starts "checking", and paid comes from Stripe's verified
// first invoice (sql/zella_signup_checkout.sql), never from this page.
import { checkKeyMode, fieldAppearance, loadStripeJs } from "../billing/stripeEmbedded.js";

const fail = (code, message, extra = {}) => Object.assign(new Error(message), { code, ...extra });

// Stripe's Appearance API from our tokens: the same base as the existing Checkout (billing/stripeEmbedded.js
// fieldAppearance: midnight primary; coral is never for text), with sign-up's Geist font and control radius. Stripe's
// frames can't read our CSS, so the values are passed in.
export function signupAppearance(root = globalThis.document?.documentElement) {
  const css = root ? getComputedStyle(root) : null;
  const v = (name, fallback) => (css?.getPropertyValue(name).trim() || fallback);
  const base = fieldAppearance(root);
  return {
    ...base,
    variables: { ...base.variables, fontFamily: "Geist, system-ui, sans-serif", borderRadius: v("--zella-radius-control", "10px"), spacingUnit: "4px" },
    rules: { ".Input:focus": { borderColor: base.variables.colorPrimary, boxShadow: `0 0 0 3px ${v("--zella-primary-ring", "rgba(11,15,26,0.18)")}` } },
  };
}
export const STRIPE_FONTS = [{ cssSrc: "https://fonts.googleapis.com/css2?family=Geist:wght@400;500;600&display=swap" }];

// a confirm error in our contract (billing/declines.js declineOf): the bank's definite decline, the bank's check
// failing, or unknown (never guess that it failed)
export function confirmError(error) {
  if (error?.code === "paymentFailed" || error?.type === "card_error") {
    const dc = error?.paymentFailed?.declineCode ?? error?.decline_code;
    return fail("DECLINED", "The payment didn't go through.", { decline_code: typeof dc === "string" ? dc : undefined, stripe_type: "card_error" });
  }
  if (error?.code === "payment_intent_authentication_failure") return fail("BANK_FAILED", "Your bank didn't confirm the payment.");
  if (error?.type === "validation_error") return fail("LOCAL_CHECK", typeof error.message === "string" ? error.message.slice(0, 200) : "Check the card details.");
  return fail("UNKNOWN_OUTCOME", "We couldn't tell whether the payment went through.");
}

// Stripe's confirm answer: only type "success" is a success (as the existing Checkout path requires). An error is ours to
// read; anything else, including an unknown type, is an unknown outcome: the page checks with our server and never
// treats it as paid.
export function confirmResult(r) {
  if (r?.type === "success") return "success";
  if (r?.type === "error" && r.error) throw confirmError(r.error);
  throw fail("UNKNOWN_OUTCOME", "We couldn't tell whether the payment went through.");
}

// slots: { express, payment } DOM nodes. onEvent: { type: "brand", brand } | { type: "complete", complete } |
// { type: "wallets", available } | { type: "confirming" } | { type: "confirmed" } | { type: "failed", error }.
// Returns { destroy, submit } (submit confirms the card form; a wallet confirms through its own button).
// canPay(): whether the page lets a payment start now (the agreement ticked); a wallet's sheet doesn't open otherwise.
// beforeConfirm(): the server records the agreement (and checks the price) before Stripe's confirm; when it refuses,
// nothing is sent to Stripe and the refusal comes back as { type: "failed", error } with error.stage "agree".
export async function mountSignupPayment(slots, { clientSecret, publishableKey, livemode, onEvent, returnUrl, canPay, beforeConfirm }) {
  checkKeyMode(publishableKey, livemode);
  const Stripe = await loadStripeJs();
  let checkout, express, payment;
  try {
    const stripe = Stripe(publishableKey);
    const init = typeof stripe.initCheckoutElementsSdk === "function" ? stripe.initCheckoutElementsSdk.bind(stripe) : stripe.initCheckout.bind(stripe);
    checkout = await init({ clientSecret, elementsOptions: { appearance: signupAppearance(), fonts: STRIPE_FONTS } });
    express = checkout.createExpressCheckoutElement({ buttonHeight: 48, paymentMethods: { applePay: "auto", googlePay: "auto" } });
    // cards only (Apple Pay and Google Pay carry a card): the session allows card alone (sql/zella_signup_checkout.sql),
    // because the approved autopay words (D-329, word for word) say "saved card", so no bank account is offered
    payment = checkout.createPaymentElement({ layout: { type: "tabs", defaultCollapsed: false }, paymentMethodOrder: ["card"] });
  } catch {
    throw fail("STRIPE_JS", "Stripe's form couldn't start");   // never pass Stripe's own error text on: it can carry ids
  }
  let busy = false;
  const confirm = async (opts) => {
    if (busy) return;
    busy = true;
    onEvent?.({ type: "confirming" });
    try {
      try { await beforeConfirm?.(); } catch (e) { throw Object.assign(e instanceof Error ? e : new Error("AGREE"), { stage: "agree" }); }
      const loaded = await checkout.loadActions();
      if (loaded?.type !== "success") throw fail("LOCAL_CHECK", "Stripe's form isn't ready. Please try again.");
      const r = await loaded.actions.confirm({ redirect: "if_required", returnUrl, ...opts });
      confirmResult(r);
      onEvent?.({ type: "confirmed" });
    } catch (e) {
      onEvent?.({ type: "failed", error: e?.stage === "agree" || e?.code ? e : confirmError(null) });
    } finally {
      busy = false;
    }
  };
  express.mount(slots.express);
  express.on("ready", (e) => onEvent?.({ type: "wallets", available: Boolean(e?.availablePaymentMethods && Object.values(e.availablePaymentMethods).some(Boolean)) }));
  // a wallet's sheet opens only once the agreement is ticked (an unresolved click keeps it closed)
  express.on("click", (event) => {
    if (canPay && !canPay()) { onEvent?.({ type: "blocked" }); return; }
    event?.resolve?.();
  });
  express.on("confirm", (event) => confirm({ expressCheckoutConfirmEvent: event }));
  payment.mount(slots.payment);
  payment.on("change", (e) => {
    const brand = typeof e?.value?.brand === "string" ? e.value.brand : typeof e?.brand === "string" ? e.brand : null;
    onEvent?.({ type: "brand", brand });
    onEvent?.({ type: "complete", complete: e?.complete === true });
  });
  return {
    destroy: () => { for (const el of [express, payment]) { try { el.destroy(); } catch { /* gone */ } } },
    submit: () => confirm({}),
  };
}
