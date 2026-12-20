// Owner, 15 Dec 2026 (D-304; closes CodeAnt 4921199412 on #835): the Phone number part saves without the fallback
// number. A malformed one, or one that is the forwarded line, is still refused; finishing setup still needs it
// (finishBlockers) and Review still lists it as required.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { finishBlockers } from "../src/wizard/groups.js";

const src = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), "utf8");
const w = src("CreateBusinessWizard.jsx");
const check = w.slice(w.indexOf("function validate()"), w.indexOf("const write = async"));
const phone = check.slice(check.indexOf('if (key === "integrations") {'));

test("the Phone number part doesn't require the fallback number, but refuses a bad one", () => {
  assert.doesNotMatch(phone, /validatePhone\(setup\.integrations\.fallbackNumber, \{ required: true \}\)/);
  assert.match(phone, /const fallbackProblem = validatePhone\(setup\.integrations\.fallbackNumber\);/);
  assert.match(phone, /if \(fallbackProblem\) return `Fallback number: \$\{fallbackProblem\}`;/);
  // the loop check only for a fallback number that was given
  assert.match(phone, /setup\.integrations\.phone\.mode === "call_forwarding" && setup\.integrations\.fallbackNumber\.trim\(\) && digits\(setup\.integrations\.fallbackNumber\) === digits\(setup\.integrations\.phone\.existingNumber\)/);
});

test("finishing still needs it, and Review still lists it as required", () => {
  const ok = { ownerEmail: "o@example.com", docsReady: true, dirty: false, planStatus: { state: "ok", saved: true } };
  assert.deepEqual(finishBlockers({ ...ok, fallback: false }), [{ text: "Save the fallback number.", step: "integrations" }]);
  assert.match(src("wizard/setupData.js"), /\{ key: "integrations", title: "Fallback number", ok: fallbackSaved\(setup\.integrations\), required: true,/);
});
