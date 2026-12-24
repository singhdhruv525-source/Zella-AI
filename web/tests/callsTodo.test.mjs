// To do on Calls (ARCHITECTURE 18.4b, D-367): one row a person, the most urgent and longest wait first, and what each row says.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { buildTodo, dueWords, rowWords, waitWords } from "../src/calls/todo.js";

const NOW = Date.parse("2026-12-23T15:00:00Z"), TZ = "America/New_York", MIN = 60000;
const ago = (min) => new Date(NOW - min * MIN).toISOString();
const call = (id, over) => ({ id, customer_id: null, from_number: null, status: "completed", summary: null, created_at: ago(60), escalated_at: ago(60), escalation_reason: "asked_for_person", ...over });
const back = (id, over) => ({ id, call_id: null, customer_id: null, contact_number: null, status: "due", priority: "normal", reason: "requested", attempts: 0, max_attempts: 3, due_at: ago(10), created_at: ago(90), summary: null, ...over });
const build = (over) => buildTodo({ now: NOW, ...over });
const words = (row, over) => rowWords(row, { receptionist: "Nora", tz: TZ, reasons: { requested: "Asked for a call back" }, now: NOW, ...over });

test("a person is one row, however many calls and callbacks they have", () => {
  const rows = build({ calls: [call("c1", { customer_id: "p1" })], callbacks: [back("b1", { customer_id: "p1", call_id: "c1" }), back("b2", { customer_id: "p1", call_id: "c0" })], missed: [call("c2", { status: "missed", customer_id: "p1" })] });
  assert.equal(rows.length, 1);
  assert.deepEqual([rows[0].section, rows[0].kind, rows[0].target, rows[0].more], ["person", "call", { call: "c1" }, 2], "its own callback says the same thing");
});

test("the same person is found by number, however it is written, and by call; two people without either stay two", () => {
  const rows = build({ callbacks: [back("b1", { customer_id: "p1", contact_number: "+15555550101" })], missed: [call("c1", { from_number: "(555) 555-0101" }), call("c2"), call("c3")] });
  assert.deepEqual(rows.map((r) => r.key).sort(), ["c:p1", "i:c2", "i:c3"]);
  assert.equal(build({ calls: [call("c4")], callbacks: [back("b4", { call_id: "c4", customer_id: "p4" })] }).length, 1);
});

test("an emergency first, then who has waited longest; what isn't due yet comes last", () => {
  const rows = build({ calls: [call("new", { escalated_at: ago(5) }), call("old", { escalated_at: ago(300) }), call("fire", { escalated_at: ago(1), escalation_reason: "emergency" })],
    callbacks: [back("later", { due_at: ago(-60) }), back("soon", { due_at: ago(-5) }), back("late", { due_at: ago(200) }), back("urgent", { due_at: ago(1), priority: "urgent" })] });
  assert.deepEqual(rows.map((r) => r.item.id), ["fire", "old", "new", "urgent", "late", "soon", "later"]);
  assert.deepEqual(rows.map((r) => r.section), ["person", "person", "person", "back", "back", "back", "back"]);
});

test("a callback Zella Voice has given up on needs a person; without the Calls page a row opens the callback", () => {
  assert.deepEqual(["needs_review", "escalated", "due"].map((status) => build({ callbacks: [back("b", { status })] })[0].section), ["person", "person", "back"]);
  const mine = { callbacks: [back("b", { call_id: "c" })] };
  assert.deepEqual(build(mine)[0].target, { call: "c" });
  assert.deepEqual(build({ ...mine, canCalls: false })[0].target, { callback: "b" });
  assert.deepEqual(build({}), []);
});

test("the badge says how long they have waited, or when it is due", () => {
  const badge = (item, over) => words(build({ callbacks: [back("b", item)] })[0], over).badge;
  assert.equal(words(build({ calls: [call("c", { escalated_at: ago(95) })] })[0]).badge, "Waiting 1 h 35 min");
  assert.equal(words(build({ calls: [call("c", { escalated_at: ago(6), escalation_reason: "emergency" })] })[0]).badge, "Emergency, waiting 6 min");
  assert.equal(badge({ due_at: ago(25) }), "Overdue 25 min");
  assert.equal(badge({ due_at: ago(0) }), "Due now");
  assert.equal(badge({ due_at: "2026-12-23T20:00:00Z" }), "Due at 3:00 PM");
  assert.equal(badge({ due_at: "2026-12-24T14:00:00Z", auto_call: true }), "Nora calls tomorrow at 9:00 AM");
  assert.equal(badge({ status: "in_progress" }), "Being called now");
  assert.equal(badge({ status: "waiting_on_customer" }), "Awaiting customer");
  assert.equal(badge({}, { stopWords: ["Paused: plan payment needed", "warning"] }), "Paused: plan payment needed");
  assert.match(dueWords("2026-12-28T14:00:00Z", TZ, NOW), /^Mon, Dec 28 at 9:00 AM$/);
  assert.deepEqual([0, 59, 60, 1439, 1440, 2880].map((m) => waitWords(m * MIN)), ["just now", "59 min", "1 h", "23 h 59 min", "1 day", "2 days"]);
});

test("a row says what they want, never a number, and says how much more there is", () => {
  const row = build({ callbacks: [back("b", { attempts: 2, contact_number: "+15555550101", summary: " Wants to move Friday. " }), back("b2", { contact_number: "+15555550101" })] })[0];
  assert.deepEqual([words(row).what, words(row).more], ["Wants to move Friday.", "Asked for a call back, 2 of 3 tries used, and 1 more"]);
  assert.equal(words(build({ missed: [call("m", { status: "missed" })] })[0]).what, "Missed call", "no reason saved, none said");
  assert.doesNotMatch(JSON.stringify(words(row)), /555/);
});

test("the menu's number is this list's length, from one read in the shell", () => {
  const app = readFileSync(new URL("../src/BusinessApp.jsx", import.meta.url), "utf8"), hub = readFileSync(new URL("../src/calls/CallsHub.jsx", import.meta.url), "utf8");
  assert.match(app, /calls: callsTodo\.rows\?\.length \?\? 0/);
  assert.match(app, /todo=\{callsTodo\}/);
  assert.match(hub, /viewsFor\(can, \{ todo: todo\.rows\?\.length/);
  assert.match(app, /urgent: attention \+ \(counts\.callbacks \?\? 0\)/, "Home's own rule for urgent is unchanged");
  assert.doesNotMatch(hub, /useCallsTodo/);
});

test("the menu's count reads open work only, never the whole call history", () => {
  const hook = readFileSync(new URL("../src/calls/useCallsTodo.js", import.meta.url), "utf8");
  assert.doesNotMatch(hook, /zella_calls_page|zella_calls_search_page/, "those count every call");
  assert.match(hook, /eq\("status", "missed"\)\.gte\("created_at", since\)/, "missed calls by index, with a first day");
  assert.match(hook, /eq\("needs_human", true\)\.is\("escalation_resolved_at", null\)/);
  assert.match(hook, /from\("callbacks"\)\.select\("\*"\)\.eq\("business_id", id\)\.not\("status", "in"/);
});
