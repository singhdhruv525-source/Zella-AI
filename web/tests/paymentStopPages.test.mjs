// CodeAnt #683 (R12e; UX-1, UX-3): while the failed payment stop is enforced the database refuses members' writes
// (R12b), so the Calendar and Tables pages hide their own write controls too, as the shell's add and book actions are
// hidden: New appointment, Block time, booking from an empty time, dragging a booking, the booking panel's and a block's
// actions; Walk in, Reservation, seating and the waitlist. The booking panel says why in the same words as the banner.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { PAYMENT_STOP_READ_ONLY, paymentStopBanner } from "../src/paymentStop.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");

test("the shell hands the stop to Calendar and Tables", () => {
  const app = src("BusinessApp.jsx");
  assert.match(app, /<CalendarSection [^\n]*stopped=\{stopped\}/);
  assert.match(app, /<TablesPage [^\n]*stopped=\{stopped\}/);
});

// The Calendar is in the kit since 24 Dec 2026 (D-376); viewers never write (TEN-9), with or without the stop
test("Calendar: every write control is gated while stopped, and for a viewer", () => {
  const cal = src("calendar/CalendarHub.jsx");
  assert.match(cal, /stopped = false/);
  assert.match(cal, /const canEdit = workspace\.role !== "viewer" && !stopped;/);
  assert.match(cal, /\{canEdit && <Button variant="outline" onClick=\{\(\) => setForm\(\{ block: true \}\)\}/, "Block time");
  assert.match(cal, /\{canEdit && !phone && <Button data-pn-page-action onClick=\{\(\) => book\(\{\}\)\}/, "New appointment");
  assert.match(cal, /const bookAt = canEdit \? /, "an empty or open time");
  assert.match(cal, /onMove=\{canEdit \? moved : undefined\}/, "dragging");
  assert.match(cal, /\(canEdit \? free \?\? \[\] : \[\]\)/, "open times in a phone's list");
  assert.match(cal, /onBook=\{canEdit \? \(min\) => book/, "a table's open time");
  assert.match(cal, /onYes=\{canEdit && !block\.from_calendar \? unblock : /, "a blocked time");
  assert.match(cal, /\{stopped && workspace\.role !== "viewer" && <p[^\n]*PAYMENT_STOP_READ_ONLY/, "and says why");
  const wait = src("calendar/Waiting.jsx");
  assert.equal((wait.match(/canEdit && [^\n]{0,60}<Button/g) ?? []).length, 2, "approve and offer");
});

test("one booking offers no change while stopped or to a viewer, and says why", () => {
  const sheet = src("calendar/BookingSheet.jsx");
  assert.match(sheet, /const canEdit = workspace\.role !== "viewer" && !stopped;/);
  assert.match(sheet, /const main = !canEdit \|\| !row \? null/);
  assert.match(sheet, /stopped \? PAYMENT_STOP_READ_ONLY : /);
});

test("Tables: the page's one edit switch includes the stop", () => {
  const t = src("BusinessTables.jsx");
  assert.match(t, /export function TablesPage\(\{[^}]*stopped = false/);
  assert.match(t, /const canEdit = EDIT_ROLES\.includes\(workspace\.role\) && !stopped;/);
});

test("the reason is the banner's own words", () => {
  // coordinator's words (CodeAnt on #683): most things, not nothing, are refused while paused
  assert.equal(PAYMENT_STOP_READ_ONLY, "Until then you can look at everything, but most things can't be added or changed.");
  for (const role of ["owner", "admin", "staff"]) assert.match(paymentStopBanner(role, { paused: true, since: "x" }).body, new RegExp(PAYMENT_STOP_READ_ONLY.replace(/\./g, "\\.")));
});

test("a booking that can't be moved still opens on a press (read only while stopped, or not movable)", () => {
  const board = src("calendar/Board.jsx");
  assert.match(board, /if \(e\.button !== 0 \|\| !onMove \|\| !canMove\(b\)[^\n]*\) return;/, "no drag begins");
  assert.match(board, /onClick=\{\(\) => \{ if \(!dropped\.current\) onOpen\(b\); \}\}/, "the press opens it whatever the drag did");
});
