// The web CRM by plan (REQ-MOB-01a, D-307): the web client follows the server's answer (zella_web_crm). The server's
// own rule is tested in tests/web_crm_gate/run.sh.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { APP_ONLY_WORDS, WEB_CRM_NOT_IN_PLAN, readWebCrm, webCrmAccess } from "../src/lib/webCrm.js";
import { ERROR_WORDS, errorWords } from "../src/onboarding/steps.js";

const yes = { web_crm: true, plan_allows: true, source: "plan", plan: "nova", code: null };
const no = { web_crm: false, plan_allows: false, source: "plan", plan: "core", code: WEB_CRM_NOT_IN_PLAN };

test("the server's yes opens the web CRM; its no is app only", () => {
  assert.equal(webCrmAccess({ data: yes, error: null }), "open");
  assert.equal(webCrmAccess({ data: { ...yes, source: "no_plan", plan: null } }), "open");
  assert.equal(webCrmAccess({ data: { ...no, web_crm: true, source: "admin", code: null } }), "open");
  assert.equal(webCrmAccess({ data: no, error: null }), "app_only");
});

test("an answer it can't read never opens the web CRM", () => {
  for (const data of [null, undefined, {}, { web_crm: "true" }, { web_crm: 1 }, [], "yes"]) {
    assert.equal(webCrmAccess({ data, error: null }), "error", JSON.stringify(data));
  }
  assert.equal(webCrmAccess(null), "error");
  assert.equal(webCrmAccess({ data: yes, error: { code: "P0001", message: "NOT_ALLOWED" } }), "refused");
  assert.equal(webCrmAccess({ data: null, error: { message: "Failed to fetch" } }), "error");
});

