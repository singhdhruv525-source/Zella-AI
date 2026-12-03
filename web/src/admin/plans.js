// The Plans and Offers desks (admin redesign, page 5): their words and rules that need no server. Every money rule is
// the database's; these only show what it decided. Pure: web/tests/plansDesk.test.mjs.
//
// The lists read the edge actions plans_page and offers_page (docs/admin/PLANS_BACKEND.md) and fall back to today's
// business_plans_list and zella_offers_list when the server answers { available: false } or "Unknown action".

import { planFacts } from "../businessPlans.js";
import { moneyText } from "../lib/money.js";

export { moneyText };

const PER = { monthly: "a month", month: "a month", yearly: "a year", annual: "a year", year: "a year" };
export function priceWords({ minor, currency, interval, setupMinor }) {
  const price = moneyText(minor, currency);
  if (price === "Not set") return "Price not set";
  const per = PER[interval] ? ` ${PER[interval]}` : "";
  const setup = Number.isSafeInteger(setupMinor) && setupMinor > 0 ? `, plus ${moneyText(setupMinor, currency)} setup` : "";
  return `${price}${per}${setup}`;
}

const words = (s) => String(s ?? "").replace(/_/g, " ").replace(/^./, (c) => c.toUpperCase());
const count = (n) => (typeof n === "number" && Number.isFinite(n) ? n.toLocaleString("en-US") : "");

// A plan's status in words (UX-14). Grey for not yet; red only for a payment that failed.
const PLAN_WORDS = {
  trial: ["Trial", "info"],
  active: ["Active", "success"],
  renewal_due: ["Renewal due", "warning"],
  past_due: ["Payment failed", "danger"],
  grace_period: ["Grace period", "warning"],
  cancelled: ["Canceled", "neutral"],
  expired: ["Ended", "neutral"],
  draft: ["Draft", "neutral"],
  retired: ["Retired", "neutral"],
  no_subscription: ["No subscription yet", "neutral"],
  no_plan: ["No plan saved", "neutral"],
};
const planWord = (key) => {
  const [word, tone] = PLAN_WORDS[key] ?? [words(key), "neutral"];
  return { word, tone };
};
export function planStatus(row) {
  if (!row?.plan) return planWord("no_plan");
  if (!row.subscription) return planWord("no_subscription");
  return planWord(row.subscription.status);
}

const TIER = { base: "Base", pro: "Pro" };
// a business that isn't running is still shown, with its state in words
const BUSINESS_STATE = { suspended: "Business suspended", cancelled: "Business canceled" };

// One plans_page row in the shape today's business_plans_list gives, so one set of rules reads both.
function fromPageRow(r) {
  const p = r.plan, l = p?.limits ?? {};
  return {
    businessId: r.business_id, businessName: r.business_name, businessState: r.business_state,
    plan: p ? {
      version: p.current_version, versions: p.versions, inForceVersion: p.in_force_version, nextPeriod: p.status === "next_period",
      tier: p.tier, billingInterval: p.price?.interval, priceCents: p.price?.amount_minor, currency: p.price?.currency,
      setupFeeCents: p.setup_fee?.amount_minor, overageCentsPerMinute: p.overage_per_minute?.amount_minor ?? null,
      minutes: l.minutes, texts: l.texts, emails: l.emails, teamSeats: l.team_seats, phoneNumbers: l.phone_numbers,
      locations: l.locations, languages: l.languages, trialEnabled: l.trial_enabled,
    } : null,
    subscription: r.subscription ?? null,
  };
}

// One answer, checked: null when the server hasn't got plans_page yet (use the older read), a list this page can
// read, or an error (never "no plans").
export function readPlansPage(answer) {
  if (answer && answer.available === false) return null;
  if (answer && Array.isArray(answer.rows) && typeof answer.total === "number") return { ...answer, businesses: answer.rows.map(fromPageRow), mode: "page" };
  if (answer && Array.isArray(answer.businesses) && typeof answer.total === "number") return { ...answer, mode: "legacy" };
  throw new Error("Plans didn't load. Try again.");
}

