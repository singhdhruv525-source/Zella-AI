// What the Calendar shows and says. Pure: tests/calendarHub.test.mjs. The figures and open times come from sql/zella_calendar_page.sql.
import { dayRange, formatDay, formatLongDate, formatTime, todayInput, zonedDateTime } from "../businessTime.js";
import { addDays, nameOr } from "../home/homeReads.js";
import { bookingFields, todayConfig } from "../todayConfig.js";

export const VIEWS = [["day", "Day"], ["week", "Week"], ["month", "Month"], ["list", "List"]];
export const LIST_DAYS = 14, HOUR = 88, SNAP = 15;   // a half hour is a 44px target
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i, DAY = /^\d{4}-(0[1-9]|1[0-2])-([0-2]\d|3[01])$/;
export const realDay = (d) => DAY.test(d ?? "") && new Date(`${d}T12:00:00Z`).toISOString().slice(0, 10) === d;
// The database doesn't have the page's functions yet
export const notYet = (error) => ["PGRST202", "42883"].includes(error?.code ?? error);

// ---------- The address: view, day and whose bookings ----------
export function placeIn(search, today) {
  const q = new URLSearchParams(search), view = q.get("view"), day = q.get("day"), who = q.get("who");
  return { view: VIEWS.some(([k]) => k === view) ? view : "day", day: realDay(day) ? day : today, who: UUID.test(who ?? "") ? who : null };
}
export function hrefOf(base, { view, day, who }, today) {
  const q = new URLSearchParams();
  if (view && view !== "day") q.set("view", view);
  if (day && day !== today) q.set("day", day);
  if (who) q.set("who", who);
  return `${base}/calendar${q.size ? `?${q}` : ""}`;
}

// ---------- Days ----------
const utc = (d) => new Date(`${d}T12:00:00Z`);
const said = (d, o) => new Intl.DateTimeFormat("en-US", { timeZone: "UTC", ...o }).format(utc(d));
export const weekdayOf = (d) => utc(d).getUTCDay();
export const weekdayName = (d) => said(d, { weekday: "short" });
export const dayNumber = (d) => utc(d).getUTCDate();
export const weekOf = (d) => { const first = addDays(d, -((weekdayOf(d) + 6) % 7)); return Array.from({ length: 7 }, (_, i) => addDays(first, i)); };   // Monday first
// whole weeks, Sunday first, as a wall calendar shows a month
export function monthOf(d) {
  const first = `${d.slice(0, 8)}01`, start = addDays(first, -weekdayOf(first)), next = monthStep(first, 1), weeks = Math.ceil((weekdayOf(first) + (utc(next) - utc(first)) / 86400000) / 7);
  return Array.from({ length: weeks * 7 }, (_, i) => addDays(start, i));
}
function monthStep(d, dir) {
  const [y, m, n] = d.split("-").map(Number), last = new Date(Date.UTC(y, m - 1 + dir + 1, 0)).getUTCDate();
  return new Date(Date.UTC(y, m - 1 + dir, Math.min(n, last))).toISOString().slice(0, 10);
}
export const step = (view, d, dir) => (view === "month" ? monthStep(d, dir) : addDays(d, dir * ({ week: 7, list: LIST_DAYS }[view] ?? 1)));
export function rangeOf(view, d) {
  if (view === "week") { const w = weekOf(d); return [w[0], w[6]]; }
  if (view === "month") { const m = monthOf(d); return [m[0], m.at(-1)]; }
  return view === "list" ? [d, addDays(d, LIST_DAYS - 1)] : [d, d];
}
export function titleOf(view, d) {
  if (view === "month") return said(d, { month: "long", year: "numeric" });
  if (view === "day") return said(d, { weekday: "long", month: "long", day: "numeric" });
  const [a, b] = rangeOf(view, d), same = a.slice(0, 7) === b.slice(0, 7);
  return `${said(a, { month: "long", day: "numeric" })} to ${same ? dayNumber(b) : said(b, { month: "long", day: "numeric" })}`;
}
// the start of a business's own day, and a moment as minutes on its clock that day (a day the clock changes has 23 or 25 hours, so the
// clock is read, never counted)
export const dayStart = (d, tz) => zonedDateTime(d, "00:00", tz);
export function minuteOf(at, d, tz) {
  const date = new Date(at), day = todayInput(tz, date);
  if (day !== d) return day < d ? 0 : 1440;
  const [h, m] = new Intl.DateTimeFormat("en-GB", { timeZone: tz, hour: "2-digit", minute: "2-digit", hourCycle: "h23" }).format(date).split(":").map(Number);
  return h * 60 + m;
}
export const clockOf = (min) => `${String(Math.floor(min / 60) % 24).padStart(2, "0")}:${String(Math.round(min % 60)).padStart(2, "0")}`;
export const hourWords = (h) => `${((h + 11) % 12) + 1} ${h % 24 < 12 ? "AM" : "PM"}`;
export const clockWords = (hhmm) => { const [h, m] = hhmm.split(":").map(Number); return `${((h + 11) % 12) + 1}${m ? `:${String(m).padStart(2, "0")}` : ""} ${h < 12 ? "AM" : "PM"}`; };
export const spanWords = (a, b, tz) => `${formatTime(a, tz)} to ${formatTime(b, tz)}`;
export const lengthWords = (min) => (min < 60 ? `${min} min` : `${Math.floor(min / 60)} hr${min % 60 ? ` ${min % 60} min` : ""}`);

