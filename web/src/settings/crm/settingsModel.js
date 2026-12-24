// The Settings page's rules (owner approved 24 Dec 2026, D-385): which tab an address opens, whether the business is open, and the words its tabs show. No screen code: web/tests/settingsPage.test.mjs.
import { zoneDay, addDays, wallClock } from "../../lib/time.js";
import { hasBusinessSettings } from "../settingsAccess.js";

export const TABS = [["business", "Business profile"], ["hours", "Hours"], ["services", "Services"], ["communication", "Communication"], ["leads", "Leads"], ["integrations", "Integrations"], ["notifications", "Notifications"], ["security", "Security"]];
// Connected services are for owners and admins (ARCHITECTURE 27); staff and viewers have no business settings at all
export const tabsFor = (role) => (!hasBusinessSettings(role) ? [] : TABS.filter(([k]) => k !== "integrations" || role !== "manager"));

// The pages that aren't part of a tab: each group is its own page, with its pages as tabs across the top. Billing stays here until its own page is built (D-379)
export const GROUPS = { billing: "Billing", me: "My account", help: "Help and support", automations: "Automations", reports: "Reports" };
const PARENT = { profile: "business", team: "business", receptionist: "services", phone: "communication", calendar: "integrations", crm: "leads", industry: "business", messages: "communication" };
const PAGE_PARENT = { "team/assignment": "leads", "team/security": "security", "industry/services": "services", "industry/tables": "services", "industry/fields": "leads", "calendar/settings": "services", "calendar/rules": "hours", "calendar/notifications": "notifications", "crm/export": "security", "crm/communication": "communication", "notifications/history": "notifications" };
const isTab = (k) => TABS.some(([t]) => t === k);
export const parentOf = (section, sub) => PAGE_PARENT[`${section}/${sub}`] ?? PARENT[section] ?? (isTab(section) ? section : null);

// What /settings/<section>/<sub> opens: { tab } or { group, page } or { tab, page } with Back. Every address of the Settings page before this one still opens (links in emails, the
// calendar and mailbox sign ins come back to theirs). registry: this role's own pages. A page whose render is a word is part of that tab.
export function placeOf(role, registry, section, sub) {
  const tabs = tabsFor(role).map(([k]) => k), cat = registry.find((c) => c.key === section), first = registry[0];
  // a tab this role has, or its first tab with the reason: a page never opens under a tab the role can't
  const under = (tab, page) => (tabs.includes(tab) ? { tab, ...(page && { page }) } : { tab: tabs[0], missing: true, refused: isTab(tab) });
  if (!tabs.length) {
    const page = cat && (sub ? cat.items.find((i) => i.key === sub) : cat.items[0]);
    return page ? { group: cat, page } : cat ? { group: cat, page: cat.items[0], missing: true } : { group: first, page: first.items[0], missing: Boolean(section), refused: isTab(section) };
  }
  if (!section) return { tab: tabs[0] };
  if (!sub && isTab(section)) return under(section);
  if (!cat) return under(isTab(section) ? section : null);
  const page = sub ? cat.items.find((i) => i.key === sub) : GROUPS[section] ? cat.items[0] : null;
  if (page && typeof page.render === "string") return under(page.render);
  if (GROUPS[section]) return { group: cat, page: page ?? cat.items[0], ...(!page && { missing: true }) };
  const at = under(parentOf(section, sub), page); return sub && !page ? { ...at, missing: true } : at;
}

