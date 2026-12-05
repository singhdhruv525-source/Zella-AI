// CodeAnt #683 (R12e; UX-1, UX-3): while the failed payment stop is enforced the database refuses members' writes
// (R12b), so the Calendar and Tables pages hide their own write controls too, as the shell's add and book actions are
// hidden: New appointment, Block time, booking from an empty time, dragging a booking, the booking panel's and a block's
// actions; Walk in, Reservation, seating and the waitlist. The booking panel says why in the same words as the banner.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { PAYMENT_STOP_NOTE, PAYMENT_STOP_READ_ONLY, paymentStopBanner } from "../src/paymentStop.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");
const between = (s, a, b) => s.slice(s.indexOf(a), s.indexOf(b, s.indexOf(a)));

test("the shell hands the stop to Calendar and Tables", () => {
  const app = src("BusinessApp.jsx");
  assert.match(app, /<CalendarPage [^\n]*stopped=\{stopped\}/);
  assert.match(app, /<TablesPage [^\n]*stopped=\{stopped\}/);
});

test("Calendar: every write control is gated while stopped", () => {
  const cal = between(src("BusinessPages.jsx"), "export function CalendarPage", "/* Calls ");
  assert.match(cal, /export function CalendarPage\(\{[^}]*stopped = false/);
  assert.match(cal, /const canEdit = !stopped;/);
  assert.match(cal, /\{canEdit && <button[^\n]*setBlocking\(true\)/, "Block time");
  assert.match(cal, /\{canEdit && <button[^\n]*setBooking\(\{ date: a\.dateStr/, "New appointment");
  assert.match(cal, /onBook=\{canEdit \? bookAt : undefined\} onMove=\{canEdit \? dropAppt : undefined\}/, "empty time and drag");
  assert.match(cal, /<BookingPanel[\s\S]*?stopped=\{stopped\}/);
  assert.match(cal, /<BlockDetail[^\n]*canEdit=\{canEdit\}/);
  assert.match(cal, /canEdit \? "Click an empty time to book one, or let your AI receptionist fill the calendar\." : <PaymentStopNote \/>/);
});

test("the booking panel and a block offer no changes while stopped, and the panel says why", () => {
  const panel = src("BookingPanel.jsx");
  assert.match(panel, /stopped = false/);
  assert.match(panel, /const canWrite = WRITE_ROLES\.includes\(workspace\.role\) && !stopped;/);
  assert.match(panel, /stopped \? <PaymentStopNote \/> : /);
  const block = between(src("BusinessPages.jsx"), "function BlockDetail", "const VIEWS");
  assert.match(block, /footer=\{canEdit \? </);
});

test("Tables: the page's one edit switch includes the stop", () => {
  const t = src("BusinessTables.jsx");
  assert.match(t, /export function TablesPage\(\{[^}]*stopped = false/);
  assert.match(t, /const canEdit = EDIT_ROLES\.includes\(workspace\.role\) && !stopped;/);
});

test("the banner ends with its own sentence (UX writer, #683)", () => {
  assert.equal(PAYMENT_STOP_READ_ONLY, "You can still see everything, but you can't add or change anything until then.");
  for (const role of ["owner", "admin"]) assert.match(paymentStopBanner(role, { paused: true, since: "x" }).body, new RegExp(PAYMENT_STOP_READ_ONLY.replace(/\./g, "\\.")));
});

test("a booking that can't be moved still opens on a click (read only while stopped, or not movable)", () => {
  // with no onMove the press used to be dropped, so a click opened nothing; now it is kept as a fixed press
  const grid = src("BusinessCalendar.jsx");
  assert.match(grid, /const fixed = !canDrag\(appt\) \|\| !onMove;/);
  assert.match(grid, /if \(!g \|\| g\.fixed\) return;/);
});

test("on a page the reason stands alone (UX writer, #683): the glossary's label, no \"until then\"", () => {
  assert.equal(PAYMENT_STOP_NOTE, "Paused for payment. You can still see everything, but you can't add or change anything until the plan bill is paid.");
  assert.doesNotMatch(PAYMENT_STOP_NOTE, /until then|your|\$|\d/);
});
