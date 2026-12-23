// Step 4: the greeting preview is the call path's own greeting (zella_call_greeting, read by setup_load as
// callerGreeting), so the screen and what callers hear can't drift apart (CodeAnt 4920301762 on #831). No copy of the
// opening is kept in the web app.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, existsSync } from "node:fs";

const src = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), "utf8");

test("the screen keeps no copy of the opening", () => {
  assert.doesNotMatch(src("wizard/ReceptionistStep.jsx"), /openingPreview/);
  assert.ok(!existsSync(new URL("../src/wizard/receptionistRows.js", import.meta.url)) || !/export function openingPreview/.test(src("wizard/receptionistRows.js")));
});

test("the greeting row shows what callers hear now, from the server, and says when it can't", () => {
  const s = src("wizard/ReceptionistStep.jsx");
  assert.match(s, /Callers hear now/);
  assert.match(s, /callerGreeting \?\? "The greeting can't be shown right now\. It is still used on calls\."\}/);
  assert.match(src("wizard/setupData.js"), /setup\.callerGreeting = typeof data\.callerGreeting === "string" \? data\.callerGreeting : null;/);
});

test("setup_load reads the greeting from the database", () => {
  const edge = readFileSync(new URL("../supabase/functions/owner-provision-business/index.ts", import.meta.url), "utf8");
  assert.match(edge, /callerGreeting: await callerGreeting\(admin, businessId, typeof config\?\.voice_config\?\.greeting === "string" \? config\.voice_config\.greeting : ""\),/);
});

// CodeAnt on #837: after the step saves a new greeting, the old words were still shown as what callers hear now. After a
// receptionist save the screen says the new one applies from the next call, and reads it again from the server; the old
// text is never shown meanwhile, and the read never counts as an unsaved change
test("after a receptionist save the old greeting is never shown as current", async () => {
  const w = src("CreateBusinessWizard.jsx");
  const save = w.slice(w.indexOf("async function saveCurrentStep"));
  const branch = save.slice(save.indexOf('if (key === "receptionist") {'), save.indexOf('if (key === "integrations") {'));
  assert.match(branch, /setGreetingStale\(true\);\s*refreshGreeting\(businessId\);/);
  assert.match(w, /callOwnerFunction\("setup_load", \{ businessId: id \}\)\.then\(\(d\) => \{[^}]*setSetup\(\(s\) => \(\{ \.\.\.s, callerGreeting: typeof d\?\.callerGreeting === "string" \? d\.callerGreeting : null \}\)\);\s*setGreetingStale\(false\);/);
  assert.match(w, /<ReceptionistStep [^>]*greetingStale=\{greetingStale\}/);
  const s = src("wizard/ReceptionistStep.jsx");
  assert.match(s, /\{greetingStale \? "Saved\. Callers hear the new greeting from the next call\." : callerGreeting \?\? "The greeting can't be shown right now\. It is still used on calls\."\}/);
  const { hasUnsavedChanges } = await import("../src/wizardProgress.js");
  assert.equal(hasUnsavedChanges({ a: 1, callerGreeting: "new" }, { a: 1, callerGreeting: "old" }), false);
  assert.equal(hasUnsavedChanges({ a: 2, callerGreeting: "old" }, { a: 1, callerGreeting: "old" }), true);
});

// CodeAnt on #837 (CreateBusinessWizard.css ~1097): the FAQs and policies summary hides the native marker, so it shows
// its own sign that turns when open
// Since layout C (owner approved mock-up create-receptionist, 16 Dec 2026) FAQs and policies is a summary row with Edit,
// opening a side panel, so the step has no closed box; the sign stays for the other steps that use .wiz-more
test("the FAQs and policies summary shows a sign that turns when open", () => {
  const s = src("wizard/ReceptionistStep.jsx");
  assert.match(s, /\["knowledge", "FAQs and policies", /);
  assert.match(s, /onClick=\{\(\) => edit\(key\)\} aria-label=\{`Edit \$\{title\.toLowerCase\(\)\}`\}>Edit<\/Button>/);
  const css = src("CreateBusinessWizard.css");
  assert.match(css, /\.wiz-more > summary \{ list-style: none; \}/);
  assert.match(css, /\.wiz-more\[open\] > summary \.wiz-more-sign \{ transform: rotate\(180deg\); \}/);
});
