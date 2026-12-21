// The Renew plan page's rules for the screen (owner approved the mock-up on 21 Dec 2026, with the add-ons as a compact
// list). Every price, plan and add-on comes from the server's answer (billing-api renewal_checkout, the database's
// zella_owner_renewal_checkout); these only adapt it, put it into words and add up the total the server will charge,
// in integer cents. The server prices the choice again and refuses anything else (NN-6): what is shown here is a
// courtesy, never the rule. Pure, no I/O: web/tests/renewPlanPage.test.mjs.
import { consentText } from "../../supabase/functions/_shared/paymentConsent.js";
import { tierLabel } from "../lib/tiers.js";

const isCents = (v) => Number.isSafeInteger(v) && v > 0;
const TIER_ORDER = ["custom", "core", "nova", "apex"];

// The price list spells some names with a hyphen; the screen never shows one (the writing rule)
export const plainName = (name) => String(name ?? "").replace(/(\p{L})-(\p{L})/gu, "$1 $2").trim();

// "$499", "$29.50", "$1,099" (whole dollars without cents)
export function usd(cents) {
  if (!Number.isSafeInteger(cents) || cents < 0) return null;
  return `$${(cents / 100).toLocaleString("en-US", { minimumFractionDigits: cents % 100 ? 2 : 0, maximumFractionDigits: 2 })}`;
}

// The words and icons for add-ons the page knows (no prices; an unknown code shows its name only)
export const ADDON_WORDS = Object.freeze({
  call_recordings: { desc: "Listen back and read every call.", icon: "graphic_eq" },
  recording_storage_1_year: { desc: "Keep recordings for a year.", icon: "inventory_2" },
  call_intelligence: { desc: "Summaries, intent and follow ups.", icon: "insights" },
  auto_knowledge_refresh: { desc: "Your answers stay up to date by themselves.", icon: "sync" },
  custom_brand_voice: { desc: "A voice made for your brand.", icon: "record_voice_over" },
  extra_call_line: { desc: "One more call answered at the same time.", icon: "call_split" },
  advanced_spam_protection: { desc: "Stops more spam calls before they ring.", icon: "shield" },
  website_google_leads: { desc: "Forms and Google leads, answered fast.", icon: "language" },
  facebook_instagram_leads: { desc: "Ads leads go straight to your inbox.", icon: "campaign" },
  inbound_email_assistant: { desc: "Your emails answered for you.", icon: "mail" },
  online_store_connection: { desc: "Orders and customers from your store.", icon: "storefront" },
  extra_phone_number: { desc: "Another local number for a line or ad.", icon: "call" },
  toll_free_number: { desc: "A toll free number for your business.", icon: "call" },
  extra_location: { desc: "Its own number, hours and team.", icon: "store" },
  extra_user: { desc: "One more team member in your CRM.", icon: "person_add" },
  extra_synced_calendar: { desc: "One more calendar kept in sync.", icon: "calendar_month" },
  extra_crm_contacts: { desc: "Room for 10,000 more contacts.", icon: "contacts" },
  daily_owner_summary: { desc: "A short summary of your day, every day.", icon: "summarize" },
  detailed_reports: { desc: "Deeper reports on calls and bookings.", icon: "monitoring" },
  follow_up_plus_pack: { desc: "6 more automations for follow ups.", icon: "bolt" },
});

// ---------- the server's answer, adapted once ----------

function readPlan(p) {
  if (!p || typeof p !== "object" || typeof p.tier !== "string") return null;
  const monthly = Number.isSafeInteger(p.monthly_minor) ? p.monthly_minor : null;
  const yearly = Number.isSafeInteger(p.yearly_minor) ? p.yearly_minor : null;
  if (!isCents(monthly) && !isCents(yearly)) return null;   // a plan without a price never shows as $0
  const lines = Array.isArray(p.lines) ? p.lines.filter((l) => typeof l === "string" && l.trim()).map(plainName) : [];
  return { tier: p.tier, name: p.tier === "custom" ? "Your Custom plan" : plainName(p.name) || tierLabel(p.tier), monthly, yearly, agreed: p.agreed === true, lines };
}

function readAddons(list) {
  if (!Array.isArray(list)) return [];
  return list.filter((a) => a && typeof a.code === "string" && /^[a-z0-9_]{3,60}$/.test(a.code))
    .map((a) => ({ code: a.code, name: plainName(a.name), included: a.included === true, monthly: isCents(a.monthly_minor) ? a.monthly_minor : null,
      desc: ADDON_WORDS[a.code]?.desc ?? "", icon: ADDON_WORDS[a.code]?.icon ?? "add_circle" }))
    .filter((a) => a.included || a.monthly !== null);
}

