// What the Clients page shows and says. Pure: tests/clientsHub.test.mjs. The figures come from sql/zella_clients.sql.
import { formatDay, formatLongDate, todayInput } from "../businessTime.js";
import { whenWords } from "../calls/callWords.js";
import { humanize } from "../copy/labels.js";
import { taskTitle } from "../crm/taskTitle.js";
import { addDays, nameOr } from "../home/homeReads.js";
import { todayConfig } from "../todayConfig.js";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
export const CLIENT_PAGES = ["customers", "leads"];
export const personHref = (base, id) => `${base}/customers?person=${id}`;
export const personIn = (search) => { const id = new URLSearchParams(search).get("person"); return UUID.test(id ?? "") ? id : null; };
export const listIn = (search) => new URLSearchParams(search).get("view") === "list";
// The database doesn't have the page's functions yet
export const notYet = (error) => ["PGRST202", "42883"].includes(error?.code ?? error);

// ---------- Each industry's words and boxes (D-375) ----------
// Where people come back often: regulars and the months they came. Elsewhere (a lawyer, an agent, a plumber) those boxes would sit empty.
const REPEAT = new Set(["beauty-salon", "spa-wellness", "fitness", "dental", "healthcare", "pet-care-veterinary", "restaurant", "hospitality", "education", "cleaning-services", "landscaping-lawn-care", "pest-control"]);
// Where a birthday greeting is usual
const BIRTHDAYS = new Set(["beauty-salon", "spa-wellness", "fitness", "dental", "healthcare", "restaurant", "hospitality"]);
export const upper = (s) => s && s[0].toUpperCase() + s.slice(1);
// "HVAC Technician" in a sentence: "HVAC technician"
const inSentence = (s) => String(s).split(" ").map((w) => (w.length > 1 && w === w.toUpperCase() ? w : w.toLowerCase())).join(" ");
// term: makeTerm(workspace). "Order Support" with "Order Support Requests": one of them is an order support request
export function clientWords(term, industry) {
  const one = inSentence(term("appointment")), visits = inSentence(term("appointments"));
  return { visit: visits.startsWith(`${one} `) ? visits.replace(/s$/, "") : one, visits, staff: todayConfig(industry).staffColumn ? inSentence(term("staff")) : null, repeat: REPEAT.has(industry), birthdays: BIRTHDAYS.has(industry) };
}

// ---------- Names ----------
export const nameOf = (p) => nameOr([p?.first_name, p?.last_name].filter(Boolean).join(" ") || p?.company_name, "No name yet");
export const firstOf = (p) => nameOr(p?.first_name?.trim() || p?.company_name?.trim(), "them");
// one steady tint for a person
const TINTS = ["brand", "info", "warning", "success"];
export const tintOf = (id) => TINTS[[...String(id ?? "")].reduce((h, c) => (h * 31 + c.codePointAt(0)) % 997, 0) % TINTS.length];

// ---------- The groups on top ----------
export const GROUPS = [["new", "New this month", "person_add", "info"], ["regular", "Regular", "favorite", "brand"], ["away", "Inactive", "history", "warning"], ["birthday", "Upcoming birthdays", "cake", "success"]];
export const groupsFor = (w) => GROUPS.filter(([k]) => (k !== "regular" || w.repeat) && (k !== "birthday" || w.birthdays));
const weekday = (date) => new Intl.DateTimeFormat("en-US", { weekday: "long", timeZone: "UTC" }).format(new Date(`${date}T12:00:00Z`));
export const birthdayWords = (date, tz, now = new Date()) => { const today = todayInput(tz, now); return date === today ? "today" : date === addDays(today, 1) ? "tomorrow" : `on ${weekday(date)}`; };
export function groupLine(key, g, tz, w, now = new Date()) {
  if (key === "birthday") return g.first ? `Next: ${nameOr(g.first.name, "Someone")}, ${birthdayWords(g.first.date, tz, now).replace("on ", "")}` : "None in the next 7 days";
  return { new: `Since ${new Intl.DateTimeFormat("en-US", { month: "long", timeZone: tz }).format(now)} 1`, regular: `3 or more ${w.visits} in 12 months`, away: `No ${w.visit} in over 90 days` }[key];
}

