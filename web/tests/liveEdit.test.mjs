// A live business edits each AI receptionist section on its own business page (owner, 16 Dec 2026, layout B: the tab
// turns into the section's form). Before it goes live, Edit in setup opens the setup step as before.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { LIVE_SECTIONS, liveEditOpen, savedWords, sectionChanged } from "../src/business/liveEdit.js";

const src = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), "utf8");

test("each section saves through its own setup step", () => {
  assert.deepEqual(Object.fromEntries(Object.entries(LIVE_SECTIONS).map(([k, v]) => [k, v.step])),
    { identity: "receptionist", about: "operations", services: "operations", faqs: "receptionist", policies: "receptionist", rules: "receptionist" });
});

test("only a live business, not canceled, with businesses.manage, edits here", () => {
  const ok = { live: true, canManage: true, isCancelled: false, setupDone: true };
  assert.equal(liveEditOpen(ok), true);
  for (const k of ["live", "canManage", "setupDone"]) assert.equal(liveEditOpen({ ...ok, [k]: false }), false, k);
  assert.equal(liveEditOpen({ ...ok, isCancelled: true }), false);
  // a suspended business is edited in setup, never live (review nit on #857)
  assert.equal(liveEditOpen({ ...ok, suspended: true }), false);
  assert.match(readFileSync(new URL("../src/business/ReceptionistTab.jsx", import.meta.url), "utf8"), /suspended: Boolean\(b\?\.suspended_at\)/);
});

test("Save changes waits for a change to the section's own fields", () => {
  const saved = { name: "Ava", greeting: "Hi", personality: "friendly", instructions: "", faqs: [] };
  assert.equal(sectionChanged("identity", saved, { ...saved }), false);
  assert.equal(sectionChanged("identity", saved, { ...saved, name: "Bea" }), true);
  assert.equal(sectionChanged("identity", saved, { ...saved, faqs: [{ question: "Q", answer: "A" }] }), false, "another section's field");
  assert.equal(sectionChanged("faqs", saved, { ...saved, faqs: [{ question: "Q", answer: "A" }] }), true);
});

test("after a save the tab says it reaches the next call, or that the live update isn't confirmed", () => {
  assert.equal(savedWords("faqs", false), "FAQs saved. The next call uses it. Recorded in Activity.");
  assert.match(savedWords("services", true, (k) => (k === "services" ? "Treatments" : k)), /^Treatments saved and recorded in Activity, but the live AI receptionist hasn't confirmed it yet\./);
});

test("the tab opens the section's own form for a live business, and keeps Edit in setup before it", () => {
  const tab = src("business/ReceptionistTab.jsx");
  assert.doesNotMatch(tab, /action=\{edit\(/);
  for (const s of Object.keys(LIVE_SECTIONS)) assert.match(tab, new RegExp(`editButton\\("${s}", "${LIVE_SECTIONS[s].step}"\\)`));
  assert.match(tab, /: edit\(step, "Edit in setup", true\)/);
  assert.match(tab, /<LiveSectionEdit section=\{editing\}/);
});

test("the form reads what is saved now, and saves through setup's own saves and words", () => {
  const form = src("business/LiveSectionEdit.jsx");
  assert.match(form, /callOwnerFunction\("setup_load", \{ businessId \}\)/);
  assert.match(form, /callOwnerFunction\(`setup_save_\$\{part\.step\}`, body\)/);
  assert.match(form, /receptionistBody\(businessId, draft, loaded\.setup\.receptionist\.voiceId\)/);
  assert.match(form, /operationsBody\(businessId, draft, loaded\.config\)/);
  // hours and services never save without the industry's own questions (they would drop its details)
  assert.match(form, /if \(part\.step === "operations" && !slug\) throw/);
  assert.match(form, /saveProblem\(friendlyError\(err\), \{ unconfirmed: !refusedAnswer\(err\) \}\)/);
  assert.match(form, /This business is live\./);
  assert.doesNotMatch(form, /wiz-|owner-field/);
});

// CodeAnt on #857: while a save is on its way the form can't be changed, so nothing typed after the save was built is
// lost when the form closes
test("the form's fields are locked while a save is on its way", () => {
  const form = src("business/LiveSectionEdit.jsx");
  assert.match(form, /<fieldset disabled=\{saving\}[^>]*>\s*<SectionFields /);
  assert.match(form, /const set = \(patch\) => \{ if \(savingRef\.current\) return;/);
});
