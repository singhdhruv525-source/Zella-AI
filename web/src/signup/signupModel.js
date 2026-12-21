// The self sign-up's rules on the screen side (ARCHITECTURE §10.21, D-324, D-333, D-334). Pure, so they are tested
// without a browser (tests/selfSignup.test.mjs). The server decides everything that matters (sql/zella_self_signup.sql):
// these only say which page to show, how a step is worded and how the server's answers are drawn.

// The numbered steps, in the order the owner approved (D-324, D-333); the welcome before them has no number.
export const STEPS = [
  { n: 1, key: "account", label: "Account", path: "/signup/account" },
  { n: 2, key: "consent", label: "Your calls", path: "/signup/consent" },
  { n: 3, key: "business", label: "Business", path: "/signup/business" },
  { n: 4, key: "teach", label: "Teach Ava", path: "/signup/teach" },
  { n: 5, key: "voice", label: "Receptionist", path: "/signup/voice" },
  { n: 6, key: "plan", label: "Plan", path: "/signup/plan" },
  { n: 7, key: "review", label: "Review", path: "/signup/review" },
  { n: 8, key: "pay", label: "Payment", path: "/signup/pay" },
  { n: 9, key: "setup", label: "Setup", path: null },
];
const BY_KEY = Object.fromEntries(STEPS.map((s) => [s.key, s]));

// minutes left as each step opens, counting down (owner, 21 Dec 2026: "About N minutes left")
const LEFT = { account: 10, consent: 9, business: 8, teach: 7, voice: 4, plan: 3, review: 2, pay: 2, setup: 1 };
export const minutesLeft = (step) => LEFT[step] ?? null;
export const stepNumber = (step) => BY_KEY[step]?.n ?? 0;

// the page an address opens: "welcome", a step key, or null (not a sign-up address)
export function stepFromPath(pathname) {
  const path = String(pathname || "").replace(/\/+$/, "") || "/";
  if (path === "/signup") return "welcome";
  const step = STEPS.find((s) => s.path === path);
  return step ? step.key : null;
}
export const pathOf = (step) => (step === "welcome" ? "/signup" : BY_KEY[step]?.path ?? "/signup");

// zella_signup_status's "next" as a page: the furthest step the person may open
const NEXT_STEP = { start: "account", consent: "consent", business: "business", teach: "teach", voice: "voice", plan: "plan",
  review: "review", payment: "pay", wait: "pay" };
export const nextStep = (next) => NEXT_STEP[next] ?? "account";

// Which page to show for an address, given the person's sign-in and the server's status:
//   { page: "closed" }   self sign-up is off (self_signup_live)
//   { page, redirect }   redirect: the address to replace the current one with (a step not reached yet opens the
//                        furthest one the server allows; a signed out person on a step goes to the account step)
export function decidePage(requested, { signedIn, status }) {
  const want = requested ?? "welcome";
  if (status && status.available === false) return { page: "closed" };
  if (want === "welcome") return { page: "welcome" };
  if (!signedIn) return want === "account" ? { page: "account" } : { page: "account", redirect: pathOf("account") };
  if (!status) return { page: want };
  // signed in without an open application: the account step starts it (or offers "Add another business")
  if (!status.application) return want === "account" ? { page: "account" } : { page: "account", redirect: pathOf("account") };
  const furthest = nextStep(status.next);
  if (want === "account") return { page: furthest, redirect: pathOf(furthest) };
  if (stepNumber(want) > stepNumber(furthest)) return { page: furthest, redirect: pathOf(furthest) };
  return { page: want };
}

