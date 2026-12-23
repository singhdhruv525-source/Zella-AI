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

const count = (n) => Number(n).toLocaleString("en-US");
const amount = (v, one, many) => (v === "unlimited" ? `Unlimited ${many}` : Number.isSafeInteger(v) && v >= 0 ? `${count(v)} ${v === 1 ? one : many}` : null);

// A plan's limits as the card's lines (the server's numbers; "unlimited" in words; a missing one is left out)
export function limitLines(l) {
  if (!l || typeof l !== "object") return [];
  const texts = amount(l.texts, "text", "texts"), emails = amount(l.emails, "email", "emails");
  const users = amount(l.users, "user", "users"), numbers = amount(l.phone_numbers, "phone number", "phone numbers");
  const calls = l.concurrent_calls === "unlimited" ? "Unlimited calls at the same time" : amount(l.concurrent_calls, "call at the same time", "calls at the same time");
  return [amount(l.minutes, "AI minute", "AI minutes"), [texts, emails].filter(Boolean).join(" and "), [users, numbers].filter(Boolean).join(", "), calls]
    .filter(Boolean);
}

// One choice as the server worked it out (zella_renewal_choice): when it starts, the unused days credited, the next due
// date and the plan's part of the total. Null when it isn't sold that way or a figure is missing.
function readChoice(x) {
  if (!x || typeof x !== "object" || !["now", "renewal_date"].includes(x.starts) || !Number.isSafeInteger(x.total_minor) || x.total_minor < 0) return null;
  const credit = Number.isSafeInteger(x.unused_credit_minor) && x.unused_credit_minor > 0 ? x.unused_credit_minor : 0;
  // D-350: a credit for unused days is our estimate until Stripe's exact total for it is in (renewal_quote)
  return { starts: x.starts, startsAt: x.starts_at ?? null, creditMinor: credit, creditDays: credit && Number.isSafeInteger(x.unused_days) ? x.unused_days : 0,
    dueAt: x.due_at ?? null, totalMinor: x.total_minor, exact: credit === 0 || x.exact === true };
}