// ---------- One booking ----------
export const personOf = (b) => nameOr([b.first_name, b.last_name].filter(Boolean).join(" ") || b.company_name, null);
export const nameOf = (b) => personOf(b) ?? b.title;
export const minutesOf = (b) => Math.max(5, Math.round((new Date(b.end_time) - new Date(b.start_time)) / 60000));
// what it is now. arrived: the industry's own word (todayConfig: Seated, On site)
export function stateOf(b, arrived = "Arrived") {
  if (b.status === "cancelled") return ["cancelled", "Canceled", "neutral"];
  if (b.status === "no_show") return ["cancelled", "No show", "danger"];
  if (b.status === "completed") return ["done", "Completed", "neutral"];
  if (b.booking_state === "requested") return ["request", "Requested", "warning"];
  if (b.booking_state === "tentative") return ["request", b.planned ? "Planned" : "On hold", "warning"];
  if (b.checked_in_at) return ["arrived", arrived, "success"];
  return b.status === "confirmed" ? ["booked", "Confirmed", "info"] : ["booked", "Booked", "info"];
}
export const isLive = (b) => !["cancelled", "no_show"].includes(b.status) && b.booking_state !== "requested";
export const canMove = (b) => ["scheduled", "confirmed"].includes(b.status) && b.booking_state !== "requested";
export const FILTERS = [["open", "Active"], ["unconfirmed", "Not confirmed"], ["confirmed", "Confirmed"], ["completed", "Completed"], ["cancelled", "Canceled and no shows"], ["all", "All"]];
export function matches(b, filter, who) {
  if (who && b.staff_id !== who) return false;
  const off = ["cancelled", "no_show"].includes(b.status);
  return { open: !off, unconfirmed: !off && (b.status === "scheduled" || ["requested", "tentative"].includes(b.booking_state)), confirmed: b.status === "confirmed" && b.booking_state !== "requested", completed: b.status === "completed", cancelled: off, all: true }[filter];
}
export const found = (b, words) => { const w = words.trim().toLowerCase(); return !w || [personOf(b), b.title, b.appointment_type, b.location].some((v) => String(v ?? "").toLowerCase().includes(w)); };
// under the name on a card: what it is, then what this industry looks for (guests, room or table, the address)
export function aboutOf(b, industry, guests) {
  const keys = bookingFields(industry, "").map(([, k]) => k);
  return [personOf(b) ? b.appointment_type || b.title : b.appointment_type, keys.includes("party_size") && b.party_size && `${b.party_size} ${b.party_size === 1 ? guests.one : guests.many}`, ...(b.resources ?? [])].filter(Boolean).join(", ");
}
export const showsPlace = (industry) => bookingFields(industry, "").some(([, k]) => k === "address");
export const asked = (how) => ({ call: "Requested by phone", website: "Requested online", text: "Requested by text" })[how] ?? "Booking request";