// ---------- One client in the list ----------
// 38 days: "every 5 weeks"
export function gapWords(days) {
  if (!days) return "";
  const w = Math.round(days / 7);
  if (days < 10) return days <= 1.5 ? "every day" : days < 6 ? `every ${Math.round(days)} days` : "every week";
  if (days < 75) return w === 4 ? "every month" : `every ${w} weeks`;
  const m = Math.round(days / 30.4);
  return m >= 12 ? "once a year" : `every ${m} months`;
}
export function aboutWords(p, tz, w, now = new Date()) {
  if (w.birthdays && p.birthday_soon) return `Birthday ${birthdayWords(p.birthday_soon, tz, now)}`;
  if (p.groups?.includes("away")) return `Last ${w.visit} ${formatDay(p.last_visit, tz)}`;
  if (p.gap_days) return `${upper(w.visits)} ${gapWords(p.gap_days)}`;
  return p.last_visit ? `Last ${w.visit} ${formatDay(p.last_visit, tz)}` : `Added ${formatDay(p.created_at, tz)}`;
}
export function nextBadge(p, tz, w, now = new Date()) {
  if (p.next_visit?.at) return [whenWords(p.next_visit.at, tz, now), "success"];
  if (p.groups?.includes("away") && p.last_visit) { const m = Math.floor((now - new Date(p.last_visit)) / 2629800000); return [m > 0 ? `Last ${w.visit} ${m === 1 ? "1 month" : `${m} months`} ago` : "Inactive", "warning"]; }
  return [`No upcoming ${w.visit}`, "neutral"];
}
export const monthsCount = (months) => [...(months ?? "")].filter((m) => m === "1").length;
export function monthEnds(tz, now = new Date()) {
  const [y, m] = todayInput(tz, now).split("-").map(Number), name = (n) => new Intl.DateTimeFormat("en-US", { month: "long", timeZone: "UTC" }).format(new Date(Date.UTC(y, n, 15)));
  return [name(m), name(m - 1)];   // twelve months: from the same month's next one a year ago, to this one
}

// ---------- How someone may be reached ----------
export const canCall = (p) => Boolean(p?.phone) && !p.do_not_contact && !p.do_not_call;
// what they opted out of, when that leaves no way to write to them; null when there is one, or no number and no address
export const writesOff = (p) => (!p || canWrite(p) ? null : p.do_not_contact ? "all" : [p.phone && "texts", p.email && "emails"].filter(Boolean).join(" and ") || null);
export const canWrite = (p) => Boolean(p) && !p.do_not_contact && ((Boolean(p.phone) && !p.do_not_sms) || (Boolean(p.email) && !p.do_not_email));

// their open conversation, only while neither texts nor emails are turned off (the board doesn't say which of the two it is); otherwise a
// new message, which offers only what they still allow
export const openTalk = (p) => (p?.conversation_id && !p.do_not_contact && !p.do_not_sms && !p.do_not_email ? p.conversation_id : null);