/* ---------- Hours ---------- */
export const DAY_NAMES = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"], WEEK = [1, 2, 3, 4, 5, 6, 0], FULL = 1440;
const mins = (t) => { const [h, m] = String(t).split(":").map(Number); return h * 60 + m; };
// a closing time at or before the opening time is the next morning; 11:59 PM is the end of the day (as zella_save_business_hours reads them)
export const spanOf = ({ opens, closes }) => { const o = mins(opens), c = mins(closes); return [o, c >= FULL - 1 ? FULL : c <= o ? c + FULL : c]; };
export const minutesOf = (ranges) => ranges.reduce((n, r) => { const [o, c] = spanOf(r); return Number.isFinite(c - o) ? n + c - o : n; }, 0);
export const hoursWord = (m) => { const h = Math.round((m / 60) * 100) / 100; return `${h} ${h === 1 ? "hour" : "hours"}`; };
const weekdayOf = (day) => new Date(`${day}T12:00:00Z`).getUTCDay();
const rangesOn = (s, day) => { const c = s.closures.find((x) => x.starts_on <= day && x.ends_on >= day); return c ? (c.opens ? [{ opens: c.opens, closes: c.closes }] : []) : s.hours.filter((h) => h.weekday === weekdayOf(day)); };
const clockIn = (now, zone) => { const p = Object.fromEntries(new Intl.DateTimeFormat("en-US", { timeZone: zone, hour: "2-digit", minute: "2-digit", hourCycle: "h23" }).formatToParts(now).map((x) => [x.type, x.value])); return Number(p.hour) * 60 + Number(p.minute); };
const wall = (m) => { const x = ((m % FULL) + FULL) % FULL; return wallClock(`${Math.floor(x / 60)}:${x % 60}`); };
// now, on the business's clock: open and until when, or closed and when it opens next. A shift that started yesterday still counts; ranges that touch are one. null: no hours saved
export function openState(s, zone, now = new Date()) {
  if (!s.hours.length && !s.closures.some((c) => c.opens)) return null;
  const today = zoneDay(now, zone), at = clockIn(now, zone), all = [];
  for (let d = -1; d <= 14; d++) for (const r of rangesOn(s, addDays(today, d))) { const [o, c] = spanOf(r); all.push([o + d * FULL, c + d * FULL]); }
  all.sort((a, b) => a[0] - b[0]);
  const spans = []; for (const [o, c] of all) { const last = spans.at(-1); if (last && o <= last[1]) last[1] = Math.max(last[1], c); else spans.push([o, c]); }
  const on = spans.find(([o, c]) => o <= at && at < c), day = (m) => Math.floor(m / FULL);
  if (on) return { open: true, words: on[1] - at > 7 * FULL ? "Open 24 hours" : `Closes ${day(on[1]) > 0 && on[1] !== FULL ? `${DAY_NAMES[weekdayOf(addDays(today, day(on[1])))]} ` : ""}at ${wall(on[1])}` };
  const next = spans.find(([o]) => o > at);
  return { open: false, words: next ? `Opens ${day(next[0]) === 0 ? "" : day(next[0]) === 1 ? "tomorrow " : `${DAY_NAMES[weekdayOf(addDays(today, day(next[0])))]} `}at ${wall(next[0])}` : "No upcoming hours" };
}
export const rangeWords = (o, c) => `${wallClock(o)} to ${wallClock(c)}`;
export const weekOf = (hours) => Object.fromEntries(WEEK.map((d) => [d, hours.filter((h) => h.weekday === d).map(({ opens, closes }) => ({ opens, closes }))]));
export const rowsOf = (days) => WEEK.flatMap((d) => days[d].map((r) => ({ weekday: d, opens: r.opens, closes: r.closes })));
export const hoursProblem = (days) => { for (const d of WEEK) for (const r of days[d]) { if (!r.opens || !r.closes) return `${DAY_NAMES[d]}: enter an opening and a closing time.`; if (r.opens === r.closes) return `${DAY_NAMES[d]}: the opening and closing times can't be the same.`; } return null; };