// ---------- The board ----------
// bookings at the same time stand side by side
export function lanes(items) {
  const out = [], sorted = [...items].sort((a, b) => a.from - b.from || b.to - a.to);
  let group = [], end = -1;
  const close = () => { const ends = []; for (const i of group) { let n = ends.findIndex((e) => e <= i.from); if (n < 0) n = ends.length; ends[n] = i.to; i.lane = n; } for (const i of group) out.push({ ...i, of: ends.length }); group = []; };
  for (const i of sorted) { if (group.length && i.from >= end) { close(); end = -1; } group.push(i); end = Math.max(end, i.to); }
  close();
  return out;
}
const KEYS = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"];
const mins = (t) => { const [h, m] = String(t ?? "").split(":").map(Number); return Number.isFinite(h) ? h * 60 + (m || 0) : null; };
// when this person works that day: their own hours, or the business's
export function worksOn(member, day) {
  const own = member?.working_hours && Object.keys(member.working_hours).length ? member.working_hours[KEYS[weekdayOf(day.day)]] ?? {} : null;
  if (day.closed) return null;
  if (!own) return day.opens && day.closes ? { from: mins(day.opens), to: mins(day.closes) <= mins(day.opens) ? 1440 : mins(day.closes) } : { from: 0, to: 1440, unknown: true };
  if (!own.on) return null;
  return { from: mins(own.start) ?? 540, to: mins(own.end) ?? 1020, rest: mins(own.break_start) !== null && mins(own.break_end) !== null ? [mins(own.break_start), mins(own.break_end)] : null };
}
// the hours nobody works, as boxes: [from, to, words]
export function offHours(member, day, from, to) {
  const w = worksOn(member, day);
  if (!w) return [[from, to, day.closed ? day.label || "Closed" : "Day off"]];
  if (w.unknown) return [];
  return [w.from > from && [from, Math.min(w.from, to), member ? `Starts at ${clockWords(clockOf(w.from))}` : `Opens at ${clockWords(clockOf(w.from))}`], w.rest && w.rest[1] > w.rest[0] && [Math.max(from, w.rest[0]), Math.min(to, w.rest[1]), "Break"], w.to < to && [Math.max(from, w.to), to, member ? `Ends at ${clockWords(clockOf(w.to))}` : `Closes at ${clockWords(clockOf(w.to))}`]].filter((x) => x && x[1] > x[0]);
}
export const workWords = (member, day) => { const w = worksOn(member, day); return !w ? (day.closed ? "Closed" : "Day off") : w.unknown ? "" : `${clockWords(clockOf(w.from))} to ${w.to === 1440 ? "midnight" : clockWords(clockOf(w.to))}`; };
// the hours on the board: the working day, stretched to whatever is booked outside it
export function hoursShown(days, staff, bookings, tz) {
  let from = Infinity, to = -Infinity;
  for (const d of days) for (const m of staff.length ? staff : [null]) { const w = worksOn(m, d); if (w && !w.unknown) { from = Math.min(from, w.from); to = Math.max(to, w.to); } }
  if (from === Infinity) [from, to] = [540, 1080];
  for (const b of bookings) { const d = todayInput(tz, new Date(b.start_time)); from = Math.min(from, minuteOf(b.start_time, d, tz)); to = Math.max(to, minuteOf(b.end_time, d, tz) || 1440); }
  return [Math.floor(from / 60) * 60, Math.min(1440, Math.ceil(to / 60) * 60)];
}
export const forAll = (b) => !b.staff_id && !b.resource_id && !b.table_id;
export const blockFor = (block, staffId) => forAll(block) || (Boolean(block.staff_id) && block.staff_id === staffId);
export const blockWords = (b) => (b.from_calendar ? `Busy in ${b.from_calendar === "outlook" ? "Outlook" : "Google"}` : b.title);
// what a drop means: the column's person or day, on the quarter hour, kept inside the board
export const dropAt = (y, grab, length, [from, to]) => Math.min(Math.max(Math.round((from + (y / HOUR) * 60 - grab) / SNAP) * SNAP, from), Math.max(from, to - length));

// an open time around a request: the request doesn't hold its time, but two things on one place can't be read
export function aroundRequests(openings, bookings) {
  const asks = bookings.filter((b) => b.booking_state === "requested" && b.status !== "cancelled").map((b) => [new Date(b.start_time).getTime(), new Date(b.end_time).getTime()]);
  return openings.flatMap((o) => {
    let parts = [[new Date(o.start).getTime(), new Date(o.end).getTime()]];
    for (const [a, z] of asks) parts = parts.flatMap(([s, e]) => (z <= s || a >= e ? [[s, e]] : [[s, a], [z, e]]));
    return parts.filter(([s, e]) => e - s >= 30 * 60000).map(([s, e]) => ({ ...o, start: new Date(s).toISOString(), end: new Date(e).toISOString() }));
  });
}

