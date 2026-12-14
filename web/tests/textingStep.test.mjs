// Create a business, step 3's Texting registration (D-303; approved mock-up create-texting): the 6 stages in words,
// the wording written for the business, and the screen's rows and decision. The database checks everything again.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { textingStages, defaultOptIn, defaultSample, emptyTexting, textingFromServer } from "../src/wizard/textingSteps.js";

const src = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), "utf8");
const states = (s) => s.map(([, , st]) => st).join(",");

test("the 6 stages follow what was saved, asked, decided and what the phone networks said", () => {
  assert.equal(states(textingStages(null, null)), "current,todo,todo,todo,todo,todo");
  assert.equal(states(textingStages({ request_status: "waiting_approval" }, null)), "done,current,todo,todo,todo,todo");
  assert.equal(states(textingStages({ request_status: "approved_to_submit" }, { status: "not_started" })), "done,done,current,todo,todo,todo");
  assert.equal(states(textingStages({ request_status: "approved_to_submit" }, { status: "submitted" })), "done,done,current,todo,todo,todo");
  assert.equal(states(textingStages({ request_status: "approved_to_submit" }, { status: "approved" })), "done,done,done,done,done,done");
  assert.equal(states(textingStages({ request_status: "approved_to_submit" }, { status: "rejected", rejection_reason: "Bad sample" })), "done,done,attention,todo,todo,todo");
  assert.equal(states(textingStages({ request_status: "declined", decline_reason: "Fix the hours" }, null)), "current,attention,todo,todo,todo,todo");
  assert.deepEqual(textingStages(null, null).map(([t]) => t), ["Details collected", "Approved to submit", "Brand approved", "Campaign approved", "Number added to the campaign", "Texting ready"]);
});

test("the wording written for the business names it and says how to stop", () => {
  assert.equal(defaultOptIn("Example Rivera Plumbing"), "Customers call or text Example Rivera Plumbing, or book online and tick the text box. Every text names the business and says how to stop.");
  assert.equal(defaultSample("Example Rivera Plumbing"), "Example Rivera Plumbing: your appointment is tomorrow at 9:00 AM. Reply STOP to opt out.");
  assert.deepEqual(emptyTexting(), { businessType: "", taxId: "", useCases: ["appointments", "replies", "missed_calls"], optIn: "", sampleText: "" });
  assert.deepEqual(textingFromServer({ details: { business_type: "llc", tax_id: "12-3456789", use_cases: ["replies"], opt_in: "a", sample_text: "b" } }, "Glow"),
    { businessType: "llc", taxId: "12-3456789", useCases: ["replies"], optIn: "a", sampleText: "b" });
  // nothing saved yet: the wording is written in as the data loads, so opening the step is never an unsaved change
  assert.deepEqual(textingFromServer(null, "Glow"), { ...emptyTexting(), optIn: defaultOptIn("Glow"), sampleText: defaultSample("Glow") });
  assert.doesNotMatch(src("wizard/TextingStep.jsx"), /onChange\(\{ \.\.\.value, optIn: value\.optIn \|\| defaultOptIn/);
});

test("the step's rows follow the mock-up and the decision is a second owner's", () => {
  const s = src("wizard/TextingStep.jsx");
  const order = ['label="Legal name"', 'label="Business type and tax ID"', 'label="Address and website"', 'label="Texts it sends"', 'label="How customers agree"', 'label="Sample text"', 'label="Registration status"'];
  let at = -1;
  for (const w of order) { const i = s.indexOf(w); assert.ok(i > at, `${w} after the row before it`); at = i; }
  assert.match(s, /Offers and promotions/);
  assert.match(s, /supabase\.rpc\("zella_admin_texting_request_decide"/);
  assert.match(s, /callOwnerFunction\("setup_save_texting", \{ businessId, texting: \{ \.\.\.value, askToSubmit: true \} \}\)/);
  const w = src("CreateBusinessWizard.jsx");
  assert.match(w, /write\("setup_save_texting", \{ businessId, texting: setup\.texting \}\)/);
  assert.match(src("wizard/groups.js"), /\{ name: "Phone number", steps: \["integrations", "texting", "connections"\] \}/);
});
