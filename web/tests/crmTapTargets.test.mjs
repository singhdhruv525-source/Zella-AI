// UX-19: on touch screens every button and link-button of the business CRM is at least 44 px tall and wide, the way
// the shadcn Button does it (pointer-coarse:min-h-[var(--zella-tap-min)]). Only (pointer: coarse) changes, so the
// desktop look stays as it is. The heights before the fix (390 px, touch): .ba-btn 36, .ba-btn.sm 32, the segmented
// and Today tabs 28 to 32, Today's row actions 28.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const css = readFileSync(new URL("../src/BusinessApp.css", import.meta.url), "utf8");
// the coarse-pointer blocks of the CRM stylesheet
const coarse = [...css.matchAll(/@media \(pointer: coarse\) \{([\s\S]*?)\n\}/g)].map((m) => m[1]).join("\n");
const rule = coarse.match(/([^{}]*)\{([^}]*min-height:\s*var\(--zella-tap-min\)[^}]*)\}/);

const TARGETS = [".ba-btn", ".ba-icon-btn", ".zs-btn", "button.ba-link", "button.zs-link", ".ba-segment button", ".td-tabs button", ".op-tabs button", ".ba-panel-tabs button"];

test("every CRM button and link-button is a 44 px target on touch screens", () => {
  assert.ok(rule, "a (pointer: coarse) rule with min-height: var(--zella-tap-min)");
  const [selector, body] = [rule[1].trim(), rule[2]];
  assert.match(body, /min-height:\s*var\(--zella-tap-min\);/);
  assert.match(body, /min-width:\s*var\(--zella-tap-min\);/, "wide too: icon-only buttons");
  const list = (selector.match(/:is\(([^)]*\([^)]*\)[^)]*|[^)]*)\)/) ?? [])[1]?.split(",").map((s) => s.trim()) ?? [];
  for (const t of TARGETS) assert.ok(list.includes(t), `${t} in ${selector}`);
});

test("the rule outweighs the smaller sizes it replaces, and is CRM only", () => {
  const selector = rule[1].trim();
  // html:root:has(.ba-root) reaches pop-ups the CRM opens outside its root, never the admin dashboard; it also outweighs
  // the 28 px Today row actions (.td-actions .ba-btn.sm, three classes) and .ba-btn.sm's own 32 px
  assert.match(selector, /^html:root:has\(\.ba-root\) :is\(/);
  // the phone's sticky main action (phone-nav.css) and the call sheet's primary button keep their 48 px
  assert.match(selector, /:not\(\.pn-action \*, \.ba-call-primary\)$/);
  assert.match(css, /\.td-actions \.ba-btn\.sm \{ width: 28px; min-height: 28px; height: 28px; padding: 0; \}/, "the smaller desktop size is still there");
});

test("desktop sizes are unchanged: the 44 px minimum is only inside (pointer: coarse)", () => {
  const outside = css.replace(/@media \(pointer: coarse\) \{[\s\S]*?\n\}/g, "");
  assert.doesNotMatch(outside, /:is\(\.ba-btn, \.ba-icon-btn, \.zs-btn,/);
  assert.match(css, /\.ba-btn\.sm \{ height: 30px; padding: 0 10px; font-size: 12px; \}/);
});
