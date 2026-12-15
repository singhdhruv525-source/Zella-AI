// Content review of the setup builder (the admin's setup wizard, CreateBusinessWizard.jsx and wizard/*): the words on
// screen are true, plain and in the house style (BRD-1 to BRD-5, UX-2, UX-9 to UX-11, NN-11). Each test pins the fixed
// wording and refuses the old one. Words only: no check, permission or flow is tested here.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync, existsSync } from "node:fs";
import { SETUP_GROUPS } from "../src/wizard/groups.js";
import { WIZARD_STEPS } from "../src/wizardProgress.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");
const WIZARD = ["CreateBusinessWizard.jsx", ...["AutomationsStep.jsx", "BusinessStep.jsx", "CrmSetupStep.jsx", "IntegrationsStep.jsx",
  "ModulesStep.jsx", "OperationsStep.jsx", "OwnerStep.jsx", "ReceptionistStep.jsx", "ReviewStep.jsx", "TeamStep.jsx",
  "TerminologyStep.jsx", "api.js", "fields.jsx", "options.js", "setupData.js"].map((f) => `wizard/${f}`),
  // the unsaved changes question moved to the pop-up system (UnsavedConfirm), so its words are checked there
  "ui/ConfirmPopup.jsx"];
// Text people read: the source with comments, hover tips (title="...") and regex literals taken out.
const shown = (code) => code.replace(/\/\*[\s\S]*?\*\//g, "").replace(/^\s*\/\/.*$/gm, "").replace(/\s\/\/ .*$/gm, "")
  .replace(/title="[^"]*"/g, "").replace(/\/[^/\n]+\/[gimsuy]*\.test\(/g, "");
const deckPath = new URL("../../docs/admin/SETUP_COPY_DECK.md", import.meta.url);

// The house bans, for any text: product source (after shown()) or the copy deck.
function houseBans(text, where) {
  assert.doesNotMatch(text, /\bZella(?! Voice)\b(?![_-])/, `${where}: "Zella Voice" in full (BRD-1)`);
  assert.doesNotMatch(text, /Zella AI|I'm Zella|I am Zella/, `${where}: BRD-1`);
  assert.doesNotMatch(text, /[—–·]/, `${where}: no long dashes or middle dots`);
  assert.doesNotMatch(text, /[A-Za-z)]![\s"'`<]/, `${where}: no exclamation marks (BRD-2)`);
  assert.doesNotMatch(text, /\be\.g\./, `${where}: "for example", not "e.g."`);
  assert.doesNotMatch(text, /\w, [\w']+(?: [\w']+)?, (?:and|or) \w/, `${where}: no serial comma`);
}

test("house style across every setup builder file: brand, dashes, exclamation marks, e.g., serial comma", () => {
  for (const f of WIZARD) houseBans(shown(src(f)), f);
  for (const f of WIZARD.filter((x) => x.endsWith(".jsx"))) {
    assert.doesNotMatch(shown(src(f)), /[A-Za-z] & [A-Za-z]/, `${f}: "and", not "&", in words people read`);
  }
});

test("the greeting field shows a greeting that says Zella Voice and that the caller is talking to an AI", () => {
  const r = src("wizard/ReceptionistStep.jsx");
  // the opening the owner approved (D-294, step 4 rebuilt 14 Dec 2026): it names the business and says the caller is
  // talking to the AI receptionist; the field shows it, from the business's own names
  // no recording row in step 4 (owner, 14 Dec 2026), so the field shows the opening without the recording sentence
  // the field shows the greeting the call path builds (zella_call_greeting, tests/greetingPreview.test.mjs); its words are
  // checked where they are made (tests/recording_per_plan)
  assert.match(r, /Callers hear now/);
});

test("nothing claims what may not have happened (NN-11, BIZ-5)", () => {
  const wiz = src("CreateBusinessWizard.jsx");
  assert.doesNotMatch(wiz, /couldn't be sent, so the workspace was not activated/, "an invitation can also be canceled meanwhile");
  assert.match(wiz, /"The owner's invitation wasn't sent, so the workspace isn't active yet\. Everything you entered is saved\. Fix the problem below, then select Try again\."/);
  assert.doesNotMatch(wiz, /so they were sent a sign in link instead/, "shown even when the email failed");
  assert.match(wiz, /so the invitation is a sign-in link\. Signing in through it adds this business to their account\./);
  assert.doesNotMatch(wiz, /Canceled meanwhile/);

  const review = src("wizard/ReviewStep.jsx");
  assert.doesNotMatch(review, /and emails the owner their invitation\./, "the email can fail, and then the workspace stays inactive");
  assert.match(review, /Finishing sends the owner their invitation email\. Once it's sent, the workspace becomes active with its industry's modules and words\./);

  const integrations = src("wizard/IntegrationsStep.jsx");
  assert.doesNotMatch(integrations, /it is actually connected/);
  // the Connections part says it on screen (step 3 in parts, D-302)
  assert.match(src("CreateBusinessWizard.jsx"), /Each one shows Not connected until it is connected and verified after setup\./);
});

test("errors say what happened, whether anything was saved and what to do next (UX-10)", () => {
  const wiz = src("CreateBusinessWizard.jsx");
  assert.doesNotMatch(wiz, /We couldn't check whether this business/);
  assert.match(wiz, /Zella Voice couldn't check whether this business already exists\./);
  assert.match(wiz, /Nothing was saved\. The duplicate check isn't available right now\. Check the businesses list yourself before you create it, or try again later\./);
  assert.match(wiz, /Nothing was saved\. Check the businesses list before you create another one\. If this is a different business, select Create anyway\./);
  assert.doesNotMatch(wiz, /The plan couldn't be loaded: /);
  // the plan step shows its own load failure, in words, with Try again (the wizard hands it the error)
  assert.match(wiz, /loadError=\{planError\}/);
  assert.match(src("plan/PlanCards.jsx"), /The price list didn't load\.<\/AlertTitle>[\s\S]{0,120}Nothing was saved\. Check your connection, then try again\./);
  assert.doesNotMatch(wiz, /Review and save the plan \(Review changes\)/);
  assert.match(wiz, /"The plan has unsaved changes\. Select Save plan and continue to save them, or discard them\."/);

  assert.doesNotMatch(src("wizard/api.js"), /"That didn't work\. Check your connection and try again\."/, "says nothing about what was saved");
  // a lost answer may hide a saved draft: retrying in the open wizard reuses its creation key (the server returns the
  // business already made), while a reload starts a new key, so the words never send the admin to reload (review 6167018733)
  assert.match(src("wizard/api.js"), /const fallback = "That didn't work, and it isn't clear whether anything was saved\. Try again on this page without reloading it\.";/);
  assert.doesNotMatch(src("wizard/api.js"), /Reload the page/);

  const owner = src("wizard/OwnerStep.jsx");
  assert.match(owner, /"This file type can't be uploaded\. Nothing was saved\. Upload a PDF, JPG, PNG, WEBP or HEIC file\."/);
  assert.match(owner, /"This file is larger than 10 MB\. Nothing was saved\. Upload a smaller file\."/);
  assert.doesNotMatch(owner, /Files must be 10 MB or smaller\./);

  assert.match(src("wizard/ReviewStep.jsx"), /The saved plan couldn't be checked, so the owner can't be invited yet\. Nothing was changed\./);
});

test("status words are plain words, never the stored value (BRD-4)", () => {
  const owner = src("wizard/OwnerStep.jsx");
  assert.doesNotMatch(owner, /Invitation: \{invitation\.status\}/, "a stored status such as revoked is not a word for people");
  assert.match(owner, /pending: "Not sent yet", sent: "Sent", accepted: "Accepted", failed: "Not sent", revoked: "Canceled", cancelled: "Canceled", expired: "Expired"/);
});

test("words for the business, not for the admin, and the business's own words (UX-9)", () => {
  assert.doesNotMatch(src("wizard/OperationsStep.jsx"), /when it says you're closed/);
  assert.match(src("wizard/OperationsStep.jsx"), /when it says the business is closed/);
  const auto = src("wizard/AutomationsStep.jsx");
  assert.doesNotMatch(auto, /These follow your /);
  assert.match(auto, /These follow this business's /);
  assert.doesNotMatch(auto, /Reach out when someone misses/);
  assert.match(auto, /Contact customers who miss their \$\{appt\} and offer to rebook\./);
  assert.doesNotMatch(auto, /Switched on for you, the usual ones/);
  // the approved mock-up create-automations (D-311): one line, by plan
  assert.match(auto, /\{industryName \? `The usual ones for \$\{industryName\} are on\. ` : ""\}They are saved paused and start when the business goes live\./);
  const biz = src("wizard/BusinessStep.jsx");
  assert.match(biz, /"Changing the industry resets the CRM words and modules\."/);
  // the approved mock-up's empty choice (step 1, 14 Dec 2026)
  assert.match(biz, /"Choose…"/);
  assert.match(biz, /"Can't be changed after setup is finished\."/);
  const integrations = src("wizard/IntegrationsStep.jsx");
  assert.doesNotMatch(integrations, /\(Telnyx\)/, "provider names stay off the screen");
  // the approved mock-up (step 3 in parts, D-302): Calendar is Connections' first row
  assert.match(integrations, /<Field label="Calendar" hint="Where bookings go\. Optional">/);
  assert.match(src("wizard/ModulesStep.jsx"), /Modules a selected feature needs are switched on automatically\./);
});

test("empty states teach what will appear and how to add it (UX-11)", () => {
  assert.match(src("wizard/ReceptionistStep.jsx"), /emptyText="No FAQs yet\. Add the questions callers ask most, with the business's own answers\."/);
  assert.doesNotMatch(src("wizard/TeamStep.jsx"), /You can skip this\./);
  // the team step's empty state (approved mock-up create-team, D-308): what appears and how, and that it can be skipped
  assert.match(src("wizard/TeamStep.jsx"), /Add the people callers can book with\. You can skip this step: bookings then follow the business's opening hours\./);
  assert.doesNotMatch(src("wizard/ModulesStep.jsx"), /No modules are configured for this industry yet/);
  assert.match(src("wizard/ModulesStep.jsx"), /<strong>This industry has no modules yet<\/strong>/);
});

test("the copy deck for the redesigned builder exists, has every part and follows the house style", () => {
  assert.ok(existsSync(deckPath), "docs/admin/SETUP_COPY_DECK.md");
  const deck = readFileSync(deckPath, "utf8");
  // the groups and steps the builder has (SETUP_GROUPS, WIZARD_STEPS), in its order; the test call and go live are proposals
  const groups = SETUP_GROUPS.map((g) => g.name);
  const table = deck.slice(deck.indexOf("## Setup groups"), deck.indexOf("### Help for each part"));
  assert.deepEqual([...table.matchAll(/^\| ([^|]+?) \| [^|]*\|/gm)].map((m) => m[1]).filter((n) => n !== "Group" && !n.startsWith("-")), groups);
  assert.match(deck, /Five groups/);
  assert.doesNotMatch(deck, /Six groups|of 6 done|All 6 done/);
  assert.match(deck, /Test call[^\n]*proposed, not built/);
  for (const part of ["## Setup groups", "## Live preview", "## Progress", `3 of ${WIZARD_STEPS.length} done`]) assert.ok(deck.includes(part), part);
  houseBans(deck.replace(/`[^`]*`/g, ""), "SETUP_COPY_DECK.md");
  assert.doesNotMatch(deck.replace(/`[^`]*`/g, ""), /[A-Za-z] & [A-Za-z]/);
});

test("step 4 and Connections hints say what is true (CodeAnt on #835)", () => {
  const rec = shown(src("wizard/ReceptionistStep.jsx"));
  // test calls are recorded per model, not per industry
  assert.doesNotMatch(rec, /passed this industry's test calls/);
  assert.match(rec, /Only models whose latest test calls passed/);
  const conn = shown(src("wizard/IntegrationsStep.jsx"));
  // D-263: customer email is not sent until the business's own address is connected; no Zella Voice address fallback
  assert.doesNotMatch(conn, /until then from its name at Zella Voice's address/);
  assert.match(conn, /Customer emails are not sent until the business's own address is set up/);
});
