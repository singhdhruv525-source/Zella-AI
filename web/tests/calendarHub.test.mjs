// The Calendar (D-376, REQ-CRM-08, ARCHITECTURE 18.4b): its days, words, board and what it asks before saving.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { aboutOf, aroundRequests, blockFor, blockWords, dropAt, found, guestsAt, hoursShown, hrefOf, isLive, lanes, loadWords, matches, minuteOf, monthOf, offHours, openTimes, personOf, placeIn, rangeOf, repeatPlan, sections, stateOf, step, sumWords, tableTimes, titleOf, weekOf, workWords } from "../src/calendar/calendarModel.js";

const TZ = "America/New_York", ID = "0a000000-0000-4000-8000-000000000001", ID2 = "0a000000-0000-4000-8000-000000000002", src = (p) => readFileSync(new URL(`../src/calendar/${p}`, import.meta.url), "utf8");
const b = (o = {}) => ({ id: ID, title: "Haircut", first_name: "Ana", last_name: "Example", status: "scheduled", booking_state: "confirmed", start_time: "2026-12-22T14:00:00Z", end_time: "2026-12-22T15:00:00Z", staff_id: ID2, ...o });

test("the address holds the view, the day and whose bookings; anything odd falls back", () => {
  assert.deepEqual(placeIn("", "2026-12-22"), { view: "day", day: "2026-12-22", who: null });
  for (const q of ["?day=2026-02-30", "?day=x", "?day=2026-13-01", "?who=1&view=year"]) assert.deepEqual(placeIn(q, "2026-12-22"), { view: "day", day: "2026-12-22", who: null }, q);
  const at = { view: "week", day: "2026-12-30", who: ID };
  assert.deepEqual(placeIn(hrefOf("/app", at, "2026-12-22").split("?")[1], "2026-12-22"), at);
  assert.equal(hrefOf("/app", { view: "day", day: "2026-12-22" }, "2026-12-22"), "/app/calendar");
});

test("weeks begin on Monday, a month is whole weeks, and a step never skips a month", () => {
  assert.deepEqual([weekOf("2026-12-27")[0], weekOf("2026-12-27")[6], weekOf("2026-12-21")[0]], ["2026-12-21", "2026-12-27", "2026-12-21"]);
  for (const [d, first, last, n] of [["2026-12-22", "2026-11-29", "2027-01-02", 35], ["2026-02-10", "2026-02-01", "2026-02-28", 28], ["2026-08-31", "2026-07-26", "2026-09-05", 42]]) { const m = monthOf(d); assert.deepEqual([m[0], m.at(-1), m.length], [first, last, n], d); }
  assert.deepEqual([step("month", "2026-01-31", 1), step("month", "2026-03-31", -1), step("week", "2026-12-28", 1), step("day", "2026-12-31", 1), step("list", "2026-12-22", -1)], ["2026-02-28", "2026-02-28", "2027-01-04", "2027-01-01", "2026-12-08"]);
  assert.deepEqual([titleOf("day", "2026-12-22"), titleOf("week", "2026-12-22"), titleOf("month", "2026-12-22"), titleOf("list", "2026-12-22")], ["Tuesday, December 22", "December 21 to 27", "December 2026", "December 22 to January 4"]);
  assert.deepEqual(rangeOf("list", "2026-12-22"), ["2026-12-22", "2027-01-04"]);
});

test("minutes are read off the business's clock, also on the days it changes", () => {
  assert.equal(minuteOf("2026-12-22T14:30:00Z", "2026-12-22", TZ), 570);
  assert.equal(minuteOf("2026-03-08T13:00:00Z", "2026-03-08", TZ), 540, "9 AM on the 23 hour day");
  assert.equal(minuteOf("2026-11-01T14:00:00Z", "2026-11-01", TZ), 540, "9 AM on the 25 hour day");
  assert.deepEqual([minuteOf("2026-12-21T20:00:00Z", "2026-12-22", TZ), minuteOf("2026-12-23T20:00:00Z", "2026-12-22", TZ)], [0, 1440]);
});

test("a booking's state in words; a request isn't counted as booked", () => {
  assert.deepEqual([b(), b({ status: "confirmed" }), b({ checked_in_at: "x" }), b({ status: "completed" }), b({ status: "no_show" }), b({ booking_state: "requested" }), b({ booking_state: "tentative", planned: true }), b({ booking_state: "tentative" }), b({ status: "cancelled", booking_state: "requested" })].map((x) => stateOf(x, "On site")[1]), ["Booked", "Confirmed", "On site", "Completed", "No show", "Requested", "Planned", "On hold", "Canceled"]);
  assert.deepEqual([b(), b({ booking_state: "requested" }), b({ status: "cancelled" })].map(isLive), [true, false, false]);
  assert.equal(personOf(b({ first_name: "+1 555 555 0100", last_name: null })), null, "a number is never a name");
  const all = [b(), b({ status: "confirmed" }), b({ status: "completed" }), b({ status: "cancelled" })];
  assert.deepEqual(["open", "unconfirmed", "confirmed", "completed", "cancelled", "all"].map((f) => all.filter((x) => matches(x, f)).length), [3, 1, 1, 1, 1, 4]);
  assert.equal(matches(b(), "open", ID), false, "someone else's");
  assert.ok(found(b(), "ana ex") && found(b(), " hair ") && !found(b(), "zoe"));
});

