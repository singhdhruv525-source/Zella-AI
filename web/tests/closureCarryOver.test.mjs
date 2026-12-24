// Owner decision (3 Dec 2026, PR #191): hours belong to the day they start on, so "Closed all day" closes that date's
// own hours and a shift from the day before still finishes. The closure form and list say so (UX-1).
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const s = readFileSync(new URL("../src/settings/crm/HoursTab.jsx", import.meta.url), "utf8");

test("the closure wording says a shift that starts the day before still finishes", () => {
  assert.match(s, /export const CARRY_OVER = "A shift that starts the day before still finishes\.";/);
  assert.match(s, /label="Hours" hint=\{f\.special \? undefined : CARRY_OVER\}>/, "the form's Closed choice");
  assert.match(s, /title=\{c\.opens \? undefined : CARRY_OVER\}/, "each closed row in the list");
});
