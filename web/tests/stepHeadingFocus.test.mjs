// CodeAnt 4921352924: when the open step changed, focus stayed on the button pressed (now gone or elsewhere) and nothing
// was said. A step the admin moves to (the steps across the top, Back, Save and continue) now takes focus on its
// heading, which says its name; the step the wizard opens at on load does not take focus.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const w = readFileSync(new URL("../src/CreateBusinessWizard.jsx", import.meta.url), "utf8");

test("the open step's heading can take focus and does when the admin moves to a step", () => {
  assert.match(w, /<h2 ref=\{stepHead\} tabIndex=\{-1\}>\{STEPS\[step\]\.label\}<\/h2>/);
  assert.match(w, /const showStep = \(index\) => \{ if \(index !== step\) focusStep\.current = true; setStep\(index\); \};/);
  assert.match(w, /if \(focusStep\.current\) \{ focusStep\.current = false; stepHead\.current\?\.focus\(\{ preventScroll: true \}\); \}/);
  // every move the admin makes goes through showStep; the load's own setStep calls don't
  assert.doesNotMatch(w, /run\(\(\) => setStep\(step \+ 1\)\)/);
  assert.equal((w.match(/run\(\(\) => showStep\(step \+ 1\)\)/g) ?? []).length, 2);
  const goTo = w.slice(w.indexOf("const goTo = (index) => {"), w.indexOf("};", w.indexOf("const goTo = (index) => {")));
  assert.match(goTo, /showStep\(index\);/);
});
