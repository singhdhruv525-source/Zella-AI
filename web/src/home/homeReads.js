// What Home shows, as pure functions (no React, no network), so each figure can be tested: the days a range covers, the
// comparison with the days before, the rows of "Needs attention" and "Recent activity", the opening hours line, and the
// filters of the two counts the menu shows as well.
import { formatTime, todayInput, zonedDateTime } from "../businessTime.js";
import { RECEPTIONIST } from "../receptionistName.js";

const HOUR = 3600000;

export const addDays = (dateStr, n) => {
  const [y, m, d] = dateStr.split("-").map(Number);
  const t = new Date(Date.UTC(y, m - 1, d + n));
  return `${t.getUTCFullYear()}-${String(t.getUTCMonth() + 1).padStart(2, "0")}-${String(t.getUTCDate()).padStart(2, "0")}`;
};
export const dayBounds = (dateStr, tz) => ({ start: zonedDateTime(dateStr, "00:00", tz), end: zonedDateTime(addDays(dateStr, 1), "00:00", tz) });
const daysBetween = (from, to) => Math.round((Date.parse(`${to}T12:00:00Z`) - Date.parse(`${from}T12:00:00Z`)) / 864e5) + 1;

// ---------- The days shown ----------
// The business's own calendar dates ("2026-12-22"), both included.
export const RANGES = [["today", "Today"], ["7", "Last 7 days"], ["28", "Last 28 days"], ["month", "This month"], ["last-month", "Last month"]];
export function presetRange(key, today) {
  if (key === "7" || key === "28") return { from: addDays(today, 1 - Number(key)), to: today };
  const first = `${today.slice(0, 8)}01`;
  if (key === "month") return { from: first, to: today };
  if (key === "last-month") { const to = addDays(first, -1); return { from: `${to.slice(0, 8)}01`, to }; }
  return { from: today, to: today };
}
// One day is compared with the same day last week (a Monday with a Monday); more days with as many days just before.
export function previousRange({ from, to }) {
  const n = daysBetween(from, to);
  return n === 1 ? { from: addDays(from, -7), to: addDays(to, -7), against: "last week", none: "None last week" }
    : { from: addDays(from, -n), to: addDays(from, -1), against: `the ${n} days before`, none: `None in the ${n} days before` };
}
export const rangeBounds = ({ from, to }, tz) => ({ start: dayBounds(from, tz).start, end: dayBounds(to, tz).end });

// What to compare a range with. toNow: it counts things as they happen (calls, new leads), so while the last day is still
// running the days before stop at the same time of day: a morning is never held against a whole day. Bookings are on the
// calendar for the whole day already, so they compare whole days.
export function comparison(range, tz, { toNow = false, now = new Date() } = {}) {
  const { against, none, ...before } = previousRange(range);
  const current = rangeBounds(range, tz), { start, end } = rangeBounds(before, tz);
  const running = toNow && now >= current.start && now < current.end;
  if (!running) return { start, end, against, none };
  const sameTime = new Date(Math.min(end.getTime(), start.getTime() + (now - current.start)));
  return range.from === range.to ? { start, end: sameTime, against: "this time last week", none: "None by this time last week" } : { start, end: sameTime, against, none };
}

// The change against the days before, in words. upIsGood decides the color; the words always say which way it went.
export function trend(cur, prev, upIsGood = true, { against, none } = { against: "last week", none: "None last week" }) {
  if (cur === null || cur === undefined || prev === null || prev === undefined) return null;
  if (prev === 0 && cur === 0) return null;   // nothing either time: "same as" under a 0 says nothing
  if (prev === 0) return { text: none, tone: upIsGood ? "up" : "down" };
  const pct = Math.round(((cur - prev) / prev) * 100);
  if (pct === 0) return { text: `Same as ${against}`, tone: "" };
  return { text: `${pct > 0 ? "Up" : "Down"} ${Math.abs(pct)}% vs ${against}`, tone: (pct > 0) === upIsGood ? "up" : "down" };
}

// ---------- Counts the menu shows as well ----------
// A callback more than an hour late (the Callbacks page's own "Overdue"); one that is with a person already isn't.
export const callbacksOverdue = (query, businessId, closed, now = Date.now()) =>
  query.eq("business_id", businessId).not("status", "in", `(${[...closed, "needs_review", "escalated"].join(",")})`).lt("due_at", new Date(now - HOUR).toISOString());
// A message a person should answer: the receptionist handed it over and it isn't closed. The same rule as Messages' "Needs a
// person" and its tabs' numbers (sql/zella_crm_messages.sql), so the menu never counts what isn't inside: a call's is on Calls.
export const messagesWaiting = (query, businessId) =>
  query.eq("business_id", businessId).eq("ai_handled", false).not("handover_at", "is", null).neq("status", "closed").neq("channel", "call");

// ---------- Needs attention ----------
// A caller's name, never a phone number: a list can be read over a shoulder.
export const nameOr = (name, other) => (name && !/^[+()\d\s.-]+$/.test(name) ? name : other);
const REPLY = { sms: ["sms", "Text waiting"], email: ["mail", "Email waiting"] };

