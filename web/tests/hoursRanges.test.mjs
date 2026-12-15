// Opening hours with breaks (owner, 14 Dec 2026: step 5 mock-up "Add a break"). business_hours already holds several
// ranges a day and the AI receptionist's instructions list each one (zella_brain_prompt_base, read on production through
// Supabase), so a day is its first range (open, close) plus any later ranges (extra). Reading a saved business back keeps
// every range instead of merging them into one, and a day's ranges must run in order without overlapping.
import { test } from "node:test";
import assert from "node:assert/strict";
import { dayFromRows, dayProblem, dayRanges, timeLabel } from "../src/wizard/hoursRanges.js";

test("a saved day with a break keeps both ranges", () => {
  assert.deepEqual(dayFromRows([{ opens: "13:00:00", closes: "17:00:00" }, { opens: "08:00:00", closes: "12:00:00" }]),
    { closed: false, open: "08:00", close: "12:00", extra: [{ open: "13:00", close: "17:00" }] });
  assert.deepEqual(dayFromRows([]), { closed: true, open: "", close: "", extra: [] });
});

test("a day's ranges, in order; a closed day has none", () => {
  assert.deepEqual(dayRanges({ closed: false, open: "08:00", close: "12:00", extra: [{ open: "13:00", close: "17:00" }] }),
    [{ open: "08:00", close: "12:00" }, { open: "13:00", close: "17:00" }]);
  assert.deepEqual(dayRanges({ closed: true, open: "08:00", close: "12:00", extra: [] }), []);
  assert.deepEqual(dayRanges({ closed: false, open: "08:00", close: "17:00" }), [{ open: "08:00", close: "17:00" }], "older drafts have no extra");
});

test("a day's problem, in words", () => {
  assert.equal(dayProblem({ closed: false, open: "08:00", close: "17:00", extra: [] }), "");
  assert.equal(dayProblem({ closed: false, open: "08:00", close: "", extra: [] }), "Enter both the opening and the closing time.");
  assert.equal(dayProblem({ closed: false, open: "17:00", close: "08:00", extra: [] }), "The closing time must be after the opening time.");
  assert.equal(dayProblem({ closed: false, open: "08:00", close: "13:00", extra: [{ open: "12:00", close: "17:00" }] }),
    "The hours overlap. Each range must start after the one before it ends.");
  assert.equal(dayProblem({ closed: true, open: "", close: "", extra: [] }), "");
});

test("times are shown the US way", () => {
  assert.equal(timeLabel("08:00"), "8:00 AM");
  assert.equal(timeLabel("13:30"), "1:30 PM");
  assert.equal(timeLabel("00:00"), "12:00 AM");
  assert.equal(timeLabel("12:00"), "12:00 PM");
  assert.equal(timeLabel(""), "");
});
