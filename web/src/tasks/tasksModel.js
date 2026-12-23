// What the Tasks page lists and says. Pure: tests/tasksHub.test.mjs.
import { dayBounds, nameOr } from "../home/homeReads.js";
import { todayInput } from "../businessTime.js";
import { whenWords } from "../calls/callWords.js";
import { titleNumbers } from "../crm/taskTitle.js";

export const TASK_PAGES = ["tasks", "follow"];
export const TABS = [["mine", "Mine"], ["today", "Due today"], ["all", "All"], ["done", "Done"], ["follow", "Follow through"]];
const LISTS = ["mine", "today", "all", "done"];

// The two pages keep their addresses; which list is open is in the query, so a reload and Back keep it.
export const tabHref = (base, tab) => (tab === "follow" ? `${base}/follow` : `${base}/tasks?show=${tab}`);
export function tabIn(page, search, start) {
  if (page === "follow") return "follow";
  const asked = new URLSearchParams(search).get("show");
  return LISTS.includes(asked) ? asked : start;
}
// without an address of its own: Mine when something is mine, else All, so work nobody has is never missed
export const startTab = (open, workspace) => (open.some((t) => t.assigned_to && t.assigned_to === workspace.user_id) ? "mine" : "all");

export function listOf(tab, open, { me, tz, now = new Date() }) {
  if (tab === "mine") return open.filter((t) => t.assigned_to && t.assigned_to === me);
  if (tab !== "today") return open;
  const end = dayBounds(todayInput(tz, now), tz).end;
  return open.filter((t) => t.due_at && new Date(t.due_at) < end);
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
