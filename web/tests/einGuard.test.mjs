// Owner, 15 Dec 2026 (D-304): the texting registration's tax ID is the business's EIN. A new one needs the admin's tick
// that it is the EIN from the IRS letter, not a personal Social Security number; a sole proprietor never sees the field;
// an EIN whose first two digits the IRS doesn't issue gets a hint (the database, irs_ein_prefixes, decides).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { EIN_PREFIXES, einPrefixProblem } from "../src/wizard/einPrefixes.js";
import { newTaxId, taxIdShown, textingTaxProblem } from "../src/wizard/textingSteps.js";

const src = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), "utf8");

test("the IRS prefix list, as a hint only", () => {
  for (const p of ["01", "06", "10", "16", "20", "27", "30", "48", "50", "68", "71", "77", "80", "88", "90", "95", "98", "99"]) assert.ok(EIN_PREFIXES.has(p), p);
  for (const p of ["00", "07", "08", "09", "17", "18", "19", "28", "29", "49", "69", "70", "78", "79", "89", "96", "97"]) assert.ok(!EIN_PREFIXES.has(p), p);
  assert.equal(einPrefixProblem("12-3456789"), "");
  assert.equal(einPrefixProblem("07-3456789"), "That isn't an EIN the IRS issues.");
  assert.equal(einPrefixProblem(""), "");
  assert.equal(einPrefixProblem("0"), "");   // too short to tell
  assert.match(src("wizard/einPrefixes.js"), /irs_ein_prefixes/);
});

test("a new tax ID needs the tick; a kept one and a sole proprietor's don't", () => {
  assert.equal(newTaxId("12-3456789"), true);
  for (const t of ["", "-", "•••••6789", undefined]) assert.equal(newTaxId(t), false, String(t));
  const words = "Tick to confirm this is the business's EIN, not a personal Social Security number.";
  assert.equal(textingTaxProblem({ businessType: "llc", taxId: "12-3456789" }), words);
  assert.equal(textingTaxProblem({ businessType: "llc", taxId: "12-3456789", einConfirmed: true }), "");
  assert.equal(textingTaxProblem({ businessType: "llc", taxId: "" }), "");
  assert.equal(textingTaxProblem({ businessType: "sole_proprietor", taxId: "12-3456789" }), "");
  assert.equal(taxIdShown("sole_proprietor"), false);
  assert.equal(taxIdShown("llc"), true);
  assert.equal(taxIdShown(""), true);
});

test("the step shows the tick for a new tax ID, hides the field for a sole proprietor, and the wizard checks it", () => {
  const s = src("wizard/TextingStep.jsx");
  assert.match(s, /\{taxIdShown\(value\.businessType\) && \(/);
  assert.match(s, /\{taxIdShown\(value\.businessType\) && newTaxId\(value\.taxId\) && \(/);
  assert.match(s, /This is the business's EIN from its IRS letter, not a personal Social Security number\./);
  assert.match(s, /checked=\{value\.einConfirmed === true\}/);
  assert.match(s, /onChange=\{\(e\) => onChange\(\{ \.\.\.value, taxId: e\.target\.value, einConfirmed: false \}\)\}/);
  assert.match(s, /einPrefixProblem\(value\.taxId\)/);
  const w = src("CreateBusinessWizard.jsx");
  assert.match(w, /if \(key === "texting" && textingTaxProblem\(setup\.texting\)\) return textingTaxProblem\(setup\.texting\);/);
});