// The server's refusals, in words (never a code on screen). Anything unknown is a plain "try again".
const WORDS = {
  NOT_SAVED: "Some parts weren't saved yet. Use Try again, then continue.",
  SELF_SIGNUP_OFF: "Signups aren't open yet. Talk to Zella Voice to get started.",
  NOT_SIGNED_IN: "Your sign in ended. Sign in again to carry on.",
  RATE_LIMITED: "Too many tries in a short time. Wait a minute and try again.",
  NO_APPLICATION: "We couldn't find your signup. Start again from the first step.",
  STEP_CLOSED: "This part is already done. Your payment and setup come next.",
  STEP_NOT_READY: "Finish the earlier steps first.",
  ADMIN_ACCOUNT: "This is a Zella Voice admin account. Sign up your business with a different email.",
  CONSENT_CHANGED: "The text changed while you were reading it. Read the new version and agree again.",
  CONSENT_REQUIRED: "Please agree to continue.",
  CONSENT_TEXT_MISSING: "This text isn't ready yet. Try again later.",
  NAME_REQUIRED: "Add your business name.",
  INDUSTRY_NOT_FOUND: "Choose your industry.",
  INDUSTRY_NEEDS_TEAM: "This industry needs a few extra checks, so our team sets it up with you. Talk to Zella Voice.",
  BAD_TIMEZONE: "Choose your time zone.",
  KEY_USED: "Something went wrong saving your business. Refresh the page and try again.",
  KEY_REQUIRED: "Something went wrong saving your business. Refresh the page and try again.",
  TOO_LARGE: "That's more than we can save at once. Shorten it and try again.",
  SERVICES_REQUIRED: "Add at least one service first.",
  BAD_SECTION: "That part couldn't be saved. Refresh the page and try again.",
  VOICE_NOT_APPROVED: "That voice isn't available any more. Choose another one.",
  BAD_LANGUAGES: "Choose English, Spanish or both.",
  RECEPTIONIST_NAME_REQUIRED: "Give your receptionist a name, up to 40 characters.",
  GREETING_TOO_LONG: "Keep the greeting to 300 characters or fewer.",
  BAD_LOCATIONS: "Choose one location or several.",
  PLAN_NOT_OFFERED: "That plan isn't offered here. Choose Core, Nova or Apex, or talk to Zella Voice.",
  BAD_INTERVAL: "Choose monthly or yearly.",
  ADDON_NOT_OFFERED: "One of your add-ons isn't available on this plan. Turn it off and try again.",
  REVIEW_CHANGED: "Something changed since this page opened. Check it again, then continue.",
  // payment (billing-api signup_checkout_start; sql/zella_signup_checkout.sql)
  REVIEW_STALE: "Something changed since your review. Check it again, then pay. You weren't charged.",
  PAYMENTS_NOT_LIVE: "Payments aren't switched on yet. You weren't charged.",
  CONSENT_MISMATCH: "The words changed. Please tick the box again. You weren't charged.",
  PLAN_CHANGED: "Your plan or an add-on isn't sold this way any more. Choose your plan again. You weren't charged.",
  PAYMENT_HELD: "Zella Voice is checking your payment before your setup opens. Please don't pay again; we'll email you.",
  PRICE_CHANGED: "The price changed since this page opened. Check the new total, then tick I agree again. You weren't charged.",
  CHECKOUT_NOT_READY: "We couldn't open the payment form. Please try again in a minute. You weren't charged.",
  CHECKOUT_EXPIRED: "This payment form expired. You weren't charged. Try again for a new one.",
  PAYMENTS_MISCONFIGURED: "Payments can't open right now. You weren't charged. We've been alerted.",
  TOO_MANY: "Too many tries in a short time. Wait a minute and try again.",
};
export function signupError(error) {
  const text = String(error?.message ?? error ?? "");
  const code = Object.keys(WORDS).find((k) => text.includes(k));
  return code ? WORDS[code] : "Something went wrong. Check your connection and try again.";
}
export const errorCode = (error) => Object.keys(WORDS).find((k) => String(error?.message ?? error ?? "").includes(k)) ?? null;

