// Create a business, the AI receptionist step (owner, 14 Dec 2026: "build it"; rebuilt to layout C of the approved mock-up
// create-receptionist on 16 Dec 2026, with the existing voice carousel): Identity and voice on the page, then a summary
// row for each other part, edited in a side panel. Replies to texts are set on the Automations step.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const step = () => readFileSync(new URL("../src/wizard/ReceptionistStep.jsx", import.meta.url), "utf8");

// the opening shown is the call path's own (zella_call_greeting via setup_load): tests/greetingPreview.test.mjs

test("no call recording row in step 4 (owner, 14 Dec 2026: \"Call recording option should not show here\")", () => {
  assert.doesNotMatch(step(), /Call recording|RecordingRow|recording_status/);
});

// layout C (owner approved mock-up create-receptionist, 16 Dec 2026: "go with summary rows", "i need voice crousel"):
// Identity and voice on the page, then a summary row for each other part, edited in a side panel
test("the parts follow the mock-up, in order: identity and voice on the page, the rest as summary rows", () => {
  const s = step();
  const inOrder = (words) => { let at = -1; for (const w of words) { const i = s.indexOf(w); assert.ok(i > at, `${w} in order`); at = i; } };
  // the summary rows, in the mock-up's order
  inOrder(['["style", "Conversation style"', '["actions", "Allowed actions"', '["transfer", "Call transfer and escalation"', '["knowledge", "FAQs and policies"']);
  // the page, then each part's panel
  inOrder(['title="Identity and voice"', 'label="Name"', 'label="Language"', "<VoiceField", 'label="Greeting"',
    'label="Tone"', 'label="AI model"', 'legend="Permitted actions"', 'legend="Transfer the call when"', 'label="Never say or do"', "Add FAQ", "POLICIES.map", 'label="Extra instructions"', "booking notes"]);
  // Cancel puts back what the part held when Edit opened it
  assert.match(s, /const cancel = \(\) => \{ if \(closeBlocked\(\)\) return; if \(before\.current\) onChange\(before\.current\);/);
  assert.doesNotMatch(s, /Sunshine Dental Clinic/);
  assert.doesNotMatch(s, /don't record me/);
});

// owner, 15 Dec 2026: replies to texts are set on the Automations step; the tick isn't offered here, and a business that
// already has it keeps it saved as it is
test("Reply to text messages isn't offered here; the part points to the Automations step", async () => {
  const s = step();
  assert.doesNotMatch(s, /Coming later|LATER = /);
  assert.match(s, /Two way AI texting is set on the Automations step, by the business's plan\./);
  const { SHOWN_CAPABILITIES, HIDDEN_CAPABILITIES } = await import("../src/wizard/receptionistSummary.js");
  assert.ok(HIDDEN_CAPABILITIES.has("handle_sms"));
  assert.ok(!SHOWN_CAPABILITIES.some(([k]) => k === "handle_sms"));
});

test("the wizard passes the business to step 4", () => {
  const w = readFileSync(new URL("../src/CreateBusinessWizard.jsx", import.meta.url), "utf8");
  assert.match(w, /<ReceptionistStep [^>]*businessId=\{businessId\} callerGreeting=\{setup\.callerGreeting\}/);
});

test("the words match across the steps (owner, 14 Dec 2026)", () => {
  const s = step();
  assert.doesNotMatch(s, /label="Opening"/, "Greeting, as in Settings and on the business page");
  // the receptionist's lists moved to receptionistOptions.js (16 Dec 2026, unchanged)
  const opts = readFileSync(new URL("../src/wizard/receptionistOptions.js", import.meta.url), "utf8");
  assert.match(opts, /\["customer_requests_human", "Caller asks for a person"\]/);
  assert.match(opts, /\["upset_customer", "Caller is upset"\]/);
  const owner = readFileSync(new URL("../src/wizard/OwnerStep.jsx", import.meta.url), "utf8");
  assert.doesNotMatch(owner, /login|title="Business owner"/);
});
