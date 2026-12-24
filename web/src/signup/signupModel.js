// The self sign-up's rules on the screen side (ARCHITECTURE §10.21, D-324, D-333, D-334). Pure, so they are tested
// without a browser (tests/selfSignup.test.mjs). The server decides everything that matters (sql/zella_self_signup.sql):
// these only say which page to show, how a step is worded and how the server's answers are drawn.
import { hoursProblem } from "../wizard/stepSaves.js";
import { RECEPTIONIST } from "../receptionistName.js";

// The numbered steps, in the order the owner approved (D-324, D-333); the welcome before them has no number.
export const STEPS = [
  { n: 1, key: "account", label: "Account", path: "/signup/account" },
  { n: 2, key: "consent", label: "Your calls", path: "/signup/consent" },
  { n: 3, key: "business", label: "Business", path: "/signup/business" },
  { n: 4, key: "teach", label: `Teach ${RECEPTIONIST}`, path: "/signup/teach" },
  { n: 5, key: "voice", label: "Receptionist", path: "/signup/voice" },
  { n: 6, key: "plan", label: "Plan", path: "/signup/plan" },
  { n: 7, key: "review", label: "Review", path: "/signup/review" },
  { n: 8, key: "pay", label: "Payment", path: "/signup/pay" },
  { n: 9, key: "setup", label: "Setup", path: "/signup/checklist" },
];
const BY_KEY = Object.fromEntries(STEPS.map((s) => [s.key, s]));

// after Submit: "We're looking over your business" (no step number)
export const WAITING_PATH = "/signup/status";

// minutes left as each step opens, counting down (owner, 21 Dec 2026: "About N minutes left")
const LEFT = { account: 10, consent: 9, business: 8, teach: 7, voice: 4, plan: 3, review: 2, pay: 2, setup: 1 };
export const minutesLeft = (step) => LEFT[step] ?? null;
export const stepNumber = (step) => BY_KEY[step]?.n ?? 0;

