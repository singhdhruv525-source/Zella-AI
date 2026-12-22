// Development and tests only: a stand in for billing-api's renewal answers, so the built Renew plan page can be shown
// and screenshotted without a server (/dev/mockups/renew-built?s=<scenario>). Never in a production bundle (dev/).
// The figures are price list v11's shape (Core $239 or $2,390 a year, Nova $499 or $4,990, Apex $1,099 or $10,990);
// the dates are examples.

const LIMITS = {
  core: { minutes: 200, texts: 400, emails: 1000, users: 2, phone_numbers: 1, concurrent_calls: 2 },
  nova: { minutes: 600, texts: 800, emails: 2500, users: 5, phone_numbers: 1, concurrent_calls: 5 },
  apex: { minutes: 1750, texts: 1750, emails: 5000, users: "unlimited", phone_numbers: 3, concurrent_calls: 10 },
};
// the example: today Dec 23, 2026; Nova monthly renews Dec 27 (4 unused days, $66.53 at Nova's price)
const TODAY = "2026-12-23T17:00:00Z", RENEWAL = "2026-12-27T17:00:00Z";
const NEXT = { [TODAY]: { monthly: "2027-01-23T17:00:00Z", yearly: "2027-12-23T17:00:00Z" }, [RENEWAL]: { monthly: "2027-01-27T17:00:00Z", yearly: "2027-12-27T17:00:00Z" } };
const CREDIT = { days: 4, amount_minor: 6653, monthly_minor: 49900 };
// what each choice means, as zella_renewal_choice answers it (renewing early from Nova monthly; while paused, all now)
function choicesOf(tier, prices, paused) {
  const out = {};
  for (const iv of ["monthly", "yearly"]) {
    const price = prices[iv];
    if (!price) continue;
    const changed = tier !== "nova" || iv !== "monthly";
    const up = !paused && changed && price / (iv === "yearly" ? 12 : 1) > CREDIT.monthly_minor;
    const now = paused || up;
    const at = now ? TODAY : RENEWAL;
    const credit = up ? CREDIT.amount_minor : 0;
    // exact false: an upgrade's credit is our estimate until Stripe's quote comes in (D-350)
    out[iv] = { starts: now ? "now" : "renewal_date", starts_at: at, unused_credit_minor: credit, unused_days: credit ? CREDIT.days : 0, due_at: NEXT[at][iv], total_minor: price - credit,
      exact: credit === 0 };
  }
  return out;
}
const plan = (tier, name, monthly, yearly, paused = false) => ({ tier, name, monthly_minor: monthly, yearly_minor: yearly, limits: LIMITS[tier],
  choices: choicesOf(tier, { monthly, yearly }, paused) });
const PLANS = [plan("core", "Core", 23900, 239000), plan("nova", "Nova", 49900, 499000), plan("apex", "Apex", 109900, 1099000)];
const PAUSED_PLANS = [plan("core", "Core", 23900, 239000, true), plan("nova", "Nova", 49900, 499000, true), plan("apex", "Apex", 109900, 1099000, true)];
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

const OPEN = { open: true, kind: "renew_early", renews_at: RENEWAL, period_start: RENEWAL, current: { tier: "nova", interval: "monthly" },
  plans: PLANS, addons: ADDONS, owned_addons: [], unused_credit: CREDIT, addons_for_sale: true, payments_live: true };

const OTHERS = [{ code: "ai_texting", source: "signup", name: "Two way AI texting", quantity: 1, amount_minor: 2000 }, { code: "extra_phone_number", source: "extra", name: "Extra phone number", quantity: 2, amount_minor: 3000 }];
function withOthers() {
  const more = 5000, back = 667;   // $50 a month, and its 4 unused days
  const only = (p) => { const m = p.choices.monthly, credit = m.unused_credit_minor ? m.unused_credit_minor + back : 0;
    return { ...p, choices: { monthly: { ...m, unused_credit_minor: credit, total_minor: p.monthly_minor + more - credit } } }; };
  // as the server: what is billed already isn't offered a second time
  const addons = Object.fromEntries(Object.entries(ADDONS).map(([tier, list]) => [tier, list.filter((a) => !OTHERS.some((o) => o.code === a.code))]));
  return { ...OPEN, plans: PLANS.map(only), addons, other_items: OTHERS };
}

