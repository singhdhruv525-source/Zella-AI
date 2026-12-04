import { test } from "node:test";
import assert from "node:assert/strict";
import { AUTOMATION_OPTIONS, MAX_REMINDER_TIMES, reminderChip, toggleReminderTime } from "./automationOptions.js";

// Owner decision T1 (1 Dec 2026): at most 3 reminder times. The database refuses more (sql/zella_reminder_times.sql),
// so the screens never offer a 4th.
const chips = AUTOMATION_OPTIONS.appointment_reminder.find((f) => f.key === "hours_before");

test("at most 3 reminder times", () => {
  assert.equal(MAX_REMINDER_TIMES, 3);
  assert.equal(chips.max, 3);
});
test("with 3 chosen, the others are disabled and say why; the chosen ones can still be cleared", () => {
  const picked = [24, 2, 1];
  assert.deepEqual(reminderChip(picked, 4), { picked: false, disabled: true, hint: "Up to 3 reminder times" });
  assert.deepEqual(reminderChip(picked, 24), { picked: true, disabled: false, hint: "" });
  assert.deepEqual(reminderChip([24, 2], 4), { picked: false, disabled: false, hint: "" });
});
test("toggling never makes a 4th time", () => {
  assert.deepEqual(toggleReminderTime([24, 2], 1, true), [24, 2, 1]);
  assert.deepEqual(toggleReminderTime([24, 2, 1], 4, true), [24, 2, 1]);
  assert.deepEqual(toggleReminderTime([24, 2, 1], 2, false), [24, 1]);
  assert.deepEqual(toggleReminderTime([24, 2], 2, true), [24, 2]);
});
test("15 and 30 minutes stay offered (owner decision T2)", () => {
  const values = chips.options.map(([v]) => v);
  assert.ok(values.includes(0.25) && values.includes(0.5));
});
