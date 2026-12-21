// Create a business, Hours and services, layout B (owner, 16 Dec 2026: "build it"): the words each summary row shows,
// which rows need attention, and the US time list.
import { test } from "node:test";
import assert from "node:assert/strict";
import { aboutSummary, bookingSummary, closedSummary, problemRows, servicesSummary, timeOptions, TIME_OPTIONS } from "../src/wizard/hoursSummary.js";

test("times every 15 minutes, the US way; a saved time off the list is offered as it is", () => {
  assert.equal(TIME_OPTIONS.length, 96);
  assert.deepEqual(TIME_OPTIONS[0], ["00:00", "12:00 AM"]);
  assert.deepEqual(TIME_OPTIONS[36], ["09:00", "9:00 AM"]);
  assert.deepEqual(TIME_OPTIONS[73], ["18:15", "6:15 PM"]);
  const withOdd = timeOptions("08:05");
  assert.deepEqual(withOdd.find(([v]) => v === "08:05"), ["08:05", "8:05 AM"]);
  assert.ok(withOdd.findIndex(([v]) => v === "08:05") < withOdd.findIndex(([v]) => v === "08:15"), "in order");
  assert.equal(timeOptions("09:00"), TIME_OPTIONS);
  assert.equal(timeOptions(""), TIME_OPTIONS);
});

test("closed days: checking, couldn't check, none yet, or their names", () => {
  assert.equal(closedSummary({ loading: true }, "b"), "Checking this business's closed days…");
  assert.equal(closedSummary({ error: "x" }, "b"), "The closed days couldn't be checked.");
  assert.equal(closedSummary({ rows: [] }, "b"), "None yet. The AI receptionist uses the opening hours every day.");
  assert.equal(closedSummary({ rows: [{ label: "Christmas Day" }, { label: "New Year's Day" }, { label: "July 4" }, { label: "Labor Day" }] }, "b"), "Christmas Day, New Year's Day, July 4 and 1 more");
  assert.equal(closedSummary({ rows: [] }, null), "Added once the business is saved.");
});

test("about: the description, cut kindly, and how many industry questions are answered", () => {
  assert.equal(aboutSummary({ about: "", details: {} }, []), "No description yet.");
  assert.equal(aboutSummary({ about: "A family salon.", details: { walk: false, park: "" } }, [{ key: "walk" }, { key: "park" }]), "A family salon. 1 of 2 questions answered.");
  assert.ok(aboutSummary({ about: "a".repeat(300), details: {} }, []).endsWith("…"));
});

test("services in the business's own word: none yet, one, or the first three and how many more", () => {
  assert.equal(servicesSummary([], "Services"), "None yet. The AI receptionist only describes services that are listed.");
  assert.equal(servicesSummary([{ name: "Drain cleaning" }], "Jobs"), "1 job: Drain cleaning");
  assert.equal(servicesSummary([{ name: "A" }, { name: "B" }, { name: "C" }, { name: "D" }], "Services"), "4 services: A, B, C and 1 more");
});

test("booking in words, in the business's word for an appointment", () => {
  assert.equal(bookingSummary({ defaultMinutes: 60, bufferMinutes: 10, minNoticeHours: 2, maxDaysAhead: 60, arrivalWindowMinutes: 0 }, true, "Appointment"),
    "1 hour appointments, 10 min gap, 2 hours notice, up to 2 months ahead");
  assert.equal(bookingSummary({ defaultMinutes: 120, bufferMinutes: 0, minNoticeHours: 0, maxDaysAhead: 30, arrivalWindowMinutes: 120 }, true, "Job"),
    "2 hour jobs, no gap, no minimum notice, up to 1 month ahead, a 2 hour arrival window");
  assert.equal(bookingSummary({}, false), "This business doesn't take bookings.");
});

test("rows that need attention: a required question left empty once a save was tried, a refused service", () => {
  const details = [{ key: "license", required: true }, { key: "park" }];
  assert.deepEqual([...problemRows({ details: {} }, details)], []);
  assert.deepEqual([...problemRows({ details: {} }, details, { showErrors: true })], ["about"]);
  assert.deepEqual([...problemRows({ details: { license: "123" } }, details, { showErrors: true })], []);
  assert.deepEqual([...problemRows({ details: { license: "1" } }, details, { refused: { service: 2, message: "x" } })], ["services"]);
});

// CodeAnt on #852 (useClosures.js:11): while another business's closed days are being read, the step never shows the
// previous business's: an answer counts only for the business it was read for
import { closuresFor } from "../src/wizard/hoursSummary.js";
import { readFileSync } from "node:fs";
test("closed days read for one business are never shown for another", () => {
  const read = { rows: [{ date: "2026-12-25" }], for: "b1" };
  assert.deepEqual(closuresFor(read, "b1"), read);
  assert.deepEqual(closuresFor(read, "b2"), { loading: true });
  assert.deepEqual(closuresFor({ loading: true }, "b1"), { loading: true });
  const hook = readFileSync(new URL("../src/wizard/useClosures.js", import.meta.url), "utf8");
  assert.match(hook, /setLoad\(\{ rows: d\?\.closures \?\? \[\], for: businessId \}\)/);
  assert.match(hook, /setLoad\(\{ error: e\.message, for: businessId \}\)/);
  assert.match(hook, /return \{ load: closuresFor\(load, businessId\), reload \};/);
});

test("a required answer of only spaces needs attention, as the save's own check treats it (CodeAnt on #852)", () => {
  const details = [{ key: "license", required: true }];
  assert.deepEqual([...problemRows({ details: { license: "   " } }, details, { showErrors: true })], ["about"]);
  assert.deepEqual([...problemRows({ details: { license: " 12 " } }, details, { showErrors: true })], []);
});
