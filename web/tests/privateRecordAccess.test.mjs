// Staff can't give anyone access to private record details (sql/zella_private_record_access.sql, TEN-9, PRV-3).
// The record screen must say why in plain words, and must not trip the guard on a save that changes nothing.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = (f) => readFileSync(new URL(f, import.meta.url), "utf8");
const shared = src("../src/BusinessShared.jsx");
const records = src("../src/BusinessRecords.jsx");
const sql = src("../../sql/zella_private_record_access.sql");

test("the database's refusal has its own words, checked before the generic access message", () => {
  assert.match(sql, /raise exception 'PRIVATE_ACCESS_GRANT'/);
  const at = shared.indexOf('"PRIVATE_ACCESS_GRANT"');
  assert.ok(at > 0, "explain() handles PRIVATE_ACCESS_GRANT");
  assert.ok(at < shared.indexOf("const code = Object.keys(CODE_MESSAGES)"), "it is matched before the generic codes");
  assert.match(shared, /Only an owner, admin or manager can give someone access to private details\./);
  // a staff member reopening closed work linked to private details gets this refusal too: the words name that change
  assert.match(shared, /Ask one of them to assign this, link it, change its date or reopen it\. Nothing was saved\./);
});

test("an unchanged due date is sent back exactly as stored", () => {
  // the input shows minutes only: converting it back would move a due time with seconds, which the guard reads as a
  // new access window for assigned work at a private record
  assert.match(records, /const shownDue = toInputDateTime\(record\?\.due_at, tz\);/);
  assert.match(records, /p_due_at: due === shownDue \? record\?\.due_at \?\? null :/);
});

// Owner decision D-91: only owners, admins and managers assign records. Staff see who has a record, never a picker.
test("staff see the assignee as text; only owners, admins and managers get the picker (UX-3: the server refuses too)", () => {
  assert.match(sql, /raise exception 'ASSIGN_NOT_ALLOWED'/);
  assert.match(records, /const canAssign = \["owner", "admin", "manager"\]\.includes\(workspace\.role\);/);
  const start = records.indexOf("{canAssign ? (");
  const end = records.indexOf('<Field label="Due"', start);
  const picker = records.slice(start, end);
  assert.ok(start > 0 && end > start, "the picker is shown only when canAssign, and ends where the due date starts");
  assert.match(picker, /<select value=\{assignee\}/, "owners, admins and managers get the picker");
  assert.match(picker, /<Field label="Assigned to" bare hint=/, "staff get plain text, not a form control");
  assert.match(picker, /<Assignee id=\{record\?\.assigned_to\} nameOf=\{roster\.nameOf\} \/>/);
  // staff can't change it, so a save sends the stored assignee back
  assert.match(records, /p_assigned_to: canAssign \? assignee \|\| null : record\?\.assigned_to \?\? null,/);
});

test("the assignment refusal has its own words", () => {
  const at = shared.indexOf('"ASSIGN_NOT_ALLOWED"');
  assert.ok(at > 0 && at < shared.indexOf("const code = Object.keys(CODE_MESSAGES)"), "matched before the generic codes");
  assert.match(shared, /Only an owner, admin or manager can assign work\./);
});

// "Open the existing one" swaps the record shown in the same modal: it must start fresh (remount), so an assignee,
// due time or field typed for the other record is never saved onto this one (CodeAnt, PR #255).
test("opening another record remounts the record modal, so no earlier state is saved onto it", () => {
  const tag = records.slice(records.indexOf("{modal && <RecordModal"), records.indexOf("/>", records.indexOf("{modal && <RecordModal")));
  assert.match(tag, /<RecordModal key=\{modal\.record\?\.id \?\? "new"\} /);
});

// CodeAnt nitpick on #255 (9 Dec 2026): a record still assigned to someone who is now a viewer must show that person in
// the picker, not fall back to "Nobody" (viewers can't be picked for new work, so they were filtered out)
test("the picker keeps the current assignee when they can no longer be picked", async () => {
  const { assigneeChoices } = await import("../src/crm/assignee.js");
  const list = [{ user_id: "a", name: "Ana", role: "staff" }, { user_id: "v", name: "Vic", role: "viewer" }];
  assert.deepEqual(assigneeChoices(list, "v"), [{ value: "v", label: "Vic" }, { value: "a", label: "Ana" }]);
  assert.deepEqual(assigneeChoices(list, "gone"), [{ value: "gone", label: "Team member" }, { value: "a", label: "Ana" }]);
  assert.deepEqual(assigneeChoices(list, "a"), [{ value: "a", label: "Ana" }]);
  assert.deepEqual(assigneeChoices(list, ""), [{ value: "a", label: "Ana" }]);
  assert.match(records, /assigneeChoices\(roster\.list, assignee\)\.map/);
});

// CodeAnt design nitpick on #255: the initials beside an assignee's name are decoration, so a screen reader announces
// the name once, not "JS Jo Smith"
test("an assignee's initials are hidden from screen readers; the name is read once", () => {
  const leads = src("../src/BusinessLeads.jsx");
  assert.match(leads, /<span className="ba-avatar xs" aria-hidden="true">\{initials\(name\)\}<\/span>\{name\}/);
});

// Impeccable Design Review nitpick on #255 (BusinessRecords.jsx:304): a staff member's assigned, open, dated work that
// links to another record can't have its date changed or cleared (the guard reads it as a new access window and refuses
// the whole save), so the date is shown read-only with the reason, before they try.
test("staff see a locked due date on dated assigned work that links to another record", async () => {
  const { dueLocked } = await import("../src/crm/assignee.js");
  const type = { fields: [{ key: "car", type: "record" }, { key: "note", type: "text" }] };
  const record = { assigned_to: "u1", closed_at: null, archived_at: null, due_at: "2026-12-10T09:00:00Z" };
  const car = { car: "0f1e2d3c-4b5a-6978-8796-a5b4c3d2e1f0" };
  assert.equal(dueLocked({ canAssign: false, type, record, data: car }), true);
  assert.equal(dueLocked({ canAssign: true, type, record, data: car }), false, "managers and above change it");
  assert.equal(dueLocked({ canAssign: false, type, record: { ...record, due_at: null }, data: car }), false, "an undated job may be given a date");
  assert.equal(dueLocked({ canAssign: false, type, record: { ...record, assigned_to: null }, data: car }), false, "unassigned work grants nothing");
  assert.equal(dueLocked({ canAssign: false, type, record: { ...record, closed_at: "2026-12-09T09:00:00Z" }, data: car }), false, "closed work grants no link");
  assert.equal(dueLocked({ canAssign: false, type, record: { ...record, archived_at: "2026-12-09T09:00:00Z" }, data: car }), false);
  assert.equal(dueLocked({ canAssign: false, type, record, data: { note: "x" } }), false, "no link");
  assert.equal(dueLocked({ canAssign: false, type, record, data: { car: "not a uuid" } }), false, "only a record id counts, as in the guard");
  assert.equal(dueLocked({ canAssign: false, type, record: null, data: car }), false, "a new record");
  assert.match(records, /<input type="datetime-local" value=\{due\} disabled=\{lockDue\}/);
  assert.match(records, /Only an owner, admin or manager can change the date of assigned work that links to another record\./);
});
