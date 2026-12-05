// Design review (UX-18): every select in the setup wizard's Automations step has its own accessible name. Several
// selects share one sentence label ("Call back [when], up to [tries]"), and a label names only its first control, so
// each select carries a label of its own (aria-label through AutoSelect's label).
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const step = readFileSync(new URL("../src/wizard/AutomationsStep.jsx", import.meta.url), "utf8");
const fields = readFileSync(new URL("../src/wizard/fields.jsx", import.meta.url), "utf8");

test("AutoSelect gives its select the label it is passed as an accessible name", () => {
  const fn = fields.slice(fields.indexOf("export function AutoSelect("), fields.indexOf("export function AutoSelect(") + 600);
  assert.match(fn, /\{ item, setting, options, onSet, numeric = true, label \}/);
  assert.match(fn, /aria-label=\{label\}/);
});

test("every select in the Automations step names itself", () => {
  const uses = step.match(/<AutoSelect\b.*?\/>/g) ?? [];
  assert.ok(uses.length >= 16, `found ${uses.length} selects`);
  const unnamed = uses.filter((u) => !/\blabel="[^"]+"/.test(u));
  assert.deepEqual(unnamed, []);
});

// Design review (UX-19): on a phone, the reminder chips and the inline checkboxes ("Send a text if they don't answer")
// are 44 px tall like every other wizard control (they measured 31 px and 19 px at 360 px).
test("wizard chips and inline checkboxes are 44 px tall on a phone", () => {
  const css = readFileSync(new URL("../src/CreateBusinessWizard.css", import.meta.url), "utf8");
  const phone = css.slice(css.indexOf("@media (max-width: 699px) {", css.indexOf("/* phones: the preview waits")));
  assert.match(phone.slice(0, 1200), /\.wiz :is\(\.wiz-chip, \.wiz-inline-check\) \{ min-height: 44px; \}/);
});
