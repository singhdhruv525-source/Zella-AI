// node web/src/aiModel.test.mjs: the AI model card's helpers (web/src/business/aiModel.js)
import assert from "node:assert/strict";
import { modelError, modelRows, modelStatus, providerName } from "./business/aiModel.js";

const data = {
  default: "model-default", chosen: "model-a", chosen_in_use: true, can_edit: true,
  choices: [
    { value: "model-default", is_default: true, eval_state: "passed", eval_at: "2026-12-12T10:00:00Z" },
    { value: "model-a", is_default: false, eval_state: "passed", eval_at: "2026-12-12T10:00:00Z" },
    { value: "model-b", is_default: false, eval_state: "failed", eval_at: "2026-12-10T10:00:00Z" },
    { value: "model-c", is_default: false, eval_state: "none", eval_at: null },
  ],
};

const rows = modelRows(data);
assert.equal(rows[0].value, "", "the platform default comes first");
assert.equal(rows[0].label, "Platform default (model-default)");
assert.equal(rows[0].selectable, true);
assert.deepEqual(rows.slice(1).map((r) => [r.value, r.selectable, r.badge]), [
  ["model-default", true, "Passed Dec 12, 2026"],
  ["model-a", true, "Passed Dec 12, 2026"],
  ["model-b", false, "Failed Dec 10, 2026"],
  ["model-c", false, "Test calls not run yet"],
], "only models whose latest test calls passed can be chosen; today's default model can be kept on purpose");
assert.equal(modelRows({ ...data, chosen: "model-default" }).filter((r) => r.value === "model-default").length, 1, "a business that chose what is now the default still sees its choice");
assert.equal(modelRows({}).length, 1);

assert.equal(modelStatus(data), "Calls use model-a, chosen for this business.");
assert.equal(modelStatus({ ...data, chosen: null }), "Calls use the platform default (model-default).");
assert.match(modelStatus({ ...data, chosen_in_use: false }), /^model-a was chosen for this business but is not in use: .* Calls use the platform default \(model-default\)\.$/);
assert.match(modelStatus({ default: null, chosen: null }), /No platform model is set yet/);
// CodeAnt on #827: a chosen model not in use, with no platform default, never claims calls use a default
const orphan = modelStatus({ default: null, chosen: "model-a", chosen_in_use: false });
assert.match(orphan, /^model-a was chosen for this business but is not in use: /);
assert.match(orphan, /No platform model is set either, so calls can't use one\. Set it under AI and phone\.$/);
assert.doesNotMatch(orphan, /Calls use/);

assert.match(modelError(new Error("OWNER_REQUIRED")), /Only a Zella Voice owner/);
assert.match(modelError({ message: "NEEDS_PASSING_EVAL" }), /no passing test calls/);
assert.match(modelError({ message: "UNCHANGED" }), /already chosen/);
assert.match(modelError({ message: "Could not find the function public.zella_business_model_get(p_business_id) in the schema cache" }), /hasn't been applied/);
assert.match(modelError({ message: "boom" }), /couldn't confirm/);
for (const r of rows) assert.ok(!/ - | – | — /.test(r.label + r.note + r.badge), "no dashes in text");

assert.equal(providerName({ provider: "anthropic" }), "Anthropic");
assert.equal(providerName({}), "Not set");
assert.match(rows[0].note, /Follows the platform/, "the first row follows the platform default");
assert.match(rows.find((r) => r.value === "model-default").note, /stays on it if the platform default changes/);
console.log("aiModel: all passed");