// CodeAnt on #960: only an answer that couldn't be had may keep a workspace open; a clear no never does
test("a refusal is told apart from an answer that couldn't be had", async () => {
  for (const [error, status] of [[{ code: "P0001", message: "NOT_ALLOWED" }, 400], [{ code: "42501", message: "MFA_REQUIRED" }, 403], [{ code: "PGRST303", message: "JWT expired" }, 401], [{ message: "x" }, 403]]) {
    assert.equal(webCrmAccess({ data: null, error, status }), "refused", JSON.stringify([error, status]));
    assert.equal(await readWebCrm({ rpc: async () => ({ data: null, error, status }) }, "b1"), "refused");
  }
  for (const [error, status] of [[{ code: "", message: "TypeError: Failed to fetch" }, 0], [{ message: "x" }, 503], [{ code: "57014", message: "x" }, 500], [{ message: "x" }, 429], [{ message: "x" }, 408]]) {
    assert.equal(webCrmAccess({ data: null, error, status }), "error", JSON.stringify([error, status]));
  }
  const app = readFileSync(new URL("../src/BusinessApp.jsx", import.meta.url), "utf8");
  assert.match(app, /access === "error" && held\.id === workspace\.id/, "only the unknown one keeps what is open");
  assert.match(app, /access === "refused" \? "This sign in can.t open the business/);
});

test("before the server function is applied, nothing is decided and the web CRM opens as before", () => {
  assert.equal(webCrmAccess({ data: null, error: { code: "PGRST202", message: "Could not find the function public.zella_web_crm" } }), "not_built");
  assert.equal(webCrmAccess({ data: null, error: { code: "42883", message: "function public.zella_web_crm(uuid) does not exist" } }), "not_built");
});

test("readWebCrm asks zella_web_crm for the business and never throws", async () => {
  const calls = [];
  const client = { rpc: async (name, args) => { calls.push([name, args]); return { data: no, error: null }; } };
  assert.equal(await readWebCrm(client, "b1"), "app_only");
  assert.deepEqual(calls, [["zella_web_crm", { p_business_id: "b1" }]]);
  assert.equal(await readWebCrm({ rpc: async () => { throw new Error("Failed to fetch"); } }, "b1"), "error");
});

test("the stable code is worded, with Zella Voice in full and no dashes", () => {
  assert.equal(errorWords({ code: "P0001", message: WEB_CRM_NOT_IN_PLAN }), ERROR_WORDS[WEB_CRM_NOT_IN_PLAN]);
  for (const words of [ERROR_WORDS[WEB_CRM_NOT_IN_PLAN], ...Object.values(APP_ONLY_WORDS)]) {
    assert.doesNotMatch(words, /[—–]|[A-Za-z]-[A-Za-z]| - /, words);
    assert.doesNotMatch(words, /\bZella\b(?! Voice)/, words);
  }
  // owner, 15 Dec 2026: until the app is published, Core owners are told it is coming and that they will be emailed
  assert.equal(APP_ONLY_WORDS.download, "The Zella Voice app is coming soon. We'll email you as soon as it's ready.");
  assert.doesNotMatch(Object.values(APP_ONLY_WORDS).join(" "), /App Store|Google Play|Download/, "nothing sends them to a store yet");
});

test("setup sends an app only owner to the app words and everyone else to /app; the CRM waits for the server", () => {
  const done = readFileSync(new URL("../src/onboarding/FinishScreens.jsx", import.meta.url), "utf8");
  assert.match(done, /await api\.webCrm\(state\.business_id\) === "app_only"\) \{ setAppOnly\(true\); return; \}\s*window\.location\.assign\(`\/app\?business=/);
  const app = readFileSync(new URL("../src/BusinessApp.jsx", import.meta.url), "utf8");
  assert.match(app, /<WebCrmGate workspace=\{workspace\}/);
  assert.match(app, /if \(access === "open" \|\| access === "not_built"\) return children;/);
});

// CodeAnt (16 Dec 2026): when the answer replaces what was on screen, focus moves to the new heading, so keyboard and
// screen reader users hear the refusal instead of being left on a control that is gone.
test("the app only words take focus when they replace the CRM or the Open my CRM button", () => {
  const app = readFileSync(new URL("../src/BusinessApp.jsx", import.meta.url), "utf8");
  const gate = app.slice(app.indexOf("function WebCrmGate"), app.indexOf("function", app.indexOf("function WebCrmGate") + 10));
  assert.match(gate, /<h1 ref=\{heading\} tabIndex=\{-1\}>/);
  assert.match(gate, /useEffect\(\(\) => \{ if \(access !== "loading"\) heading\.current\?\.focus\(\); \}, \[access\]\);/);
  const done = readFileSync(new URL("../src/onboarding/FinishScreens.jsx", import.meta.url), "utf8");
  assert.match(done, /<h2 id="zob-apponly" ref=\{appOnlyHeading\} tabIndex=\{-1\}>/);
  assert.match(done, /useEffect\(\(\) => \{ if \(appOnly\) appOnlyHeading\.current\?\.focus\(\); \}, \[appOnly\]\);/);
});

// the plan step is the kit's Pricing Table 4 since #848: the line is in the chosen plan's card, in the kit's classes
test("the plan card's web CRM line wraps on a narrow card instead of running into the next one", () => {
  const cards = readFileSync(new URL("../src/plan/PlanCards.jsx", import.meta.url), "utf8");
  const fn = cards.slice(cards.indexOf("function WebCrm("), cards.indexOf("\n}\n", cards.indexOf("function WebCrm(")));
  assert.match(fn, /const l = webCrmLine\(tier\);/);
  assert.doesNotMatch(fn, /nowrap/);
  assert.match(fn, /<span className="tw:min-w-0 tw:\[overflow-wrap:anywhere\]">\{l\.text\}<\/span>/);
  assert.match(cards, /<WebCrm tier=\{tier\} \/>/);
});

test("tiers.js says the web CRM line is the plan card's words only, and who enforces what", () => {
  const tiers = readFileSync(new URL("../src/lib/tiers.js", import.meta.url), "utf8");
  assert.doesNotMatch(tiers, /the server decides access/);
  assert.match(tiers, /not yet enforced on the server/);
});
