// Create a business, step 4 (owner, 14 Dec 2026: "build it"; the approved mock-up create-receptionist, with the
// existing voice carousel): label-left rows in the mock-up's order, filled from the business's own data. FAQs,
// policies and the extra notes are kept, closed below. "Reply to text messages" waits for two-way AI texting.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const step = () => readFileSync(new URL("../src/wizard/ReceptionistStep.jsx", import.meta.url), "utf8");

// the opening shown is the call path's own (zella_call_greeting via setup_load): tests/greetingPreview.test.mjs

test("no call recording row in step 4 (owner, 14 Dec 2026: \"Call recording option should not show here\")", () => {
  assert.doesNotMatch(step(), /Call recording|RecordingRow|recording_status/);
});

test("the rows follow the mock-up, in order, and the rest is kept closed below", () => {
  const s = step();
  const order = ['label="Name"', 'label="Language"', "<VoiceField", 'label="Greeting"', 'label="AI model"', 'label="Tone"',
    'label="What it can do"', 'label="Hand over to a person"', 'label="Never say or do"', "<summary>FAQs and policies"];
  let at = -1;
  for (const w of order) { const i = s.indexOf(w); assert.ok(i > at, `${w} in order`); at = i; }
  const more = s.slice(s.indexOf("<summary>FAQs and policies"));
  for (const w of ["Add FAQ", "POLICIES.map", "Extra communication instructions", "booking notes"]) assert.ok(more.includes(w), `${w} kept below`);
  assert.match(s, /<ModelCard businessId=\{businessId\} bare onDirty=\{onModelDirty\} \/>/);
  assert.doesNotMatch(s, /Sunshine Dental Clinic/);
  assert.doesNotMatch(s, /don't record me/);
});

test("Reply to text messages can't be ticked yet, unless it was already saved", () => {
  const s = step();
  assert.match(s, /LATER = \{ handle_sms: "Coming later" \}/);
});

test("the wizard passes the business to step 4", () => {
  const w = readFileSync(new URL("../src/CreateBusinessWizard.jsx", import.meta.url), "utf8");
  assert.match(w, /<ReceptionistStep [^>]*businessId=\{businessId\} callerGreeting=\{setup\.callerGreeting\}/);
});

test("the words match across the steps (owner, 14 Dec 2026)", () => {
  const s = step();
  assert.doesNotMatch(s, /label="Opening"/, "Greeting, as in Settings and on the business page");
  const opts = readFileSync(new URL("../src/wizard/options.js", import.meta.url), "utf8");
  assert.match(opts, /\["customer_requests_human", "Caller asks for a person"\]/);
  assert.match(opts, /\["upset_customer", "Caller is upset"\]/);
  const owner = readFileSync(new URL("../src/wizard/OwnerStep.jsx", import.meta.url), "utf8");
  assert.doesNotMatch(owner, /login|title="Business owner"/);
});