// ---------- A restaurant's evening ----------
export function guestsAt(bookings, day, hour, tz) {
  return bookings.filter((b) => isLive(b) && minuteOf(b.start_time, day, tz) < hour + 60 && (minuteOf(b.end_time, day, tz) || 1440) > hour).reduce((n, b) => n + (b.party_size ?? 0), 0);
}
export function sections(tables) {
  const out = [];
  for (const t of tables.filter((x) => x.active)) { const name = t.section || "Tables"; (out.find(([n]) => n === name) ?? out[out.push([name, []]) - 1])[1].push(t); }
  return out;
}

// ---------- Sentences ----------
export const count = (n, one, many) => `${n.toLocaleString("en-US")} ${n === 1 ? one : many}`;
export function sumWords(bookings, openings, { words, guests, past }) {
  const live = bookings.filter(isLive), n = count(live.length, words.one, words.many);
  if (guests) return `${n}, ${count(live.reduce((s, b) => s + (b.party_size ?? 0), 0), guests.one, guests.many)}`;
  return openings && !past ? `${n}, ${openings.length ? count(openings.length, "available time", "available times") : "no availability"}` : n;
}
export const loadWords = (d) => (d.closed && !d.booked ? (d.label || "Closed") : `${d.booked.toLocaleString("en-US")} booked`);

// ---------- Booking ----------
// one entry for each time, with who is free then
export function openTimes(slots) {
  const out = new Map();
  for (const s of slots) { const k = new Date(s.slot_start).toISOString(); if (!out.has(k)) out.set(k, { at: k, staff: [] }); if (s.staff_id) out.get(k).staff.push([s.staff_id, s.staff_name]); }
  return [...out.values()].sort((a, b) => (a.at < b.at ? -1 : 1));
}
// a table's free stretch as the times a party of this size can sit for this long
export function tableTimes(openings, tables, party, minutes, every = 30) {
  const out = new Map();
  for (const o of openings) {
    const t = tables.find((x) => x.id === o.table_id);
    if (!t || (party && (party > t.max_party))) continue;
    for (let at = Math.ceil(new Date(o.start) / (every * 60000)) * every * 60000; at + minutes * 60000 <= new Date(o.end).getTime(); at += every * 60000) { const k = new Date(at).toISOString(); if (!out.has(k)) out.set(k, { at: k, staff: [] }); }
  }
  return [...out.values()].sort((a, b) => (a.at < b.at ? -1 : 1));
}
export const REPEATS = [["", "Does not repeat"], ["weekly:1", "Every week"], ["weekly:2", "Every 2 weeks"], ["weekly:4", "Every 4 weeks"], ["monthly:1", "Every month"]];
// the plan a repeat makes: from the next one on, because the first is booked by itself
export function repeatPlan(repeat, { day, time, minutes, title, service, customerId, recordId, staffId, resourceIds }) {
  const [frequency, every] = repeat.split(":"), n = Number(every);
  const next = frequency === "weekly" ? addDays(day, 7 * n) : monthStep(day, n);
  return { title, service: service || null, customer_id: customerId ?? null, record_id: recordId || null, staff_id: staffId || null, resource_ids: resourceIds ?? [], duration_minutes: minutes, frequency, interval_count: n,
    weekday: frequency === "weekly" ? weekdayOf(day) : null, month_day: frequency === "monthly" ? dayNumber(day) : null, start_at: time, starts_on: next, is_active: true };
}
export const dayWords = (at, tz, now = new Date()) => { const d = todayInput(tz, new Date(at)), t = todayInput(tz, now); return d === t ? "Today" : d === addDays(t, 1) ? "Tomorrow" : d === addDays(t, -1) ? "Yesterday" : formatDay(at, tz); };
export const longWords = (b, tz) => `${formatLongDate(b.start_time, tz)}, ${spanWords(b.start_time, b.end_time, tz)}`;
export const arrivedWord = (industry) => todayConfig(industry).arrived;
export { dayRange };
