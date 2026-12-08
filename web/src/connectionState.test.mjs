import { test } from "node:test";
import assert from "node:assert/strict";
import { OUTCOME, outcomePill } from "./connectionState.js";

// Every outcome assistant_deliveries can hold has its own words, never "Unknown" (UX-1, BRD-4; CodeAnt on #679).
// The list is the outcome check in sql/zella_payment_stop_calls.sql (R12c).
const STORED = ["served", "not_ready", "unknown_number", "forwarded_usage", "closed_usage", "over_call_limit", "forwarded_payment", "closed_payment"];

test("every stored call outcome has a label", () => {
  for (const o of STORED) assert.notEqual(outcomePill(o)[1], "Unknown", o);
});

test("the payment stop and limit outcomes say what happened (words confirmed by the UX writer, 6 Dec 2026)", () => {
  assert.equal(OUTCOME.forwarded_payment[1], "Forwarded, paused for payment");
  assert.equal(OUTCOME.closed_payment[1], "Ended, paused for payment");
  // the usage gate also sends a call here for an inactive subscription, and the record keeps only the outcome, so the
  // words name both (CodeAnt nitpick on #679; the owner's wording, 8 Dec 2026)
  assert.equal(OUTCOME.closed_usage[1], "Ended, plan inactive or no minutes left");
  assert.equal(OUTCOME.forwarded_usage[1], "Forwarded, plan inactive or no minutes left");
  assert.equal(OUTCOME.over_call_limit[1], "Ended, too many calls at once");
});

test("an outcome the app doesn't know still says Unknown, with a neutral tone", () => {
  assert.deepEqual(outcomePill("something_new"), ["neutral", "Unknown"]);
});