// the page an address opens: "welcome", a step key, or null (not a sign-up address)
export function stepFromPath(pathname) {
  const path = String(pathname || "").replace(/\/+$/, "") || "/";
  if (path === "/signup") return "welcome";
  if (path === WAITING_PATH) return "waiting";
  const step = STEPS.find((s) => s.path === path);
  return step ? step.key : null;
}
export const pathOf = (step) => (step === "welcome" ? "/signup" : step === "waiting" ? WAITING_PATH : BY_KEY[step]?.path ?? "/signup");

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
  // the Waiting screen reads its own answer (the decision comes after the application closes)
  if (!status.application && want === "waiting") return { page: "waiting" };
  if (!status.application) return want === "account" ? { page: "account" } : { page: "account", redirect: pathOf("account") };
  // paid: the setup checklist (step 9); submitted: the Waiting screen, and nothing before it can change
  const st = status.application.status;
  if (st === "submitted") return want === "waiting" ? { page: "waiting" } : { page: "waiting", redirect: WAITING_PATH };
  const paid = CHECKLIST_STATES.includes(st);
  const furthest = paid ? "setup" : nextStep(status.next);
  // after payment (D-339) the answers stay open until approval and the plan shows locked; the review is done, so it
  // opens the checklist (the payment page stays: it shows "Paid" and the way on to setup)
  if (paid && want === "review") return { page: "setup", redirect: pathOf("setup") };
  if (want === "waiting") return { page: furthest, redirect: pathOf(furthest) };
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
  STEP_CLOSED: "Your plan is set. You can change it from Billing once you're live.",
  HOLD_ACTIVE: "The earlier hold on your card is still being released. Try again in a minute. You weren't charged.",
  HOLD_RELEASED: "The hold on this card ended. The owner needs to pay again before it can be approved.",
  TOP_QUESTIONS_REQUIRED: "Add one to three questions callers ask, each with its answer.",
  UNDER_REVIEW: "We're reviewing your business, so nothing can change right now. If we need anything, we'll show it here.",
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
  PAYMENT_HELD: "Zella Voice is checking your payment before your setup opens. Please don't pay again. This page shows the answer.",
  PRICE_CHANGED: "The price changed since this page opened. Check the new total, then tick I agree again. You weren't charged.",
  CHECKOUT_NOT_READY: "We couldn't open the payment form. Please try again in a minute. You weren't charged.",
  CHECKOUT_EXPIRED: "This payment form expired. You weren't charged. Try again for a new one.",
  PAYMENTS_MISCONFIGURED: "Payments can't open right now. You weren't charged. We've been alerted.",
  TOO_MANY: "Too many tries in a short time. Wait a minute and try again.",
  // the setup checklist (sql/zella_signup_checklist.sql)
  ALREADY_SUBMITTED: "We're reviewing your business. You've sent it for review already.",
  CHECKLIST_INCOMPLETE: "Finish your ID, phone and notifications first.",
  // steps Zella Voice filled in (D-348, sql/zella_signup_drafts.sql)
  CONFIRM_ZELLA_VOICE_STEPS: "Zella Voice filled in some steps for you. Check them at the top of this page, then press Submit again.",
  NOT_MARKED: "That step is already checked. Refresh the page.",
  BAD_AREA_CODE: "Enter a 3 digit US area code, like 512.",
  BAD_PHONE: "Enter a 10 digit US phone number.",
  BAD_CARRIER: "Choose your phone company.",
  BAD_FORWARD_WHEN: "Choose when calls should forward.",
  BAD_CHOICE: "Choose a new number or keep your number.",
  TEXTS_NOT_AVAILABLE: "Text message alerts are coming soon. Choose email or the app for now.",
  CHANNEL_REQUIRED: "Turn on email or the app, so we can reach you.",
  EVENTS_REQUIRED: "Choose at least one thing to hear about.",
  BAD_EVENT: "That choice isn't available. Refresh the page and try again.",
  TEST_CALLS_OFF: "Test calls open soon. You can submit without one.",
  TEST_CALL_LIMIT: "That's 3 test calls today. You can try again tomorrow, or submit without one.",
  UPLOAD_NOT_ALLOWED: "Your ID is already checked. Nothing more to send.",
  NOT_ALLOWED: "This upload isn't for your signup. Refresh the page and try again.",
  INVALID_INPUT: "That file didn't go through. Try again with a JPG, PNG, WEBP, HEIC or PDF up to 10 MB.",
};
// the longest code found in the message wins (UPLOAD_NOT_ALLOWED over NOT_ALLOWED); an edge function's code is read too
export const errorCode = (error) => {
  const text = `${error?.code ?? ""} ${error?.message ?? error ?? ""}`;
  return Object.keys(WORDS).filter((k) => text.includes(k)).sort((a, b) => b.length - a.length)[0] ?? null;
};
export function signupError(error) {
  const code = errorCode(error);
  return code ? WORDS[code] : "Something went wrong. Check your connection and try again.";
}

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

// "save 17%": the yearly price against twelve months, from the server's prices
export function yearlySaving(plans = []) {
  const best = plans.filter((p) => p.yearly_cents).map((p) => 1 - Number(p.yearly_cents) / (12 * Number(p.monthly_cents)));
  return best.length ? Math.round(Math.max(...best) * 100) : 0;
}