// ---------- Leads ----------
// key, name, what it means, the stage a lead dropped here gets
export const PATH = [["new", "New", "Not contacted yet", "new"], ["talking", "Contacted", "In conversation", "contacted"], ["fit", "Qualified", "Ready to book", "qualified"], ["booked", "Booked", "Last 7 days", "won"]];
export const stepOf = (stage) => ({ contacted: "talking", qualified: "fit", quote_sent: "fit", won: "booked", lost: "lost", unqualified: "lost" })[stage] ?? "new";
export function ago(at, now = new Date()) {
  const m = Math.max(0, Math.round((now - new Date(at)) / 60000)), h = Math.round(m / 60), d = Math.round(h / 24);
  return m < 1 ? "a moment" : m < 60 ? `${m} ${m === 1 ? "minute" : "minutes"}` : h < 24 ? `${h} ${h === 1 ? "hour" : "hours"}` : `${d} ${d === 1 ? "day" : "days"}`;
}
// what the card says about time: a new one waits, the others say who wrote or called last
export function waitWords(step, r, now = new Date()) {
  if (step === "new") { const min = (now - new Date(r.since)) / 60000; return [`Waiting ${ago(r.since, now)}`, min >= 30 ? "danger" : "warning"]; }
  if (step === "booked") return [`Booked ${ago(r.since, now)} ago`, "success"];
  if (!r.last_touch?.at) return ["No contact yet", "neutral"];
  const call = r.last_touch.how === "call", when = `${ago(r.last_touch.at, now)} ago`;
  return [r.last_touch.who === "us" ? `You ${call ? "called" : "wrote"} ${when}` : `${call ? "Called" : "Messaged"} you ${when}`, r.last_touch.who === "them" ? "warning" : "neutral"];
}
export function leadStep(step, r, { messages = false, book = false } = {}) {
  const first = firstOf(r), call = canCall(r) && { do: "call", icon: "call", label: `Call ${first}` }, write = messages && canWrite(r) && { do: "write", icon: "sms", label: `Message ${first}` };
  if (step === "booked") return null;
  if (step === "fit" && book) return { do: "book", icon: "event", label: `Book ${first}` };
  return (step === "new" ? call || write : r.conversation_id ? write || call : call || write) || null;
}
export function leadsSentence(open, waiting) {
  return open ? `${open} open ${open === 1 ? "lead" : "leads"}${waiting ? `, ${waiting} not contacted yet` : ""}` : "No open leads";
}

// ---------- One person's story ----------
export const storyKinds = (w) => [["", "All"], ["visits", upper(w.visits)], ["calls", "Calls"], ["messages", "Messages"], ["money", "Payments"], ["notes", "Notes"]];
const ICONS = { visit: ["event_available", "brand"], call: ["call", "info"], message: ["sms", "info"], payment: ["payments", "success"], refund: ["undo", "warning"], redemption: ["redeem", "success"], callback: ["phone_callback", "info"], followup: ["schedule_send", "info"], charge: ["receipt_long", "warning"], task: ["task_alt", "brand"], note: ["sticky_note_2", "warning"], file: ["attach_file", "info"], change: ["edit", "brand"], added: ["person_add", "success"] };
// One line of the story: its title, and what follows the time. The database writes the titles (sql/zella_clients.sql); a status is
// said only where the title doesn't already say it.
export function storySays(r, { money = "", length = "" } = {}) {
  const by = r.by_name ? [r.by_name] : [];
  switch (r.kind) {
    case "note": return { title: r.by_name ? `Note by ${r.by_name}` : "Note", more: [] };
    case "call": return { title: [r.title || "Call", length].filter(Boolean).join(", "), more: by };
    case "message": return { title: r.title, more: r.many > 1 ? [`${r.many} messages`] : [] };
    case "callback": return { title: `Callback ${humanize(r.status || "completed").toLowerCase()}`, more: [r.title, ...by].filter(Boolean) };
    case "followup": return { title: r.title, more: [] };
    case "task": return { title: taskTitle(r.title), more: by };
    case "visit": return { title: r.title, more: [r.status && humanize(r.status), r.by_name && `with ${r.by_name}`].filter(Boolean) };
    default: return { title: [r.title, money].filter(Boolean).join(", "), more: [r.status && humanize(r.status), ...by].filter(Boolean) };
  }
}
// Why leads were lost, as the business wrote it or as a code of ours
export const lostWords = (reason) => ({ unqualified: "Not a fit", other: "Other reason" })[reason] ?? (reason ? reason[0].toUpperCase() + reason.slice(1) : "No reason given");
export const storyIcon = (kind) => ICONS[kind] ?? ["history", "brand"];
export function byDay(rows, tz, now = new Date()) {
  const days = [], today = todayInput(tz, now);
  for (const r of rows) {
    const d = todayInput(tz, new Date(r.at)), name = d === today ? "Today" : d === addDays(today, -1) ? "Yesterday" : d === addDays(today, 1) ? "Tomorrow" : d.slice(0, 4) === today.slice(0, 4) ? formatLongDate(r.at, tz).replace(/^\w+, /, "") : new Intl.DateTimeFormat("en-US", { dateStyle: "long", timeZone: tz }).format(new Date(r.at));
    if (days.at(-1)?.[0] === name) days.at(-1)[1].push(r); else days.push([name, [r]]);
  }
  return days;
}
