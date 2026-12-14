// Create a business, step 4 (owner, 14 Dec 2026: "build it"; the approved mock-up create-receptionist, with the
// existing voice carousel): label-left rows in the mock-up's order, filled from the business's own data. FAQs,
// policies and the extra notes are kept, closed below. "Reply to text messages" waits for two-way AI texting.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { openingPreview } from "../src/wizard/receptionistRows.js";

const step = () => readFileSync(new URL("../src/wizard/ReceptionistStep.jsx", import.meta.url), "utf8");

test("the opening shown is the approved one, with the business's and the receptionist's names", () => {
  assert.equal(openingPreview("Example Rivera Plumbing", "Ava", true),
    "Thank you for calling Example Rivera Plumbing. This is Ava, the AI receptionist. Please note that this call may be recorded and transcribed. How may I assist you today?");
  assert.equal(openingPreview("Example Rivera Plumbing", "Ava", false),
    "Thank you for calling Example Rivera Plumbing. This is Ava, the AI receptionist. How may I assist you today?");
  // a generic name is not spoken, as on calls (sql/zella_recording_per_plan.sql)
  assert.equal(openingPreview("Glow", "AI Receptionist", false), "Thank you for calling Glow. This is the AI receptionist. How may I assist you today?");
  assert.equal(openingPreview("", "", false), "Thank you for calling the business. This is the AI receptionist. How may I assist you today?");
});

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
  assert.match(w, /<ReceptionistStep [^>]*businessId=\{businessId\} businessName=\{setup\.business\.name\}/);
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
