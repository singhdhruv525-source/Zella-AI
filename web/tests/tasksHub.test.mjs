// The Tasks item (ARCHITECTURE 18.4b, D-352, D-370): the day board's columns, what comes next, its words, and titles without phone numbers.
import test from "node:test";
import assert from "node:assert/strict";
import { storySays } from "../src/clients/clientModel.js";
import { readFileSync, readdirSync } from "node:fs";
import { cameFrom, cardWhen, columnOf, dayChoices, dayOf, dayWords, dueSentence, formTitleProblem, inOrder, laterToday, leftSentence, matches, nextStep, nextUp, startToday, storyOf, taskBadge, taskDue, taskLine, viewHref, viewIn, whoHas } from "../src/tasks/tasksModel.js";
import { taskTitle, titleNumbers } from "../src/crm/taskTitle.js";

const TZ = "America/New_York", now = new Date("2026-12-22T19:05:00Z"), at = (h) => new Date(now.getTime() + h * 3600000).toISOString();
const src = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), "utf8");
const T = [
  { id: "late", due_at: at(-30), assigned_to: "me", status: "open" }, { id: "today", due_at: at(2), assigned_to: null, status: "open" },
  { id: "midnight", due_at: "2026-12-23T04:59:00Z", assigned_to: "other", status: "open" }, { id: "tomorrow", due_at: "2026-12-23T05:00:00Z", assigned_to: "me", status: "open" }, { id: "none", due_at: null, assigned_to: null, status: "open" },
];
const column = (name) => T.filter((t) => columnOf(t, TZ, now) === name).map((t) => t.id).join(" ");

test("a column is the task's day, on the business's own day; no open task is left out", () => {
  assert.equal(column("late"), "late");
  assert.equal(column("today"), "today midnight", "until the business's own midnight");
  assert.equal(column("later"), "tomorrow none", "a task without a day waits in Later");
});

test("in a column: urgent first, then the earliest, then those without a day", () => {
  assert.deepEqual(inOrder([{ id: "c", due_at: null }, { id: "b", due_at: at(3) }, { id: "a", due_at: at(1) }, { id: "u", due_at: at(9), priority: "urgent" }, { id: "h", due_at: at(9), priority: "high" }]).map((t) => t.id), ["u", "h", "a", "b", "c"]);
});

test("next up: late before today, mine before nobody's, never someone else's or a later day; a skipped one comes last", () => {
  const next = (rows, skipped) => nextUp(rows, { me: "me", tz: TZ, now, skipped })?.id;
  assert.equal(next(T), "late");
  assert.equal(next(T, ["late"]), "today");
  assert.equal(next(T, ["late", "today"]), "late", "all skipped: the first one skipped comes back");
  assert.equal(next(T.filter((t) => t.id === "midnight" || t.id === "tomorrow" || t.id === "none")), undefined);
  assert.equal(next([{ id: "n", due_at: at(-2), assigned_to: null }, { id: "m", due_at: at(-1), assigned_to: "me" }]), "m");
});

test("how the day goes, and who has what", () => {
  const day = dayOf(T, [{ id: "d", source: "ai" }], TZ, now);
  assert.deepEqual(day, { done: 1, left: 3, late: 1, of: 4, byAi: 1 });
  assert.equal(leftSentence(day), "3 tasks to do today, 1 overdue");
  assert.deepEqual([{ left: 0, late: 0 }, { left: 1, late: 0 }, { left: 1, late: 1 }, { left: 2, late: 2 }, { left: 12, late: 0 }].map(leftSentence), ["No tasks due today", "1 task to do today", "1 task to do today, 1 overdue", "2 tasks to do today, 2 overdue", "12 tasks to do today"]);
  assert.deepEqual([[0, 0], [0, 3], [1, 4], [2, 4], [4, 4]].map(([done, of]) => dayWords({ done, of })), ["No tasks today", "0% complete", "25% complete", "50% complete", "100% complete"]);
  assert.deepEqual(whoHas(T, { me: "Maya Example" }).map((w) => [w.name, w.count]), [["Maya", 2], ["Team", 1], ["Unassigned", 2]], "unassigned last");
});