// The list's rows: name, plan, price from minor units, version, businesses on it, status in words and the business's
// state when it isn't running. `row` is the business as read, for the detail.
export function planRows(answer) {
  return (answer?.businesses ?? []).map((b) => {
    const p = b.plan;
    const version = !p ? "" : p.nextPeriod && Number.isInteger(p.inForceVersion)
      ? `Version ${p.version}, from the next billing date (version ${p.inForceVersion} now)` : `Version ${p.version}`;
    return {
      id: b.businessId, businessId: b.businessId, name: b.businessName, plan: p ? TIER[p.tier] ?? words(p.tier) : "No plan saved", version,
      price: p ? priceWords({ minor: p.priceCents, currency: p.currency || "USD", interval: p.billingInterval, setupMinor: p.setupFeeCents }) : "",
      // each business has its own plan, so "1 business on it" would say nothing
      businesses: "", status: planStatus(b), state: BUSINESS_STATE[b.businessState] ?? "", row: b,
    };
  });
}

// Chips with the server's counts (plans_page totals, for the search before any filter); today's list has none.
export const PLAN_CHIPS = Object.freeze([
  ["all", "All", (t) => t.businesses], ["no_plan", "No plan", (t) => t.without_plan], ["base", "Base", (t) => t.by_tier?.base],
  ["pro", "Pro", (t) => t.by_tier?.pro], ["trial", "Trial", (t) => t.subscriptions_by_status?.trial],
  ["past_due", "Past due", (t) => t.subscriptions_by_status?.past_due], ["grace_period", "Grace period", (t) => t.subscriptions_by_status?.grace_period],
]);
export function planChips(totals) {
  if (!totals || typeof totals !== "object") return [];
  return PLAN_CHIPS.map(([key, label, read]) => { const n = read(totals); return { key, label, count: typeof n === "number" ? n : 0 }; });
}
// what each chip asks plans_page for
export function planChipFilter(key) {
  if (key === "no_plan") return { plan: "none" };
  if (key === "base" || key === "pro") return { tier: key };
  if (["trial", "past_due", "grace_period"].includes(key)) return { subscription: key };
  return {};
}

export function planCountText(answer) {
  if (!answer || typeof answer.total !== "number") return "";
  const all = typeof answer.totals?.businesses === "number" ? answer.totals.businesses : answer.total;
  const withPlan = typeof answer.totals?.with_plan === "number" ? answer.totals.with_plan : answer.withPlan;
  const text = `${count(all)} ${all === 1 ? "business" : "businesses"}`;
  return typeof withPlan === "number" ? `${text}, ${count(withPlan)} with a plan` : text;
}

// Offers: status in words. Grey for not yet; an offer never fails, so never red.
const OFFER_WORDS = {
  draft: ["Draft", "neutral"],
  pending_approval: ["Waiting for approval", "warning"],
  scheduled: ["Scheduled", "neutral"],
  active: ["Active", "success"],
  paused: ["Paused", "warning"],
  expired: ["Ended", "neutral"],
  archived: ["Archived", "neutral"],
};
export function offerStatus(status) {
  const [word, tone] = OFFER_WORDS[status] ?? [words(status), "neutral"];
  return { word, tone };
}

export const OFFER_CHIPS = Object.freeze([
  ["open", "Current"], ["active", "Active"], ["pending_approval", "To approve"], ["scheduled", "Scheduled"], ["paused", "Paused"],
  ["draft", "Drafts"], ["expired", "Ended"], ["archived", "Archived"], ["all", "All"],
]);
const ENDED = new Set(["expired", "archived"]);
const inChip = (o, key) => key === "all" || (key === "open" ? !ENDED.has(o.status) : o.status === key);

