// Content review of the admin Businesses screens: the words on screen are true, plain and consistent
// (BIZ-5, NN-11, UX-10, UX-11, BRD-4, SEC-14). Each test pins the fixed wording and refuses the old one.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { callsTile, numberTile, planTile } from "../src/business/vitals.js";
import { languageError } from "../src/business/languagePlan.js";
import { PLAN_OPTIONS, planLabel, readList, legacyList, pageNeeds } from "../src/businessList.js";
import { RUNG_LABELS } from "../src/business/readiness.js";
import { NEEDS_YOU } from "../src/admin/needsYou.js";
import { identitySaveError } from "../src/admin/spaces/identity.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");
const edge = (f) => readFileSync(new URL(`../supabase/functions/owner-provision-business/${f}`, import.meta.url), "utf8");
// ui/ConfirmPopup.jsx: the business page's action confirm (it was business/ActionDialog.jsx before the pop-up system)
const SCREENS = ["BusinessDetails.jsx", "BusinessesPage.jsx", "businessList.js", "CreateBusinessWizard.jsx", "ui/ConfirmPopup.jsx",
  ...["ActivityTab.jsx", "AutomationsTab.jsx", "BillingTab.jsx", "CallsTab.jsx", "ConfigurationTab.jsx",
    "LanguagesCard.jsx", "ManageMenu.jsx", "NotesCard.jsx", "OverviewCards.jsx", "OverviewTab.jsx", "PeopleTab.jsx", "PhoneTab.jsx",
    "ReceptionistCards.jsx", "ReceptionistTab.jsx", "SupportTab.jsx", "goLiveReadiness.js", "journey.js", "languagePlan.js",
    "readiness.js", "vitals.js"].map((f) => `business/${f}`),
  ...["AutomationsStep.jsx", "BusinessStep.jsx", "IntegrationsStep.jsx", "OperationsStep.jsx", "OwnerStep.jsx", "ReceptionistStep.jsx",
    "ReviewStep.jsx", "TeamStep.jsx", "options.js", "setupData.js"].map((f) => `wizard/${f}`)];
