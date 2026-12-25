// The receptionist's page (D-380): what the receptionist's settings are called, which of them a draft changes, and what the week's numbers say. Pure: tests/sivaPage.test.mjs.
import { formatPhoneUs } from "../lib/format.js";
import { PERSONALITIES } from "../wizard/receptionistOptions.js";

export const SIVA_PAGES = ["receptionist", "knowledge"];   // one page, two addresses
export const TABS = [["overview", "Overview"], ["rules", "Call rules"], ["knowledge", "Knowledge base"], ["versions", "Versions"]];
// /app/receptionist?tab=rules; the knowledge base keeps its own address, which the whole team can open
export const tabIn = (page, search) => { const t = new URLSearchParams(search).get("tab"); return page === "knowledge" ? "knowledge" : t !== "knowledge" && TABS.some(([k]) => k === t) ? t : "overview"; };
export const tabHref = (base, tab) => (tab === "knowledge" ? `${base}/knowledge` : `${base}/receptionist${tab === "overview" ? "" : `?tab=${tab}`}`);

// When a call may be transferred. The database checks these on every call (sql/zella_escalation_rules.sql); emergencies never depend on them (AI-4).
export const REASONS = [["customer_requests_human", "Caller asks for a person"], ["upset_customer", "Upset caller"], ["unknown_answer", "Question it can't answer"],
  ["sensitive_issue", "Private or sensitive matter"], ["complex_request", "Complex request"], ["billing_question", "Billing or payment question"]];
export const DEFAULT_REASONS = ["customer_requests_human", "unknown_answer", "upset_customer"];   // what it does while none are saved
export const AFTER_HOURS = [["take_message", "Take a message", "Books appointments and schedules a callback"], ["book_only", "Book only", "Books appointments, takes no messages"], ["info_only", "Answer questions only", "Takes no bookings or messages"]];
export const TONES = PERSONALITIES.map(([key, label]) => [key, label]);

const WORD = { name: "Name", voice_id: "Voice", greeting: "Greeting", personality: "Tone", tone: "Tone", system_prompt: "Instructions", "escalation_rules.transfer_enabled": "Transfers",
  "escalation_rules.transfer_number": "Transfer number", "escalation_rules.triggers": "Transfer reasons", "escalation_rules.transfer_open_hours_only": "Transfer hours", "escalation_rules.after_hours_mode": "After hours", "knowledge_base.restrictions": "Never say or do" };
const wordOf = (key) => WORD[key] ?? (key.startsWith("appointment_rules.") ? "Booking rules" : "Other settings");
export const changeWords = (keys) => [...new Set((keys ?? []).map(wordOf))];
// "Voice, greeting and tone changed"
export function changeSentence(keys) {
  const w = changeWords(keys).map((x, i) => (i ? x[0].toLowerCase() + x.slice(1) : x));
  return w.length ? `${w.length > 1 ? `${w.slice(0, -1).join(", ")} and ${w.at(-1)}` : w[0]} changed` : "";
}

const blank = (v) => v === undefined || v === null || v === "" || (Array.isArray(v) && !v.length) || (typeof v === "object" && !Array.isArray(v) && !Object.keys(v).length);
const isObject = (v) => Boolean(v) && typeof v === "object" && !Array.isArray(v);
const text = (v) => JSON.stringify(isObject(v) ? Object.fromEntries(Object.entries(v).sort(([a], [b]) => (a < b ? -1 : 1))) : v);
const same = (a, b) => (blank(a) && blank(b)) || text(a) === text(b);
// the settings that differ, by name: the same answer as zella_siva_changes in the database, so the count on Publish doesn't wait for the save
export function changesOf(live, config) {
  const out = [];
  for (const [k, now] of Object.entries(config ?? {})) {
    if (!isObject(now)) { if (!same(live?.[k], now)) out.push(k); continue; }
    const was = isObject(live?.[k]) ? live[k] : {};
    for (const s of new Set([...Object.keys(now), ...Object.keys(was)])) if (!same(was[s], now[s])) out.push(`${k}.${s}`);
  }
  return out.filter((k) => k !== "escalation_rules.fallback_number").sort();
}

// The number a call is really transferred to, by the rule and order of zella_transfer_destination in the database: the business's own number (the fallback number) while the
// route says "fallback" and there is one, else the transfer number, else the older transfer_to.phone; "" when there is none. own: the fallback number that is live, where the
// rules are a draft's (a draft never changes it)
export const transferNumber = (rules, own = rules?.fallback_number) => (rules?.transfer_route === "fallback" && own ? own : rules?.transfer_number || rules?.transfer_to?.phone || "");
// Settings, "Passing calls to a person"
export function transferWords(rules) {
  const to = transferNumber(rules);
  return rules?.transfer_enabled === false || !to ? "Off" : `To ${to}${rules.transfer_open_hours_only ? " during opening hours" : ""}`;
}

