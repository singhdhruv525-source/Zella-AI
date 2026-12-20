// One unsaved changes question for the whole business page (lead, 20 Dec 2026, follow up from CodeAnt on #857): switching
// tabs, Back to Businesses, opening setup or leaving the page asks first while any editor on it has unsaved changes:
// a live section's form (business/LiveSectionEdit.jsx), the voice (settings/VoicePanel.jsx) and the AI model
// (business/ModelCard.jsx). They all register with the router's one list (addLeaveGuard), which every navigation checks.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { addLeaveGuard, confirmLeave, navigate } from "../src/router.js";

const src = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), "utf8");

test("confirmLeave asks only while an editor has unsaved changes, and stays when the person says no", () => {
  const asked = [];
  globalThis.window = { confirm: (m) => { asked.push(m); return false; } };
  try {
    assert.equal(confirmLeave(), true, "nothing unsaved: leaves without asking");
    assert.equal(asked.length, 0);
    let dirty = true;
    const remove = addLeaveGuard(() => dirty);
    assert.equal(confirmLeave(), false, "unsaved and the person stays");
    assert.equal(asked[0], "You have unsaved changes. Leave this page and lose them?");
    dirty = false;
    assert.equal(confirmLeave(), true);
    dirty = true;
    remove();
    assert.equal(confirmLeave(), true, "a form that went away no longer asks");
  } finally { delete globalThis.window; }
});

test("the live section form registers its unsaved changes with the page's leave question", () => {
  const form = src("business/LiveSectionEdit.jsx");
  assert.match(form, /import \{ addLeaveGuard \} from "\.\.\/router";/);
  assert.match(form, /useEffect\(\(\) => \{ changedRef\.current = changed; \}, \[changed\]\);/);
  assert.match(form, /useEffect\(\(\) => addLeaveGuard\(\(\) => changedRef\.current\), \[\]\);/);
});

test("the voice and AI model editors use the settings form, which registers too", () => {
  assert.match(src("settings/SettingsKit.jsx"), /useEffect\(\(\) => addLeaveGuard\(\(\) => dirtyRef\.current\), \[\]\);/);
  assert.match(src("settings/VoicePanel.jsx"), /const form = useForm\(/);
  assert.match(src("business/ModelCard.jsx"), /useForm\(/);
});

test("switching tabs asks first, also without an address to change", () => {
  const page = src("BusinessDetails.jsx");
  // with an address the tab change is a navigate(), which asks (OwnerDashboard.jsx onTab); without one it asks here
  assert.match(page, /const setTab = onTab \?\? \(\(slug\) => \{ if \(!confirmLeave\(\)\) return false; setOwnTab\(slug\); return true; \}\);/);
  assert.match(src("OwnerDashboard.jsx"), /onTab=\{\(slug\) => navigate\(/);
  assert.match(src("OwnerDashboard.jsx"), /onBack=\{\(\) => navigate\("\/businesses"\)\}/);
});

// CodeAnt on #899 (LiveSectionEdit.jsx:262): opening a section's form replaces the tab's sections, unmounting the voice,
// AI model and languages editors in Details, so it asks first while one of them has unsaved changes
test("opening a section's form asks first while an editor on the tab has unsaved changes", () => {
  const tab = src("business/ReceptionistTab.jsx");
  assert.match(tab, /import \{ confirmLeave \} from "\.\.\/router";/);
  assert.match(tab, /onClick=\{\(\) => \{ if \(!confirmLeave\(\)\) return; setSaved\(null\);/);
});

// CodeAnt on #899 (router.js:24): when the person stays, keyboard focus stays on the selected tab
test("a tab change the person cancels leaves focus on the selected tab", () => {
  const go = [];
  globalThis.window = { confirm: () => false, location: { pathname: "/a", search: "" }, history: { pushState: (...a) => go.push(a), replaceState: (...a) => go.push(a) }, dispatchEvent: () => {} };
  globalThis.Event = class { constructor(t) { this.type = t; } };
  try {
    const remove = addLeaveGuard(() => true);
    assert.equal(navigate("/b"), false, "stayed");
    assert.equal(go.length, 0);
    remove();
    assert.equal(navigate("/b"), true, "moved");
    assert.equal(navigate("/a"), true, "already there");
  } finally { delete globalThis.window; delete globalThis.Event; }
  assert.match(src("business/BusinessHeader.jsx"), /if \(onSelect\(tabs\[next\]\.slug\) !== false\) refs\.current\[next\]\?\.focus\(\);/);
  assert.match(src("BusinessDetails.jsx"), /const setTab = onTab \?\? \(\(slug\) => \{ if \(!confirmLeave\(\)\) return false; setOwnTab\(slug\); return true; \}\);/);
  assert.match(src("OwnerDashboard.jsx"), /onTab=\{\(slug\) => navigate\(/);
});
