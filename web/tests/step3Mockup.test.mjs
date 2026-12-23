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

// More settings is gone: its settings are the Connections part (step 3 in parts, D-302; tests/step3Parts.test.mjs)

// CodeAnt on #837 (NumberOrderPanel.css ~29): the file is tokens only (UX-13), so the forwarding guide's spacing, width and
// type sizes come from web/src/styles/tokens.css, not raw pixels
test("the forwarding guide's rules use the tokens only", () => {
  const css = src("wizard/NumberOrderPanel.css");
  const fwd = css.slice(css.indexOf("/* How to turn on forwarding"));
  for (const rule of fwd.match(/\.fwd[^{]*\{[^}]*\}/g) ?? []) {
    const body = rule.slice(rule.indexOf("{")).replace(/var\([^)]*\)/g, "").replace(/calc\([^)]*\)/g, "").replace(/\b1px solid\b/g, "");   // a hairline has no token
    assert.doesNotMatch(body, /\d+(px|rem|em)\b/, rule);
  }
  assert.match(fwd, /\.fwd-steps > li > span \{[^}]*font-size: var\(--zella-text-base\)/);
  assert.match(fwd, /\.fwd-code code \{[^}]*font-size: var\(--zella-text-md\)/);
});