// The seven things the receptionist learns (D-333, the owner's words). fields: the columns a row has; text: a free text part.
export const TEACH = [
  { key: "services", icon: "home_repair_service", title: "What you do and what it costs", add: "Add a service",
    fields: [["name", "Service"], ["price", "Price, for example From $149"]], empty: "No services yet. Add your first one.", required: true },
  // Create Business's day by day hours picker (owner, 22 Dec 2026, D-351): real opening times, the wizard's own shape
  { key: "hours", icon: "schedule", title: "When you're open", kind: "days", fields: [], empty: "No hours yet." },
  { key: "service_area", icon: "map", title: "Where you work", add: "Add a place", later: true,
    fields: [["place", "Town or area"]], text: ["note", "For example: Austin and 25 miles around"], empty: "No areas yet." },
  { key: "questions", icon: "quiz", title: "What callers ask", description: `And what ${RECEPTIONIST} says back.`, add: "Add a question",
    fields: [["q", "Question"], ["a", `${RECEPTIONIST}'s answer`]], empty: "No questions yet." },
  { key: "emergencies", icon: "emergency", title: "When it's an emergency", description: `What counts as urgent, and what ${RECEPTIONIST} does.`, add: "Add an emergency",
    fields: [["kind", "For example: Burst pipe"]], text: ["then", `Then ${RECEPTIONIST}: for example, puts the caller through to the person on call`], empty: "No emergencies yet." },
  { key: "transfers", icon: "phone_forwarded", title: `Who ${RECEPTIONIST} passes calls to`, description: "And when.", add: "Add a person",
    fields: [["name", "Name and role"], ["when", "When, for example Emergencies, any time"]], empty: `No one yet. ${RECEPTIONIST} takes a message instead.` },
  { key: "never_say", icon: "block", title: `Things ${RECEPTIONIST} never says`, description: "Whatever the caller asks.", add: "Add a rule", later: true,
    fields: [["rule", "For example: Never promise a same day visit"]], empty: "No rules yet." },
];
// D-340: the quick Teach the receptionist step before payment: the top questions callers ask (one to three, each with its answer).
// The seven parts above move to the setup checklist.
export const TOP_QUESTIONS = { key: "top_questions", icon: "quiz", title: "The top questions callers ask", description: `And what ${RECEPTIONIST} says back. One to three is plenty for now.`,
  add: "Add a question", fields: [["question", "Question, for example Do you fix water heaters?"], ["answer", `${RECEPTIONIST}'s answer, for example Yes, same day`]],
  empty: "No questions yet. Add the one you hear most.", required: true, max: 3, both: true };
export const quickDone = (teach = {}) => Boolean(teach?.top_questions?.confirmed);
// the week as the hours picker holds it (wizard/options.js emptyHours), and a saved week read back the same way
export const HOUR_DAYS = ["mon", "tue", "wed", "thu", "fri", "sat", "sun"];
export const emptyWeek = () => Object.fromEntries(HOUR_DAYS.map((d) => [d, { closed: false, open: "", close: "", extra: [] }]));
const hm = (t) => (/^\d{2}:\d{2}/.test(String(t ?? "")) ? String(t).slice(0, 5) : "");
export function cleanWeek(days) {
  const src = days && typeof days === "object" ? days : {};
  return Object.fromEntries(HOUR_DAYS.map((d) => {
    const h = src[d] && typeof src[d] === "object" ? src[d] : {};
    if (h.closed === true) return [d, { closed: true, open: "", close: "", extra: [] }];
    const extra = (Array.isArray(h.extra) ? h.extra : []).map((r) => ({ open: hm(r?.open), close: hm(r?.close) })).filter((r) => r.open || r.close);
    return [d, { closed: false, open: hm(h.open), close: hm(h.close), extra }];
  }));
}
// what's wrong with a week, in Create Business's words (wizard/stepSaves.js hoursProblem), "" when nothing is
export const weekProblem = (days) => hoursProblem(cleanWeek(days));
// why "That's right" is off for a week, always in words: Create Business's problem, else, for a week with no day that has
// both times yet, what to do first (CodeAnt on PR 940); "" once the week is real opening times
export const hoursReason = (days) => weekProblem(days) || (openDays(days) === 0 ? "Set the opening and closing times for at least one day." : "");
export const openDays = (days) => HOUR_DAYS.filter((d) => { const h = cleanWeek(days)[d]; return !h.closed && h.open && h.close; }).length;
export const emptyContent = (section) => (section.kind === "days" ? { days: emptyWeek() } : { items: [], ...(section.text ? { [section.text[0]]: "" } : {}) });
export function cleanContent(section, content) {
  if (section.kind === "days") return { days: cleanWeek(content?.days) };
  const items = (Array.isArray(content?.items) ? content.items : [])
    .map((row) => Object.fromEntries(section.fields.map(([k]) => [k, String(row?.[k] ?? "").trim()])))
    .filter((row) => Object.values(row).some(Boolean));
  const out = { items };
  if (section.text) out[section.text[0]] = String(content?.[section.text[0]] ?? "").trim();
  return out;
}
export const contentEmpty = (section, content) => (section.kind === "days" ? openDays(content?.days) === 0 : cleanContent(section, content).items.length === 0
  && !(section.text && cleanContent(section, content)[section.text[0]]));
