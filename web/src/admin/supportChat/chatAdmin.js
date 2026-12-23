// Support, Live chat (D-341, D-342; ARCHITECTURE §10.22.8): the team's calls to the server and the pure words and rules
// the screens follow (tested in tests/supportChatAdmin.test.mjs). The calls are in chatAdminApi.js.
import { formatInstant, viewerZone } from "../../lib/time.js";
import { RECEPTIONIST } from "../../receptionistName.js";

export const EMPTY = "\u2013";
export const FILTERS = [["waiting", "Waiting for a person"], ["assistant", "With the assistant"], ["team", "With our team"], ["closed", "Closed"], ["all", "All"]];
export const POLL_MS = 10000, TOAST_POLL_MS = 20000, TOAST_POLL_MAX_MS = 300000;

const STEP = { account: [1, "Account"], consent: [2, "Your calls"], business: [3, "Business"], teach: [4, `Teach ${RECEPTIONIST}`], voice: [5, "Receptionist"],
  plan: [6, "Plan"], review: [7, "Review"], pay: [8, "Payment"], setup: [9, "Setup"] };
export const stepWords = (step) => (STEP[step] ? `Step ${STEP[step][0]} of 9, ${STEP[step][1]}` : step === "waiting" ? "Waiting for review" : null);

// the reason a person was asked for, as a chip: critical ones in the danger tone
export function reasonChip(row) {
  if (!row?.reason) return null;
  return { tone: row.critical ? "danger" : "warning", text: row.reason_words || "Asked for a person" };
}

export function statusChip(row) {
  switch (row?.status) {
    case "waiting": return { tone: "danger", text: "Waiting for a person" };
    case "team": return { tone: "info", text: "With our team" };
    case "assistant": return { tone: "neutral", text: "With the assistant" };
    case "closed": return { tone: "success", text: "Closed" };
    default: return { tone: "neutral", text: EMPTY };
  }
}

const minutes = (from, now) => Math.max(0, Math.round((now - new Date(from).getTime()) / 60000));
const minWords = (n) => (n < 1 ? "under a minute" : n < 60 ? `${n} min` : `${Math.floor(n / 60)} h ${n % 60} min`);
// the admin's own times, US style, in their display zone (web/src/lib/time.js)
export const timeUS = (at, zone = viewerZone()) => (at ? formatInstant(at, zone, { style: "time" }) || EMPTY : EMPTY);
export const dateUS = (at, zone = viewerZone()) => (at ? formatInstant(at, zone, { style: "date" }) || EMPTY : EMPTY);

// how long: "Waiting 6 min", "Last message 4 min ago", "Closed 11:20 AM"
export function waitWords(row, now = Date.now()) {
  if (!row) return EMPTY;
  if (row.status === "waiting" && row.escalated_at) return `Waiting ${minWords(minutes(row.escalated_at, now))}`;
  if (row.status === "closed") return `Closed ${timeUS(row.closed_at)}`;
  return row.last_message_at ? `Last message ${minWords(minutes(row.last_message_at, now))} ago` : EMPTY;
}

// the chips beside the business: the sign-up step or "Live, Nova", the card hold
const TIER = { core: "Core", nova: "Nova", apex: "Apex", custom: "Custom", enterprise: "Enterprise" };
export function businessChips(row) {
  const out = [];
  if (row?.live) out.push({ tone: "success", text: row.plan && TIER[row.plan] ? `Live, ${TIER[row.plan]}` : "Live" });
  else if (stepWords(row?.step)) out.push({ tone: "neutral", text: stepWords(row.step) });
  if (row?.card_held) out.push({ tone: "success", text: "Card held" });
  if (row?.hold_ends) out.push({ tone: "neutral", text: `Hold ends ${formatInstant(row.hold_ends, viewerZone(), { style: "monthDay" })}` });
  return out;
}

// the business panel's words
export const money = (minor, currency = "usd") => (minor == null ? EMPTY
  : (Number(minor) / 100).toLocaleString("en-US", { style: "currency", currency: String(currency || "usd").toUpperCase() }));
