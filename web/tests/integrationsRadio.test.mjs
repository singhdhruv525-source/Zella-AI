import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { chipMove } from "../src/admin/plans.js";

// CodeAnt on #832: the Phone setup choice is a radio group, so it behaves like one from the keyboard (WAI-ARIA): only
// the chosen option is in the tab order (the first when none is chosen), and the arrow keys, Home and End move to an
// option and choose it, wrapping at the ends
const src = readFileSync(new URL("../src/wizard/IntegrationsStep.jsx", import.meta.url), "utf8");

test("the Phone setup and texting radio groups: one tab stop, arrow keys move and choose", () => {
  assert.match(src, /import \{ chipMove \} from "\.\.\/admin\/plans\.js";/);
  // one helper: the arrow keys, Home and End move to an option and choose it; other keys are left alone
  assert.match(src, /function radioKeys\(e, at, count, choose\) \{\s*const to = chipMove\(at, count, e\.key\);\s*if \(to === null\) return;\s*e\.preventDefault\(\);\s*choose\(to\);\s*e\.currentTarget\.parentElement\.querySelectorAll\("\[role=radio\]"\)\[to\]\?\.focus\(\);\s*\}/);
  // Phone setup
  assert.match(src, /const chosen = PHONE_MODES\.findIndex\(\(\[mode\]\) => mode === value\.phone\.mode\);/);
  assert.match(src, /tabIndex=\{value\.phone\.mode === mode \|\| \(chosen < 0 && i === 0\) \? 0 : -1\}/);
  assert.match(src, /onKeyDown=\{\(e\) => radioKeys\(e, i, PHONE_MODES\.length, \(to\) => setPhone\(\{ mode: PHONE_MODES\[to\]\[0\] \}\)\)\}/);
  // Will this business text its customers? (#837's group, the same pattern)
  assert.match(src, /const texting = TEXTING\.findIndex\(\(\[on\]\) => on === value\.textsCustomers\);/);
  assert.match(src, /tabIndex=\{value\.textsCustomers === on \|\| \(texting < 0 && i === 0\) \? 0 : -1\}/);
  assert.match(src, /onKeyDown=\{\(e\) => radioKeys\(e, i, TEXTING\.length, \(to\) => onChange\(\{ \.\.\.value, textsCustomers: TEXTING\[to\]\[0\] \}\)\)\}/);
  // every radio in the step has the keyboard pattern
  assert.equal((src.match(/role="radio"/g) ?? []).length, (src.match(/onKeyDown=\{\(e\) => radioKeys\(/g) ?? []).length);
  // the moves it relies on: wrapping both ways, and other keys are left alone
  assert.equal(chipMove(0, 2, "ArrowRight"), 1);
  assert.equal(chipMove(1, 2, "ArrowDown"), 0);
  assert.equal(chipMove(0, 2, "ArrowLeft"), 1);
  assert.equal(chipMove(1, 2, "Home"), 0);
  assert.equal(chipMove(0, 2, "End"), 1);
  assert.equal(chipMove(0, 2, "Tab"), null);
});
