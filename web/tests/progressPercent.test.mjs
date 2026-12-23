// The progress bar's fill against its own maximum (CodeAnt on PR #800: value 50 of 200 is 25%, not 50%).
import test from "node:test";
import assert from "node:assert/strict";
import { progressPercent } from "../src/lib/progress.js";

test("value against max, kept inside 0 to 100", () => {
  assert.equal(progressPercent(50, 200), 25);
  assert.equal(progressPercent(5, 10), 50);
  assert.equal(progressPercent(48), 48);
  assert.equal(progressPercent(300, 200), 100);
  assert.equal(progressPercent(-5, 10), 0);
  assert.equal(progressPercent(null, 100), 0);
  assert.equal(progressPercent(5, 0), 0, "no division by zero");
});
