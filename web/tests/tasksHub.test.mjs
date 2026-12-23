// The Tasks item (ARCHITECTURE 18.4b, D-352): its tabs, what each lists, its words, and titles without phone numbers.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { dueSentence, formTitleProblem, listOf, startTab, tabHref, tabIn, taskBadge, taskDue, taskLine } from "../src/tasks/tasksModel.js";
import { taskTitle, titleNumbers } from "../src/crm/taskTitle.js";

const TZ = "America/New_York", now = new Date("2026-12-22T19:05:00Z"), at = (h) => new Date(now.getTime() + h * 3600000).toISOString();
const src = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), "utf8");
const T = [
  { id: "late", due_at: at(-30), assigned_to: "me", status: "open" }, { id: "today", due_at: at(2), assigned_to: null, status: "open" },
  { id: "midnight", due_at: "2026-12-23T04:59:00Z", assigned_to: "other", status: "open" }, { id: "tomorrow", due_at: "2026-12-23T05:00:00Z", assigned_to: "me", status: "open" }, { id: "none", due_at: null, assigned_to: null, status: "open" },
];
const ids = (tab) => listOf(tab, T, { me: "me", tz: TZ, now }).map((t) => t.id).join(" ");

test("each tab lists what it says, on the business's own day", () => {
  assert.equal(ids("mine"), "late tomorrow", "only what is assigned to me");
  assert.equal(ids("today"), "late today midnight", "due by the end of the business's today, the late ones too");
  assert.equal(ids("all"), "late today midnight tomorrow none", "nobody's tasks are never hidden");
});

test("the page opens on Mine when something is mine, else on All, so work nobody has is seen", () => {
  assert.equal(startTab(T, { user_id: "me", role: "staff" }), "mine");
  assert.equal(startTab(T, { user_id: "x", role: "manager" }), "all");
  assert.equal(startTab([], { user_id: "me", role: "viewer" }), "all");
});

test("the two addresses are kept, and each tab has one", () => {
  assert.deepEqual(["mine", "today", "all", "done", "follow"].map((t) => tabHref("/app", t)), ["/app/tasks?show=mine", "/app/tasks?show=today", "/app/tasks?show=all", "/app/tasks?show=done", "/app/follow"]);
  assert.equal(tabIn("tasks", "?show=done", "mine"), "done");
  assert.equal(tabIn("tasks", "", "all"), "all");
  assert.equal(tabIn("tasks", "?show=follow", "mine"), "mine", "not a list");
  assert.equal(tabIn("follow", "?show=done", "mine"), "follow");
});

test("one badge says what matters most, with its word", () => {
  const b = (t) => taskBadge({ status: "open", priority: "normal", ...t }, TZ, now).label;
  assert.equal(b({ due_at: at(-1), priority: "urgent" }), "Overdue");
  assert.equal(b({ due_at: at(48), priority: "urgent" }), "Urgent");
  assert.equal(b({ due_at: at(2), priority: "high" }), "Due today");
  assert.equal(b({ due_at: at(48), priority: "high" }), "High priority");
  assert.equal(b({ due_at: null }), "Open");
  assert.equal(b({ status: "done", due_at: at(-1) }), "Done");
  assert.equal(b({ status: "cancelled" }), "Canceled", "US spelling");
});

test("when: today, tomorrow or the day", () => {
  assert.equal(taskDue({ status: "open", due_at: at(2) }, TZ, now), "Today, 4:05 PM");
  assert.equal(taskDue({ status: "open", due_at: at(20) }, TZ, now), "Tomorrow, 10:05 AM");
  assert.equal(taskDue({ status: "open", due_at: null }, TZ, now), "No due date");
  assert.equal(taskDue({ status: "done", completed_at: at(-20) }, TZ, now), "Yesterday, 6:05 PM");
  assert.deepEqual([{ status: "open", due_at: at(2) }, { status: "open", due_at: null }, { status: "cancelled", completed_at: at(-20) }].map((t) => dueSentence(t, TZ, now)), ["Due today, 4:05 PM", "No due date", "Canceled yesterday, 6:05 PM"]);
});

