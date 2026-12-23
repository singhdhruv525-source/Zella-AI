// CodeAnt on #837 (setupData.js ~288): agreedRows judged "saved" for a whole step from its rows, so a missing fallback
// number skipped the unsaved check for every Phone and integrations row and phone settings read Done before they were
// saved. Each row now asks whether its own step was saved, whatever the fallback's state.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { agreedRows } from "../src/wizard/groups.js";
import { WIZARD_STEPS, savedStepKeys, stepProgress } from "../src/wizardProgress.js";

const rows = [
  { key: "integrations", title: "Phone and integrations", ok: true },
  { key: "integrations", title: "Fallback number", ok: false, required: true },
  { key: "integrations", title: "Spam protection", ok: true },
];
const steps = WIZARD_STEPS.filter((s) => s.key === "integrations");

test("phone settings are not Done before the step is saved, even with the fallback missing", () => {
  const progress = stepProgress(steps, rows, "owner_setup", new Set(), { business: "t" });
  const saved = savedStepKeys(steps, "owner_setup", new Set(), { business: "t" });
  assert.equal(saved.has("integrations"), false);
  assert.deepEqual(agreedRows(rows, progress, saved).map((r) => r.state), ["optional", "notyet", "optional"]);
});

test("once the step is saved its rows are Done, and the missing fallback stays Not yet", () => {
  const savedSteps = { business: "t", integrations: "t" };
  const progress = stepProgress(steps, rows, "owner_setup", new Set(), savedSteps);
  const saved = savedStepKeys(steps, "owner_setup", new Set(), savedSteps);
  assert.equal(saved.has("integrations"), true);
  assert.deepEqual(agreedRows(rows, progress, saved).map((r) => r.state), ["done", "notyet", "done"]);
  // a save in this session counts too
  assert.equal(savedStepKeys(steps, "owner_setup", new Set(["integrations"]), { business: "t" }).has("integrations"), true);
});

test("the rail, Review and the go-live count all pass the saved steps", () => {
  const w = readFileSync(new URL("../src/CreateBusinessWizard.jsx", import.meta.url), "utf8");
  assert.match(w, /const savedSet = businessId \? savedStepKeys\(STEPS, persisted\.onboardingStatus, savedKeys, persisted\.savedSteps, persisted\.savedStepsFrom\) : new Set\(\);/);
  assert.match(w, /agreedRows\(reviewRows\(persisted, industries, persistedConfig, docsReady\)\.rows, progress, savedSet\)/);
  assert.match(w, /<ReviewStep [^>]*saved=\{savedSet\}/);
  const r = readFileSync(new URL("../src/wizard/ReviewStep.jsx", import.meta.url), "utf8");
  assert.match(r, /agreedRows\(reviewRows\(setup, industries, config, docsReady, voice\)\.rows, progress, saved\)/);
});
