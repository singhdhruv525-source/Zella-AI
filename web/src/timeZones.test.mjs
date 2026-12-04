// Dates and time zones on screen (date and time zone review of 2 Dec 2026; owner decisions AA20, AA21, AA23, AA27).
// Run under TZ=UTC, TZ=America/Los_Angeles and TZ=Pacific/Honolulu: every answer must be the same, because nothing
// here may depend on the device's own zone.
import test from "node:test";
import assert from "node:assert/strict";
import { zonedDateTime } from "./businessTime.js";

const iso = (d) => d.toISOString().slice(0, 16) + "Z";

test("F6: a booking time on the business's clock is the same instant whatever the device's zone", () => {
  assert.equal(iso(zonedDateTime("2027-03-15", "10:00", "America/New_York")), "2027-03-15T14:00Z");
  assert.equal(iso(zonedDateTime("2027-03-15", "10:00", "America/Phoenix")), "2027-03-15T17:00Z");
  assert.equal(iso(zonedDateTime("2027-03-15", "10:00", "Pacific/Honolulu")), "2027-03-15T20:00Z");
});

test("F6: 02:30 on 14 Mar 2027 doesn't exist in New York: read forward as 03:30 EDT, never 01:30 EST (as the database reads it)", () => {
  assert.equal(iso(zonedDateTime("2027-03-14", "02:30", "America/New_York")), "2027-03-14T07:30Z");
  assert.equal(iso(zonedDateTime("2027-03-14", "02:30", "America/Los_Angeles")), "2027-03-14T10:30Z");
  assert.equal(iso(zonedDateTime("2027-03-14", "01:30", "America/New_York")), "2027-03-14T06:30Z");
  assert.equal(iso(zonedDateTime("2027-03-14", "03:00", "America/New_York")), "2027-03-14T07:00Z");
});

test("F6: 01:30 on 7 Nov 2027 happens twice in New York: the second one, EST (the stated choice, the same as the database)", () => {
  assert.equal(iso(zonedDateTime("2027-11-07", "01:30", "America/New_York")), "2027-11-07T06:30Z");
  assert.equal(iso(zonedDateTime("2027-11-07", "00:30", "America/New_York")), "2027-11-07T04:30Z");
  assert.equal(iso(zonedDateTime("2027-11-07", "02:30", "America/New_York")), "2027-11-07T07:30Z");
});

import { addDays, dayRangeOf, daysBackStart, formatCalendarDate, formatInstant, setScreenZone, setViewerZone, subscribeZones, yourTime, zoneVersion, zoneAbbr, zoneDay, zoneMidnight } from "./lib/time.js";
import { exportCsv } from "./csvExport.js";

test("F11: a date-only value (an invoice due day, a custom Date field) is never shown a day early", () => {
  assert.equal(formatCalendarDate("2027-03-15"), "Mon, Mar 15");
  assert.equal(formatCalendarDate("2027-03-15", "date"), "Mar 15, 2027");
  assert.equal(formatCalendarDate("2027-03-15", "long"), "Monday, March 15");
  assert.equal(formatCalendarDate(""), "");
});

test("F14 and AA27: one formatter, an explicit zone, American style, labelled when asked", () => {
  const at = "2027-02-01T15:00:00Z";
  assert.equal(formatInstant(at, "America/Chicago"), "Feb 1, 2027 at 9:00 AM");
  assert.equal(formatInstant(at, "America/Chicago", { label: true }), "Feb 1, 2027 at 9:00 AM CT");
  assert.equal(formatInstant(at, "America/Phoenix", { style: "time", label: true }), "8:00 AM MST");
  assert.equal(formatInstant(at, "Pacific/Honolulu", { style: "day" }), "Mon, Feb 1");
  assert.throws(() => formatInstant(at, undefined), /needs a time zone/);
  assert.equal(["America/New_York", "America/Los_Angeles", "Pacific/Honolulu", "UTC"].map((z) => zoneAbbr(z, new Date(at))).join(" "), "ET PT HST UTC");
});

