import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { chipMove } from "../src/admin/plans.js";

// CodeAnt on #832: the Phone setup choice is a radio group, so it behaves like one from the keyboard (WAI-ARIA): only
// the chosen option is in the tab order (the first when none is chosen), and the arrow keys, Home and End move to an
// option and choose it, wrapping at the ends
const src = readFileSync(new URL("../src/wizard/IntegrationsStep.jsx", import.meta.url), "utf8");

test("the Phone setup radio group: one tab stop, arrow keys move and choose", () => {
  assert.match(src, /import \{ chipMove \} from "\.\.\/admin\/plans\.js";/);
  assert.match(src, /tabIndex=\{value\.phone\.mode === mode \|\| \(chosen < 0 && i === 0\) \? 0 : -1\}/);
  assert.match(src, /onKeyDown=\{\(e\) => \{\s*const to = chipMove\(i, PHONE_MODES\.length, e\.key\);\s*if \(to === null\) return;\s*e\.preventDefault\(\);\s*setPhone\(\{ mode: PHONE_MODES\[to\]\[0\] \}\);\s*e\.currentTarget\.parentElement\.querySelectorAll\("\[role=radio\]"\)\[to\]\?\.focus\(\);\s*\}\}/);
  assert.match(src, /const chosen = PHONE_MODES\.findIndex\(\(\[mode\]\) => mode === value\.phone\.mode\);/);
  // the moves it relies on: wrapping both ways, and other keys are left alone
  assert.equal(chipMove(0, 2, "ArrowRight"), 1);
  assert.equal(chipMove(1, 2, "ArrowDown"), 0);
  assert.equal(chipMove(0, 2, "ArrowLeft"), 1);
  assert.equal(chipMove(1, 2, "Home"), 0);
  assert.equal(chipMove(0, 2, "End"), 1);
  assert.equal(chipMove(0, 2, "Tab"), null);
});
