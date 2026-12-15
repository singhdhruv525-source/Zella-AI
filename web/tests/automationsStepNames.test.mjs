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

// the approved mock-up create-automations (D-309): the choices are in a Sheet, each select with a FieldLabel tied to it
test("every select in the Automations step names itself", () => {
  const uses = step.match(/<NativeSelect\b[^>]*>/g) ?? [];
  assert.ok(uses.length >= 4, `found ${uses.length} selects`);
  assert.deepEqual(uses.filter((u) => !/\bid=\{/.test(u) && !/\bid="/.test(u)), [], "each select has an id its FieldLabel points at");
  assert.ok((step.match(/<FieldLabel htmlFor=/g) ?? []).length >= uses.length, "a FieldLabel for each select");
});

// Design review (UX-19): on a phone, the reminder chips and the inline checkboxes ("Send a text if they don't answer")
// are 44 px tall like every other wizard control (they measured 31 px and 19 px at 360 px).
test("wizard chips and inline checkboxes are 44 px tall on a phone", () => {
  const css = readFileSync(new URL("../src/CreateBusinessWizard.css", import.meta.url), "utf8");
  const phone = css.slice(css.indexOf("@media (max-width: 699px) {", css.indexOf("/* phones: the preview waits")));
  assert.match(phone.slice(0, 1200), /\.wiz :is\(\.wiz-chip, \.wiz-inline-check\) \{ min-height: 44px; \}/);
});

// The business's Automations page (BusinessControls) names every select with its field's label: the label is shown in
// a plain span, which names nothing for assistive technology (CodeAnt, PR #286; UX-18).
test("every automation option select on the Automations page names itself", () => {
  const controls = readFileSync(new URL("../src/BusinessControls.jsx", import.meta.url), "utf8");
  const selects = controls.slice(controls.indexOf("fields.map((f) =>")).match(/<select\b[^>]*>/g) ?? [];
  assert.ok(selects.length >= 1, "found the option select");
  assert.match(selects[0], /aria-label=\{f\.label\}/);
});

// Setup offers every waitlist choice the database saves (1, 2, 3 or 5 people, zella_crm_controls.sql), as the
// Automations page does, so a business saved with 2 reloads as 2 (CodeAnt nitpick, PR #286): both use the one list
test("setup's waitlist offer choices match the saved values", () => {
  assert.match(step, /import \{ AUTOMATION_OPTIONS,[^}]*\} from "\.\.\/automationOptions"/);
  const opts = readFileSync(new URL("../src/automationOptions.js", import.meta.url), "utf8");
  assert.match(opts, /\{ key: "offers", label: "Offer to", options: \[\[1, "1 person"\], \[2, "2 people"\], \[3, "3 people"\], \[5, "5 people"\]\] \}/);
});
