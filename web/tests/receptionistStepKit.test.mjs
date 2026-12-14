// Create a business, step 4 (owner, 14 Dec 2026: "build it"; the approved mock-up create-receptionist, with the
// existing voice carousel): label-left rows in the mock-up's order, filled from the business's own data. FAQs,
// policies and the extra notes are kept, closed below. "Reply to text messages" waits for two-way AI texting.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { openingPreview, recordingWords } from "../src/wizard/receptionistRows.js";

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

test("recording words follow the plan's answer, never more", () => {
  assert.deepEqual(recordingWords({ tier: "nova", in_plan: true, recording_on: true }), ["success", "Included", "Nova includes call recordings and transcripts."]);
  assert.deepEqual(recordingWords({ tier: "core", in_plan: false, recording_on: false, reason: "not_in_plan", offer: { addon_price_cents: 1900, upgrade_tier: "nova" } }),
    ["neutral", "Not included", "Core doesn't include call recordings. Add them for $19.00 a month, or move to Nova."]);
  assert.deepEqual(recordingWords({ tier: "nova", in_plan: true, recording_on: false, reason: "not_approved" }),
    ["neutral", "Off", "Recording isn't switched on for Zella Voice yet."]);
  assert.deepEqual(recordingWords({ tier: "nova", in_plan: true, recording_on: false, reason: "off_by_default" }),
    ["neutral", "Off", "Off by default for this industry."]);
  assert.deepEqual(recordingWords({ in_plan: false, recording_on: false, reason: "not_in_plan" }),
    ["neutral", "Not included", "No plan is saved yet, so recording is off."]);
});

test("the rows follow the mock-up, in order, and the rest is kept closed below", () => {
  const s = step();
  const order = ['label="Name"', 'label="Language"', "<VoiceField", 'label="Opening"', 'label="AI model"', 'label="Call recording"', 'label="Tone"',
    'label="What it can do"', 'label="Hand over to a person"', 'label="Never say or do"', "<summary>FAQs and policies"];
  let at = -1;
  for (const w of order) { const i = s.indexOf(w); assert.ok(i > at, `${w} in order`); at = i; }
  const more = s.slice(s.indexOf("<summary>FAQs and policies"));
  for (const w of ["Add FAQ", "POLICIES.map", "Extra communication instructions", "booking notes"]) assert.ok(more.includes(w), `${w} kept below`);
  assert.match(s, /<ModelCard businessId=\{businessId\} bare \/>/);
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
