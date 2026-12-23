// The Calling usage screens say how calls are really charged (REQ-BIL-14, sql/zella_usage_as_charged.sql; audit R5-1).
//   cd web && node --test tests/callingUsage.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { notCountedWords, roundingWords, rowStatus } from "../src/settings/callingUsage.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");
const rule = { increment_seconds: 60, rounding: "up", minimum_billable_seconds: 0, ignore_under_seconds: 15 };

test("the charging rule in words, the seconds from the database", () => {
  assert.equal(roundingWords(rule), "Whole minutes, rounded up");
  assert.equal(notCountedWords(rule), "Calls shorter than 15 seconds, spam, and calls that failed on our side");
  assert.equal(notCountedWords({ ...rule, ignore_under_seconds: 20 }), "Calls shorter than 20 seconds, spam, and calls that failed on our side");
  assert.equal(notCountedWords({ ...rule, ignore_under_seconds: 0 }), "Spam, and calls that failed on our side");
  assert.equal(roundingWords({ increment_seconds: 1, rounding: "up" }), "To the second, up");
  assert.equal(roundingWords(undefined), "");
});

test("a call nothing was charged for never says Counted", () => {
  assert.equal(rowStatus({ minutes: 0, reconciliation: "ok" }).text, "Not counted");
  assert.equal(rowStatus({ minutes: "0", reconciliation: "ok" }).text, "Not counted");
  assert.equal(rowStatus({ minutes: 2, reconciliation: "ok" }).text, "Counted");
  assert.equal(rowStatus({ minutes: 0, reconciliation: "adjusted" }).text, "Corrected");
});

test("the owner's page and both admin cards use these words, and the summary's own counts", () => {
  const panels = src("settings/CallingUsagePanels.jsx");
  assert.match(panels, /roundingWords\(s\.counting\)/);
  assert.match(panels, /\["Calls not counted", s\.totals\?\.calls_not_counted \?\? 0\]/);
  assert.match(panels, /roundingWords\(d\.policy\)/);
  const rules = src("admin/plansKit/BillingRules.jsx");
  assert.match(rules, /roundingWords\(p\)/);
  assert.match(rules, /notCountedWords\(p\)/);
  assert.doesNotMatch(panels + rules, /Exact seconds|"To the second"/);
});
