// CodeAnt #683 (R12e; UX-1, UX-3): while the failed payment stop is enforced the database refuses members' writes
// (R12b), so the Calendar and Tables pages hide their own write controls too, as the shell's add and book actions are
// hidden: New appointment, Block time, booking from an empty time, dragging a booking, the booking panel's and a block's
// actions; Walk in, Reservation, seating and the waitlist. The booking panel says why in the same words as the banner.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { PAYMENT_STOP_READ_ONLY, paymentStopBanner } from "../src/paymentStop.js";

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
  assert.match(cal, /const canEdit = !stopped && WRITE_ROLES\.includes\(workspace\.role\);/);
  assert.match(cal, /\{canEdit && <button[^\n]*setBlocking\(true\)/, "Block time");
  assert.match(cal, /\{canEdit && <button[^\n]*setBooking\(\{ date: a\.dateStr/, "New appointment");
  assert.match(cal, /action=\{canEdit && <button[^\n]*setBooking\(\{ date: a\.dateStr/, "the empty calendar's New appointment");
  assert.match(cal, /onBook=\{canEdit \? bookAt : undefined\} onMove=\{canEdit \? dropAppt : undefined\}/, "empty time and drag");
  assert.match(cal, /<BookingPanel[\s\S]*?stopped=\{stopped\}/);
  assert.match(cal, /<BlockDetail[^\n]*canEdit=\{canEdit\}/);
  // the empty calendar says why it offers no booking (main's Empty, with a month view, since #683)
  assert.match(cal, /\{!canEdit \? \(stopped \? PAYMENT_STOP_READ_ONLY : `Your role can view \$\{term\("appointments"\)\.toLowerCase\(\)\} but not change them\.`\)/);
});

// CodeAnt nitpick on #683 (BusinessPages.jsx:357): viewers never write (TEN-9), so the calendar's write controls follow
// the same roles as the booking panel's, from one list, whether or not the payment stop is on
test("Calendar: a viewer gets no booking, blocking or moving, with or without the stop", async () => {
  const pages = src("BusinessPages.jsx");
  assert.match(pages, /import \{ BookingPanel, WRITE_ROLES \} from "\.\/BookingPanel";/);
  assert.match(src("BookingPanel.jsx"), /export const WRITE_ROLES = \["owner", "admin", "manager", "staff"\];/);
  assert.match(src("BookingPanel.jsx"), /const canWrite = WRITE_ROLES\.includes\(workspace\.role\) && !stopped;/);
});

test("the booking panel and a block offer no changes while stopped, and the panel says why", () => {
  const panel = src("BookingPanel.jsx");
  assert.match(panel, /stopped = false/);
  assert.match(panel, /const canWrite = WRITE_ROLES\.includes\(workspace\.role\) && !stopped;/);
  assert.match(panel, /stopped \? PAYMENT_STOP_READ_ONLY : /);
  const block = between(src("BusinessPages.jsx"), "function BlockDetail", "const VIEWS");
  assert.match(block, /footer=\{canEdit \? </);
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

test("a booking that can't be moved still opens on a click (read only while stopped, or not movable)", () => {
  // with no onMove the press used to be dropped, so a click opened nothing; now it is kept as a fixed press
  const grid = src("BusinessCalendar.jsx");
  assert.match(grid, /const fixed = !canDrag\(appt\) \|\| !onMove;/);
  assert.match(grid, /if \(!g \|\| g\.fixed\) return;/);
});