// Text people read: the source with comments, hover tips (title="...") and regex tests taken out.
const shown = (code) => code.replace(/\/\*[\s\S]*?\*\//g, "").replace(/^\s*\/\/.*$/gm, "").replace(/\s\/\/ .*$/gm, "")
  .replace(/title="[^"]*"/g, "").replace(/\/[^/\n]+\/[gimsuy]*\.test\(/g, "");   // and regex literals that read an error

test("untrue claims: canceled data, recording, answering, suspended cards and automations", () => {
  const d = src("BusinessDetails.jsx");
  assert.doesNotMatch(d, /data is kept/, "a canceled business's data is deleted after 30 days (PRV-4)");
  assert.match(d, /its data is deleted 30 days after cancellation\./);
  assert.doesNotMatch(d, /restores exactly/);
  assert.doesNotMatch(d, /The owner is emailed a link/, "the email can fail");
  assert.match(d, /this page shows whether the email was sent/);

  const card = src("admin/spaces/IndustrySpaceCard.jsx");
  assert.doesNotMatch(card, /"Setting up"/, "a suspended business is not setting up");
  assert.match(card, /b\.live \? "Live" : "Not live"/);

  const ov = src("business/OverviewTab.jsx");
  assert.doesNotMatch(ov, /Answering calls/, "live is not the same as answering");
  assert.doesNotMatch(ov, /Calls recorded/);
  // the calls count is the stat card's, from callsTile (the real callCount, "Calls", never "recorded")
  assert.match(ov, /<StatCards tiles=\{live \? liveTiles\(data, calls30\) : setupTiles\(data\)\} \/>/);
  assert.match(src("business/vitals.js"), /export const liveTiles = \(data, calls30\) => \[calls30Tile\(data, calls30\)/);
  assert.doesNotMatch(src("business/CallsTab.jsx"), /recorded in all/);
  assert.equal(callsTile({ callCount: 4 }).label, "Calls");
  assert.equal(callsTile({}).label, "Calls");

  const wiz = src("wizard/AutomationsStep.jsx");
  assert.doesNotMatch(wiz, /Call back anyone whose call was missed/);
  assert.match(wiz, /unless the call was already handled or the business's contact rules say no/);
  assert.doesNotMatch(wiz, /Reach out to people you haven't heard from/);
  assert.match(wiz, /Only those who agreed to marketing messages get one\./);

  const auto = src("business/AutomationsTab.jsx");
  assert.match(auto, /Messages go out only while texting and email are switched on for Zella Voice\./);
  assert.doesNotMatch(auto, /starts sending again/);
});

test("internal words: no settings names, file names, update talk or tool names on the Businesses screens", () => {
  for (const f of SCREENS) {
    const text = shown(src(f));
    for (const bad of [/N8N_WEBHOOK_URL/, /VAPI_TELNYX/, /sql\/zella/, /database update/i, /Zella Voice update/, /through n8n/,
      /\(Vapi\)/, /server hasn't been updated/, /server's answer/]) {
      assert.doesNotMatch(text, bad, `${f}: ${bad}`);
    }
  }
  assert.equal(languageError({ message: "Could not find the function" }), "Languages aren't switched on yet. Ask the Zella Voice team.");
  assert.throws(() => readList({}), /^Error: Businesses didn't load\. Try again\.$/);
  assert.throws(() => legacyList({}, "", {}, 0), /^Error: Businesses didn't load\. Try again\.$/);
  assert.equal(NEEDS_YOU.billing_held.label, "Payments waiting for a person");
  assert.equal(NEEDS_YOU.dead_letter.label, "Automations that stopped after failing");
  assert.match(src("wizard/OwnerStep.jsx"), /title="Needs sql\/zella_onboarding\.sql"/, "the file name moves to the hover tip");
});

test("internal words: the edge function's messages to these screens are plain", () => {
  const index = edge("index.ts");
  assert.doesNotMatch(index, /reason: "n8n is not connected yet \(N8N_WEBHOOK_URL not set\)"/);
  assert.doesNotMatch(index, /reason: `n8n responded with/);
  assert.doesNotMatch(index, /reason: "n8n could not be reached"/);
  assert.doesNotMatch(index, /email\.reason = "ZELLA_LINK_SECRET/);
  assert.match(index, /reason: "Email sending isn't switched on yet\."/);
  // D-356: the purchase moved to _shared/telnyxNumbers.ts, shared by this function and signup-number-worker
  const shared = edge("../_shared/telnyxNumbers.ts");
  assert.match(edge("providers.ts"), /from "\.\.\/_shared\/telnyxNumbers\.ts"/);
  assert.match(shared, /not linked to the AI receptionist yet because the voice connection for Telnyx numbers isn't set up/);
  for (const f of [edge("providers.ts"), shared]) assert.doesNotMatch(f, /VAPI_TELNYX_CREDENTIAL_ID isn't set/);
  assert.doesNotMatch(edge("detail.ts"), /MEMBER_ADMIN_MISSING = "[^"]*sql\//);
  assert.doesNotMatch(edge("onboarding.ts"), /InputError\("[^"]*sql\//);
  assert.match(src("BusinessDetails.jsx"), /The owner wasn't emailed\. \$\{r\.emailError \? /);
});

test("raw server and provider text: never on screen, a plain sentence instead", () => {
  const d = src("BusinessDetails.jsx");
  assert.doesNotMatch(d, /Invitation not sent: /);
  // R6 (D-145): the resend words moved to one place, copy/inviteOutcome.js, which the page uses
  // D-187: through ownerResendNext, which words every answer with ownerResendOutcome (a held one opens the off pop-up)
  assert.match(d, /runAction\("invitation_resend", \(r\) => \{\s*const next = ownerResendNext\(r\);/);
  assert.match(src("copy/inviteOutcome.js"), /\{ notice: ownerResendOutcome\(r\) \}/);
  assert.match(src("copy/inviteOutcome.js"), /`The invitation wasn't emailed\. \$\{r\?\.invitationError \?\? "Try again\."\}`/);
  assert.match(src("CreateBusinessWizard.jsx"), /The invitation wasn't sent\. \{result\.invitationError\}/);
  assert.doesNotMatch(src("wizard/OwnerStep.jsx"), /\{invitation\.last_error\}/, "last_error can hold raw server text");
  assert.match(src("wizard/OwnerStep.jsx"), /The last invitation didn't go through\. Finishing setup sends it again\./);
  assert.doesNotMatch(src("wizard/OwnerStep.jsx"), /new Error\(error\.message/);
  assert.doesNotMatch(src("business/PeopleTab.jsx"), /\{i\.last_error \|\|/);
  assert.doesNotMatch(src("business/PhoneTab.jsx"), /\{i\.error_message \|\|/, "provider error text stays off screen");
  assert.doesNotMatch(src("wizard/ReceptionistStep.jsx"), /\$\{voice\.error\}/);
  assert.doesNotMatch(src("wizard/ReviewStep.jsx"), /: e\.message\)/);
  assert.doesNotMatch(src("business/NotesCard.jsx"), /\{list\.error \|\|/);

  const index = edge("index.ts");
  assert.doesNotMatch(index, /error: error\?\.message \?\?/, "the auth service's own text is not sent to the screen");
  assert.doesNotMatch(index, /last_error: `Seat not created: \$\{memberError\.message\}`/);
  assert.doesNotMatch(index, /last_error: problem\.message/);
  assert.doesNotMatch(edge("owner_invite.ts"), /was cancelled or accepted/, "US spelling");
});

test("IdentityEditor maps the database's code itself, so its own words show", () => {
  const editor = src("admin/spaces/IdentityEditor.jsx");
  assert.match(editor, /supabase\.rpc\("zella_admin_industry_identity_save"/);
  assert.match(editor, /setError\(identitySaveError\(e\)\)/);
  assert.doesNotMatch(editor, /String\(e\?\.message/);
  assert.match(identitySaveError({ message: "CONTRAST_TOO_LOW" }), /^The picture wasn't saved\. This industry's stored identity doesn't pass/);
  assert.match(identitySaveError({ message: "NOT_ALLOWED" }), /Only Zella Voice admins who can configure the platform/);
  assert.match(identitySaveError({ message: "NOT_FOUND" }), /This industry no longer exists\. Reload the page\.$/);
  assert.match(identitySaveError({ message: "INVALID_IDENTITY" }), /isn't valid/);
  for (const raw of ['relation "industries" does not exist', "Failed to fetch", "", undefined]) {
    assert.equal(identitySaveError(raw === undefined ? undefined : { message: raw }),
      "The picture wasn't saved. Try again, or contact Zella Voice support if it keeps happening.");
  }
});

test("errors and empty states say what happened, whether anything was saved and what to do next", () => {
  const index = edge("index.ts");
  for (const old of ["Unexpected server error", "Server configuration is incomplete", "Unable to load platform dashboard data",
    "Please sign in first", "The change could not be saved. Please try again."]) assert.ok(!index.includes(old), old);
  assert.match(index, /it isn't clear whether anything was saved\. Reload the page to check, then try again\./);
  assert.match(index, /"That didn't work\. Reload the page to see what was saved, then try again\."/);

  for (const f of ["business/OverviewCards.jsx", "business/ReceptionistCards.jsx"]) {
    assert.doesNotMatch(src(f), /The Zella Voice team can check why/, f);
    assert.match(src(f), /This didn't load\. Reload the page to try again\. If it keeps happening, check Platform operations\./, f);
  }
  assert.match(src("admin/spaces/HappeningNow.jsx"), /New businesses, go lives, suspensions, uploaded documents and answered calls show here/);
  assert.doesNotMatch(src("BusinessesPage.jsx"), /start building your platform/);
  assert.match(src("BusinessesPage.jsx"), /Each business you create shows here with its stage, plan and last call\./);
  const act = src("business/ActivityTab.jsx");
  assert.doesNotMatch(act, /Nobody has opened this business yet/, "admins open it all the time; what is recorded is support access");
  assert.match(act, /No support access recorded\./);
  assert.doesNotMatch(act, /Try again later/);
});

test("one label per state, US spelling", () => {
  assert.equal(PLAN_OPTIONS.find(([k]) => k === "none")[1], "No plan");
  assert.equal(planLabel(null), "No plan");
  assert.equal(planTile({}).value, "Not available");
  assert.equal(numberTile({}).value, "Not available");
  assert.match((src("wizard/options.js") + src("wizard/receptionistOptions.js")), /\["integrations_verified", "Connections verified"\]/);
  assert.equal(RUNG_LABELS.integrations_verified, "connections verified");
  const wiz = src("CreateBusinessWizard.jsx");
  // D-168 (owner, 5 Dec 2026): a button that sends something again says Send again, in both apps
  assert.doesNotMatch(wiz, /Retry invitation|Resend invitation/, "the action is Send again everywhere");
  assert.match(wiz, /"Send again"/);
  assert.doesNotMatch(wiz, /this client/);
  assert.doesNotMatch(src("wizard/setupData.js"), /Use Retry below|planStatus\.error/);
  assert.match(src("BusinessesPage.jsx"), /\} With a problem/);
  assert.doesNotMatch(src("BusinessesPage.jsx"), /Has a problem/);
  assert.equal(pageNeeds({ withProblems: 1 })[0].label, "With a problem");
  assert.match((src("wizard/options.js") + src("wizard/receptionistOptions.js")), /"AI receptionist doesn't know the answer"/);
  assert.doesNotMatch(src("wizard/OperationsStep.jsx"), /The AI (repeats|won't)/);
  assert.match(src("wizard/BusinessStep.jsx"), /label="Time zone"/);
  assert.doesNotMatch(src("wizard/IntegrationsStep.jsx"), /Enquir/);
  assert.match(edge("member_support.ts"), /"Choose Deactivate or Reactivate\."/);
});

test("internal ids and keys stay off screen; wording follows the house style", () => {
  const cards = src("business/ReceptionistCards.jsx");
  assert.doesNotMatch(cards, /`Configuration \$\{/, "a configuration hash is an internal id");
  assert.match(cards, /st\.current_config_hash \? "Ready" : "Not ready yet"/);
  assert.doesNotMatch(src("wizard/setupData.js"), /calendar \$\{setup\.integrations\.calendar\}/, "the stored key is not a word");
  const wiz = src("CreateBusinessWizard.jsx");
  for (const s of ["Save and exit", '"Save and finish"', '"Finish and send invitation"', '"Create draft and continue"', '"Save and continue"']) assert.ok(wiz.includes(s), s);
  assert.doesNotMatch(wiz, /Save & |Finish & |explicitly/);
  assert.doesNotMatch(src("wizard/TeamStep.jsx"), /explicitly/);
  assert.match(src("wizard/AutomationsStep.jsx"), /title: "No show follow up"/);
  assert.match(src("wizard/AutomationsStep.jsx"), /title: "Confirmation and check in"/);
  // step 4 rebuilt to the approved mock-up (layout C, 16 Dec 2026): Identity and voice on the page, the voice keeps its carousel
  assert.match(src("wizard/ReceptionistStep.jsx"), /<Field label="Name" htmlFor="rec-name" hint="Callers hear it in the greeting\.">/);
  assert.match(src("wizard/BusinessStep.jsx"), /label="ZIP code"/);
  // the sign in use moved from the label into the row's hint (step 2, owner, 14 Dec 2026)
  assert.match(src("wizard/OwnerStep.jsx"), /label="Owner email"[^>]*"They sign in with this; the invitation goes here"/);
  assert.doesNotMatch(src("business/PeopleTab.jsx"), /Reset two step"|Reset two step</);
  assert.doesNotMatch(src("wizard/ReviewStep.jsx"), /phone number and AI receptionist are connected/);
  assert.doesNotMatch(src("business/goLiveReadiness.js") + src("business/readiness.js"), /Switched on features/);
});

// Lead review of the content fixes: an invitation that failed for any reason doesn't blame the address alone
test("a failed invitation email says it wasn't sent and what to check, not only the address", () => {
  const fn = readFileSync(new URL("../supabase/functions/owner-provision-business/index.ts", import.meta.url), "utf8");
  assert.match(fn, /return \{ error: "The invitation email wasn't sent\. Check the owner's email address and try again\. If it still fails, check Platform operations\." \};/);
});

test("the edge function's catch-all error is true for reads and writes alike", () => {
  const fn = readFileSync(new URL("../supabase/functions/owner-provision-business/index.ts", import.meta.url), "utf8");
  assert.doesNotMatch(fn, /return respond\(\{ error: "The change wasn't saved\. Try again\." \}, 500\);/);
  assert.match(fn, /return respond\(\{ error: "That didn't work\. Reload the page to see what was saved, then try again\." \}, 500\);/);
});