test("AA23: 'your time' beside a business time only when the viewer's clock reads differently", () => {
  const at = "2027-03-15T13:00:00Z";   // 9:00 AM in New York
  setViewerZone("America/Los_Angeles");
  assert.equal(formatInstant(at, "America/New_York", { style: "time", label: true, yours: true }), "9:00 AM ET, 6:00 AM your time");
  setViewerZone("America/New_York");
  assert.equal(yourTime(at, "America/New_York"), "");
  assert.equal(formatInstant(at, "America/New_York", { style: "time", label: true, yours: true }), "9:00 AM ET");
  setViewerZone("America/Toronto");   // another zone with the same clock: nothing to add
  assert.equal(yourTime(at, "America/New_York"), "");
  setViewerZone(null);
});

test("AA23: the viewer's own day is named when it isn't the business's", () => {
  setViewerZone("America/New_York");
  assert.equal(yourTime("2027-03-15T02:00:00Z", "UTC"), "10:00 PM on Mar 14 your time");   // Mar 15 in UTC
  assert.equal(yourTime("2027-03-15T13:00:00Z", "UTC"), "9:00 AM your time");             // the same day: no date
  setViewerZone(null);
});

test("AA23: screens hear when the viewer's or the screen zone changes, and only then", () => {
  let heard = 0;
  const stop = subscribeZones(() => { heard++; });
  const v = zoneVersion();
  setViewerZone("America/Chicago"); setViewerZone("America/Chicago"); setScreenZone("America/Denver"); setScreenZone(null); setViewerZone(null);
  stop();
  setViewerZone("America/Chicago"); setViewerZone(null);
  assert.equal(heard, 4);
  assert.equal(zoneVersion(), v + 6);
});

test("a midnight the clocks skip: the day starts at its first instant, never in the day before", () => {
  assert.equal(zoneMidnight("2025-09-07", "America/Santiago").toISOString(), "2025-09-07T04:00:00.000Z");
  assert.equal(zoneMidnight("2025-09-06", "America/Santiago").toISOString(), "2025-09-06T04:00:00.000Z");
  assert.equal(zoneMidnight("2027-11-07", "America/New_York").toISOString(), "2027-11-07T04:00:00.000Z");
});

test("F18 and F9: a business's days are 23 and 25 hours long across daylight saving", () => {
  const len = (day, zone) => (zoneMidnight(addDays(day, 1), zone) - zoneMidnight(day, zone)) / 3600000;
  assert.deepEqual(["2027-03-14", "2027-03-15", "2027-11-07"].map((d) => len(d, "America/New_York")), [23, 24, 25]);
  assert.deepEqual(["2027-03-14", "2027-11-07"].map((d) => len(d, "America/Phoenix")), [24, 24]);
  assert.equal(zoneMidnight("2027-03-15", "Pacific/Honolulu").toISOString(), "2027-03-15T10:00:00.000Z");
});

test("F9: the usage range is the business's own days, from its midnight to the midnight after the last day", () => {
  assert.deepEqual(dayRangeOf("2027-03-01", "2027-03-31", "America/Los_Angeles"), { p_from: "2027-03-01T08:00:00.000Z", p_to: "2027-04-01T07:00:00.000Z" });
  // the default "to" is the business's today: at 17:00 PST on 31 Dec it is still the 31st in Los Angeles
  assert.equal(zoneDay(new Date("2027-01-01T01:00:00Z"), "America/Los_Angeles"), "2026-12-31");
});

test("F15: 'today' and 'last 7 days' start at the business's midnight, not the device's", () => {
  const now = new Date("2027-03-15T05:30:00Z");   // 01:30 EDT Monday in New York; Sunday 22:30 in Los Angeles
  assert.equal(daysBackStart(1, "America/New_York", now).toISOString(), "2027-03-15T04:00:00.000Z");
  assert.equal(daysBackStart(7, "America/New_York", now).toISOString(), "2027-03-09T05:00:00.000Z");
  assert.equal(daysBackStart(1, "America/Los_Angeles", now).toISOString(), "2027-03-14T08:00:00.000Z");
});

