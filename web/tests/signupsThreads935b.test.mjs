// CodeAnt on PR 935 at b9c69d94b (threads 5006434663, 5006438713, 5006438725): a team plan change keeps the add-ons the
// business chose (and names any the new plan doesn't offer, asking before it drops them), the Approved tab folds its
// columns on a phone like the other tabs, and the compact chat history can be scrolled from the keyboard.
// Pure and source checks: nothing calls a server.
//   cd web && node --test tests/signupsThreads935b.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { addonCodesOf, addonNames, planSaveData } from "../src/admin/signups/drafts.js";

const STEPS = readFileSync(new URL("../src/admin/signups/SignupSteps.jsx", import.meta.url), "utf8");
const PAGE = readFileSync(new URL("../src/admin/signups/SignupPage.jsx", import.meta.url), "utf8");
const LIST = readFileSync(new URL("../src/admin/signups/SignupsPage.jsx", import.meta.url), "utf8");
const CHAT = readFileSync(new URL("../src/admin/supportChat/LiveChat.jsx", import.meta.url), "utf8");

test("5006434663: a team plan save sends the business's add-ons, never an empty list", () => {
  const draft = { plan: { tier: "nova", interval: "monthly", addons: ["call_recording", "spanish"] } };
  assert.deepEqual(planSaveData(draft, "nova", "yearly"), { tier: "nova", interval: "yearly", addons: ["call_recording", "spanish"] });
  assert.deepEqual(planSaveData({ plan: null }, "core", "monthly"), { tier: "core", interval: "monthly", addons: [] });
  // after the team agrees, only the add-ons the new plan doesn't offer are dropped
  assert.deepEqual(planSaveData(draft, "core", "monthly", ["spanish"]).addons, ["call_recording"]);
  assert.doesNotMatch(STEPS, /addons: \[\] \}\)/);
  assert.match(STEPS, /planSaveData\(draft, tier, billing/);
});

test("5006434663: an add-on the new plan doesn't offer is named, in words, before it is dropped", () => {
  const e = new Error("ADDON_NOT_OFFERED: call_recording, spanish");
  assert.deepEqual(addonCodesOf(e), ["call_recording", "spanish"]);
  assert.deepEqual(addonCodesOf(new Error("NOT_FOUND")), []);
  assert.equal(addonNames(["call_recording", "spanish"], { call_recording: "Call recording", spanish: "Spanish calls" }), "Call recording and Spanish calls");
  // a code the price list can't name is never shown raw
  assert.equal(addonNames(["mystery_code"], {}), "an add-on");
  assert.match(PAGE, /codeOf\(e\) === "ADDON_NOT_OFFERED"/);
  assert.match(STEPS, /Remove and save/);
});

test("5006438713: the Approved tab folds its columns under the name on a phone", () => {
  const approved = LIST.slice(LIST.indexOf("if (approvedTab) {"), LIST.indexOf("if (approvedTab) {") + 2600);
  assert.match(LIST, /<TableHead className="tw:hidden tw:md:table-cell">Industry and plan<\/TableHead><TableHead className="tw:hidden tw:md:table-cell">Approved<\/TableHead>/);
  assert.match(approved, /<small className="tw:mt-1 tw:block tw:text-sm tw:text-muted-foreground tw:md:hidden">/);
  assert.match(approved, /<TableCell className="tw:hidden tw:whitespace-normal tw:md:table-cell">\{about\}<\/TableCell>/);
});

test("5006438725: the compact chat history is focusable and named, so a keyboard can scroll it", () => {
  assert.match(CHAT, /<CardContent ref=\{box\} tabIndex=\{0\} role="log" aria-label="Chat history"/);
});