export const RENEW_SCENARIOS = {
  renew: OPEN,
  // D-331: the add-ons that keep running (Call intelligence open ended, Extra location paid to the renewal date), and
  // what each plan does with them: renewing on Nova, included in Apex (Call intelligence), not sold on Core (Extra location)
  owned: { ...OPEN, owned_addons: [{ code: "call_intelligence", quantity: 1, active_until: null }, { code: "extra_location", quantity: 1, active_until: RENEWAL }],
    running_addons: [
      { code: "call_intelligence", name: "Call intelligence", quantity: 1, active_until: null, stops_at: RENEWAL,
        plans: { core: { status: "renewing", monthly_minor: 2500, quantity: 1 }, nova: { status: "renewing", monthly_minor: 2500, quantity: 1 }, apex: { status: "included" } } },
      { code: "extra_location", name: "Extra location", quantity: 1, active_until: RENEWAL, stops_at: RENEWAL,
        plans: { core: { status: "ending", reason: "not_offered" }, nova: { status: "renewing", monthly_minor: 3900, quantity: 1 }, apex: { status: "renewing", monthly_minor: 3900, quantity: 1 } } },
    ] },
  // audit S1 (22 Dec 2026): a sign-up add-on and two extra numbers Stripe bills with the plan: in every total, monthly
  // only; refused: the same, and the start answers that a plan change is already waiting
  extras: withOthers(),
  refused: withOthers(),
  replacing: OPEN,
  stuck: OPEN,
  custom: { ...OPEN, current: { tier: "custom", interval: "monthly" }, unused_credit: null, plans: [{ tier: "custom", name: "Custom", agreed: true, monthly_minor: 320000, yearly_minor: null,
    limits: { minutes: 4000, texts: 3000, emails: 8000, users: 12, phone_numbers: 4, concurrent_calls: null },
    choices: { monthly: { starts: "renewal_date", starts_at: RENEWAL, unused_credit_minor: 0, unused_days: 0, due_at: NEXT[RENEWAL].monthly, total_minor: 320000 } } }, ...PLANS] },
  paused: { open: true, kind: "resume", reason: "renewal_unpaid", since: "2026-12-12T17:00:00Z", period_start: TODAY, current: { tier: "nova", interval: "monthly" },
    plans: PAUSED_PLANS, addons: ADDONS, owned_addons: [], unused_credit: null, addons_for_sale: true, payments_live: true },
  bill: { open: true, kind: "resume", pay_invoice: "00000000-0000-4000-8000-000000000001", reason: "payment_failed", since: "2026-12-12T17:00:00Z" },
  autopay: { open: false, why: "autopay_on", renews_at: RENEWAL, payments_live: true },
  notyet: { open: false, why: "not_yet", opens_at: "2027-01-20T17:00:00Z", renews_at: "2027-01-27T17:00:00Z", payments_live: true },
  error: null,
};

// failed: the card is declined at payment (the status answers failed); paid: the payment goes through
// replacing: the first start answers "replacing" (an earlier checkout closing), then opens; stuck: it keeps closing
export function createRenewFake(scenario = "renew", { outcome = "paid", quote = "ok" } = {}) {
  let status = "pending";
  let started = null;
  let starts = 0;
  const changes = [];
  return {
    renewalCheckout: async () => {
      if (scenario === "error") throw Object.assign(new Error("ERROR"), { words: "Something went wrong. Please try again." });
      return RENEW_SCENARIOS[scenario] ?? OPEN;
    },
    async renewalStart(_b, choice) {
      starts++;
      if (scenario === "refused") throw Object.assign(new Error("PLAN_CHANGE_OPEN"), { code: "PLAN_CHANGE_OPEN", status: 400,
        words: "You already have a plan change waiting. Cancel it in Settings, Billing, Plan changes, then renew. You weren't charged." });
      if (scenario === "stuck") throw Object.assign(new Error("CHECKOUT_REPLACING"), { code: "CHECKOUT_REPLACING", status: 409 });
      if (scenario === "replacing" && starts === 1) return { status: "replacing", command_id: "00000000-0000-4000-8000-0000000000cc" };
      // quote=changed: Stripe's total moved since the owner agreed (PRICE_CHANGED with the new quote, 3 dollars more)
      if (quote === "changed" && starts === 1) {
        const q = await this.renewalQuote(_b, choice.tier, choice.interval);
        if (q) throw Object.assign(new Error("PRICE_CHANGED"), { code: "PRICE_CHANGED", status: 409, words: "The price changed since this page opened. Check the new total, then pay.", quote: { ...q, total_minor: q.total_minor + 300, unused_credit_minor: q.unused_credit_minor - 300 } });
      }
      started = choice; status = "pending";
      return { status: "processing", checkout_id: "00000000-0000-4000-8000-0000000000aa" };
    },
    // D-350: Stripe's exact total for an upgrade renewing early: Stripe counts the unused time by the second, so its credit
    // is a little under our whole days (47 cents in the sandbox example)
    renewalQuote: async (_b, tier, interval) => {
      // quote=fail: Stripe's exact total can't be had (the page says so, with Try again)
      if (quote === "fail") throw Object.assign(new Error("STRIPE_UNAVAILABLE"), { words: "We couldn't get the exact total from Stripe right now. You weren't charged. Try again in a minute." });
      const p = (RENEW_SCENARIOS[scenario]?.plans ?? []).find((x) => x.tier === tier);
      const ch = p?.choices?.[interval];
      if (!ch || !ch.unused_credit_minor) return null;
      const credit = ch.unused_credit_minor - 47;
      return { status: "quoted", tier, interval, plan_minor: interval === "yearly" ? p.yearly_minor : p.monthly_minor, total_minor: ch.total_minor + 47, unused_credit_minor: credit,
        quoted_at: TODAY, valid_until: new Date(Date.now() + 10 * 60 * 1000).toISOString() };
    },
    renewalStatus: async () => {
      status = outcome === "failed" ? "failed" : "paid";
      return { status, tier: started?.tier ?? "nova", interval: started?.interval ?? "monthly", amount_minor: 49900, period_start: "2026-12-27T17:00:00Z", period_end: "2027-01-27T17:00:00Z" };
    },
    addonCatalog: async () => PACKS,
    cardSummary: async () => ({ card: { brand: "visa", last4: "4242" } }),
    // as billing-api autopay_set answers (the automatic payment status); the stand in only records what was asked
    autopayChangeWithConsent: async (_b, { on, key }) => { changes.push({ on, key }); return { on, pending: true }; },
    get lastStart() { return started; },
    get starts() { return starts; },
    get autopayChanges() { return changes; },
  };
}
