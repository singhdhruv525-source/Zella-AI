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

// "1 min 30 s, with Maya, follow up set": one line of short facts, each after the first in lower case
export const oneLine = (...parts) => parts.filter(Boolean).map((p, n) => (n ? p[0].toLowerCase() + p.slice(1) : p)).join(", ");

export const waitsForPerson = (call) => Boolean(call?.needs_human) && !call?.escalation_resolved_at;

// A list can be read over a shoulder: a name, never a number.
export const callerName = (name) => nameOr(name, "Unknown caller");

export function resultWords(call, receptionist) {
  if (call.outcome === "spam") return { label: "Spam", tone: "neutral" };
  if (waitsForPerson(call)) return { label: "Needs a person", tone: "danger" };
  if (call.status === "missed") return call.metadata?.followed_up_at ? { label: "Missed, followed up", tone: "neutral" } : { label: "Missed", tone: "warning" };
  const { label, tone } = callResult(call);
  if (label === "Answered" && call.direction !== "outbound") return { label: `Answered by ${call.ai_handled ? receptionist : "your team"}`, tone };
  return { label, tone: tone || "neutral" };
}

export function whenWords(value, tz, now = new Date()) {
  if (!value) return "–";
  const today = todayInput(tz, now), day = todayInput(tz, new Date(value));
  return `${day === today ? "Today" : day === addDays(today, -1) ? "Yesterday" : formatDay(value, tz)}, ${formatTime(value, tz)}`;
}