function readPlan(p) {
  if (!p || typeof p !== "object" || typeof p.tier !== "string") return null;
  const monthly = Number.isSafeInteger(p.monthly_minor) ? p.monthly_minor : null;
  const yearly = Number.isSafeInteger(p.yearly_minor) ? p.yearly_minor : null;
  if (!isCents(monthly) && !isCents(yearly)) return null;   // a plan without a price never shows as $0
  const choices = {};
  for (const iv of ["monthly", "yearly"]) { const c = readChoice(p.choices?.[iv]); if (c) choices[iv] = c; }
  return { tier: p.tier, name: p.tier === "custom" ? "Your Custom plan" : plainName(p.name) || tierLabel(p.tier), monthly, yearly, agreed: p.agreed === true,
    lines: limitLines(p.limits), choices };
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
    return { ...base, kind: why, plans: [], addons: {}, current: null, owned: [], running: [] };
  }
  if (raw.kind === "resume" && typeof raw.pay_invoice === "string") return { ...base, kind: "pay_invoice", invoiceId: raw.pay_invoice, since: raw.since ?? null, plans: [], addons: {}, current: null, owned: [], running: [] };
  if (raw.kind !== "resume" && raw.kind !== "renew_early") return null;
  const plans = (Array.isArray(raw.plans) ? raw.plans : []).map(readPlan).filter(Boolean)
    .sort((a, b) => TIER_ORDER.indexOf(a.tier) - TIER_ORDER.indexOf(b.tier));
  const current = raw.current && typeof raw.current.tier === "string" ? { tier: raw.current.tier, interval: raw.current.interval === "yearly" ? "yearly" : "monthly" } : null;
  if (!plans.length || !current) return null;
  const addons = {};
  for (const [tier, list] of Object.entries(raw.addons && typeof raw.addons === "object" ? raw.addons : {})) addons[tier] = readAddons(list);
  // a business on its agreed Custom plan renews only that plan, as agreed (D-318): no plan picker
  const custom = current.tier === "custom";
  // the add-ons this business already has, with when each ends (null: it runs on)
  const owned = (Array.isArray(raw.owned_addons) ? raw.owned_addons : []).filter((o) => o && typeof o.code === "string")
    .map((o) => ({ code: o.code, activeUntil: o.active_until ?? null }));
  // D-331 (owner, 21 Dec 2026): the add-ons that keep running, and what each plan does with them: renewing at a price
  // (charged in the renewal, switched on by default), included, or ending
  // one Stripe bills since sign-up (other_items) is the same purchase: never a second row, charge or stop. An extra bought
  // one by one (source "extra") is another unit than our own record, so both stay
  const sold = new Set((Array.isArray(raw.other_items) ? raw.other_items : []).filter((i) => i && i.source !== "extra").map((i) => i.code));
  const running = (Array.isArray(raw.running_addons) ? raw.running_addons : []).filter((a) => a && typeof a.code === "string" && /^[a-z0-9_]{3,60}$/.test(a.code) && !sold.has(a.code))
    .map((a) => ({ code: a.code, name: plainName(a.name), stopsAt: a.stops_at ?? null, plans: Object.fromEntries(Object.entries(a.plans && typeof a.plans === "object" ? a.plans : {})
      .map(([tier, v]) => [tier, { status: ["renewing", "included", "ending"].includes(v?.status) ? v.status : "ending",
        monthly: isCents(v?.monthly_minor) ? v.monthly_minor : null, quantity: Number.isInteger(v?.quantity) && v.quantity > 0 ? v.quantity : 1 }])) }));
  // the add-ons and extras billed with the plan (sql/zella_stripe_schedule_phases.sql): already in each choice's total,
  // so they are only listed, never added again. The same code can come more than once (from sign-up, and per price of the
  // extras bought since), so each row has a key of its own
  const otherItems = (Array.isArray(raw.other_items) ? raw.other_items : []).filter((i) => i && typeof i.code === "string" && isCents(i.amount_minor))
    .map((i, at) => { const n = Number.isInteger(i.quantity) && i.quantity > 1 ? i.quantity : 1, name = plainName(i.name) || "Add on"; return { key: `billed:${at}:${i.code}`, code: i.code, name: n > 1 ? `${name} (${n})` : name, minor: i.amount_minor, quantity: n, icon: ADDON_WORDS[i.code]?.icon ?? "add_circle" }; });
  return { ...base, kind: raw.kind === "resume" ? "resume" : "renew", since: raw.since ?? null, custom, owned, running, otherItems,
    plans: custom ? plans.filter((p) => p.tier === "custom") : plans.filter((p) => p.tier !== "custom"), addons, current };
}

// The plan the page starts on: the business's own plan and interval (a Custom plan at its agreed interval)
export function firstChoice(c) {
  const own = c.plans.find((p) => p.tier === c.current.tier) ?? c.plans[0];
  const interval = c.custom ? (isCents(own.yearly) ? "yearly" : "monthly") : c.current.interval;
  // the add-ons that keep running start switched on, charged in the renewal (D-331)
  return { tier: own.tier, interval, addons: runningOn(c, own.tier).renewing.map((a) => a.code).sort() };
}

// What a plan does with the add-ons that keep running (D-331): renewing (charged with the plan unless switched off,
// then it stops at stopsAt), included in the plan, or ending because the plan doesn't sell it
export function runningOn(c, tier) {
  const out = { renewing: [], included: [], ending: [] };
  for (const a of c.running ?? []) {
    const on = a.plans[tier];
    if (on?.status === "renewing" && on.monthly !== null) out.renewing.push({ code: a.code, name: a.name, monthly: on.monthly, quantity: on.quantity, stopsAt: a.stopsAt });
    else if (on?.status === "included") out.included.push({ code: a.code, name: a.name });
    else out.ending.push({ code: a.code, name: a.name, stopsAt: a.stopsAt });
  }
  return out;
}

