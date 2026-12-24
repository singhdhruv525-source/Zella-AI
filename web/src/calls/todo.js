// To do: everyone who waits for a person or a call, one row each, never twice (owner approved 23 Dec 2026, D-367). The menu's number beside
// Calls is this list's length. Pure: tests/callsTodo.test.mjs.
import { formatDay, formatTime, todayInput } from "../businessTime.js";
import { escalationWords } from "../callCard.js";
import { addDays } from "../home/homeReads.js";
import { missedWords } from "./callWords.js";

// Zella Voice has stopped trying (its tries are used up, or a person took it over): it waits for a person.
export const REVIEW = ["needs_review", "escalated"];
const PRIORITY = { urgent: 0, high: 1, normal: 2 };
const digits = (n) => (n ?? "").replace(/\D/g, "").slice(-10);
const time = (v) => new Date(v ?? 0).getTime();

// calls: waiting for a person; callbacks: every open one; missed: missed calls with no follow up, callback or note.
// Returns rows: { key, section: "person" | "back", kind: "call" | "callback" | "missed", item, customer_id, target, more, at }, in order.
export function buildTodo({ calls = [], callbacks = [], missed = [], canCalls = true, now = Date.now() }) {
  const items = [
    ...calls.map((c) => ({ kind: "call", item: c, call: c.id, customer: c.customer_id, number: c.from_number, person: true, urgent: escalationWords(c.escalation_reason).emergency ? -1 : 1, at: time(c.escalated_at ?? c.created_at) })),
    ...callbacks.map((c) => ({ kind: "callback", item: c, call: c.call_id, customer: c.customer_id, number: c.contact_number, person: REVIEW.includes(c.status), urgent: PRIORITY[c.priority] ?? 2, at: time(c.due_at ?? c.created_at) })),
    ...missed.map((c) => ({ kind: "missed", item: c, call: c.id, customer: c.customer_id, number: c.from_number, person: false, urgent: 2, at: time(c.created_at) })),
  ];
  // one person: the same customer, the same number, or the same call. A number with a customer on one item is that customer on all
  const ofNumber = new Map(), ofCall = new Map();
  for (const i of items) if (i.customer) { if (digits(i.number)) ofNumber.set(digits(i.number), i.customer); if (i.call) ofCall.set(i.call, i.customer); }
  const people = new Map();
  for (const i of items) {
    const customer = i.customer ?? ofNumber.get(digits(i.number)) ?? ofCall.get(i.call);
    const key = customer ? `c:${customer}` : digits(i.number) ? `n:${digits(i.number)}` : `i:${i.call ?? i.item.id}`;
    people.set(key, [...(people.get(key) ?? []), { ...i, customer }]);
  }
  const late = (i) => i.at <= now;
  // the most urgent first, then who has waited longest; what isn't due yet comes after everything that is
  const order = (a, b) => (late(a) !== late(b) ? (late(a) ? -1 : 1) : late(a) ? a.urgent - b.urgent || a.at - b.at : a.at - b.at);
  const rows = [...people].map(([key, all]) => {
    const person = all.some((i) => i.person);
    // a call that waits speaks for its person; its own callback says the same thing
    const lead = [...all].sort((a, b) => Number(b.person) - Number(a.person) || Number(b.kind === "call") - Number(a.kind === "call") || order(a, b))[0];
    const others = new Set(all.filter((i) => i !== lead && !(i.call && i.call === lead.call)).map((i) => i.call ?? i.item.id));
    return { key, section: person ? "person" : "back", kind: lead.kind, item: lead.item, customer_id: lead.customer ?? null, urgent: lead.urgent, at: lead.at, more: others.size,
      target: lead.call && canCalls ? { call: lead.call } : lead.kind === "callback" ? { callback: lead.item.id } : { call: lead.call } };
  });
  return rows.sort((a, b) => (a.section === b.section ? order(a, b) : a.section === "person" ? -1 : 1));
}

export function waitWords(ms) {
  const min = Math.max(0, Math.floor(ms / 60000));
  if (min < 1) return "just now";
  if (min < 60) return `${min} min`;
  const h = Math.floor(min / 60);
  if (h < 24) return min % 60 ? `${h} h ${min % 60} min` : `${h} h`;
  const d = Math.floor(h / 24);
  return d === 1 ? "1 day" : `${d} days`;
}
const waiting = (ms) => (ms < 60000 ? "Waiting" : `Waiting ${waitWords(ms)}`);

// "at 3:00 PM", "tomorrow at 9:00 AM", "Dec 28 at 9:00 AM"
export function dueWords(value, tz, now = Date.now()) {
  const today = todayInput(tz, new Date(now)), day = todayInput(tz, new Date(value)), at = `at ${formatTime(value, tz)}`;
  return day === today ? at : day === addDays(today, 1) ? `tomorrow ${at}` : `${formatDay(value, tz)} ${at}`;
}

// What a row says: the line it is about, a small line under it, and a badge with the wait or when it is due. stopWords: paymentStopStatus
// of the callback, when the payment stop decides what it reads.
export function rowWords(row, { receptionist, tz, reasons = {}, stopWords = null, now = Date.now() }) {
  const { kind, item, more } = row, others = more ? `, and ${more} more` : "";
  if (kind === "call") {
    const why = escalationWords(item.escalation_reason), ms = now - row.at;
    return { what: item.summary?.trim() || why.text, more: `${why.emergency ? "Emergency reported" : item.summary?.trim() ? why.text.replace(/\.$/, "") : "No summary"}${others}`,
      badge: why.emergency ? `Emergency, ${waiting(ms).toLowerCase()}` : waiting(ms), tone: "danger" };
  }
  if (kind === "missed") return { what: missedWords(item, receptionist), more: `Missed call${others}`, badge: waiting(now - row.at), tone: "warning" };
  const tries = item.attempts > 0 ? `, ${item.attempts} of ${item.max_attempts} tries used` : "", reason = reasons[item.reason] ?? "Call back";
  const words = { what: item.summary?.trim() || reason, more: `${item.summary?.trim() ? reason : "Callback"}${tries}${others}` };
  const at = (badge, tone) => ({ ...words, badge, tone });
  if (stopWords) return at(stopWords[0], stopWords[1] || "neutral");
  if (item.status === "in_progress") return at("Being called now", "info");
  if (item.status === "waiting_on_customer") return at("Awaiting customer", "neutral");
  const ms = now - row.at;
  if (REVIEW.includes(item.status)) return at(ms > 0 ? waiting(ms) : `Due ${dueWords(row.at, tz, now)}`, "danger");
  if (ms < 0) return at(`${item.auto_call ? `${receptionist} calls` : "Due"} ${dueWords(row.at, tz, now)}`, "warning");
  return ms < 60000 ? at("Due now", "warning") : at(`Overdue ${waitWords(ms)}`, ms > 3600000 ? "danger" : "warning");
}
