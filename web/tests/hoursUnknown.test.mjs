// A failed opening hours read reaches the page as null: the routing card says "Not available", never "No" (UX-1).
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");

test("Opening hours saved: Yes, No, or Not available when it couldn't be read", () => {
  const c = src("business/ReceptionistCards.jsx");
  assert.match(c, /const yesNo = \(v\) => \(v === null \|\| v === undefined \? "Not available" : v \? "Yes" : "No"\);/);
  assert.match(c, /\["Opening hours saved", yesNo\(routing\.has_hours\)\]/);
});

test("Last test call: 'not available' when it couldn't be read, 'none yet' only when there was none", () => {
  const c = src("business/OverviewCards.jsx");
  assert.match(c, /activation\?\.lastTestAvailable === false \? "not available"/);
});