test("a card says what its industry looks for", () => {
  const guests = { one: "guest", many: "guests" };
  assert.equal(aboutOf(b({ title: "Dinner", party_size: 4 }), "restaurant", guests), "Dinner, 4 guests");
  assert.equal(aboutOf(b({ party_size: 4, resources: ["Chair 2"] }), "beauty-salon", guests), "Haircut, Chair 2", "a salon has no party");
});

test("bookings at the same time stand side by side, and only those", () => {
  assert.deepEqual(lanes([{ k: 1, from: 540, to: 600 }, { k: 2, from: 570, to: 630 }, { k: 3, from: 600, to: 660 }, { k: 4, from: 700, to: 720 }]).map((x) => [x.k, x.lane, x.of]), [[1, 0, 2], [2, 1, 2], [3, 0, 2], [4, 0, 1]]);
});

test("who works when: their own hours, then the business's, and a closed day closes everyone", () => {
  const open = { day: "2026-12-22", closed: false, opens: "09:00", closes: "18:00" }, ivy = { working_hours: { tue: { on: true, start: "11:00", end: "17:00", break_start: "13:00", break_end: "13:30" } } };
  assert.deepEqual(offHours(ivy, open, 540, 1080), [[540, 660, "Starts at 11 AM"], [780, 810, "Break"], [1020, 1080, "Ends at 5 PM"]]);
  assert.deepEqual(offHours({ working_hours: {} }, open, 540, 1080), []);
  assert.deepEqual(offHours({ working_hours: { tue: { on: false } } }, open, 540, 1080), [[540, 1080, "Day off"]]);
  assert.deepEqual(offHours(ivy, { ...open, closed: true, label: "Christmas Day" }, 540, 1080), [[540, 1080, "Christmas Day"]]);
  assert.deepEqual(offHours(null, { ...open, opens: null, closes: null }, 540, 1080), [], "hours not known: nothing is made up");
  assert.equal(workWords(ivy, open), "11 AM to 5 PM");
  assert.deepEqual(hoursShown([open], [ivy], [b({ start_time: "2026-12-22T12:30:00Z" })], TZ), [420, 1020], "stretched to a booking at 7:30 AM");
  assert.deepEqual(hoursShown([{ ...open, closes: "00:00" }], [], [], TZ), [540, 1440], "open until midnight");
});

test("a block closes its own person or everyone, and a calendar's busy time says which calendar", () => {
  assert.deepEqual([blockFor({}, ID), blockFor({ staff_id: ID }, ID), blockFor({ staff_id: ID }, ID2), blockFor({ resource_id: ID }, ID)], [true, true, false, false]);
  assert.deepEqual([blockWords({ from_calendar: "google", title: "Dentist" }), blockWords({ title: "Lunch break" })], ["Busy in Google", "Lunch break"], "never the private event's own words");
});

test("a drop lands on a quarter hour, inside the board", () => {
  assert.equal(dropAt(88 + 3, 0, 60, [540, 1080]), 600);
  assert.equal(dropAt(-50, 0, 60, [540, 1080]), 540);
  assert.equal(dropAt(5000, 10, 60, [540, 1080]), 1020);
});

test("an open time leaves room for a request that asks for part of it", () => {
  const o = [{ staff_id: ID, start: "2026-12-22T19:00:00Z", end: "2026-12-22T22:00:00Z" }], ask = b({ booking_state: "requested", start_time: "2026-12-22T19:15:00Z", end_time: "2026-12-22T21:00:00Z" });
  assert.deepEqual(aroundRequests(o, [ask]).map((x) => [x.start, x.end]), [["2026-12-22T21:00:00.000Z", "2026-12-22T22:00:00.000Z"]], "15 minutes before it is no opening");
  assert.equal(aroundRequests(o, [b()]).length, 1);
});

