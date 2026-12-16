// Industries are told apart by an icon, not a colour (D-283): every picture key has a Material Symbols icon, and the
// industry card is a kit card with that icon on a mist square.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { ART_KEYS, industryIcon } from "../src/admin/spaces/identity.js";

test("every industry picture has an icon", () => {
  for (const k of ART_KEYS) assert.match(industryIcon(k), /^[a-z_]+$/, k);
  assert.equal(industryIcon("dental"), "dentistry");
  assert.equal(industryIcon("unknown"), "category");
});

test("the industry card is a kit card with the icon, never a coloured picture", () => {
  const card = readFileSync(new URL("../src/admin/spaces/IndustrySpaceCard.jsx", import.meta.url), "utf8");
  assert.match(card, /from "@\/components\/ui\/card"/);
  assert.match(card, /industryIcon\(/);
  assert.doesNotMatch(card, /IndustryArt/);
});
