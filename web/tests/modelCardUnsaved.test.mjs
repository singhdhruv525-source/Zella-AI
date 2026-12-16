// CodeAnt on #831: an AI model chosen on step 4 but not saved was dropped without a word when the admin moved to
// another step, because only the card's own form knew about it. The card now tells the wizard, which counts it as an
// unsaved change (ask before leaving) and names it, as it does for the plan and the add ons.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const card = readFileSync(new URL("../src/business/ModelCard.jsx", import.meta.url), "utf8");
const step = readFileSync(new URL("../src/wizard/ReceptionistStep.jsx", import.meta.url), "utf8");
const wiz = readFileSync(new URL("../src/CreateBusinessWizard.jsx", import.meta.url), "utf8");

test("the model card reports its unsaved choice, and clears it when it goes away", () => {
  assert.match(card, /export function ModelCard\(\{[^}]*onDirty[^}]*\}\)/);
  assert.match(card, /useEffect\(\(\) => \{ onDirty\?\.\(form\.dirty\); \}, \[form\.dirty, onDirty\]\)/);
  assert.match(card, /useEffect\(\(\) => \(\) => onDirty\?\.\(false\), \[onDirty\]\)/);
});

test("step 4 passes it on to the wizard", () => {
  // the step also marks its Conversation style row (layout C, 16 Dec 2026), then passes it on
  assert.match(step, /<ModelCard businessId=\{businessId\} bare onDirty=\{\(d\) => \{ setModelDirty\(Boolean\(d\)\); onModelDirty\?\.\(d\); \}\} \/>/);
  assert.match(wiz, /<ReceptionistStep [^>]*onModelDirty=\{setModelDirty\}/);
});

test("the wizard counts it as an unsaved change and says what to do", () => {
  assert.match(wiz, /const dirty = [^;]*\|\| modelDirty/);
  assert.match(wiz, /if \(key === "receptionist" && modelDirty\) return "The AI model has unsaved changes\. Select Save model to save it, or Cancel to keep the saved one\.";/);
});

// CodeAnt (ModelCard ~62): a reason alone enabled Save, and the save refuses an unchanged model as UNCHANGED
// (sql/zella_business_ai_model.sql), so Save needs a model other than the saved one, and a reason
test("Save needs a changed model, not only a reason", async () => {
  const { modelSaveReady } = await import("../src/business/aiModel.js");
  assert.equal(modelSaveReady({ model: "", reason: "Because the owner asked" }, null), false);
  assert.equal(modelSaveReady({ model: "m-a", reason: "Because the owner asked" }, "m-a"), false);
  assert.equal(modelSaveReady({ model: "m-b", reason: "Because the owner asked" }, "m-a"), true);
  assert.equal(modelSaveReady({ model: "", reason: "Back to default" }, "m-a"), true);
  assert.equal(modelSaveReady({ model: "m-b", reason: "no" }, "m-a"), false);
  assert.match(card, /<SaveBar form=\{form\} onSave=\{save\} disabled=\{!modelSaveReady\(v, now\.chosen\)\} label="Save model" \/>/);
});

// CodeAnt on #837 (ModelCard ~32): after a save the status line follows the save's answer (chosen and effective), so a
// reset to the platform default names the default calls use now, not the one from the first read
test("the status after a save follows the save's answer", async () => {
  const { afterModelSave, modelStatus } = await import("../src/business/aiModel.js");
  const first = { default: "model-old", chosen: "model-x", chosen_in_use: true };
  const reset = afterModelSave(first, { chosen: null, effective: "model-new" });
  assert.deepEqual(reset, { default: "model-new", chosen: null, chosen_in_use: false });
  assert.equal(modelStatus(reset), "Calls use the platform default (model-new).");
  assert.deepEqual(afterModelSave(first, { chosen: null, effective: null }).default, null);
  assert.deepEqual(afterModelSave({ default: "d" }, { chosen: "m", effective: "m" }), { default: "d", chosen: "m", chosen_in_use: true });
  assert.deepEqual(afterModelSave({ default: "d" }, { chosen: "m", effective: "d" }), { default: "d", chosen: "m", chosen_in_use: false });
  assert.match(card, /setNow\(\(d\) => afterModelSave\(d, res\)\);/);
});
