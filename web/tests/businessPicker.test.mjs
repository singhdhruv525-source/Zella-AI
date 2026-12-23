// The business picker's options (CodeAnt round 4 on #607): where only a business that can take the action may be
// chosen (assigning a number), a paused or canceled business is listed with its status and can't be chosen, so the
// admin never picks one only to be refused with BUSINESS_NOT_AVAILABLE or BUSINESS_CLOSED. Elsewhere every business
// is listed as before.
import { test } from "node:test";
import assert from "node:assert/strict";
import { pickerOption } from "../src/settings/panels/businessPickerRows.js";

const live = { id: "b1", name: "Shop A", suspended_at: null, cancelled_at: null };
const paused = { id: "b2", name: "Shop B", suspended_at: "2026-12-01T00:00:00Z", cancelled_at: null };
const canceled = { id: "b3", name: "Shop C", suspended_at: null, cancelled_at: "2026-12-02T00:00:00Z" };
const both = { id: "b4", name: "Shop D", suspended_at: "2026-12-01T00:00:00Z", cancelled_at: "2026-12-02T00:00:00Z" };

test("only available: a live business is listed by name and can be chosen", () => {
  assert.deepEqual(pickerOption(live, true), { label: "Shop A", disabled: false });
});
test("only available: a paused business says Paused and can't be chosen", () => {
  assert.deepEqual(pickerOption(paused, true), { label: "Shop B (Paused)", disabled: true });
});
test("only available: a canceled business says Canceled and can't be chosen, even if it was paused too", () => {
  assert.deepEqual(pickerOption(canceled, true), { label: "Shop C (Canceled)", disabled: true });
  assert.deepEqual(pickerOption(both, true), { label: "Shop D (Canceled)", disabled: true });
});
test("elsewhere every business is listed and can be chosen, as before", () => {
  for (const b of [live, paused, canceled, both]) assert.deepEqual(pickerOption(b, false), { label: b.name, disabled: false });
});