// sha256 of the exact text shown, in hex (the consent record: the server refuses any other text)
export async function sha256Hex(text) {
  const bytes = new TextEncoder().encode(String(text));
  const digest = await globalThis.crypto.subtle.digest("SHA-256", bytes);
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

export const money = (cents) => `$${(Math.round(Number(cents)) / 100).toLocaleString("en-US", { minimumFractionDigits: Number(cents) % 100 ? 2 : 0, maximumFractionDigits: 2 })}`;
const count = (n) => Number(n).toLocaleString("en-US");

// a plan card's lines, from the server's limits (anything missing is left out, never guessed)
export function planLines(limits = {}) {
  const v = (k) => limits[k];
  const n = (k, one, many) => (v(k) === "unlimited" ? `Unlimited ${many}` : v(k) === undefined ? null : `${count(v(k))} ${Number(v(k)) === 1 ? one : many}`);
  const lines = [];
  if (v("minutes") !== undefined) lines.push(v("minutes") === "unlimited" ? "Unlimited AI call minutes" : `${count(v("minutes"))} AI call minutes a month`);
  if (v("texts") !== undefined || v("emails") !== undefined) {
    lines.push([n("texts", "text", "texts"), n("emails", "email", "emails")].filter(Boolean).join(" and ") + " a month");
  }
  const where = [n("phone_numbers_included", "phone number", "phone numbers"), n("locations_included", "location", "locations")].filter(Boolean);
  if (where.length) lines.push(where.join(" and "));
  const users = n("users", "team member", "team members");
  if (users) lines.push(users);
  if (v("concurrent_calls") !== undefined) lines.push(v("concurrent_calls") === "unlimited" ? "Unlimited calls at the same time" : `${count(v("concurrent_calls"))} calls at the same time`);
  const voices = n("ai_voices", "voice to choose from", "voices to choose from");
  if (voices) lines.push(voices);
  const contacts = n("crm_contacts", "CRM contact", "CRM contacts");
  if (contacts) lines.push(contacts);
  if (v("recording_retention_days") !== undefined && v("recording_retention_days") !== 0) {
    lines.push(v("recording_retention_days") === "unlimited" ? "Recordings kept" : `Recordings kept ${count(v("recording_retention_days"))} days`);
  }
  return lines;
}

// the add-ons a plan may have: the ones to switch on (a price) and the ones it already includes
export function planAddons(plan) {
  const list = Array.isArray(plan?.addons) ? plan.addons : [];
  return { priced: list.filter((a) => a.availability === "price"), included: list.filter((a) => a.availability === "included") };
}

// Total today and what follows, from the price list the server sent (display only: payment charges the server's amount)
export function totals(plan, interval, addonCodes = []) {
  if (!plan) return null;
  const yearly = interval === "yearly" && plan.yearly_cents;
  const planCents = yearly ? Number(plan.yearly_cents) : Number(plan.monthly_cents);
  const { priced } = planAddons(plan);
  const chosen = priced.filter((a) => addonCodes.includes(a.code));
  const addonsMonthly = chosen.reduce((s, a) => s + Number(a.price_cents), 0);
  return { planCents, setupCents: Number(plan.setup_cents), chosen, addonsMonthly,
    today: planCents + Number(plan.setup_cents) + addonsMonthly, unit: yearly ? "yr" : "mo" };
}
// "save 17%": the yearly price against twelve months, from the server's prices
export function yearlySaving(plans = []) {
  const best = plans.filter((p) => p.yearly_cents).map((p) => 1 - Number(p.yearly_cents) / (12 * Number(p.monthly_cents)));
  return best.length ? Math.round(Math.max(...best) * 100) : 0;
}

// The seven things Ava learns (D-333, the owner's words). fields: the columns a row has; text: a free text part.
export const TEACH = [
  { key: "services", icon: "home_repair_service", title: "What you do and what it costs", add: "Add a service",
    fields: [["name", "Service"], ["price", "Price, for example From $149"]], empty: "No services yet. Add your first one.", required: true },
  { key: "hours", icon: "schedule", title: "When you're open", add: "Add hours",
    fields: [["days", "Days, for example Monday to Friday"], ["hours", "Hours, for example 8:00 AM to 6:00 PM"]], empty: "No hours yet." },
  { key: "service_area", icon: "map", title: "Where you work", add: "Add a place", later: true,
    fields: [["place", "Town or area"]], text: ["note", "For example: Austin and 25 miles around"], empty: "No areas yet." },
  { key: "questions", icon: "quiz", title: "What callers ask", description: "And what Ava says back.", add: "Add a question",
    fields: [["q", "Question"], ["a", "Ava's answer"]], empty: "No questions yet." },
  { key: "emergencies", icon: "emergency", title: "When it's an emergency", description: "What counts as urgent, and what Ava does.", add: "Add an emergency",
    fields: [["kind", "For example: Burst pipe"]], text: ["then", "Then Ava: for example, puts the caller through to the person on call"], empty: "No emergencies yet." },
  { key: "transfers", icon: "phone_forwarded", title: "Who Ava passes calls to", description: "And when.", add: "Add a person",
    fields: [["name", "Name and role"], ["when", "When, for example Emergencies, any time"]], empty: "No one yet. Ava takes a message instead." },
  { key: "never_say", icon: "block", title: "Things Ava never says", description: "Whatever the caller asks.", add: "Add a rule", later: true,
    fields: [["rule", "For example: Never promise a same day visit"]], empty: "No rules yet." },
];
export const emptyContent = (section) => ({ items: [], ...(section.text ? { [section.text[0]]: "" } : {}) });
export function cleanContent(section, content) {
  const items = (Array.isArray(content?.items) ? content.items : [])
    .map((row) => Object.fromEntries(section.fields.map(([k]) => [k, String(row?.[k] ?? "").trim()])))
    .filter((row) => Object.values(row).some(Boolean));
  const out = { items };
  if (section.text) out[section.text[0]] = String(content?.[section.text[0]] ?? "").trim();
  return out;
}
export const contentEmpty = (section, content) => cleanContent(section, content).items.length === 0
  && !(section.text && cleanContent(section, content)[section.text[0]]);
export const knownCount = (teach = {}) => TEACH.filter((s) => teach?.[s.key]?.confirmed).length;

// A short summary of each part, for Review ("5 services", "3 answers")
export function teachSummary(section, content) {
  const c = cleanContent(section, content);
  const n = c.items.length;
  const word = { services: ["service", "services"], hours: ["line of hours", "lines of hours"], service_area: ["area", "areas"],
    questions: ["answer", "answers"], emergencies: ["kind", "kinds"], transfers: ["person", "people"], never_say: ["rule", "rules"] }[section.key];
  const base = n ? `${n} ${n === 1 ? word[0] : word[1]}` : "None yet";
  return section.text && c[section.text[0]] ? `${base}. ${c[section.text[0]]}` : base;
}

// US states and their main time zone (from the address; the person can change it)
const ZONES = {
  "America/New_York": ["CT", "DE", "DC", "FL", "GA", "IN", "KY", "ME", "MD", "MA", "MI", "NH", "NJ", "NY", "NC", "OH", "PA", "RI", "SC", "VT", "VA", "WV"],
  "America/Chicago": ["AL", "AR", "IL", "IA", "KS", "LA", "MN", "MS", "MO", "NE", "ND", "OK", "SD", "TN", "TX", "WI"],
  "America/Denver": ["CO", "MT", "NM", "UT", "WY", "ID"],
  "America/Phoenix": ["AZ"],
  "America/Los_Angeles": ["CA", "NV", "OR", "WA"],
  "America/Anchorage": ["AK"],
  "Pacific/Honolulu": ["HI"],
};
export const TIME_ZONES = [["America/New_York", "Eastern Time"], ["America/Chicago", "Central Time"], ["America/Denver", "Mountain Time"],
  ["America/Phoenix", "Arizona Time"], ["America/Los_Angeles", "Pacific Time"], ["America/Anchorage", "Alaska Time"], ["Pacific/Honolulu", "Hawaii Time"]];
export const STATES = Object.values(ZONES).flat().sort();
export function zoneForState(state) {
  const s = String(state || "").trim().toUpperCase();
  return Object.keys(ZONES).find((z) => ZONES[z].includes(s)) ?? null;
}
export const zoneLabel = (zone) => TIME_ZONES.find(([z]) => z === zone)?.[1] ?? zone;

// a website as people type it, made into an address the server can keep (no scheme, no path)
export function cleanWebsite(v) {
  const s = String(v || "").trim().toLowerCase().replace(/^https?:\/\//, "").replace(/^www\./, "").replace(/\/.*$/, "");
  return /^[a-z0-9-]+(\.[a-z0-9-]+)+$/.test(s) ? s : s ? null : "";
}
// a business name guessed from a website ("examplepipepros.com" -> "Examplepipepros"), only to prefill an empty field
export function nameFromWebsite(site) {
  const host = cleanWebsite(site);
  if (!host) return "";
  const word = host.split(".")[0].replace(/-/g, " ");
  return word.replace(/\b\w/g, (c) => c.toUpperCase());
}

// the voice step's languages: "en", "es" or "en+es" on screen, the server takes a list
export const LANGUAGE_CHOICES = [["en", "English"], ["es", "Spanish"], ["en+es", "English and Spanish"]];
export const languageList = (v) => (v === "en+es" ? ["en", "es"] : v === "es" ? ["es"] : ["en"]);
// the greeting Ava starts with, until the owner writes their own (they can always change it)
export const defaultGreeting = (business, name = "Ava") =>
  `Thanks for calling ${String(business || "").trim() || "us"}, this is ${String(name || "").trim() || "Ava"}. How can I help you today?`;
export const NAME_MAX = 40, GREETING_MAX = 300;

export const languageValue = (list) => (Array.isArray(list) && list.includes("en") && list.includes("es") ? "en+es" : Array.isArray(list) && list[0] === "es" ? "es" : "en");

// The Payment step (§10.21 step 8): the approved words (D-329, the same text the server rebuilds) and the refund
// promise (D-323). The words carry no figures: the amounts are on the same page, from the server.
export const AUTOPAY_WORDS = "I agree to the Terms and Privacy Policy and authorize Zella Voice to charge my saved card for my plan on each renewal date, until I turn automatic payment off or cancel.";
export const REFUND_PROMISE = "No free trial. If Zella Voice can't approve your business, you get everything back, setup fee included.";
// the summary from the server's quote (zella_signup_checkout_quote): never from the browser's own sums
export function quoteLines(quote, planName) {
  if (!quote || !Number.isFinite(Number(quote.total_minor))) return null;
  const yearly = quote.interval === "yearly";
  const lines = [[`${planName ?? quote.tier}, ${yearly ? "yearly" : "monthly"}`, money(quote.plan_minor)], ["One time setup", money(quote.setup_minor)]];
  for (const a of Array.isArray(quote.addons) ? quote.addons : []) lines.push([a.name ?? a.code, `+${money(a.amount_minor)}/${yearly ? "yr" : "mo"}`]);
  return { lines, total: money(quote.total_minor), renewal: `${money(quote.renewal_minor)}/${yearly ? "yr" : "mo"}` };
}
// what billing-api's signup_checkout_return says, as the page's state (paid only when the server says paid)
export function paymentState(signup) {
  const p = signup?.payment;
  return p === "paid" ? "paid" : p === "needs_review" ? "held" : p === "processing" ? "checking" : p === "open" || p === "preparing" ? "open" : "not_started";
}

// Teach Ava's saves, one line per section (CodeAnt on #919): a section's saves run one after the other in the order they
// were asked for, so the confirm save always lands after a pending debounced save and an older save can never overwrite a
// newer one. Sections don't wait for each other. idle() waits until every queue is empty, including saves asked for while
// it waits (an edit made while leaving is flushed, never lost).
export function saveQueue() {
  const tails = new Map();
  const pending = new Set();
  return {
    run(key, job) {
      const prev = tails.get(key) ?? Promise.resolve();
      const next = prev.catch(() => {}).then(() => job());
      const tail = next.catch(() => {});
      tails.set(key, tail);
      pending.add(tail);
      tail.finally(() => { pending.delete(tail); if (tails.get(key) === tail) tails.delete(key); });
      return next;
    },
    async idle() {
      while (pending.size) await Promise.all([...pending]);
    },
  };
}
