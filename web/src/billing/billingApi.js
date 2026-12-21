import { supabase } from "../supabase";
import { cardSummaryFrom } from "./payState.js";
import { autopayConsentText, consentHash } from "../../supabase/functions/_shared/paymentConsent.js";

// The owner's payments from inside the CRM (owner, 27 Nov 2026: "auto charge plus Pay now"): every call goes to the
// database's owner functions or the billing-api edge function, which check the caller is the business's owner. The
// screens never send an amount. With VITE_ONBOARDING_FAKE=1 (local preview and tests only) a stand in answers instead
// (fakeBillingApi.js), so a production build never contains it.

async function rpc(name, args) {
  const { data, error } = await supabase.rpc(name, args);
  if (error) throw Object.assign(new Error(/^[A-Z_]{3,40}$/.test(error.message ?? "") ? error.message : "Something went wrong. Please try again."), { code: error.message });
  return data;
}

async function billing(action, payload) {
  const { data, error } = await supabase.functions.invoke("billing-api", { body: { action, ...payload } });
  if (error) {
    const status = error.context?.status;
    let body = null;
    try { body = await error.context?.json(); } catch { /* not JSON */ }
    throw Object.assign(new Error(body?.error || "Something went wrong. Please try again."), { status, code: typeof body?.code === "string" ? body.code : undefined, words: typeof body?.error === "string" ? body.error : undefined,
      quote: body?.quote && typeof body.quote === "object" ? body.quote : undefined });
  }
  return data;
}

export const realBillingApi = {
  getSession: async () => (await supabase.auth.getSession()).data.session ?? null,
  onAuthChange: (fn) => { const { data } = supabase.auth.onAuthStateChange((_e, s) => fn(s)); return () => data.subscription.unsubscribe(); },
  overview: (businessId) => rpc("zella_billing_overview", { p_business_id: businessId }),
  invoices: (businessId) => rpc("zella_owner_invoices", { p_business_id: businessId }),
  // the saved card: { card: null } is "no card"; a missing answer, or one without card, is an error (review round 4)
  cardSummary: async (businessId) => cardSummaryFrom(await billing("card_summary", { business_id: businessId })),
  cardUpdateStart: (businessId, key) => billing("card_update_start", { business_id: businessId, idempotency_key: key }),
  invoiceStatus: async (invoiceId) => (await billing("invoice_pay_status", { invoice_id: invoiceId })).invoice,
  // every start carries the owner's agreement (consent: true and the sha256 of the words shown; owner, 27 Nov 2026)
  invoiceStart: async (invoiceId, opts = {}) => billing("invoice_pay_start", { invoice_id: invoiceId, consent: true, consent_hash: opts.consentHash,
    ...(typeof opts.autopay === "boolean" ? { autopay: opts.autopay } : {}),
    // an Auto pay change made with Pay now carries its own pop up's words agreed (D-329)
    ...(opts.autopayKey && typeof opts.autopay === "boolean" ? { autopay_key: opts.autopayKey, autopay_consent_hash: await consentHash(autopayConsentText(opts.autopay)) } : {}),
    addons: Array.isArray(opts.addons) ? opts.addons : [], ...(opts.submit ? { submit: true } : {}) }),
  invoiceReturn: (invoiceId) => billing("invoice_pay_return", { invoice_id: invoiceId }),
  packBuy: (businessId, packCode, key, opts = {}) => billing("pack_buy", { business_id: businessId, pack_code: packCode, idempotency_key: key, consent: true,
    consent_hash: opts.consentHash, ...(opts.invoiceId ? { invoice_id: opts.invoiceId } : {}) }),
  packStatus: (businessId, purchaseId) => billing("pack_status", { business_id: businessId, purchase_id: purchaseId }),
  packActStart: (businessId, purchaseId, opts = {}) => billing("pack_act_start", { business_id: businessId, purchase_id: purchaseId, consent: true, consent_hash: opts.consentHash }),
  // the packs on offer, priced by the server's catalogue (add ons on the Pay pages)
  addonCatalog: (businessId) => rpc("zella_owner_addon_catalog", { p_business_id: businessId }),
  // Auto pay (owner, 27 Nov 2026): the database answers what Stripe has (from its events) and checks the owner
  autopayStatus: (businessId) => rpc("zella_owner_autopay_status", { p_business_id: businessId }),
  // D-329: only through the consent pop up, whose words are autopayConsentText(on); the server rebuilds and records them
  autopaySet: async (businessId, on, key) => (await billing("autopay_set", { business_id: businessId, on, idempotency_key: key, consent: true,
    consent_hash: await consentHash(autopayConsentText(on)) })).autopay,
  autopayChangeWithConsent: async (businessId, { on, key }) => (await billing("autopay_set", { business_id: businessId, on, idempotency_key: key, consent: true,
    consent_hash: await consentHash(autopayConsentText(on)) })).autopay,
  // The Renew plan page (D-217, D-218; owner only, every rule in the database): what is open and offered, starting the
  // payment (codes only; the server prices the plan and each add-on and rebuilds the "I agree" words), and its status
  renewalCheckout: async (businessId) => (await billing("renewal_checkout", { business_id: businessId })).checkout,
  renewalStart: (businessId, { tier, interval, addons = [], key, consentHash }) => billing("renewal_checkout_start", { business_id: businessId, tier, interval,
    addons, idempotency_key: key, consent: true, consent_hash: consentHash }),
  // D-350: Stripe's exact total for an upgrade renewing early (null when the choice has no credit to price)
  renewalQuote: async (businessId, tier, interval) => (await billing("renewal_quote", { business_id: businessId, tier, interval })).quote ?? null,
  renewalStatus: async (businessId, checkoutId) => (await billing("renewal_checkout_status", { business_id: businessId, checkout_id: checkoutId })).renewal,
  // Stripe's real card fields and billing address come from stripeEmbedded.js (mountCardFields); the stand in brings its own
};

let chosen = null;
export async function getBillingApi() {
  if (chosen) return chosen;
  if (import.meta.env.VITE_ONBOARDING_FAKE === "1") {
    const { createFakeBillingApi } = await import("./fakeBillingApi.js");
    chosen = createFakeBillingApi({ scenario: new URLSearchParams(window.location.search).get("scenario") ?? "" });
  } else {
    chosen = realBillingApi;
  }
  return chosen;
}

export { invoiceAsPayment, packAnswer } from "./payState.js";