export const knownCount = (teach = {}) => TEACH.filter((s) => teach?.[s.key]?.confirmed).length;

// A short summary of each part, for Review ("5 services", "3 answers")
export function teachSummary(section, content) {
  if (section.kind === "days") { const n = openDays(content?.days); return n ? `Open ${n} ${n === 1 ? "day" : "days"} a week` : "None yet"; }
  const c = cleanContent(section, content);
  const n = c.items.length;
  const word = { services: ["service", "services"], hours: ["line of hours", "lines of hours"], service_area: ["area", "areas"],
    questions: ["answer", "answers"], emergencies: ["kind", "kinds"], transfers: ["person", "people"], never_say: ["rule", "rules"],
    top_questions: ["question", "questions"] }[section.key];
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
// the greeting the receptionist starts with, until the owner writes their own (they can always change it)
export const defaultGreeting = (business, name = RECEPTIONIST) =>
  `Thanks for calling ${String(business || "").trim() || "us"}, this is ${String(name || "").trim() || RECEPTIONIST}. How can I help you today?`;
export const NAME_MAX = 40, GREETING_MAX = 300;

export const languageValue = (list) => (Array.isArray(list) && list.includes("en") && list.includes("es") ? "en+es" : Array.isArray(list) && list[0] === "es" ? "es" : "en");

// The Payment step (§10.21 step 8): the approved words (D-329, the same text the server rebuilds) and the refund
// promise (D-323). The words carry no figures: the amounts are on the same page, from the server.
export const AUTOPAY_WORDS = "I agree to the Terms and Privacy Policy and authorize Zella Voice to charge my saved card for my plan on each renewal date, until I turn automatic payment off or cancel.";
// D-340: a card hold, charged only at approval (the same words as zella_signup_refund_promise in sql/zella_signup_hold.sql)
export const REFUND_PROMISE = "No free trial. We hold this amount on your card and charge it only when Zella Voice approves your business. If we can't approve it, we release the hold and you aren't charged.";
// the summary from the server's quote (zella_signup_checkout_quote): never from the browser's own sums
export function quoteLines(quote, planName) {
  if (!quote || !Number.isFinite(Number(quote.total_minor))) return null;
  const yearly = quote.interval === "yearly";
  const lines = [[`${planName ?? quote.tier}, ${yearly ? "yearly" : "monthly"}`, money(quote.plan_minor)], ["One time setup", money(quote.setup_minor)]];
  for (const a of Array.isArray(quote.addons) ? quote.addons : []) lines.push([a.name ?? a.code, `+${money(a.amount_minor)}/${yearly ? "yr" : "mo"}`]);
  return { lines, total: money(quote.total_minor), renewal: `${money(quote.renewal_minor)}/${yearly ? "yr" : "mo"}` };
}
// what billing-api's signup_checkout_return says, as the page's state (held or paid only when the server says so):
// "authorized" is the card hold (D-340: held, not charged); "held" is a payment that needs Zella Voice's check;
// "released" a hold that ended (pay again)
export function paymentState(signup) {
  const p = signup?.payment;
  return p === "paid" ? "paid" : p === "held" ? "authorized" : p === "released" ? "released" : p === "needs_review" ? "held"
    : p === "processing" ? "checking" : p === "open" || p === "preparing" ? "open" : "not_started";
}
// the payment page's state from the server's own answer (CodeAnt on #929): application.hold.state (held, ending,
// released, captured; sql/zella_signup_hold.sql) or, with no hold, a payment from before the hold (status paid).
// held: a valid hold; released: pay again; paid: charged; none: nothing yet (the next payment is a hold, D-340)
export function payKind(app) {
  const h = app?.hold?.state;
  if (h === "held" || h === "ending") return "held";
  if (h === "released") return "released";
  if (h === "captured" || h === "paid") return "paid";
  return app?.status === "paid" ? "paid" : "none";
}
// money from minor units, as the page writes it: $1,248 or $1,248.50
export const dollars = (minor) => (typeof minor === "number" && Number.isFinite(minor)
  ? `$${(minor / 100).toLocaleString("en-US", { minimumFractionDigits: minor % 100 ? 2 : 0, maximumFractionDigits: 2 })}` : "");
// the hold in words, for the payment page, the checklist and the Waiting screen (US dates, the viewer's zone)
export function holdWords(hold, timeZone, now = new Date()) {
  if (!hold) return null;
  const by = hold.deadline ? new Date(hold.deadline).toLocaleDateString("en-US", { weekday: "long", month: "short", day: "numeric", timeZone }) : null;
  const amount = dollars(hold.amount_minor);
  if (hold.state === "released" || hold.released_reason) {
    return hold.approved || hold.released_reason === "hold_lapsed"
      ? "Zella Voice approved your business, but the hold on your card ended before we could charge it. You weren't charged. Pay again and we charge it right away."
      : "We couldn't review your business in time, so we released the hold on your card. You weren't charged. You can pay again to continue.";
  }
  if (hold.state === "captured") return `${amount ? `${amount} charged` : "Charged"} now that Zella Voice approved your business.`;
  const ending = hold.deadline && new Date(hold.deadline).getTime() - now.getTime() < 48 * 3600 * 1000;
  return `${amount ? `${amount} held` : "Held"} on your card, not charged.${by ? ` Finish and send your checklist by ${by}${ending ? ", soon" : ""}.` : ""} It's charged only when Zella Voice approves your business.`;
}

// Teach the receptionist's saves, one line per section (CodeAnt on #919): a section's saves run one after the other in the order they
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

/* ---------------- Step 9: the setup checklist and the Waiting screen (sql/zella_signup_checklist.sql) ---------------- */

// the application states that open the checklist (paid; all required done; Zella Voice asked for changes)
export const CHECKLIST_STATES = ["paid", "held", "checklist_done", "changes_requested"];
export const REVIEW_MINUTES = 10;   // owner, 21 Dec 2026: "This usually takes about 10 minutes"
export const TEST_CALL_SECONDS = 120;

// the server's items as the five rows of the approved mock-up: [key, title, line, state, action, icon, badge]
// state: done, action (the next thing to do), todo, review (sent, being checked), now (a test call requested)
export function checklistRows(items = {}, timeZone) {
  const id = items.id ?? {}, phone = items.phone ?? {}, note = items.notifications ?? {}, call = items.test_call ?? {};
  // D-340: the hold and the seven Teach the receptionist cards (a server before the hold sends neither: payment received, no cards row)
  const hold = items.hold ?? { state: "paid" }, teach = items.teach ?? {};
  const holdLine = holdWords(hold, timeZone) ?? "";
  const teachLine = teach.state === "done" ? `${RECEPTIONIST} knows all 7 things. You can still change them.`
    : `${RECEPTIONIST} knows ${teach.confirmed ?? 0} of ${teach.total ?? 7} things. Confirm each part with That's right.`;
  const idState = id.state === "done" ? "done" : id.state === "in_review" ? "review" : "action";
  const idLine = id.state === "done" ? "Checked. Thank you."
    : id.state === "in_review" ? "Sent. Zella Voice checks it by hand."
    : id.state === "needs_new" ? `We need a new photo${id.note ? `: ${id.note}` : "."}`
    : "A photo of your driver's license, state ID or passport.";
  const phoneLine = phone.state !== "done" ? "A new local number, or keep your number and forward calls."
    : phone.choice === "new" ? `A new local number in area code ${phone.area_code}, picked when you're approved.`
    : `Keep my number ${phone.number_masked ?? ""} and forward calls.`.replace("  ", " ");
  const noteLine = note.state === "done" ? notificationSummary(note.prefs) : "How we tell you about new calls and bookings.";
  // the owner calls the receptionist from their own phone (owner, 21 Dec 2026): no number of theirs is asked for
  const callLine = call.state === "requested" ? `Requested. Call ${RECEPTIONIST} from your phone once the test line opens, up to 2 minutes.` : `Call ${RECEPTIONIST} from your phone, one call of up to 2 minutes.`;
  const firstOpen = (s) => s !== "done" && s !== "review";
  const rows = [
    // D-340: the card hold, not a payment; it must still be valid to submit. A released hold is required again: the
    // row to do now, with Pay again (#929 review). The eighth field is the badge a done row shows instead of a button.
    hold.state === "paid" ? ["payment", "Payment received", "Your payment went through. You'll see the receipt in Billing.", "done", null, "payments", null, { tone: "success", label: "Done" }]
      : hold.state === "released" ? ["payment", "Hold released, pay again", holdLine, "todo", "Pay again", "credit_card", "required", null]
      : ["payment", "Card held, not charged", holdLine, "done", null, "credit_card", null, { tone: hold.state === "ending" ? "warning" : "success", label: "Held" }],
    ...(items.teach ? [["teach", `Teach ${RECEPTIONIST} the rest`, teachLine, teach.state === "done" ? "done" : "todo", teach.state === "done" ? "Change" : `Teach ${RECEPTIONIST}`, "school", "required"]] : []),
    ["id", "Verify your identity", idLine, idState, id.state === "needs_new" ? "Add a new photo" : "Add photo", "badge", "required"],
    ["phone", "Set up your phone", phoneLine, phone.state === "done" ? "done" : "todo", phone.state === "done" ? "Change" : "Set up", "call_split", "required"],
    ["notifications", "Notifications", noteLine, note.state === "done" ? "done" : "todo", note.state === "done" ? "Change" : "Choose", "notifications", "required"],
    ["test_call", `Call ${RECEPTIONIST} yourself`, callLine, call.state === "requested" ? "now" : "todo", `Call ${RECEPTIONIST}`, "call", "recommended"],
  ];
  // the first open required row is the one to do now
  const next = rows.find((r) => r[6] === "required" && firstOpen(r[3]));
  return rows.map((r) => (r === next ? [...r.slice(0, 3), "action", ...r.slice(4)] : r[3] === "action" ? [...r.slice(0, 3), "todo", ...r.slice(4)] : r))
    .map((r) => (r.length === 8 ? r : [...r, null]));
}
// The Teach the receptionist cards' starting answers: the stored ones, with every answer saved since laid on top. The checklist keeps
// what was saved, so reopening the cards never shows the answers from before a save (#929 review).
export const teachSeed = (status, saved) => ({ ...(status?.teach ?? status?.application?.teach ?? {}), ...(saved ?? {}) });
// What Zella Voice asked the owner to change (zella_signup_checklist_status: changes_requested and changes_message):
// a list of words, or { items, message }, items as words or { text | title | label }. Anything else is left out.
export function changesList(app) {
  const raw = app?.changes_requested;
  const list = Array.isArray(raw) ? raw : Array.isArray(raw?.items) ? raw.items : [];
  // the admin approval's items are { area, note } (sql/zella_signup_approval.sql): said with the area's words
  const words = (x) => (x.words ? x.words : CHANGE_WORDS[x.area] ? `${CHANGE_WORDS[x.area].label}${x.note ? `: ${x.note}` : ""}` : x.text ?? x.title ?? x.label ?? "");
  const items = list.map((x) => (typeof x === "string" ? x : x && typeof x === "object" ? words(x) : ""))
    .map((x) => (typeof x === "string" ? x.trim() : "")).filter(Boolean);
  const message = [app?.changes_message, raw && !Array.isArray(raw) ? raw.message ?? raw.note : null].find((x) => typeof x === "string" && x.trim());
  return { items, message: message ? message.trim() : "" };
}

export const checklistDone = (rows) => rows.filter((r) => r[3] === "done" || r[3] === "review").length;

// notifications: where (email and the app now; texts coming soon) and what
export const NOTIFY_EVENTS = [
  ["new_call", "New calls", "A summary after each call."],
  ["new_booking", "New bookings", `When ${RECEPTIONIST} books a visit.`],
  ["urgent_call", "Urgent calls", "Right away, when a caller has an emergency."],
  ["new_message", "Messages", "When a customer texts or emails back."],
];
export const NOTIFY_DEFAULT = { email: true, app: true, texts: false, events: ["new_call", "new_booking", "urgent_call"] };
export function notificationSummary(prefs) {
  if (!prefs) return "How we tell you about new calls and bookings.";
  const where = [prefs.email ? "Email" : null, prefs.app ? "in the app" : null].filter(Boolean).join(" and ");
  const what = NOTIFY_EVENTS.filter(([k]) => (prefs.events ?? []).includes(k)).map(([, t]) => t.toLowerCase());
  const list = what.length > 1 ? `${what.slice(0, -1).join(", ")} and ${what.at(-1)}` : what[0] ?? "";
  return `${where ? where[0].toUpperCase() + where.slice(1) : "Nothing"}, for ${list}.`;
}
export function notificationProblem(p) {
  if (!p.email && !p.app) return "Turn on email or the app, so we can reach you.";
  if (!p.events?.length) return "Choose at least one thing to hear about.";
  return null;
}

// phone: digits only, the last 10 (a leading 1 is dropped); a US number starts 2 to 9; an area code is 3 digits
export const phoneDigits = (v) => String(v ?? "").replace(/\D/g, "").replace(/^1(?=\d{10}$)/, "");
export const validPhone = (v) => /^[2-9]\d{9}$/.test(phoneDigits(v));
export const validAreaCode = (v) => /^[2-9]\d{2}$/.test(String(v ?? "").trim());
export const areaCodeFrom = (phone) => (validPhone(phone) ? phoneDigits(phone).slice(0, 3) : "");
// keep my number: whether Save has anything to send. The saved number never comes back (only its last four), so a new
// phone company or forwarding choice is sent with keep_number and the server keeps the number it has.
export function phoneChanged(saved, { pick, number, carrier, when }) {
  if (!saved || saved.choice !== "keep" || !saved.number_masked) return true;
  if (pick !== "keep" || phoneDigits(number)) return true;
  return (carrier || "") !== (saved.carrier || "") || (when || "always") !== (saved.forward_when || "always");
}
export const FORWARD_WHEN = [
  ["always", "All calls", `Every call goes to ${RECEPTIONIST}.`],
  ["no_answer", "When you don't answer", `Your phone rings first; ${RECEPTIONIST} answers if you don't.`],
  ["busy_or_no_answer", "When you're busy or don't answer", `${RECEPTIONIST} answers when you're on another call or don't pick up.`],
];

// The Waiting screen: which page the server's answer opens
//   waiting  submitted, Zella Voice is reviewing   changes  Zella Voice asked for changes (back to the checklist)
//   approved / declined  the decision              none     nothing to show (no application)
export function waitingState(s) {
  const st = s?.application?.status ?? null;
  if (st === "submitted") return "waiting";
  if (st === "changes_requested") return "changes";
  if (st === "hold_released") return "released";
  if (st && CHECKLIST_STATES.includes(st)) return "checklist";
  const d = s?.decided?.status;
  if (d === "approved" || d === "live") return "approved";
  if (d === "declined" || d === "refunded") return "declined";
  return "none";
}
// a time in the US way, in the viewer's zone: "Today, 2:49 PM" (or "Dec 20, 9:05 AM")
export function usTime(iso, timeZone, now = new Date()) {
  if (!iso) return null;
  const d = new Date(iso);
  if (Number.isNaN(d.getTime())) return null;
  const time = d.toLocaleTimeString("en-US", { hour: "numeric", minute: "2-digit", timeZone });
  const day = (x) => x.toLocaleDateString("en-US", { year: "numeric", month: "short", day: "numeric", timeZone });
  return day(d) === day(now) ? `Today, ${time}` : `${d.toLocaleDateString("en-US", { month: "short", day: "numeric", timeZone })}, ${time}`;
}

// What Zella Voice asked to change (sql/zella_signup_approval.sql), as the applicant reads it, and where each is fixed:
// a step of the sign-up (reopened by the server only while it is asked) or a row of the checklist.
export const CHANGE_WORDS = Object.freeze({
  id: { label: "Your photo ID", row: "id" },
  phone: { label: "Your phone", row: "phone" },
  notifications: { label: "Notifications", row: "notifications" },
  test_call: { label: "The test call", row: "call" },
  business: { label: "Your business", step: "business" },
  teach: { label: `What ${RECEPTIONIST} knows`, step: "teach" },
  voice: { label: "Your receptionist", step: "voice" },
});
// What was asked, from the checklist answer: its own `changes`, else the application's changes_requested (one place, so
// the list of asked areas and the words shown can't drift apart; #928 review)
export const askedChanges = (data) => data?.changes ?? data?.application?.changes_requested ?? null;
export const askedAreas = (changes) => (Array.isArray(changes?.items) ? changes.items.map((x) => x?.area).filter(Boolean) : []);
// While changes are asked, a step page's Back, Save and Continue lead back to the checklist (never on to the plan or
// payment, which stay closed); the checklist and the Waiting screen move as usual.
export const changesGo = (go, changesAsked) => (changesAsked
  ? (step, opts) => go(["setup", "waiting", "welcome"].includes(step) ? step : "setup", opts)
  : go);

// The refund of a declined sign-up (zella_signup_checklist_status decided.refund), in words for the applicant
export function refundStatusWords(refund) {
  const amount = typeof refund?.amount_minor === "number" && refund.amount_minor > 0
    ? `$${(refund.amount_minor / 100).toLocaleString("en-US", { minimumFractionDigits: refund.amount_minor % 100 ? 2 : 0, maximumFractionDigits: 2 })}` : "";
  if (!refund || refund.state === "none") return "Nothing was charged, so there is nothing to refund.";
  if (refund.state === "processed") return `Your refund of ${amount} is done. It usually shows on your card in 5 to 10 business days.`;
  if (refund.state === "failed") return `Your refund of ${amount} is taking longer than usual. Zella Voice is on it and will email you.`;
  return `Your full refund of ${amount} has started, the setup fee included. It usually shows on your card in 5 to 10 business days.`;
}

// D-348: the steps the Zella Voice team filled in for the business ("Filled in by Zella Voice"), in the business's
// words, with the page each one opens on, in the order of the signup. The business checks each one before Submit.
const MARK_ORDER = ["business", "teach.top_questions", "voice", "plan", "teach.services", "teach.hours", "teach.service_area",
  "teach.questions", "teach.emergencies", "teach.transfers", "teach.never_say", "phone", "notifications"];
const MARK_PAGE = { business: "business", "teach.top_questions": "teach", voice: "voice", plan: "plan" };
export function markRows(marks) {
  const keys = Object.keys(marks && typeof marks === "object" ? marks : {});
  const rank = (k) => (MARK_ORDER.includes(k) ? MARK_ORDER.indexOf(k) : MARK_ORDER.length);
  const title = (k) => TEACH.find((t) => t.key === k)?.title ?? "a card";
  return keys.sort((a, b) => rank(a) - rank(b)).map((key) => ({
    key,
    page: MARK_PAGE[key] ?? "setup",
    label: key === "business" ? "Your business details"
      : key === "teach.top_questions" ? `Teach ${RECEPTIONIST}: the top questions`
      : key.startsWith("teach.") ? `Teach ${RECEPTIONIST}: ${title(key.slice(6))}`
      : key === "voice" ? "Your receptionist" : key === "plan" ? "Your plan" : key === "phone" ? "Your phone number"
      : key === "notifications" ? "Your notifications" : "A step",
  }));
}

// What the "Filled in by Zella Voice" banner shows (CodeAnt on PR 935, 5006592365): the steps, nothing, or, when they
// couldn't be loaded, why, with Try again. A failed load is never hidden, because Submit is refused until each step
// is checked.
export function marksNote({ rows = [], loadError = false } = {}) {
  if (loadError) {
    return {
      kind: "error",
      title: "We couldn't load the steps Zella Voice filled in for you",
      text: "Submit opens once you've checked them. Press Try again, or check your connection.",
    };
  }
  return rows.length ? { kind: "marks" } : { kind: "none" };
}
// a Submit refused because team-filled steps aren't checked yet loads them again, so the banner shows
export const marksNeedReload = (error) => (error ? errorCode(error) === "CONFIRM_ZELLA_VOICE_STEPS" : false);
