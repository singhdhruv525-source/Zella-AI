// Development and tests only: a stand in for billing-api's renewal answers, so the built Renew plan page can be shown
// and screenshotted without a server (/dev/mockups/renew-built?s=<scenario>). Never in a production bundle (dev/).
// The figures are price list v11's shape (Core $239 or $2,390 a year, Nova $499 or $4,990, Apex $1,099 or $10,990);
// the dates are examples.

const PLANS = [
  { tier: "core", name: "Core", monthly_minor: 23900, yearly_minor: 239000 },
  { tier: "nova", name: "Nova", monthly_minor: 49900, yearly_minor: 499000 },
  { tier: "apex", name: "Apex", monthly_minor: 109900, yearly_minor: 1099000 },
];
const A = (code, name, plan) => ({ code, name, kind: "service", included: plan === 0, monthly_minor: plan || null });
const ADDONS = {
  core: [A("call_recordings", "Call recordings", 1900), A("call_intelligence", "Call intelligence", 2500), A("facebook_instagram_leads", "Facebook and Instagram leads", 3900),
    A("website_google_leads", "Website and Google leads", 1900), A("extra_phone_number", "Extra phone number", 1500), A("extra_user", "Extra user", 1500), A("follow_up_plus_pack", "Follow up Plus", 1900)],
  nova: [A("call_recordings", "Call recordings", 0), A("call_intelligence", "Call intelligence", 2500), A("facebook_instagram_leads", "Facebook and Instagram leads", 3900),
    A("website_google_leads", "Website and Google leads", 0), A("extra_phone_number", "Extra phone number", 1500), A("extra_user", "Extra user", 1500),
    A("extra_location", "Extra location", 3900), A("custom_brand_voice", "Custom brand voice", 3900), A("follow_up_plus_pack", "Follow up Plus", 0)],
  apex: [A("call_recordings", "Call recordings", 0), A("call_intelligence", "Call intelligence", 0), A("facebook_instagram_leads", "Facebook and Instagram leads", 0),
    A("website_google_leads", "Website and Google leads", 0), A("extra_phone_number", "Extra phone number", 1500), A("extra_location", "Extra location", 3900),
    A("custom_brand_voice", "Custom brand voice", 3900), A("follow_up_plus_pack", "Follow up Plus", 0)],
  custom: [A("call_recordings", "Call recordings", 0), A("call_intelligence", "Call intelligence", 0), A("extra_phone_number", "Extra phone number", 1500), A("extra_location", "Extra location", 2000)],
};
const PACKS = [
  { code: "minutes_250", resource: "minutes", quantity: 250, price_cents: 7000, currency: "usd" },
  { code: "texts_1000", resource: "texts", quantity: 1000, price_cents: 3400, currency: "usd" },
];

const OPEN = { open: true, kind: "renew_early", renews_at: "2026-12-27T17:00:00Z", period_start: "2026-12-27T17:00:00Z", current: { tier: "nova", interval: "monthly" },
  plans: PLANS, addons: ADDONS, addons_for_sale: true, payments_live: true };

export const RENEW_SCENARIOS = {
  renew: OPEN,
  custom: { ...OPEN, current: { tier: "custom", interval: "monthly" }, plans: [{ tier: "custom", name: "Custom", agreed: true, monthly_minor: 320000, yearly_minor: null }, ...PLANS] },
  paused: { open: true, kind: "resume", reason: "renewal_unpaid", since: "2026-12-12T17:00:00Z", period_start: "2026-12-21T17:00:00Z", current: { tier: "nova", interval: "monthly" },
    plans: PLANS, addons: ADDONS, addons_for_sale: true, payments_live: true },
  bill: { open: true, kind: "resume", pay_invoice: "00000000-0000-4000-8000-000000000001", reason: "payment_failed", since: "2026-12-12T17:00:00Z" },
  autopay: { open: false, why: "autopay_on", renews_at: "2026-12-27T17:00:00Z", payments_live: true },
  notyet: { open: false, why: "not_yet", opens_at: "2027-01-20T17:00:00Z", renews_at: "2027-01-27T17:00:00Z", payments_live: true },
  error: null,
};

// failed: the card is declined at payment (the status answers failed); paid: the payment goes through
export function createRenewFake(scenario = "renew", { outcome = "paid" } = {}) {
  let status = "pending";
  let started = null;
  return {
    renewalCheckout: async () => {
      if (scenario === "error") throw Object.assign(new Error("ERROR"), { words: "Something went wrong. Please try again." });
      return RENEW_SCENARIOS[scenario] ?? OPEN;
    },
    renewalStart: async (_b, choice) => { started = choice; status = "pending"; return { status: "processing", checkout_id: "00000000-0000-4000-8000-0000000000aa" }; },
    renewalStatus: async () => {
      status = outcome === "failed" ? "failed" : "paid";
      return { status, tier: started?.tier ?? "nova", interval: started?.interval ?? "monthly", amount_minor: 49900, period_start: "2026-12-27T17:00:00Z", period_end: "2027-01-27T17:00:00Z" };
    },
    addonCatalog: async () => PACKS,
    cardSummary: async () => ({ card: { brand: "visa", last4: "4242" } }),
    autopayChangeWithConsent: async () => { throw Object.assign(new Error("NOT_AVAILABLE_YET"), { code: "NOT_AVAILABLE_YET" }); },
    get lastStart() { return started; },
  };
}