test("a new day: later today only while there is one, tomorrow, next Monday", () => {
  assert.equal(laterToday(TZ, now), "2026-12-22T21:30:00.000Z", "two hours on, at the half hour");
  assert.equal(laterToday(TZ, new Date("2026-12-23T03:30:00Z")), null, "late in the evening the day is over");
  assert.deepEqual([now, new Date("2026-12-22T23:10:00Z"), new Date("2026-12-23T03:30:00Z")].map((n) => startToday(TZ, n)), [{ date: "2026-12-22", time: "17:00" }, { date: "2026-12-22", time: "20:30" }, { date: "", time: "" }], "a new task for today is never late at once");
  assert.deepEqual(dayChoices(TZ, now), [["Tomorrow", "2026-12-23"], ["Next Monday", "2026-12-28"]]);
  assert.deepEqual(dayChoices(TZ, new Date("2026-12-27T17:00:00Z")), [["Tomorrow", "2026-12-28"]], "on a Sunday they are the same day");
  assert.deepEqual(dayChoices(TZ, new Date("2026-12-28T17:00:00Z"))[1], ["Next Monday", "2027-01-04"]);
});

test("a task's next step: call or message, never someone who asked not to be reached", () => {
  const ana = { id: "p", first_name: "Ana", phone: "+15555550101", email: "ana@example.com" }, conversation_id = "0a000000-0000-4000-8000-000000000001", on = { messages: true };
  assert.deepEqual(nextStep({ kind: "follow_up" }, ana, on), { icon: "call", label: "Call Ana", tint: "danger", call: "+15555550101", person: "p" }, "and whose number it is, for the consent record");
  assert.equal(nextStep({ kind: "follow_up", conversation_id }, ana, on).conversation, conversation_id, "it came from a message: that conversation");
  assert.equal(nextStep({ kind: "retention_check" }, ana, on).write, "p");
  assert.equal(nextStep({ kind: "retention_check" }, ana).call, "+15555550101", "without Messages: a call");
  assert.equal(nextStep({ kind: "follow_up" }, { ...ana, do_not_call: true }, on).write, "p");
  assert.equal(nextStep({ kind: "retention_check" }, { ...ana, do_not_sms: true, do_not_email: true }, on).call, "+15555550101");
  assert.equal(nextStep({ kind: "follow_up" }, { ...ana, do_not_contact: true }, on), null);
  assert.equal(nextStep({ kind: "follow_up", conversation_id }, { ...ana, do_not_contact: true }, on), null, "not through the open conversation either");
  assert.equal(nextStep({ kind: "retention_check", conversation_id }, ana, on).conversation, conversation_id);
  for (const off of ["do_not_sms", "do_not_email"]) assert.deepEqual([nextStep({ kind: "retention_check", conversation_id }, { ...ana, [off]: true }, on)].map((s) => [s.conversation, s.write]), [[undefined, "p"]], `${off}: a new message, by what they still allow`);
  assert.equal(nextStep({ kind: "retention_check", conversation_id }, { ...ana, do_not_sms: true, do_not_email: true }, on).call, "+15555550101", "both turned off: never Message");
  assert.equal(nextStep({ kind: "retention_check", conversation_id }, { ...ana, do_not_sms: true, do_not_email: true, do_not_call: true }, on), null);
  assert.equal(nextStep({ kind: "follow_up" }, null, on), null);
  assert.equal(nextStep({ kind: "follow_up", source: "staff", title: "Order the color for Ana's visit" }, ana, on), null, "nothing to call or write about");
  assert.equal(nextStep({ kind: "follow_up", source: "staff", title: "Call Ana back" }, ana, on).icon, "call");
  assert.equal(nextStep({ kind: "follow_up", source: "ai", title: "Send Ana the price list" }, ana, on).write, "p");
});

