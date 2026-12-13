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

// Owner, 13 Dec 2026: "dont leave anything for later". The CRM's other small controls get a 44 x 44 px tap area on
// touch screens without changing how they look: an invisible ::after hit area (switches, floor-plan tables, breadcrumb
// links, month days), or padding with an equal negative margin (Today's date input). A native select can carry neither,
// so it is drawn 44px tall. Before (390 px, touch): switches 40x24 and 44x26, floor-plan table 42x42, breadcrumb links
// 18px tall, Today's date input 22px tall, selects 38px, month days 24x24.
const rulesFor = (sel) => [...coarse.matchAll(/([^{}]+)\{([^}]*)\}/g)].filter((m) => m[1].includes(sel)).map((m) => m[2]).join("\n");

test("switches, floor-plan tables and breadcrumb links get an invisible 44 px hit area", () => {
  const rules = [...coarse.matchAll(/([^{}]+)\{([^}]*)\}/g)].filter((m) => /::after\s*$/.test(m[1]));
  for (const sel of [".zs-switch", ".ba-switch", ".fp-table", ".zs-crumbs a"]) {
    const body = rules.filter((m) => m[1].includes(sel)).map((m) => m[2]).join("\n");
    assert.match(body, /content:\s*""/, `${sel} draws a box`);
    assert.match(body, /position:\s*absolute/, sel);
    assert.match(body, /width:\s*max\(100%, var\(--zella-tap-min\)\)/, `${sel} at least 44 px wide`);
    assert.match(body, /height:\s*max\(100%, var\(--zella-tap-min\)\)/, `${sel} at least 44 px tall`);
    assert.match(body, /translate\(-50%, -50%\)/, `${sel} centred on the control`);
    assert.doesNotMatch(body, /background|border|box-shadow|outline/, `${sel} is invisible`);
  }
  const link = [...coarse.matchAll(/([^{}]+)\{([^}]*)\}/g)].find((m) => m[1].trim().endsWith(".zs-crumbs a"));
  assert.match(link?.[2] ?? "", /position:\s*relative/, "the link holds its hit area");
});

test("Today's date input: padding with an equal negative margin, so its box stays as drawn", () => {
  const body = rulesFor(".td-date input");
  assert.match(body, /padding-block:\s*11px/);
  assert.match(body, /margin-block:\s*-11px/);
});

test("month days: 44 px wide, as tall as the cell allows without covering the bookings under them", () => {
  const day = rulesFor(".ba-mg-day::after");
  assert.match(day, /width:\s*var\(--zella-tap-min\)/);
  assert.match(day, /height:\s*31px/, "the cell's 4px top padding, the 24px day and the 3px gap before a booking");
  assert.match(rulesFor(":not(:has(.ba-mg-chip, .ba-mg-more)) .ba-mg-day::after"), /height:\s*var\(--zella-tap-min\)/, "a day with no bookings under it gets the full 44 px");
});

test("selects are 44 px tall on touch screens", () => {
  assert.match(rulesFor("select"), /min-height:\s*var\(--zella-tap-min\)/);
});
