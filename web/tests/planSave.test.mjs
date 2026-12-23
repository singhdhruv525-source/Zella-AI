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
  // the step reads the answer through one function (saveResultView, web/tests/planStep.test.mjs), never data.version alone
  const s = src("PlanStep.jsx");
  assert.match(s, /saveResultView\(data\)/);
  assert.doesNotMatch(s, /Saved as version \$\{data\.version\}/);
});

import { pendingRequestText, planAcknowledgements, replaceNeeded } from "../src/admin/planDiscount.js";

// the dates below are days in one zone: the check must not depend on the machine's time zone (UTC+14 or UTC-11)
import { setViewerZone } from "../src/lib/time.js";
const inNewYork = (fn) => () => { setViewerZone("America/New_York"); try { fn(); } finally { setViewerZone(null); } };

test("a Custom price waiting for approval is shown, and a new Custom price asks before it replaces it (no silent withdraw)", inNewYork(() => {
  const info = { pending_request: { id: "r9", requested_at: "2026-12-03T15:00:00Z", requested_by: { email: "dana@example.com" },
    values: { tier: "custom", price_cents: 260000, billing_interval: "monthly" } } };
  assert.equal(pendingRequestText(info), "A Custom price of $2,600.00 a month, asked for by dana@example.com on Dec 3, 2026, is waiting for approval.");
  assert.equal(pendingRequestText({}), "");
  assert.equal(replaceNeeded(info, { tier: "custom" }), true);
  assert.equal(replaceNeeded(info, { tier: "core" }), false);
  assert.equal(replaceNeeded({}, { tier: "custom" }), false);
  // confirming names that very request; without the confirmation nothing extra is sent
  assert.deepEqual(planAcknowledgements({ loss: "Fake reason" }, info, true), { loss: "Fake reason", replace_pending_request: "r9" });
  assert.deepEqual(planAcknowledgements({ loss: "Fake reason" }, info, false), { loss: "Fake reason" });
  // what the save says about the request it withdrew
  assert.match(planSaveResult({ result: "pending_approval", request_id: "r10", status: "pending", withdrawn_request_id: "r9" }).text, /replaces the Custom price that was waiting/);
  assert.match(planSaveResult({ result: "saved", version: 4, withdrawn_request_id: "r9" }).text, /The Custom price that was waiting was withdrawn/);
  // the step asks first in an alert dialog, and only then sends with that very request's id; a refusal the page
  // didn't expect (another request it hadn't shown) opens the same question
  const s = src("PlanStep.jsx");
  assert.match(src("plan/PlanDialogs.jsx"), /role="alertdialog" title="Replace the waiting request\?"/);
  assert.match(s, /if \(info\.pending\?\.id\) \{ last\.current = \{ payload: body, acks \}; setDialog\(\{ type: "replace", id: info\.pending\.id, sent: info\.pending\.requested_at, lookup: \+\+lookup\.current \}\); return; \}/);
  // the server naming another request: read first, and Replace and send waits until the dialog shows it (PR #227 review)
  assert.match(s, /if \(v\.kind === "replace"\) \{ askReplace\(v\.requestId \|\| null\); return; \}/);
  assert.match(src("plan/PlanDialogs.jsx"), /disabled=\{busy \|\| checking\}/);
  assert.match(s, /replaceId: dialog\.id/);
  assert.match(src("plan/planModel.js"), /case "PENDING_REQUEST_EXISTS": return r\([^)]*"replace"/);
}));