test("the story so far: in order, in words, and only what the task knows while the rest can't be read", () => {
  const t = { source: "ai", status: "done", created_at: at(-5), completed_at: at(-1), completed_by: "u1" }, x = { receptionist: "Nora", person: "Mia Example", nameOf: { u1: "Theo Example" } };
  const story = { message: { conversation_id: "c", text: "It is for four people", at: at(-6) }, notes: [{ by_name: "Theo Example", text: "Use the new list", at: at(-3) }], changes: [{ what: "due_at", by_name: "Maya Example", at: at(-4) }, { what: "a_new_code", at: at(-2) }] };
  assert.deepEqual(storyOf(t, story, x).map((i) => i.text), ['Mia Example wrote: "It is for four people"', "Nora created the task", "Maya Example changed the due date", "Theo Example: Use the new list", "Your team updated the task", "Theo Example completed the task"]);
  const twice = storyOf({ ...t, source: "staff" }, { changes: [["completed", -1], ["reopened", -2], ["completed", -3], ["added", -5]].map(([what, h]) => ({ what, by_name: "Maya Example", at: at(h) })) }, x);
  assert.deepEqual(twice.map((i) => i.text), ["created the task", "completed the task", "reopened the task", "completed the task"].map((w) => `Maya Example ${w}`), "each once, with who did it");
  assert.deepEqual(storyOf({ source: "staff", status: "open", created_at: at(-5) }, null, x).map((i) => i.text), ["Your team created the task"]);
  assert.doesNotMatch(storyOf(t, { message: { text: "Hi", at: at(-6) } }, { ...x, person: "+15555550101" })[0].text, /555/, "a name that is a number is left out");
});

test("a card's words, and the search", () => {
  assert.deepEqual([at(2), at(-20), at(20), at(100), null].map((due_at) => cardWhen({ status: "open", due_at }, TZ, now)), ["4:05 PM", "Yesterday", "Tomorrow", "Sat, Dec 26", "No date"]);
  assert.deepEqual([{ source: "ai", call_id: "c" }, { source: "ai", conversation_id: "c" }, { source: "ai" }, { source: "staff" }, { source: "automation" }].map((t) => cameFrom(t, "Nora")[1]), ["Nora, from a call", "Nora, from a text", "Nora", "Your team", "Automation"]);
  assert.ok(matches({ title: "Order color" }, "Ana Example", " ana ") && matches({ title: "Order color" }, null, "COLOR") && !matches({ title: "Order color" }, "Ana Example", "ben"));
  // a number the list hides is never found by typing it: the match would say whose it is
  for (const words of ["555", "+15555550101", "(555) 555-0101"]) assert.ok(!matches({ title: "Call back +15555550101 or (555) 555-0101" }, null, words) && !matches({ title: "Order color" }, "+15555550101", words), words);
  assert.ok(matches({ title: "Call back +15555550101" }, null, "call back"));
});

test("a task's own words show no phone number outside its details", () => {
  // a customer's page names a task by its title only: its details and notes are never read there, however the code might spell them
  assert.deepEqual(["ComingUp.jsx", "clientModel.js"].map((f) => taskReads(src(`clients/${f}`))), [["id, title, due_at"], []]);
  assert.match(src("tasks/TaskBoard.jsx"), /\{hideNumbers\(said\[0\]\)\}/);
  assert.match(src("tasks/TaskBoard.jsx"), /\{hideNumbers\(note\.text\)\}/);
});

