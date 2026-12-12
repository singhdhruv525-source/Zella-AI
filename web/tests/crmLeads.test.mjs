import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = readFileSync(new URL("../src/BusinessLeads.jsx", import.meta.url), "utf8");
const css = readFileSync(new URL("../src/BusinessApp.css", import.meta.url), "utf8");

test("lead cards show tinted initials", () => {
  assert.match(src, /import[^;]*avatarHue[^;]*from/);
  assert.match(src, /ba-avatar sm \$\{avatarHue\(name\)\}/);
});

test("empty pipeline columns explain themselves", () => {
  assert.match(src, /No leads here yet/);
  assert.match(css, /\.ba-board-empty\s*\{[^}]*dashed/);
});

test("no bare None labels remain on the Leads page", () => {
  assert.doesNotMatch(src, />\s*None\s*</);
  assert.doesNotMatch(src, /["']None["']/);
});

test("only one empty-column rule, so the dashed box is not overridden", () => {
  assert.equal((css.match(/\.ba-board-empty\s*\{/g) || []).length, 1);
});