test("a restaurant's evening: guests by the hour, tables by area, times that seat the party", () => {
  const list = [b({ party_size: 2, start_time: "2026-12-22T23:00:00Z", end_time: "2026-12-23T00:30:00Z" }), b({ party_size: 6, booking_state: "requested", start_time: "2026-12-22T23:00:00Z", end_time: "2026-12-23T00:30:00Z" })];
  assert.deepEqual([17, 18, 19, 20].map((h) => guestsAt(list, "2026-12-22", h * 60, TZ)), [0, 2, 2, 0]);
  const tables = [{ id: "a", name: "1", section: "Window", max_party: 2, active: true }, { id: "b", name: "2", section: null, max_party: 6, active: true }, { id: "c", name: "3", active: false, max_party: 8 }];
  assert.deepEqual(sections(tables).map(([n, l]) => [n, l.length]), [["Window", 1], ["Tables", 1]]);
  const free = [{ table_id: "a", start: "2026-12-22T23:10:00Z", end: "2026-12-23T01:00:00Z" }, { table_id: "b", start: "2026-12-23T00:00:00Z", end: "2026-12-23T01:30:00Z" }];
  assert.deepEqual(tableTimes(free, tables, 2, 90).map((t) => t.at), ["2026-12-22T23:30:00.000Z", "2026-12-23T00:00:00.000Z"]);
  assert.deepEqual(tableTimes(free, tables, 5, 90).map((t) => t.at), ["2026-12-23T00:00:00.000Z"]);
});

test("the sentence under the day counts what is booked and says nothing it doesn't know", () => {
  const w = { words: { one: "service call", many: "service calls" } };
  assert.equal(sumWords([b(), b({ booking_state: "requested" })], [], w), "1 service call, no availability");
  assert.equal(sumWords([b(), b()], [1], w), "2 service calls, 1 available time");
  assert.equal(sumWords([b()], null, w), "1 service call", "the open times didn't load");
  assert.equal(sumWords([b({ party_size: 4 })], [1], { words: { one: "reservation", many: "reservations" }, guests: { one: "guest", many: "guests" } }), "1 reservation, 4 guests");
  assert.deepEqual([loadWords({ closed: true, booked: 0, label: "Christmas Day" }), loadWords({ closed: true, booked: 2 }), loadWords({ booked: 0 })], ["Christmas Day", "2 booked", "0 booked"]);
});

test("open times: one for each time, with who is free then", () => {
  assert.deepEqual(openTimes([{ slot_start: "2026-12-22T15:00:00+00:00", staff_id: "x", staff_name: "Maya" }, { slot_start: "2026-12-22T15:00:00Z", staff_id: "y", staff_name: "Theo" }]), [{ at: "2026-12-22T15:00:00.000Z", staff: [["x", "Maya"], ["y", "Theo"]] }]);
});

test("a repeat is planned from the next date, so the first is never booked twice", () => {
  const o = { day: "2026-12-22", time: "10:00", minutes: 60, title: "Haircut" };
  const every2 = repeatPlan("weekly:2", o), monthly = repeatPlan("monthly:1", { ...o, day: "2027-01-31" });
  assert.deepEqual([every2.starts_on, every2.weekday, every2.interval_count, every2.month_day], ["2027-01-05", 2, 2, null]);
  assert.deepEqual([monthly.starts_on, monthly.month_day, monthly.weekday], ["2027-02-28", 31, null]);
});

test("honest states: a failed read is never an empty calendar, and old data says so", () => {
  const hub = src("CalendarHub.jsx");
  assert.match(hub, /!d \|\| \(!lists\.data && !lists\.error\) \? \(range\.error && !range\.loading \? <StateView state="error"/);
  assert.match(hub, /d && range\.error && <Notice[^\n]*Showing the last loaded data/);
  assert.match(hub, /range\.data\?\.key === `\$\{from\}\$\{to\}\$\{who\}` \? range\.data : null/, "another week's bookings never show under this week's title");
  assert.match(hub, /d\.more && <Notice/);
  for (const what of ["days", "waiting", "openings", "lists"]) assert.match(hub, new RegExp(`${what}\\.error`), what);
});

test("booking over another booking is offered only where the owner allows it (AA17), and the database is asked every time", () => {
  const saves = src("saves.js");
  assert.match(saves, /return overlap \? \{ ask: [^\n]*taken: true \} : \{ refused: TAKEN \}/);
  assert.match(saves, /if \(error \|\| !data\) return \{ refused: NOT_CHECKED \}/, "a failed check is never no conflicts");
  assert.match(src("CalendarHub.jsx"), /overlap=\{Boolean\(d\?\.book_anyway\)\}/);
  for (const f of ["CalendarHub.jsx", "BookingSheet.jsx", "NewBooking.jsx"]) assert.doesNotMatch(src(f), /allow_overlap/, `${f} saves through saves.js`);
});

test("no phone number on the board or in a list, only in an open booking", () => {
  for (const f of ["Board.jsx", "Days.jsx", "Waiting.jsx", "CalendarHub.jsx"]) assert.doesNotMatch(src(f), /\.phone\b|formatPhone/, f);
});

test("professional words only (D-372)", () => {
  for (const f of ["Board.jsx", "Days.jsx", "Waiting.jsx", "CalendarHub.jsx", "NewBooking.jsx", "BookingSheet.jsx"]) assert.doesNotMatch(src(f).replace(/\/\/.*$/gm, ""), /["`>](Nobody|Oops|Uh oh|Great!|Hooray|Pick a |Length|Day"|Open |open time|Fits |Whole days|First day|Last day|Keep it|Use this time|Move it|Team note|Another time|Everyone|Anyone |Held)/, f);
});