// The columns of every read of crm_tasks in a file: any quotes, spaces or line breaks. It fails closed: a mention whose columns can't be read
// as plain text (none named, a variable, a template with a value in it, the table's name in a constant or inside another table's select) counts as "*"
function taskReads(source) {
  const code = source.replace(/\/\*[\s\S]*?\*\//g, "").replace(/(^|\s)\/\/.*$/gm, "$1");
  const read = /^["'`]\s*(?:,\s*(["'`])((?:(?!\1)[\s\S])*)\1\s*,?\s*\)|\)\s*(?:\?\.|\.)\s*select\s*\(\s*(["'`])((?:(?!\3)[\s\S])*)\3\s*[,)])/;
  return [...code.matchAll(/crm_tasks/g)].map((m) => {
    if (!/\(\s*["'`]$/.test(code.slice(0, m.index))) return "*";
    const found = read.exec(code.slice(m.index + m[0].length)), cols = found && (found[2] ?? found[4]);
    return cols == null || cols.includes("${") ? "*" : cols;
  });
}

test("the guard below sees a read of crm_tasks however it is written", () => {
  const one = {
    'db.from("crm_tasks").select("id, body")': "id, body", "db.from('crm_tasks').select('id, body')": "id, body", "db.from(`crm_tasks`).select(`id, body`)": "id, body",
    "db.from( 'crm_tasks' )\n      .select(\n        'id, body',\n        { count: 'exact' })": "id, body", "db.from('crm_tasks')?.select(\"id\")": "id", "db.from('crm_tasks').select(`id,\n  body`)": "id,\n  body",
    "of('crm_tasks', 'id, body')": "id, body", "of(\n  `crm_tasks`,\n  \"id\",\n)": "id", "db.from('crm_tasks') /* all */ .select('body')": "body", "db.from('crm_tasks') // all\n .select('body')": "body",
    "db.from('crm_tasks').select()": "*", "db.from('crm_tasks').select(COLS)": "*", "db.from('crm_tasks').select(`id, ${more}`)": "*", "db.from('crm_tasks').select('id, ' + more)": "*", "of('crm_tasks')": "*",
    "const T = 'crm_tasks'; db.from(T).select('id')": "*", "db.from('customers').select('id, crm_tasks(body)')": "*",
  };
  for (const [code, cols] of Object.entries(one)) assert.deepEqual(taskReads(code), [cols], code);
  assert.deepEqual(taskReads("// crm_tasks in a comment\n/* crm_tasks */ db.from('callbacks')"), []);
});