test("F12: the CSV keeps each UTC time and adds the business's local time, the zone named in the header", () => {
  const csv = exportCsv([{ id: "a1", title: "Cleaning", start_time: "2027-03-15T13:00:00+00:00", created_at: "2027-03-10T02:00:00+00:00" }], ["id", "title", "start_time", "created_at"], "America/New_York");
  assert.equal(csv.split("\n")[0], "id,title,start_time (UTC),start_time (Eastern Time New York),created_at (UTC),created_at (Eastern Time New York)");
  assert.equal(csv.split("\n")[1], "a1,Cleaning,2027-03-15T13:00:00+00:00,2027-03-15 09:00,2027-03-10T02:00:00+00:00,2027-03-09 21:00");
  // a bare carriage return stays inside its quoted cell, so no reader starts a row (and a formula) after it
  assert.equal(exportCsv([{ title: "Cleaning\r=1+1" }], ["title"], "America/New_York").split("\n")[1], '"Cleaning\r=1+1"');
});

test("F11: the CRM's formatDay reads a date-only value as that calendar day in every business zone", async () => {
  const { formatDay } = await import("./businessTime.js");
  for (const zone of ["America/New_York", "America/Chicago", "America/Los_Angeles", "America/Phoenix", "Pacific/Honolulu"]) assert.equal(formatDay("2027-03-15", zone), "Mon, Mar 15", zone);
  assert.equal(formatDay("2027-03-15T03:00:00Z", "America/New_York"), "Sun, Mar 14");
});

test("AA27: words with the place named, as the database writes them", async () => {
  const { formatWords } = await import("./lib/time.js");
  assert.equal(formatWords("2027-02-01T15:00:00Z", "America/Chicago"), "Feb 1, 2027 at 9:00 AM, Chicago time");
  assert.equal(formatWords("2027-02-01T15:00:00Z", "America/Chicago", { dateOnly: true }), "Feb 1, 2027");
});

test("F20: at 20:00 EDT a picker's 'today' is New York's date, whatever the device says", async () => {
  const { todayInput } = await import("./businessTime.js");
  const at = new Date("2027-03-16T00:00:00Z");   // 20:00 EDT on the 15th; already the 16th in UTC
  assert.equal(todayInput("America/New_York", at), "2027-03-15");
  assert.equal(todayInput("Pacific/Honolulu", at), "2027-03-15");
});

test("F14: the lint guard refuses a date shown without a zone, and the device's clock", async () => {
  const { check } = await import("../scripts/check-dates.mjs");
  assert.equal(check('const a = new Date(v).toLocaleDateString("en-US", { month: "short" });').length, 1);
  assert.equal(check('const a = new Date(v).toLocaleDateString("en-US", { month: "short", timeZone: tz });').length, 0);
  assert.equal(check('const n = Number(x).toLocaleString("en-US", { style: "currency", currency: "USD" });').length, 0);
  assert.equal(check("const t = new Intl.DateTimeFormat(\"en-US\", { hour: \"numeric\" });").length, 1);
  assert.equal(check("const d = new Date(); d.setHours(0, 0, 0, 0);").length, 1);
  assert.equal(check("const today = new Date().toISOString().slice(0, 10);").length, 1);
  assert.equal(check("const day = d.getDate(); // device zone, labelled").length, 0);
  // a space before the parenthesis is the same call
  assert.equal(check('const a = new Date(v).toLocaleDateString ("en-US");').length, 1);
  assert.equal(check("const d = new Date(); d.setHours (0);").length, 1);
  assert.equal(check("const t = new Intl.DateTimeFormat (\"en-US\", { hour: \"numeric\" });").length, 1);
  assert.equal(check('const a = new Date(v).toLocaleDateString ("en-US", { month: "short", timeZone: tz });').length, 0);
});

test("a midnight that happens twice (Asia/Amman, 29 Oct 2021): the day starts at the first one, and ends there for the day before", async () => {
  const { zoneMidnight: zm, dayRangeOf: dr } = await import("./lib/time.js");
  assert.equal(zm("2021-10-29", "Asia/Amman").toISOString(), "2021-10-28T21:00:00.000Z");
  assert.deepEqual(dr("2021-10-29", "2021-10-29", "Asia/Amman"), { p_from: "2021-10-28T21:00:00.000Z", p_to: "2021-10-29T22:00:00.000Z" });
  assert.equal(dr("2021-10-28", "2021-10-28", "Asia/Amman").p_to, "2021-10-28T21:00:00.000Z");
  assert.equal(zm("2027-03-15", "America/New_York").toISOString(), "2027-03-15T04:00:00.000Z");
});