// rows, newest first, under the business's own days: [["Today", rows], ["Yesterday", rows], ["Dec 20, 2026", rows]]
export function byDay(rows, tz, now = new Date()) {
  const today = todayInput(tz, now), days = [];
  for (const r of rows) {
    const day = todayInput(tz, new Date(r.created_at)), title = day === today ? "Today" : day === addDays(today, -1) ? "Yesterday" : formatDay(r.created_at, tz);
    if (days.at(-1)?.[0] === title) days.at(-1)[1].push(r); else days.push([title, [r]]);
  }
  return days;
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

// Why a call was missed, only from what the call's own report says (metadata.ended_reason, sql/zella_call_answered.sql). A reason that
// isn't saved, or isn't known here, is never guessed: then it only says that it was missed.
export function missedWords(call) {
  const why = String(call.metadata?.ended_reason ?? "").toLowerCase(), after = call.duration_seconds > 0 ? ` after ${lengthWords(call.duration_seconds)}` : "";
  if (why === "customer-ended-call") return `The caller hung up${after}`;
  if (/did-not-answer|no-answer/.test(why)) return "Nobody answered";
  if (/busy/.test(why)) return "The line was busy";
  if (/silence/.test(why)) return "Nobody spoke, so the call ended";
  if (/error|failed|exceeded/.test(why)) return "The call failed";
  return "Missed call";
}

export const whatHappened = (call) => call.summary?.trim() || (call.status === "missed" ? missedWords(call) : "No summary");

// Whose number it is: a call Zella Voice or the team made has the customer in to_number.
export const otherNumber = (call) => (call?.direction === "outbound" ? call.to_number : call?.from_number) ?? null;

// Why a call is in Spam, in the review's own words (spam_incidents.reasons); a label that carries a number to call is never shown.
export const spamWhy = (incident) => (incident?.reasons ?? []).map((r) => r?.label).filter((l) => l && !/\d{7,}/.test(l.replace(/[\s().+-]/g, ""))).slice(0, 2).join(", ") || "It looked like spam";

// The number to call back, or null: none known, or the person asked not to be called.
export const mayCall = (person, call) => (person?.do_not_call || person?.do_not_contact ? null : person?.phone ?? otherNumber(call));

// lines: transcriptLines (BusinessShared). A transcript saved as plain text names the speaker at the start of the line.
const AI = /^(ai|assistant|agent|bot)\b/i, CALLER = /^(user|caller|customer|human)\b/i;
export function transcriptTurns(lines) {
  return lines.map(({ who, text, at }) => {
    const said = who ? null : /^([A-Za-z]+)\s*:\s*(.+)$/s.exec(text);
    const name = who || said?.[1] || "";
    const side = AI.test(name) ? "ai" : CALLER.test(name) || (who && !/^(system|tool)/i.test(who)) ? "caller" : "";
    return { side, text: said && side ? said[2] : text, ...(at === undefined ? {} : { at }) };
  });
}

// What the receptionist noticed on a call (zella_save_call_insight saves only these keys and kinds). A key without a word
// here is never shown, and a list never shows a number.
const FACT = [["name", "Name"], ["email", "Email"], ["phone", "Phone"], ["service", "Service"], ["preferred_time", "Preferred time"]];
export const suggestionFacts = (details) => FACT.filter(([key]) => details?.[key]).map(([key, label]) => `${label}: ${key === "phone" ? "given on the call" : details[key]}`);
const OPEN_KIND = { callback: "A call back", question: "A question", quote: "A quote", complaint: "A complaint" };
export const suggestionOpen = (unresolved) => (unresolved ?? []).map((u) => u.text?.trim() || OPEN_KIND[u.kind] || "Something else");

// ---------- What happened, step by step ----------
// Only what is saved: the call's own times and transfer, the message the receptionist wrote down, and its callbacks with their tries. A step
// without a saved time shows none. when: (time) => words. team: (user id) => name or undefined.
const TRY = { connected: "reached them", no_answer: "no answer", busy: "the line was busy", voicemail: "left a voicemail", invalid_number: "the number doesn't work", failed_connection: "the call failed", declined: "they declined" };
export function callSteps({ call, messages = [], callbacks = [], attempts = [], receptionist, when, showMessage = true }) {
  const steps = [], step = (icon, what, more, tone) => steps.push({ icon, what, more: more || null, tone });
  if (call) {
    const who = call.ai_handled ? receptionist : "Your team", started = call.answered_at ?? call.started_at ?? call.created_at;
    if (call.direction === "outbound") step("call_made", `${who} called`, [when(call.started_at ?? call.created_at), call.answered ? "answered" : ""].filter(Boolean).join(", "));
    else if (call.status === "missed") step("phone_missed", "Missed call", oneLine(when(call.created_at), missedWords(call) !== "Missed call" && missedWords(call)), "danger");
    else if (call.answered || call.answered_at || call.ai_handled) step(call.ai_handled ? "record_voice_over" : "call", `${who} answered`, when(started));
    if (call.transfer_status === "connected") step("phone_forwarded", "Passed to a person", "Someone picked up", "success");
    if (call.transfer_status === "failed") step("phone_missed", "Passed to a person", "The call didn't connect", "danger");
    if (call.transfer_status === "no_one_available") step("phone_missed", "Passed to a person", "Nobody was available", "danger");
    if (call.transfer_status === "attempted") step("phone_forwarded", "Passing the call to a person", null);
    if (call.outcome === "booked") step("event_available", "Visit booked", call.outcome_note, "success");
    for (const m of messages) step(m.kind === "voicemail" ? "voicemail" : "edit_note", m.kind === "voicemail" ? "Left a voicemail" : `${receptionist} took a message`, showMessage && m.message ? `"${m.message}"` : when(m.created_at));
    if (call.needs_human && call.escalation_resolved_at) step("check", "Handled by your team", when(call.escalation_resolved_at), "success");
    if (call.metadata?.followed_up_at) step("check", "Followed up", when(call.metadata.followed_up_at), "success");
  }
  for (const a of [...attempts].sort((x, y) => (x.attempted_at < y.attempted_at ? -1 : 1))) {
    const cb = callbacks.find((c) => c.id === a.callback_id);
    step(a.outcome === "connected" ? "call" : "phone_callback", `${a.initiated_by === "system" ? receptionist : "Your team"} called back, ${TRY[a.outcome] ?? "no result saved"}`,
      `${when(a.attempted_at)}, try ${a.attempt_no}${cb?.max_attempts ? ` of ${Math.max(cb.max_attempts, a.attempt_no)}` : ""}`, a.outcome === "connected" ? "success" : undefined);
  }
  return steps;
}
