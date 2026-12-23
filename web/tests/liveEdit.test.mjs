// A live business edits each AI receptionist section on its own business page (owner, 16 Dec 2026, layout B: the tab
// turns into the section's form). Before it goes live, Edit in setup opens the setup step as before.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { LIVE_SECTIONS, liveEditOpen, savedWords, sectionChanged, sectionProblem, toggleDay, withSection } from "../src/business/liveEdit.js";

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
  assert.match(form, /receptionistBody\(businessId, now, latest\.receptionist\.voiceId\)/);
  assert.match(form, /operationsBody\(businessId, now, loaded\.config\)/);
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
  assert.match(src("business/LiveSectionEdit.jsx"), /const check = sectionProblem\(section, draft, loaded\.config\);/);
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

// CodeAnt on #857: clearing a required service area in About and hours is refused, as setup refuses it; another
// required detail this form doesn't show never blocks it
test("About and hours refuses an empty required area, and only that detail", () => {
  const hours = { mon: { closed: false, open: "09:00", close: "17:00" }, tue: { closed: true }, wed: { closed: true }, thu: { closed: true }, fri: { closed: true }, sat: { closed: true }, sun: { closed: true } };
  const config = { details: [{ key: "service_area", label: "Service area", required: true }, { key: "license", label: "License number", required: true }] };
  assert.equal(sectionProblem("about", { hours, details: { service_area: " " } }, config), "Fill in: Service area.");
  assert.equal(sectionProblem("about", { hours, details: { service_area: "Austin" } }, config), "");
  assert.equal(sectionProblem("about", { hours, details: { service_area: "" } }, { details: [{ key: "service_area", label: "Service area", required: false }] }), "");
  assert.match(src("business/LiveSectionEdit.jsx"), /const check = sectionProblem\(section, draft, loaded\.config\);/);
});

