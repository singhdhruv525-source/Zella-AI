import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = readFileSync(new URL("../src/formFields.jsx", import.meta.url), "utf8");

// CodeAnt on #829: a number saved before in another country keeps that country offered beside +1 even after +1 is
// picked, so the admin can go back to it and its digits are never quietly saved as a different +1 number
test("US only: the saved number's own country stays in the picker", () => {
  assert.match(src, /const \[savedIso\] = useState\(iso\);/);
  assert.match(src, /countryList\(\)\.filter\(\(c\) => c\.iso === "US" \|\| c\.iso === savedIso\)/);
});
