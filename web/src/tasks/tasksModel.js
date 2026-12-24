// What the Tasks page lists and says. Pure: tests/tasksHub.test.mjs.
import { addDays, dayBounds, nameOr } from "../home/homeReads.js";
import { formatDay, formatTime, todayInput, zonedDateTime } from "../businessTime.js";
import { whenWords } from "../calls/callWords.js";
import { titleNumbers } from "../crm/taskTitle.js";

export const TASK_PAGES = ["tasks", "follow"];
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

// ---------- Which view is open (owner approved 24 Dec 2026: a day board) ----------
// board, list and done are /app/tasks; follow keeps /app/follow. The lists the page had before (?show=mine, today, all, done) still open.
export const viewHref = (base, view) => (view === "follow" ? `${base}/follow` : view === "board" ? `${base}/tasks` : `${base}/tasks?view=${view}`);
export function viewIn(page, search) {
  if (page === "follow") return "follow";
  const q = new URLSearchParams(search), view = q.get("view"), old = q.get("show");
  return ["list", "done"].includes(view) ? view : old === "done" ? "done" : ["mine", "today", "all"].includes(old) ? "list" : "board";
}

// ---------- The board ----------
// Late: its time has passed. Today: due later today. Later: after today, or without a day.
export const COLUMNS = [["late", "Late", "danger"], ["today", "Today", "brand"], ["later", "Later", "info"], ["done", "Done today", "success"]];
export function columnOf(t, tz, now = new Date()) {
  if (!t.due_at) return "later";
  const due = new Date(t.due_at);
  return due < now ? "late" : due < dayBounds(todayInput(tz, now), tz).end ? "today" : "later";
}
// A new task for today: at 5 PM, or later when that is close or gone; no day once the day is over
export function startToday(tz, now = new Date()) {
  const date = todayInput(tz, now), five = zonedDateTime(date, "17:00", tz), late = laterToday(tz, now);
  if (!late) return { date: "", time: "" };
  return { date, time: new Date(late) <= five ? "17:00" : new Intl.DateTimeFormat("en-GB", { hour: "2-digit", minute: "2-digit", hourCycle: "h23", timeZone: tz }).format(new Date(late)) };
}
const URGENCY = { urgent: 0, high: 1, normal: 2 };
export const inOrder = (rows) => [...rows].sort((a, b) => (URGENCY[a.priority] ?? 2) - (URGENCY[b.priority] ?? 2) || (a.due_at ? Date.parse(a.due_at) : Infinity) - (b.due_at ? Date.parse(b.due_at) : Infinity) || (a.id < b.id ? -1 : 1));

// The one task to do next, for this person: what is late or due today, theirs before nobody's, never one someone else has. What was
// skipped comes back when nothing else is left.
export function nextUp(open, { me, tz, skipped = [], now = new Date() }) {
  const mine = inOrder(open.filter((t) => (!t.assigned_to || t.assigned_to === me) && columnOf(t, tz, now) !== "later"));
  const rank = (t) => (skipped.includes(t.id) ? 4 + skipped.indexOf(t.id) : 0) + (columnOf(t, tz, now) === "late" ? 0 : 1) + (t.assigned_to ? 0 : 0.5);
  return mine.sort((a, b) => rank(a) - rank(b))[0] ?? null;
}

// How the day goes: what was finished today, what is still open for today (the late ones too), how many the receptionist added.
export function dayOf(open, doneToday, tz, now = new Date()) {
  const left = open.filter((t) => columnOf(t, tz, now) !== "later"), all = [...left, ...doneToday];
  return { done: doneToday.length, left: left.length, late: left.filter((t) => columnOf(t, tz, now) === "late").length, of: all.length, byAi: all.filter((t) => t.source === "ai").length };
}
export const dayWords = ({ done, of }) => (!of ? "Nothing planned today" : done === of ? "All done today" : done === 0 ? "Let's start" : done * 2 > of ? "More than halfway" : done * 2 === of ? "Halfway there" : "Good start");

// Who has how much, the busiest first; nobody's last
export function whoHas(open, nameOf) {
  const n = new Map();
  for (const t of open) n.set(t.assigned_to ?? "", (n.get(t.assigned_to ?? "") ?? 0) + 1);
  return [...n].map(([id, count]) => ({ id, name: id ? (nameOf[id] ?? "Team member").split(" ")[0] : "Nobody yet", count })).sort((a, b) => (a.id ? 0 : 1) - (b.id ? 0 : 1) || b.count - a.count || a.name.localeCompare(b.name));
}

