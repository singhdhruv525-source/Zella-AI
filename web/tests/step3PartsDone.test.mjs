// CodeAnt nitpick on #837 (wizardProgress.js ~14): Connections and Texting registration had no review rows or saved-step
// rule, so they stayed Optional after a save that worked. Each is done from its own saved marker (the database records
// connections, sql/zella_setup_parts.sql, and texting, sql/zella_texting_details.sql); Texting also from its saved
// details (a request status from the server).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { WIZARD_STEPS, stepProgress } from "../src/wizardProgress.js";
import { textingRow } from "../src/wizard/textingSteps.js";

const steps = WIZARD_STEPS.filter((s) => ["connections", "texting"].includes(s.key));
const run = (rows, savedKeys = new Set(), savedSteps = {}) => stepProgress(steps, rows, "business_info", savedKeys, savedSteps);

// CodeAnt on #837 (wizardProgress.js ~136): Texting is done only from its details (complete, or asked), never from its
// saved marker alone, so the rail agrees with the step's own Details collected; Connections keeps its marker
test("Connections is done from its saved marker; Texting never from its marker alone", () => {
  assert.deepEqual(run([]), { connections: "optional", texting: "optional" });
  assert.deepEqual(run([], new Set(), { business: "t", connections: "t", texting: "t" }), { connections: "done", texting: "optional" });
  assert.deepEqual(run([], new Set(["connections", "texting"])), { connections: "done", texting: "optional" });
});

const business = { legalName: "Glow LLC", addressLine1: "1 Main St", city: "Austin", state: "TX", postalCode: "78701" };
const full = { request_status: "draft", business_type: "llc", tax_id_saved: true, use_cases: ["replies"], opt_in: "a", sample_text: "b" };

test("Texting registration is done only with complete details or once asked, and its Review row says where it stands", () => {
  assert.equal(textingRow(null, business), null);   // not available on this server: no row
  assert.equal(textingRow({ readFailed: true }, business).ok, false);
  assert.equal(textingRow({ details: null }, business).ok, false);
  const saved = textingRow({ details: full }, business);
  assert.deepEqual([saved.key, saved.ok, saved.required], ["texting", true, false]);
  assert.equal(saved.detail, "Details saved, not asked to submit yet");
  const partial = textingRow({ details: { ...full, opt_in: "" } }, business);
  assert.equal(partial.ok, false);
  assert.equal(partial.detail, "Details saved, some still missing");
  assert.equal(textingRow({ details: full }, { ...business, legalName: "" }).ok, false);
  assert.equal(textingRow({ details: { request_status: "waiting_approval" } }, business).ok, true);
  assert.equal(textingRow({ details: { request_status: "approved_to_submit" } }, business).ok, true);
  assert.equal(textingRow({ details: { request_status: "declined" } }, business).ok, false);
  assert.equal(textingRow({ details: { request_status: "waiting_approval" } }, business).detail, "Waiting for a second Zella Voice owner");
  assert.deepEqual(run([saved]), { connections: "optional", texting: "done" });
  assert.deepEqual(run([partial], new Set(["texting"]), { business: "t", texting: "t" }), { connections: "optional", texting: "optional" });
  const src = readFileSync(new URL("../src/wizard/setupData.js", import.meta.url), "utf8");
  assert.match(src, /\.\.\.\(setup\.integrations\.textsCustomers === true && textingRow\(setup\.textingInfo, setup\.business\) \? \[textingRow\(setup\.textingInfo, setup\.business\)\] : \[\]\),/);
});

// CodeAnt on #837 (CreateBusinessWizard.jsx ~517): when texting isn't available or the business won't text, Continue
// saves nothing, so the step must not be counted as saved this session (it stays unavailable or optional, never done)
test("a texting step with nothing to save is not marked saved", () => {
  const w = readFileSync(new URL("../src/CreateBusinessWizard.jsx", import.meta.url), "utf8");
  const save = w.slice(w.indexOf("async function saveCurrentStep"));
  const branch = save.slice(save.indexOf('if (key === "texting") {'), save.indexOf('if (key === "connections") {'));
  assert.match(branch, /if \(!setup\.textingInfo \|\| setup\.integrations\.textsCustomers !== true\) return "skipped";/);
  assert.match(w, /const result = await saveCurrentStep\(\);\s*if \(result === false\) return;/);
  assert.match(w, /if \(result !== "skipped"\) setSavedKeys\(\(keys\) => new Set\(keys\)\.add\(key\)\);/);
});
