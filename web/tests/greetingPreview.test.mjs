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
  assert.match(s, /\{callerGreeting \?\? "The greeting can't be shown right now\. It is still used on calls\."\}/);
  assert.match(src("wizard/setupData.js"), /setup\.callerGreeting = typeof data\.callerGreeting === "string" \? data\.callerGreeting : null;/);
});

test("setup_load reads the greeting from the database", () => {
  const edge = readFileSync(new URL("../supabase/functions/owner-provision-business/index.ts", import.meta.url), "utf8");
  assert.match(edge, /callerGreeting: await callerGreeting\(admin, businessId, typeof config\?\.voice_config\?\.greeting === "string" \? config\.voice_config\.greeting : ""\),/);
});