// zella_offers_list returns every offer, so these counts are exact.
export function offerCounts(offers) {
  const c = { all: 0, open: 0 };
  for (const o of offers ?? []) {
    c.all += 1;
    if (!ENDED.has(o.status)) c.open += 1;
    c[o.status] = (c[o.status] ?? 0) + 1;
  }
  return c;
}

const claimsText = (o) => {
  const n = Number(o.claims) || 0;
  if (!n) return "No claims yet";
  return `${count(n)}${o.max_redemptions ? ` of ${count(Number(o.max_redemptions))}` : ""} claimed, ${count(Number(o.confirmed) || 0)} paid`;
};
export function offerRows(offers, key = "open") {
  return (offers ?? []).filter((o) => inChip(o, key)).map((o) => ({
    id: o.id, name: o.name, summary: o.summary || "No terms yet", code: o.code ?? "", status: offerStatus(o.status), claims: claimsText(o),
    problems: Array.isArray(o.problems) ? o.problems.length : 0, offer: o,
  }));
}

// One offers_page answer in the shape zella_offers_list gives: null when the server hasn't got it yet.
export function readOffersPage(answer) {
  if (answer && answer.available === false) return null;
  if (!answer || !Array.isArray(answer.rows)) throw new Error("Offers didn't load. Try again.");
  const offers = answer.rows.map((r) => ({
    ...r, claims: (Number(r.redemptions?.pending) || 0) + (Number(r.redemptions?.confirmed) || 0), confirmed: Number(r.redemptions?.confirmed) || 0,
    problems: Array.isArray(r.problems) ? r.problems : [],
  }));
  return { ...answer, offers };
}
// the server's counts (offers_page totals), with Current: everything not ended or archived
export function offerCountsFrom(totals) {
  const t = { ...(totals ?? {}) };
  t.open = (Number(t.all) || 0) - (Number(t.expired) || 0) - (Number(t.archived) || 0);
  return t;
}

// Offers page by page (offers_page gives 100 at a time), one view of `maxPages` pages from `view` (0: offers 1 to
// 1,000, 1: 1,001 to 2,000...): null when the server hasn't got offers_page yet. The answer's `total` and `from` say
// where this view sits, so the page can move to the next view and say which offers it shows.
export const OFFER_PAGE_SIZE = 100;
export const OFFER_PAGES_MAX = 10;
export async function readAllOffers(fetchPage, { size = OFFER_PAGE_SIZE, maxPages = OFFER_PAGES_MAX, view = 0 } = {}) {
  const start = Math.max(0, Math.floor(Number(view) || 0)) * maxPages;
  const first = readOffersPage(await fetchPage(start, size));
  if (!first) return null;
  // a page past the end comes back as the last page: the view starts there
  const at = Number.isSafeInteger(Number(first.page)) ? Number(first.page) : start;
  const byId = new Map(first.offers.map((o) => [o.id, o]));
  const total = Number(first.total);
  for (let page = at + 1; page < start + maxPages && Number.isSafeInteger(total) && at * size + byId.size < total; page += 1) {
    const next = readOffersPage(await fetchPage(page, size));
    // a page past the end comes back as the last page: stop there
    if (!next) throw new Error("Offers didn't load. Try again.");
    if (Number(next.page) !== page || !next.offers.length) break;
    for (const o of next.offers) if (!byId.has(o.id)) byId.set(o.id, o);
  }
  return { ...first, offers: [...byId.values()], from: at * size, viewSize: size * maxPages };
}

// Previous and Next for the offers views: which views exist around this one, from the server's total.
export function offerViews({ total, from, viewSize } = {}) {
  if (!Number.isSafeInteger(total) || !Number.isSafeInteger(from) || !(viewSize > 0) || total <= viewSize) return null;
  const view = Math.floor(from / viewSize);
  return { view, previous: view > 0 ? view - 1 : null, next: (view + 1) * viewSize < total ? view + 1 : null };
}