export const priceOf = (plan, interval) => (interval === "yearly" ? plan?.yearly : plan?.monthly) ?? null;

// same plan and interval, a bigger or smaller plan, or another interval: the words only; when it starts is the server's
export function changeOf(c, plan) {
  if (plan.tier === c.current.tier) return "same";
  const cur = c.plans.find((p) => p.tier === c.current.tier);
  if (!cur || !isCents(cur.monthly) || !isCents(plan.monthly)) return "other";
  return plan.monthly > cur.monthly ? "upgrade" : "downgrade";
}

// The add-ons the chosen plan allows: what can be added (a switch each), then one line for what it already includes.
// An add-on that keeps running shows the price it renews at and its quantity (D-331), and comes first.
export function addonRows(c, tier) {
  // what Stripe already bills with the plan is never also a switch: turning it on would bill it a second time (the server
  // leaves it out and refuses it too, ADDON_ACTIVE)
  const billed = new Set((c.otherItems ?? []).map((i) => i.code));
  const list = (c.addons[tier] ?? []).filter((a) => !billed.has(a.code));
  const { renewing } = runningOn(c, tier);
  const run = new Map(renewing.map((r) => [r.code, r]));
  const fromList = list.filter((a) => !a.included && !run.has(a.code));
  const runRows = renewing.map((r) => ({ ...(list.find((a) => a.code === r.code) ?? { code: r.code, name: r.name, desc: ADDON_WORDS[r.code]?.desc ?? "", icon: ADDON_WORDS[r.code]?.icon ?? "add_circle" }),
    name: r.name || list.find((a) => a.code === r.code)?.name || r.code, monthly: r.monthly, quantity: r.quantity, running: true, stopsAt: r.stopsAt, included: false }));
  return { paid: [...runRows, ...fromList.map((a) => ({ ...a, quantity: 1, running: false }))], included: list.filter((a) => a.included && !run.has(a.code)) };
}

// Stripe's quote for this choice (D-350): "ok", "expired" (past its valid_until: asked for again, never used, CodeAnt on
// #934), "invalid" (another plan or interval, or not whole cents) or "none"
export function quoteState(quote, choice, now = Date.now()) {
  if (!quote) return "none";
  if (!choice || quote.tier !== choice.tier || quote.interval !== choice.interval) return "invalid";
  if (!Number.isSafeInteger(quote.total_minor) || quote.total_minor <= 0 || !Number.isSafeInteger(quote.unused_credit_minor) || quote.unused_credit_minor < 0) return "invalid";
  const until = quote.valid_until == null ? NaN : Date.parse(quote.valid_until);
  if (quote.valid_until != null && (!Number.isFinite(until) || until <= now)) return "expired";
  return "ok";
}

// Stripe's quote for this choice (D-350), only while it is valid: the same plan and interval, whole cents, not run out
export function quoteFor(quote, choice, now = Date.now()) {
  return quoteState(quote, choice, now) === "ok" ? quote : null;
}

// D-350, CodeAnt on #934: the note on the choose step when Stripe's total moved at Pay (PRICE_CHANGED)
export function priceChangedWords(totalMinor) {
  return Number.isSafeInteger(totalMinor) && totalMinor > 0 ? `The total changed to ${usd(totalMinor)}. Please check it and agree again.` : null;
}

