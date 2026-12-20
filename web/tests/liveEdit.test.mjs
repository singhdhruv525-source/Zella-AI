// A live business edits each AI receptionist section on its own business page (owner, 16 Dec 2026, layout B: the tab
// turns into the section's form). Before it goes live, Edit in setup opens the setup step as before.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { LIVE_SECTIONS, liveEditOpen, savedWords, sectionChanged, sectionProblem, toggleDay } from "../src/business/liveEdit.js";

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

// CodeAnt on #857: switching a day off and on again keeps its later opening after a break (its extra ranges)
test("a day switched off and on again keeps its times and its later ranges", () => {
  const day = { closed: false, open: "08:00", close: "12:00", extra: [{ open: "13:00", close: "17:00" }] };
  const off = toggleDay(day, false);
  assert.equal(off.closed, true);
  assert.deepEqual(toggleDay(off, true), day);
  // a day that was closed opens at the usual default times
  assert.deepEqual(toggleDay({ closed: true, open: "", close: "" }, true), { closed: false, open: "09:00", close: "17:00" });
  assert.match(src("business/LiveSectionEdit.jsx"), /onCheckedChange=\{\(on\) => setDay\(day, toggleDay\(h, on\)\)\}/);
});

// CodeAnt on #857: a section checks only the fields it shows, so a saved value another section owns can't block its save
test("a section's save is checked only on its own fields", () => {
  const draft = { name: "Ava", faqs: [{ question: "Open Sundays?", answer: "" }], escalation: { transferTo: { phone: "?555" } }, policies: {} };
  assert.equal(sectionProblem("policies", draft), "");
  assert.equal(sectionProblem("identity", draft), "");
  assert.match(sectionProblem("faqs", draft), /Answer every FAQ/);
  assert.match(sectionProblem("rules", draft), /^Transfer phone number: /);
  assert.match(sectionProblem("identity", { ...draft, name: "x".repeat(81) }), /up to 80 characters/);
  assert.equal(sectionProblem("services", draft), "");
  assert.match(src("business/LiveSectionEdit.jsx"), /const check = sectionProblem\(section, draft\);/);
});

// CodeAnt on #857: Back and Cancel ask before unsaved changes are thrown away
test("leaving the form with unsaved changes asks first", () => {
  const form = src("business/LiveSectionEdit.jsx");
  assert.match(form, /const leave = \(\) => \(changed \? setAsking\(true\) : onClose\(\)\);/);
  assert.equal((form.match(/onClick=\{leave\}/g) ?? []).length, 2, "Back and Cancel");
  assert.equal((form.match(/onClick=\{onClose\}/g) ?? []).length, 1, "only Discard changes closes without asking");
  assert.match(form, /<AlertDialogAction variant="destructive" onClick=\{onClose\}>Discard changes<\/AlertDialogAction>/);
});

// CodeAnt on #857: when the form closes, focus goes to the saved line, or back to the Edit button that opened it
test("closing the form puts focus back where the person was", () => {
  const tab = src("business/ReceptionistTab.jsx");
  assert.match(tab, /data-live-edit=\{section\}/);
  assert.match(tab, /savedRef\.current\?\.focus\(\{ preventScroll: true \}\)/);
  assert.match(tab, /querySelector\(`\[data-live-edit="\$\{opened\.current\}"\]`\)\?\.focus\(\)/);
  assert.match(tab, /<div ref=\{savedRef\} tabIndex=\{-1\}/);
});
