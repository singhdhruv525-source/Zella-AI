// The plan step's save answer in words (PR 177 review): a Custom price is a request, not a saved plan, until an
// approver approves it (zella_admin_plan_save returns pending_approval and writes no plan version).
//   cd web && node --test tests/planSave.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { planSaveResult } from "../src/admin/planDiscount.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");

test("a saved plan says its version and locks; a Custom price waiting for approval says it isn't in force", () => {
  assert.deepEqual(planSaveResult({ result: "saved", version: 3 }), { saved: true, text: "Saved as version 3. The owner can now be invited." });
  assert.deepEqual(planSaveResult({ result: "duplicate", version: 3 }), { saved: true, text: "Version 3 was already saved." });
  const p = planSaveResult({ result: "pending_approval", request_id: "r1", status: "pending" });
  assert.equal(p.saved, false);
  assert.match(p.text, /isn't in force until an approver approves it/);
  assert.doesNotMatch(p.text, /version|Saved/);
  // a repeated Custom request answers with its status, never a version it hasn't got
  assert.equal(planSaveResult({ result: "duplicate", request_id: "r1", status: "pending" }).saved, false);
  assert.match(planSaveResult({ result: "duplicate", request_id: "r1", status: "pending" }).text, /isn't in force/);
  assert.equal(planSaveResult({ result: "duplicate", request_id: "r1", status: "approved" }).saved, true);
  // an answer the screen doesn't know is never shown as saved
  assert.equal(planSaveResult({}).saved, false);
  assert.equal(planSaveResult(null).saved, false);
  const s = src("PlanStep.jsx");
  assert.match(s, /planSaveResult\(data\)/);
  assert.doesNotMatch(s, /Saved as version \$\{data\.version\}/);
});
