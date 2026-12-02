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
