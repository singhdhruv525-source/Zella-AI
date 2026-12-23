// The words the Calls pages show about a call. Pure: tests/callsHub.test.mjs.
import { formatDay, formatTime, todayInput } from "../businessTime.js";
import { callResult } from "../copy/labels.js";
import { addDays, nameOr } from "../home/homeReads.js";

// The receptionist's name until the business picks its own (owner, 23 Dec 2026). Use the shared default once it is merged.
export const DEFAULT_RECEPTIONIST = "Siva";
export const receptionistOf = (workspace) => workspace.receptionist?.name?.trim() || DEFAULT_RECEPTIONIST;

export const OUTCOMES = {
  resolved: "Resolved", booked: "Booked", callback_needed: "Callback needed", left_message: "Left a message",
  wrong_number: "Wrong number", spam: "Spam", other: "Other",
};
export const OUTCOME_TONE = { resolved: "success", booked: "success", callback_needed: "warning" };

// Recordings are shown unless the call was marked as not consented. A list row (zella_calls_page) carries only
// whether one may be shown (recording_allowed); the link itself comes with the full call, read when it is opened.
export const recordingAllowed = (call) => call.recording_url !== undefined
  ? Boolean(call.recording_url) && call.metadata?.recording_consent !== false
  : Boolean(call.recording_allowed);

export const waitsForPerson = (call) => Boolean(call?.needs_human) && !call?.escalation_resolved_at;

// A list can be read over a shoulder: a name, never a number.
export const callerName = (name) => nameOr(name, "Unknown caller");

export function resultWords(call, receptionist) {
  if (waitsForPerson(call)) return { label: "Needs a person", tone: "danger" };
  if (call.status === "missed") return call.metadata?.followed_up_at ? { label: "Missed, followed up", tone: "neutral" } : { label: "Missed", tone: "warning" };
  const { label, tone } = callResult(call);
  if (label === "Answered" && call.direction !== "outbound") return { label: `Answered by ${call.ai_handled ? receptionist : "your team"}`, tone };
  return { label, tone: tone || "neutral" };
}

export function whenWords(value, tz, now = new Date()) {
  if (!value) return "–";
  const today = todayInput(tz, now), day = todayInput(tz, new Date(value));
  return `${day === today ? "Today" : day === addDays(today, -1) ? "Yesterday" : day === addDays(today, 1) ? "Tomorrow" : formatDay(value, tz)}, ${formatTime(value, tz)}`;
}

// "48 s", "2 min 14 s", "1 h 2 min": only the parts there are, no leading zeros
export function lengthWords(seconds) {
  const s = Math.round(Number(seconds) || 0);
  if (s <= 0) return "–";
  const parts = s >= 3600 ? [[Math.floor(s / 3600), "h"], [Math.floor((s % 3600) / 60), "min"]] : [[Math.floor(s / 60), "min"], [s % 60, "s"]];
  return parts.filter(([n]) => n > 0).map(([n, unit]) => `${n} ${unit}`).join(" ");
}
// a place in a recording, read out: the start is a place too
export const placeWords = (seconds) => (Math.round(Number(seconds) || 0) > 0 ? lengthWords(seconds) : "0 s");

export const whatHappened = (call) => call.summary?.trim() || (call.status === "missed" ? "No message left" : "No summary");

// The number to call back, or null: none known, or the person asked not to be called.
export const mayCall = (person, call) => (person?.do_not_call || person?.do_not_contact ? null : person?.phone ?? call?.from_number ?? null);

// lines: transcriptLines (BusinessShared). A transcript saved as plain text names the speaker at the start of the line.
const AI = /^(ai|assistant|agent|bot)\b/i, CALLER = /^(user|caller|customer|human)\b/i;
export function transcriptTurns(lines) {
  return lines.map(({ who, text }) => {
    const said = who ? null : /^([A-Za-z]+)\s*:\s*(.+)$/s.exec(text);
    const name = who || said?.[1] || "";
    const side = AI.test(name) ? "ai" : CALLER.test(name) || (who && !/^(system|tool)/i.test(who)) ? "caller" : "";
    return { side, text: said && side ? said[2] : text };
  });
}

// What the receptionist noticed on a call (zella_save_call_insight saves only these keys and kinds). A key without a word
// here is never shown, and a list never shows a number.
const FACT = [["name", "Name"], ["email", "Email"], ["phone", "Phone"], ["service", "Service"], ["preferred_time", "Preferred time"]];
export const suggestionFacts = (details) => FACT.filter(([key]) => details?.[key]).map(([key, label]) => `${label}: ${key === "phone" ? "given on the call" : details[key]}`);
const OPEN_KIND = { callback: "A call back", question: "A question", quote: "A quote", complaint: "A complaint" };
export const suggestionOpen = (unresolved) => (unresolved ?? []).map((u) => u.text?.trim() || OPEN_KIND[u.kind] || "Something else");
