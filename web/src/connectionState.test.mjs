import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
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
  // words name both; the allowance can also be unknown, so "minutes unavailable" (CodeAnt round 5 on #679, the
  // coordinator's wording of 8 Dec 2026)
  assert.equal(OUTCOME.closed_usage[1], "Ended, plan inactive or minutes unavailable");
  assert.equal(OUTCOME.forwarded_usage[1], "Forwarded, plan inactive or minutes unavailable");
  assert.equal(OUTCOME.over_call_limit[1], "Ended, too many calls at once");
});

test("an outcome the app doesn't know still says Unknown, with a neutral tone", () => {
  assert.deepEqual(outcomePill("something_new"), ["neutral", "Unknown"]);
});

// CodeAnt round 3 on #679: the 7 day summary on the AI agents page names what each count is, in the outcome's own words
// (owner, 8 Dec 2026: professional tone), instead of "over its limit" for every forwarded_usage call; the counts
// sql/zella_delivery_summary_outcomes.sql adds come after, in the same style. A count the server didn't send (that file
// not applied yet) is left out, never shown as 0 (UX-1); a zero it sent is shown, as the other counts are.
test("the 7 day delivery summary names each count in the outcome's words", async () => {
  const { deliverySummaryText } = await import("./connectionState.js");
  const base = { served7d: 12, notReady7d: 1, unknownNumber7d: 0, forwardedUsage7d: 3 };
  assert.equal(deliverySummaryText(base), "12 served, 1 not ready, 0 unknown number, 3 forwarded (plan inactive or minutes unavailable)");
  assert.equal(deliverySummaryText({ ...base, closedUsage7d: 2, overCallLimit7d: 1, forwardedPayment7d: 4, closedPayment7d: 0 }),
    "12 served, 1 not ready, 0 unknown number, 3 forwarded (plan inactive or minutes unavailable), 2 ended (plan inactive or minutes unavailable), 1 ended (too many calls at once), 4 forwarded (paused for payment), 0 ended (paused for payment)");
  assert.equal(deliverySummaryText(null), "Not available");
  // counts are formatted with the app's count formatter (CodeAnt round 5 on #679): 1203 reads "1,203"
  assert.equal(deliverySummaryText({ served7d: 1203, notReady7d: 0, unknownNumber7d: 0, forwardedUsage7d: 10500, closedPayment7d: 2000 }),
    "1,203 served, 0 not ready, 0 unknown number, 10,500 forwarded (plan inactive or minutes unavailable), 2,000 ended (paused for payment)");
  const page = readFileSync(new URL("./AgentDeliveries.jsx", import.meta.url), "utf8");
  assert.match(page, /\["Last 7 days", deliverySummaryText\(d\)\]/);
  assert.doesNotMatch(page, /over its limit/);
  const edge = readFileSync(new URL("../supabase/functions/owner-provision-business/index.ts", import.meta.url), "utf8");
  for (const [js, col] of [["closedUsage7d", "closed_usage_7d"], ["overCallLimit7d", "over_call_limit_7d"], ["forwardedPayment7d", "forwarded_payment_7d"], ["closedPayment7d", "closed_payment_7d"]]) {
    assert.match(edge, new RegExp(`${js}: served\\.${col}\\b`), js);
  }
});
