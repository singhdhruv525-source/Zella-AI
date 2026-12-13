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
