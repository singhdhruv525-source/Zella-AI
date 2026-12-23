// #931 CodeAnt: Restore never silently replaces unsaved article words, and the Behavior tab protects its
// unsaved settings like the article editor (tabs, Back, any navigation; the router asks before the page unloads).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import * as ha from "../src/admin/helpAssistant/helpAssistant.js";

const page = readFileSync(new URL("../src/admin/helpAssistant/HelpAssistantPage.jsx", import.meta.url), "utf8");
const behavior = page.slice(page.indexOf("function Behavior()"), page.indexOf("function TestTab()"));
const editor = page.slice(page.indexOf("function ArticleEditor("), page.indexOf("const Back = "));

test("settingsDirty is true only while the form differs from the saved settings", () => {
  assert.equal(typeof ha.settingsDirty, "function");
  const saved = { greeting: "Hi", wait_text: "Soon", chips: ["A"], abuse_threshold: 3, max_misses: 2, critical_rules: {}, model: "" };
  const form = ha.settingsForm(saved);
  assert.equal(ha.settingsDirty(saved, form), false);
  assert.equal(ha.settingsDirty(saved, { ...form, greeting: "Hello" }), true);
  assert.equal(ha.settingsDirty(saved, { ...form, chips: ["A", "B"] }), true);
  assert.equal(ha.settingsDirty(null, null), false, "nothing loaded yet: nothing to lose");
});

test("the Behavior tab registers its unsaved settings with the leave question", () => {
  assert.match(behavior, /settingsDirty\(saved, form\)/);
  assert.match(behavior, /addLeaveGuard\(\(\) => dirtyRef\.current\)/, "Behavior adds its own leave guard");
});

test("Restore asks first while the article has unsaved words", () => {
  assert.match(editor, /You have unsaved changes\. Restoring this version replaces them\./);
  assert.match(editor, /Keep editing/);
  // the Restore button opens the confirm when dirty, and restores straight away otherwise
  assert.match(editor, /if \(dirty\) \{ setConfirm\(\{ kind: "restore", version: v \}\); return; \}/);
  assert.match(editor, /confirm\?\.kind === "restore"/);
});
