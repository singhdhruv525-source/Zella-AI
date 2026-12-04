// Owner decision (3 Dec 2026, PR #191): hours belong to the day they start on, so "Closed all day" closes that date's
// own hours and a shift from the day before still finishes. The closure form and list say so (UX-1).
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const s = readFileSync(new URL("../src/BusinessHours.jsx", import.meta.url), "utf8");

test("the closure wording says a shift that starts the day before still finishes", () => {
  assert.match(s, /export const CARRY_OVER = "A shift that starts the day before still finishes\.";/);
  assert.match(s, /<Field label="That day" hint=\{closure\.special \? undefined : CARRY_OVER\}>/, "the form's Closed all day choice");
  assert.match(s, /"Closed all day"\}\{c\.opens \? "" : `\. \$\{CARRY_OVER\}`\}/, "each closed-all-day row in the list");
});