// The page head's count. With `total` above the offers loaded, it says the list is partial (never a smaller number
// as if it were all of them); `waiting` is the server's count of offers waiting for approval when it has one.
export function offerCountText(offers, { total, waiting, from = 0 } = {}) {
  const loaded = offers?.length ?? 0;
  const all = Number.isSafeInteger(total) && total > loaded ? total : loaded;
  if (!all) return "No offers yet";
  const wait = Number.isSafeInteger(waiting) ? waiting : (offers ?? []).filter((o) => o.status === "pending_approval").length;
  const head = all <= loaded ? `${count(all)} ${all === 1 ? "offer" : "offers"}`
    : from > 0 ? `Showing offers ${count(from + 1)} to ${count(from + loaded)} of ${count(all)}`
      : `Showing the first ${count(loaded)} of ${count(all)} offers`;
  return `${head}${wait ? `, ${count(wait)} waiting for approval` : ""}`;
}

// The offer settings (zella_offer_rules_list). An answer without its rules, schedule state or owner flag is an
// error, never "no settings" or "the schedule is off" (UX-1); `rules: []` is the genuine empty state.
export function readOfferRules(answer) {
  if (!answer || typeof answer !== "object" || !Array.isArray(answer.rules) || typeof answer.scheduler_on !== "boolean"
    || typeof answer.is_owner !== "boolean") throw new Error("Offer settings didn't load. Try again.");
  return answer;
}

// Payments on, off or not known, from the server's switch (zella_offer_capabilities): only true or false counts, and
// only from a read that worked: after a failed refresh the last answer may be old, so it is not known (UX-1).
// An offer applied to a business, in words. The payments part follows the payments state when it is shown, never the
// state at the time of the apply: after a failed refresh it says nothing about payments (UX-1, NN-11).
export const APPLIED = "Applied and recorded.";
export function appliedText(payments) {
  return APPLIED + ({ on: " It waits for the business's next payment.", off: " Payments aren't connected, so nothing is charged yet." }[payments] ?? "");
}
export const paymentsState = (billing, { stale = false } = {}) => (stale ? "unknown" : billing === true ? "on" : billing === false ? "off" : "unknown");

// Arrow keys through a row of chips (role radio): the next index, wrapping, or null for a key that isn't a move.
export function chipMove(at, n, key) {
  const to = { ArrowRight: at + 1, ArrowDown: at + 1, ArrowLeft: at - 1, ArrowUp: at - 1, Home: 0, End: n - 1 }[key];
  return to === undefined ? null : (to + n) % n;
}

// What a list shows (UX-1): a first load that failed is an error, never an empty list; a refresh that failed keeps the
// last list with a warning.
// The rows a paged desk shows: only an answer to the read it asked for (`key`). Rows of an earlier page, search or
// chip never show under a new one, not even as a stale list.
export function keyedAnswer(answer, key) {
  return answer && answer.key === key ? answer : null;
}
export function deskState({ rows, error, loading }) {
  if (!Array.isArray(rows)) return error && !loading ? "error" : "loading";
  if (error) return "stale";
  return rows.length ? "ready" : "empty";
}

// A save that didn't go through, in words (UX-2, NN-11). A refusal changed nothing; a lost answer may or may not have
// saved, so the words claim neither. `message` is the page's own wording of the server's answer, when it has one.
const DENIED = "Your role can't save this. Nothing was changed.";
export function saveRefusal(e, message) {
  const raw = String(e?.message ?? "");
  // owner only refusals carry the page's own words (docs/admin/PLANS_BACKEND.md section 4)
  if (/OWNER_ONLY/.test(raw) && message) return `${String(message).trim().replace(/\.$/, "")}. Nothing was changed.`;
  if (e?.status === 401 || e?.status === 403 || e?.code === "42501" || /NOT_ALLOWED|OWNER_ONLY/.test(raw)) return DENIED;
  const refused = Boolean(e?.code) || (typeof e?.status === "number" && e.status < 500);
  if (!refused) return "We couldn't confirm the save. It may or may not have been saved. Refresh and check before trying again.";
  const said = String(message ?? raw).trim().replace(/\.$/, "");
  return said ? `${said}. Nothing was changed.` : "That didn't save. Nothing was changed.";
}