// The summary and the total the server will charge today: the plan's part as the server worked it out (its price less
// any unused days' credit), plus each add-on chosen for the same period at its listed price (monthly times 12 on
// yearly). Null when a figure is missing: Pay stays off, never a guessed total. D-350 (owner, 21 Dec 2026, "Stripe's
// exact total"): an upgrade renewing early takes the plan's part from Stripe's quote; without one the summary says it
// is not exact yet (exact false) and Pay stays off.
export function summaryOf(c, choice, quote = null) {
  const plan = c.plans.find((p) => p.tier === choice.tier);
  const planMinor = priceOf(plan, choice.interval);
  const x = plan?.choices?.[choice.interval];
  if (!plan || !isCents(planMinor) || !x) return null;
  const months = choice.interval === "yearly" ? 12 : 1;
  const { paid } = addonRows(c, plan.tier);
  const lines = paid.filter((a) => choice.addons.includes(a.code))
    .map((a) => ({ code: a.code, name: a.quantity > 1 ? `${a.name} (${a.quantity})` : a.name, minor: a.monthly * a.quantity * months, running: a.running }));
  // D-331: a running add-on switched off stops at the end of the period already paid for
  const stops = paid.filter((a) => a.running && !choice.addons.includes(a.code)).map((a) => ({ code: a.code, name: a.name, stopsAt: a.stopsAt }));
  const { included: nowIncluded, ending } = runningOn(c, plan.tier);
  const q = x.exact ? null : quoteFor(quote, choice);
  const planPart = q ? q.total_minor : x.totalMinor;
  const totalMinor = planPart + lines.reduce((n, l) => n + l.minor, 0);
  const others = (c.otherItems ?? []).map((i) => ({ code: i.key, name: i.name, minor: i.minor, running: true }));   // in planPart already
  const cur = c.plans.find((p) => p.tier === c.current.tier);
  return { plan, planMinor, lines: [...others, ...lines], stops, nowIncluded, ending, totalMinor, change: changeOf(c, plan), unit: choice.interval === "yearly" ? "/yr" : "/mo",
    starts: x.starts, startsAt: x.startsAt, dueAt: x.dueAt, creditMinor: q ? q.unused_credit_minor : x.creditMinor, creditDays: q ? 0 : x.creditDays,
    exact: x.exact || Boolean(q), currentName: cur?.name ?? tierLabel(c.current.tier) };
}

// Whether a plan is sold for an interval: the server's price and its choice for it (CodeAnt on #905)
export function offersInterval(c, tier, interval) {
  const plan = c?.plans?.find((p) => p.tier === tier);
  return Boolean(plan && isCents(priceOf(plan, interval)) && plan.choices?.[interval]);
}

// What the business already has, on its row in the add-ons list. The owner has no way to change these here or in Settings
// yet, so the words send them to us
export const billedWords = (i) => (i.quantity > 1 ? `You have ${i.quantity}, billed with your plan. Message us to add or stop one.` : "You have this now, billed with your plan. Message us to change it.");

// Why the other billing interval isn't offered while add-ons or extras are billed with the plan (null: it is offered)
export function intervalNote(c) {
  if (!c?.otherItems?.length || !c.current) return null;
  const here = c.current.interval, other = here === "yearly" ? "monthly" : "yearly";
  return `Your total includes ${c.otherItems.map((i) => `${i.name}, ${usd(i.minor)}`).join("; ")}. These are billed ${here} with your plan, so you can't switch to ${other} billing here. Message us and we'll help.`;
}

// What is wrong with a choice the page can't price, in words (the choose step stays, never a dead end)
export function choiceProblem(c, choice) {
  const plan = c?.plans?.find((p) => p.tier === choice?.tier);
  if (!plan) return "Choose a plan to see your total.";
  if (!offersInterval(c, choice.tier, choice.interval)) {
    const other = choice.interval === "yearly" ? "monthly" : "yearly";
    if (c.otherItems?.length && choice.interval !== c.current.interval) return intervalNote(c);
    return offersInterval(c, choice.tier, other)
      ? `${plan.name} isn't offered ${choice.interval}. Choose ${other} or another plan.`
      : `${plan.name} can't be renewed here right now. Choose another plan, or try again in a minute.`;
  }
  return "We couldn't price this choice. Choose another plan, or try again in a minute. You weren't charged.";
}

// Everything the server prices a checkout from: a new value means a new checkout, so a new idempotency key
// (CodeAnt on #905: a key kept for the whole visit made a changed choice answer the old checkout)
export function choiceSignature(c, choice) {
  return JSON.stringify([c?.kind ?? null, c?.periodStart ?? null, choice?.tier ?? null, choice?.interval ?? null, choice ? addonCodes(c, choice) : [], (c?.otherItems ?? []).map((i) => [i.code, i.minor])]);
}