// CodeAnt on #857: the save re-reads the step and sends this section's fields on top of what is saved now, so a change
// another admin saved meanwhile to another section of the same step is kept
test("the save puts only this section's fields on the step as saved now", () => {
  const fresh = { name: "Bea", greeting: "Hello", personality: "calm", instructions: "", faqs: [{ question: "New", answer: "Yes" }], policies: { refunds: "No" } };
  const draft = { name: "Ava", greeting: "Hi", personality: "friendly", instructions: "x", faqs: [], policies: { refunds: "Old" } };
  assert.deepEqual(withSection("policies", fresh, draft), { ...fresh, policies: { refunds: "Old" } });
  assert.deepEqual(withSection("identity", fresh, draft), { ...fresh, name: "Ava", greeting: "Hi", personality: "friendly", instructions: "x" });
  const form = src("business/LiveSectionEdit.jsx");
  assert.match(form, /latest = fromServer\(await callOwnerFunction\("setup_load", \{ businessId \}\), loaded\.industries\);/);
  assert.match(form, /const now = withSection\(section, latest\[part\.step\], draft, loaded\.config\);/);
  assert.match(form, /couldn't be read, so nothing was saved\./);
  assert.match(form, /receptionistBody\(businessId, now, latest\.receptionist\.voiceId\)/);
});

// CodeAnt on #857: after a save whose live update wasn't confirmed, the words say to save it again, so the same section
// opens with Save changes on even without a change
test("after an unconfirmed live update the section can be saved again unchanged", () => {
  const tab = src("business/ReceptionistTab.jsx");
  // kept per section until that section's save is confirmed, whatever is opened or left in between (CodeAnt on #857)
  assert.match(tab, /<LiveSectionEdit section=\{editing\} resave=\{unconfirmed\.includes\(editing\)\}/);
  assert.match(tab, /setUnconfirmed\(\(list\) => \[\.\.\.list\.filter\(\(s\) => s !== section\), \.\.\.\(liveSyncWarning \? \[section\] : \[\]\)\]\)/);
  assert.doesNotMatch(tab, /setResave/);
  assert.match(src("business/LiveSectionEdit.jsx"), /disabled=\{!draft \|\| saving \|\| !\(changed \|\| resave \|\| pendingLive\)\}/);
});

// CodeAnt on #857: About and hours edits one industry detail (the area), so only that detail goes on the details saved now
test("About and hours puts only its area detail on the details saved now", () => {
  const config = { details: [{ key: "service_area", label: "Service area" }, { key: "license", label: "License number" }] };
  const fresh = { about: "Old", hours: {}, details: { service_area: "Austin", license: "NEW-2" }, services: [{ name: "Drain" }] };
  const draft = { about: "New", hours: { mon: {} }, details: { service_area: "Dallas", license: "OLD-1" }, services: [] };
  assert.deepEqual(withSection("about", fresh, draft, config),
    { about: "New", hours: { mon: {} }, details: { service_area: "Dallas", license: "NEW-2" }, services: [{ name: "Drain" }] });
  // an industry without an area question keeps the details as saved now
  assert.deepEqual(withSection("about", fresh, draft, { details: [] }).details, fresh.details);
  assert.match(src("business/LiveSectionEdit.jsx"), /const now = withSection\(section, latest\[part\.step\], draft, loaded\.config\);/);
});

// CodeAnt on #857: the server's own record of a receptionist update not confirmed yet (setup_data.live_sync_pending)
// also turns Save on, so it survives leaving the tab or reloading the page
test("a step whose live update the server still has pending can be saved again unchanged", () => {
  const form = src("business/LiveSectionEdit.jsx");
  assert.match(form, /const pendingLive = Boolean\(loaded\?\.setup\?\.liveSyncPending\?\.\[part\.step\]\);/);
  assert.match(form, /disabled=\{!draft \|\| saving \|\| !\(changed \|\| resave \|\| pendingLive\)\}/);
});

// CodeAnt on #857: focus follows a row added or removed: into the new row's first field, or to the row that took the
// removed one's place (else the one before it, else Add)
test("adding or removing a row moves focus to the right place", () => {
  const form = src("business/LiveSectionEdit.jsx");
  assert.match(form, /const focusAfter = useRef\(null\);/);
  assert.match(form, /focusAfter\.current = items\.length;/, "added: the new row");
  assert.match(form, /focusAfter\.current = Math\.min\(i, items\.length - 2\);/, "removed: the row now in its place, or the one before");
  assert.match(form, /\(at >= 0 \? box\.current\?\.querySelector\(`#le-\$\{fields\[0\]\[0\]\}-\$\{at\}`\) : null\) \?\? addRef\.current/);
});

// CodeAnt on #857: a failed check or save moves focus to its message, so a screen reader and the keyboard land on it
test("a failed check or save puts focus on its message", () => {
  const form = src("business/LiveSectionEdit.jsx");
  assert.match(form, /useEffect\(\(\) => \{ if \(problem\) problemRef\.current\?\.focus\(\); \}, \[problem\]\);/);
  assert.match(form, /<Alert ref=\{problemRef\} tabIndex=\{-1\} variant="destructive" role="alert"/);
});

// CodeAnt on #857 (LiveSectionEdit.jsx:120): a day's later ranges are edited as setup's day rows edit them: each with
// its own opening and closing time and a remove control, and Add a break up to three ranges (onboarding.ts)
test("a day's later ranges have their own time selects and a remove control", () => {
  const form = src("business/LiveSectionEdit.jsx");
  assert.doesNotMatch(form, /then \{h\.extra\.map/);
  assert.match(form, /<TimeSelect label=\{`\$\{label\} opens after the break`\} value=\{r\.open\} onChange=\{\(v\) => setExtra\(day, i, \{ open: v \}\)\} \/>/);
  assert.match(form, /<TimeSelect label=\{`\$\{label\} closes after the break`\} value=\{r\.close\} onChange=\{\(v\) => setExtra\(day, i, \{ close: v \}\)\} \/>/);
  assert.match(form, /aria-label=\{`Remove this \$\{label\} break`\}/);
  assert.match(form, /\(h\.extra \?\? \[\]\)\.length \+ 1 < MAX_RANGES && h\.open && h\.close/);
  assert.doesNotMatch(form, /is kept as it is/);
});