// A plan's facts for the detail (owner controls audit, 1 Dec 2026). Locations stay hidden until Locations is built
// (owner decision E8). Each BIL-8 limit a plan doesn't have yet says so in grey: never unlimited, never 0.
export const NOT_BUILT = "Not built yet";
const NOT_BUILT_LIMITS = ["Callbacks per period", "Lead call sequences per period", "AI messaging conversations", "AI drafts", "Premium features"];
export const NO_PLAN_LIMIT = "No plan saved, so no limit is enforced";
export function planFactRows(plan, { noPlan = false } = {}) {
  if (!plan) return noPlan ? [["Plan", "No plan saved"], ["Limits", NO_PLAN_LIMIT]] : [];
  return [...planFacts(plan).filter(([k]) => k !== "Business locations"), ...NOT_BUILT_LIMITS.map((k) => [k, NOT_BUILT])];
}

// Usage this period per resource, from zella_billing_overview's balances (granted and used, every bucket), with the
// 80% and 100% marks (BIL-5). Whole percents by integer arithmetic. Reaching a limit is a warning, not a failure.
const RESOURCE = { minutes: "Minutes", texts: "Texts", emails: "Emails" };
export function usageAlerts(balances) {
  const sums = new Map();
  for (const b of Array.isArray(balances) ? balances : []) {
    if (!Number.isSafeInteger(b?.granted) || !Number.isSafeInteger(b?.used)) continue;
    const s = sums.get(b.resource) ?? { granted: 0, used: 0 };
    s.granted += b.granted; s.used += b.used;
    sums.set(b.resource, s);
  }
  return [...sums].map(([resource, { granted, used }]) => {
    const percent = granted > 0 ? Math.floor((used * 100 - ((used * 100) % granted)) / granted) : null;
    const [word, tone] = percent === null ? ["None granted", "neutral"] : percent >= 100 ? ["At 100%", "warning"] : percent >= 80 ? ["At 80%", "warning"] : ["Under 80%", "neutral"];
    return { resource: RESOURCE[resource] ?? words(resource), percent, word, tone, used: `${count(used)} used of ${count(granted)}` };
  });
}

// The one payments line for the page (UX and content review, copy deck 5.1). It reads the server's switch where the
// page has one; the words are the same in both areas.
export const PAYMENTS_OFF = "Payments are off. Nothing is charged, and every amount here is what a business would pay.";
export const PAYMENTS_ON = "Payments are on. Stripe charges businesses for their plans.";
export const PAYMENTS_UNKNOWN = "Whether Stripe is charging can't be shown here. Check Platform operations.";
// Say on or off only when the server said so (UX-1, NN-11); an answer without it never reads as "off"
export const paymentsNote = (v) => (v === "on" ? PAYMENTS_ON : v === "off" ? PAYMENTS_OFF : PAYMENTS_UNKNOWN);

// A new offer starts with every amount and limit empty (BIZ-7, BIL-1): nobody's 10% discount is chosen for them.
export const blankOffer = () => ({
  name: "", description: "", internal_note: "", offer_type: "percent_discount", discount_kind: "percent",
  percent: "", amount: "", currency: "usd", duration: "once", duration_months: "", timezone: "America/New_York",
  start_local: "", end_local: "", max_redemptions: "", max_per_business: "", code: "", code_case_sensitive: false,
  stackable: false, channels: ["dashboard"], match: "all", rules: [],
});
// Save stays off until the name, the discount and the claims per business are typed (the server checks them again).
export function offerReady(f) {
  if (!f || !String(f.name ?? "").trim()) return false;
  const discount = f.discount_kind === "fixed" ? f.amount : f.percent;
  return String(discount ?? "").trim() !== "" && String(f.max_per_business ?? "").trim() !== "";
}