/* ---------- Profile ---------- */
// as typed -> as the database keeps it; "" for none, null when it isn't a phone number
export function phoneOf(text) { const t = text.trim(), d = t.replace(/\D/g, ""); if (!t) return ""; if (t.startsWith("+") && !t.startsWith("+1")) return d.length >= 8 && d.length <= 15 ? `+${d}` : null; const ten = d.length === 11 && d[0] === "1" ? d.slice(1) : d; return ten.length === 10 ? `+1${ten}` : null; }
export const webOf = (text) => { const t = text.trim(); return !t || /^https?:\/\//i.test(t) ? t : `https://${t}`; };
export const bareWeb = (url) => String(url ?? "").replace(/^https?:\/\//i, "").replace(/\/$/, "");
export const addressOf = (b) => [[b.address_line_1, b.address_line_2].filter(Boolean).join(", "), [b.city, [b.state, b.postal_code].filter(Boolean).join(" ")].filter(Boolean).join(", ")].filter(Boolean).join(", ");

/* ---------- Services ---------- */
export const durationWord = (m) => { const n = Number(m); if (!n) return ""; const h = Math.floor(n / 60), r = n % 60; return [h && `${h} hr`, r && `${r} min`].filter(Boolean).join(" "); };
const spoken = (m) => { const n = Number(m), h = Math.floor(n / 60), r = n % 60; return [h && `${h} ${h === 1 ? "hour" : "hours"}`, r && `${r} minutes`].filter(Boolean).join(" and "); };
export const serviceAnswer = (s) => { const facts = [s.price && `costs ${s.price.replace(/^From /, "from ")}`, s.duration_minutes && `takes ${spoken(s.duration_minutes)}`].filter(Boolean); return facts.length ? `${s.name} ${facts.join(" and ")}. Would you like to book it?` : `We offer ${s.name}. Would you like to book it?`; };
export function serviceProblem(s, others) {
  if (!s.name.trim()) return "Enter a service name.";
  if (others.some((o) => o.name.trim().toLowerCase() === s.name.trim().toLowerCase())) return "A service with this name already exists.";
  const t = String(s.duration_minutes).trim(); return t && !(/^\d{1,3}$/.test(t) && Number(t) >= 5 && Number(t) <= 480) ? "Duration is a whole number from 5 to 480 minutes." : null;
}

/* ---------- Messages ---------- */
// a template with made up details, so it reads as the message it becomes
export function sampleOf(text, { business, appointment, service }) {
  const x = { first_name: "Ana", business, appointment: String(appointment).toLowerCase(), date: "Friday, January 15", time: "10:00 AM", when: "Friday, January 15 at 10:00 AM", service, reschedule_line: "", offer_line: "", status_line: "Your order is ready.", suggestion: "a follow up visit" };
  return String(text ?? "").replace(/\{\{\s*(\w+)\s*\}\}/g, (_, k) => x[k] ?? `(${k.replace(/_/g, " ")})`);
}
// how carriers count a text: 160 plain characters, or 70 with any other; 153 and 67 each when it is longer
export function smsParts(text) { const plain = /^[\n\r -~£¥èéùìòÇØøÅåÆæßÉÄÖÑÜ§¿äöñüà¡€]*$/.test(text) && !text.includes("`"), n = plain ? text.length + (text.match(/[\^{}\\[\]~|€]/g)?.length ?? 0) : text.length, [one, more] = plain ? [160, 153] : [70, 67]; return n <= one ? 1 : Math.ceil(n / more); }
export const MAIN_TEMPLATES = ["appointment_confirmation", "appointment_reminder", "missed_call_follow_up", "lead_acknowledgement"];
// the templates in use, one row for each message with every channel it has
export function templateRows(list) { const by = new Map(); for (const t of list.filter((x) => x.inUse)) by.set(t.key, [...(by.get(t.key) ?? []), t]); return [...by].map(([key, all]) => ({ key, all: all.sort((a, b) => (a.channel === "sms" ? -1 : b.channel === "sms" ? 1 : 0)), channels: channelWords(all) })); }
const channelWords = (all) => { const c = new Set(all.map((t) => t.channel)); return c.has("sms") && c.has("email") ? "Text and email" : c.has("email") ? "Email" : "Text"; };

/* ---------- Leads ---------- */
export function ruleWhen(m, questions = []) { const asked = (k) => questions.find((q) => q.key === k)?.question ?? k.replace(/_/g, " "); return [m?.source && `Source is ${m.source.replace(/_/g, " ")}`, m?.keyword && `Notes contain “${m.keyword}”`, ...Object.entries(m?.answer_equals ?? {}).map(([k, v]) => `${asked(k)} ${v}`)].filter(Boolean).join(", ") || "All new leads"; }
export const LEAD_SOURCE = { phone: "Phone calls", call: "Phone calls", website: "Website", meta: "Facebook and Instagram", google: "Google Ads" };
export const ruleThen = (r, names) => [r.assign_to && `Assigned to ${names[r.assign_to] ?? "a former staff member"}`, r.set_priority && `${r.assign_to ? "" : "Set to "}${r.set_priority} priority`].filter(Boolean).join(", ");
export const qualifies = (q) => (q.qualifies_when?.equals !== undefined ? String(q.qualifies_when.equals) : q.qualifies_when?.min !== undefined ? `${q.qualifies_when.min} or more` : "Any answer");
export const ROUTING = { round_robin: "Distributed evenly", least_busy: "Assigned by lowest workload", off: "Not assigned automatically" };
export const keyOf = (question, taken) => { const base = question.toLowerCase().normalize("NFKD").replace(/[^a-z0-9]+/g, "_").replace(/^_+|_+$/g, "").slice(0, 34) || "question"; let k = base, n = 2; while (taken.includes(k)) k = `${base}_${n++}`; return k; };
// the first few sources, the rest together
export function sourceRows(people, label) {
  const n = {}; for (const p of people) { const k = p.source || "other"; n[k] = (n[k] ?? 0) + 1; }
  const by = {}; for (const [k, v] of Object.entries(n)) by[label(k)] = (by[label(k)] ?? 0) + v;
  const all = Object.entries(by).sort((a, b) => b[1] - a[1]); return all.length <= 4 ? all : [...all.slice(0, 3), ["Other sources", all.slice(3).reduce((s, [, v]) => s + v, 0)]];
}

/* ---------- Notifications ---------- */
// What the server really does (zella_notify, zella_claim_notification_emails): a notice for the business shows to everyone in the app; warnings and urgent ones are also emailed to owners and admins
export const EVENTS = [
  ["emergency", "danger", "Emergency call", "All staff", ["App", "Email"]], ["support_agent", "warning", "Escalated call not answered", "All staff", ["App"]], ["person_add", "success", "New lead assigned", "Assigned staff", ["App"]], ["phone_callback", "info", "Callback assigned", "Assigned staff", ["App"]],
  ["sms_failed", "warning", "Message delivery failed", "All staff", ["App", "Email"]], ["verified_user", "info", "Approval request", "All staff", ["App", "Email"]], ["event_busy", "info", "Time off request", "Owners, admins, managers", ["App"]],
];
export const REPORT_ROLES = [["owner", "Owners"], ["admin", "Admins"], ["manager", "Managers"]];
export const REPORT_HOURS = Array.from({ length: 24 }, (_, h) => [String(h), wallClock(`${h}:0`)]);

/* ---------- Security ---------- */
const ACTIONS = { "business.hours_updated": "Business hours updated", "business.profile_updated": "Business profile updated", "business.terminology_updated": "Terminology updated", "receptionist.services_changed": "Services updated", "member.role_changed": "Role changed", member_offboarded: "Access removed", staff_invited: "Invitation sent", invitation_revoked: "Invitation canceled", "staff.sign_in_linked": "Sign in linked", review_link_changed: "Review link updated", "website_form.updated": "Website form updated" };
const VIEWED = { calls: "calls", messages: "messages", automations: "automations", automation_runs: "automation activity", platform_emails: "emails from Zella Voice", call_usage: "call usage" };
export const logTitle = (a, humanize) => (a.action === "platform.business_data_viewed" ? `Zella Voice viewed your ${VIEWED[a.view] ?? "data"}` : ACTIONS[a.action] ?? humanize(a.action));
export const logLook = (action) => (/export|deleted|erase|delet/.test(action) ? ["download", "warning"] : /role|access|sign_in|mfa|offboard|key/.test(action) ? ["key", "brand"] : /member|invit|staff/.test(action) ? ["person_add", "success"] : /platform|viewed/.test(action) ? ["visibility", "info"] : ["edit", "info"]);
