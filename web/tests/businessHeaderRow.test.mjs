// The business page's tab row (business/BusinessHeader.jsx) behaves like the shared top tabs (ui/TopTabs.jsx): the
// open tab comes back into the row when the row's width changes (a phone turned), and a fade marks the edge that has
// more tabs. CodeAnt on #804.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");

test("the business tab row uses the shared row: reveal on resize and the edge fades", () => {
  assert.match(src("ui/TopTabs.jsx"), /export function useRow\(/);
  assert.match(src("ui/TopTabs.jsx"), /export const fadeClass = /);
  const h = src("business/BusinessHeader.jsx");
  assert.match(h, /const \[row, fade\] = useRow\('\[aria-selected="true"\]', current\);/);
  assert.match(h, /className=\{`bd-tabrow\$\{fadeClass\(fade\)\}`\}/);
  const css = src("business/businessDetail.css");
  assert.match(css, /\.bd-tabrow\.has-start::before, \.bd-tabrow\.has-end::after \{ opacity: 1; \}/);
});