// What the page shows, from zella_owner_renewal_checkout (null: an answer the page can't read, shown as an error)
//   kind  "renew"      automatic payment off, from 7 days before the renewal date
//         "resume"     the business is paused for an unpaid plan: paying turns everything back on at once
//         "pay_invoice" paused with an open bill: that bill's own Pay now is the way back
//         "autopay_on" automatic payment is on (everyone's default): nothing to pay here
//         "not_yet"    automatic payment off, more than 7 days before the renewal date
//         "no_plan"    no plan that renews here
export function readCheckout(raw) {
  if (!raw || typeof raw !== "object" || typeof raw.open !== "boolean") return null;
  const base = { renewsAt: raw.renews_at ?? null, opensAt: raw.opens_at ?? null, periodStart: raw.period_start ?? null, paymentsLive: raw.payments_live === true };
  if (!raw.open) {
    const why = ["autopay_on", "not_yet", "no_plan"].includes(raw.why) ? raw.why : "no_plan";
    return { ...base, kind: why, plans: [], addons: {}, current: null };
  }
  if (raw.kind === "resume" && typeof raw.pay_invoice === "string") return { ...base, kind: "pay_invoice", invoiceId: raw.pay_invoice, since: raw.since ?? null, plans: [], addons: {}, current: null };
  if (raw.kind !== "resume" && raw.kind !== "renew_early") return null;
  const plans = (Array.isArray(raw.plans) ? raw.plans : []).map(readPlan).filter(Boolean)
    .sort((a, b) => TIER_ORDER.indexOf(a.tier) - TIER_ORDER.indexOf(b.tier));
  const current = raw.current && typeof raw.current.tier === "string" ? { tier: raw.current.tier, interval: raw.current.interval === "yearly" ? "yearly" : "monthly" } : null;
  if (!plans.length || !current) return null;
  const addons = {};
  for (const [tier, list] of Object.entries(raw.addons && typeof raw.addons === "object" ? raw.addons : {})) addons[tier] = readAddons(list);
  // a business on its agreed Custom plan renews only that plan, as agreed (D-318): no plan picker
  const custom = current.tier === "custom";
  return { ...base, kind: raw.kind === "resume" ? "resume" : "renew", since: raw.since ?? null, custom,
    plans: custom ? plans.filter((p) => p.tier === "custom") : plans.filter((p) => p.tier !== "custom"), addons, current };
}

// The plan the page starts on: the business's own plan and interval (a Custom plan at its agreed interval)
export function firstChoice(c) {
  const own = c.plans.find((p) => p.tier === c.current.tier) ?? c.plans[0];
  const interval = c.custom ? (isCents(own.yearly) ? "yearly" : "monthly") : c.current.interval;
  return { tier: own.tier, interval, addons: [] };
}

export const priceOf = (plan, interval) => (interval === "yearly" ? plan?.yearly : plan?.monthly) ?? null;

// same plan and interval, a bigger or smaller plan, or another interval: the words only; when it starts is the server's
export function changeOf(c, plan) {
  if (plan.tier === c.current.tier) return "same";
  const cur = c.plans.find((p) => p.tier === c.current.tier);
  if (!cur || !isCents(cur.monthly) || !isCents(plan.monthly)) return "other";
  return plan.monthly > cur.monthly ? "upgrade" : "downgrade";
}

// The add-ons the chosen plan allows: what can be added (a switch each), then one line for what it already includes
export function addonRows(c, tier) {
  const list = c.addons[tier] ?? [];
  return { paid: list.filter((a) => !a.included), included: list.filter((a) => a.included) };
}

// The summary and the total the server will charge today: the plan for the period, plus each add-on chosen for the
// same period (monthly price times 12 on yearly). Null when a figure is missing: Pay stays off, never a guessed total.
export function summaryOf(c, choice) {
  const plan = c.plans.find((p) => p.tier === choice.tier);
  const planMinor = priceOf(plan, choice.interval);
  if (!plan || !isCents(planMinor)) return null;
  const months = choice.interval === "yearly" ? 12 : 1;
  const { paid } = addonRows(c, plan.tier);
  const lines = paid.filter((a) => choice.addons.includes(a.code)).map((a) => ({ code: a.code, name: a.name, minor: a.monthly * months }));
  const totalMinor = planMinor + lines.reduce((n, l) => n + l.minor, 0);
  return { plan, planMinor, lines, totalMinor, change: changeOf(c, plan), unit: choice.interval === "yearly" ? "/yr" : "/mo" };
}

// The "I agree" words the server rebuilds from its own figures (automatic payment is off here, so nothing recurs)
export const renewalConsent = (totalMinor) => consentText({ kind: "plan", todayMinor: totalMinor, autopay: false });

// The add-on codes the server takes: only ones the chosen plan prices (switching plans drops the rest)
export function addonCodes(c, choice) {
  const allowed = new Set(addonRows(c, choice.tier).paid.map((a) => a.code));
  return choice.addons.filter((code) => allowed.has(code)).sort();
}

// The save a year shows, from the server's two prices ("save 17%" when every plan saves the same share)
export function yearlySaving(plans) {
  const shares = plans.filter((p) => isCents(p.monthly) && isCents(p.yearly) && p.monthly * 12 > p.yearly)
    .map((p) => Math.round((1 - p.yearly / (p.monthly * 12)) * 100));
  if (!shares.length) return null;
  return Math.min(...shares);
}

// The renewal's status from billing-api (renewal_checkout_status), as the checkout's payment state
//   paid -> confirmed; pending -> still confirming; failed -> nothing taken, the owner can pay again
export function renewalAsPayment(r) {
  const s = String(r?.status ?? "");
  if (s === "paid") return { payment: { status: "confirmed" } };
  if (s === "failed") return { payment: { status: "waiting", checkout_available: true }, stopped: "not_taken" };
  return { payment: { status: "waiting", reason: "processing" } };
}

// Who may do what: only the business's owner renews and pays (TEN-9, D-271); everyone else reads a short note
export const canRenew = (role) => role === "owner";