export const tierWords = (plan) => (plan?.tier ? `${TIER[plan.tier] ?? plan.tier}${plan.interval ? `, ${plan.interval}` : ""}` : "Plan not picked yet");
const STATE = { signing_up: ["info", "Signing up"], review: ["warning", "Waiting for review"], live: ["success", "Live"], paused: ["danger", "Paused"] };
export const stateChip = (s) => (STATE[s] ? { tone: STATE[s][0], text: STATE[s][1] } : { tone: "neutral", text: "Not live" });
const ID = { pending_review: "Uploaded, to check", verified: "Checked", rejected: "Not accepted" };
export const idWords = (s) => (s ? ID[s] ?? "Uploaded" : "Not uploaded");
const SIGNUP = { started: "Started", consented: "Started", business_saved: "Business saved", teach_saved: `Teach ${RECEPTIONIST} saved`, receptionist_saved: "Voice picked",
  plan_chosen: "Plan picked", reviewed: "Reviewed", paid: "Paid", held: "Card held", hold_released: "Hold released", checklist_done: "Checklist done",
  submitted: "Waiting for review", changes_requested: "Changes asked", approved: "Approved", live: "Live", declined: "Declined", refunded: "Refunded", abandoned: "Removed" };
export const signupWords = (s) => SIGNUP[s] ?? EMPTY;
// the local time where the business is
export function zoneWords(tz, now = new Date()) {
  if (!tz) return EMPTY;
  try {
    const name = new Intl.DateTimeFormat("en-US", { timeZone: tz, timeZoneName: "long" }).formatToParts(now).find((p) => p.type === "timeZoneName")?.value ?? tz;
    return `${name.replace(/ Standard Time| Daylight Time/, " time")}, ${now.toLocaleTimeString("en-US", { timeZone: tz, hour: "numeric", minute: "2-digit" })} there`;
  } catch { return tz; }
}

// the server's refusals in words
const ERRORS = {
  NOT_ALLOWED: "You don't have access to live chats.",
  TAKEN: "Someone else is in this chat. Take over to reply.",
  NOT_IN_CHAT: "Join the chat to reply.",
  CHAT_CLOSED: "This chat is closed.",
  BAD_MESSAGE: "Write a message of up to 4000 characters.",
  NOT_FOUND: "This chat no longer exists.",
};
export function adminChatError(e) {
  const m = String(e?.code || e?.message || "");
  const code = Object.keys(ERRORS).find((k) => m.includes(k));
  if (code === "TAKEN") { const who = m.split("TAKEN:")[1]?.trim(); return who ? `${who} is in this chat. Take over to reply.` : ERRORS.TAKEN; }
  if (/does not exist|schema cache|Could not find/i.test(m)) return "Live chat needs the latest database update.";
  return code ? ERRORS[code] : "That didn't work. Check your connection and try again.";
}

// new waiting chats since the last look (the toast): the ids not seen before, critical first
export function freshWaiting(rows, seen) {
  return (rows || []).filter((r) => r.status === "waiting" && !seen.has(r.id)).sort((a, b) => Number(b.critical) - Number(a.critical));
}

// the toast keeps every new waiting chat until it is closed (CodeAnt on #930): the ones already shown, then the new
// ones, each once, urgent first
export function toastQueue(shown, fresh) {
  const out = [...(shown || [])];
  for (const r of fresh || []) if (!out.some((x) => x.id === r.id)) out.push(r);
  return out.sort((a, b) => Number(Boolean(b.critical)) - Number(Boolean(a.critical)));
}
// the toast's words for all of them
export function toastWords(rows) {
  const urgent = (rows || []).some((r) => r.critical);
  if ((rows || []).length > 1) return { title: `${rows.length} businesses are waiting for our team in chat`, urgent };
  return { title: urgent ? "A business needs our team in chat" : "A business asked for a person in chat", urgent };
}
// the next check: every 20 seconds, twice as long after each failure in a row, at most every 5 minutes; never stops
export const toastDelay = (failures) => Math.min(TOAST_POLL_MS * 2 ** Math.max(0, failures | 0), TOAST_POLL_MAX_MS);
