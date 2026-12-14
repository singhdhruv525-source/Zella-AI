// Create a business, step 1 matches its approved mock-up (/dev/mockups/create-new; owner, 14 Dec 2026: "match the
// mockup"): no time zone assumed, one plain US phone box, no second address line unless one was saved, no asterisks,
// "1 step" under a one-step group, the count of steps done in place of Preview and Close on a new business, "Nothing
// saved yet", a muted Create draft button until the required answers are in, and the breadcrumb's third crumb.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { groupNote } from "../src/wizard/setupStepper.js";
import { usPhoneProblem, usPhoneText, usPhoneValue } from "../src/wizard/usPhone.js";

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

// CodeAnt (UsPhone ~19): a North American number outside the United States (Canada, the Caribbean, Bermuda), a premium
// rate number or an N11 code is refused by the database for forwarding, fallback, transfer and a new owner phone
// (zella_us_destination_problem), so the US box refuses it too, by the same rule (us_number.ts)
test("the US phone box refuses what the database's US rule refuses", () => {
  assert.equal(usPhoneValue("(416) 555-0123"), "?(416) 555-0123");          // Toronto
  assert.equal(usPhoneValue("+1 876 555 0123"), "?+1 876 555 0123");        // Jamaica
  assert.equal(usPhoneValue("(900) 555-0123"), "?(900) 555-0123");          // premium rate
  assert.equal(usPhoneValue("(212) 555-0123"), "+12125550123");
  assert.match(usPhoneProblem("(416) 555-0123"), /Canada, the Caribbean and Bermuda/);
  assert.match(usPhoneProblem("(900) 555-0123"), /premium rate/);
  assert.equal(usPhoneProblem("(212) 555-0123"), "");
});

// CodeAnt (BusinessStep ~62): a phone saved before the US rule is kept while it isn't changed (the business save takes
// any valid number; the owner save keeps an unchanged one), so the box doesn't flag it when shown unchanged
test("a phone saved before the rule is kept, without an error, while it isn't changed", () => {
  assert.equal(usPhoneProblem("+442071234567", "+442071234567"), "");
  assert.equal(usPhoneValue("+442071234567", "+442071234567"), "+442071234567");
  assert.equal(usPhoneProblem("4165550123", "+14165550123"), "");
  // changed, or nothing kept (forwarding, fallback and transfer numbers): the rule applies
  assert.notEqual(usPhoneProblem("+442071234568", "+442071234567"), "");
  assert.notEqual(usPhoneProblem("+442071234567"), "");
  assert.notEqual(usPhoneProblem("4165550123", ""), "");
  // only step 1's business phone and the owner phone keep a saved one
  assert.match(src("wizard/BusinessStep.jsx"), /<UsPhone label="Business phone" [^>]*keepSaved/);
  assert.match(src("wizard/OwnerStep.jsx"), /<UsPhone label="Owner phone" [^>]*keepSaved/);
  assert.doesNotMatch(src("wizard/IntegrationsStep.jsx"), /keepSaved/);
  assert.doesNotMatch(src("wizard/ReceptionistStep.jsx"), /keepSaved/);
  assert.match(src("wizard/UsPhone.jsx"), /usPhoneProblem\(text, kept\.current\)/);
  assert.match(src("wizard/UsPhone.jsx"), /usPhoneValue\(e\.target\.value, kept\.current\)/);
});