const WORDS = ["no", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten"];
const inWords = (n) => WORDS[n] ?? String(n);
// "Five things left today, two of them late."
export function leftSentence({ left, late }) {
  if (!left) return "Nothing left for today.";
  const n = inWords(left);
  return `${n[0].toUpperCase()}${n.slice(1)} ${left === 1 ? "thing" : "things"} left today${!late ? "" : late === left ? (left === 1 ? ", and it is late" : ", all of them late") : `, ${inWords(late)} of them late`}.`;
}

// ---------- Changing a task's day ----------
// The quick choices when a day is picked: tomorrow and next Monday, at 9 in the morning of the business
export function dayChoices(tz, now = new Date()) {
  const today = todayInput(tz, now), tomorrow = addDays(today, 1), dow = new Date(`${today}T12:00:00Z`).getUTCDay(), monday = addDays(today, ((8 - dow) % 7) || 7);
  return [["Tomorrow", tomorrow], ...(monday === tomorrow ? [] : [["Next Monday", monday]])];
}
// Dropped on Today, or Later today: a time that still comes, by the end of the business's day; null once the day is over.
export function laterToday(tz, now = new Date()) {
  const end = dayBounds(todayInput(tz, now), tz).end, at = new Date(Math.ceil((now.getTime() + 2 * 3600000) / 1800000) * 1800000);
  return at < end ? at.toISOString() : null;
}

// ---------- The task's own next step ----------
// { icon, label, tint, call | conversation | write }: a call for what needs talking, a message where one is open or a word is enough. Never to
// someone who asked not to be reached that way.
// The title's own words decide first; a task of your team that is about neither has no such step ("Order the color for Ana's visit").
const WRITE = new Set(["reactivation", "retention_check", "quote_review"]);
const SAYS_CALL = /\b(call|phone|ring)\b/i, SAYS_WRITE = /\b(text|message|write|email|send|tell|ask|remind)\b/i;
export function nextStep(t, person, { messages = false } = {}) {
  const first = nameOr(personFirst(person), "") || "them", no = !person || person.do_not_contact;
  const call = !no && person.phone && !person.do_not_call ? { icon: "call", label: `Call ${first}`, tint: "danger", call: person.phone } : null;
  const canWrite = messages && !no && ((person.phone && !person.do_not_sms) || (person.email && !person.do_not_email));
  if (messages && !person?.do_not_contact && UUID.test(t.conversation_id ?? "")) return { icon: "sms", label: `Message ${first}`, tint: "info", conversation: t.conversation_id };
  const write = canWrite ? { icon: "sms", label: `Message ${first}`, tint: "info", write: person.id } : null;
  const says = SAYS_CALL.test(t.title ?? "") ? "call" : SAYS_WRITE.test(t.title ?? "") ? "write" : t.source === "staff" ? null : WRITE.has(t.kind) ? "write" : "call";
  return says === "call" ? call ?? write : says === "write" ? write ?? call : null;
}
const personFirst = (p) => p?.first_name?.trim() || p?.company_name?.trim() || null;
export const taskIcon = (t, step) => (step ? [step.icon, step.tint] : t.kind === "quote_review" ? ["request_quote", "warning"] : t.source === "automation" ? ["bolt", "brand"] : ["checklist", "warning"]);

// ---------- The story so far (zella_task_story) ----------
// { icon, tint, text, at, conversation | call }, oldest first. story is null while it can't be read: then only what the task itself knows.
const CHANGED = { due_at: "changed the day", assigned_to: "gave it to someone else", priority: "changed how urgent it is", added: "added this task", completed: "finished it", cancelled: "dismissed it", reopened: "opened it again" };
export function storyOf(t, story, { receptionist, person, nameOf }) {
  const who = nameOr(person, "") || "They", items = [];
  if (story?.message) items.push({ icon: "sms", tint: "info", text: story.message.text ? `${who} wrote: "${story.message.text}"` : `${who} wrote`, at: story.message.at, conversation: story.message.conversation_id });
  if (story?.call) items.push({ icon: "call", tint: "info", text: story.call.summary || `A call with ${receptionist}`, at: story.call.at, call: story.call.id });
  const changes = story?.changes ?? [], has = (what) => changes.some((c) => c.what === what), ended = t.status === "done" ? "completed" : "cancelled";
  if (!has("added")) items.push({ icon: t.source === "ai" ? "support_agent" : t.source === "staff" ? "person" : "bolt", tint: "brand", text: t.source === "ai" ? `${receptionist} made this task` : t.source === "staff" ? "Your team added this task" : "An automation added this task", at: t.created_at });
  for (const c of changes) items.push({ icon: { added: "person", completed: "check", cancelled: "close" }[c.what] ?? "edit", tint: c.what === "completed" ? "success" : "brand", text: `${c.by_name || "Your team"} ${CHANGED[c.what] ?? "changed this task"}`, at: c.at });
  for (const n of story?.notes ?? t.notes ?? []) items.push({ icon: "sticky_note_2", tint: "warning", text: `${n.by_name || "Your team"}: ${n.text}`, at: n.at });
  if (t.status !== "open" && t.completed_at && !has(ended)) items.push({ icon: ended === "completed" ? "check" : "close", tint: ended === "completed" ? "success" : "brand", text: `${t.completed_by ? assigneeWord(t.completed_by, nameOf) : "Your team"} ${CHANGED[ended]}`, at: t.completed_at });
  return items.sort((a, b) => Date.parse(a.at) - Date.parse(b.at));
}

// The list view's search: the task's words and the person's name, never a phone number
export const matches = (t, name, words) => { const q = words.trim().toLowerCase(); return !q || `${t.title} ${name ?? ""}`.toLowerCase().includes(q); };
// The database doesn't have the board's functions yet
export const notYet = (error) => ["PGRST202", "42883"].includes(error?.code);

// ---------- Its words ----------
export const cameFrom = (t, receptionist) => (t.source === "staff" ? ["person", "Your team"] : t.source === "ai" ? ["support_agent", t.call_id ? `${receptionist}, from a call` : t.conversation_id ? `${receptionist}, from a text` : receptionist] : ["bolt", "Automation"]);
export function cardWhen(t, tz, now = new Date()) {
  if (t.status !== "open") return formatTime(t.completed_at, tz);
  if (!t.due_at) return "No day";
  const day = todayInput(tz, new Date(t.due_at)), today = todayInput(tz, now);
  return day === today ? formatTime(t.due_at, tz) : day === addDays(today, -1) ? "Yesterday" : day === addDays(today, 1) ? "Tomorrow" : formatDay(t.due_at, tz);
}

const TASK_KIND = {
  follow_up: "Follow up", overdue_contact: "Lead not contacted", duplicate_review: "Possible duplicate", onboarding: "Onboarding", quote_review: "Open quote",
  staff_unavailable: "Staff unavailable", appointment_request: "Appointment request", reactivation: "Win back", retention_check: "Regular customer",
  record_attendance: "Attendance", no_allowed_time: "Contact by hand",
};
export const kindWord = (kind) => TASK_KIND[kind] ?? "";
export const sourceWord = (source, receptionist) => (source === "staff" ? "Added by your team" : source === "ai" ? `From ${receptionist}` : "Automation");
export const assigneeWord = (id, nameOf) => (id ? nameOf[id] ?? "Team member" : "Nobody yet");
export const taskLine = (t, { person, receptionist, nameOf }) => [kindWord(t.kind), nameOr(person, ""), sourceWord(t.source, receptionist), (t.assigned_to || t.status === "open") && assigneeWord(t.assigned_to, nameOf)].filter(Boolean).join(" · ");

export function taskBadge(t, tz, now = new Date()) {
  if (t.status !== "open") return t.status === "done" ? { label: "Done", tone: "success" } : { label: "Canceled", tone: "neutral" };
  if (t.due_at && new Date(t.due_at) < now) return { label: "Overdue", tone: "danger" };
  if (t.priority === "urgent") return { label: "Urgent", tone: "danger" };
  if (t.due_at && todayInput(tz, new Date(t.due_at)) === todayInput(tz, now)) return { label: "Due today", tone: "warning" };
  return t.priority === "high" ? { label: "High priority", tone: "warning" } : { label: "Open", tone: "neutral" };
}
export const taskDue = (t, tz, now = new Date()) => (t.status !== "open" ? whenWords(t.completed_at ?? t.created_at, tz, now) : t.due_at ? whenWords(t.due_at, tz, now) : "No due date");
// "Due today, 3:30 PM", "Done yesterday, 1:05 PM"
export function dueSentence(t, tz, now = new Date()) {
  const due = taskDue(t, tz, now);
  return t.status === "open" && !t.due_at ? due : `${t.status === "open" ? "Due" : taskBadge(t, tz, now).label} ${due.replace(/^(Today|Tomorrow|Yesterday)/, (w) => w.toLowerCase())}`;
}

export const formTitleProblem = (title) => (!title.trim() ? "Give it a short title."
  : titleNumbers(title).length ? "Leave the phone number out of the title: lists show it to everyone. Choose who the task is about, or add a callback for someone new." : "");
