// PickerChip (CRM page system, batch 1; owner 9 Dec 2026: the conversation's Assigned to, Priority and Status as one
// professional control row instead of plain selects). Pure rules: the keyboard inside the menu, what the chip shows, who
// may change it, and the Inbox's three option lists built from the values the server already stores.
import { test } from "node:test";
import assert from "node:assert/strict";
import { assigneeOptions, choiceOptions, chipView, pickerKey, priorityOptions, statusOptions, inboxCanEdit } from "../src/ui/pickerLogic.js";

test("the menu's keyboard: arrows move and wrap, Home and End jump, Enter and Space choose, Escape closes, Tab leaves", () => {
  assert.deepEqual(pickerKey("ArrowDown", 0, 3), { move: 1 });
  assert.deepEqual(pickerKey("ArrowDown", 2, 3), { move: 0 });
  assert.deepEqual(pickerKey("ArrowUp", 0, 3), { move: 2 });
  assert.deepEqual(pickerKey("Home", 2, 3), { move: 0 });
  assert.deepEqual(pickerKey("End", 0, 3), { move: 2 });
  assert.deepEqual(pickerKey("Enter", 1, 3), { choose: 1 });
  assert.deepEqual(pickerKey(" ", 1, 3), { choose: 1 });
  assert.deepEqual(pickerKey("Escape", 1, 3), { close: true, refocus: true });
  assert.deepEqual(pickerKey("Tab", 1, 3), { close: true, refocus: false });
  assert.equal(pickerKey("a", 1, 3), null);
});

test("the closed chip: ArrowDown, Enter and Space open it on the chosen option", () => {
  for (const k of ["ArrowDown", "Enter", " "]) assert.deepEqual(pickerKey(k, -1, 3, { closed: true, selected: 2 }), { open: 2 });
  assert.equal(pickerKey("ArrowLeft", -1, 3, { closed: true, selected: 2 }), null);
});

test("priority: the stored values with the badge table's tones; Normal is neutral", () => {
  assert.deepEqual(priorityOptions().map((o) => [o.value, o.label, o.tone]), [["urgent", "Urgent", "danger"], ["high", "High", "warning"], ["normal", "Normal", "neutral"]]);
});

test("status: the stored values (open, pending, closed) with their words and tones", () => {
  assert.deepEqual(statusOptions().map((o) => [o.value, o.label, o.tone]), [["open", "Open", "info"], ["pending", "Waiting on them", "warning"], ["closed", "Closed", "neutral"]]);
});

test("assigned to: Assign to me first (when I'm on the team), then Unassigned, then the team with initials", () => {
  const roster = [{ user_id: "u2", name: "Kai Brennan" }, { user_id: "u1", name: "Ines Moreau" }];
  const opts = assigneeOptions(roster, "u1");
  // the team list leaves me out, since Assign to me already stands for me
  assert.deepEqual(opts.map((o) => o.value), ["u1", "", "u2"]);
  assert.equal(opts[0].label, "Assign to me");
  assert.equal(opts[1].label, "Unassigned");
  assert.equal(opts[2].initials, "KB");
  // assigned to me, the chip shows my name, not "Assign to me"
  assert.equal(chipView(opts, "u1").label, "Ines Moreau");
  // not on the roster (or no signed in person): no Assign to me
  assert.deepEqual(assigneeOptions(roster, "someone-else").map((o) => o.label), ["Unassigned", "Kai Brennan", "Ines Moreau"]);
  assert.deepEqual(assigneeOptions([], null).map((o) => o.label), ["Unassigned"]);
});

test("the chip shows the chosen option; an unknown value says so plainly; the check is on the chosen one", () => {
  const v = chipView(priorityOptions(), "high");
  assert.equal(v.label, "High");
  assert.equal(v.tone, "warning");
  assert.equal(v.selected, 1);
  assert.equal(chipView(priorityOptions(), "weird").label, "Not set");
  const a = chipView(assigneeOptions([{ user_id: "u2", name: "Kai Brennan" }], null), "u2");
  assert.equal(a.label, "Kai Brennan");
  assert.equal(chipView(assigneeOptions([], null), "").label, "Unassigned");
  assert.equal(chipView(assigneeOptions([], null), "").muted, true);
  // assigned to someone no longer on the roster
  assert.equal(chipView(assigneeOptions([], null), "u9").label, "Team member");
});

test("viewers see the three fields as read only text; everyone else can change them", () => {
  assert.equal(inboxCanEdit("viewer"), false);
  for (const r of ["owner", "admin", "manager", "staff"]) assert.equal(inboxCanEdit(r), true, r);
});

test("a call's outcome: Not set first (muted), then the stored outcomes in their badge tones", () => {
  const OUT = { resolved: "Resolved", booked: "Booked", callback_needed: "Callback needed", spam: "Spam" };
  const TONE = { resolved: "success", booked: "success", callback_needed: "warning", spam: "" };
  const opts = choiceOptions(OUT, TONE, "Not set");
  assert.deepEqual(opts.map((o) => [o.value, o.label, o.tone]), [["", "Not set", "neutral"], ["resolved", "Resolved", "success"],
    ["booked", "Booked", "success"], ["callback_needed", "Callback needed", "warning"], ["spam", "Spam", "neutral"]]);
  assert.equal(opts[0].muted, true);
  assert.equal(chipView(opts, "callback_needed").tone, "warning");
  assert.equal(chipView(opts, "").label, "Not set");
});

test("a plain list of words (the hand over reasons) becomes choices whose value is the word", () => {
  const opts = choiceOptions(["Caller asked for a person", "Emergency"]);
  assert.deepEqual(opts.map((o) => [o.value, o.label, o.tone]), [["Caller asked for a person", "Caller asked for a person", "neutral"], ["Emergency", "Emergency", "neutral"]]);
});