test("a task's details leave the database only for the two places that show them (review of #1002)", () => {
  const root = new URL("../src", import.meta.url).pathname, all = readdirSync(root, { recursive: true }).filter((f) => /\.jsx?$/.test(f) && !/^(dev|admin)\//.test(f));
  const text = Object.fromEntries(all.map((f) => [f, readFileSync(`${root}/${f}`, "utf8")]));
  // the Tasks page reads all of a task; Home shows the details with the number hidden. Everyone else names the columns it shows
  const reads = all.flatMap((f) => taskReads(text[f]).map((cols) => [f, cols]));
  assert.ok(reads.length >= 7, String(reads.length));
  assert.deepEqual(reads.filter(([f, cols]) => /\*|\bbody\b|\bnotes\b/.test(cols) && f !== "tasks/TasksHub.jsx").map(([f, cols]) => `${f}: ${cols}`), ["BusinessToday.jsx: id, title, body, priority, due_at, customer_id, assigned_to"]);
  assert.match(text["BusinessToday.jsx"], /hideNumbers\(t\.body\)/);
  for (const f of ["BusinessWork.jsx", "BusinessLeads.jsx", "clients/ComingUp.jsx"]) { assert.match(text[f], /taskTitle\(t\.title\)/, f); assert.doesNotMatch(text[f], /<strong>\{t\.title\}/, f); }
});

test("the addresses: the board, its lists, the old lists still open, and Follow through keeps its own", () => {
  assert.deepEqual(["board", "list", "done", "follow"].map((v) => viewHref("/app", v)), ["/app/tasks", "/app/tasks?view=list", "/app/tasks?view=done", "/app/follow"]);
  assert.deepEqual(["", "?view=list", "?view=done", "?view=x", "?show=mine", "?show=today", "?show=all", "?show=done"].map((q) => viewIn("tasks", q)), ["board", "list", "done", "board", "list", "list", "list", "done"]);
  assert.equal(viewIn("follow", "?view=done"), "follow");
});

test("one badge says what matters most, with its word", () => {
  const b = (t) => taskBadge({ status: "open", priority: "normal", ...t }, TZ, now).label;
  assert.equal(b({ due_at: at(-1), priority: "urgent" }), "Overdue");
  assert.equal(b({ due_at: at(48), priority: "urgent" }), "Urgent");
  assert.equal(b({ due_at: at(2), priority: "high" }), "Due today");
  assert.equal(b({ due_at: at(48), priority: "high" }), "High priority");
  assert.equal(b({ due_at: null }), "Open");
  assert.equal(b({ status: "done", due_at: at(-1) }), "Completed");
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
  assert.equal(line({ kind: "follow_up", source: "ai" }), "Follow up · From Nora · Unassigned");
  assert.equal(line({ kind: "follow_up", source: "ai", status: "done" }), "Follow up · From Nora", "nobody to name once it is completed");
  assert.equal(line({ kind: "a_new_code", source: "staff", assigned_to: "gone" }), "Added by your team · Team member", "never a code or an id");
  assert.equal(line({ kind: "follow_up", source: "staff" }, "+1 555 555 0100"), "Follow up · Added by your team · Unassigned", "a name that is a number is left out");
});

test("a title never shows a phone number, however it was written; other numbers stay", () => {
  for (const n of ["+15555550101", "(555) 555-0101", "555-555-0101", "555.555.0101", "5555550101", "1 555 555 0101", "+44 20 7946 0958", "+442079460958"]) {
    assert.equal(taskTitle(`Follow up with ${n} today`), "Follow up with this number today", n);
    assert.equal(titleNumbers(`Follow up with ${n} today`).length, 1, n);
  }
  for (const t of ["Order 12 boxes", "Invoice 20261223", "Meet 2026-12-23 10:30", "Quote still open after 3 follow ups: Roof 2026", "Unit 555-0101", "Order 123456789012345678"]) assert.equal(taskTitle(t), t, t);
  assert.equal(taskTitle("Call +15555550101 or 555-555-0102"), "Call this number or this number");
  for (const n of ["555  555  0101", "555 - 555 - 0101", "555 . 555 . 0101", "(555)  555 - 0101", "1 - 555 - 555 - 0101", "+1  (555)  555 - 0101", "+44  20  7946  0958", "555 -\u00a0555 -\t0101", "555      555      0101"]) assert.equal(taskTitle(`Ring ${n} back`), "Ring this number back", n);
  for (const t of ["Codes 12 - 345 - 6789", "Lots 2234 - 567 - 8901", "Up +3 since 2025"]) assert.equal(taskTitle(t), t, t);
  // the database takes the same spaces (sql/zella_task_title_number.sql, tests/task_title_number), written out, since what it calls a space depends on its language
  const spaces = Array.from({ length: 65536 }, (_, i) => String.fromCharCode(i)).filter((c) => /\s/.test(c));
  assert.equal(spaces.length, 25);
  for (const c of spaces) assert.equal(taskTitle(`Ring 555${c}555${c}0101 back`), "Ring this number back", c.charCodeAt(0).toString(16));
  for (const f of ["zella_task_title_number", "zella_task_board"]) assert.ok(readFileSync(new URL(`../../sql/${f}.sql`, import.meta.url), "utf8").includes(String.raw`\s\u00a0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000\ufeff`), f);
  assert.equal(taskTitle("Possible duplicate: check a new enquiry"), "Possible duplicate: check a new inquiry", "written by the database before 23 Dec 2026");
  assert.equal(taskTitle(null), "Task");
});

test("a new task with a number in its title is stopped, with what to do instead", () => {
  assert.equal(formTitleProblem("  "), "Enter a task title.");
  assert.match(formTitleProblem("Call 555-555-0101"), /Remove the phone number from the title/);
  assert.equal(formTitleProblem("Order color stock"), "");
});

test("every place that shows a task's title takes the number out", () => {
  assert.match(src("BusinessToday.jsx"), /<strong>\{taskTitle\(t\.title\)\}<\/strong>/);
  assert.match(src("navigation/phoneHelpers.js"), /taskTitle\(t\.title\)/);
  assert.match(src("crm/needsNowNotes.js"), /taskTitle\(t\.title\)/);
  assert.doesNotMatch(storySays({ kind: "task", title: "Task completed: Call (555) 555-0101 back" }).title, /555/);
  assert.match(src("clients/ClientPage.jsx"), /line = storySays\(r, [\s\S]*>\{line\.title\}<\/p>/);
  assert.match(src("clients/ComingUp.jsx"), /title: taskTitle\(t\.title\)/);
  assert.match(src("BusinessLeads.jsx"), /<strong>\{taskTitle\(t\.title\)\}<\/strong>/);
  for (const f of ["tasks/TasksHub.jsx", "tasks/TaskPanel.jsx", "tasks/TaskBoard.jsx", "tasks/TaskList.jsx"]) assert.doesNotMatch(src(f), /\{t\.title\}|\$\{t\.title\}/, f);
});

test("one title and one row of tabs; the menu says the page has its own", () => {
  assert.equal(src("tasks/TasksHub.jsx").match(/<h1/g).length, 1);
  assert.match(src("tasks/TaskList.jsx"), /<SwipeRow key=\{t\.id\} className="tw:relative"/, "a row holds its own swipe buttons: without it they cover the page");
  assert.doesNotMatch(src("tasks/FollowThrough.jsx"), /<h1|PageHead/);
  assert.match(src("navigation/navConfig.js"), /id: "tasks", group: "customers", label: "Tasks", icon: "task_alt", ownTabs: true/);
  assert.match(src("navigation/CrmHeader.jsx"), /item\.ownTabs/);
});

test("a card changes its day by a drag, and by the keyboard and on a phone in the open task", () => {
  assert.match(src("tasks/TaskBoard.jsx"), /draggable=\{canMove \|\| undefined\}/);
  assert.match(src("tasks/TasksHub.jsx"), /canMove=\{canWrite && !ui\.phone\}/);
  assert.match(src("tasks/TaskPanel.jsx"), /Change due date/);
});

test("only a refund is answered on the board: every other approval is a customer's own answer", () => {
  assert.match(src("tasks/TasksHub.jsx"), /ours: canDecide \? waits\.find\(\(a\) => a\.kind === "refund"\) : null/);
  // staff aren't offered an answer the database refuses (zella_workflow_record: a manager or above)
  assert.match(src("tasks/TasksHub.jsx"), /const canDecide = canWrite && \["owner", "admin", "manager"\]\.includes\(workspace\.role\);/);
});

test("only owners, admins and managers give a task to someone (D-91)", () => {
  assert.match(src("tasks/TaskPanel.jsx"), /const gives = canAssignWork\(workspace\.role\);/);
  assert.match(src("tasks/TaskPanel.jsx"), /\{gives && Part\(\{ id: "who"/);
});

test("professional words only (owner, 24 Dec 2026): no small talk on the page", () => {
  for (const f of ["tasksModel.js", "TaskBoard.jsx", "TaskList.jsx", "TaskPanel.jsx", "TasksHub.jsx"]) assert.doesNotMatch(src(`tasks/${f}`).replace(/\/\/.*$/gm, "").replace(/\{\/\*.*?\*\/\}/g, ""), /[">][^"<]*(Nobody|enjoy the quiet|Let's start|Good start|story so far|Who has what|Give to someone|has it yet)/, f);
});
