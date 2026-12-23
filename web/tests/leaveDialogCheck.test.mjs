// CodeAnt 4921312133: Save changes in the unsaved changes dialog closed the dialog and forgot where the admin was going
// before the step's checks ran, so a check that stopped the save (the AI model's unsaved choice, a bad phone) left the
// admin on the step to start again. Now the checks run first: when one stops the save, the dialog stays open, keeps
// where the admin was going and says why.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { pendingAfterCheck } from "../src/wizard/groups.js";

const src = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), "utf8");

test("a stopped save keeps the destination and says why; a save that may go on closes the dialog", () => {
  const pending = { to: "operations", at: 6 };
  assert.deepEqual(pendingAfterCheck(pending, "The AI model has unsaved changes."), { to: "operations", at: 6, problem: "The AI model has unsaved changes." });
  assert.equal(pendingAfterCheck(pending, ""), null);
  assert.deepEqual(pendingAfterCheck({ to: "close" }, "x"), { to: "close", problem: "x" });
});

test("the wizard checks before it closes the dialog, and the dialog shows the reason", () => {
  const w = src("CreateBusinessWizard.jsx");
  const body = w.slice(w.indexOf("const saveAndLeave = () => {"), w.indexOf("if (loading) {"));
  assert.match(body, /const problem = validate\(\);/);
  assert.match(body, /const next = pendingAfterCheck\(pending, problem\);\s*if \(next\) \{ setShowErrors\(true\); setPending\(next\); return; \}/);
  assert.ok(body.indexOf("validate()") < body.indexOf("setPending(null)"), "checked before the dialog closes");
  assert.match(w, /<UnsavedConfirm [^>]*problem=\{pending\.problem\}/);
  const popup = src("ui/ConfirmPopup.jsx");
  assert.match(popup, /export function UnsavedConfirm\(\{ stepLabel, closing, problem, onSave, onDiscard, onStay \}\)/);
  assert.match(popup, /\{problem && <p className="zp-p" role="alert">\{problem\}<\/p>\}/);
});
