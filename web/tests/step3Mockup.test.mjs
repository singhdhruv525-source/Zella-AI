// Create a business, step 3 (Phone and integrations) matches its approved mock-ups (/dev/mockups/create-phone-new and
// create-phone-forward; owner, 14 Dec 2026) and the palette ("Keep zella voice pallet"): plain US phone boxes with no
// asterisks, the chosen card in coral, the number's progress as numbered steps with words, and More settings that
// reads as something to open.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), "utf8");

test("the phone numbers are the plain US box and no row has an asterisk", () => {
  const s = src("wizard/IntegrationsStep.jsx");
  assert.doesNotMatch(s, /PhoneField/);
  assert.match(s, /<UsPhone label="Fallback number" placeholder="\(555\) 555-0150"/);
  assert.match(s, /<UsPhone label="Their number" placeholder="\(555\) 555-0160"/);
  assert.doesNotMatch(s, /<Field[^>]*\brequired\b/);
});

test("the chosen card is coral, as the palette says", () => {
  assert.match(src("CreateBusinessWizard.css"), /\.wiz-builder \.wiz-choice\.selected \{ border: 2px solid var\(--zella-live\);/);
});

test("the number's progress is numbered steps: a tick when done, a coral ring now, and a word on each", () => {
  const s = src("wizard/NumberOrderPanel.jsx");
  assert.match(s, /\{state === "done" \? <Icon name="check" size="sm" \/> : state === "attention" \? "!" : i \+ 1\}/);
  assert.match(s, /<StatusBadge tone=\{TONE\[state\]\}>\{WORD\[state\]\}<\/StatusBadge>/);
  assert.match(src("wizard/NumberOrderPanel.css"), /\.nop-current \.nop-mark \{ border: 2px solid var\(--zella-live\);/);
});

test("More settings has an open and close sign", () => {
  assert.match(src("wizard/IntegrationsStep.jsx"), /<summary>More settings<Icon name="expand_more" size="sm" className="wiz-more-sign" \/><\/summary>/);
});
