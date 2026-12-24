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

test("selects are 44 px tall on touch screens", () => {
  assert.match(rulesFor("select"), /min-height:\s*var\(--zella-tap-min\)/);
});

// Owner, 13 Dec 2026, second pass: calendar events, month booking chips, picker and notification rows and menu items.
// The design choice is never to overlap: where 44 px would cover the next control, the largest area that doesn't.
// The calendar's own month and events are in the kit since 24 Dec 2026 (D-376): a half hour and a month day are at least 44px as drawn.
// Before (390 px, touch): menu items 36px tall (768 px, touch); picker rows were already 44px and
// notification rows over 80px; calendar events 22 to 26px tall.
test("menu items are 44 px rows on touch screens (rows touch, so there is no room for an invisible area)", () => {
  const rule = [...coarse.matchAll(/([^{}]+)\{([^}]*)\}/g)].find((m) => m[1].includes(".ba-menu-item"));
  assert.ok(rule, "a coarse-pointer rule names .ba-menu-item");
  assert.match(rule[2], /min-height:\s*var\(--zella-tap-min\)/);
});

test("a floor-plan table blocks touch scrolling only where it can be dragged", () => {
  // the 44 px hit area takes the table's touch-action, so a table that can't be moved lets the page scroll from it
  const base = css.match(/\n\.fp-table \{([^}]*)\}/)[1];
  assert.match(base, /touch-action: manipulation;/);
  assert.doesNotMatch(base, /touch-action: none/);
  assert.match(css, /\n\.fp\.editable \.fp-table \{ cursor: grab; touch-action: none; \}/);
});

// The welcome page (sign-in, not inside the CRM) had one standalone link 18px tall: axe's target-size check failed.
test("the sign-in card's standalone link is a 44 px target that never reaches into the button above it", () => {
  const rule = css.match(/\.ba-auth-card > a\.ba-link \{([^}]*)\}/);
  assert.ok(rule, "a rule for the card's standalone link");
  assert.match(rule[1], /display:\s*inline-block/);
  assert.match(rule[1], /padding-block:\s*13px/);
  // no negative top margin: right under the full width sign in button, the 44px area would reach into it (CodeAnt on
  // #815); the bottom one keeps the card's spacing below
  assert.match(rule[1], /margin-block:\s*0 -13px/);
});

test("the Calendar's half hour is 44 px, and a booking shorter than that still opens from the list on a phone", async () => {
  const { HOUR } = await import("../src/calendar/calendarModel.js");
  assert.ok(HOUR / 2 >= 44);
  assert.match(readFileSync(new URL("../src/calendar/CalendarHub.jsx", import.meta.url), "utf8"), /view === "list" \|\| \(phone && view === "day"\)/);
});