// Everything a person should handle, urgent first. urgent = someone asked for a person, or a callback is late.
//   who: (customer id) => name or null; receptionist: its name; can: (page) => may this person open it
export function attentionRows({ waiting = [], callbacks = [], messages = [], missed = [], others = [], who = () => null, reasons = {}, receptionist = RECEPTIONIST, can = () => true }) {
  const rows = [
    ...waiting.map((c) => ({ key: `call-${c.id}`, icon: "call", title: `${nameOr(c.name, "A caller")} asked for a person`, note: c.summary || `${receptionist} handed the call over.`, tone: "danger", word: "Urgent", at: c.since, page: "attention" })),
    ...callbacks.map((c) => ({ key: `callback-${c.id}`, icon: "phone_callback", title: `Callback overdue: ${nameOr(who(c.customer_id), "a caller")}`, note: c.summary || reasons[c.reason] || "Call back", tone: "danger", word: "Urgent", at: c.due_at, late: true, page: "callbacks" })),
    ...messages.map((m) => { const [icon, title] = REPLY[m.channel] ?? ["forum", "Message waiting"]; return { key: `message-${m.id}`, icon, title: `${title}: ${nameOr(who(m.customer_id), "an unknown contact")}`, note: m.subject || `${receptionist} handed this conversation over.`, tone: "info", word: "Reply", at: m.handover_at, page: "inbox" }; }),
    ...missed.map((c) => ({ key: `missed-${c.id}`, icon: "phone_missed", title: `Missed call: ${nameOr(who(c.customer_id), "unknown caller")}`, note: "Waiting for a call back.", tone: "warning", word: "Call back", at: c.created_at, page: can("calls") ? "calls" : "callbacks" })),
    ...others.map((r) => ({ key: r.key, icon: r.icon, title: r.title, note: r.sub, tone: r.key === "overdue" ? "danger" : "neutral", word: r.key === "overdue" ? "Overdue" : "Review", page: r.page })),
  ];
  return rows.filter((r) => can(r.page));
}

// ---------- Calls, by day ----------
export function callsByDay(calls, { from, to }, tz) {
  const days = new Map(Array.from({ length: daysBetween(from, to) }, (_, n) => [addDays(from, n), { answered: 0, missed: 0, total: 0 }]));
  for (const c of calls) {
    const day = days.get(todayInput(tz, new Date(c.created_at)));
    if (!day) continue;
    day.total++;
    if (c.ai_handled) day.answered++;
    if (c.status === "missed") day.missed++;
  }
  return [...days].map(([date, v]) => ({ date, ...v }));
}
export const sumCalls = (days) => days.reduce((s, d) => ({ answered: s.answered + d.answered, missed: s.missed + d.missed, total: s.total + d.total }), { answered: 0, missed: 0, total: 0 });

// ---------- the receptionist ----------
// Of the calls she answered, how many she finished without passing on. null while there are none: no invented 100%.
export const withoutHelp = (answered, passed) => (answered > 0 ? `${Math.round(((answered - passed) / answered) * 100)}%` : null);

// "Open until 7:00 PM", "Closed, opens at 9:00 AM" ... from the business's weekly hours and closures. null when no hours are set.
//   hours: [{ weekday (0 = Sunday), opens, closes }], closures: [{ starts_on, ends_on, opens, closes }]
export function openNow(hours, closures, tz, now = new Date()) {
  if (!hours?.length) return null;
  const rangesOn = (date) => {
    const closed = (closures ?? []).find((c) => c.starts_on <= date && c.ends_on >= date);
    const rows = closed ? (closed.opens && closed.closes ? [closed] : []) : hours.filter((h) => h.weekday === new Date(`${date}T12:00:00Z`).getUTCDay());
    return rows.map((r) => ({ start: zonedDateTime(date, r.opens.slice(0, 5), tz), end: zonedDateTime(r.closes <= r.opens ? addDays(date, 1) : date, r.closes.slice(0, 5), tz) })).sort((a, b) => a.start - b.start);
  };
  const today = todayInput(tz, now);
  const open = [...rangesOn(addDays(today, -1)), ...rangesOn(today)].find((r) => r.start <= now && now < r.end);   // yesterday's may run past midnight
  if (open) return `Open until ${formatTime(open.end, tz)}`;
  const next = rangesOn(today).find((r) => r.start > now);
  return next ? `Closed, opens at ${formatTime(next.start, tz)}` : "Closed now";
}

// The first few open records of each type a card lists. Read type by type, so one type's records never crowd out
// another's, and "open" means what the card's count means (zella_today_operations): not closed, and not in a status the
// business counts as closed (a status can be marked closed later, while older records still have no closed date).
export async function openRecords(client, businessId, keys, each = 5) {
  const read = async (query) => { const { data, error } = await query; if (error) throw error; return data ?? []; };
  const types = await read(client.from("crm_record_types").select("key, closed_statuses").eq("business_id", businessId).in("key", keys));
  const lists = await Promise.all(keys.map((key) => {
    const closed = types.find((t) => t.key === key)?.closed_statuses ?? [];
    let query = client.from("crm_records").select("id, type_key, title, status, due_at, customer_id, updated_at").eq("business_id", businessId).eq("type_key", key)
      .is("closed_at", null).is("archived_at", null);
    if (closed.length) query = query.not("status", "in", `(${closed.map((c) => `"${String(c).replace(/(["\\])/g, "\\$1")}"`).join(",")})`);
    return read(query.order("due_at", { ascending: true, nullsFirst: false }).limit(each));
  }));
  return { data: lists.flat() };
}
