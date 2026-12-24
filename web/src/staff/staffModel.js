// What the Staff page shows and says (D-383). Pure: tests/staffPage.test.mjs. The figures and the rules are the database's (sql/zella_staff_page.sql).
import { formatDay, todayInput, zonedDateTime } from "../businessTime.js";
import { clockOf, clockWords, dayStart, lanes, minuteOf, realDay, weekOf, worksOn } from "../calendar/calendarModel.js";
import { MEMBER_ROLES, humanize } from "../copy/labels.js";
import { INVITE_EMAILS_OFF_TEXT } from "../copy/inviteOutcome.js";
import { addDays } from "../home/homeReads.js";

export const STAFF_PAGES = ["team", "access"];   // one page; the old Team access address opens it too
export const TABS = [["people", "People"], ["schedule", "Schedule"], ["timeoff", "Time off"], ["oncall", "On call"]];
export const tabIn = (search, lead) => { const t = new URLSearchParams(search).get("tab"); return TABS.some(([k]) => k === t) && (lead || ["schedule", "timeoff"].includes(t)) ? t : lead ? "people" : "schedule"; };
export const personIn = (search) => new URLSearchParams(search).get("person") || null;
export const hrefOf = (base, { tab, person, view, day } = {}) => { const q = new URLSearchParams(); if (person) q.set("person", person); if (tab && tab !== "people") q.set("tab", tab); if (view && view !== "day") q.set("view", view); if (day) q.set("day", day); return `${base}/team${q.size ? `?${q}` : ""}`; };
export const placeIn = (search, today) => { const q = new URLSearchParams(search), d = q.get("day"); return { view: q.get("view") === "week" ? "week" : "day", day: realDay(d) ? d : today }; };

