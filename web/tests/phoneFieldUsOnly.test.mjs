import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = readFileSync(new URL("../src/formFields.jsx", import.meta.url), "utf8");

// CodeAnt on #829: a number saved before in another country keeps that country offered beside +1 even after +1 is
// picked, so the admin can go back to it and its digits are never quietly saved as a different +1 number
test("US only: the saved number's own country stays in the picker", () => {
  assert.match(src, /const \[savedIso, setSavedIso\] = useState\(iso\);/);
  assert.match(src, /countryList\(\)\.filter\(\(c\) => c\.iso === "US" \|\| c\.iso === savedIso\)/);
});

// CodeAnt on #832: the wizard loads the saved number after the field first shows (value "" then "+44..."), so the
// saved number's country must follow a value that arrives later, not only the first one
test("US only: a saved number that arrives after the first render keeps its own country offered", async () => {
  const { savedCountryAfter } = await import("../src/formValidation.js");
  assert.equal(savedCountryAfter("US", "+442079460000"), "GB");
  assert.equal(savedCountryAfter("US", ""), "US", "an empty value changes nothing");
  assert.equal(savedCountryAfter("US", "?12"), "US", "a number being typed isn't a saved one");
  assert.equal(savedCountryAfter("GB", "+15125550100"), "US", "a saved US number offers +1 only");
  assert.match(src, /setSavedIso\(\(s\) => savedCountryAfter\(s, value\)\)/);
});

// CodeAnt on #832: countryByIso's records carry no name, so the country box's tooltip was always empty; it is the
// country's own name (countryName), as the list shows it
test("the country box's tooltip names the country", async () => {
  const { countryByIso, countryName } = await import("../src/formValidation.js");
  assert.equal(countryByIso("US").name, undefined);
  assert.equal(countryName(countryByIso("US").iso), "United States");
  const field = readFileSync(new URL("../src/formFields.jsx", import.meta.url), "utf8");
  assert.doesNotMatch(field, /country\.name/);
  assert.match(field, /title=\{countryName\(country\.iso\)\}/);
  assert.match(field, /import \{[^}]*\bcountryName\b[^}]*\} from "\.\/formValidation";/);
});
