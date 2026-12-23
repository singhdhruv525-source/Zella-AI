// Create a business, step 2 (owner, 14 Dec 2026): the step names use "and" as in the approved mock-ups, the owner
// fields carry hints like step 1, the phones offer +1 only (United States only at launch, BIZ-8) and the tax document
// names the US letter, not VAT or GST.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { WIZARD_STEPS } from "../src/wizardProgress.js";
import { DOCUMENT_KINDS } from "../src/onboardingConfig.js";

const read = (p) => readFileSync(new URL(p, import.meta.url), "utf8");

test("step names say and, never &", () => {
  for (const s of WIZARD_STEPS) assert.ok(!s.label.includes("&"), s.label);
  assert.equal(WIZARD_STEPS.find((s) => s.key === "owner").label, "Owner and verification");
});

test("the owner fields have hints and US only phones", () => {
  const src = read("../src/wizard/OwnerStep.jsx");
  assert.match(src, /label="Owner full name" hint="As on their photo ID"/);
  assert.match(src, /They sign in with this; the invitation goes here/);
  assert.match(src, /label="Owner phone" hint="Optional\. For urgent alerts"/);
  assert.match(src, /<UsPhone label="Owner phone"/);
  // the business phone is one plain US box (step 1 mock-up; tests/step1Mockup.test.mjs)
  assert.match(read("../src/wizard/BusinessStep.jsx"), /<UsPhone label="Business phone"/);
  assert.match(read("../src/wizard/UsPhone.jsx"), /aria-label=\{label\} type="tel"/);
  assert.match(read("../src/wizard/UsPhone.jsx"), /usPhoneValue\(e\.target\.value, kept\.current\)/);
});

test("the phone field shows +1 without a country list when US only", () => {
  const src = read("../src/formFields.jsx");
  assert.match(src, /usOnly = false/);
  assert.match(src, /countries\.length > 1 && <select/);
});

test("the tax document names the IRS EIN letter", () => {
  const tax = DOCUMENT_KINDS.find((k) => k.kind === "tax_registration");
  assert.ok(!/VAT|GST/.test(tax.hint), tax.hint);
  assert.match(tax.hint, /EIN/);
});

test("the owner step has its purpose line and the footer says when it was saved", () => {
  const src = read("../src/CreateBusinessWizard.jsx");
  assert.match(src, /owner: "Who owns the business\. They get the invitation when you finish setup, then verify their photo ID\."/);   // step 2 mock-up
  assert.match(src, /"Nothing is saved until you continue\." : headerSaved/);
});