test("the small line: what kind, who it is about, where it came from, who has it", () => {
  const line = (t, person) => taskLine({ status: "open", ...t }, { person, receptionist: "Nora", nameOf: { u1: "Sam" } });
  assert.equal(line({ kind: "quote_review", source: "automation", assigned_to: "u1" }, "Ana Example"), "Open quote · Ana Example · Automation · Sam");
  assert.equal(line({ kind: "follow_up", source: "ai" }), "Follow up · From Nora · Nobody yet");
  assert.equal(line({ kind: "follow_up", source: "ai", status: "done" }), "Follow up · From Nora", "nobody to name once it is done");
  assert.equal(line({ kind: "a_new_code", source: "staff", assigned_to: "gone" }), "Added by your team · Team member", "never a code or an id");
  assert.equal(line({ kind: "follow_up", source: "staff" }, "+1 555 555 0100"), "Follow up · Added by your team · Nobody yet", "a name that is a number is left out");
});

test("a title never shows a phone number, however it was written; other numbers stay", () => {
  for (const n of ["+15555550101", "(555) 555-0101", "555-555-0101", "555.555.0101", "5555550101", "1 555 555 0101", "+44 20 7946 0958", "+442079460958"]) {
    assert.equal(taskTitle(`Follow up with ${n} today`), "Follow up with this number today", n);
    assert.equal(titleNumbers(`Follow up with ${n} today`).length, 1, n);
  }
  for (const t of ["Order 12 boxes", "Invoice 20261223", "Meet 2026-12-23 10:30", "Quote still open after 3 follow ups: Roof 2026", "Unit 555-0101", "Order 123456789012345678"]) assert.equal(taskTitle(t), t, t);
  assert.equal(taskTitle("Call +15555550101 or 555-555-0102"), "Call this number or this number");
  assert.equal(taskTitle("Possible duplicate: check a new enquiry"), "Possible duplicate: check a new inquiry", "written by the database before 23 Dec 2026");
  assert.equal(taskTitle(null), "Task");
});

test("a new task with a number in its title is stopped, with what to do instead", () => {
  assert.equal(formTitleProblem("  "), "Give it a short title.");
  assert.match(formTitleProblem("Call 555-555-0101"), /Leave the phone number out of the title/);
  assert.equal(formTitleProblem("Order color stock"), "");
});

test("every place that shows a task's title takes the number out", () => {
  assert.match(src("BusinessToday.jsx"), /<strong>\{taskTitle\(t\.title\)\}<\/strong>/);
  assert.match(src("navigation/phoneHelpers.js"), /taskTitle\(t\.title\)/);
  assert.match(src("crm/needsNowNotes.js"), /taskTitle\(t\.title\)/);
  assert.match(src("BusinessProfile.jsx"), /taskTitle\(e\.task\.title\)/);
  assert.match(src("BusinessProfile.jsx"), /title: taskTitle\(k\.title\)/);
  assert.match(src("BusinessLeads.jsx"), /<strong>\{taskTitle\(t\.title\)\}<\/strong>/);
  for (const f of ["tasks/TasksHub.jsx", "tasks/TaskPanel.jsx"]) assert.doesNotMatch(src(f), /\{t\.title\}|\$\{t\.title\}/, f);
});

test("one title and one row of tabs; the menu says the page has its own", () => {
  assert.equal(src("tasks/TasksHub.jsx").match(/<h1/g).length, 1);
  assert.match(src("tasks/TasksHub.jsx"), /<SwipeRow key=\{t\.id\} className="tw:relative"/, "a row holds its own swipe buttons: without it they cover the page");
  assert.doesNotMatch(src("tasks/FollowThrough.jsx"), /<h1|PageHead/);
  assert.match(src("navigation/navConfig.js"), /id: "tasks", group: "customers", label: "Tasks", icon: "task_alt", ownTabs: true/);
  assert.match(src("navigation/CrmHeader.jsx"), /item\.ownTabs/);
});
