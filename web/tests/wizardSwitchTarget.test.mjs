// CodeAnt on #846 (4992450447): on phones the kit's switch keeps its drawn size but gets a 44 px hit area around it
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

test("the wizard's switch has a 44px hit area on phones, the track keeps its size", () => {
  const css = readFileSync(new URL("../src/CreateBusinessWizard.css", import.meta.url), "utf8");
  const phone = css.slice(css.indexOf("@media (max-width: 699px)"));
  assert.match(phone, /\.wiz \[data-slot="switch"\]::after\s*\{[^}]*content: "";[^}]*position: absolute;[^}]*min-height: 44px/);
  assert.doesNotMatch(phone, /:is\(\[data-slot="switch"\], \[data-slot="checkbox"\]/);
});
