// Create a business, step 3's Texting registration (D-303; approved mock-up create-texting): the 6 stages in words,
// the wording written for the business, and the screen's rows and decision. The database checks everything again.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { textingStages, defaultOptIn, defaultSample, emptyTexting, textingFromServer, savedTaxIdWords, textingCommitted, afterAsk } from "../src/wizard/textingSteps.js";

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
  // the server sends the tax ID only as saved or not and its last 4 digits (CodeAnt 4921287754): the form starts empty,
  // which keeps the saved one
  assert.deepEqual(textingFromServer({ details: { business_type: "llc", tax_id_saved: true, tax_id_last4: "6789", use_cases: ["replies"], opt_in: "a", sample_text: "b" } }, "Glow"),
    { businessType: "llc", taxId: "", useCases: ["replies"], optIn: "a", sampleText: "b" });
  // an older server's full tax ID never reaches the form either
  assert.equal(textingFromServer({ details: { tax_id: "12-3456789" } }, "Glow").taxId, "");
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
  // the saved tax ID is shown masked, with a way to replace it
  assert.match(s, /savedTaxIdWords\(details\)/);
  assert.match(s, />Replace<\/Button>/);
  const w = src("CreateBusinessWizard.jsx");
  assert.match(w, /write\("setup_save_texting", \{ businessId, texting: setup\.texting \}\)/);
  assert.match(src("wizard/groups.js"), /\{ name: "Phone number", steps: \["integrations", "texting", "connections"\] \}/);
});

test("the saved tax ID is shown only as its last 4 digits", () => {
  assert.equal(savedTaxIdWords({ tax_id_saved: true, tax_id_last4: "6789" }), "Saved, ending 6789");
  assert.equal(savedTaxIdWords({ tax_id_saved: false, tax_id_last4: null }), null);
  assert.equal(savedTaxIdWords(null), null);
});

// CodeAnt (TextingStep onInfo): asking to submit saves the form and the decision changes only what the server says, so
// neither leaves the wizard with unsaved changes; Save and leave would retry a draft save refused as TEXTING_REQUEST_OPEN
test("asking to submit or deciding leaves nothing unsaved", () => {
  const info = { details: { request_status: "draft", tax_id_saved: true, tax_id_last4: "6789" }, registration: null };
  const value = { ...emptyTexting(), businessType: "llc", taxId: "98-7654321" };
  const next = afterAsk(info, value, "waiting_approval", "me");
  assert.deepEqual(next.info.details, { request_status: "waiting_approval", requested_by: "me", tax_id_saved: true, tax_id_last4: "4321" });
  assert.equal(next.texting.taxId, "");   // the new one is saved; the form no longer holds it
  assert.equal(afterAsk(info, { ...value, taxId: "" }, "waiting_approval", "me").info.details.tax_id_last4, "6789");
  const screen = { business: { name: "Glow" }, texting: value, textingInfo: info };
  const saved = { business: { name: "Glow" }, texting: { ...value, taxId: "" }, textingInfo: info };
  assert.deepEqual(textingCommitted(screen, next.info, next.texting), textingCommitted(saved, next.info, next.texting));
  assert.deepEqual(textingCommitted(saved, next.info), { ...saved, textingInfo: next.info });
  const w = src("CreateBusinessWizard.jsx");
  assert.match(w, /setSetup\(\(s\) => textingCommitted\(s, info, texting\)\)/);
  assert.match(w, /setSaved\(\(s\) => \(s \? textingCommitted\(s, info, texting\) : s\)\)/);
  assert.match(src("wizard/TextingStep.jsx"), /const next = afterAsk\(info, value, r\.requestStatus, me\);\s*onInfo\(next\.info, next\.texting\);/);
});

// CodeAnt 4921442135: when the saved details couldn't be read, the step shows no form (a blank one, saved, would write
// over them) and says so, and Save and continue saves nothing on this step
test("a failed details read shows no form and saves nothing", () => {
  const s = src("wizard/TextingStep.jsx");
  assert.match(s, /if \(info\?\.readFailed\) \{\s*return <p className="wiz-note" role="alert">The texting details couldn't be read; nothing is shown so nothing is overwritten\. Reload the page to try again\.<\/p>;/);
  assert.ok(s.indexOf("info?.readFailed") < s.indexOf('<div className="owner-form-grid">'), "checked before the form");
  const w = src("CreateBusinessWizard.jsx");
  assert.match(w, /if \(key === "texting" && setup\.textingInfo\?\.readFailed\) return "The texting details couldn't be read, so nothing was saved on this step\. Reload the page to try again\.";/);
});

// CodeAnt 4921457907: when texting registration isn't available (no details table or save function: textingInfo null)
// or the business won't text, Continue skips the texting save instead of failing on it
test("Continue skips the texting save when texting isn't available or not chosen", () => {
  const w = src("CreateBusinessWizard.jsx");
  const branch = w.slice(w.indexOf('if (key === "texting") {'), w.indexOf('if (key === "connections") {'));
  assert.match(branch, /if \(!setup\.textingInfo \|\| setup\.integrations\.textsCustomers !== true\) return;/);
  assert.ok(branch.indexOf("return;") < branch.indexOf('write("setup_save_texting"'), "skipped before the save");
});
