// #931 review fixes: the article list fits a phone, and Behavior errors sit next to their fields.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import * as ha from "../src/admin/helpAssistant/helpAssistant.js";

const page = readFileSync(new URL("../src/admin/helpAssistant/HelpAssistantPage.jsx", import.meta.url), "utf8");
const good = { greeting: "Hi", wait_text: "Soon", abuse_threshold: 3, max_misses: 2 };

test("behavior errors are kept per field", () => {
  assert.equal(typeof ha.settingsErrors, "function");
  assert.deepEqual(ha.settingsErrors(good), {});
  const e = ha.settingsErrors({ greeting: " ", wait_text: "x".repeat(121), abuse_threshold: 0, max_misses: 9 });
  assert.deepEqual(Object.keys(e), ["greeting", "wait_text", "abuse_threshold", "max_misses"]);
  assert.match(e.greeting, /greeting/);
  assert.match(e.max_misses, /1 to 5/);
  assert.equal(ha.settingsProblem({ ...good, abuse_threshold: 11 }), ha.settingsErrors({ ...good, abuse_threshold: 11 }).abuse_threshold);
});

test("the first invalid field, in screen order", () => {
  assert.equal(typeof ha.firstInvalidField, "function");
  assert.equal(ha.firstInvalidField({ max_misses: "x", wait_text: "y" }), "ha-wait");
  assert.equal(ha.firstInvalidField({ abuse_threshold: "x" }), "ha-abuse");
  assert.equal(ha.firstInvalidField({}), null);
});

test("each behavior field marks itself invalid and points at its error", () => {
  const keys = { "ha-greeting": "greeting", "ha-wait": "wait_text", "ha-abuse": "abuse_threshold", "ha-misses": "max_misses", "ha-chip": "chips" };
  for (const [id, key] of Object.entries(keys)) {
    assert.ok(page.includes(`fieldError("${id}", "${key}")`), `${id} has its own error text`);
    assert.ok(page.includes(`{...bad("${key}", "${id}")}`), `${id} is marked invalid`);
  }
  assert.match(page, /"aria-invalid": true/);
  assert.match(page, /"aria-describedby": `\$\{id\}-error`/);
  assert.match(page, /id=\{`\$\{id\}-error`\}/);
  assert.match(page, /firstInvalidField\(/);
  assert.match(page, /\.focus\(\)/);
});

test("on a phone the article list keeps Status and Open in view", () => {
  assert.equal(typeof ha.PHONE_HIDDEN, "string");
  assert.match(ha.PHONE_HIDDEN, /tw:hidden/);
  assert.match(ha.PHONE_HIDDEN, /tw:sm:table-cell/);
  assert.equal((page.match(/\{PHONE_HIDDEN\}|\$\{PHONE_HIDDEN\}/g) || []).length, 6, "topic, audience and updated, head and cell");
  assert.equal(typeof ha.articleSubline, "function");
  assert.equal(ha.articleSubline({ topic: "plans", audience: "everyone", updated_at: null }).includes("Plans"), true);
  assert.match(page, /articleSubline\(/);
});

test("unsaved article words are not lost: Back, the tabs and navigation ask first", () => {
  assert.match(page, /addLeaveGuard\(\(\) => dirtyRef\.current\)/, "the editor registers its unsaved check");
  // the tab buttons go through pick(), whose first step is the same question (D-349 added the Live chat tab)
  assert.match(page, /role="tab"[^\n]*onClick=\{\(\) => pick\(key\)\}/, "a tab change goes through pick");
  assert.match(page, /const pick = \(key\) => \{\s*if \(!confirmLeave\(\)\) return;/, "a tab change asks first");
  assert.match(page, /onBack=\{\(\) => \{ if \(!confirmLeave\(\)\) return;/, "Back asks first");
});
