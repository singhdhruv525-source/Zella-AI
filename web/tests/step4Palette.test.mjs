// Create a business, step 4: the chosen AI model, voice and tone are coral, as the palette says (owner, 14 Dec 2026:
// "Keep zella voice pallet"); midnight stays for actions.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const css = readFileSync(new URL("../src/CreateBusinessWizard.css", import.meta.url), "utf8");

test("the chosen model, voice and tone are outlined in coral", () => {
  // inside the builder, so it wins over the settings pages' own rule (settings.css)
  assert.match(css, /\.wiz-builder \.wiz-model \.zs-option\.on \{ border: 2px solid var\(--zella-live\); \}/);
  assert.match(css, /\.wiz-tick\.checked \{ border-color: var\(--zella-live\); \}/);
  assert.match(css, /\.wiz-builder \.zs-vc-card\[aria-checked="true"\] \{ border-color: var\(--zella-live\); \}/);
  assert.match(css, /\.wiz-builder \.zs-vc-check \{ background: var\(--zella-live\); \}/);
  assert.match(css, /\.wiz-builder \.wiz-choice\.selected \{ border: 2px solid var\(--zella-live\);/);
  assert.doesNotMatch(css, /\.wiz-model \.zs-option\.on \{ border: 2px solid var\(--zella-primary\)/);
});

test("the transfer number is the plain US box", () => {
  const s = readFileSync(new URL("../src/wizard/ReceptionistStep.jsx", import.meta.url), "utf8");
  assert.doesNotMatch(s, /PhoneField/);
  assert.match(s, /<UsPhone label="Transfer phone number" placeholder="\(555\) 555-0170"/);
});
