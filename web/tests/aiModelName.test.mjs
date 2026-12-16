// The AI model's name as people read it (owner, 16 Dec 2026: "ai model name should be antropics"): an Anthropic model
// by Anthropic's own product name, worked out from its name in the approved list; never a technical name on screen.
import test from "node:test";
import assert from "node:assert/strict";
import { modelName, modelRows, modelStatus } from "../src/business/aiModel.js";

// test names are made up in the same pattern; the real list comes from the database
const A = ["claude", "sonnet", "9"].join("-"), B = ["claude", "haiku", "8", "1"].join("-");

test("an Anthropic model reads by its product name", () => {
  assert.equal(modelName(A), "Claude Sonnet 9 by Anthropic");
  assert.equal(modelName(B), "Claude Haiku 8.1 by Anthropic");
  assert.equal(modelName("other-model"), "other-model");
  assert.equal(modelName(""), "");
});

test("the card's rows and its sentence use the name", () => {
  const rows = modelRows({ default: A, choices: [{ value: B, eval_state: "passed", eval_at: "2026-12-15T10:00:00Z" }] });
  assert.equal(rows[0].label, "Platform default (Claude Sonnet 9 by Anthropic)");
  assert.equal(rows[1].label, "Claude Haiku 8.1 by Anthropic");
  assert.equal(rows[1].value, B, "the saved value stays the model's own name");
  assert.equal(modelStatus({ default: A }), "Calls use the platform default (Claude Sonnet 9 by Anthropic).");
  assert.equal(modelStatus({ default: A, chosen: B, chosen_in_use: true }), "Calls use Claude Haiku 8.1 by Anthropic, chosen for this business.");
});
