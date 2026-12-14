// Create a business, step 1 matches its approved mock-up (/dev/mockups/create-new; owner, 14 Dec 2026: "match the
// mockup"): no time zone assumed, one plain US phone box, no second address line unless one was saved, no asterisks,
// "1 step" under a one-step group, the count of steps done in place of Preview and Close on a new business, "Nothing
// saved yet", a muted Create draft button until the required answers are in, and the breadcrumb's third crumb.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { groupNote } from "../src/wizard/setupStepper.js";
import { usPhoneText, usPhoneValue } from "../src/wizard/usPhone.js";

const src = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), "utf8");

test("a new business has no time zone chosen for it, and step 1 asks for one", () => {
  const data = src("wizard/setupData.js");
  assert.match(data, /postalCode: "", country: "US", timezone: "",/);
  assert.match(data, /country: b\.country \|\| "US", timezone: b\.timezone \|\| "",/);
  assert.match(src("CreateBusinessWizard.jsx"), /if \(!setup\.business\.timezone\) return "Choose a time zone\.";/);
});

test("a group with one step not done yet says 1 step", () => {
  assert.equal(groupNote({ failed: false, settled: false, total: 1, done: 0 }), "1 step");
  assert.equal(groupNote({ failed: false, settled: true, total: 1, done: 1 }), "Done");
});

test("the business phone is one plain US box: digits in, +1 number out, a wrong number kept to be fixed", () => {
  assert.equal(usPhoneText("+15555550140"), "5555550140");
  assert.equal(usPhoneText("?555"), "555");
  assert.equal(usPhoneText("+442071234567"), "+442071234567");   // saved before in another country: shown as it is
  assert.equal(usPhoneValue("(555) 555-0140"), "+15555550140");
  assert.equal(usPhoneValue("555"), "?555");
  assert.equal(usPhoneValue("  "), "");
  const step = src("wizard/BusinessStep.jsx");
  assert.doesNotMatch(step, /PhoneField/);
  assert.match(step, /placeholder="\(555\) 555-0140"/);
});

test("step 1's rows have no asterisks, and the second address line shows only when one was saved", () => {
  const step = src("wizard/BusinessStep.jsx");
  assert.doesNotMatch(step, /<Field[^>]*\brequired\b/);
  assert.match(step, /\{value\.addressLine2 \? \(/);
});

test("a new business's header: Nothing saved yet and the steps done, no Preview or Close", () => {
  const w = src("CreateBusinessWizard.jsx");
  assert.match(w, /businessId \? \(industry\?\.name \?\? "No industry yet"\) : "Nothing saved yet"/);
  assert.match(w, /\{!businessId \? \(\s*<span className="wiz-head-count[^"]*">\{STEPS\.filter\(\(s\) => progress\[s\.key\] === "done"\)\.length\} of \{STEPS\.length\} steps done<\/span>/);
});

test("Create draft and continue looks unavailable until the name, industry and time zone are in, and still says why", () => {
  const w = src("CreateBusinessWizard.jsx");
  assert.match(w, /const firstIncomplete = step === 0 && !businessId && \(!setup\.business\.name\.trim\(\) \|\| !setup\.business\.industryId \|\| !setup\.business\.timezone\);/);
  assert.match(w, /aria-disabled=\{firstIncomplete \|\| undefined\}/);
});

test("the breadcrumb names Create a business while a new one is being made", () => {
  assert.match(src("OwnerDashboard.jsx"), /<span>Businesses<\/span>\s*<span>\/<\/span>\s*<strong>Create a business<\/strong>/);
});