test("a time field nobody changed saves the instant it was loaded with, even in the repeated hour", async () => {
  const { fromZoneInputKeeping, toZoneInput } = await import("./lib/time.js");
  const first = "2026-11-01T05:30:00.000Z";   // the first 01:30 in New York (EDT)
  const shown = toZoneInput(first, "America/New_York");
  assert.equal(shown, "2026-11-01T01:30");
  assert.equal(fromZoneInputKeeping(shown, "America/New_York", first), first, "unchanged: the stored instant, not the second 01:30");
  assert.equal(fromZoneInputKeeping("2026-11-01T02:30", "America/New_York", first), "2026-11-01T07:30:00.000Z", "edited: read from the field");
  assert.equal(fromZoneInputKeeping("", "America/New_York", first), null, "cleared");
  assert.equal(fromZoneInputKeeping("2027-03-15T10:00", "America/New_York", null), "2027-03-15T14:00:00.000Z", "nothing stored yet");
});

test("a date range's untouched ends follow the zone's today; a picked day stays", async () => {
  const { pickedRange } = await import("./lib/time.js");
  assert.deepEqual(pickedRange("2027-03-15", 29), { from: "2027-02-14", to: "2027-03-15" });
  assert.deepEqual(pickedRange("2027-03-14", 29, { to: "2027-03-01" }), { from: "2027-02-13", to: "2027-03-01" });
  assert.deepEqual(pickedRange("2027-03-14", 29, { from: "2027-01-01" }), { from: "2027-01-01", to: "2027-03-14" });
});

test("AA23: a saved zone becomes 'your time' only while the account that saved it is still signed in", async () => {
  const { applyOwnZone, viewerZone: vz, viewerZoneIsChosen } = await import("./lib/time.js");
  setViewerZone(null);
  assert.equal(applyOwnZone("user-a", "user-b", "Asia/Tokyo"), false, "another account signed in meanwhile");
  assert.equal(viewerZoneIsChosen(), false);
  assert.equal(applyOwnZone("user-a", null, "Asia/Tokyo"), false, "signed out meanwhile");
  assert.equal(applyOwnZone("user-a", "user-a", "Asia/Tokyo"), true);
  assert.equal(vz(), "Asia/Tokyo");
  assert.equal(applyOwnZone("user-a", "user-a", ""), true, "follow the device again");
  assert.equal(viewerZoneIsChosen(), false);
});

test("a zone's today follows a zone change at once, never the old zone's day with the new zone", async () => {
  const { dayOfZone } = await import("./lib/time.js");
  const now = new Date("2027-03-16T00:30:00Z");
  const stored = { zone: "UTC", day: "2027-03-16" };
  assert.equal(dayOfZone(stored, "UTC", now), "2027-03-16");
  assert.equal(dayOfZone(stored, "America/Los_Angeles", now), "2027-03-15");
});

test("an export offer typed in the repeated hour is the occurrence that isn't in the future; the default 'now' passes as is", async () => {
  const { fromZoneInputPast, toZoneInput } = await import("./lib/time.js");
  const opened = "2026-11-01T05:30:30.000Z";   // the first 01:30 in New York (EDT)
  const shown = toZoneInput(opened, "America/New_York");
  assert.equal(fromZoneInputPast(shown, "America/New_York", opened, new Date("2026-11-01T05:31:00Z")), opened, "the default, untouched: the instant it showed");
  assert.equal(fromZoneInputPast("2026-11-01T01:30", "America/New_York", null, new Date("2026-11-01T05:40:00Z")), "2026-11-01T05:30:00.000Z", "typed during the first 01:30s: the first, not the future second");
  assert.equal(fromZoneInputPast("2026-11-01T01:30", "America/New_York", null, new Date("2026-11-01T07:00:00Z")), "2026-11-01T06:30:00.000Z", "both past: the database's reading, the second");
  assert.equal(fromZoneInputPast("2027-03-15T10:00", "America/New_York", null, new Date("2027-03-16T00:00:00Z")), "2027-03-15T14:00:00.000Z");
});