// "(212) 555-0119" or "212 555 0119" to +12125550119; null when it isn't a US number. The database checks it again.
export function usNumber(value) {
  const d = String(value ?? "").replace(/[^\d+]/g, ""), n = d.replace(/^\+?1(?=\d{10}$)/, "");
  return /^[2-9]\d{9}$/.test(n) ? `+1${n}` : null;
}

const more = (now, before) => (now === before ? "Same as the week before" : now > before ? `${now - before} more than the week before` : `${before - now} fewer than the week before`);
export function weekStats(w) {
  return [["Calls answered", String(w.answered), w.calls ? `of ${w.calls} in 7 days` : "No calls in 7 days"], ["Texts answered", String(w.texts), more(w.texts, w.texts_before)], ["Booked", String(w.booked), more(w.booked, w.booked_before)],
    ["Transferred", String(w.transferred), more(w.transferred, w.transferred_before)], ["Average call", w.average_seconds ? minutes(w.average_seconds) : "–", w.average_seconds ? "Per answered call" : "No answered calls"]];
}
const minutes = (s) => (s < 60 ? `${s} sec` : `${Math.floor(s / 60)} min${s % 60 ? ` ${s % 60} sec` : ""}`);

// what a refusal means, in words. The names never reach the screen
const SAYS = { NOT_ALLOWED: "Only an owner or admin can change this.", MFA_REQUIRED: "Confirm your second sign in step, then try again.", OWN_NUMBER_NEEDED: "Add your own number first, so callers can still reach you.",
  TEXTING_NOT_LIVE: "Answering texts isn't available yet.", PLAN_NOT_INCLUDED: "Answering texts isn't in your plan.", REGULATED_STAFF_ONLY: "In your industry, your team answers texts.", NOTHING_TO_PUBLISH: "There is nothing to publish.",
  OLD_VERSION_NOT_VALID_ANY_MORE: "This version can't be restored: something it uses isn't available any more.", NOT_FOUND: "This version isn't available any more. Load the page again.",
  FALLBACK_LOOPS: "That is a Zella Voice number, so calls would come straight back. Use another one.", FALLBACK_NUMBER_NOT_ALLOWED: "Enter a US phone number.", INVALID_FALLBACK_NUMBER: "Enter a US phone number.",
  PAYMENT_STOPPED: "Changes are off until the plan is paid.", INVALID_INPUT: "Check what you entered, then try again.", NO_RECEPTIONIST: "Your AI receptionist isn't set up yet." };
export const CHANGED = "CHANGED_SINCE";
export const refused = (error, other) => { const said = String(error?.message ?? error ?? ""), code = Object.keys(SAYS).find((k) => said.includes(k)); return code ? SAYS[code] : other(error); };
export const TEXTS_WHY = { regulated: SAYS.REGULATED_STAFF_ONLY, not_live: "Not available yet", plan: "Not in your plan" };

// what a draft changes, before and after, for the Versions tab
export function draftRows(live, config, voices) {
  const voice = (id) => (id ? voices?.find((v) => v.id === id)?.name ?? "A voice that isn't offered any more" : "Zella Voice default");
  const reasons = (l) => REASONS.filter(([k]) => (Array.isArray(l) ? l : DEFAULT_REASONS).includes(k)).map(([, w]) => w).join(", ") || "None";
  const tone = (c) => TONES.find(([k]) => k === c?.personality)?.[1] ?? [c?.personality, c?.tone].filter(Boolean).join(", ");
  const say = { Name: (c) => c?.name, Voice: (c) => voice(c?.voice_id), Greeting: (c) => c?.greeting || "The standard greeting", Tone: tone, Instructions: (c) => c?.system_prompt,
    Transfers: (c) => (c?.escalation_rules?.transfer_enabled === false || !transferNumber(c?.escalation_rules, live?.escalation_rules?.fallback_number) ? "Off" : "On"), "Transfer number": (c) => c?.escalation_rules?.transfer_number && formatPhoneUs(c.escalation_rules.transfer_number), "Transfer hours": (c) => (c?.escalation_rules?.transfer_open_hours_only ? "Only during opening hours" : "Any time"), "Transfer reasons": (c) => reasons(c?.escalation_rules?.triggers),
    "After hours": (c) => AFTER_HOURS.find(([k]) => k === (c?.escalation_rules?.after_hours_mode ?? "take_message"))?.[1], "Never say or do": (c) => (c?.knowledge_base?.restrictions ?? []).join("\n") };
  return changeWords(changesOf(live, config)).map((w) => [w, say[w] ? say[w](live) || "–" : null, say[w] ? say[w](config) || "–" : null]);
}