// The "I agree" words the server rebuilds from its own figures (automatic payment is off here, so nothing recurs)
export const renewalConsent = (totalMinor) => consentText({ kind: "plan", todayMinor: totalMinor, autopay: false });

// The add-on codes the server takes: only ones the chosen plan prices (switching plans drops the rest). A running
// add-on named here is renewed; one left out stops at the period's end (D-331)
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

// D-350, CodeAnt on #934: the state of Stripe's exact total for the choice shown. Asking (no quote for this choice yet),
// failed (the words to show, and the page offers Try again), or nothing to ask (exact already). A failure is only this
// choice's: another tier or interval asks again.
// Try again keeps the failure shown while asking again (retrying: its words and a disabled Try again stay, so focus is
// kept on it).
// A quote that fails the checks is a failure too (Try again shows), and one past its valid_until is asked for again
// (CodeAnt on #934 at 5c3164300).
export const QUOTE_INVALID_WORDS = "We couldn't get the exact total right now. You weren't charged.";
// CodeAnt on #934 (5006536336): a quote that arrives already past its valid_until, or runs out while the page still
// needs one, is asked for again: fetchKey changes with the expiry, so the fetch fires again even though needsQuote was
// already true. Only one automatic ask per expiry (auto): a quote that comes back expired again is a failure with
// Try again, never a loop and never "Getting" forever. Try again is a person's ask, so the automatic count starts over.
export const QUOTE_EXPIRED_WORDS = "The exact total ran out before we could show it. You weren't charged.";
export function quoteView(base, quote, key, now = Date.now()) {
  if (!base || base.exact) return { needsQuote: false, failed: false, retrying: false, words: null, fetchKey: null, auto: 0 };
  const retrying = quote?.for === key && quote.retrying === true;
  if (quote?.for === key && quote.words) return { needsQuote: retrying, failed: true, retrying, words: quote.words, fetchKey: retrying ? "retry" : null, auto: 0 };
  if (quote?.for === key && quote.quote) {
    const [tier, interval] = String(key).split("|");
    const state = quoteState(quote.quote, { tier, interval }, now);
    if (state === "invalid") {
      return { needsQuote: retrying, failed: true, retrying, words: QUOTE_INVALID_WORDS, fetchKey: retrying ? "retry" : null, auto: 0 };
    }
    if (state === "expired") {
      if (retrying) return { needsQuote: true, failed: true, retrying, words: QUOTE_EXPIRED_WORDS, fetchKey: "retry", auto: 0 };
      if ((quote.auto ?? 0) >= 1) return { needsQuote: false, failed: true, retrying: false, words: QUOTE_EXPIRED_WORDS, fetchKey: null, auto: 0 };
      return { needsQuote: true, failed: false, retrying: false, words: null, fetchKey: `expired:${quote.quote.valid_until}`, auto: 1 };
    }
  }
  return { needsQuote: true, failed: false, retrying: false, words: null, fetchKey: "first", auto: 0 };
}

// "1 day", "2 days": the unused time taken off (CodeAnt nitpick on #934)
export const daysWords = (n) => `${n} ${Number(n) === 1 ? "day" : "days"}`;

// the price-changed alert is on screen (and takes focus) only on the choose step for the choice whose total moved,
// once Stripe's exact total is in; it can arrive after the owner was sent back (CodeAnt nitpick on #934)
export const priceAlertShown = ({ step, priceChanged, quoteKey, exact }) =>
  step === "choose" && priceChanged != null && priceChanged === quoteKey && Boolean(exact);

// the price-changed alert takes focus once per price-changed episode (each PRICE_CHANGED is a new one): not again when
// the owner picks another plan and comes back to the one whose total moved (CodeAnt on PR 936)
export const focusPriceAlert = ({ shown, episode, focused }) => Boolean(shown) && episode > 0 && episode !== focused;
