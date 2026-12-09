// Phone pages (redesign, 9 Dec 2026; docs/superpowers/specs/2026-12-09-crm-phone-design.md): the pure parts of
// Today's week strip (Structured, day agenda), the number card row (Apple Stocks) and the filter pills (Fresha).
import { test } from "node:test";
import assert from "node:assert/strict";
import { filterPills, kpiRow, shiftDay, weekStrip } from "../src/crm/phonePages.js";

test("the week strip is the Sunday to Saturday week holding the chosen day", () => {
  const s = weekStrip("2026-12-09", "2026-12-09");
  assert.deepEqual(s.days.map((d) => d.date), ["2026-12-06", "2026-12-07", "2026-12-08", "2026-12-09", "2026-12-10", "2026-12-11", "2026-12-12"]);
  assert.deepEqual(s.days.map((d) => d.weekday), ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]);
  assert.deepEqual(s.days.map((d) => d.num), [6, 7, 8, 9, 10, 11, 12]);
  assert.equal(s.month, "December 2026");
  const chosen = s.days.filter((d) => d.selected);
  assert.equal(chosen.length, 1);
  assert.equal(chosen[0].date, "2026-12-09");
  assert.equal(chosen[0].today, true);
});

test("a day picked in another week moves the strip there, and today is not marked in it", () => {
  const s = weekStrip("2026-12-20", "2026-12-09");
  assert.equal(s.days[0].date, "2026-12-20");
  assert.equal(s.days[6].date, "2026-12-26");
  assert.equal(s.days.some((d) => d.today), false);
  assert.equal(s.days.find((d) => d.selected).date, "2026-12-20");
});

test("a week across two months names both", () => {
  assert.equal(weekStrip("2026-11-30", "2026-12-09").month, "November to December 2026");
  assert.equal(weekStrip("2026-12-31", "2026-12-09").month, "December 2026 to January 2027");
});

test("today stays marked when another day of its week is chosen", () => {
  const s = weekStrip("2026-12-11", "2026-12-09");
  assert.equal(s.days.find((d) => d.today).date, "2026-12-09");
  assert.equal(s.days.find((d) => d.selected).date, "2026-12-11");
});

test("shiftDay moves by whole days across months and years", () => {
  assert.equal(shiftDay("2026-12-31", 1), "2027-01-01");
  assert.equal(shiftDay("2026-03-01", -1), "2026-02-28");
  assert.equal(shiftDay("2026-12-09", -7), "2026-12-02");
});

test("the number card row keeps the order and says which figures didn't load", () => {
  const row = kpiRow([
    { key: "bookings", label: "Appointments today", value: 6 },
    { key: "spam", label: "Spam", missing: true },
    { key: "leads", label: "New leads", loading: true },
    { key: "guests", label: "Total guests", hidden: true },
  ]);
  assert.deepEqual(row.map((r) => r.key), ["bookings", "spam", "leads"]);
  assert.deepEqual(row.map((r) => r.state), ["value", "missing", "loading"]);
  assert.equal(row[1].note, "Didn't load");
  assert.equal(row[0].value, 6);
});

test("a zero is a figure, not a missing one", () => {
  assert.equal(kpiRow([{ key: "missed", label: "Missed calls", value: 0 }])[0].state, "value");
  assert.equal(kpiRow([{ key: "x", label: "X", value: null }])[0].state, "missing");
});

test("filter pills come from the page's own filter, exactly one selected", () => {
  const pills = filterPills([["all", "All"], ["follow", "Needs follow up"], ["mine", "Mine"]], "follow");
  assert.deepEqual(pills, [
    { key: "all", label: "All", selected: false },
    { key: "follow", label: "Needs follow up", selected: true },
    { key: "mine", label: "Mine", selected: false },
  ]);
  // a value the options don't hold selects the first, so a pill is always marked
  assert.deepEqual(filterPills([["all", "All"], ["x", "X"]], "gone").map((p) => p.selected), [true, false]);
});
