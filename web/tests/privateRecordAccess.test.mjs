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
  const picker = records.slice(start, records.indexOf('<Field label="Due">'));
  assert.ok(start > 0, "the picker is shown only when canAssign");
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