// The colors a person can have, kept with them (staff_members.color); another one they already have stays theirs
export const COLORS = [["#FF4F2E", "Coral"], ["#3150E0", "Blue"], ["#0B7A5E", "Green"], ["#A15F00", "Amber"], ["#7C3AED", "Purple"], ["#DB2777", "Pink"], ["#5B6475", "Gray"]];
export const colorOf = (c) => (/^#[0-9a-f]{6}$/i.test(c ?? "") ? c : COLORS[6][0]);
export const nextColor = (people) => COLORS.map(([c]) => c).find((c) => !people.some((p) => p.color?.toUpperCase() === c)) ?? COLORS[people.length % COLORS.length][0];

export const roleWord = (r) => (r ? humanize(r) : "");
export const roleLine = (r) => MEMBER_ROLES.find((x) => x.value === r)?.line ?? "";
export const rolesFor = (isOwner) => MEMBER_ROLES.filter((r) => r.value !== "admin" || isOwner);

const REFUSED = {
  INVITE_EMAILS_OFF: INVITE_EMAILS_OFF_TEXT,
  business_invitations_one_open_staff: "That email address already has a pending invitation.",   // two invitations at the same moment
  NOT_ALLOWED: "Your role can't do this. Ask the owner.", MFA_REQUIRED: "Sign in again with your two step code to continue.", NOT_FOUND: "This is no longer here. Reload the page.",
  UNKNOWN_STAFF: "This person is inactive or no longer here.", BAD_DATES: "Choose dates from today on, up to 60 days.", TIME_OFF_OVERLAPS: "Some of these dates are already requested or approved.",
  ALREADY_DECIDED: "This request was already answered.", ALREADY_LINKED: "That sign in already belongs to another person here.", TARGET_NOT_ACTIVE: "Choose someone who currently has access.",
  ALREADY_A_MEMBER: "That person already has access.", ALREADY_INVITED: "That email address already has a pending invitation.", BAD_EMAIL: "Add a valid email address first.", BAD_ROLE: "Choose a role from the list.",
  ONLY_OWNER_CAN_INVITE_ADMIN: "Only the owner can invite an Admin.", MEMBER_ROLE_PROTECTED: "That person is an owner or Admin here. An invitation can't change their role.",
  TOO_MANY_INVITES: "Too many invitations in a short time. Try again later.", TEAM_LIMIT_REACHED: "Your plan's team limit is reached. Remove someone's access or change your plan.",
  ONE_OWNER_ONLY: "The owner's role changes only with an ownership transfer.", LAST_OWNER: "The owner's access can't be removed.", CHANGED_SINCE: "Their role changed in the meantime. Reload the page.",
  OWNER_ONLY: "Only the owner can do this for an owner or Admin.",
  ALREADY_INACTIVE: "This person is already inactive.", NOT_YOURSELF: "You can't do this for yourself. Ask the owner.",
  RESEND_TOO_SOON: "This invitation was sent a few minutes ago. Wait 10 minutes before sending it again.", CANNOT_RESEND: "This invitation is already closed.", CANNOT_CANCEL: "This invitation is already closed.",
  STAFF_NAME_REQUIRED: "Enter a name.", STAFF_NAME_TOO_LONG: "Use up to 120 characters for the name.", STAFF_ROLE_TOO_LONG: "Use up to 80 characters for the job title.", STAFF_PHONE_NOT_US: "Enter a US phone number.", STAFF_EMAIL_INVALID: "Enter a valid email address.",
  STAFF_NEEDS_PHONE: "This person needs a phone number first.", INVALID_STAFF: "Choose an active person.", INVALID_TIMES: "Check the days and times.", TOO_MANY_SHIFTS: "The on call schedule is full. Remove a shift first.",
};
const LONGEST = Object.keys(REFUSED).sort((a, b) => b.length - a.length);
export const refused = (error, explain) => { const text = error?.message ?? String(error ?? ""), code = LONGEST.find((k) => new RegExp(`\\b${k}\\b`).test(text)); return code ? REFUSED[code] : explain(error); };

// ---------- One day ----------
const mine = (b, id) => !b.staff_id || b.staff_id === id;
const until = (min) => clockWords(clockOf(min));
export const blocksOf = (blocks, id) => (blocks ?? []).filter((b) => mine(b, id));
// what somebody is doing now: [tone, words]. sched: today's schedule, or null while it isn't known
export function statusOf(p, sched, now, tz) {
  if (!p.is_active) return ["off", "Inactive"];
  if (!sched) return ["off", null];
  const today = todayInput(tz, now), t = now.getTime(), day = sched.days.find((d) => d.day === today) ?? { day: today };
  const off = blocksOf(sched.blocks, p.id).find((b) => new Date(b.start).getTime() <= t && new Date(b.end).getTime() > t);
  if (off?.staff_id && off.time_off) return ["off", todayInput(tz, new Date(off.end)) === today ? `On time off until ${until(minuteOf(off.end, today, tz))}` : `On time off until ${formatDay(off.end, tz)}`];
  if (off) return ["off", todayInput(tz, new Date(off.end)) === today ? `Unavailable until ${until(minuteOf(off.end, today, tz))}` : "Unavailable today"];
  const w = worksOn(p, day), m = minuteOf(now, today, tz);
  if (!w) return ["off", day.closed ? "Closed today" : "Day off"];
  if (w.unknown) return ["on", "Available"];
  if (m < w.from) return ["off", `Starts at ${until(w.from)}`];
  if (m >= w.to) return ["off", "Finished for today"];
  if (w.rest && m >= w.rest[0] && m < w.rest[1]) return ["break", `On break until ${until(w.rest[1])}`];
  return ["on", w.to === 1440 ? "Working until midnight" : `Working until ${until(w.to)}`];
}
// today, off for all of it: the header's count
export const offToday = (p, sched, today, tz) => blocksOf(sched.blocks, p.id).some((b) => b.staff_id && b.time_off && minuteOf(b.start, today, tz) === 0 && todayInput(tz, new Date(b.end)) > today);
export function dayOf(p, sched, day, tz) {
  const info = sched.days.find((d) => d.day === day) ?? { day }, w = worksOn(p, info);
  const span = (x) => ({ ...x, from: minuteOf(x.start, day, tz), to: minuteOf(x.end, day, tz) || 1440 }), on = (x) => todayInput(tz, new Date(x.start)) <= day && new Date(x.end) > dayStart(day, tz);
  const jobs = lanes(sched.bookings.filter((b) => b.staff_id === p.id && on(b)).map(span)), blocks = blocksOf(sched.blocks, p.id).filter(on).map(span), whole = blocks.find((b) => b.from === 0 && b.to === 1440) ?? null;
  const room = w && !w.unknown ? w.to - w.from - (w.rest ? w.rest[1] - w.rest[0] : 0) : 0, taken = jobs.reduce((n, j) => n + Math.max(0, j.to - j.from), 0);
  return { info, w, jobs, blocks, whole, booked: jobs.length, full: room > 0 ? Math.min(100, Math.round((100 * taken) / room)) : 0, hours: room / 60 };
}
export const workSpan = (w) => (!w || w.unknown ? "" : `${until(w.from)} to ${w.to === 1440 ? "midnight" : until(w.to)}`);
export const hoursWord = (n) => { const x = Math.round(n * 10) / 10; return `${x} ${x === 1 ? "hour" : "hours"}`; };
export function headline(page, sched, words, now, tz) {
  const active = page.people.filter((p) => p.is_active), today = todayInput(tz, now);
  if (!sched) return `${active.length} ${(active.length === 1 ? words.one : words.many).toLowerCase()}`;
  const away = active.filter((p) => offToday(p, sched, today, tz)), works = active.filter((p) => !away.includes(p) && worksOn(p, sched.days.find((d) => d.day === today) ?? { day: today }));
  const n = sched.bookings.filter((b) => todayInput(tz, new Date(b.start)) === today).length;
  return [`${works.length} working today`, away.length && `${away.length} on time off`, `${n.toLocaleString("en-US")} ${(n === 1 ? words.booking : words.bookings).toLowerCase()}`].filter(Boolean).join(", ");
}

// ---------- The list ----------
// everyone in one list: people on the schedule, members who aren't on it, and invitations for nobody on it
export function rowsOf(page) {
  const invites = page.invitations ?? [], used = new Set();
  const people = page.people.map((p) => { const i = !p.role && invites.find((x) => x.staff_id === p.id); if (i) used.add(i.id); return { ...p, key: p.id, kind: "person", invite: i || null }; });
  const members = (page.members ?? []).map((m) => ({ ...m, key: m.user_id, kind: "member", is_active: true }));
  return [...people, ...members, ...invites.filter((i) => !used.has(i.id)).map((i) => ({ key: i.id, kind: "invite", name: i.name, email: i.email, invite: i, is_active: true, joined_at: null }))];
}
export const accessOf = (r) => (r.role ? { word: roleWord(r.role), role: r.role } : r.invite ? { word: roleWord(r.invite.role), role: r.invite.role, note: r.invite.status === "expired" ? "Invitation expired" : r.invite.status === "failed" ? "Invitation not sent" : "Invitation pending" } : { word: "No access", role: null });
// who may be taken off the schedule, as the database has it (zella_staff_leave_guard): the owner's and an Admin's place by the owner only, and nobody else their own
export const mayDeactivate = (r, page) => page.can_manage && (page.can_set_roles || (!['owner', 'admin'].includes(r.role) && r.user_id !== page.me));
export const SHOWS = [["active", "Active"], ["pending", "Pending invitations"], ["none", "No access"], ["inactive", "Inactive"]];
const SHOW = { active: (r) => r.is_active, pending: (r) => Boolean(r.invite), none: (r) => r.is_active && !r.role && !r.invite, inactive: (r) => !r.is_active };
export const COLUMNS = [["title", "Job title"], ["status", "Status"], ["booked", null], ["access", "Access"], ["joined", "Joined"]];
const RANK = { owner: 0, admin: 1, manager: 2, staff: 3, viewer: 4 }, by = (a, b) => String(a ?? "\uffff").localeCompare(String(b ?? "\uffff"), "en", { sensitivity: "base" });
const SORT = { name: (a, b) => by(a.name, b.name), title: (a, b) => by(a.title || null, b.title || null), status: (a, b) => by(a.status?.[1], b.status?.[1]), booked: (a, b) => (a.today?.booked ?? -1) - (b.today?.booked ?? -1),
  access: (a, b) => (RANK[accessOf(a).role] ?? 9) - (RANK[accessOf(b).role] ?? 9), joined: (a, b) => by(a.joined_at, b.joined_at) };
export function pick(rows, { words = "", show = "active", sort = { key: "name", dir: "asc" } }) {
  const w = words.trim().toLowerCase(), list = rows.filter((r) => SHOW[show](r) && (!w || [r.name, r.email, r.title].some((x) => x?.toLowerCase().includes(w))));
  return list.sort((a, b) => (sort.dir === "desc" ? -1 : 1) * SORT[sort.key](a, b) || by(a.name, b.name));
}
export const initialsOf = (name) => { const w = (name ?? "").trim().split(/\s+/).filter(Boolean); return ((w[0]?.[0] ?? "") + (w.length > 1 ? w.at(-1)[0] : "")).toUpperCase() || "–"; };

// ---------- Hours ----------
export const DAYS = [["mon", "Monday"], ["tue", "Tuesday"], ["wed", "Wednesday"], ["thu", "Thursday"], ["fri", "Friday"], ["sat", "Saturday"], ["sun", "Sunday"]];
export const ownHours = (h) => Boolean(h && Object.keys(h).length);
export function hoursProblem(hours) {
  for (const [k, name] of DAYS) {
    const d = hours[k];
    if (!d?.on) continue;
    if (!d.start || !d.end || d.end <= d.start) return `${name}: the end time must be after the start time.`;
    if ((d.break_start || d.break_end) && (!d.break_start || !d.break_end || d.break_end <= d.break_start || d.break_start < d.start || d.break_end > d.end)) return `${name}: the break must be within the working hours.`;
  }
  return null;
}

// ---------- Time off ----------
const lastDay = (x, tz) => todayInput(tz, new Date(new Date(x.end).getTime() - 1000));
export const wholeDays = (x, tz) => minuteOf(x.start, todayInput(tz, new Date(x.start)), tz) === 0 && minuteOf(x.end, todayInput(tz, new Date(x.end)), tz) === 0;
export function datesWords(x, tz) {
  const a = todayInput(tz, new Date(x.start)), z = lastDay(x, tz), first = formatDay(x.start, tz), last = formatDay(new Date(new Date(x.end).getTime() - 1000), tz);
  if (wholeDays(x, tz)) return a === z ? first : `${first} to ${last}`;
  const t = (v) => clockWords(clockOf(minuteOf(v, todayInput(tz, new Date(v)), tz)));
  return a === z ? `${first}, ${t(x.start)} to ${t(x.end)}` : `${first}, ${t(x.start)} to ${last}, ${t(x.end)}`;
}
export function durationWords(x, tz) {
  if (!wholeDays(x, tz)) return hoursWord((new Date(x.end) - new Date(x.start)) / 36e5);
  let n = 1; for (let d = todayInput(tz, new Date(x.start)); d < lastDay(x, tz) && n < 400; d = addDays(d, 1)) n += 1;
  return `${n} ${n === 1 ? "day" : "days"}`;
}
export const affectsWords = (n, one, many) => (n ? `${n.toLocaleString("en-US")} ${(n === 1 ? one : many).toLowerCase()} to reschedule` : `No ${many.toLowerCase()} affected`);
// what the form asks for, as times in the business's own zone: { from, to } or { problem }
export function offTimes(f, tz, today) {
  if (!f.day || (f.whole ? !f.last : !f.from || !f.until)) return { problem: f.whole ? "Choose a start date and an end date." : "Choose a date, a start time and an end time." };
  if (f.day < today) return { problem: "Choose dates from today on." };
  if (f.whole && f.last < f.day) return { problem: "The end date can't be before the start date." };
  const from = zonedDateTime(f.day, f.whole ? "00:00" : f.from, tz), to = f.whole ? dayStart(addDays(f.last, 1), tz) : zonedDateTime(f.day, f.until, tz);
  if (to <= from) return { problem: "The end time must be after the start time." };
  if (to - from > 60 * 864e5) return { problem: "Time off can be up to 60 days at a time." };
  return { from: from.toISOString(), to: to.toISOString() };
}

// ---------- On call ----------
export const shiftWords = (s) => `${clockWords(s.starts)} to ${clockWords(s.ends)}`;
export const byWeekday = (shifts) => [1, 2, 3, 4, 5, 6, 0].map((n) => ({ n, name: DAYS[(n + 6) % 7][1], shifts: (shifts ?? []).filter((s) => s.kind === "weekly" && s.weekday === n).sort((a, b) => a.starts.localeCompare(b.starts)) }));
export { addDays, dayStart, weekOf };
